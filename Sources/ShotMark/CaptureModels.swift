import AppKit
import CoreGraphics

final class DisplaySnapshot {
    let displayID: CGDirectDisplayID
    let screenFrame: CGRect
    let cgFrame: CGRect
    let image: CGImage
    let scaleX: CGFloat
    let scaleY: CGFloat

    lazy var imageForDisplay: NSImage = {
        NSImage(
            cgImage: image,
            size: NSSize(width: CGFloat(image.width), height: CGFloat(image.height))
        )
    }()

    private var cachedMosaicImage: NSImage?
    private var cachedBlurredImage: NSImage?
    private var rgbaPixelBuffer: [UInt8]?

    init(displayID: CGDirectDisplayID, screenFrame: CGRect, cgFrame: CGRect, image: CGImage) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.cgFrame = cgFrame
        self.image = image
        self.scaleX = CGFloat(image.width) / max(screenFrame.width, 1)
        self.scaleY = CGFloat(image.height) / max(screenFrame.height, 1)
    }

    var localBounds: CGRect {
        CGRect(origin: .zero, size: screenFrame.size)
    }

    func localRect(fromCGRect rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -cgFrame.minX, dy: -cgFrame.minY)
    }

    func pixelRect(forLocalRect rect: CGRect) -> CGRect {
        let clipped = rect.intersection(localBounds)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return .zero }

        let minX = max(0, floor(clipped.minX * scaleX))
        let minY = max(0, floor(clipped.minY * scaleY))
        let maxX = min(CGFloat(image.width), ceil(clipped.maxX * scaleX))
        let maxY = min(CGFloat(image.height), ceil(clipped.maxY * scaleY))

        guard maxX > minX, maxY > minY else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func mosaicImage() -> NSImage? {
        if let cachedMosaicImage {
            return cachedMosaicImage
        }
        let pixelScale = max(scaleX, scaleY)
        let blockSize = max(6.5, 7.5 * pixelScale)
        let blurRadius = max(0.8, 1.0 * pixelScale)
        let generated = ImageEffects.pixelatedNSImage(
            from: image,
            blockSize: blockSize,
            blurRadius: blurRadius
        )
        cachedMosaicImage = generated
        return generated
    }

    func blurredImage() -> NSImage? {
        if let cachedBlurredImage {
            return cachedBlurredImage
        }
        let pixelScale = max(scaleX, scaleY)
        let radius = max(12, 18 * pixelScale)
        let generated = ImageEffects.blurredNSImage(from: image, radius: radius)
        cachedBlurredImage = generated
        return generated
    }

    func pixelSample(atLocalPoint point: CGPoint) -> (x: Int, y: Int, color: NSColor)? {
        guard ensurePixelBuffer() else { return nil }
        guard let rgbaPixelBuffer else { return nil }

        let pixelX = min(max(Int(floor(point.x * scaleX)), 0), image.width - 1)
        let pixelY = min(max(Int(floor(point.y * scaleY)), 0), image.height - 1)
        let index = (pixelY * image.width + pixelX) * 4

        var red = CGFloat(rgbaPixelBuffer[index]) / 255
        var green = CGFloat(rgbaPixelBuffer[index + 1]) / 255
        var blue = CGFloat(rgbaPixelBuffer[index + 2]) / 255
        let alpha = CGFloat(rgbaPixelBuffer[index + 3]) / 255

        if alpha > 0, alpha < 1 {
            red = min(1, red / alpha)
            green = min(1, green / alpha)
            blue = min(1, blue / alpha)
        }

        return (
            pixelX,
            pixelY,
            NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        )
    }

    private func ensurePixelBuffer() -> Bool {
        if rgbaPixelBuffer != nil { return true }
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return false }

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )

        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            ) else {
                return false
            }
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            return true
        }

        guard ok else { return false }
        rgbaPixelBuffer = bytes
        return true
    }
}

struct WindowSnapshot {
    let windowID: CGWindowID
    let ownerPID: pid_t
    let ownerName: String
    let bounds: CGRect
}

struct CaptureResult {
    let displays: [DisplaySnapshot]
    let windows: [WindowSnapshot]
    let primaryHeight: CGFloat

    func display(withID id: CGDirectDisplayID) -> DisplaySnapshot? {
        displays.first { $0.displayID == id }
    }
}
