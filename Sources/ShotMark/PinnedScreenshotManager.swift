import AppKit

final class PinnedScreenshotManager {
    static let shared = PinnedScreenshotManager()

    private var controllers: [PinnedScreenshotWindowController] = []

    private init() {}

    var hasPinnedWindows: Bool {
        !controllers.isEmpty
    }

    func pin(bitmap: NSBitmapImageRep, screenRect: CGRect) {
        let controller = PinnedScreenshotWindowController(
            bitmap: bitmap,
            screenRect: screenRect
        )
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            self.controllers.removeAll { $0 === controller }
        }
        controllers.append(controller)
        controller.show()
    }

    func closeAll() {
        let toClose = controllers
        controllers.removeAll()
        for controller in toClose {
            controller.close()
        }
    }
}

private final class PinnedImageView: NSView {
    let image: NSImage
    var onClose: (() -> Void)?

    private let closeButton: NSButton

    init(image: NSImage) {
        self.image = image
        let closeImage = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: "关闭贴图"
        )
        closeImage?.isTemplate = true
        closeButton = NSButton(
            image: closeImage ?? NSImage(),
            target: nil,
            action: nil
        )
        super.init(frame: .zero)

        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.imageScaling = .scaleProportionallyDown
        closeButton.contentTintColor = .white
        closeButton.wantsLayer = true
        closeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        closeButton.layer?.cornerRadius = 11
        closeButton.toolTip = "关闭贴图"
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        addSubview(closeButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        closeButton.frame = CGRect(
            x: max(4, bounds.width - 30),
            y: 6,
            width: 22,
            height: 22
        )
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rounded = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75),
            xRadius: 8,
            yRadius: 8
        )
        NSGraphicsContext.saveGraphicsState()
        rounded.addClip()
        image.draw(in: bounds)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.22).setStroke()
        rounded.lineWidth = 1.5
        rounded.stroke()
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

final class PinnedScreenshotWindowController: NSWindowController, NSWindowDelegate {
    private let pinnedView: PinnedImageView
    var onClose: (() -> Void)?

    private var hasClosed = false

    init(bitmap: NSBitmapImageRep, screenRect: CGRect) {
        let image = NSImage(
            size: NSSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        )
        image.addRepresentation(bitmap)
        pinnedView = PinnedImageView(image: image)

        let window = NSWindow(
            contentRect: screenRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "ShotMark 贴图"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentAspectRatio = NSSize(
            width: max(bitmap.pixelsWide, 1),
            height: max(bitmap.pixelsHigh, 1)
        )
        window.minSize = NSSize(width: 80, height: 60)
        window.delegate = self

        pinnedView.frame = window.contentView?.bounds ?? screenRect
        pinnedView.autoresizingMask = [.width, .height]
        pinnedView.onClose = { [weak self] in self?.close() }
        window.contentView = pinnedView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard !hasClosed else { return }
        hasClosed = true
        let callback = onClose
        onClose = nil
        callback?()
    }
}
