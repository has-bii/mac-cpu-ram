struct CPUTicks {
    let user: UInt32
    let system: UInt32
    let nice: UInt32
    let idle: UInt32

    func usage(since previous: CPUTicks) -> Double? {
        // Mach exports cumulative 32-bit counters that wrap independently.
        let busy = Double(user &- previous.user) + Double(system &- previous.system) + Double(nice &- previous.nice)
        let total = busy + Double(idle &- previous.idle)
        return total > 0 ? 100 * busy / total : nil
    }
}

struct RAMBreakdown {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let installed: UInt64

    var percentage: Double? {
        guard installed > 0 else { return nil }
        return min(100 * Double(app + wired + compressed) / Double(installed), 100)
    }
}

struct ProcessAttributionKey: Sendable {
    let pid: Int32
    let executablePath: String
}

struct RunningApp: Sendable {
    let pid: Int32
    let name: String
    let bundlePath: String
    var executablePath: String? = nil
    var isRegular = false

    static func owner(of process: ProcessAttributionKey, among apps: [RunningApp]) -> RunningApp? {
        let direct = apps.first { $0.pid == process.pid && $0.executablePath == process.executablePath }
        if let direct, direct.isRegular { return direct }
        let enclosing = apps.filter { process.executablePath.hasPrefix($0.bundlePath + "/") }
        // A nested foreground app owns its own helpers; background bundles typically belong to the enclosing app.
        return enclosing.filter(\.isRegular).max { $0.bundlePath.count < $1.bundlePath.count }
            ?? enclosing.min { $0.bundlePath.count < $1.bundlePath.count }
            ?? direct
    }
}

private struct AppUsageRanking {
    private let apps: [RunningApp]
    private var totals: [String: (name: String, amount: UInt64)] = [:]

    init(apps: [RunningApp]) {
        self.apps = apps
    }

    mutating func add(_ amount: UInt64, for process: ProcessAttributionKey) {
        guard amount > 0, let owner = RunningApp.owner(of: process, among: apps) else { return }
        totals[owner.bundlePath] = (owner.name, (totals[owner.bundlePath]?.amount ?? 0) + amount)
    }

    func topApps() -> [(name: String, amount: UInt64)] {
        totals.sorted { lhs, rhs in
            if lhs.value.amount != rhs.value.amount { return lhs.value.amount > rhs.value.amount }
            if lhs.value.name != rhs.value.name { return lhs.value.name < rhs.value.name }
            return lhs.key < rhs.key
        }.prefix(5).map(\.value)
    }
}

struct ProcessFootprint: Sendable {
    let attributionKey: ProcessAttributionKey
    let bytes: UInt64
}

struct AppFootprint: Sendable {
    let name: String
    let bytes: UInt64
}

struct ProcessCPUTime: Sendable {
    let attributionKey: ProcessAttributionKey
    let startAbstime: UInt64
    let cpuTicks: UInt64
}

struct AppCPUUsage: Sendable {
    let name: String
    let percentage: Double
}

struct AppCPUSampler: Sendable {
    private var baseline: (uptime: UInt64, processes: [Int32: ProcessCPUTime])?

    mutating func reset() { baseline = nil }

    // nil means no valid interval; an empty ranking means no apps used measurable CPU.
    mutating func sample(_ processes: [ProcessCPUTime]?, at uptime: UInt64, apps: [RunningApp]) -> [AppCPUUsage]? {
        let previous = baseline
        baseline = processes.map { processes in
            // Ignore unknown starts and any starts inconsistent with the sample cutoff.
            let started = processes.lazy.filter { $0.startAbstime > 0 && $0.startAbstime <= uptime }
            return (uptime, Dictionary(started.map { ($0.attributionKey.pid, $0) }, uniquingKeysWith: { _, last in last }))
        }
        guard let baseline, let previous, uptime > previous.uptime else { return nil }
        let elapsed = Double(uptime - previous.uptime)
        var ranking = AppUsageRanking(apps: apps)
        var hasMeasuredProcess = false
        for process in baseline.processes.values {
            let time: UInt64
            if let old = previous.processes[process.attributionKey.pid], old.startAbstime == process.startAbstime {
                guard process.cpuTicks >= old.cpuTicks else { continue }
                time = process.cpuTicks - old.cpuTicks
            } else {
                guard process.startAbstime > previous.uptime else { continue }
                time = process.cpuTicks
            }
            hasMeasuredProcess = true
            ranking.add(time, for: process.attributionKey)
        }
        guard hasMeasuredProcess else { return nil }
        return ranking.topApps().map { AppCPUUsage(name: $0.name, percentage: 100 * Double($0.amount) / elapsed) }
    }
}

struct RAMMonitor {
    let sampleCPU: () -> CPUTicks?
    let sampleRAM: () -> RAMBreakdown?
    let render: (String) -> Void
    private let sampleLogicalCPUs: () -> [CPUTicks]?
    private var logicalBaseline: [CPUTicks]?
    private(set) var logicalCPUUsage: [Double]?
    private(set) var ramBreakdown: RAMBreakdown?
    private var baseline: CPUTicks?
    private var previous: String?
    private(set) var cpuText = "—"
    private(set) var ramText = "—"

    init(
        sampleCPU: @escaping () -> CPUTicks?,
        sampleRAM: @escaping () -> RAMBreakdown?,
        sampleLogicalCPUs: @escaping () -> [CPUTicks]? = { nil },
        render: @escaping (String) -> Void
    ) {
        self.sampleCPU = sampleCPU
        self.sampleRAM = sampleRAM
        self.sampleLogicalCPUs = sampleLogicalCPUs
        self.render = render
    }

    mutating func refreshLogicalCPUs(reset: Bool = false) {
        let previous = reset ? nil : logicalBaseline
        let current = sampleLogicalCPUs()
        logicalBaseline = current
        logicalCPUUsage = nil
        guard let previous, let current, !current.isEmpty, previous.count == current.count else { return }
        let usage = zip(current, previous).compactMap { $0.usage(since: $1) }
        if usage.count == current.count { logicalCPUUsage = usage }
    }


    static func topApps(processes: [ProcessFootprint], apps: [RunningApp]) -> [AppFootprint] {
        var ranking = AppUsageRanking(apps: apps)
        for process in processes {
            ranking.add(process.bytes, for: process.attributionKey)
        }
        return ranking.topApps().map { AppFootprint(name: $0.name, bytes: $0.amount) }
    }

    mutating func refreshAfterWake() {
        baseline = nil
        refresh()
    }

    mutating func refresh() {
        let current = sampleCPU()
        let cpu = baseline.flatMap { current?.usage(since: $0) }
        baseline = current
        cpuText = Self.percentage(cpu)
        ramBreakdown = sampleRAM()
        ramText = Self.percentage(ramBreakdown?.percentage)
        let text = "CPU \(cpuText) · RAM \(ramText)"
        guard text != previous else { return }
        previous = text
        render(text)
    }

    private static func percentage(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}
