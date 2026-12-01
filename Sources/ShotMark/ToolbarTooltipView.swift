import AppKit

struct ToolbarTipInfo {
    let title: String
    let detail: String
    let shortcut: String?
    let symbol: String
}

final class ToolbarTooltipView: NSView {
    var tip: ToolbarTipInfo

    private static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let detailFont = NSFont.systemFont(ofSize: 10.5, weight: .regular)
    private static let shortcutFont = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold)

    private let horizontalPadding: CGFloat = 10
    private let verticalPadding: CGFloat = 8
    private let iconSize: CGFloat = 24
    private let iconGap: CGFloat = 8

    init(tip: ToolbarTipInfo) {
        self.tip = tip
        super.init(frame: .zero)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -3)
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    var preferredSize: NSSize {
        let titleWidth = attributedTitle.size().width
        let detailWidth = attributedDetail.size().width
        let shortcutWidth = tip.shortcut.map {
            let width = attributedShortcut($0).size().width
            return width + 10
        } ?? 0
        let titleRowWidth = titleWidth + (shortcutWidth > 0 ? 7 + shortcutWidth : 0)
        let textWidth = max(titleRowWidth, detailWidth)
        let width = min(360, max(190, horizontalPadding * 2 + iconSize + iconGap + textWidth))
        return NSSize(width: ceil(width), height: 52)
    }

    func applyTip(_ newTip: ToolbarTipInfo) {
        tip = newTip
        frame.size = preferredSize
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let backgroundRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let background = NSBezierPath(
            roundedRect: backgroundRect,
            xRadius: 9,
            yRadius: 9
        )
        NSColor(srgbRed: 0.065, green: 0.075, blue: 0.10, alpha: 0.97).setFill()
        background.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        background.lineWidth = 1
        background.stroke()

        let iconRect = CGRect(
            x: horizontalPadding,
            y: (bounds.height - iconSize) / 2,
            width: iconSize,
            height: iconSize
        )
        if let icon = Self.symbolImage(named: tip.symbol) {
            icon.draw(
                in: iconRect.insetBy(dx: 3, dy: 3),
                from: .zero,
                operation: .sourceOver,
                fraction: 0.96
            )
        } else {
            let dot = NSBezierPath(ovalIn: iconRect.insetBy(dx: 8, dy: 8))
            NSColor.controlAccentColor.setFill()
            dot.fill()
        }

        let textX = iconRect.maxX + iconGap
        let titleY = verticalPadding
        let title = attributedTitle
        title.draw(at: CGPoint(x: textX, y: titleY))

        var detailX = textX
        if let shortcut = tip.shortcut {
            let shortcutRect = CGRect(
                x: textX + title.size().width + 7,
                y: titleY + 1,
                width: attributedShortcut(shortcut).size().width + 10,
                height: 17
            )
            let badge = NSBezierPath(
                roundedRect: shortcutRect,
                xRadius: 4,
                yRadius: 4
            )
            NSColor.controlAccentColor.withAlphaComponent(0.20).setFill()
            badge.fill()
            NSColor.controlAccentColor.withAlphaComponent(0.42).setStroke()
            badge.lineWidth = 1
            badge.stroke()
            attributedShortcut(shortcut).draw(
                at: CGPoint(
                    x: shortcutRect.minX + 5,
                    y: shortcutRect.minY + 3.5
                )
            )
            detailX = textX
        }

        attributedDetail.draw(
            at: CGPoint(x: detailX, y: titleY + 20)
        )
    }

    private var attributedTitle: NSAttributedString {
        NSAttributedString(
            string: tip.title,
            attributes: [
                .font: Self.titleFont,
                .foregroundColor: NSColor.white.withAlphaComponent(0.96)
            ]
        )
    }

    private var attributedDetail: NSAttributedString {
        NSAttributedString(
            string: tip.detail,
            attributes: [
                .font: Self.detailFont,
                .foregroundColor: NSColor.white.withAlphaComponent(0.64)
            ]
        )
    }

    private func attributedShortcut(_ shortcut: String) -> NSAttributedString {
        NSAttributedString(
            string: shortcut,
            attributes: [
                .font: Self.shortcutFont,
                .foregroundColor: NSColor.white.withAlphaComponent(0.9)
            ]
        )
    }

    private static func symbolImage(named name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        guard let image = NSImage(
            systemSymbolName: name,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(configuration) else {
            return nil
        }
        image.isTemplate = true

        let tinted = NSImage(size: image.size)
        tinted.lockFocus()
        image.draw(
            at: .zero,
            from: CGRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1
        )
        NSColor.white.withAlphaComponent(0.92).setFill()
        CGRect(origin: .zero, size: image.size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        return tinted
    }
}
