import AppKit
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

enum ScrollingCaptureError: LocalizedError {
    case permissionDenied
    case displayUnavailable
    case invalidRegion
    case captureFailed(String)
    case noFrame
    case noScroll
    case composeFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "需要屏幕录制权限才能滚动截图。"
        case .displayUnavailable:
            return "找不到当前显示器。"
        case .invalidRegion:
            return "选区太小，无法滚动截图。"
        case .captureFailed(let message):
            return "滚动截图捕获失败：\(message)"
        case .noFrame:
            return "没有捕获到有效画面。"
        case .noScroll:
            return "没有检测到滚动。请重新截图，并向下或向右滚动选区内容。"
        case .composeFailed:
            return "拼接长图失败。"
        }
    }
}

private final class ScrollingCaptureSource {
    let cropRect: CGRect
    let expectedWidth: Int
    let expectedHeight: Int

    private let filter: SCContentFilter
    private let configuration: SCStreamConfiguration

    init(display: DisplaySnapshot, selection: CGRect) async throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw ScrollingCaptureError.permissionDenied
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw ScrollingCaptureError.captureFailed(error.localizedDescription)
        }

        guard let screenDisplay = content.displays.first(where: { $0.displayID == display.displayID }) else {
            throw ScrollingCaptureError.displayUnavailable
        }

        let cropRect = display.pixelRect(forLocalRect: selection)
        guard cropRect.width >= 20, cropRect.height >= 20 else {
            throw ScrollingCaptureError.invalidRegion
        }

        let ownApplication = content.applications.first {
            $0.processID == ProcessInfo.processInfo.processIdentifier
        }

        if let ownApplication {
            filter = SCContentFilter(
                display: screenDisplay,
                excludingApplications: [ownApplication],
                exceptingWindows: []
            )
        } else {
            filter = SCContentFilter(display: screenDisplay, excludingWindows: [])
        }

        let configuration = SCStreamConfiguration()
        configuration.width = screenDisplay.width
        configuration.height = screenDisplay.height
        configuration.showsCursor = false
        configuration.captureResolution = .best

        self.cropRect = cropRect
        self.expectedWidth = display.image.width
        self.expectedHeight = display.image.height
        self.configuration = configuration
    }

    func captureRegion() async throws -> CGImage {
        let fullImage: CGImage
        do {
            fullImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
        } catch {
            throw ScrollingCaptureError.captureFailed(error.localizedDescription)
        }

        guard fullImage.width == expectedWidth, fullImage.height == expectedHeight else {
            throw ScrollingCaptureError.captureFailed("显示器尺寸在滚动截图期间发生了变化")
        }
        guard let cropped = fullImage.cropping(to: cropRect) else {
            throw ScrollingCaptureError.captureFailed("无法裁剪截取区域")
        }
        return cropped
    }
}

private final class ScrollRegionBorderView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        path.lineWidth = 2
        NSColor.controlAccentColor.withAlphaComponent(0.95).setStroke()
        path.stroke()
    }
}

private final class ScrollRegionIndicator {
    private let panel: NSPanel

    init(screenRect: CGRect) {
        let expanded = screenRect.insetBy(dx: -2, dy: -2)
        panel = NSPanel(
            contentRect: expanded,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 9)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.sharingType = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let borderView = ScrollRegionBorderView(frame: CGRect(origin: .zero, size: expanded.size))
        panel.contentView = borderView
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func close() {
        panel.close()
    }
}

final class ScrollHUDModel: ObservableObject {
    @Published var status = "准备中…"
    @Published var detail = ""
    @Published var isAutoScrolling = false
    @Published var autoScrollTitle = "自动向下滚动"
}

private struct ScrollHUDView: View {
    @ObservedObject var model: ScrollHUDModel
    let onAutoScroll: () -> Void
    let onFinish: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "scroll.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tint)
                Text("滚动截图")
                    .font(.headline)
                Spacer()
                Text(model.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text("请回到目标窗口，向下或向右滚动选区内容；停止后会自动完成。自动滚动会跟随当前滚动方向，把鼠标移到选区中心并发送滚轮事件，需要辅助功能权限。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(model.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                Button(model.isAutoScrolling ? "停止自动滚动" : model.autoScrollTitle) {
                    onAutoScroll()
                }
                .buttonStyle(.bordered)
                Button("取消", action: onCancel)
                    .buttonStyle(.bordered)
                Button("完成", action: onFinish)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 500, alignment: .leading)
        .background(
            Color(nsColor: .windowBackgroundColor).opacity(0.96),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
    }
}

private final class ScrollHUDWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class ScrollHUDController {
    let model = ScrollHUDModel()
    private let panel: NSPanel
    private let size = NSSize(width: 510, height: 170)

