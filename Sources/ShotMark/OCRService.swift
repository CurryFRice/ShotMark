import AppKit
import CoreML
import Vision

enum OCRError: LocalizedError {
    case noText
    case failed(String)
    case visionUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .noText:
            return "没有识别到文字或二维码。"
        case .failed(let message):
            return "识别失败：\(message)"
        case .visionUnavailable(let message):
            return "识别失败：\(message)"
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

/// One text observation from Vision, before rows are merged.
struct VisionTextBox {
    let text: String
    let rect: CGRect // normalized, origin top-left
}

enum OCRService {
    private struct VisionAttempt {
        let level: VNRequestTextRecognitionLevel
        let usesLanguageCorrection: Bool
        let cpuOnly: Bool
        let label: String
        let retryDelayNanoseconds: UInt64
    }

    private static let visionAttempts: [VisionAttempt] = [
        VisionAttempt(
            level: .accurate,
            usesLanguageCorrection: true,
            cpuOnly: false,
            label: "accurate/default",
            retryDelayNanoseconds: 0
        ),
        VisionAttempt(
            level: .accurate,
            usesLanguageCorrection: false,
            cpuOnly: true,
            label: "accurate/CPU",
            retryDelayNanoseconds: 250_000_000
        ),
        VisionAttempt(
            level: .fast,
            usesLanguageCorrection: false,
            cpuOnly: true,
            label: "fast/CPU",
            retryDelayNanoseconds: 650_000_000
        )
    ]

    static func recognize(
        image: CGImage,
        languages: [String],
        engine: OCREngine = .vision
    ) async throws -> OCRRecognition {
        let prepared = OCRImageNormalizer.normalized(image)
        guard prepared.width >= 3, prepared.height >= 3 else {
            throw OCRError.failed("选区太小，无法识别文字。请重新框选包含文字的较大区域。")
        }

        switch engine {
        case .vision:
            return try await recognizeVision(image: prepared, languages: languages)
        case .ppocr:
            do {
                return try await PPOCRService.recognize(image: prepared, languages: languages)
            } catch {
                if let ocrError = error as? OCRError,
                   case .visionUnavailable = ocrError {
                    throw ocrError
                }
                NSLog("ShotMark OCR: PP-OCRv6 failed, falling back to Vision: %@", error.localizedDescription)
                return try await recognizeVision(image: prepared, languages: languages)
            }
        }
    }

    /// Runs a tiny recognition once in the background so the first real OCR
    /// does not pay the model-initialization cost. Failures are intentionally
    /// ignored; the real request has its own retry path.
    static func prewarm() {
        Task.detached(priority: .utility) {
            guard let image = makePrewarmImage() else { return }
            _ = try? await visionTextBoxes(image: image, languages: ["en-US"])
        }
    }

    /// Returns Vision's individual text observations with retries.
    ///
    /// macOS 27 has a known Vision/CoreML initialization failure that surfaces
    /// as `CRImageReaderError` (sometimes after sleep or the first request).
    /// Retrying with a normalized bitmap, CPU compute, no language correction,
    /// and finally the fast recognizer recovers from most of those states.
    static func visionTextBoxes(
        image: CGImage,
        languages: [String]
    ) async throws -> [VisionTextBox] {
        var lastError: Error?

        for attempt in visionAttempts {
            if Task.isCancelled { throw CancellationError() }
            if attempt.retryDelayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: attempt.retryDelayNanoseconds)
            }

            do {
                return try await performVisionTextBoxes(
                    image: image,
                    languages: languages,
                    attempt: attempt
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                NSLog(
                    "ShotMark OCR: Vision %@ failed: %@",
                    attempt.label,
                    String(describing: error)
                )
            }
        }

        throw OCRError.visionUnavailable(visionFailureMessage(lastError))
    }

    static func visionBarcodes(image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])

        do {
            try handler.perform([request])
        } catch {
            // Barcode detection is optional; do not discard successfully
            // recognized text just because this request failed.
            NSLog("ShotMark OCR: barcode detection failed: %@", error.localizedDescription)
            return []
        }

        var seen = Set<String>()
        return (request.results ?? []).compactMap { observation -> String? in
            guard let payload = observation.payloadStringValue,
                  seen.insert(payload).inserted
            else { return nil }
            return payload
        }
    }

    private static func recognizeVision(
        image: CGImage,
        languages: [String]
    ) async throws -> OCRRecognition {
        let boxes = try await visionTextBoxes(image: image, languages: languages)
        let lines = makeLines(from: boxes)
        let barcodes = visionBarcodes(image: image)
        let joinedText = lines.map(\.text).joined(separator: "\n")

        if joinedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           barcodes.isEmpty {
            throw OCRError.noText
        }

        return OCRRecognition(lines: lines, barcodes: barcodes)
    }

    private static func performVisionTextBoxes(
        image: CGImage,
        languages: [String],
        attempt: VisionAttempt
    ) async throws -> [VisionTextBox] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = attempt.level
                    request.usesLanguageCorrection = attempt.usesLanguageCorrection
                    request.recognitionLanguages = languages.isEmpty
                        ? ["zh-Hans", "en-US"]
                        : languages

                    if attempt.cpuOnly {
                        applyCPUComputeDevice(to: request)
                    }

                    let handler = VNImageRequestHandler(
                        cgImage: image,
                        orientation: .up,
                        options: [:]
                    )
                    try handler.perform([request])

                    let boxes: [VisionTextBox] = (request.results ?? []).compactMap { observation in
                        guard let candidate = observation.topCandidates(1).first else {
                            return nil
                        }
                        let box = observation.boundingBox
                        return VisionTextBox(
                            text: candidate.string,
                            rect: CGRect(
                                x: box.minX,
                                y: 1 - box.maxY,
                                width: box.width,
                                height: box.height
                            )
                        )
                    }
                    continuation.resume(returning: boxes)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func applyCPUComputeDevice(to request: VNRequest) {
        guard let supported = try? request.supportedComputeStageDevices else {
            return
        }

        for (stage, devices) in supported {
            let cpu = devices.first {
                if case .cpu = $0 { return true }
                return false
            }
            if let cpu {
                request.setComputeDevice(cpu, for: stage)
            }
        }
    }

    private static func visionFailureMessage(_ error: Error?) -> String {
        let detail: String
        if let error {
            let description = (error as NSError).localizedDescription
            detail = description.isEmpty ? String(describing: error) : description
        } else {
            detail = "未知错误"
        }
        return "Apple Vision 文字识别服务暂时不可用（\(detail)）。已自动切换 CPU / 快速模式重试；请稍后再试，或重启 ShotMark。"
    }

    static func makeLines(from boxes: [VisionTextBox]) -> [OCRTextLine] {
        guard !boxes.isEmpty else { return [] }

        let sorted = boxes.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > 0.008 {
                return lhs.rect.midY < rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        var rows: [[VisionTextBox]] = []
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

    private static func makePrewarmImage() -> CGImage? {
        let width = 160
        let height = 80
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
            return nil
        }

        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 20, y: 28, width: 120, height: 24))
        return context.makeImage()
    }
}
