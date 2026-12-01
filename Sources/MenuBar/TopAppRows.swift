import AppKit

final class TopAppRows: NSStackView {
    enum Kind { case cpu, ram }
    private typealias Style = UsagePopoverStyle
    private typealias Slot = (row: NSStackView, separator: NSView?, name: NSTextField, amount: NSTextField)
    private let kind: Kind
    private var slots: [Slot] = []
    private var attachedCount = 0

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func render(_ entries: [(name: String, amount: String)]) {
        isHidden = entries.isEmpty
        guard !isHidden else { return }

        while attachedCount > entries.count {
            attachedCount -= 1
            let slot = slots[attachedCount]
            slot.row.removeFromSuperview()
            slot.separator?.removeFromSuperview()
        }
        while attachedCount < entries.count {
            if attachedCount == slots.count { slots.append(makeSlot(hasSeparator: attachedCount > 0)) }
            let slot = slots[attachedCount]
            if let separator = slot.separator { attach(separator) }
            attach(slot.row)
            attachedCount += 1
        }

        for (slot, entry) in zip(slots, entries) {
            if slot.name.stringValue != entry.name {
                slot.name.stringValue = entry.name
                if kind == .ram { slot.name.toolTip = entry.name }
            }
            if slot.amount.stringValue != entry.amount { slot.amount.stringValue = entry.amount }
        }
    }

    private func makeSlot(hasSeparator: Bool) -> Slot {
        let name = Style.label("", size: 13)
        name.lineBreakMode = .byTruncatingTail
        let amount = Style.label("", size: 13)
        let row = NSStackView(views: [name, amount])
        row.distribution = .fill
        row.heightAnchor.constraint(equalToConstant: 21).isActive = true
        switch kind {
        case .cpu:
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            amount.setContentHuggingPriority(.required, for: .horizontal)
            row.alignment = .top
        case .ram:
            name.widthAnchor.constraint(equalToConstant: 166).isActive = true
            amount.alignment = .right
            row.spacing = 0
            row.alignment = .centerY
        }
        return (row, hasSeparator ? Style.divider(Style.rowRule) : nil, name, amount)
    }

    private func attach(_ view: NSView) {
        addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
}