    init(
        onAutoScroll: @escaping () -> Void,
        onFinish: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        panel = ScrollHUDWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 10)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.sharingType = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let rootView = ScrollHUDView(
            model: model,
            onAutoScroll: onAutoScroll,
            onFinish: onFinish,
            onCancel: onCancel
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hostingView
        panel.setContentSize(size)
    }

    func bringToFront() {
        panel.orderFrontRegardless()
    }

    func show(on screen: NSScreen, selectionScreenRect: CGRect) {
        let screenFrame = screen.frame
        let margin: CGFloat = 16
        let topY = screenFrame.maxY - size.height - margin
        let bottomY = screenFrame.minY + margin
        let midX = screenFrame.midX - size.width / 2

        let candidates = [
            CGPoint(x: midX, y: topY),
            CGPoint(x: midX, y: bottomY),
            CGPoint(x: screenFrame.minX + margin, y: topY),
            CGPoint(x: screenFrame.maxX - size.width - margin, y: topY)
        ]

        var origin = candidates[0]
        for candidate in candidates {
            let rect = CGRect(origin: candidate, size: size)
            if !rect.insetBy(dx: -10, dy: -10).intersects(selectionScreenRect) {
                origin = candidate
                break
            }
        }

        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
    }

    func close() {
        panel.close()
    }
}

private struct LongScreenshotPreviewView: View {
    let image: NSImage
    let pixelWidth: Int
    let pixelHeight: Int
    let onCopy: () -> Bool
    let onSave: () -> Void
    let onClose: () -> Void

    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "scroll")
                    .foregroundStyle(.tint)
                Text("滚动截图预览")
                    .font(.headline)
                Spacer()
                Text("\(pixelWidth) × \(pixelHeight) px")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            Divider()

            GeometryReader { proxy in
                let displaySize = previewDisplaySize(
                    imageWidth: CGFloat(max(pixelWidth, 1)),
                    imageHeight: CGFloat(max(pixelHeight, 1)),
                    availableWidth: max(320, proxy.size.width - 32),
                    availableHeight: max(260, proxy.size.height - 32)
                )

                ScrollView([.vertical, .horizontal]) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: displaySize.width, height: displaySize.height)
                        .padding(16)
                }
            }

            Divider()

            HStack(spacing: 10) {
                if copied {
                    Label("已复制到剪贴板", systemImage: "checkmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭", action: onClose)
                Button("复制图片") {
                    if onCopy() {
                        copied = true
                    }
                }
                Button("保存…", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)
        }
        .frame(minWidth: 700, minHeight: 500)
    }

    private func previewDisplaySize(
        imageWidth: CGFloat,
        imageHeight: CGFloat,
        availableWidth: CGFloat,
        availableHeight: CGFloat
    ) -> CGSize {
        let aspect = imageWidth / imageHeight
        if imageHeight > imageWidth * 1.15 {
            return CGSize(width: availableWidth, height: availableWidth / aspect)
        }
        if imageWidth > imageHeight * 1.15 {
            return CGSize(width: availableHeight * aspect, height: availableHeight)
        }
        if availableWidth / availableHeight > aspect {
            return CGSize(width: availableHeight * aspect, height: availableHeight)
        }
        return CGSize(width: availableWidth, height: availableWidth / aspect)
    }
}

private final class LongScreenshotPreviewController: NSWindowController, NSWindowDelegate {
    let bitmap: NSBitmapImageRep
    let settings: AppSettings
    var onClose: (() -> Void)?

    private var hasClosed = false

