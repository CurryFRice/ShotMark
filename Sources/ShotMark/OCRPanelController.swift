import AppKit
import SwiftUI
import Translation

final class OCRResultModel: ObservableObject {
    @Published var image: NSImage?
    @Published var lines: [OCRTextLine] = []
    @Published var selectedLineIDs: Set<UUID> = []
    @Published var barcodes: [String] = []
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var copied = false
    @Published var barcodesCopied = false
    @Published var editableText: String = ""

    var selectedText: String {
        lines
            .filter { selectedLineIDs.contains($0.id) }
            .map(\.text)
            .joined(separator: "\n")
    }

    var selectedCount: Int {
        lines.reduce(into: 0) { result, line in
            if selectedLineIDs.contains(line.id) { result += 1 }
        }
    }

    func selectAll() {
        selectedLineIDs = Set(lines.map(\.id))
        copied = false
        editableText = selectedText
    }

    func clearSelection() {
        selectedLineIDs = []
        copied = false
        editableText = ""
    }

    func setSelection(_ ids: Set<UUID>) {
        selectedLineIDs = ids
        copied = false
        editableText = selectedText
    }
}

private struct OCRLineImageSelector: View {
    @ObservedObject var model: OCRResultModel
    let image: NSImage

    @State private var dragStart: CGPoint?
    @State private var dragRect: CGRect?
    @State private var didDrag = false

    var body: some View {
        GeometryReader { proxy in
            let fitted = fittedImageRect(imageSize: image.size, container: proxy.size)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.06)

                Image(nsImage: image)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .offset(x: fitted.minX, y: fitted.minY)
                    .allowsHitTesting(false)

                ForEach(model.lines) { line in
                    let rect = viewRect(for: line.rect, in: fitted)
                    let selected = model.selectedLineIDs.contains(line.id)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.02))
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .strokeBorder(
                                    selected
                                        ? Color.accentColor
                                        : Color.accentColor.opacity(0.35),
                                    lineWidth: selected ? 1.4 : 0.8
                                )
                        )
                        .frame(width: max(rect.width, 1), height: max(rect.height, 1))
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                }

                if let dragRect {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.12))
                        .overlay(
                            Rectangle().stroke(
                                Color.accentColor.opacity(0.85),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                        )
                        .frame(width: dragRect.width, height: dragRect.height)
                        .offset(x: dragRect.minX, y: dragRect.minY)
                        .allowsHitTesting(false)
                }

                if model.isLoading {
                    ProgressView("正在识别…")
                        .controlSize(.small)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        handleDragChanged(at: value.location, fitted: fitted)
                    }
                    .onEnded { value in
                        handleDragEnded(at: value.location, fitted: fitted)
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
        )
    }

    private func fittedImageRect(imageSize: CGSize, container: CGSize) -> CGRect {
        guard imageSize.width > 0,
              imageSize.height > 0,
              container.width > 0,
              container.height > 0
        else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: (container.width - width) / 2,
            y: (container.height - height) / 2,
            width: width,
            height: height
        )
    }

    private func viewRect(for normalizedRect: CGRect, in fitted: CGRect) -> CGRect {
        CGRect(
            x: fitted.minX + normalizedRect.minX * fitted.width,
            y: fitted.minY + normalizedRect.minY * fitted.height,
            width: normalizedRect.width * fitted.width,
            height: normalizedRect.height * fitted.height
        )
    }

    private func normalizedPoint(_ point: CGPoint, fitted: CGRect) -> CGPoint {
        guard fitted.width > 0, fitted.height > 0 else { return .zero }
        return CGPoint(
            x: min(max((point.x - fitted.minX) / fitted.width, 0), 1),
            y: min(max((point.y - fitted.minY) / fitted.height, 0), 1)
        )
    }

    private func clampToImage(_ point: CGPoint, fitted: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, fitted.minX), fitted.maxX),
            y: min(max(point.y, fitted.minY), fitted.maxY)
        )
    }

    private func handleDragChanged(at location: CGPoint, fitted: CGRect) {
        guard !model.isLoading, fitted.width > 0, fitted.height > 0 else { return }

        if dragStart == nil {
            dragStart = location
            didDrag = false
            dragRect = nil
        }
        guard let start = dragStart else { return }

        let distance = hypot(location.x - start.x, location.y - start.y)
        guard didDrag || distance >= 4 else { return }
        didDrag = true

        let startPoint = clampToImage(start, fitted: fitted)
        let currentPoint = clampToImage(location, fitted: fitted)
        let rect = CGRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(currentPoint.x - startPoint.x),
            height: abs(currentPoint.y - startPoint.y)
        )
        dragRect = rect

        let normalizedRect = CGRect(
            x: (rect.minX - fitted.minX) / fitted.width,
            y: (rect.minY - fitted.minY) / fitted.height,
            width: rect.width / fitted.width,
            height: rect.height / fitted.height
        )
        let ids = Set(
            model.lines
                .filter { $0.rect.intersects(normalizedRect) }
                .map(\.id)
        )
        model.setSelection(ids)
    }

    private func handleDragEnded(at location: CGPoint, fitted: CGRect) {
        defer {
            dragStart = nil
            dragRect = nil
            didDrag = false
        }
        guard !model.isLoading, fitted.width > 0, fitted.height > 0 else { return }

        if didDrag { return }

        guard fitted.contains(location) else {
            model.clearSelection()
            return
        }

        let normalized = normalizedPoint(location, fitted: fitted)
        if let line = model.lines.first(where: { $0.rect.contains(normalized) }) {
            model.setSelection([line.id])
        } else {
            model.clearSelection()
        }
    }
}

