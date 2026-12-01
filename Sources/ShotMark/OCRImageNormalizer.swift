import AppKit
import CoreGraphics

/// Redraws screen-capture images into a plain 8-bit sRGB bitmap before OCR.
///
/// ScreenCaptureKit returns `CGImage`s that can be backed by an IOSurface and
/// use a wide-gamut/extended color space. Vision's text recognizer can fail
/// with `CRImageReaderError` on those images on some macOS builds. A normal
/// bitmap also gives PP-OCR a stable pixel format for its crops.
enum OCRImageNormalizer {
    static func normalized(_ image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return image }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return image
        }

        context.interpolationQuality = .high
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
