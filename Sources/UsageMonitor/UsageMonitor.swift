struct CPUTicks {
    let user: UInt32
    let system: UInt32
    let nice: UInt32
    let idle: UInt32

    func breakdown(since previous: CPUTicks) -> CPUBreakdown? {
        // Mach exports cumulative 32-bit counters that wrap independently.
        let user = UInt64(user &- previous.user) + UInt64(nice &- previous.nice)
        let system = UInt64(system &- previous.system)
        let idle = UInt64(idle &- previous.idle)
        guard user + system + idle > 0 else { return nil }
        return CPUBreakdown(user: user, system: system, idle: idle)
    }
}

struct CPUBreakdown {
    let user: UInt64
    let system: UInt64
    let idle: UInt64

    private var total: UInt64 { user + system + idle }
    var userFraction: Double { Double(user) / Double(total) }
    var systemFraction: Double { Double(system) / Double(total) }
    var busyFraction: Double { Double(user + system) / Double(total) }
    var busyPercentage: Int { Int(((user + system) * 100 + total / 2) / total) }

    var wholePercentages: (user: Int, system: Int, idle: Int) {
        let (userFloor, userRemainder) = (user * 100).quotientAndRemainder(dividingBy: total)
        let (systemFloor, systemRemainder) = (system * 100).quotientAndRemainder(dividingBy: total)
        // Allocate the rounded busy total to the larger remainder first; User wins ties.
        let extra = busyPercentage - Int(userFloor + systemFloor)
        let displayedUser = Int(userFloor) + (extra == 2 || (extra == 1 && userRemainder >= systemRemainder) ? 1 : 0)
        return (displayedUser, busyPercentage - displayedUser, 100 - busyPercentage)
    }
}

struct RAMBreakdown {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let installed: UInt64

    var usedBytes: UInt64 { app + wired + compressed }

    var percentage: Double? {
        guard installed > 0 else { return nil }
        return min(100 * Double(usedBytes) / Double(installed), 100)
    }
}

struct UsageMonitor {
    let sampleCPU: () -> CPUTicks?
    let sampleRAM: () -> RAMBreakdown?
    let render: (String) -> Void
    private(set) var cpuBreakdown: CPUBreakdown?
    private(set) var ramBreakdown: RAMBreakdown?
    private var baseline: CPUTicks?
    private var previous: String?
    private(set) var cpuText = "—"
    private(set) var ramText = "—"

    init(
        sampleCPU: @escaping () -> CPUTicks?,
        sampleRAM: @escaping () -> RAMBreakdown?,

        render: @escaping (String) -> Void
    ) {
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
        cpuBreakdown = baseline.flatMap { current?.breakdown(since: $0) }
        baseline = current
        cpuText = cpuBreakdown.map { "\($0.busyPercentage)%" } ?? "—"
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
