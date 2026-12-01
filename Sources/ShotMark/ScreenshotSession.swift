import AppKit
import UniformTypeIdentifiers

final class ScreenshotSession {
    let capture: CaptureResult
    let settings: AppSettings
    let previousApp: NSRunningApplication?
    var onClose: (() -> Void)?

    private(set) var overlayControllers: [OverlayWindowController] = []
    weak var activeView: OverlayView?
    private(set) var activeDisplay: DisplaySnapshot?
    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []
    private(set) var selectedAnnotationID: UUID?

    private(set) var activeTool: AnnotationTool = .select
    private(set) var currentColor: NSColor = AnnotationPalette.colors[0]
    private(set) var currentLineWidth: CGFloat = 4
    private(set) var currentFontSize: CGFloat = 20
    private(set) var currentTextBackground = false

    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private(set) var toolbar: EditorToolbarView?
    private var ocrPanel: OCRPanelController?
    private var ocrTask: Task<Void, Never>?
    private var escapeKeyMonitor: Any?
    private var isClosed = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var selectedAnnotation: Annotation? {
        guard let selectedAnnotationID else { return nil }
        return annotations.first { $0.id == selectedAnnotationID }
    }

    var nextAnnotationNumber: Int {
        (annotations.compactMap { $0.tool == .number ? $0.number : nil }.max() ?? 0) + 1
    }

    init(capture: CaptureResult, settings: AppSettings, previousApp: NSRunningApplication?) {
        self.capture = capture
        self.settings = settings
        self.previousApp = previousApp
    }

    func present() {
        guard !capture.displays.isEmpty else {
            closeImmediately()
            return
        }

        for display in capture.displays {
            let controller = OverlayWindowController(display: display, session: self)
            overlayControllers.append(controller)
        }

        installEscapeKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        overlayControllers.forEach { $0.show() }

        let mouseLocation = NSEvent.mouseLocation
        let initialController = overlayControllers.first(where: {
            $0.display.screenFrame.contains(mouseLocation)
        }) ?? overlayControllers[0]

        activeView = initialController.view
        activeDisplay = initialController.display

        DispatchQueue.main.async { [weak self, weak initialController] in
            guard let self, let initialController, !self.isClosed else { return }
            initialController.makeKey()
        }
    }

    func canvasBecameActive(_ view: OverlayView) {
        guard !isClosed else { return }
        activeView = view
        activeDisplay = view.display
        view.window?.makeKeyAndOrderFront(nil)
        view.makeCanvasFirstResponder()
    }

    func commitInitialSelection(_ rect: CGRect, in view: OverlayView) {
        guard !isClosed else { return }
        let clipped = rect.intersection(view.bounds).standardized
        guard clipped.width >= 4, clipped.height >= 4 else { return }

        activeView = view
        activeDisplay = view.display
        selection = clipped
        annotations = []
        selectedAnnotationID = nil
        undoStack.removeAll()
        redoStack.removeAll()
        activeTool = .select
        installToolbar(on: view)
        persistCurrentSelection()

        view.window?.makeKeyAndOrderFront(nil)
        view.makeCanvasFirstResponder()
        refreshViews()
    }

    func updateSelection(_ rect: CGRect) {
        guard !isClosed, let activeView else { return }
        selection = rect.standardized.intersection(activeView.bounds)
        activeView.layoutToolbar()
        refreshViews()
    }

    @discardableResult
    func applySavedSelection(displayID: UInt32, rect: CGRect) -> Bool {
        guard !isClosed,
              let controller = overlayControllers.first(where: {
                  UInt32($0.display.displayID) == displayID
              })
        else { return false }

        let clipped = rect.intersection(controller.view.bounds).standardized
        guard clipped.width >= 4, clipped.height >= 4 else { return false }
        commitInitialSelection(clipped, in: controller.view)
        return true
    }

    private func persistCurrentSelection() {
        guard let display = activeDisplay, let selection else { return }
        settings.saveLastSelection(displayID: display.displayID, rect: selection)
    }

