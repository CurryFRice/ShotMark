import AppKit

private final class ColorSwatchButton: NSButton {
    var swatchColor: NSColor = .systemRed
    var isChosen = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(ovalIn: rect)
        swatchColor.setFill()
        path.fill()

        if isChosen {
            NSColor.white.setStroke()
            path.lineWidth = 2
        } else {
            NSColor.black.withAlphaComponent(0.38).setStroke()
            path.lineWidth = 1
        }
        path.stroke()
    }
}

private final class LineWidthButton: NSButton {
    var lineWidthValue: CGFloat = 3 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let lineHeight = min(max(lineWidthValue, 2), 7)
        let lineRect = CGRect(
            x: 6,
            y: bounds.midY - lineHeight / 2,
            width: bounds.width - 12,
            height: lineHeight
        )
        NSColor.white.withAlphaComponent(0.9).setFill()
        NSBezierPath(roundedRect: lineRect, xRadius: lineHeight / 2, yRadius: lineHeight / 2).fill()
    }
}

private final class FontSizeButton: NSButton {
    var fontSizeValue: CGFloat = 20 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let markerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.82)
        ]

        let marker = "A" as NSString
        let value = "\(Int(fontSizeValue))" as NSString
        let markerSize = marker.size(withAttributes: markerAttributes)
        let valueSize = value.size(withAttributes: valueAttributes)
        let gap: CGFloat = 2
        let totalWidth = markerSize.width + gap + valueSize.width
        let x = max(2, (bounds.width - totalWidth) / 2)
        let markerY = (bounds.height - markerSize.height) / 2
        let valueY = (bounds.height - valueSize.height) / 2 + 0.5

        marker.draw(at: CGPoint(x: x, y: markerY), withAttributes: markerAttributes)
        value.draw(
            at: CGPoint(x: x + markerSize.width + gap, y: valueY),
            withAttributes: valueAttributes
        )
    }
}

private final class TextBackgroundButton: NSButton {
    var isOn = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let backgroundRect = bounds.insetBy(dx: 3.5, dy: 4.5)
        let background = NSBezierPath(
            roundedRect: backgroundRect,
            xRadius: 5,
            yRadius: 5
        )
        if isOn {
            NSColor.controlAccentColor.withAlphaComponent(0.9).setFill()
        } else {
            NSColor.white.withAlphaComponent(0.12).setFill()
        }
        background.fill()

        if !isOn {
            NSColor.white.withAlphaComponent(0.2).setStroke()
            background.lineWidth = 1
            background.stroke()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: isOn ? NSColor.white : NSColor.white.withAlphaComponent(0.85)
        ]
        let text = "A" as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            withAttributes: attributes
        )
    }
}

final class EditorToolbarView: NSView {
    weak var session: ScreenshotSession?
    private(set) var preferredSize: NSSize = .zero

    private var toolButtons: [AnnotationTool: NSButton] = [:]
    private var colorButtons: [ColorSwatchButton] = []
    private var undoButton: NSButton!
    private var redoButton: NSButton!
    private var deleteButton: NSButton!
    private var widthButton: LineWidthButton!
    private var fontSizeButton: FontSizeButton!
    private var textBackgroundButton: TextBackgroundButton!

    private var tipInfos: [ObjectIdentifier: ToolbarTipInfo] = [:]
    private var tooltipView: ToolbarTooltipView?
    private var hoverMonitor: Any?
    private var hoverWorkItem: DispatchWorkItem?
    private var hideWorkItem: DispatchWorkItem?
    private weak var pendingHoverButton: NSButton?
    private var tooltipTrackingArea: NSTrackingArea?
    private var buttonHoverAreas: [ObjectIdentifier: NSButton] = [:]
    private var buttonHoverTrackingAreas: [NSTrackingArea] = []

    private let toolbarHeight: CGFloat = 44
    private let outerPadding: CGFloat = 8
    private let hoverDelay: TimeInterval = 0.05

    init(session: ScreenshotSession) {
        self.session = session
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeHoverMonitor()
    }

