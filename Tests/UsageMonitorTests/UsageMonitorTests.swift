@main
struct UsageMonitorTests {
    @MainActor
    static func main() async {
        var cpu: [CPUTicks?] = [
            .init(user: 100, system: 100, nice: 100, idle: 100),
            .init(user: 105, system: 110, nice: 118, idle: 467),
            .init(user: 110, system: 120, nice: 136, idle: 834),
            nil,
            .init(user: 150, system: 160, nice: 170, idle: 900),
            .init(user: 150, system: 160, nice: 170, idle: 1000),
            .init(user: .max, system: 200, nice: 210, idle: 2000),
            .init(user: 3, system: 200, nice: 210, idle: 2012),
                        .init(user: 4, system: 201, nice: 211, idle: 2012),
        ]
        var ram: [Double?] = [62.49, 62.5, 63.4, 75, 75, nil, 51, 51, 51]
        let sampleRAM = { ram.removeFirst().map {
            RAMBreakdown(app: UInt64(($0 * 100).rounded()), wired: 0, compressed: 0, installed: 10_000)
        } }
        var updates: [String] = []
        var monitor = UsageMonitor(sampleCPU: { cpu.removeFirst() }, sampleRAM: sampleRAM) {
            updates.append($0)
        }
        for _ in 0..<6 { monitor.refresh() }
        monitor.refreshAfterWake()
        precondition(cpu.count == 2 && ram.count == 2, "Wake must take one fresh baseline, not replay samples")
        monitor.refresh()
        monitor.refresh()
        let expected = [
            "CPU — · RAM 62%", "CPU 8% · RAM 63%", "CPU — · RAM 75%",
            "CPU 0% · RAM —", "CPU — · RAM 51%", "CPU 25% · RAM 51%", "CPU 100% · RAM 51%",
        ]
        precondition(updates == expected, "Expected \(expected), got \(updates)")
        testCPUBreakdown()
        testRAMDetails()
        TopAppsRankingTests.testAppCPUUsage()
        await testTopAppsRankIndependentlyWithTheSameCutoff()
        await testAppLaunchingDuringCollectionRanksInThatSample()
        await testDismissalCancelsTopAppsSampling()
        await testReopeningStartsFreshTopAppsSampling()
        await testWakingStartsFreshTopAppsSampling()
        print("UsageMonitor tests passed")
    }

    static func testRAMDetails() {
        var samples: [RAMBreakdown?] = [
            .init(app: 400, wired: 200, compressed: 102, installed: 1_000),
            .init(app: 0, wired: 0, compressed: 0, installed: 1_000),
            nil,
        ]
        var monitor = UsageMonitor(sampleCPU: { nil }, sampleRAM: { samples.removeFirst() }) { _ in }
        monitor.refresh()
        precondition(monitor.ramText == "70%")
        precondition(monitor.ramBreakdown?.percentage == 70.2, "The RAM gauge uses unrounded usage")
        precondition(monitor.ramBreakdown?.usedBytes == 702, "Used RAM includes app, wired, and compressed memory")
        precondition(monitor.ramBreakdown?.app == 400 && monitor.ramBreakdown?.wired == 200 && monitor.ramBreakdown?.compressed == 102)
        TopAppsRankingTests.testAppRAMUsage()
        precondition(monitor.ramText == "70%", "Process attribution must not affect system totals")

        monitor.refresh()
        precondition(monitor.ramText == "0%" && monitor.ramBreakdown?.usedBytes == 0, "Zero usage is a valid sample")
        monitor.refresh()
        precondition(monitor.ramText == "—" && monitor.ramBreakdown == nil, "An unavailable sample is distinct from zero usage")
    }

    static func testCPUBreakdown() {
        let start = CPUTicks(user: .max, system: 0, nice: 0, idle: 0)
        let first = CPUTicks(user: 100, system: 54, nice: 3, idle: 842)
        let second = CPUTicks(user: 153, system: 159, nice: 3, idle: 1_684)
        var samples: [CPUTicks?] = [start, first, second, second, nil, start, first, second, first]
        var updates: [String] = []
        var monitor = UsageMonitor(sampleCPU: { samples.removeFirst() }, sampleRAM: { nil }) { updates.append($0) }

        monitor.refresh()
        precondition(monitor.cpuBreakdown == nil, "A single sample cannot produce a breakdown")
        monitor.refresh()
        precondition(monitor.cpuText == "16%")
        precondition(monitor.cpuBreakdown?.busyFraction == 0.158, "The CPU gauge uses unrounded busy time")
        precondition(monitor.cpuBreakdown.map { $0.wholePercentages == (11, 5, 84) } == true)
        precondition(monitor.cpuBreakdown?.userFraction == 0.104 && monitor.cpuBreakdown?.systemFraction == 0.054)
        monitor.refresh()
        precondition(monitor.cpuBreakdown.map { $0.wholePercentages == (5, 11, 84) } == true)
        precondition(updates == ["CPU — · RAM —", "CPU 16% · RAM —"], "The split can change without the readout changing")
        monitor.refresh()
        precondition(monitor.cpuBreakdown == nil, "Unchanged counters do not make a valid interval")
        monitor.refresh()
        monitor.refresh()
        precondition(monitor.cpuBreakdown == nil, "A failed sample breaks the interval")
        monitor.refresh()
        precondition(monitor.cpuBreakdown != nil)
        monitor.refreshAfterWake()
        precondition(monitor.cpuBreakdown == nil && monitor.cpuText == "—")
    }
}