    init(bitmap: NSBitmapImageRep, settings: AppSettings) {
        self.bitmap = bitmap
        self.settings = settings

        let image = NSImage(size: NSSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        image.addRepresentation(bitmap)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "滚动截图预览"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 500)
        window.center()

        super.init(window: window)

        window.delegate = self

        let rootView = LongScreenshotPreviewView(
            image: image,
            pixelWidth: bitmap.pixelsWide,
            pixelHeight: bitmap.pixelsHigh,
            onCopy: { [weak self] in self?.copyImage() ?? false },
            onSave: { [weak self] in self?.saveImage() },
            onClose: { [weak self] in self?.close() }
        )
        window.contentViewController = NSHostingController(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard !hasClosed else { return }
        hasClosed = true
        let callback = onClose
        onClose = nil
        callback?()
    }

    private func exportBitmap() -> NSBitmapImageRep {
        guard settings.beautifyExports,
              let beautified = ExportBeautifier.beautifiedBitmap(
                  from: bitmap,
                  background: settings.beautifyBackground
              )
        else {
            return bitmap
        }
        return beautified
    }

    private func copyImage() -> Bool {
        guard let data = exportBitmap().representation(using: .png, properties: [:]) else {
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        return true
    }

    private func saveImage() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [settings.saveFormat == .png ? .png : .jpeg]
        panel.nameFieldStringValue = defaultFileName()
        panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        panel.message = "选择滚动截图保存位置"

        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.isEmpty {
            url.appendPathExtension(settings.saveFormat.fileExtension)
        }

        do {
            let bitmap = exportBitmap()
            let data: Data?
            switch settings.saveFormat {
            case .png:
                data = bitmap.representation(using: .png, properties: [:])
            case .jpeg:
                let output: NSBitmapImageRep
                if settings.beautifyExports, settings.beautifyBackground == .transparent {
                    output = ExportBeautifier.beautifiedBitmap(
                        from: self.bitmap,
                        background: .light
                    ) ?? bitmap
                } else {
                    output = bitmap
                }
                data = output.representation(
                    using: .jpeg,
                    properties: [.compressionFactor: min(max(settings.jpegQuality, 0.3), 1.0)]
                )
            }
            guard let data else {
                throw ExportError.encodingFailed
            }
            try data.write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "保存失败"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }

    private func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "滚动截图_\(formatter.string(from: Date())).\(settings.saveFormat.fileExtension)"
    }
}

final class ScrollingScreenshotController {
    static private(set) var activeController: ScrollingScreenshotController?
    static var isCapturing: Bool {
        activeController?.captureActive == true
    }

    private let display: DisplaySnapshot
    private let selection: CGRect
    private let settings: AppSettings
    private let targetApp: NSRunningApplication?
    private let maxVerticalLength: Int
    private let maxHorizontalLength: Int

    private var hud: ScrollHUDController?
    private var regionIndicator: ScrollRegionIndicator?
    private var stitcher: ScrollStitcher?
    private var verticalProbe: ScrollStitcher?
    private var horizontalProbe: ScrollStitcher?
    private var lockedAxis: ScrollAxis?
    private var captureTask: Task<Void, Never>?
    private var autoScrollTask: Task<Void, Never>?
    private var previewController: LongScreenshotPreviewController?
    private var captureActive = false
    private var finishRequested = false
    private var cancelRequested = false
    private var isFinalizing = false
    private var startedAt = Date()

    private init(display: DisplaySnapshot, selection: CGRect, settings: AppSettings, targetApp: NSRunningApplication?) {
        self.display = display
        self.selection = selection
        self.settings = settings
        self.targetApp = targetApp

        let region = display.pixelRect(forLocalRect: selection)
        let pixelBudget = 30_000_000
        self.maxVerticalLength = min(
            20_000,
            max(4_000, pixelBudget / max(Int(region.width), 1))
        )
        self.maxHorizontalLength = min(
            30_000,
            max(6_000, pixelBudget / max(Int(region.height), 1))
        )
    }

    @discardableResult
    static func begin(
        display: DisplaySnapshot,
        selection: CGRect,
        settings: AppSettings,
        targetApp: NSRunningApplication?
    ) -> Bool {
        guard activeController == nil else { return false }
        let controller = ScrollingScreenshotController(
            display: display,
            selection: selection,
            settings: settings,
            targetApp: targetApp
        )
        activeController = controller
        controller.start()
        return true
    }

    private func start() {
        captureActive = true
        startedAt = Date()
        NSLog("ShotMark scroll: starting, target=\(targetApp?.localizedName ?? "nil")")

        let hudController = ScrollHUDController(
            onAutoScroll: { [weak self] in self?.toggleAutoScroll() },
            onFinish: { [weak self] in self?.requestFinish() },
            onCancel: { [weak self] in self?.cancelCapture() }
        )
        hud = hudController
        hudController.model.status = "准备中…"
        hudController.model.detail = "等待开始滚动"
        hudController.model.autoScrollTitle = settings.scrollDirection == .horizontal
            ? "自动向右滚动"
            : "自动向下滚动"

        let screenRect = screenRect(for: selection, in: display)
        let screen = NSScreen.screens.first {
            $0.frame.intersects(display.screenFrame)
        } ?? NSScreen.main
        if let screen {
            hudController.show(on: screen, selectionScreenRect: screenRect)
        }

        let indicator = ScrollRegionIndicator(screenRect: screenRect)
        regionIndicator = indicator
        indicator.show()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.activateTargetApp()
        }

