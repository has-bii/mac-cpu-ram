@main
struct RAMMonitorTests {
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
        testAppCPUUsage()
        await testTopAppsRankIndependentlyWithTheSameCutoff()
        await testAppLaunchingDuringCollectionRanksInThatSample()
        await testDismissalCancelsTopAppsSampling()
        await testReopeningStartsFreshTopAppsSampling()
        await testWakingStartsFreshTopAppsSampling()
        print("RAMMonitor tests passed")
    }

    static func testRAMDetails() {
        let apps = (1...6).map { RunningApp(pid: Int32($0), name: "App \($0)", bundlePath: "/Applications/App\($0).app") }
        var monitor = RAMMonitor(sampleCPU: { nil }, sampleRAM: {
            RAMBreakdown(app: 400, wired: 200, compressed: 100, installed: 1_000)
        }) { _ in }
        monitor.refresh()
        precondition(monitor.ramText == "70%")

        precondition(monitor.ramBreakdown?.app == 400 && monitor.ramBreakdown?.wired == 200 && monitor.ramBreakdown?.compressed == 100)
        let helperBundle = "/Applications/App1.app/Contents/Frameworks/Helper.app"
        let helperExecutable = helperBundle + "/Contents/MacOS/Helper"
        let processes = apps.map { app in
            let attributionKey = ProcessAttributionKey(pid: app.pid, executablePath: app.bundlePath + "/Contents/MacOS/App")
            return ProcessFootprint(attributionKey: attributionKey, bytes: UInt64(app.pid) * 10)
        } + [
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 10, executablePath: helperExecutable), bytes: 80),
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 11, executablePath: "/Applications/App1.app.unrelated/Helper"), bytes: 9_000),
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 12, executablePath: "/usr/libexec/daemon"), bytes: 8_000),
        ]
        let helper = RunningApp(pid: 10, name: "Helper", bundlePath: helperBundle, executablePath: helperExecutable)
        let ranking = RAMMonitor.topApps(processes: processes, apps: apps + [helper])
        precondition(ranking.map(\.name) == ["App 1", "App 6", "App 5", "App 4", "App 3"])
        precondition(ranking.map(\.bytes) == [90, 60, 50, 40, 30])
        let nested = RunningApp(pid: 13, name: "Nested App", bundlePath: helperBundle,
                                executablePath: helperExecutable, isRegular: true)
        let relocatedExecutable = "/Volumes/Apps/Real.app/Contents/MacOS/Real"
        let relocated = RunningApp(pid: 14, name: "Relocated App", bundlePath: "/Applications/Alias.app",
                                   executablePath: relocatedExecutable)
        let knownProcesses = [
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 13, executablePath: helperExecutable), bytes: 20),
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 14, executablePath: relocatedExecutable), bytes: 10),
            ProcessFootprint(attributionKey: ProcessAttributionKey(pid: 14, executablePath: "/usr/libexec/unrelated"), bytes: 1_000),
        ]
        let knownRanking = RAMMonitor.topApps(processes: knownProcesses, apps: apps + [nested, relocated])
        precondition(knownRanking.map(\.name) == ["Nested App", "Relocated App"])
        precondition(knownRanking.map(\.bytes) == [20, 10])
        precondition(monitor.ramText == "70%", "Process attribution must not affect system totals")
    }

    static func testAppCPUUsage() {
        let apps = (1...6).map { RunningApp(pid: Int32($0), name: "App \($0)", bundlePath: "/Apps/\($0).app", isRegular: true) }
        let helperPath = "/Apps/1.app/Helpers/Worker.app"
        let helper = RunningApp(pid: 10, name: "Worker", bundlePath: helperPath, executablePath: helperPath + "/worker")
        func sample(_ step: UInt64, reused: Bool = false) -> [ProcessCPUTime] {
            apps.map { app in
                let attributionKey = ProcessAttributionKey(pid: app.pid, executablePath: app.bundlePath + "/binary")
                return ProcessCPUTime(attributionKey: attributionKey, startAbstime: 1, cpuTicks: UInt64(app.pid) * step * 100)
            } + [
                ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 10, executablePath: helperPath + "/worker"), startAbstime: 1, cpuTicks: step * 1_400),
                ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 11, executablePath: "/Apps/2.app/worker"), startAbstime: reused ? 2 : 1, cpuTicks: reused ? 9_000 : 10),
                ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 12, executablePath: "/usr/libexec/daemon"), startAbstime: 1, cpuTicks: step * 8_000),
            ]
        }
        var sampler = AppCPUSampler()
        let owners = apps + [helper]
        precondition(sampler.sample(sample(0), at: 1_000, apps: owners) == nil)
        let ranking = sampler.sample(sample(1, reused: true), at: 2_000, apps: owners)
        precondition(ranking?.map(\.name) == ["App 1", "App 6", "App 5", "App 4", "App 3"])
        precondition(ranking?.map(\.percentage) == [150, 60, 50, 40, 30])
        precondition(sampler.sample(sample(1), at: 2_000, apps: owners) == nil)
        precondition(sampler.sample(sample(1), at: 3_000, apps: owners)?.isEmpty == true)
        precondition(sampler.sample(nil, at: 4_000, apps: owners) == nil)
        precondition(sampler.sample(sample(2), at: 5_000, apps: owners) == nil)
        precondition(sampler.sample([], at: 6_000, apps: owners) == nil)
        precondition(sampler.sample(sample(1), at: 7_000, apps: owners) == nil)
        sampler.reset()
        precondition(sampler.sample(sample(2), at: 8_000, apps: owners) == nil, "Reset must discard the previous interval")
        precondition(sampler.sample(sample(3), at: 9_000, apps: owners)?.first?.percentage == 150)
        testAppCPULaunchSpike()
        testAppCPUHelperLaunch()
        testAppCPUPIDReuse()
        testAppCPULaunchBoundaries()
    }

    static func testAppCPULaunchSpike() {
        let steady = RunningApp(pid: 1, name: "Steady", bundlePath: "/Apps/Steady.app", isRegular: true)
        let launch = RunningApp(pid: 2, name: "Launch", bundlePath: "/Apps/Launch.app", isRegular: true)
        let before = ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 1, executablePath: steady.bundlePath + "/binary"), startAbstime: 100, cpuTicks: 400)
        let after = ProcessCPUTime(attributionKey: before.attributionKey, startAbstime: 100, cpuTicks: 410)
        let spike = ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 2, executablePath: launch.bundlePath + "/binary"), startAbstime: 1_050, cpuTicks: 900)
        var sampler = AppCPUSampler()

        precondition(sampler.sample([before], at: 1_000, apps: [steady]) == nil)
        let ranking = sampler.sample([after, spike], at: 2_000, apps: [steady, launch])
        precondition(ranking?.map(\.name) == ["Launch", "Steady"], "A launch spike must rank in its first interval")
        precondition(ranking?.map(\.percentage) == [90, 1])
    }

    static func testAppCPUHelperLaunch() {
        let app = RunningApp(pid: 1, name: "Owner", bundlePath: "/Apps/Owner.app", isRegular: true)
        let helperPath = app.bundlePath + "/Helpers/Worker.app"
        let helper = RunningApp(pid: 2, name: "Worker", bundlePath: helperPath, executablePath: helperPath + "/worker")
        let before = ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 1, executablePath: app.bundlePath + "/binary"), startAbstime: 100, cpuTicks: 500)
        let after = ProcessCPUTime(attributionKey: before.attributionKey, startAbstime: 100, cpuTicks: 1_100)
        let worker = ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: 2, executablePath: helperPath + "/worker"), startAbstime: 1_200, cpuTicks: 700)
        var sampler = AppCPUSampler()

        precondition(sampler.sample([before], at: 1_000, apps: [app]) == nil)
        let ranking = sampler.sample([after, worker], at: 2_000, apps: [app, helper])
        precondition(ranking?.map(\.name) == ["Owner"], "A new helper must rank under its owner")
        precondition(ranking?.map(\.percentage) == [130], "Combined App CPU Usage can exceed 100%")
    }

    static func testAppCPUPIDReuse() {
        let app = RunningApp(pid: 1, name: "App", bundlePath: "/Apps/App.app", isRegular: true)
        let attributionKey = ProcessAttributionKey(pid: app.pid, executablePath: app.bundlePath + "/binary")
        for oldTicks: UInt64 in [100, 800] {
            let old = ProcessCPUTime(attributionKey: attributionKey, startAbstime: 100, cpuTicks: oldTicks)
            let replacement = ProcessCPUTime(attributionKey: attributionKey, startAbstime: 1_100, cpuTicks: 400)
            let next = ProcessCPUTime(attributionKey: attributionKey, startAbstime: 1_100, cpuTicks: 450)
            var sampler = AppCPUSampler()

            precondition(sampler.sample([old], at: 1_000, apps: [app]) == nil)
            let ranking = sampler.sample([replacement], at: 2_000, apps: [app])
            precondition(ranking?.map(\.percentage) == [40], "A reused PID must count only the replacement's own CPU time")
            precondition(sampler.sample([next], at: 3_000, apps: [app])?.map(\.percentage) == [5])
        }
    }

    static func testAppCPULaunchBoundaries() {
        let app = RunningApp(pid: 1, name: "App", bundlePath: "/Apps/App.app", isRegular: true)
        func process(start: UInt64, ticks: UInt64) -> ProcessCPUTime {
            ProcessCPUTime(attributionKey: ProcessAttributionKey(pid: app.pid, executablePath: app.bundlePath + "/binary"), startAbstime: start, cpuTicks: ticks)
        }
        let cases: [(start: UInt64, ticks: UInt64, expected: [Double]?)] = [
            (0, 100, nil), (999, 100, nil), (1_000, 100, nil), (1_001, 100, [10]), (2_000, 0, []),
        ]
        for (start, ticks, expected) in cases {
            var sampler = AppCPUSampler()
            precondition(sampler.sample([], at: 1_000, apps: []) == nil)
            let ranking = sampler.sample([process(start: start, ticks: ticks)], at: 2_000, apps: [app])
            precondition(ranking?.map(\.percentage) == expected, "Unexpected ranking for launch tick \(start)")
        }

        var sampler = AppCPUSampler()
        precondition(sampler.sample([], at: 1_000, apps: []) == nil)
        precondition(sampler.sample([process(start: 2_001, ticks: 50)], at: 2_000, apps: [app]) == nil)
        let ranking = sampler.sample([process(start: 2_001, ticks: 200)], at: 3_000, apps: [app])
        precondition(ranking?.map(\.percentage) == [20], "A process observed after the boundary must count in the next interval")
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