@available(macOS 15.0, *)
private struct SystemTranslationSheet: View {
    let sourceText: String

    @Environment(\.dismiss) private var dismiss
    @State private var targetCode = "zh-Hans"
    @State private var configuration: TranslationSession.Configuration?
    @State private var translatedText = ""
    @State private var errorMessage: String?
    @State private var isTranslating = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "character.bubble")
                    .foregroundStyle(.tint)
                Text("翻译识别文字")
                    .font(.headline)
                Text("macOS 系统翻译")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Text("目标语言")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("目标语言", selection: $targetCode) {
                    ForEach(TranslationLanguages.all) { target in
                        Text(target.displayName).tag(target.code)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                Spacer()
                Button(isTranslating ? "翻译中…" : "翻译") {
                    startTranslation()
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceText.isEmpty || isTranslating)
            }

            translationSourceView

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("译文")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !translatedText.isEmpty {
                        Button(copied ? "已复制" : "复制译文") {
                            copyTranslation()
                        }
                        .controlSize(.small)
                    }
                }

                ScrollView {
                    Text(translatedText.isEmpty ? (isTranslating ? "正在翻译…" : "选择目标语言后点击翻译") : translatedText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(translatedText.isEmpty ? Color.secondary : Color.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                        .padding(8)
                }
                .frame(minHeight: 100, maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                )
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Text("使用 macOS 内置翻译。首次使用某个语言时，系统可能要求下载语言包；下载后在本机处理。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 580, height: 540)
        .onAppear {
            targetCode = TranslationLanguages.suggestedTarget(for: sourceText)
        }
        .translationTask(configuration) { session in
            do {
                try await session.prepareTranslation()
                let response = try await session.translate(sourceText)
                await MainActor.run {
                    translatedText = response.targetText
                    isTranslating = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isTranslating = false
                }
            }
        }
    }

    private var translationSourceView: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("原文")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(sourceText)
                .font(.system(size: 12.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 96, alignment: .topLeading)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.secondary.opacity(0.08))
                )
        }
    }

    private func startTranslation() {
        guard !sourceText.isEmpty else { return }
        isTranslating = true
        translatedText = ""
        errorMessage = nil
        copied = false
        configuration = nil

        let target = Locale.Language(identifier: targetCode)
        DispatchQueue.main.async {
            configuration = TranslationSession.Configuration(source: nil, target: target)
        }
    }

    private func copyTranslation() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)
        copied = true
    }
}

