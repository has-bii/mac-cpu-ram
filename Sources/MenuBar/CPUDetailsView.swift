import AppKit

final class CPUDetailsView: NSView {
    private let rows = NSStackView()
    private let appsMessage = NSStackView()
    private let appsStatus = NSTextField(labelWithString: "Sampling…")
    private let emptyExplanation = NSTextField(labelWithString: "No identifiable apps used CPU in this sample.")
    private let breakdownStatus = NSTextField(labelWithString: "Sampling…")
    private let bar = CPUBar()
    private let legend = NSStackView()
    private let values = (0..<3).map { _ in NSTextField(labelWithString: "—") }

    init() {
        super.init(frame: .zero)
        let appsHeading = Self.label("Top Apps", size: 14, weight: .bold)
        let heading = NSStackView(views: [appsHeading, Self.label("% CPU", size: 11, color: .secondaryLabelColor)])
        appsHeading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        heading.distribution = .fill
        heading.alignment = .firstBaseline
        let explanation = Self.label("Share of the Mac’s total CPU capacity.", size: 11, color: .secondaryLabelColor)
        let breakdownHeading = Self.label("CPU Breakdown", size: 14, weight: .bold)
        let appsRule = NSBox()
        let breakdownRule = NSBox()
        for rule in [appsRule, breakdownRule] { rule.boxType = .separator }

        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 2
        appsStatus.font = .systemFont(ofSize: 13)
        emptyExplanation.font = .systemFont(ofSize: 11)
        emptyExplanation.textColor = .secondaryLabelColor
        appsMessage.orientation = .vertical
        appsMessage.alignment = .centerX
        appsMessage.spacing = 8
        appsMessage.addArrangedSubview(appsStatus)
        appsMessage.addArrangedSubview(emptyExplanation)
        breakdownStatus.font = .systemFont(ofSize: 13)
        breakdownStatus.textColor = .secondaryLabelColor

        legend.distribution = .fillEqually
        legend.spacing = 0
        for ((title, color), value) in zip(zip(["User", "System", "Idle"], CPUBar.colors), values) {
            let dot = Self.label("●", size: 9, color: color)
            dot.setAccessibilityElement(false)
            let name = Self.label(title, size: 11, weight: .medium, color: .secondaryLabelColor)
            value.font = .monospacedDigitSystemFont(ofSize: 17, weight: .medium)
            let labels = NSStackView(views: [name, value])
            labels.orientation = .vertical
            labels.alignment = .leading
            labels.spacing = 1
            let column = NSStackView(views: [dot, labels])
            column.alignment = .top
            column.spacing = 6
            legend.addArrangedSubview(column)
        }

        let fullWidth: [NSView] = [appsRule, heading, rows, breakdownRule, bar, legend]
        for view in fullWidth + [explanation, breakdownHeading, appsMessage, breakdownStatus] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate(fullWidth.flatMap { [
            $0.leadingAnchor.constraint(equalTo: leadingAnchor),
            $0.trailingAnchor.constraint(equalTo: trailingAnchor),
        ] } + [
            appsRule.topAnchor.constraint(equalTo: topAnchor),
            heading.topAnchor.constraint(equalTo: appsRule.bottomAnchor, constant: 9),
            explanation.leadingAnchor.constraint(equalTo: leadingAnchor),
            explanation.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5),
            rows.topAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 8),
            appsMessage.centerXAnchor.constraint(equalTo: centerXAnchor),
            appsMessage.centerYAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 53),
            breakdownRule.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 177),
            breakdownHeading.leadingAnchor.constraint(equalTo: leadingAnchor),
            breakdownHeading.topAnchor.constraint(equalTo: breakdownRule.bottomAnchor, constant: 9),
            bar.topAnchor.constraint(equalTo: breakdownHeading.bottomAnchor, constant: 11),
            bar.heightAnchor.constraint(equalToConstant: 9),
            legend.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 15),
            legend.bottomAnchor.constraint(equalTo: bottomAnchor),
            breakdownStatus.centerXAnchor.constraint(equalTo: centerXAnchor),
            breakdownStatus.centerYAnchor.constraint(equalTo: bar.bottomAnchor, constant: 17),
        ])
        renderApps(nil)
        renderBreakdown(nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func renderApps(_ apps: [AppCPUUsage]?) {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let hasRows = apps?.isEmpty == false
        rows.isHidden = !hasRows
        appsMessage.isHidden = hasRows
        appsStatus.stringValue = apps == nil ? "Sampling…" : "No active apps"
        appsStatus.font = .systemFont(ofSize: 13, weight: apps == nil ? .regular : .semibold)
        appsStatus.textColor = apps == nil ? .secondaryLabelColor : .labelColor
        emptyExplanation.isHidden = apps?.isEmpty != true
        let count = ProcessInfo.processInfo.processorCount
        for (index, app) in (apps ?? []).enumerated() {
            if index > 0 {
                let rule = NSBox()
                rule.boxType = .separator
                addAppRow(rule)
            }
            let name = Self.label(app.name, size: 13)
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let amount = NSTextField(labelWithString: String(format: "%.1f%%", locale: .current, app.share(ofLogicalCPUs: count)))
            amount.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            amount.setContentHuggingPriority(.required, for: .horizontal)
            let row = NSStackView(views: [name, amount])
            row.distribution = .fill
            row.alignment = .firstBaseline
            addAppRow(row)
        }
    }

    func renderBreakdown(_ breakdown: CPUBreakdown?) {
        bar.isHidden = breakdown == nil
        legend.isHidden = breakdown == nil
        breakdownStatus.isHidden = breakdown != nil
        guard let breakdown else { return }
        let percentages = breakdown.wholePercentages
        for (label, percentage) in zip(values, [percentages.user, percentages.system, percentages.idle]) {
            label.stringValue = "\(percentage)%"
        }
        bar.user = breakdown.userFraction
        bar.busy = min(1, breakdown.userFraction + breakdown.systemFraction)
        bar.needsDisplay = true
    }

    private func addAppRow(_ view: NSView) {
        rows.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
    }

    private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        return label
    }
}

private final class CPUBar: NSView {
    static let colors: [NSColor] = [
        appearanceColor(light: (10, 114, 226), dark: (100, 172, 255)),
        appearanceColor(light: (128, 92, 191), dark: (183, 153, 241)),
        appearanceColor(light: (216, 218, 226), dark: (84, 84, 93)),
    ]
    var user = 0.0
    var busy = 0.0

    private static func appearanceColor(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let (red, green, blue) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        track.addClip()
        for (start, end, color) in [(0, user, Self.colors[0]), (user, busy, Self.colors[1]), (busy, 1, Self.colors[2])] where end > start {
            color.setFill()
            NSBezierPath(rect: NSRect(x: bounds.width * start, y: 0, width: bounds.width * (end - start), height: bounds.height)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