    override var isFlipped: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        if window != nil {
            installHoverMonitor()
        } else {
            removeHoverMonitor()
            hideTooltip()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tooltipTrackingArea {
            removeTrackingArea(tooltipTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tooltipTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hideTooltip()
    }

    override func mouseEntered(with event: NSEvent) {
        guard let area = event.trackingArea,
              let button = buttonHoverAreas[ObjectIdentifier(area)]
        else { return }
        // Hover is intentionally immediate: moving over a toolbar control should
        // explain it without requiring a click.
        showTooltip(for: button, autoHideAfter: nil)
    }

    private func installButtonHoverTracking() {
        for button in subviews.compactMap({ $0 as? NSButton }) {
            guard tipInfos[ObjectIdentifier(button)] != nil else { continue }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            button.addTrackingArea(area)
            buttonHoverAreas[ObjectIdentifier(area)] = button
            buttonHoverTrackingAreas.append(area)
        }
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview == nil {
            hideTooltip()
            tooltipView?.removeFromSuperview()
            tooltipView = nil
        }
        super.viewWillMove(toSuperview: newSuperview)
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let moved = frame.origin != newOrigin
        super.setFrameOrigin(newOrigin)
        if moved {
            hideTooltip()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let resized = frame.size != newSize
        super.setFrameSize(newSize)
        if resized {
            hideTooltip()
        }
    }

    private func build() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 0.94).cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        var x = outerPadding

        for tool in AnnotationTool.allCases {
            let button = makeToolButton(tool)
            button.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
            addSubview(button)
            toolButtons[tool] = button
            registerTip(button, Self.tip(for: tool))
            x += 30
        }

        x += 2
        x = addSeparator(at: x)

        for (index, color) in AnnotationPalette.colors.enumerated() {
            let button = ColorSwatchButton()
            button.isBordered = false
            button.title = ""
            button.target = self
            button.action = #selector(colorTapped(_:))
            button.tag = index
            button.swatchColor = color
            button.frame = CGRect(x: x, y: (toolbarHeight - 18) / 2, width: 18, height: 18)
            addSubview(button)
            colorButtons.append(button)
            registerTip(button, ToolbarTipInfo(
                title: "标注颜色",
                detail: "点击切换当前标注颜色",
                shortcut: nil,
                symbol: "paintpalette"
            ))
            x += 21
        }

        x += 2
        x = addSeparator(at: x)

        widthButton = LineWidthButton()
        widthButton.isBordered = false
        widthButton.title = ""
        widthButton.target = self
        widthButton.action = #selector(widthTapped)
        widthButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 38, height: 28)
        addSubview(widthButton)
        registerTip(widthButton, ToolbarTipInfo(
            title: "线宽 / 笔刷大小",
            detail: "点击切换 2 / 4 / 6；马赛克和模糊使用笔刷宽度",
            shortcut: nil,
            symbol: "lineweight"
        ))
        x += 44

        fontSizeButton = FontSizeButton()
        fontSizeButton.isBordered = false
        fontSizeButton.title = ""
        fontSizeButton.target = self
        fontSizeButton.action = #selector(fontSizeTapped)
        fontSizeButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 40, height: 28)
        addSubview(fontSizeButton)
        registerTip(fontSizeButton, ToolbarTipInfo(
            title: "文字字号",
            detail: "点击切换文字字号",
            shortcut: nil,
            symbol: "textformat.size"
        ))
        x += 44

        textBackgroundButton = TextBackgroundButton()
        textBackgroundButton.isBordered = false
        textBackgroundButton.title = ""
        textBackgroundButton.target = self
        textBackgroundButton.action = #selector(textBackgroundTapped)
        textBackgroundButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(textBackgroundButton)
        registerTip(textBackgroundButton, ToolbarTipInfo(
            title: "文字底色",
            detail: "给文字标注加/去底色",
            shortcut: nil,
            symbol: "highlighter"
        ))
        x += 32

        x = addSeparator(at: x)

        undoButton = makeActionButton(
            symbol: "arrow.uturn.backward",
            tooltip: "撤销 (⌘Z)",
            action: #selector(undoTapped)
        )
        undoButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(undoButton)
        registerTip(undoButton, ToolbarTipInfo(
            title: "撤销",
            detail: "撤销上一步标注操作",
            shortcut: "⌘Z",
            symbol: "arrow.uturn.backward"
        ))
        x += 30

        redoButton = makeActionButton(
            symbol: "arrow.uturn.forward",
            tooltip: "重做 (⇧⌘Z)",
            action: #selector(redoTapped)
        )
        redoButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(redoButton)
        registerTip(redoButton, ToolbarTipInfo(
            title: "重做",
            detail: "恢复刚撤销的标注操作",
            shortcut: "⇧⌘Z",
            symbol: "arrow.uturn.forward"
        ))
        x += 30

