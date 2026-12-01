import AppKit

enum ExportError: LocalizedError {
    case invalidSelection
    case renderFailed
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidSelection: return "当前选区太小，无法导出。"
        case .renderFailed: return "生成图片失败。"
        case .encodingFailed: return "编码图片失败。"
        }
    }
}

final class ExportRenderView: NSView {
    let display: DisplaySnapshot
    let selection: CGRect
    let cropRect: CGRect
    let annotations: [Annotation]
    let backgroundImage: NSImage
    let mosaicImage: NSImage?
    let blurImage: NSImage?
    let arrowStyle: ArrowStyle

    init(
        display: DisplaySnapshot,
        selection: CGRect,
        cropRect: CGRect,
        annotations: [Annotation],
        backgroundImage: NSImage,
        mosaicImage: NSImage?,
        blurImage: NSImage?,
        arrowStyle: ArrowStyle
    ) {
        self.display = display
        self.selection = selection
        self.cropRect = cropRect
        self.annotations = annotations
        self.backgroundImage = backgroundImage
        self.mosaicImage = mosaicImage
        self.blurImage = blurImage
        self.arrowStyle = arrowStyle
        super.init(frame: CGRect(origin: .zero, size: cropRect.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()

        backgroundImage.draw(in: bounds)

        let mapPoint: (CGPoint) -> CGPoint = { [display, cropRect] point in
            CGPoint(
                x: point.x * display.scaleX - cropRect.minX,
                y: point.y * display.scaleY - cropRect.minY
            )
        }

        if mosaicImage != nil || blurImage != nil {
            let fullImageRect = CGRect(
                x: -cropRect.minX,
                y: -cropRect.minY,
                width: CGFloat(display.image.width),
                height: CGFloat(display.image.height)
            )
            AnnotationRenderer.drawEffects(
                annotations,
                mapPoint: mapPoint,
                mosaicImage: mosaicImage,
                blurImage: blurImage,
                destinationRect: fullImageRect,
                scale: display.scaleY
            )
        }

        AnnotationRenderer.drawAnnotations(
            annotations,
            mapPoint: mapPoint,
            scale: display.scaleY,
            pixelScale: CGSize(width: 1, height: 1),
            arrowStyle: arrowStyle
        )

        NSGraphicsContext.restoreGraphicsState()
    }
}

enum ExportService {
    static func cleanImage(display: DisplaySnapshot, selection: CGRect) throws -> CGImage {
        let cropRect = display.pixelRect(forLocalRect: selection)
        guard cropRect.width >= 1, cropRect.height >= 1,
              let image = display.image.cropping(to: cropRect)
        else {
            throw ExportError.invalidSelection
        }
        return image
    }

    static func renderedBitmap(
        display: DisplaySnapshot,
        selection: CGRect,
        annotations: [Annotation],
        arrowStyle: ArrowStyle = .open
    ) throws -> NSBitmapImageRep {
        let cropRect = display.pixelRect(forLocalRect: selection)
        guard cropRect.width >= 1, cropRect.height >= 1 else {
            throw ExportError.invalidSelection
        }

        guard let cropped = display.image.cropping(to: cropRect) else {
            throw ExportError.renderFailed
        }

        let background = NSImage(
            cgImage: cropped,
            size: NSSize(width: cropRect.width, height: cropRect.height)
        )
        let mosaicImage = annotations.contains(where: { $0.tool == .mosaic })
            ? display.mosaicImage()
            : nil
        let blurImage = annotations.contains(where: { $0.tool == .blur })
            ? display.blurredImage()
            : nil
        let view = ExportRenderView(
            display: display,
            selection: selection,
            cropRect: cropRect,
            annotations: annotations,
            backgroundImage: background,
            mosaicImage: mosaicImage,
            blurImage: blurImage,
            arrowStyle: arrowStyle
        )

        let width = Int(cropRect.width)
        let height = Int(cropRect.height)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw ExportError.renderFailed
        }

        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    static func encodedData(
        display: DisplaySnapshot,
        selection: CGRect,
        annotations: [Annotation],
        format: SaveImageFormat,
        jpegQuality: Double,
        arrowStyle: ArrowStyle = .open,
        beautifyBackground: BeautifyBackground? = nil
    ) throws -> Data {
        var bitmap = try renderedBitmap(
            display: display,
            selection: selection,
            annotations: annotations,
            arrowStyle: arrowStyle
        )

        if var background = beautifyBackground {
            if format == .jpeg, background == .transparent {
                background = .light
            }
            if let beautified = ExportBeautifier.beautifiedBitmap(
                from: bitmap,
                background: background
            ) {
                bitmap = beautified
            }
        }

        switch format {
        case .png:
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw ExportError.encodingFailed
            }
            return data
        case .jpeg:
            let properties: [NSBitmapImageRep.PropertyKey: Any] = [
                .compressionFactor: min(max(jpegQuality, 0.3), 1.0)
            ]
            guard let data = bitmap.representation(using: .jpeg, properties: properties) else {
                throw ExportError.encodingFailed
            }
            return data
        }
    }

    static func imageForClipboard(
        display: DisplaySnapshot,
        selection: CGRect,
        annotations: [Annotation],
        arrowStyle: ArrowStyle = .open
    ) throws -> NSImage {
        let bitmap = try renderedBitmap(
            display: display,
            selection: selection,
            annotations: annotations,
            arrowStyle: arrowStyle
        )
        let image = NSImage(size: NSSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        image.addRepresentation(bitmap)
        return image
    }
}
