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

    private let toolbarHeight: CGFloat = 44
    private let outerPadding: CGFloat = 8

    init(session: ScreenshotSession) {
        self.session = session
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { false }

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
            button.toolTip = "颜色 \(index + 1)"
            button.frame = CGRect(x: x, y: (toolbarHeight - 18) / 2, width: 18, height: 18)
            addSubview(button)
            colorButtons.append(button)
            x += 21
        }

        x += 2
        x = addSeparator(at: x)

        widthButton = LineWidthButton()
        widthButton.isBordered = false
        widthButton.title = ""
        widthButton.target = self
        widthButton.action = #selector(widthTapped)
        widthButton.toolTip = "线宽 / 笔刷大小（点击切换）"
        widthButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 38, height: 28)
        addSubview(widthButton)
        x += 44

        fontSizeButton = FontSizeButton()
        fontSizeButton.isBordered = false
        fontSizeButton.title = ""
        fontSizeButton.target = self
        fontSizeButton.action = #selector(fontSizeTapped)
        fontSizeButton.toolTip = "文字字号（点击切换）"
        fontSizeButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 40, height: 28)
        addSubview(fontSizeButton)
        x += 44

        textBackgroundButton = TextBackgroundButton()
        textBackgroundButton.isBordered = false
        textBackgroundButton.title = ""
        textBackgroundButton.target = self
        textBackgroundButton.action = #selector(textBackgroundTapped)
        textBackgroundButton.toolTip = "文字底色（点击切换）"
        textBackgroundButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(textBackgroundButton)
        x += 32

        x = addSeparator(at: x)

        undoButton = makeActionButton(
            symbol: "arrow.uturn.backward",
            tooltip: "撤销 (⌘Z)",
            action: #selector(undoTapped)
        )
        undoButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(undoButton)
        x += 30

        redoButton = makeActionButton(
            symbol: "arrow.uturn.forward",
            tooltip: "重做 (⇧⌘Z)",
            action: #selector(redoTapped)
        )
        redoButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(redoButton)
        x += 30

        deleteButton = makeActionButton(
            symbol: "trash",
            tooltip: "删除选中标注 (Delete)",
            action: #selector(deleteSelectedAnnotation)
        )
        deleteButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(deleteButton)
        x += 30

        x = addSeparator(at: x)

        let pinButton = makeActionButton(
            symbol: "pin",
            tooltip: "贴到屏幕",
            action: #selector(pinTapped)
        )
        pinButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(pinButton)
        x += 30

        let scrollButton = makeActionButton(
            symbol: "scroll.fill",
            tooltip: "滚动截图（向下或向右，可自动滚动）",
            action: #selector(scrollTapped)
        )
        scrollButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(scrollButton)
        x += 30

        let ocrButton = makeActionButton(
            symbol: "text.viewfinder",
            tooltip: "提取文字 / 识别二维码",
            action: #selector(ocrTapped)
        )
        ocrButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(ocrButton)
        x += 30

        let saveButton = makeActionButton(
            symbol: "square.and.arrow.down",
            tooltip: "保存到本地…",
            action: #selector(saveTapped)
        )
        saveButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(saveButton)
        x += 30

        let copyButton = makeActionButton(
            symbol: "doc.on.doc",
            tooltip: "复制图片 (Enter)",
            action: #selector(copyTapped)
        )
        copyButton.contentTintColor = NSColor(srgbRed: 0.37, green: 0.72, blue: 1.0, alpha: 1)
        copyButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(copyButton)
        x += 30

        let cancelButton = makeActionButton(
            symbol: "xmark",
            tooltip: "取消 (Esc)",
            action: #selector(cancelTapped)
        )
        cancelButton.frame = CGRect(x: x, y: (toolbarHeight - 28) / 2, width: 28, height: 28)
        addSubview(cancelButton)
        x += 28

        x += outerPadding
        preferredSize = NSSize(width: ceil(x), height: toolbarHeight)
        frame = CGRect(origin: .zero, size: preferredSize)
        refresh()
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
        button.toolTip = tool.label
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
        session.focusActiveCanvas()
    }

    @objc private func colorTapped(_ sender: NSButton) {
        guard let session, sender.tag >= 0, sender.tag < AnnotationPalette.colors.count else { return }
        session.setCurrentColor(AnnotationPalette.colors[sender.tag])
        session.focusActiveCanvas()
    }

    @objc private func widthTapped() {
        guard let session else { return }
        let widths: [CGFloat] = [2, 4, 6]
        let currentIndex = widths.firstIndex(where: { abs($0 - session.currentLineWidth) < 0.5 }) ?? 0
        session.setCurrentLineWidth(widths[(currentIndex + 1) % widths.count])
        session.focusActiveCanvas()
    }

    @objc private func fontSizeTapped() {
        guard let session else { return }
        let sizes: [CGFloat] = [14, 18, 22, 28, 36, 48]
        let currentIndex = sizes.firstIndex(where: { abs($0 - session.currentFontSize) < 0.5 }) ?? 2
        session.setCurrentFontSize(sizes[(currentIndex + 1) % sizes.count])
        session.focusActiveCanvas()
    }

    @objc private func textBackgroundTapped() {
        session?.toggleCurrentTextBackground()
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