        captureTask = Task { @MainActor [weak self] in
            await self?.runCapture()
        }
    }

    @MainActor
    private func runCapture() async {
        do {
            try await Task.sleep(nanoseconds: 480_000_000)
            if cancelRequested { finishCancelled(); return }

            activateTargetApp()
            hud?.model.status = "准备中…"
            hud?.model.detail = "正在初始化捕获"

            let source = try await ScrollingCaptureSource(display: display, selection: selection)
            NSLog("ShotMark scroll: capture source ready")
            if cancelRequested { finishCancelled(); return }

            var initialFrame: CGImage?
            var lastError: Error?
            for attempt in 1...4 {
                do {
                    initialFrame = try await source.captureRegion()
                    break
                } catch {
                    lastError = error
                    if attempt < 4 {
                        try? await Task.sleep(nanoseconds: 160_000_000)
                    }
                }
                if cancelRequested { finishCancelled(); return }
            }

            guard let initialFrame else {
                throw lastError ?? ScrollingCaptureError.noFrame
            }

            let autoScrollVertical = autoScrollTask != nil && settings.scrollDirection == .auto
            if let fixedAxis = settings.scrollDirection.fixedAxis ?? (autoScrollVertical ? .vertical : nil) {
                guard let fixedStitcher = ScrollStitcher(
                    initialFrame: initialFrame,
                    maximumLength: fixedAxis == .vertical
                        ? maxVerticalLength
                        : maxHorizontalLength,
                    axis: fixedAxis
                ) else {
                    throw ScrollingCaptureError.noFrame
                }
                self.stitcher = fixedStitcher
                self.lockedAxis = fixedAxis
                self.verticalProbe = nil
                self.horizontalProbe = nil
                hud?.model.status = "等待滚动…"
                hud?.model.detail = fixedAxis == .vertical
                    ? "向下滚动选区内容"
                    : "向右滚动选区内容"
                hud?.model.autoScrollTitle = fixedAxis == .vertical
                    ? "自动向下滚动"
                    : "自动向右滚动"
            } else {
                guard let verticalProbe = ScrollStitcher(
                    initialFrame: initialFrame,
                    maximumLength: maxVerticalLength,
                    axis: .vertical
                ),
                let horizontalProbe = ScrollStitcher(
                    initialFrame: initialFrame,
                    maximumLength: maxHorizontalLength,
                    axis: .horizontal
                ) else {
                    throw ScrollingCaptureError.noFrame
                }

                self.verticalProbe = verticalProbe
                self.horizontalProbe = horizontalProbe
                self.stitcher = nil
                self.lockedAxis = nil
                hud?.model.status = "等待滚动…"
                hud?.model.detail = "向下或向右滚动选区内容"
            }

            var consecutiveUnmatched = 0
            var consecutiveErrors = 0

            while !Task.isCancelled {
                if cancelRequested {
                    finishCancelled()
                    return
                }
                if finishRequested {
                    break
                }

                let now = Date()
                let elapsed = now.timeIntervalSince(startedAt)

                if let stitcher,
                   stitcher.hasNewContent,
                   let lastAppendAt = stitcher.lastAppendAt,
                   now.timeIntervalSince(lastAppendAt) > 3.0 {
                    break
                }

                if stitcher == nil, elapsed > 18.0 {
                    throw ScrollingCaptureError.noScroll
                }

                if elapsed > 45.0 {
                    break
                }

                if let stitcher, stitcher.totalLength >= stitcher.maximumLength {
                    break
                }

                try? await Task.sleep(nanoseconds: 110_000_000)
                if cancelRequested {
                    finishCancelled()
                    return
                }

                do {
                    let frame = try await source.captureRegion()
                    consecutiveErrors = 0

                    if let stitcher {
                        let result = stitcher.process(frame, now: Date())
                        switch result {
                        case .appended:
                            consecutiveUnmatched = 0
                            updateHUDForAppend(stitcher, axis: lockedAxis ?? stitcher.axis)
                            captureActive = true
                        case .unchanged:
                            consecutiveUnmatched = 0
                        case .unmatched:
                            consecutiveUnmatched += 1
                            if consecutiveUnmatched >= 4 {
                                break
                            }
                        }
                    } else {
                        guard let verticalProbe, let horizontalProbe else { break }
                        let verticalResult = verticalProbe.process(frame, now: Date())
                        let horizontalResult = horizontalProbe.process(frame, now: Date())

                        let verticalAppended: Bool
                        if case .appended = verticalResult { verticalAppended = true } else { verticalAppended = false }
                        let horizontalAppended: Bool
                        if case .appended = horizontalResult { horizontalAppended = true } else { horizontalAppended = false }

                        if verticalAppended || horizontalAppended {
                            let chosen: ScrollStitcher
                            let chosenAxis: ScrollAxis
                            if verticalAppended && horizontalAppended {
                                let verticalScore = verticalProbe.lastMatchScore ?? .infinity
                                let horizontalScore = horizontalProbe.lastMatchScore ?? .infinity
                                if verticalScore <= horizontalScore {
                                    chosen = verticalProbe
                                    chosenAxis = .vertical
                                } else {
                                    chosen = horizontalProbe
                                    chosenAxis = .horizontal
                                }
                            } else if verticalAppended {
                                chosen = verticalProbe
                                chosenAxis = .vertical
                            } else {
                                chosen = horizontalProbe
                                chosenAxis = .horizontal
                            }

                            stitcher = chosen
                            lockedAxis = chosenAxis
                            self.verticalProbe = nil
                            self.horizontalProbe = nil
                            consecutiveUnmatched = 0
                            captureActive = true
                            hud?.model.autoScrollTitle = chosenAxis == .vertical
                                ? "自动向下滚动"
                                : "自动向右滚动"
                            updateHUDForAppend(chosen, axis: chosenAxis)
                        } else {
                            let verticalUnchanged: Bool
                            if case .unchanged = verticalResult { verticalUnchanged = true } else { verticalUnchanged = false }
                            let horizontalUnchanged: Bool
                            if case .unchanged = horizontalResult { horizontalUnchanged = true } else { horizontalUnchanged = false }

                            if verticalUnchanged && horizontalUnchanged {
                                consecutiveUnmatched = 0
                            } else {
                                consecutiveUnmatched += 1
                                if consecutiveUnmatched >= 4 {
                                    break
                                }
                            }
                        }
                    }
                } catch {
                    consecutiveErrors += 1
                    if consecutiveErrors >= 4 {
                        if let stitcher, stitcher.hasNewContent {
                            break
                        }
                        throw error
                    }
                }
            }

            if cancelRequested {
                finishCancelled()
                return
            }

            finishCapture()
        } catch {
            fail(error)
        }
    }

