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

struct UsageMonitor {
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
