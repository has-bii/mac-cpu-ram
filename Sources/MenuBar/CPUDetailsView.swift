import AppKit

final class CPUDetailsView: NSView {
    private typealias Style = UsagePopoverStyle
    private static let colors = [Style.usageFill, Style.color(0x805cbf, 0xb799f1), Style.cpuTrack]
    private let gauge = UsageGauge(track: Style.cpuTrack, valueSize: 24)
    private let usageContext = Style.label("Sampling…", size: 12, weight: .medium, color: Style.secondaryText)
    private let rows = NSStackView()
    private let appsMessage = NSStackView()
    private let appsStatus = NSTextField(labelWithString: "Sampling…")
    private let emptyExplanation = NSTextField(labelWithString: "No identifiable apps used CPU in this sample.")
    private let breakdownStatus = NSTextField(labelWithString: "Sampling…")
    private let bar = UsageBreakdownBar()
    private let legend = NSStackView()
    private let values = (0..<3).map { _ in NSTextField(labelWithString: "—") }

    init() {
        super.init(frame: .zero)
        let usageHeading = Style.label("Overall CPU Usage", size: 15, weight: .bold)
        let appsHeading = Style.label("Top Apps", size: 14, weight: .bold)
        let heading = NSStackView(views: [appsHeading, Style.label("% CPU", size: 11, weight: .medium, color: Style.secondaryText)])
        appsHeading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        heading.distribution = .fill
        heading.alignment = .firstBaseline
        let explanation = Style.label("Share of the Mac’s total CPU capacity.", size: 11, color: Style.secondaryText)
        let breakdownHeading = Style.label("CPU Breakdown", size: 14, weight: .bold)
        let appsRule = Style.divider(Style.rule)
        let breakdownRule = Style.divider(Style.rule)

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
        for ((title, color), value) in zip(zip(["User", "System", "Idle"], Self.colors), values) {
            let dot = NSBox()
            dot.boxType = .custom
            dot.borderWidth = 0
            dot.fillColor = color
            dot.cornerRadius = 3.5
            dot.widthAnchor.constraint(equalToConstant: 7).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 7).isActive = true
            dot.setAccessibilityElement(false)
            let name = Style.label(title, size: 11, weight: .medium, color: Style.secondaryText)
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
        for view in fullWidth + [gauge, usageHeading, usageContext, explanation, breakdownHeading, appsMessage, breakdownStatus] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate(fullWidth.flatMap { [
            $0.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.contentInset),
            $0.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Style.contentInset),
        ] } + [
            gauge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.gaugeLeading),
            gauge.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            usageHeading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.summaryLeading),
            usageHeading.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 43),
            usageContext.leadingAnchor.constraint(equalTo: usageHeading.leadingAnchor),
            usageContext.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: 62),
            appsRule.topAnchor.constraint(equalTo: topAnchor, constant: 96),
            heading.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 10),
            explanation.leadingAnchor.constraint(equalTo: appsRule.leadingAnchor),
            explanation.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 33),
            rows.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 54),
            appsMessage.centerXAnchor.constraint(equalTo: centerXAnchor),
            appsMessage.centerYAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 53),
            breakdownRule.topAnchor.constraint(equalTo: appsRule.topAnchor, constant: 177),
            breakdownHeading.leadingAnchor.constraint(equalTo: breakdownRule.leadingAnchor),
            breakdownHeading.topAnchor.constraint(equalTo: breakdownRule.topAnchor, constant: 10),
            bar.topAnchor.constraint(equalTo: breakdownRule.topAnchor, constant: 39),
            bar.heightAnchor.constraint(equalToConstant: 9),
            legend.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 15),

            breakdownStatus.centerXAnchor.constraint(equalTo: centerXAnchor),
            breakdownStatus.centerYAnchor.constraint(equalTo: bar.bottomAnchor, constant: 17),
        ])
        renderApps(nil)
        renderUsage(nil, text: "—")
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
            let name = Style.label(app.name, size: 13)
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let amount = Style.label(String(format: "%.1f%%", locale: .current, app.share(ofLogicalCPUs: count)), size: 13)
            amount.setContentHuggingPriority(.required, for: .horizontal)
            let row = NSStackView(views: [name, amount])
            row.distribution = .fill
            row.alignment = .top
            row.heightAnchor.constraint(equalToConstant: 21).isActive = true
            addAppRow(row)
        }
    }

    func renderUsage(_ breakdown: CPUBreakdown?, text: String) {
        gauge.render(fraction: breakdown?.busyFraction, text: text)
        usageContext.stringValue = breakdown == nil ? "Sampling…" : "Across all logical CPUs"
        bar.isHidden = breakdown == nil
        legend.isHidden = breakdown == nil
        breakdownStatus.isHidden = breakdown != nil
        guard let breakdown else { return }
        let percentages = breakdown.wholePercentages
        for (label, percentage) in zip(values, [percentages.user, percentages.system, percentages.idle]) {
            label.stringValue = "\(percentage)%"
        }
        bar.stops = Array(zip([breakdown.userFraction, breakdown.busyFraction, 1], Self.colors))
    }

    private func addAppRow(_ view: NSView) {
        rows.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
    }
}
