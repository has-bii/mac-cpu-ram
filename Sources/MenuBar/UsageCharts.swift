import AppKit

final class UsageGauge: NSView {
    private let track: NSColor
    private let value: NSTextField
    private let valueColor: NSColor
    private var fraction: Double?

    init(track: NSColor, valueSize: CGFloat, valueColor: NSColor = UsagePopoverStyle.text) {
        self.track = track
        self.valueColor = valueColor
        value = UsagePopoverStyle.label("—", size: valueSize, weight: .bold, color: UsagePopoverStyle.secondaryText)
        super.init(frame: .zero)
        value.translatesAutoresizingMaskIntoConstraints = false
        addSubview(value)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 86),
            heightAnchor.constraint(equalTo: widthAnchor),
            value.centerXAnchor.constraint(equalTo: centerXAnchor),
            value.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func render(fraction: Double?, text: String) {
        self.fraction = fraction
        value.stringValue = text
        value.textColor = fraction == nil ? UsagePopoverStyle.secondaryText : valueColor
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4))
        ring.lineWidth = 8
        track.setStroke()
        ring.stroke()
        guard let fraction, fraction > 0 else { return }
        UsagePopoverStyle.usageFill.setStroke()
        if fraction >= 1 {
            ring.stroke()
        } else {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: bounds.width / 2 - 4,
                          startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            arc.lineWidth = 8
            arc.lineCapStyle = .round
            arc.stroke()
        }
    }
}

final class UsageBreakdownBar: NSView {
    var stops: [(endFraction: Double, color: NSColor)] = [] {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let radius = bounds.height / 2
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).addClip()
        let segments = zip([0] + stops.map(\.endFraction), stops)
            .map { (start: $0.0, end: $0.1.endFraction, color: $0.1.color) }
            .filter { $0.end > $0.start }
        for (start, end, color) in segments {
            color.setFill()
            NSRect(x: bounds.width * start, y: 0, width: bounds.width * (end - start), height: bounds.height).fill()
        }
        UsagePopoverStyle.surface.setFill()
        for ((start, end, _), (_, nextEnd, _)) in zip(segments, segments.dropFirst()) {
            // Bound the gap so a very small but nonzero segment remains visible.
            let halfGap = min(0.75, bounds.width * min(end - start, nextEnd - end) / 4)
            NSRect(x: bounds.width * end - halfGap, y: 0, width: 2 * halfGap, height: bounds.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
