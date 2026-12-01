import AppKit
import Vision

enum PPOCRService {
    private struct TextBox {
        let text: String
        let rect: CGRect // normalized, origin top-left
    }

    static func recognize(image: CGImage, languages: [String]) async throws -> OCRRecognition {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let textRequest = VNRecognizeTextRequest()
                    textRequest.recognitionLevel = .accurate
                    textRequest.usesLanguageCorrection = true
                    textRequest.recognitionLanguages = languages.isEmpty
                        ? ["zh-Hans", "en-US"]
                        : languages

                    let barcodeRequest = VNDetectBarcodesRequest()
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([textRequest, barcodeRequest])

                    let observations = textRequest.results ?? []
                    var boxes: [TextBox] = []

                    for observation in observations {
                        guard let candidate = observation.topCandidates(1).first else {
                            continue
                        }
                        let normalizedRect = topLeftRect(observation.boundingBox)
                        let visionText = candidate.string
                        var selectedText = visionText

                        if let pixelRect = pixelRect(for: normalizedRect, in: image),
                           let crop = image.cropping(to: pixelRect),
                           let rgba = rgbaBuffer(from: crop),
                           let result = try? PPOCRRecognizer.shared.recognize(
                               rgba: rgba.data,
                               width: rgba.width,
                               height: rgba.height
                           ) {
                            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !text.isEmpty,
                               visionText.isEmpty || (result.confidence >= 0.20 && plausibleRecognition(text, visionText: visionText)) {
                                selectedText = text
                            }
                        }

                        let text = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { continue }
                        boxes.append(TextBox(text: text, rect: normalizedRect))
                    }

                    let lines = makeLines(from: boxes)
                    let joinedText = lines.map(\.text).joined(separator: "\n")

                    var seenBarcodes = Set<String>()
                    let barcodes = (barcodeRequest.results ?? []).compactMap { observation -> String? in
                        guard let payload = observation.payloadStringValue,
                              seenBarcodes.insert(payload).inserted
                        else { return nil }
                        return payload
                    }

                    if joinedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       barcodes.isEmpty {
                        continuation.resume(throwing: OCRError.noText)
                    } else {
                        continuation.resume(returning: OCRRecognition(
                            lines: lines,
                            barcodes: barcodes
                        ))
                    }
                } catch {
                    continuation.resume(throwing: OCRError.failed(error.localizedDescription))
                }
            }
        }
    }

    private static func topLeftRect(_ box: CGRect) -> CGRect {
        CGRect(
            x: box.minX,
            y: 1 - box.maxY,
            width: box.width,
            height: box.height
        )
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

    private static func makeLines(from boxes: [TextBox]) -> [OCRTextLine] {
        guard !boxes.isEmpty else { return [] }

        let sorted = boxes.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > 0.008 {
                return lhs.rect.midY < rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        var rows: [[TextBox]] = []
        for box in sorted {
            if let last = rows.last, let reference = last.first,
               abs(box.rect.midY - reference.rect.midY)
                    < max(0.008, min(box.rect.height, reference.rect.height) * 0.55) {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
            }
        }

        return rows.compactMap { row -> OCRTextLine? in
            let ordered = row.sorted { $0.rect.minX < $1.rect.minX }
            let text = joinedTokens(ordered.map(\.text))
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let first = ordered.first else { return nil }

            var bounds = first.rect
            for box in ordered.dropFirst() {
                bounds = bounds.union(box.rect)
            }
            return OCRTextLine(text: text, rect: bounds)
        }
    }

    private static func joinedTokens(_ tokens: [String]) -> String {
        var result = ""
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if result.isEmpty {
                result = trimmed
            } else if needsSpace(between: result, and: trimmed) {
                result += " " + trimmed
            } else {
                result += trimmed
            }
        }
        return result
    }

    private static func needsSpace(between left: String, and right: String) -> Bool {
        guard let leftChar = left.last, let rightChar = right.first else { return false }
        if isCJK(leftChar) || isCJK(rightChar) { return false }

        let noSpaceBefore = CharacterSet(charactersIn: "，。！？；：、,.!?;:)]}》」』")
        let noSpaceAfter = CharacterSet(charactersIn: "([{（《「『")
        if let scalar = rightChar.unicodeScalars.first, noSpaceBefore.contains(scalar) {
            return false
        }
        if let scalar = leftChar.unicodeScalars.first, noSpaceAfter.contains(scalar) {
            return false
        }
        return true
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        return (0x2E80...0x9FFF).contains(scalar)
            || (0xF900...0xFAFF).contains(scalar)
            || (0x3040...0x30FF).contains(scalar)
            || (0xAC00...0xD7AF).contains(scalar)
    }
}
