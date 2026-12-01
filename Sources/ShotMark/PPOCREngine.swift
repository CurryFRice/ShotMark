import Foundation
import OCRCore

enum PPOCRError: LocalizedError {
    case resourcesMissing(String)
    case initialization(String)
    case recognition(String)

    var errorDescription: String? {
        switch self {
        case .resourcesMissing(let detail):
            return "PP-OCRv6 资源缺失：\(detail)"
        case .initialization(let detail):
            return "PP-OCRv6 初始化失败：\(detail)"
        case .recognition(let detail):
            return "PP-OCRv6 识别失败：\(detail)"
        }
    }
}

final class PPOCRRecognizer {
    static let shared = PPOCRRecognizer()

    private var handle: OpaquePointer?
    private let lock = NSLock()
    private(set) var initializationError: String?

    private init() {
        guard let directory = Self.resourceDirectory else {
            initializationError = PPOCRError.resourcesMissing("找不到 OCR 资源目录").localizedDescription
            return
        }

        let runtime = directory
            .appendingPathComponent("Runtime", isDirectory: true)
            .appendingPathComponent("libonnxruntime.1.dylib")
        let model = directory.appendingPathComponent("PP-OCRv6_rec_small.onnx")
        let dictionary = directory.appendingPathComponent("ppocrv6_dict.txt")

        var errorPointer: UnsafeMutablePointer<CChar>?
        handle = ocr_rec_create(
            runtime.path,
            model.path,
            dictionary.path,
            &errorPointer
        )

        if handle == nil {
            let message = errorPointer.map { String(cString: $0) } ?? "unknown error"
            if let errorPointer {
                ocr_rec_free_string(errorPointer)
            }
            initializationError = PPOCRError.initialization(message).localizedDescription
            NSLog("ShotMark OCR: %@", initializationError ?? "")
        }
    }

    func recognize(rgba: [UInt8], width: Int, height: Int) throws -> (text: String, confidence: Float) {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else {
            throw PPOCRError.recognition("图片尺寸无效")
        }
        guard let handle else {
            throw PPOCRError.initialization(initializationError ?? "模型未加载")
        }

        lock.lock()
        defer { lock.unlock() }

        var errorPointer: UnsafeMutablePointer<CChar>?
        var confidence: Float = 0
        let result: UnsafeMutablePointer<CChar>? = rgba.withUnsafeBufferPointer { buffer in
            ocr_rec_recognize(
                handle,
                buffer.baseAddress,
                Int32(width),
                Int32(height),
                &confidence,
                &errorPointer
            )
        }

        guard let result else {
            let message = errorPointer.map { String(cString: $0) } ?? "unknown error"
            if let errorPointer {
                ocr_rec_free_string(errorPointer)
            }
            throw PPOCRError.recognition(message)
        }

        let text = String(cString: result)
        ocr_rec_free_string(result)
        return (text, confidence)
    }

    private static var resourceDirectory: URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("OCR", isDirectory: true),
            Bundle.main.bundleURL
                .appendingPathComponent("Contents/Resources/OCR", isDirectory: true),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/OCR", isDirectory: true)
        ].compactMap { $0 }

        return candidates.first { url in
            FileManager.default.fileExists(
                atPath: url.appendingPathComponent("PP-OCRv6_rec_small.onnx").path
            )
        }
    }
}
