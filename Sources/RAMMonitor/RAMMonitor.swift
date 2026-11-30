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

struct RAMMonitor {
    let sampleCPU: () -> CPUTicks?
    let sampleRAM: () -> Double?
    let render: (String) -> Void
    private var baseline: CPUTicks?
    private var previous: String?
    private(set) var cpuText = "—"
    private(set) var ramText = "—"

    init(sampleCPU: @escaping () -> CPUTicks?, sampleRAM: @escaping () -> Double?, render: @escaping (String) -> Void) {
        self.sampleCPU = sampleCPU
        self.sampleRAM = sampleRAM
        self.render = render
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
        ramText = Self.percentage(sampleRAM())
        let text = "CPU \(cpuText) · RAM \(ramText)"
        guard text != previous else { return }
        previous = text
        render(text)
    }

    private static func percentage(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}
