import AppKit
import CryptoKit
import Darwin

struct TranslationLanguageOption: Identifiable, Hashable {
    let code: String
    let displayName: String
    let promptName: String

    var id: String { code }
}

enum TranslationLanguages {
    static let all: [TranslationLanguageOption] = [
        .init(code: "zh-Hans", displayName: "简体中文", promptName: "简体中文"),
        .init(code: "zh-Hant", displayName: "繁體中文", promptName: "繁体中文"),
        .init(code: "en", displayName: "English", promptName: "英语"),
        .init(code: "ja", displayName: "日本語", promptName: "日语"),
        .init(code: "ko", displayName: "한국어", promptName: "韩语"),
        .init(code: "fr", displayName: "Français", promptName: "法语"),
        .init(code: "de", displayName: "Deutsch", promptName: "德语"),
        .init(code: "es", displayName: "Español", promptName: "西班牙语"),
        .init(code: "ru", displayName: "Русский", promptName: "俄语"),
        .init(code: "pt", displayName: "Português", promptName: "葡萄牙语"),
        .init(code: "it", displayName: "Italiano", promptName: "意大利语"),
        .init(code: "ar", displayName: "العربية", promptName: "阿拉伯语")
    ]

    static func option(for code: String) -> TranslationLanguageOption {
        all.first { $0.code == code } ?? all[0]
    }

    static func promptName(for code: String) -> String {
        option(for: code).promptName
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x2E80...0x9FFF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value)
                || (0x3040...0x30FF).contains(scalar.value)
                || (0xAC00...0xD7AF).contains(scalar.value)
        }
    }

    static func suggestedTarget(for text: String) -> String {
        containsCJK(text) ? "en" : "zh-Hans"
    }
}

enum LocalModelState: Equatable {
    case notInstalled
    case downloading(Double)
    case verifying
    case installed
    case failed(String)

    var progress: Double? {
        if case .downloading(let progress) = self {
            return progress
        }
        return nil
    }
}

enum LocalTranslationError: LocalizedError {
    case modelNotInstalled
    case helperMissing
    case serverFailed(String)
    case serverTimeout
    case translationFailed(String)
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled:
            return "还没有下载 Hy-MT3 本地翻译模型。请到设置 → OCR 中下载。"
        case .helperMissing:
            return "应用内的 llama.cpp 运行组件缺失，请重新安装 ShotMark。"
        case .serverFailed(let detail):
            return "本地翻译服务启动失败：\(detail)"
        case .serverTimeout:
            return "本地翻译模型加载超时，请重试。"
        case .translationFailed(let detail):
            return "本地翻译失败：\(detail)"
        case .verificationFailed:
            return "下载的模型校验失败，请重新下载。"
        }
    }
}

@MainActor
final class LocalTranslationService: NSObject, ObservableObject {
    static let shared = LocalTranslationService()

    nonisolated static let modelFileName = "Hy-MT3-1.8B-Q4_K_M.gguf"
    nonisolated static let modelByteCount: Int64 = 1_348_432_160
    nonisolated static let modelSHA256 = "bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942"
    nonisolated static let modelDownloadURL = URL(
        string: "https://modelscope.cn/models/Tencent-Hunyuan/Hy-MT3-1.8B-GGUF/resolve/master/Hy-MT3-1.8B-Q4_K_M.gguf"
    )!

