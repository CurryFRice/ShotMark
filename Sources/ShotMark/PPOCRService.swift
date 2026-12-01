import AppKit

enum PPOCRService {
    static func recognize(image: CGImage, languages: [String]) async throws -> OCRRecognition {
        // Vision supplies the text-line boxes; PP-OCRv6 recognizes each crop.
        // Vision itself is retried and CPU-normalized inside OCRService.
        let visionBoxes = try await OCRService.visionTextBoxes(
            image: image,
            languages: languages
        )

        let result: ([VisionTextBox], [String]) = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var recognizedBoxes: [VisionTextBox] = []

                for box in visionBoxes {
                    guard let pixelRect = pixelRect(for: box.rect, in: image),
                          let crop = image.cropping(to: pixelRect),
                          let rgba = rgbaBuffer(from: crop),
                          let result = try? PPOCRRecognizer.shared.recognize(
                              rgba: rgba.data,
                              width: rgba.width,
                              height: rgba.height
                          )
                    else {
                        continue
                    }

                    let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }

                    let selectedText: String
                    if box.text.isEmpty
                        || (result.confidence >= 0.20
                            && plausibleRecognition(text, visionText: box.text)) {
                        selectedText = text
                    } else {
                        selectedText = box.text
                    }

                    recognizedBoxes.append(
                        VisionTextBox(text: selectedText, rect: box.rect)
                    )
                }

                let barcodes = OCRService.visionBarcodes(image: image)
                if recognizedBoxes.isEmpty && barcodes.isEmpty {
                    continuation.resume(throwing: OCRError.noText)
                } else {
                    continuation.resume(returning: (recognizedBoxes, barcodes))
                }
            }
        }

        let (boxes, barcodes) = result
        let lines = OCRService.makeLines(from: boxes)
        if lines.isEmpty && barcodes.isEmpty {
            throw OCRError.noText
        }

        return OCRRecognition(lines: lines, barcodes: barcodes)
    }

    private static func pixelRect(for normalizedRect: CGRect, in image: CGImage) -> CGRect? {
        let imageWidth = CGFloat(image.width)
        let imageHeight = CGFloat(image.height)

        var rect = CGRect(
            x: normalizedRect.minX * imageWidth,
            y: normalizedRect.minY * imageHeight,
            width: normalizedRect.width * imageWidth,
            height: normalizedRect.height * imageHeight
        )

        let horizontalPadding = max(1, rect.height * 0.015)
        let verticalPadding = max(1, rect.height * 0.03)
        rect = rect.insetBy(dx: -horizontalPadding, dy: -verticalPadding)
        rect = rect.intersection(
            CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight)
        ).integral

        guard rect.width >= 2, rect.height >= 2 else { return nil }
        return rect
    }

    private static func rgbaBuffer(from image: CGImage) -> (data: [UInt8], width: Int, height: Int)? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }

        var data = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )

        let succeeded = data.withUnsafeMutableBytes { raw -> Bool in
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
            context.interpolationQuality = .high
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            return true
        }

        guard succeeded else { return nil }
        return (data, width, height)
    }

    private static func plausibleRecognition(_ recognized: String, visionText: String) -> Bool {
        let recognizedCount = recognized.filter { !$0.isWhitespace }.count
        let visionCount = visionText.filter { !$0.isWhitespace }.count
        guard visionCount >= 2 else { return true }
        let ratio = Double(recognizedCount) / Double(visionCount)
        return ratio >= 0.8 && ratio <= 1.25
    }
}
