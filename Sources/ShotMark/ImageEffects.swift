import AppKit
import CoreImage

enum ImageEffects {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func pixelatedNSImage(
        from image: CGImage,
        blockSize: CGFloat,
        blurRadius: CGFloat = 0
    ) -> NSImage? {
        let input = CIImage(cgImage: image)
        guard let pixellate = CIFilter(name: "CIPixellate") else { return nil }
        pixellate.setValue(input, forKey: kCIInputImageKey)
        pixellate.setValue(max(blockSize, 4), forKey: kCIInputScaleKey)
        pixellate.setValue(CIVector(cgRect: input.extent), forKey: kCIInputCenterKey)

        var output = pixellate.outputImage

        if blurRadius > 0.1, let blur = CIFilter(name: "CIGaussianBlur") {
            let clamped = output?.clampedToExtent()
            blur.setValue(clamped, forKey: kCIInputImageKey)
            blur.setValue(blurRadius, forKey: kCIInputRadiusKey)
            output = blur.outputImage?.cropped(to: input.extent)
        }

        guard let output,
              let rendered = context.createCGImage(output, from: input.extent)
        else {
            return nil
        }

        return NSImage(
            cgImage: rendered,
            size: NSSize(width: rendered.width, height: rendered.height)
        )
    }

    static func blurredNSImage(
        from image: CGImage,
        radius: CGFloat
    ) -> NSImage? {
        let input = CIImage(cgImage: image)
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(max(radius, 1), forKey: kCIInputRadiusKey)
        guard let output = blur.outputImage?.cropped(to: input.extent),
              let rendered = context.createCGImage(output, from: input.extent)
        else {
            return nil
        }

        return NSImage(
            cgImage: rendered,
            size: NSSize(width: rendered.width, height: rendered.height)
        )
    }
}