private struct LocalTranslationSheet: View {
    let sourceText: String

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var localService = LocalTranslationService.shared
    @State private var targetCode = "zh-Hans"
    @State private var translatedText = ""
    @State private var errorMessage: String?
    @State private var isTranslating = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "character.bubble")
                    .foregroundStyle(.tint)
                Text("翻译识别文字")
                    .font(.headline)
                Text("Hy-MT3 本地")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            localModelStatus

            HStack(spacing: 8) {
                Text("目标语言")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("目标语言", selection: $targetCode) {
                    ForEach(TranslationLanguages.all) { target in
                        Text(target.displayName).tag(target.code)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                Spacer()
                Button(translateButtonTitle) {
                    startTranslation()
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceText.isEmpty || isTranslating || !localService.isModelInstalled)
            }

            translationSourceView

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("译文")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !translatedText.isEmpty {
                        Button(copied ? "已复制" : "复制译文") {
                            copyTranslation()
                        }
                        .controlSize(.small)
                    }
                }

                ScrollView {
                    Text(translationPlaceholder)
                        .font(.system(size: 13.5))
                        .foregroundStyle(translatedText.isEmpty ? Color.secondary : Color.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                        .padding(8)
                }
                .frame(minHeight: 100, maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                )
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Text("Hy-MT3 在本机运行。首次加载模型约需数秒；模型闲置 5 分钟后自动卸载，以释放内存。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 580, height: 570)
        .onAppear {
            targetCode = TranslationLanguages.suggestedTarget(for: sourceText)
            if localService.isModelInstalled {
                Task {
                    try? await localService.prepare()
                }
            }
        }
    }

    private var translateButtonTitle: String {
        if isTranslating { return "翻译中…" }
        if localService.isServerStarting { return "加载模型…" }
        return "翻译"
    }

    private var translationPlaceholder: String {
        if !translatedText.isEmpty { return translatedText }
        if isTranslating { return "正在翻译…" }
        if localService.isServerStarting { return "正在加载本地翻译模型…" }
        if !localService.isModelInstalled { return "请先下载本地翻译模型" }
        return "选择目标语言后点击翻译"
    }

    @ViewBuilder
    private var localModelStatus: some View {
        switch localService.modelState {
        case .installed:
            EmptyView()
        case .notInstalled:
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("本地模型未安装")
                        .font(.caption.weight(.semibold))
                    Text("Hy-MT3-1.8B-Q4_K_M · 约 1.35 GB")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("下载模型") {
                    localService.downloadModel()
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
            )
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: progress)
                HStack {
                    Text("正在下载模型 \(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") {
                        localService.cancelDownload()
                    }
                    .controlSize(.small)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
            )
        case .verifying:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在校验模型…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
            )
        case .failed(let message):
            VStack(alignment: .leading, spacing: 5) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack {
                    Button("重试下载") {
                        localService.downloadModel()
                    }
                    .controlSize(.small)
                    Spacer()
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.08))
            )
        }
    }

    private var translationSourceView: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("原文")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(sourceText)
                .font(.system(size: 12.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 90, alignment: .topLeading)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.secondary.opacity(0.08))
                )
        }
    }

    private func startTranslation() {
        guard !sourceText.isEmpty, localService.isModelInstalled else { return }
        isTranslating = true
        translatedText = ""
        errorMessage = nil
        copied = false

        Task {
            do {
                let result = try await localService.translate(
                    text: sourceText,
                    targetCode: targetCode
                )
                translatedText = result
            } catch {
                errorMessage = error.localizedDescription
            }
            isTranslating = false
        }
    }

    private func copyTranslation() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)
        copied = true
    }
}

private struct OCRTranslationSheet: View {
    let sourceText: String
    let engine: TranslationEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if engine == .hyMT3 {
            LocalTranslationSheet(sourceText: sourceText)
        } else if #available(macOS 15.0, *) {
            SystemTranslationSheet(sourceText: sourceText)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "character.bubble")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("macOS 系统翻译需要 macOS 15 或更高版本")
                    .font(.headline)
                Text("可以在设置 → OCR 中改用 Hy-MT3 本地翻译。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("关闭") { dismiss() }
            }
            .padding(28)
            .frame(width: 420, height: 200)
        }
    }
}

private struct OCRResultView: View {
    @ObservedObject var model: OCRResultModel
    let settings: AppSettings
    let onCopySelection: () -> Void
    let onCopyBarcodes: () -> Void
    let onClose: () -> Void

