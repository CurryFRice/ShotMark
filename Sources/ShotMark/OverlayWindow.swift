import AppKit

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class OverlayWindowController {
    let window: OverlayWindow
    let view: OverlayView
    let display: DisplaySnapshot

    init(display: DisplaySnapshot, session: ScreenshotSession) {
        self.display = display
        self.view = OverlayView(display: display, session: session)

        let window = OverlayWindow(
            contentRect: display.screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.window = window

        window.contentView = view
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .none
        window.setFrame(display.screenFrame, display: false)
    }

    func show() {
        window.orderFrontRegardless()
    }

    func makeKey() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }
}
