struct RAMMonitor {
    let sample: () -> Double?
    let render: (String) -> Void
    private var previous: String?

    init(sample: @escaping () -> Double?, render: @escaping (String) -> Void) {
        self.sample = sample
        self.render = render
    }

    mutating func refresh() {
        let percentage = sample().map { "\(Int($0.rounded()))%" } ?? "—"
        let text = "RAM \(percentage)"
        guard text != previous else { return }
        previous = text
        render(text)
    }
}
