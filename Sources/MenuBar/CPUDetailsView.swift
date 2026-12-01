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
        let heading = NSStackView(views: [appsHeading, Self.label("% CPU", size: 11, weight: .medium, color: UsagePopoverStyle.secondaryText)])
        appsHeading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        heading.distribution = .fill
        heading.alignment = .firstBaseline
        let explanation = Self.label("Share of the Mac’s total CPU capacity.", size: 11, color: UsagePopoverStyle.secondaryText)
        let breakdownHeading = Self.label("CPU Breakdown", size: 14, weight: .bold)
        let appsRule = UsagePopoverStyle.divider(UsagePopoverStyle.rule)
        let breakdownRule = UsagePopoverStyle.divider(UsagePopoverStyle.rule)

        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 0
        emptyExplanation.font = UsagePopoverStyle.font(11)
        emptyExplanation.textColor = UsagePopoverStyle.secondaryText
        appsMessage.orientation = .vertical
        appsMessage.alignment = .centerX
        appsMessage.spacing = 8
        appsMessage.addArrangedSubview(appsStatus)
        appsMessage.addArrangedSubview(emptyExplanation)
        breakdownStatus.font = UsagePopoverStyle.font(13)
        breakdownStatus.textColor = UsagePopoverStyle.secondaryText

        legend.distribution = .fillEqually
        legend.spacing = 0
        for ((title, color), value) in zip(zip(["User", "System", "Idle"], CPUBar.colors), values) {
            let dot = NSBox()
            dot.boxType = .custom
            dot.borderWidth = 0
            dot.fillColor = color
            dot.cornerRadius = 3.5
            dot.widthAnchor.constraint(equalToConstant: 7).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 7).isActive = true
            dot.setAccessibilityElement(false)
            let name = Self.label(title, size: 11, weight: .medium, color: UsagePopoverStyle.secondaryText)
            value.font = UsagePopoverStyle.font(17, .medium)
            value.textColor = UsagePopoverStyle.text
            let labels = NSStackView(views: [name, value])
            labels.orientation = .vertical
            labels.alignment = .leading
            labels.spacing = 1
            let column = NSView()
            for view in [dot, labels] {
                view.translatesAutoresizingMaskIntoConstraints = false
                column.addSubview(view)
            }
            NSLayoutConstraint.activate([
                dot.leadingAnchor.constraint(equalTo: column.leadingAnchor),
                dot.topAnchor.constraint(equalTo: column.topAnchor, constant: 4),
                labels.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
                labels.topAnchor.constraint(equalTo: column.topAnchor),
                labels.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            ])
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
            heading.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            explanation.leadingAnchor.constraint(equalTo: leadingAnchor),
            explanation.topAnchor.constraint(equalTo: topAnchor, constant: 33),
            rows.topAnchor.constraint(equalTo: topAnchor, constant: 54),
            appsMessage.centerXAnchor.constraint(equalTo: centerXAnchor),
            appsMessage.centerYAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 53),
            breakdownRule.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 177),
            breakdownHeading.leadingAnchor.constraint(equalTo: leadingAnchor),
            breakdownHeading.topAnchor.constraint(equalTo: breakdownRule.topAnchor, constant: 10),
            bar.topAnchor.constraint(equalTo: breakdownRule.topAnchor, constant: 39),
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
        appsStatus.font = UsagePopoverStyle.font(13, apps == nil ? .regular : .medium)
        appsStatus.textColor = apps == nil ? UsagePopoverStyle.secondaryText : UsagePopoverStyle.text
        emptyExplanation.isHidden = apps?.isEmpty != true
        let count = ProcessInfo.processInfo.processorCount
        for (index, app) in (apps ?? []).enumerated() {
            if index > 0 { addAppRow(UsagePopoverStyle.divider(UsagePopoverStyle.rowRule)) }
            let name = Self.label(app.name, size: 13)
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let amount = Self.label(String(format: "%.1f%%", locale: .current, app.share(ofLogicalCPUs: count)), size: 13)
            amount.setContentHuggingPriority(.required, for: .horizontal)
            let row = NSStackView(views: [name, amount])
            row.distribution = .fill
            row.alignment = .top
            row.heightAnchor.constraint(equalToConstant: 21).isActive = true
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

    private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = UsagePopoverStyle.text) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = UsagePopoverStyle.font(size, weight)
        label.textColor = color
        return label
    }
}

private final class CPUBar: NSView {
    static let colors: [NSColor] = [
        UsagePopoverStyle.color(0x0a72e2, 0x64acff),
        UsagePopoverStyle.color(0x805cbf, 0xb799f1),
        UsagePopoverStyle.color(0xd8dae2, 0x54545d),
    ]
    var user = 0.0
    var busy = 0.0


    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        track.addClip()
        let segments = [(0, user, Self.colors[0]), (user, busy, Self.colors[1]), (busy, 1, Self.colors[2])]
            .filter { $0.1 > $0.0 }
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
