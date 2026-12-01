import AppKit

/// Colors and typography from the light and dark Usage Popover references.
enum UsagePopoverStyle {
    static let surface = color(0xf8f8fa, 0x242427)
    static let border = color(0xcacbd0, 0x535359)
    static let text = color(0x17171a, 0xf4f4f6)
    static let secondaryText = color(0x595c65, 0xadb0bb)
    static let rule = color(0xd7d8df, 0x46464d)
    static let rowRule = color(0xe5e5eb, 0x38383e)
    static let tabTrack = color(0xe8e8ed, 0x343439)
    static let selectedTab = color(0xffffff, 0x55555e)
    static let tabBorder = color(0xd3d4da, 0x6a6b75)
    static let usageFill = color(0x0a72e2, 0x64acff)
    static let cpuTrack = color(0xd8dae2, 0x54545d)

    static let contentInset: CGFloat = 18
    static let gaugeLeading: CGFloat = 33
    static let summaryLeading: CGFloat = 140

    static func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let name = weight == .bold ? "HelveticaNeue-Bold" : weight == .medium ? "HelveticaNeue-Medium" : "HelveticaNeue"
        return NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    @MainActor
    static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Self.text) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font(size, weight)
        label.textColor = color
        return label
    }

    @MainActor
    static func divider(_ color: NSColor) -> NSView {
        let rule = NSBox()
        rule.boxType = .custom
        rule.borderWidth = 0
        rule.fillColor = color
        rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return rule
    }
}

final class UsagePopoverSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        UsagePopoverStyle.surface.setFill()
        dirtyRect.fill()
        UsagePopoverStyle.border.setStroke()
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 19, yRadius: 19)
        outline.lineWidth = 1
        outline.stroke()
    }
}

final class UsageTabSelector: NSSegmentedControl {
    override func draw(_ dirtyRect: NSRect) {
        UsagePopoverStyle.tabTrack.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        for index in 0..<segmentCount {
            let isSelected = index == selectedSegment
            let segment = NSRect(x: 2 + CGFloat(index) * 60, y: 2, width: 60, height: 24)
            if isSelected {
                let selection = NSBezierPath(roundedRect: segment.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
                UsagePopoverStyle.selectedTab.setFill()
                selection.fill()
                UsagePopoverStyle.tabBorder.setStroke()
                selection.lineWidth = 1
                selection.stroke()
            }
            let title = NSAttributedString(string: label(forSegment: index) ?? "", attributes: [
                .font: UsagePopoverStyle.font(12, isSelected ? .medium : .regular),
                .foregroundColor: isSelected ? UsagePopoverStyle.text : UsagePopoverStyle.secondaryText,
            ])
            let size = title.size()
            title.draw(at: NSPoint(x: segment.midX - size.width / 2, y: segment.midY - size.height / 2))
        }
    }
}