    private func updateHUDForAppend(_ stitcher: ScrollStitcher, axis: ScrollAxis) {
        let direction = axis == .vertical ? "向下" : "向右"
        hud?.model.status = "\(direction)滚动…"
        hud?.model.detail = "已拼接 \(stitcher.appendedLength) px，共 \(stitcher.totalLength) px"
    }

    private func requestFinish() {
        if stitcher?.hasNewContent == true {
            stopAutoScroll()
            finishRequested = true
            hud?.model.status = "正在完成…"
            hud?.model.detail = "正在拼接长图"
        } else {
            hud?.model.status = "还没有滚动"
            hud?.model.detail = "请先向下或向右滚动选区内容"
        }
    }

    private func toggleAutoScroll() {
        if autoScrollTask != nil {
            stopAutoScroll()
            return
        }

        if !AccessibilityPermission.isTrusted {
            _ = AccessibilityPermission.request()
            if !AccessibilityPermission.isTrusted {
                showAccessibilityAlert()
                return
            }
        }

        let autoAxis: ScrollAxis
        if let lockedAxis {
            autoAxis = lockedAxis
        } else if let fixedAxis = settings.scrollDirection.fixedAxis {
            autoAxis = fixedAxis
        } else {
            autoAxis = .vertical
        }

        hud?.model.autoScrollTitle = autoAxis == .vertical
            ? "自动向下滚动"
            : "自动向右滚动"
        hud?.model.isAutoScrolling = true
        hud?.model.detail = autoAxis == .vertical
            ? "自动向下滚动中…"
            : "自动向右滚动中…"
        activateTargetApp()

        // Route wheel events to the selected content rather than to the HUD.
        CGWarpMouseCursorPosition(scrollTargetPoint())

        autoScrollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.postScroll(autoAxis)
                try? await Task.sleep(nanoseconds: 650_000_000)
            }
        }
    }

    private func stopAutoScroll() {
        autoScrollTask?.cancel()
        autoScrollTask = nil
        hud?.model.isAutoScrolling = false
        if !isFinalizing {
            if let stitcher {
                updateHUDForAppend(stitcher, axis: lockedAxis ?? stitcher.axis)
            } else {
                hud?.model.detail = "已停止自动滚动"
            }
        }
    }

    private func scrollTargetPoint() -> CGPoint {
        CGPoint(
            x: display.cgFrame.minX + selection.midX,
            y: display.cgFrame.minY + selection.midY
        )
    }

    private func postScroll(_ axis: ScrollAxis) {
        let event: CGEvent?
        switch axis {
        case .vertical:
            event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: -3,
                wheel2: 0,
                wheel3: 0
            )
        case .horizontal:
            event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 2,
                wheel1: 0,
                wheel2: -3,
                wheel3: 0
            )
        }

        guard let event else { return }
        event.location = scrollTargetPoint()
        event.post(tap: .cghidEventTap)
    }

    private func showAccessibilityAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "需要辅助功能权限"
        alert.informativeText = "自动滚动需要“辅助功能”权限来发送滚动事件。请在“系统设置 → 隐私与安全性 → 辅助功能”中允许 ShotMark，然后重试。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 20)
        if alert.runModal() == .alertFirstButtonReturn {
            AccessibilityPermission.openSettings()
        } else {
            activateTargetApp()
        }
    }

    private func cancelCapture() {
        guard !isFinalizing else { return }
        isFinalizing = true
        stopAutoScroll()
        cancelRequested = true
        captureActive = false
        captureTask?.cancel()
        hud?.close()
        hud = nil
        regionIndicator?.close()
        regionIndicator = nil
        ScrollingScreenshotController.activeController = nil
        activateTargetApp()
    }

    private func finishCancelled() {
        guard !isFinalizing else { return }
        isFinalizing = true
        stopAutoScroll()
        captureTask = nil
        captureActive = false
        hud?.close()
        hud = nil
        regionIndicator?.close()
        regionIndicator = nil
        ScrollingScreenshotController.activeController = nil
        activateTargetApp()
    }

    private func finishCapture() {
        guard !isFinalizing else { return }
        isFinalizing = true
        stopAutoScroll()
        captureActive = false
        captureTask = nil

        guard let stitcher, stitcher.hasNewContent else {
            hud?.close()
            hud = nil
            regionIndicator?.close()
            regionIndicator = nil
            ScrollingScreenshotController.activeController = nil
            showError(ScrollingCaptureError.noScroll)
            return
        }

        hud?.model.status = "正在完成…"
        hud?.model.detail = "正在拼接长图"

        guard let bitmap = stitcher.composedBitmap() else {
            hud?.close()
            hud = nil
            regionIndicator?.close()
            regionIndicator = nil
            ScrollingScreenshotController.activeController = nil
            showError(ScrollingCaptureError.composeFailed)
            return
        }

        NSLog("ShotMark scroll: finished with \(stitcher.totalWidth)x\(stitcher.totalHeight)px")
        self.stitcher = nil
        verticalProbe = nil
        horizontalProbe = nil
        hud?.close()
        hud = nil
        regionIndicator?.close()
        regionIndicator = nil

        let preview = LongScreenshotPreviewController(bitmap: bitmap, settings: settings)
        preview.onClose = { [weak self] in
            guard let self else { return }
            self.previewController = nil
            ScrollingScreenshotController.activeController = nil
            self.activateTargetApp()
        }
        previewController = preview
        preview.show()
    }

    private func fail(_ error: Error) {
        guard !isFinalizing else { return }
        isFinalizing = true
        stopAutoScroll()
        captureActive = false
        captureTask = nil
        hud?.close()
        hud = nil
        regionIndicator?.close()
        regionIndicator = nil
        ScrollingScreenshotController.activeController = nil
        showError(error)
    }

    private func showError(_ error: Error) {
        NSLog("ShotMark scroll: error \(error.localizedDescription)")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "滚动截图失败"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 20)
        alert.runModal()
        activateTargetApp()
    }

    private func activateTargetApp() {
        targetApp?.activate(options: [])
        hud?.bringToFront()
        regionIndicator?.show()
    }

    private func screenRect(for localRect: CGRect, in display: DisplaySnapshot) -> CGRect {
        CGRect(
            x: display.screenFrame.minX + localRect.minX,
            y: display.screenFrame.maxY - localRect.maxY,
            width: localRect.width,
            height: localRect.height
        )
    }
}