    nonisolated static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShotMark", isDirectory: true)
    }

    nonisolated static var modelsDirectory: URL {
        supportDirectory.appendingPathComponent("Models", isDirectory: true)
    }

    nonisolated static var modelURL: URL {
        modelsDirectory.appendingPathComponent(modelFileName)
    }

    nonisolated static var stagingURL: URL {
        modelsDirectory.appendingPathComponent("\(modelFileName).download")
    }

    nonisolated static var logURL: URL {
        supportDirectory
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("llama-server.log")
    }

    @Published private(set) var modelState: LocalModelState = .notInstalled
    @Published private(set) var isServerReady = false
    @Published private(set) var isServerStarting = false
    @Published private(set) var lastError: String?

    private lazy var downloadSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 45
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(
            configuration: configuration,
            delegate: self,
            delegateQueue: .main
        )
    }()

    private var downloadTask: URLSessionDownloadTask?
    private var serverProcess: Process?
    private var serverPort: Int?
    private var serverAPIKey: String?
    private var serverLogHandle: FileHandle?
    private var startupTask: Task<Void, Error>?
    private var idleUnloadTask: Task<Void, Never>?
    private var isShuttingDown = false

    private override init() {
        super.init()
        refreshInstalledState()
    }

    var isModelInstalled: Bool {
        if case .installed = modelState { return true }
        return false
    }

    var isDownloading: Bool {
        if case .downloading = modelState { return true }
        if case .verifying = modelState { return true }
        return false
    }

    func refreshInstalledState() {
        let attributes = try? FileManager.default.attributesOfItem(atPath: Self.modelURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        if size == Self.modelByteCount {
            if modelState != .installed {
                modelState = .installed
            }
        } else if !isDownloading {
            modelState = .notInstalled
        }
    }

    func downloadModel() {
        guard !isDownloading else { return }
        if isModelInstalled { return }

        do {
            try FileManager.default.createDirectory(
                at: Self.modelsDirectory,
                withIntermediateDirectories: true
            )
            try? FileManager.default.removeItem(at: Self.stagingURL)
        } catch {
            modelState = .failed("无法创建模型目录：\(error.localizedDescription)")
            return
        }

        lastError = nil
        modelState = .downloading(0)
        let task = downloadSession.downloadTask(with: Self.modelDownloadURL)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        try? FileManager.default.removeItem(at: Self.stagingURL)
        refreshInstalledState()
    }

    func deleteModel() {
        stopServer()
        cancelDownload()
        try? FileManager.default.removeItem(at: Self.modelURL)
        try? FileManager.default.removeItem(at: Self.stagingURL)
        modelState = .notInstalled
        lastError = nil
    }

    func prepare() async throws {
        if isServerReady, serverProcess?.isRunning == true {
            scheduleIdleUnload()
            return
        }
        if let startupTask {
            try await startupTask.value
            return
        }
        guard isModelInstalled else {
            throw LocalTranslationError.modelNotInstalled
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.startupTask = nil }
            try await self.startServer()
        }
        startupTask = task
        do {
            try await task.value
        } catch {
            startupTask = nil
            throw error
        }
    }

    func translate(text: String, targetCode: String) async throws -> String {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            throw LocalTranslationError.translationFailed("没有可翻译的文字。")
        }
        guard source.count <= 12_000 else {
            throw LocalTranslationError.translationFailed("选中文字太长，请分段翻译。")
        }

        try await prepare()
        idleUnloadTask?.cancel()
        idleUnloadTask = nil

        defer { scheduleIdleUnload() }

        guard let serverPort, let serverAPIKey else {
            throw LocalTranslationError.serverFailed("本地服务没有就绪。")
        }

        let targetName = TranslationLanguages.promptName(for: targetCode)
        let prompt = "将以下文本翻译为\(targetName)，注意只需要输出翻译后的结果，不要额外解释：\n\n\(source)"

        let body: [String: Any] = [
            "model": "hy-mt3",
            "messages": [
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7,
            "top_p": 0.6,
            "top_k": 20,
            "repeat_penalty": 1.05,
            "max_tokens": 2048,
            "stream": false,
            "cache_prompt": false
        ]

        guard let url = URL(string: "http://127.0.0.1:\(serverPort)/v1/chat/completions") else {
            throw LocalTranslationError.translationFailed("无法创建本地请求。")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(serverAPIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                let message = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
                throw LocalTranslationError.translationFailed(message)
            }
            let payload = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            let output = payload.choices.first?.message.content
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !output.isEmpty else {
                throw LocalTranslationError.translationFailed("模型没有返回译文。")
            }
            lastError = nil
            return output
        } catch let error as LocalTranslationError {
            throw error
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain {
                stopServer()
            }
            throw LocalTranslationError.translationFailed(error.localizedDescription)
        }
    }

    func unloadServer() {
        stopServer()
    }

    func shutdown() {
        isShuttingDown = true
        cancelDownload()
        stopServer()
    }

    private func scheduleIdleUnload() {
        idleUnloadTask?.cancel()
        idleUnloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5 * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stopServer()
        }
    }

    private func startServer() async throws {
        if isServerReady, serverProcess?.isRunning == true {
            return
        }
        guard isModelInstalled else {
            throw LocalTranslationError.modelNotInstalled
        }
        guard let helperURL = Self.helperURL else {
            throw LocalTranslationError.helperMissing
        }
        guard let port = Self.availablePort(), let apiKey = Self.randomAPIKey() else {
            throw LocalTranslationError.serverFailed("无法分配本地端口。")
        }

        let logURL = Self.logURL
        do {
            try FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }
        } catch {
            throw LocalTranslationError.serverFailed("无法创建日志文件。")
        }

        let logHandle = try? FileHandle(forWritingTo: logURL)
        _ = try? logHandle?.truncate(atOffset: 0)

        let process = Process()
        process.executableURL = helperURL
        process.currentDirectoryURL = helperURL.deletingLastPathComponent()
        process.standardOutput = logHandle ?? FileHandle.nullDevice
        process.standardError = logHandle ?? FileHandle.nullDevice
        process.arguments = [
            "--model", Self.modelURL.path,
            "--host", "127.0.0.1",
            "--port", String(port),
            "--jinja",
            "--no-webui",
            "-ngl", "99",
            "--ctx-size", "8192",
            "--parallel", "1",
            "--threads", "4",
            "--api-key", apiKey
        ]

        isServerStarting = true
        lastError = nil
        serverLogHandle = logHandle
        serverProcess = process
        serverPort = port
        serverAPIKey = apiKey
        defer { isServerStarting = false }

        do {
            try process.run()
        } catch {
            stopServer()
            throw LocalTranslationError.serverFailed(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            if !process.isRunning {
                let detail = Self.logTail()
                stopServer()
                throw LocalTranslationError.serverFailed(
                    detail.isEmpty ? "llama-server 进程已退出。" : detail
                )
            }
            if await healthCheck(port: port, apiKey: apiKey) {
                isServerReady = true
                scheduleIdleUnload()
                return
            }
            try? await Task.sleep(nanoseconds: 220_000_000)
        }

        let detail = Self.logTail()
        stopServer()
        throw LocalTranslationError.serverFailed(
            detail.isEmpty ? "等待本地服务超时。" : detail
        )
    }

    private func healthCheck(port: Int, apiKey: String) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else {
            return false
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.5
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func stopServer() {
        idleUnloadTask?.cancel()
        idleUnloadTask = nil
        isServerReady = false
        isServerStarting = false
        serverPort = nil
        serverAPIKey = nil

        if let process = serverProcess {
            if process.isRunning {
                process.terminate()
            }
        }
        serverProcess = nil
        try? serverLogHandle?.close()
        serverLogHandle = nil
    }

    private func handleDownloadError(_ error: Error) {
        downloadTask = nil
        try? FileManager.default.removeItem(at: Self.stagingURL)
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            refreshInstalledState()
            return
        }
        modelState = .failed(error.localizedDescription)
    }

    private func completeDownload(at stagingURL: URL) {
        downloadTask = nil
        modelState = .verifying

        Task { @MainActor [weak self] in
            let verified = await Task.detached(priority: .userInitiated) {
                Self.verifyModel(at: stagingURL)
            }.value

            guard let self else { return }
            guard verified else {
                try? FileManager.default.removeItem(at: stagingURL)
                self.modelState = .failed(LocalTranslationError.verificationFailed.localizedDescription)
                return
            }

            do {
                try? FileManager.default.removeItem(at: Self.modelURL)
                try FileManager.default.createDirectory(
                    at: Self.modelsDirectory,
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: stagingURL, to: Self.modelURL)
                self.modelState = .installed
                self.lastError = nil
            } catch {
                try? FileManager.default.removeItem(at: stagingURL)
                self.modelState = .failed("保存模型失败：\(error.localizedDescription)")
            }
        }
    }

    nonisolated private static func verifyModel(at url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard size == modelByteCount else { return false }
        guard let digest = sha256(of: url) else { return false }
        return digest.caseInsensitiveCompare(modelSHA256) == .orderedSame
    }

    nonisolated private static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let data: Data?
            do {
                data = try handle.read(upToCount: 1024 * 1024)
            } catch {
                return nil
            }
            guard let data, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func availablePort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { return nil }

        var assigned = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &assigned) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else { return nil }
        let port = UInt16(bigEndian: assigned.sin_port)
        return port > 0 ? Int(port) : nil
    }

    private static func randomAPIKey() -> String? {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    private static var helperURL: URL? {
        let bundleURL = Bundle.main.bundleURL
        let candidates = [
            bundleURL.appendingPathComponent("Contents/Helpers/llama/llama-server"),
            bundleURL.appendingPathComponent("Helpers/llama/llama-server"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Helpers/llama/llama-server")
        ]
        return candidates.first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    private static func logTail() -> String {
        guard let data = try? Data(contentsOf: logURL),
              let text = String(data: data.suffix(2400), encoding: .utf8)
        else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension LocalTranslationService: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0
            ? totalBytesExpectedToWrite
            : Self.modelByteCount
        let progress = min(1, max(0, Double(totalBytesWritten) / Double(max(total, 1))))
        Task { @MainActor [weak self] in
            guard let self, !self.isShuttingDown else { return }
            if case .downloading = self.modelState {
                self.modelState = .downloading(progress)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let staging = Self.stagingURL
        do {
            try? FileManager.default.removeItem(at: staging)
            try FileManager.default.moveItem(at: location, to: staging)
        } catch {
            Task { @MainActor [weak self] in
                self?.handleDownloadError(error)
            }
            return
        }
        Task { @MainActor [weak self] in
            self?.completeDownload(at: staging)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        Task { @MainActor [weak self] in
            self?.handleDownloadError(error)
        }
    }
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}
