import AppKit
import Vision

enum OCRError: LocalizedError {
    case noText
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noText: return "没有识别到文字或二维码。"
        case .failed(let message): return "识别失败：\(message)"
        }
    }
}

struct OCRTextLine: Identifiable {
    let id = UUID()
    let text: String
    let rect: CGRect // normalized, origin top-left
}

struct OCRRecognition {
    let lines: [OCRTextLine]
    let barcodes: [String]

    var text: String {
        lines.map(\.text).joined(separator: "\n")
    }
}

enum OCRService {
    private struct TextBox {
        let text: String
        let rect: CGRect // normalized, origin top-left
    }

    static func recognize(
        image: CGImage,
        languages: [String],
        engine: OCREngine = .vision
    ) async throws -> OCRRecognition {
        switch engine {
        case .vision:
            return try await recognizeVision(image: image, languages: languages)
        case .ppocr:
            do {
                return try await PPOCRService.recognize(image: image, languages: languages)
            } catch {
                NSLog("ShotMark OCR: PP-OCRv6 failed, falling back to Vision: %@", error.localizedDescription)
                return try await recognizeVision(image: image, languages: languages)
            }
        }
    }

    private static func recognizeVision(image: CGImage, languages: [String]) async throws -> OCRRecognition {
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
                    let boxes: [TextBox] = observations.compactMap { observation in
                        guard let candidate = observation.topCandidates(1).first else { return nil }
                        let box = observation.boundingBox
                        let rect = CGRect(
                            x: box.minX,
                            y: 1 - box.maxY,
                            width: box.width,
                            height: box.height
                        )
                        return TextBox(text: candidate.string, rect: rect)
                    }

                    let lines = makeLines(from: boxes)
                    let joinedText = lines.map(\.text).joined(separator: "\n")

                    var seenBarcodes = Set<String>()
                    let barcodes = (barcodeRequest.results ?? []).compactMap { observation -> String? in
                        guard let payload = observation.payloadStringValue else { return nil }
                        guard seenBarcodes.insert(payload).inserted else { return nil }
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
               abs(box.rect.midY - reference.rect.midY) < max(0.008, min(box.rect.height, reference.rect.height) * 0.55) {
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
