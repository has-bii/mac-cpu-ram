@main
struct RAMMonitorTests {
    static func main() {
        assertUpdates(samples: [62.49, 62.5], expected: ["RAM 62%", "RAM 63%"])
        assertUpdates(samples: [nil, nil, 0, nil, 75], expected: ["RAM —", "RAM 0%", "RAM —", "RAM 75%"])
        assertUpdates(samples: [62.1, 62.4, 62.5, 63], expected: ["RAM 62%", "RAM 63%"])
        print("RAMMonitor tests passed")
    }

    private static func assertUpdates(samples: [Double?], expected: [String]) {
        var readings = samples.makeIterator()
        var updates: [String] = []
        var monitor = RAMMonitor(sample: { readings.next()! }, render: { updates.append($0) })
        for _ in samples { monitor.refresh() }
        if case .some = readings.next() { fatalError("Not all scripted samples were consumed") }
        precondition(updates == expected, "Expected \(expected), got \(updates)")
    }
}
