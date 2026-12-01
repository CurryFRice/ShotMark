import AppKit
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: Shortcut
    let onChange: (Shortcut) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let view = ShortcutRecorderNSView()
        view.shortcut = shortcut
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: ShortcutRecorderNSView, context: Context) {
        nsView.shortcut = shortcut
        nsView.onChange = onChange
    }
}

final class ShortcutRecorderNSView: NSView {
    var shortcut: Shortcut = .defaultShortcut {
        didSet { needsDisplay = true }
    }
    var onChange: ((Shortcut) -> Void)?

    private var isRecording = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 190, height: 30) }

    override func mouseDown(with event: NSEvent) {
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 {
            endRecording()
            return
        }

        let modifiers = Shortcut.carbonModifiers(from: event.modifierFlags)
        let candidate = Shortcut(keyCode: UInt32(event.keyCode), carbonModifiers: modifiers)
        guard candidate.isValid else {
            NSSound.beep()
            return
        }

        shortcut = candidate
        onChange?(candidate)
        endRecording()
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            endRecording()
        }
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, isRecording {
            endRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    deinit {
        if isRecording {
            NotificationCenter.default.post(name: .shortcutRecordingDidEnd, object: nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.withAlphaComponent(0.7).setFill()
        path.fill()

        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text = isRecording ? "按下快捷键…" : shortcut.displayString
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: isRecording ? NSColor.controlAccentColor : NSColor.labelColor
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let point = CGPoint(
            x: 10,
            y: max(0, (bounds.height - size.height) / 2)
        )
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        needsDisplay = true
        window?.makeFirstResponder(self)
        NotificationCenter.default.post(name: .shortcutRecordingDidBegin, object: nil)
    }

    private func endRecording() {
        guard isRecording else { return }
        isRecording = false
        needsDisplay = true
        NotificationCenter.default.post(name: .shortcutRecordingDidEnd, object: nil)
    }
}
