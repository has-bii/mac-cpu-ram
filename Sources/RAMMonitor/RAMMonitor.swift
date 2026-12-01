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

struct RunningApp: Sendable {
    let pid: Int32
    let name: String
    let path: String
    var executable: String? = nil
    var isRegular = false

    static func owner(pid: Int32, executable: String, among apps: [RunningApp]) -> RunningApp? {
        let direct = apps.first { $0.pid == pid && $0.executable == executable }
        if let direct, direct.isRegular { return direct }
        let enclosing = apps.filter { executable.hasPrefix($0.path + "/") }
        // A nested foreground app owns its own helpers; background bundles typically belong to the enclosing app.
        return enclosing.filter(\.isRegular).max { $0.path.count < $1.path.count }
            ?? enclosing.min { $0.path.count < $1.path.count }
            ?? direct
    }
}

struct ProcessFootprint: Sendable {
    let pid: Int32
    let path: String
    let bytes: UInt64
}

struct AppFootprint: Sendable {
    let name: String
    let bytes: UInt64
}

struct ProcessCPUTime: Sendable {
    let pid: Int32
    let path: String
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
            // A scan can observe launches after its timestamp; leave those for the next interval.
            let started = processes.lazy.filter { $0.startAbstime > 0 && $0.startAbstime <= uptime }
            return (uptime, Dictionary(started.map { ($0.pid, $0) }, uniquingKeysWith: { _, last in last }))
        }
        guard let baseline, let previous, uptime > previous.uptime else { return nil }
        let elapsed = Double(uptime - previous.uptime)
        var totals: [String: (name: String, time: UInt64)] = [:]
        var hasMeasuredProcess = false
        for process in baseline.processes.values {
            let time: UInt64
            if let old = previous.processes[process.pid], old.startAbstime == process.startAbstime {
                guard process.cpuTicks >= old.cpuTicks else { continue }
                time = process.cpuTicks - old.cpuTicks
            } else {
                guard process.startAbstime > previous.uptime else { continue }
                time = process.cpuTicks
            }
            hasMeasuredProcess = true
            guard time > 0,
                  let owner = RunningApp.owner(pid: process.pid, executable: process.path, among: apps) else { continue }
            totals[owner.path] = (owner.name, (totals[owner.path]?.time ?? 0) + time)
        }
        guard hasMeasuredProcess else { return nil }
        return totals.sorted { lhs, rhs in
            if lhs.value.time != rhs.value.time { return lhs.value.time > rhs.value.time }
            if lhs.value.name != rhs.value.name { return lhs.value.name < rhs.value.name }
            return lhs.key < rhs.key
        }.prefix(5).map { AppCPUUsage(name: $0.value.name, percentage: 100 * Double($0.value.time) / elapsed) }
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
        var totals: [String: AppFootprint] = [:]
        for process in processes where process.bytes > 0 {
            guard let owner = RunningApp.owner(pid: process.pid, executable: process.path, among: apps) else { continue }
            totals[owner.path] = AppFootprint(name: owner.name, bytes: (totals[owner.path]?.bytes ?? 0) + process.bytes)
        }
        let sorted = totals.sorted { lhs, rhs in
            if lhs.value.bytes != rhs.value.bytes { return lhs.value.bytes > rhs.value.bytes }
            if lhs.value.name != rhs.value.name { return lhs.value.name < rhs.value.name }
            return lhs.key < rhs.key
        }
        return sorted.prefix(5).map(\.value)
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