    func addAnnotation(_ annotation: Annotation) {
        guard !isClosed else { return }
        pushUndoSnapshot()
        annotations.append(annotation)
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func selectAnnotation(_ id: UUID?) {
        guard !isClosed else { return }
        if let id, let annotation = annotations.first(where: { $0.id == id }) {
            selectedAnnotationID = id
            currentColor = annotation.color
            currentLineWidth = annotation.lineWidth
            currentFontSize = annotation.fontSize
            if annotation.tool == .text {
                currentTextBackground = annotation.textBackground
            }
        } else {
            selectedAnnotationID = nil
        }
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func updateAnnotationLive(_ annotation: Annotation) {
        guard !isClosed,
              let index = annotations.firstIndex(where: { $0.id == annotation.id })
        else { return }
        annotations[index] = annotation
        activeView?.needsDisplay = true
    }

    func commitAnnotationEdit(previous: [Annotation]) {
        guard !isClosed else { return }
        undoStack.append(previous)
        if undoStack.count > 100 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func deleteSelectedAnnotation() {
        guard !isClosed,
              let selectedAnnotationID,
              let index = annotations.firstIndex(where: { $0.id == selectedAnnotationID })
        else { return }
        pushUndoSnapshot()
        annotations.remove(at: index)
        self.selectedAnnotationID = nil
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func updateAnnotationText(id: UUID, text: String) {
        guard !isClosed,
              !text.isEmpty,
              let index = annotations.firstIndex(where: { $0.id == id })
        else { return }
        guard annotations[index].text != text else { return }
        pushUndoSnapshot()
        annotations[index].text = text
        selectedAnnotationID = id
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func nudgeSelectedAnnotation(by delta: CGSize) {
        guard !isClosed,
              let selectedAnnotation,
              let selection
        else { return }

        let bounds = selectedAnnotation.displayBounds
        var dx = delta.width
        var dy = delta.height

        if bounds.width <= selection.width {
            dx = min(max(dx, selection.minX - bounds.minX), selection.maxX - bounds.maxX)
        } else {
            let centerX = min(max(bounds.midX + dx, selection.minX), selection.maxX)
            dx = centerX - bounds.midX
        }
        if bounds.height <= selection.height {
            dy = min(max(dy, selection.minY - bounds.minY), selection.maxY - bounds.maxY)
        } else {
            let centerY = min(max(bounds.midY + dy, selection.minY), selection.maxY)
            dy = centerY - bounds.midY
        }

        guard abs(dx) > 0.01 || abs(dy) > 0.01 else { return }
        pushUndoSnapshot()
        let moved = selectedAnnotation.translated(by: CGSize(width: dx, height: dy))
        if let index = annotations.firstIndex(where: { $0.id == selectedAnnotation.id }) {
            annotations[index] = moved
        }
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func undo() {
        guard !isClosed, let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        synchronizeSelectedAnnotationStyle()
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func redo() {
        guard !isClosed, let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        synchronizeSelectedAnnotationStyle()
        toolbar?.refresh()
        refreshViews()
        focusActiveCanvas()
    }

    func setTool(_ tool: AnnotationTool) {
        guard !isClosed else { return }
        if activeTool == .text {
            activeView?.commitInlineTextIfNeeded()
        }
        activeTool = tool
        if tool != .select {
            selectedAnnotationID = nil
        }
        toolbar?.refresh()
        activeView?.updateCursorForCurrentState()
        refreshViews()
        focusActiveCanvas()
    }

    func setCurrentColor(_ color: NSColor) {
        currentColor = color
        if let selectedAnnotation,
           let index = annotations.firstIndex(where: { $0.id == selectedAnnotation.id }),
           !selectedAnnotation.color.isEqual(color) {
            pushUndoSnapshot()
            annotations[index].color = color
            refreshViews()
        }
        toolbar?.refresh()
        focusActiveCanvas()
    }

    func setCurrentLineWidth(_ width: CGFloat) {
        currentLineWidth = width
        if let selectedAnnotation,
           selectedAnnotation.isResizable,
           let index = annotations.firstIndex(where: { $0.id == selectedAnnotation.id }),
           abs(selectedAnnotation.lineWidth - width) > 0.01 {
            pushUndoSnapshot()
            annotations[index].lineWidth = width
            refreshViews()
        }
        toolbar?.refresh()
        focusActiveCanvas()
    }

    func setCurrentFontSize(_ size: CGFloat) {
        currentFontSize = size
        if let selectedAnnotation,
           selectedAnnotation.tool == .text,
           let index = annotations.firstIndex(where: { $0.id == selectedAnnotation.id }),
           abs(selectedAnnotation.fontSize - size) > 0.01 {
            pushUndoSnapshot()
            annotations[index].fontSize = size
            refreshViews()
        }
        toolbar?.refresh()
        focusActiveCanvas()
    }

    func toggleCurrentTextBackground() {
        if let selectedAnnotation,
           selectedAnnotation.tool == .text,
           let index = annotations.firstIndex(where: { $0.id == selectedAnnotation.id }) {
            pushUndoSnapshot()
            annotations[index].textBackground.toggle()
            currentTextBackground = annotations[index].textBackground
            refreshViews()
        } else {
            currentTextBackground.toggle()
        }
        toolbar?.refresh()
        focusActiveCanvas()
    }

    @discardableResult
    func eraseAnnotations(at point: CGPoint) -> Bool {
        guard !isClosed else { return false }
        let matchingIDs = Set(
            annotations
                .filter { $0.interactionBounds.contains(point) }
                .map(\.id)
        )
        guard !matchingIDs.isEmpty else { return false }

        annotations.removeAll { matchingIDs.contains($0.id) }
        if let selectedAnnotationID, matchingIDs.contains(selectedAnnotationID) {
            self.selectedAnnotationID = nil
        }
        toolbar?.refresh()
        refreshViews()
        return true
    }

    private func pushUndoSnapshot() {
        undoStack.append(annotations)
        if undoStack.count > 100 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func synchronizeSelectedAnnotationStyle() {
        if let id = selectedAnnotationID,
           let annotation = annotations.first(where: { $0.id == id }) {
            currentColor = annotation.color
            currentLineWidth = annotation.lineWidth
            currentFontSize = annotation.fontSize
            if annotation.tool == .text {
                currentTextBackground = annotation.textBackground
            }
        } else {
            selectedAnnotationID = nil
        }
    }

    func focusActiveCanvas() {
        guard !isClosed, let activeView else { return }
        activeView.window?.makeKeyAndOrderFront(nil)
        activeView.window?.makeFirstResponder(activeView)
    }

    func copyImage() {
        guard !isClosed, let display = activeDisplay, let selection else { return }
        activeView?.commitInlineTextIfNeeded()
        persistCurrentSelection()

        do {
            var bitmap = try ExportService.renderedBitmap(
                display: display,
                selection: selection,
                annotations: annotations,
                arrowStyle: settings.arrowStyle
            )
            if settings.beautifyExports,
               let beautified = ExportBeautifier.beautifiedBitmap(
                   from: bitmap,
                   background: settings.beautifyBackground
               ) {
                bitmap = beautified
            }
            let pngData = bitmap.representation(using: .png, properties: [:])
            let tiffData = bitmap.tiffRepresentation

            guard pngData != nil || tiffData != nil else {
                throw ExportError.encodingFailed
            }

            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            var types: [NSPasteboard.PasteboardType] = []
            if pngData != nil { types.append(.png) }
            if tiffData != nil { types.append(.tiff) }
            pasteboard.declareTypes(types, owner: nil)
            if let pngData { pasteboard.setData(pngData, forType: .png) }
            if let tiffData { pasteboard.setData(tiffData, forType: .tiff) }

            closeSession()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func pinImage() {
        guard !isClosed,
              let display = activeDisplay,
              let selection
        else { return }

        activeView?.commitInlineTextIfNeeded()
        persistCurrentSelection()

        do {
            let bitmap = try ExportService.renderedBitmap(
                display: display,
                selection: selection,
                annotations: annotations,
                arrowStyle: settings.arrowStyle
            )
            let pinRect = screenRect(for: selection, in: display)
            PinnedScreenshotManager.shared.pin(bitmap: bitmap, screenRect: pinRect)
            closeSession()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func saveImage() {
        guard !isClosed,
              let display = activeDisplay,
              let selection
        else { return }

        activeView?.commitInlineTextIfNeeded()
        persistCurrentSelection()
        ocrPanel?.close()
        ocrPanel = nil
        focusActiveCanvas()

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = defaultFileName()
        panel.allowedContentTypes = [contentType(for: settings.saveFormat)]
        panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        panel.message = "选择截图保存位置"
        panel.level = .modalPanel

        // The screenshot overlay normally sits at screenSaver level. Lower it while
        // the system save panel is open so the panel is guaranteed to be visible.
        let previousLevels = overlayControllers.map { $0.window.level }
        overlayControllers.forEach { $0.window.level = .normal }

        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        for (controller, level) in zip(overlayControllers, previousLevels) {
            controller.window.level = level
        }

        guard response == .OK, var url = panel.url else {
            focusActiveCanvas()
            return
        }

        if url.pathExtension.isEmpty {
            url.appendPathExtension(settings.saveFormat.fileExtension)
        }

        do {
            let data = try ExportService.encodedData(
                display: display,
                selection: selection,
                annotations: annotations,
                format: settings.saveFormat,
                jpegQuality: settings.jpegQuality,
                arrowStyle: settings.arrowStyle,
                beautifyBackground: settings.beautifyExports
                    ? settings.beautifyBackground
                    : nil
            )
            try data.write(to: url, options: .atomic)
            closeSession()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func extractText() {
        guard !isClosed, let display = activeDisplay, let selection, let activeView else { return }
        activeView.commitInlineTextIfNeeded()

        let cleanImage: CGImage
        do {
            cleanImage = try ExportService.cleanImage(display: display, selection: selection)
        } catch {
            showError(error.localizedDescription)
            return
        }

        ocrPanel?.close()
        ocrTask?.cancel()

        let anchor = screenRect(for: selection, in: display)
        let screen = NSScreen.screens.first {
            $0.frame.intersects(display.screenFrame)
        } ?? NSScreen.main

        let controller = OCRPanelController(settings: settings)
        let previewImage = NSImage(
            cgImage: cleanImage,
            size: NSSize(width: cleanImage.width, height: cleanImage.height)
        )
        controller.setPreviewImage(previewImage)
        controller.onClose = { [weak self, weak controller] in
            guard let self, !self.isClosed else { return }
            if let controller, self.ocrPanel === controller {
                self.ocrPanel = nil
            }
            self.focusActiveCanvas()
        }
        ocrPanel = controller

        if let screen {
            controller.show(anchor: anchor, screen: screen)
        } else {
            controller.showCentered()
        }

        let languages = settings.ocrLanguages
        let engine = settings.ocrEngine
        ocrTask = Task { @MainActor [weak self, weak controller] in
            do {
                let result = try await OCRService.recognize(
                    image: cleanImage,
                    languages: languages,
                    engine: engine
                )
                guard !Task.isCancelled,
                      let self,
                      !self.isClosed,
                      let controller,
                      self.ocrPanel === controller
                else { return }
                controller.setResult(result)
            } catch {
                guard !Task.isCancelled,
                      let self,
                      !self.isClosed,
                      let controller,
                      self.ocrPanel === controller
                else { return }
                controller.setError(error.localizedDescription)
            }
        }
    }

    func cancel() {
        closeSession()
    }

    func startScrollingCapture() {
        guard !isClosed,
              let display = activeDisplay,
              let selection,
              let activeView
        else { return }

        let region = display.pixelRect(forLocalRect: selection)
        guard region.width >= 20, region.height >= 20 else {
            showError(ScrollingCaptureError.invalidRegion.localizedDescription)
            return
        }

        if !annotations.isEmpty {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "开始滚动截图？"
            alert.informativeText = "滚动截图会重新捕获选区，当前标注不会被带入长图。\n\n开始后请向下或向右滚动选区内容，停止滚动后会自动完成；也可以在提示条中启用自动向下滚动。"
            alert.addButton(withTitle: "继续")
            alert.addButton(withTitle: "取消")
            alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        activeView.cancelInlineText()
        persistCurrentSelection()

        let center = CGPoint(x: selection.midX, y: selection.midY)
        let selectedWindow = capture.windows.first {
            display.localRect(fromCGRect: $0.bounds).contains(center)
        }
        let windowApp = selectedWindow.flatMap {
            NSRunningApplication(processIdentifier: $0.ownerPID)
        }
        let scrollTarget = windowApp ?? previousApp

        guard ScrollingScreenshotController.begin(
            display: display,
            selection: selection,
            settings: settings,
            targetApp: scrollTarget
        ) else {
            showError("已经有一个滚动截图正在进行。")
            return
        }

        closeSession()
    }

    func installToolbar(on view: OverlayView) {
        if toolbar == nil {
            toolbar = EditorToolbarView(session: self)
        }
        guard let toolbar else { return }

        if toolbar.superview !== view {
            toolbar.removeFromSuperview()
            view.addSubview(toolbar)
        }
        view.layoutToolbar()
        toolbar.refresh()
    }

    private func refreshViews() {
        for controller in overlayControllers {
            controller.view.needsDisplay = true
        }
        activeView?.layoutToolbar()
    }

    private func closeSession() {
        guard !isClosed else { return }
        isClosed = true
        removeEscapeKeyMonitor()

        ocrTask?.cancel()
        ocrTask = nil
        ocrPanel?.close()
        ocrPanel = nil

        activeView?.cancelInlineText()
        toolbar?.removeFromSuperview()
        toolbar = nil

        for controller in overlayControllers {
            controller.window.orderOut(nil)
        }
        overlayControllers.removeAll()

        selection = nil
        annotations = []
        selectedAnnotationID = nil
        undoStack.removeAll()
        redoStack.removeAll()
        activeView = nil
        activeDisplay = nil

        onClose?()
        onClose = nil

        if settings.restorePreviousApp,
           let previousApp,
           previousApp.processIdentifier != getpid() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                previousApp.activate(options: [])
            }
        }
    }

    private func closeImmediately() {
        guard !isClosed else { return }
        isClosed = true
        removeEscapeKeyMonitor()
        onClose?()
        onClose = nil
    }

    private func installEscapeKeyMonitor() {
        guard escapeKeyMonitor == nil else { return }
        escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.isClosed, event.keyCode == 53 else {
                return event
            }
            // Let the system save panel / alert handle Escape first. Pressing Escape
            // again after cancelling a modal will exit the screenshot.
            guard NSApp.modalWindow == nil else {
                return event
            }
            self.cancel()
            return nil
        }
    }

    private func removeEscapeKeyMonitor() {
        if let escapeKeyMonitor {
            NSEvent.removeMonitor(escapeKeyMonitor)
            self.escapeKeyMonitor = nil
        }
    }

    private func showError(_ message: String) {
        guard !isClosed else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "ShotMark"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        alert.runModal()
        focusActiveCanvas()
    }

    private func screenRect(for localRect: CGRect, in display: DisplaySnapshot) -> CGRect {
        CGRect(
            x: display.screenFrame.minX + localRect.minX,
            y: display.screenFrame.maxY - localRect.maxY,
            width: localRect.width,
            height: localRect.height
        )
    }

    private func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "截图_\(formatter.string(from: Date())).\(settings.saveFormat.fileExtension)"
    }

    private func contentType(for format: SaveImageFormat) -> UTType {
        switch format {
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }
}
