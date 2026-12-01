import AppKit

final class RAMDetailsView: NSView {
    private typealias Style = UsagePopoverStyle
    private static let track = Style.color(0xd8dfea, 0x52565f)
    private static let categories: [(name: String, bytes: KeyPath<RAMBreakdown, UInt64>, color: NSColor)] = [
        ("App", \.app, Style.usageFill),
        ("Wired", \.wired, Style.color(0x7652b5, 0xb598ed)),
        ("Compressed", \.compressed, Style.color(0x087e70, 0x57c6b0)),
    ]
    private let gauge = UsageGauge(track: track, valueSize: 19, valueColor: Style.secondaryText)
    private let caption = Style.label("Overall RAM Usage", size: 12, weight: .medium, color: Style.secondaryText)
    private lazy var captionBaseline = caption.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 36)
    private let amount = Style.label("", size: 33, weight: .bold)
    private let installed = Style.label("", size: 12, weight: .medium, color: Style.secondaryText)
    private let unavailable = Style.label("Reading unavailable", size: 15, weight: .medium, color: Style.secondaryText)
    private let appsColumn = Style.label("Memory Footprint", size: 11, weight: .medium, color: Style.secondaryText)
    private let appsStatus = Style.label("Sampling…", size: 13, color: Style.secondaryText)
    private let rows = NSStackView()
    private let bar = UsageBreakdownBar()
    private let dots = categories.map { _ in NSBox() }
    private let values = categories.map { _ in Style.label("—", size: 17, weight: .medium) }
    private let breakdownNote = Style.label("", size: 10.5, color: Style.secondaryText)
    private let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    init() {
        super.init(frame: .zero)
        let appsRule = Style.divider(Style.rule)
        let breakdownRule = Style.divider(Style.rule)
        let appsHeading = Style.label("Top Apps", size: 15, weight: .bold)
        let breakdownHeading = Style.label("RAM Breakdown", size: 15, weight: .bold)
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 0

        let fullWidth: [NSView] = [appsRule, rows, breakdownRule, bar]
        let summary: [NSView] = [caption, amount, installed, unavailable]
        for view in fullWidth + summary + [gauge, appsHeading, appsColumn, appsStatus, breakdownHeading, breakdownNote] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate(fullWidth.flatMap { [
            $0.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.contentInset),
            $0.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Style.contentInset),
        ] } + summary.flatMap { [
            $0.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.summaryLeading),
            $0.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Style.contentInset),
        ] } + [
            gauge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.gaugeLeading),
            gauge.topAnchor.constraint(equalTo: topAnchor, constant: 13),
            captionBaseline,
            amount.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 68),
            installed.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 84),
            unavailable.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 72),
            appsRule.topAnchor.constraint(equalTo: topAnchor, constant: 115),
            appsHeading.leadingAnchor.constraint(equalTo: appsRule.leadingAnchor),
            appsHeading.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 134),
            appsColumn.trailingAnchor.constraint(equalTo: appsRule.trailingAnchor),
            appsColumn.firstBaselineAnchor.constraint(equalTo: appsHeading.firstBaselineAnchor),
            appsStatus.leadingAnchor.constraint(equalTo: appsRule.leadingAnchor),
            appsStatus.topAnchor.constraint(equalTo: topAnchor, constant: 145),
            rows.topAnchor.constraint(equalTo: topAnchor, constant: 142),
            breakdownRule.topAnchor.constraint(equalTo: topAnchor, constant: 259),
            breakdownHeading.leadingAnchor.constraint(equalTo: breakdownRule.leadingAnchor),
            breakdownHeading.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 278),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 293),
            bar.heightAnchor.constraint(equalToConstant: 8),
            breakdownNote.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            breakdownNote.topAnchor.constraint(equalTo: topAnchor, constant: 359),
        ])
        for (index, category) in Self.categories.enumerated() {
            let dot = dots[index]
            dot.boxType = .custom
            dot.borderWidth = 0
            dot.cornerRadius = 3.5
            dot.setAccessibilityElement(false)
            let name = Style.label(category.name, size: 12, weight: .medium, color: Style.secondaryText)
            let value = values[index]
            for view in [dot, name, value] {
                view.translatesAutoresizingMaskIntoConstraints = false
                addSubview(view)
            }
            NSLayoutConstraint.activate([
                dot.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: CGFloat(index) * 81),
                dot.centerYAnchor.constraint(equalTo: name.centerYAnchor),
                dot.widthAnchor.constraint(equalToConstant: 7),
                dot.heightAnchor.constraint(equalTo: dot.widthAnchor),
                name.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
                name.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 323),
                value.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                value.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 344),
            ])
        }
        renderUsage(nil, text: "—")
        renderApps(nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func renderApps(_ apps: [AppFootprint]?) {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let hasRows = apps?.isEmpty == false
        appsColumn.isHidden = !hasRows
        appsStatus.isHidden = hasRows
        appsStatus.stringValue = apps == nil ? "Sampling…" : "No app footprints available"
        for (index, app) in (apps ?? []).enumerated() {
            if index > 0 { addRow(Style.divider(Style.rowRule)) }
            let name = Style.label(app.name, size: 13)
            name.lineBreakMode = .byTruncatingTail
            name.widthAnchor.constraint(equalToConstant: 166).isActive = true
            name.toolTip = app.name
            let footprint = Style.label(formatBytes(app.bytes), size: 13)
            footprint.alignment = .right
            let row = NSStackView(views: [name, footprint])
            row.spacing = 0
            row.distribution = .fill
            row.alignment = .centerY
            row.heightAnchor.constraint(equalToConstant: 21).isActive = true
            addRow(row)
        }
    }

    func renderUsage(_ breakdown: RAMBreakdown?, text: String) {
        let percentage = breakdown?.percentage
        let reading = percentage == nil ? nil : breakdown
        let hasReading = reading != nil
        gauge.render(fraction: percentage.map { $0 / 100 }, text: text)
        captionBaseline.constant = hasReading ? 36 : 49
        amount.isHidden = !hasReading
        installed.isHidden = !hasReading
        unavailable.isHidden = hasReading
        breakdownNote.isHidden = !hasReading
        for (index, category) in Self.categories.enumerated() {
            dots[index].fillColor = hasReading ? category.color : Self.track
            let text = reading.map { formatBytes($0[keyPath: category.bytes]) } ?? "—"
            let value = values[index]
            value.textColor = hasReading ? Style.text : Style.secondaryText
            setAmount(text, in: value, font: Style.font(17, .medium), maxWidth: 73)
        }
        bar.stops = [(1, Self.track)]
        guard let breakdown = reading else { return }

        let used = breakdown.usedBytes
        let total = formatBytes(used)
        setAmount(total, in: amount, font: Style.font(33, .bold), maxWidth: 142)
        installed.stringValue = "of \(formatBytes(breakdown.installed)) installed"
        breakdownNote.stringValue = "Breakdown of the \(total) used."

        guard used > 0 else { return }
        var end: UInt64 = 0
        bar.stops = Self.categories.map { category in
            end += breakdown[keyPath: category.bytes]
            return (Double(end) / Double(used), category.color)
        }
    }

    private func addRow(_ row: NSView) {
        rows.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
    }

    private func setAmount(_ text: String, in label: NSTextField, font: NSFont, maxWidth: CGFloat) {
        label.stringValue = text
        label.font = font
        let width = label.intrinsicContentSize.width
        if width > maxWidth {
            label.font = NSFont(descriptor: font.fontDescriptor, size: font.pointSize * maxWidth / width)
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        byteFormatter.string(fromByteCount: Int64(clamping: bytes))
    }
}
