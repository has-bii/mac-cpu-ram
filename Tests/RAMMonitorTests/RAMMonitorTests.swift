@main
struct RAMMonitorTests {
    static func main() {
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
        var monitor = RAMMonitor(sampleCPU: { cpu.removeFirst() }, sampleRAM: sampleRAM) {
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
        print("RAMMonitor tests passed")
    }

    static func testRAMDetails() {
        let apps = (1...6).map { RunningApp(pid: Int32($0), name: "App \($0)", path: "/Applications/App\($0).app") }
        var monitor = RAMMonitor(sampleCPU: { nil }, sampleRAM: {
            RAMBreakdown(app: 400, wired: 200, compressed: 100, installed: 1_000)
        }) { _ in }
        monitor.refresh()
        precondition(monitor.ramText == "70%")

        precondition(monitor.ramBreakdown?.app == 400 && monitor.ramBreakdown?.wired == 200 && monitor.ramBreakdown?.compressed == 100)
        let processes = apps.map { ProcessFootprint(pid: $0.pid, path: "\($0.path)/Contents/MacOS/App", bytes: UInt64($0.pid) * 10) } + [
            ProcessFootprint(pid: 10, path: "/Applications/App1.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", bytes: 80),
            ProcessFootprint(pid: 11, path: "/Applications/App1.app.unrelated/Helper", bytes: 9_000),
            ProcessFootprint(pid: 12, path: "/usr/libexec/daemon", bytes: 8_000),
        ]
        let helper = RunningApp(pid: 10, name: "Helper", path: "/Applications/App1.app/Contents/Frameworks/Helper.app",
                                executable: processes[6].path)
        let ranking = RAMMonitor.topApps(processes: processes, apps: apps + [helper])
        precondition(ranking.map(\.name) == ["App 1", "App 6", "App 5", "App 4", "App 3"])
        precondition(ranking.map(\.bytes) == [90, 60, 50, 40, 30])
        let nested = RunningApp(pid: 13, name: "Nested App", path: helper.path, executable: processes[6].path, isRegular: true)
        let relocated = RunningApp(pid: 14, name: "Relocated App", path: "/Applications/Alias.app", executable: "/Volumes/Apps/Real.app/Contents/MacOS/Real")
        let knownProcesses = [
            ProcessFootprint(pid: 13, path: processes[6].path, bytes: 20),
            ProcessFootprint(pid: 14, path: "/Volumes/Apps/Real.app/Contents/MacOS/Real", bytes: 10),
            ProcessFootprint(pid: 14, path: "/usr/libexec/unrelated", bytes: 1_000),
        ]
        let knownRanking = RAMMonitor.topApps(processes: knownProcesses, apps: apps + [nested, relocated])
        precondition(knownRanking.map(\.name) == ["Nested App", "Relocated App"])
        precondition(knownRanking.map(\.bytes) == [20, 10])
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
        var monitor = RAMMonitor(sampleCPU: { nil }, sampleRAM: { nil }, sampleLogicalCPUs: { samples.removeFirst() }) { _ in }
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