        deleteButton = makeActionButton(
            symbol: "trash",
            tooltip: "删除选中标注 (Delete)",
            action: #selector(deleteSelectedAnnotation)
        )
        deleteButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(deleteButton)
        registerTip(deleteButton, ToolbarTipInfo(
            title: "删除选中标注",
            detail: "删除当前选中的标注",
            shortcut: "Delete",
            symbol: "trash"
        ))
        x += 30

        x = addSeparator(at: x)

        let pinButton = makeActionButton(
            symbol: "pin",
            tooltip: "贴到屏幕",
            action: #selector(pinTapped)
        )
        pinButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(pinButton)
        registerTip(pinButton, ToolbarTipInfo(
            title: "贴到屏幕",
            detail: "把当前截图固定为桌面贴图",
            shortcut: nil,
            symbol: "pin"
        ))
        x += 30

        let scrollButton = makeActionButton(
            symbol: "scroll.fill",
            tooltip: "滚动截图（向下或向右，可自动滚动）",
            action: #selector(scrollTapped)
        )
        scrollButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(scrollButton)
        registerTip(scrollButton, ToolbarTipInfo(
            title: "滚动截图",
            detail: "把选区拼成向下或向右的长图",
            shortcut: nil,
            symbol: "scroll.fill"
        ))
        x += 30

        let ocrButton = makeActionButton(
            symbol: "text.viewfinder",
            tooltip: "提取文字 / 识别二维码",
            action: #selector(ocrTapped)
        )
        ocrButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(ocrButton)
        registerTip(ocrButton, ToolbarTipInfo(
            title: "OCR 提取文字",
            detail: "识别文字和二维码，可在设置切换引擎",
            shortcut: nil,
            symbol: "text.viewfinder"
        ))
        x += 30

        let saveButton = makeActionButton(
            symbol: "square.and.arrow.down",
            tooltip: "保存到本地…",
            action: #selector(saveTapped)
        )
        saveButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(saveButton)
        registerTip(saveButton, ToolbarTipInfo(
            title: "保存到本地",
            detail: "每次弹出保存面板选择位置",
            shortcut: "⌘S",
            symbol: "square.and.arrow.down"
        ))
        x += 30

        let copyButton = makeActionButton(
            symbol: "doc.on.doc",
            tooltip: "复制图片 (Enter)",
            action: #selector(copyTapped)
        )
        copyButton.contentTintColor = NSColor(srgbRed: 0.37, green: 0.72, blue: 1.0, alpha: 1)
        copyButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(copyButton)
        registerTip(copyButton, ToolbarTipInfo(
            title: "复制图片",
            detail: "复制到剪贴板并退出截图",
            shortcut: "Enter",
            symbol: "doc.on.doc"
        ))
        x += 30

        let cancelButton = makeActionButton(
            symbol: "xmark",
            tooltip: "取消 (Esc)",
            action: #selector(cancelTapped)
        )
        cancelButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(cancelButton)
        registerTip(cancelButton, ToolbarTipInfo(
            title: "取消截图",
            detail: "不保存直接退出",
            shortcut: "Esc",
            symbol: "xmark"
        ))
        x += 28

