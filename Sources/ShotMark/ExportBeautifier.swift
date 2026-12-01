import AppKit

enum BeautifyBackground: String, CaseIterable, Identifiable {
    case light
    case dark
    case accent
    case transparent

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .light: return "浅色"
        case .dark: return "深色"
        case .accent: return "蓝紫渐变"
        case .transparent: return "透明"
        }
    }

    var nsColor: NSColor? {
        switch self {
        case .light: return NSColor(srgbRed: 0.93, green: 0.95, blue: 0.97, alpha: 1)
        case .dark: return NSColor(srgbRed: 0.09, green: 0.11, blue: 0.14, alpha: 1)
        case .accent: return NSColor(srgbRed: 0.35, green: 0.53, blue: 0.92, alpha: 1)
        case .transparent: return nil
        }
    }
}

private final class BeautifiedExportView: NSView {
    let image: NSImage
    let background: BeautifyBackground
    let padding: CGFloat
    let cornerRadius: CGFloat

    init(
        image: NSImage,
        background: BeautifyBackground,
        padding: CGFloat,
        cornerRadius: CGFloat
    ) {
        self.image = image
        self.background = background
        self.padding = padding
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        drawBackground()

        let imageRect = bounds.insetBy(dx: padding, dy: padding)
        let card = NSBezierPath(
            roundedRect: imageRect,
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = max(18, padding * 0.58)
        shadow.shadowOffset = NSSize(width: 0, height: max(7, padding * 0.2))
        shadow.set()
        (background == .dark
            ? NSColor(srgbRed: 0.18, green: 0.21, blue: 0.26, alpha: 1)
            : NSColor.white
        ).setFill()
        card.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        card.addClip()
        image.draw(in: imageRect)
        NSGraphicsContext.restoreGraphicsState()

        let border = NSBezierPath(
            roundedRect: imageRect.insetBy(dx: 0.5, dy: 0.5),
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )
        (background == .dark
            ? NSColor.white.withAlphaComponent(0.16)
            : NSColor.black.withAlphaComponent(0.14)
        ).setStroke()
        border.lineWidth = 1
        border.stroke()
    }

    private func drawBackground() {
        guard let color = background.nsColor else { return }

        switch background {
        case .light:
            let gradient = NSGradient(colors: [
                NSColor(srgbRed: 0.97, green: 0.98, blue: 0.99, alpha: 1),
                color
            ])
            gradient?.draw(in: bounds, angle: 90)
        case .dark:
            let gradient = NSGradient(colors: [
                NSColor(srgbRed: 0.16, green: 0.19, blue: 0.24, alpha: 1),
                color
            ])
            gradient?.draw(in: bounds, angle: 90)
        case .accent:
            let gradient = NSGradient(colors: [
                NSColor(srgbRed: 0.27, green: 0.46, blue: 0.88, alpha: 1),
                NSColor(srgbRed: 0.56, green: 0.38, blue: 0.86, alpha: 1)
            ])
            gradient?.draw(in: bounds, angle: 45)
        case .transparent:
            break
        }
    }
}

enum ExportBeautifier {
    static func beautifiedBitmap(
        from bitmap: NSBitmapImageRep,
        background: BeautifyBackground
    ) -> NSBitmapImageRep? {
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        guard width > 0, height > 0 else { return nil }

        let shortSide = CGFloat(min(width, height))
        let padding = max(34, min(72, shortSide * 0.055))
        let cornerRadius = max(12, min(24, shortSide * 0.035))
        let canvasWidth = width + Int(ceil(padding * 2))
        let canvasHeight = height + Int(ceil(padding * 2))

        guard let output = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasWidth,
            pixelsHigh: canvasHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(bitmap)

        let view = BeautifiedExportView(
            image: image,
            background: background,
            padding: padding,
            cornerRadius: cornerRadius
        )
        view.frame = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        view.cacheDisplay(in: view.bounds, to: output)
        return output
    }
}
