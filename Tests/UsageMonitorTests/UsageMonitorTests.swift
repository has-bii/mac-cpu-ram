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
        testLogicalCPUUsage()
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
        var monitor = UsageMonitor(sampleCPU: { nil }, sampleRAM: {
            RAMBreakdown(app: 400, wired: 200, compressed: 100, installed: 1_000)
        }) { _ in }
        monitor.refresh()
        precondition(monitor.ramText == "70%")

        precondition(monitor.ramBreakdown?.app == 400 && monitor.ramBreakdown?.wired == 200 && monitor.ramBreakdown?.compressed == 100)
        TopAppsRankingTests.testAppRAMUsage()
        precondition(monitor.ramText == "70%", "Process attribution must not affect system totals")
    }

    static func testLogicalCPUUsage() {
        func ticks(_ busy: UInt32, _ idle: UInt32) -> CPUTicks {
            CPUTicks(user: busy, system: 0, nice: 0, idle: idle)
        }
        let initial = [ticks(0, 0), ticks(0, 0)]
        let second = [ticks(1, 3), ticks(4, 0)]
        var samples: [[CPUTicks]?] = [
                    initial, second, second, [ticks(2, 6)], [ticks(2, 10)], nil, initial, second,
                    initial, second, initial, second,
                ]
        var monitor = UsageMonitor(sampleCPU: { nil }, sampleRAM: { nil }, sampleLogicalCPUs: { samples.removeFirst() }) { _ in }
        monitor.refresh()
        precondition(samples.count == 12, "Closed popover must not sample logical CPUs")
        monitor.refreshLogicalCPUs(reset: true)
        precondition(monitor.logicalCPUUsage == nil)
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == [25, 100])
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == nil, "Unchanged ticks are not a valid interval")
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == nil, "Changed layouts must not be compared")
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == [0])
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == nil)
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == nil, "A failed sample breaks the interval")
        monitor.refreshLogicalCPUs()
        precondition(monitor.logicalCPUUsage == [25, 100])
        for event in ["Reopening", "Waking"] {
            monitor.refreshLogicalCPUs(reset: true)
            precondition(monitor.logicalCPUUsage == nil, "\(event) must discard the previous baseline")
            monitor.refreshLogicalCPUs()
            precondition(monitor.logicalCPUUsage == [25, 100])
        }
    }
}