    @State private var showsTranslation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "text.viewfinder")
                    .foregroundStyle(.tint)
                Text("识别结果")
                    .font(.headline)
                Spacer()
                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else if !model.lines.isEmpty {
                    Text("\(model.selectedCount) / \(model.lines.count) 行")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let errorMessage = model.errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if let image = model.image {
                    OCRLineImageSelector(model: model, image: image)
                        .frame(height: 220)
                    Text("拖动框选文字行，点击选择单行。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if !model.isLoading {
                    HStack(spacing: 8) {
                        Button("全选") { model.selectAll() }
                            .disabled(model.lines.isEmpty)
                        Button("清空") { model.clearSelection() }
                            .disabled(model.lines.isEmpty)
                        Spacer()
                    }

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $model.editableText)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(4)
                        if model.editableText.isEmpty {
                            Text("拖动或点击选择文字行，也可以直接编辑识别结果")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(minHeight: 70, maxHeight: 110)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    )

                    if !model.barcodes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("二维码 / 条码", systemImage: "qrcode")
                                .font(.caption.weight(.semibold))
                            ForEach(Array(model.barcodes.prefix(3)), id: \.self) { payload in
                                Text(payload)
                                    .font(.system(size: 11, design: .monospaced))
                                    .lineLimit(1)
                                    .textSelection(.enabled)
                            }
                            if model.barcodes.count > 3 {
                                Text("还有 \(model.barcodes.count - 3) 个…")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color.secondary.opacity(0.08))
                        )
                    }
                }
            }

            HStack(spacing: 8) {
                if !model.barcodes.isEmpty {
                    Button(model.barcodesCopied ? "已复制二维码" : "复制二维码") {
                        onCopyBarcodes()
                    }
                }
                Button {
                    showsTranslation = true
                } label: {
                    Label("翻译", systemImage: "character.bubble")
                }
                .disabled(model.editableText.isEmpty)
                Spacer()
                Button("关闭", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button(model.copied ? "已复制" : "复制选中") {
                    onCopySelection()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.editableText.isEmpty)
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 560)
        .sheet(isPresented: $showsTranslation) {
            OCRTranslationSheet(
                sourceText: model.editableText,
                engine: settings.translationEngine
            )
        }
    }
}

final class OCRPanelController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let model = OCRResultModel()
    private let settings: AppSettings
    var onClose: (() -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 650),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.title = "识别结果"
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 560, height: 560)
        panel.delegate = self

        let rootView = OCRResultView(
            model: model,
            settings: settings,
            onCopySelection: { [weak self] in self?.copySelection() },
            onCopyBarcodes: { [weak self] in self?.copyBarcodes() },
            onClose: { [weak self] in self?.close() }
        )
        panel.contentViewController = NSHostingController(rootView: rootView)
    }

    func setPreviewImage(_ image: NSImage) {
        model.image = image
    }

    func show(anchor: CGRect, screen: NSScreen) {
        let panelSize = panel.frame.size
        let margin: CGFloat = 12

        var origin = CGPoint(
            x: anchor.maxX + margin,
            y: anchor.midY - panelSize.height / 2
        )

        if origin.x + panelSize.width > screen.frame.maxX - margin {
            origin.x = anchor.minX - panelSize.width - margin
        }

        origin.x = min(
            max(origin.x, screen.frame.minX + margin),
            screen.frame.maxX - panelSize.width - margin
        )
        origin.y = min(
            max(origin.y, screen.frame.minY + margin),
            screen.frame.maxY - panelSize.height - margin
        )

        panel.setFrameOrigin(origin)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showCentered() {
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func setResult(_ result: OCRRecognition) {
        model.lines = result.lines
        model.selectedLineIDs = Set(result.lines.map(\.id))
        model.barcodes = result.barcodes
        model.isLoading = false
        model.errorMessage = nil
        model.copied = false
        model.barcodesCopied = false
        model.editableText = model.selectedText
    }

    func setError(_ message: String) {
        model.errorMessage = message
        model.isLoading = false
    }

    func close() {
        panel.close()
    }

    func windowWillClose(_ notification: Notification) {
        let callback = onClose
        onClose = nil
        callback?()
    }

    private func copySelection() {
        let text = model.editableText
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        model.copied = true
    }

    private func copyBarcodes() {
        let text = model.barcodes.joined(separator: "\n")
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        model.barcodesCopied = true
    }
}