        x += outerPadding
        preferredSize = NSSize(width: ceil(x), height: toolbarHeight)
        frame = CGRect(origin: .zero, size: preferredSize)
        refresh()
        installButtonHoverTracking()
    }


    private static func tip(for tool: AnnotationTool) -> ToolbarTipInfo {
        let detail: String
        switch tool {
        case .select:
            detail = "点击选择标注；拖动移动或调整大小"
        case .eraser:
            detail = "点击或拖过标注即可删除"
        case .rectangle:
            detail = "拖动画矩形框"
        case .ellipse:
            detail = "拖动画椭圆"
        case .arrow:
            detail = "拖动画箭头"
        case .pen:
            detail = "按住鼠标自由绘制"
        case .highlighter:
            detail = "半透明高亮笔迹"
        case .text:
            detail = "点击输入文字，双击已有文字可编辑"
        case .number:
            detail = "点击放置自动递增序号"
        case .ruler:
            detail = "拖动画像素测量线"
        case .mosaic:
            detail = "涂抹遮挡隐私内容，线宽控制笔刷"
        case .blur:
            detail = "涂抹模糊隐私内容，线宽控制笔刷"
        }
        return ToolbarTipInfo(
            title: tool.label,
            detail: detail,
            shortcut: tool.keyboardCharacter?.uppercased(),
            symbol: tool.symbolName
        )
    }

    private func registerTip(_ button: NSButton, _ tip: ToolbarTipInfo) {
        tipInfos[ObjectIdentifier(button)] = tip
        button.toolTip = nil
        button.setAccessibilityLabel(tip.title)
        button.setAccessibilityHelp(tip.detail)
    }

    private func installHoverMonitor() {
        guard hoverMonitor == nil else { return }
        hoverMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.type == .mouseMoved {
                self.updateHover(at: self.convert(event.locationInWindow, from: nil))
            } else {
                self.hideTooltip()
            }
            return event
        }
    }

    private func removeHoverMonitor() {
        if let hoverMonitor {
            NSEvent.removeMonitor(hoverMonitor)
            self.hoverMonitor = nil
        }
    }

    private func updateHover(at point: CGPoint) {
        if bounds.contains(point), let button = button(at: point) {
            scheduleHover(for: button)
        } else {
            hideTooltip()
        }
    }

    private func button(at point: CGPoint) -> NSButton? {
        var view = hitTest(point)
        while let current = view {
            if let button = current as? NSButton {
                return button
            }
            view = current.superview
        }
        return nil
    }

    private func scheduleHover(for button: NSButton) {
        guard tipInfos[ObjectIdentifier(button)] != nil else { return }
        if pendingHoverButton === button { return }

        hoverWorkItem?.cancel()
        pendingHoverButton = button
        let work = DispatchWorkItem { [weak self, weak button] in
            guard let self, let button, self.tipInfos[ObjectIdentifier(button)] != nil else {
                return
            }
            self.showTooltip(for: button, autoHideAfter: nil)
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: work)
    }

    func showTooltip(for button: NSButton, autoHideAfter: TimeInterval?) {
        guard let tip = tipInfos[ObjectIdentifier(button)],
              let host = superview
        else { return }

        let view: ToolbarTooltipView
        if let tooltipView {
            view = tooltipView
            view.applyTip(tip)
        } else {
            view = ToolbarTooltipView(tip: tip)
            tooltipView = view
        }

        if view.superview !== host {
            view.removeFromSuperview()
            host.addSubview(view, positioned: .above, relativeTo: self)
        }

        let size = view.preferredSize
        view.frame = tooltipFrame(
            size: size,
            button: button,
            host: host
        )
        view.isHidden = false
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        pendingHoverButton = button
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if let autoHideAfter {
            let work = DispatchWorkItem { [weak self] in
                self?.hideTooltip()
            }
            hideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + autoHideAfter, execute: work)
        }
    }

    private func tooltipFrame(size: NSSize, button: NSButton, host: NSView) -> CGRect {
        let buttonRect = button.convert(button.bounds, to: host)
        let toolbarRect = convert(bounds, to: host)
        let gap: CGFloat = 8
        let edge: CGFloat = 8

        var y: CGFloat
        if host.isFlipped {
            let below = toolbarRect.maxY + gap
            if below + size.height <= host.bounds.maxY - edge {
                y = below
            } else {
                y = toolbarRect.minY - gap - size.height
            }
            y = min(max(edge, y), max(edge, host.bounds.maxY - size.height - edge))
        } else {
            let below = toolbarRect.minY - gap - size.height
            if below >= edge {
                y = below
            } else {
                y = toolbarRect.maxY + gap
            }
            y = min(max(edge, y), max(edge, host.bounds.maxY - size.height - edge))
        }

        var x = buttonRect.midX - size.width / 2
        x = min(max(edge, x), max(edge, host.bounds.maxX - size.width - edge))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func hideTooltip() {
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        pendingHoverButton = nil
        hideWorkItem?.cancel()
        hideWorkItem = nil
        tooltipView?.isHidden = true
    }

    private func makeToolButton(_ tool: AnnotationTool) -> NSButton {
        let image = NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: tool.label)
        image?.isTemplate = true
        let button = NSButton(image: image ?? NSImage(), target: self, action: #selector(toolTapped(_:)))
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .white
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.focusRingType = .none
        button.identifier = NSUserInterfaceItemIdentifier(tool.rawValue)
        return button
    }

    private func makeActionButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        image?.isTemplate = true
        let button = NSButton(image: image ?? NSImage(), target: self, action: action)
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .white
        button.focusRingType = .none
        button.toolTip = tooltip
        return button
    }

    private func addSeparator(at x: CGFloat) -> CGFloat {
        let separator = NSView(frame: CGRect(x: x + 5, y: 11, width: 1, height: toolbarHeight - 22))
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.13).cgColor
        addSubview(separator)
        return x + 12
    }

    func refresh() {
        guard let session else { return }

        for (tool, button) in toolButtons {
            let selected = session.activeTool == tool
            button.layer?.backgroundColor = selected
                ? NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
                : NSColor.clear.cgColor
        }

        for button in colorButtons {
            button.isChosen = button.swatchColor.isEqual(session.currentColor)
        }

        widthButton.lineWidthValue = session.currentLineWidth
        fontSizeButton.fontSizeValue = session.currentFontSize
        textBackgroundButton.isOn = session.currentTextBackground
        let effectActive = session.activeTool.isEffectBrush
            || session.selectedAnnotation?.tool.isEffectBrush == true
        widthButton.toolTip = effectActive
            ? "笔刷大小（点击切换）"
            : "线宽（点击切换）"
        undoButton.isEnabled = session.canUndo
        redoButton.isEnabled = session.canRedo
        undoButton.alphaValue = session.canUndo ? 1 : 0.35
        redoButton.alphaValue = session.canRedo ? 1 : 0.35

        let canDelete = session.selectedAnnotationID != nil
        deleteButton.isEnabled = canDelete
        deleteButton.alphaValue = canDelete ? 1 : 0.35
    }

    @objc private func toolTapped(_ sender: NSButton) {
        guard let session,
              let id = sender.identifier?.rawValue,
              let tool = AnnotationTool(rawValue: id)
        else { return }
        session.setTool(tool)
        showTooltip(for: sender, autoHideAfter: 1.35)
        session.focusActiveCanvas()
    }

    @objc private func colorTapped(_ sender: NSButton) {
        guard let session, sender.tag >= 0, sender.tag < AnnotationPalette.colors.count else { return }
        session.setCurrentColor(AnnotationPalette.colors[sender.tag])
        showTooltip(for: sender, autoHideAfter: 1.1)
        session.focusActiveCanvas()
    }

    @objc private func widthTapped() {
        guard let session else { return }
        let widths: [CGFloat] = [2, 4, 6]
        let currentIndex = widths.firstIndex(where: { abs($0 - session.currentLineWidth) < 0.5 }) ?? 0
        session.setCurrentLineWidth(widths[(currentIndex + 1) % widths.count])
        showTooltip(for: widthButton, autoHideAfter: 1.1)
        session.focusActiveCanvas()
    }

    @objc private func fontSizeTapped() {
        guard let session else { return }
        let sizes: [CGFloat] = [14, 18, 22, 28, 36, 48]
        let currentIndex = sizes.firstIndex(where: { abs($0 - session.currentFontSize) < 0.5 }) ?? 2
        session.setCurrentFontSize(sizes[(currentIndex + 1) % sizes.count])
        showTooltip(for: fontSizeButton, autoHideAfter: 1.1)
        session.focusActiveCanvas()
    }

    @objc private func textBackgroundTapped() {
        session?.toggleCurrentTextBackground()
        if let textBackgroundButton {
            showTooltip(for: textBackgroundButton, autoHideAfter: 1.1)
        }
        session?.focusActiveCanvas()
    }

    @objc private func undoTapped() {
        session?.undo()
        session?.focusActiveCanvas()
    }

    @objc private func redoTapped() {
        session?.redo()
        session?.focusActiveCanvas()
    }

    @objc private func deleteSelectedAnnotation() {
        session?.deleteSelectedAnnotation()
        session?.focusActiveCanvas()
    }

    @objc private func pinTapped() {
        session?.pinImage()
    }

    @objc private func scrollTapped() {
        session?.startScrollingCapture()
    }

    @objc private func ocrTapped() {
        session?.extractText()
    }

    @objc private func saveTapped() {
        session?.saveImage()
    }

    @objc private func copyTapped() {
        session?.copyImage()
    }

    @objc private func cancelTapped() {
        session?.cancel()
    }
}
