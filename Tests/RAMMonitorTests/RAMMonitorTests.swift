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
        var updates: [String] = []
        var monitor = RAMMonitor(sampleCPU: { cpu.removeFirst() }, sampleRAM: { ram.removeFirst() }) {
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
        print("RAMMonitor tests passed")
    }
}
