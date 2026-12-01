import AppKit

private enum SelectionHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    func center(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    func resizedRect(original: CGRect, point: CGPoint, bounds: CGRect, minSize: CGFloat) -> CGRect {
        var minX = original.minX
        var minY = original.minY
        var maxX = original.maxX
        var maxY = original.maxY

        let p = CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )

        switch self {
        case .topLeft:
            minX = min(p.x, maxX - minSize)
            minY = min(p.y, maxY - minSize)
        case .top:
            minY = min(p.y, maxY - minSize)
        case .topRight:
            maxX = max(p.x, minX + minSize)
            minY = min(p.y, maxY - minSize)
        case .right:
            maxX = max(p.x, minX + minSize)
        case .bottomRight:
            maxX = max(p.x, minX + minSize)
            maxY = max(p.y, minY + minSize)
        case .bottom:
            maxY = max(p.y, minY + minSize)
        case .bottomLeft:
            minX = min(p.x, maxX - minSize)
            maxY = max(p.y, minY + minSize)
        case .left:
            minX = min(p.x, maxX - minSize)
        }

        minX = max(minX, bounds.minX)
        minY = max(minY, bounds.minY)
        maxX = min(maxX, bounds.maxX)
        maxY = min(maxY, bounds.maxY)

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

private final class InlineTextField: NSTextField {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }
}

final class OverlayView: NSView, NSTextFieldDelegate {
    let display: DisplaySnapshot
    weak var session: ScreenshotSession?

    private enum DragMode {
        case none
        case newSelection
        case moveSelection
        case resize(SelectionHandle)
        case draw
        case erase
        case moveAnnotation
        case resizeAnnotation(SelectionHandle)
    }

    private var dragMode: DragMode = .none
    private var dragStart: CGPoint = .zero
    private var originalSelection: CGRect = .zero
    private var draftSelection: CGRect?
    private var candidateWindow: WindowSnapshot?
    private var candidateRect: CGRect?
    private var hoveredWindow: WindowSnapshot?
    private var hoveredWindowRect: CGRect?
    private var mousePoint: CGPoint?
    private var draftAnnotation: Annotation?
    private var didDrag = false

    private var isDragging: Bool {
        if case .none = dragMode { return false }
        return true
    }
    private var trackingArea: NSTrackingArea?
    private var inlineText: InlineTextField?
    private var inlineTextOrigin: CGPoint = .zero
    private var inlineEditingAnnotationID: UUID?
    private var colorCopiedUntil: Date?
    private var originalAnnotation: Annotation?
    private var originalAnnotationInteractionRect: CGRect = .zero
    private var previousAnnotationsForDrag: [Annotation]?
    private var eraserSnapshot: [Annotation]?
    private var eraserDidErase = false

    init(display: DisplaySnapshot, session: ScreenshotSession) {
        self.display = display
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: display.screenFrame.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func makeCanvasFirstResponder() {
        window?.makeFirstResponder(self)
    }

    func updateCursorForCurrentState() {
        updateCursor(at: mousePoint ?? CGPoint(x: bounds.midX, y: bounds.midY))
    }

    func layoutToolbar() {
        guard let session,
              let toolbar = session.toolbar,
              toolbar.superview === self,
              let selection = currentSelectionForLayout()
        else { return }

        let size = toolbar.preferredSize
        let gap: CGFloat = 10
        let edge: CGFloat = 8

        var x = selection.minX
        x = min(max(edge, x), max(edge, bounds.width - size.width - edge))

        var y = selection.maxY + gap
        if y + size.height > bounds.height - edge {
            y = selection.minY - size.height - gap
        }
        if y < edge {
            y = min(bounds.height - size.height - edge, selection.maxY + gap)
        }
        if y < edge {
            y = edge
        }

        toolbar.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    func commitInlineTextIfNeeded() {
        commitInlineText()
    }

    func cancelInlineText() {
        guard let field = inlineText else { return }
        inlineText = nil
        inlineEditingAnnotationID = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard NSGraphicsContext.current != nil else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .high
        display.imageForDisplay.draw(in: bounds)
        NSGraphicsContext.restoreGraphicsState()

        let selectionOnThisScreen = (session?.activeView === self) ? session?.selection : nil
        let effectiveSelection = selectionOnThisScreen ?? draftSelection

        if session?.selection != nil && session?.activeView !== self {
            fillDim(clearRect: nil)
        } else if let effectiveSelection {
            fillDim(clearRect: effectiveSelection)
        } else if let hoveredWindowRect, session?.selection == nil {
            fillDim(clearRect: hoveredWindowRect)
        } else {
            fillDim(clearRect: nil)
        }

        if let session, session.activeView === self, let selection = effectiveSelection {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: selection).addClip()

            var annotations = session.annotations
            if let draftAnnotation {
                annotations.append(draftAnnotation)
            }

            let mosaicImage = annotations.contains(where: { $0.tool == .mosaic })
                ? display.mosaicImage()
                : nil
            let blurImage = annotations.contains(where: { $0.tool == .blur })
                ? display.blurredImage()
                : nil
            AnnotationRenderer.drawEffects(
                annotations,
                mapPoint: { $0 },
                mosaicImage: mosaicImage,
                blurImage: blurImage,
                destinationRect: bounds,
                scale: 1
            )
            AnnotationRenderer.drawAnnotations(
                annotations,
                mapPoint: { $0 },
                scale: 1,
                pixelScale: CGSize(width: display.scaleX, height: display.scaleY),
                arrowStyle: session.settings.arrowStyle
            )
            NSGraphicsContext.restoreGraphicsState()

            let selectedAnnotation = session.selectedAnnotation
            drawSelectionChrome(
                selection,
                showHandles: session.selection != nil && selectedAnnotation == nil
            )
            if let selectedAnnotation {
                drawAnnotationSelection(selectedAnnotation)
            }
            drawPill(pixelSizeLabel(for: selection), near: selection)
        }

        if session?.selection == nil,
           let hoveredWindow,
           let hoveredWindowRect {
            let path = NSBezierPath(roundedRect: hoveredWindowRect, xRadius: 7, yRadius: 7)
            path.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            path.stroke()

            let owner = hoveredWindow.ownerName.isEmpty ? "窗口" : hoveredWindow.ownerName
            let size = pixelSizeLabel(for: hoveredWindowRect)
            drawPill("\(owner) · \(size)", near: hoveredWindowRect)
        }

        if shouldShowMagnifier, let mousePoint {
            drawMagnifier(at: mousePoint)
        }

        if shouldShowColorReadout, let mousePoint {
            drawColorReadout(at: mousePoint)
        }
    }

    private func fillDim(clearRect: CGRect?) {
        let path = NSBezierPath(rect: bounds)
        if let clearRect {
            let clipped = clearRect.intersection(bounds)
            if !clipped.isNull, clipped.width > 0, clipped.height > 0 {
                path.append(NSBezierPath(rect: clipped))
            }
        }
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill()
        path.fill()
    }

    private func drawSelectionChrome(_ selection: CGRect, showHandles: Bool) {
        let border = NSBezierPath(rect: selection)
        border.lineWidth = 1.5
        NSColor(srgbRed: 0.25, green: 0.62, blue: 1.0, alpha: 1).setStroke()
        border.stroke()

        guard showHandles else { return }
        for handle in SelectionHandle.allCases {
            let center = handle.center(in: selection)
            let rect = CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)
            let path = NSBezierPath(rect: rect)
            NSColor.white.setFill()
            path.fill()
            NSColor(srgbRed: 0.18, green: 0.50, blue: 0.95, alpha: 1).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawAnnotationSelection(_ annotation: Annotation) {
        let rect = annotation.interactionBounds
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 1.5
        NSColor.systemOrange.withAlphaComponent(0.95).setStroke()
        border.stroke()

        guard annotation.isResizable else { return }

        for handle in SelectionHandle.allCases {
            let center = handle.center(in: rect)
            let handleRect = CGRect(
                x: center.x - 3,
                y: center.y - 3,
                width: 6,
                height: 6
            )
            let path = NSBezierPath(rect: handleRect)
            NSColor.white.setFill()
            path.fill()
            NSColor.systemOrange.setStroke()
            path.lineWidth = 1.2
            path.stroke()
        }
    }

    private func drawPill(_ text: String, near rect: CGRect) {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let paddingX: CGFloat = 7
        let paddingY: CGFloat = 4
        let pillSize = CGSize(width: size.width + paddingX * 2, height: size.height + paddingY * 2)

        var x = rect.minX
        var y = rect.minY - pillSize.height - 6
        if y < 6 {
            y = rect.minY + 6
        }
        if y + pillSize.height > bounds.maxY - 6 {
            y = rect.maxY - pillSize.height - 6
        }
        x = min(max(6, x), max(6, bounds.width - pillSize.width - 6))
        y = min(max(6, y), max(6, bounds.height - pillSize.height - 6))

        let pillRect = CGRect(origin: CGPoint(x: x, y: y), size: pillSize)
        let background = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
        NSColor.black.withAlphaComponent(0.72).setFill()
        background.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        background.lineWidth = 1
        background.stroke()

        (text as NSString).draw(
            at: CGPoint(x: pillRect.minX + paddingX, y: pillRect.minY + paddingY),
            withAttributes: attributes
        )
    }

    private func pixelSizeLabel(for rect: CGRect) -> String {
        let width = Int(round(rect.width * display.scaleX))
        let height = Int(round(rect.height * display.scaleY))
        return "\(width) × \(height) px"
    }

    private var shouldShowMagnifier: Bool {
        guard session?.settings.showMagnifier == true, inlineText == nil, let session else { return false }
        if session.selection == nil { return true }
        switch dragMode {
        case .newSelection, .moveSelection, .resize:
            return true
        default:
            return false
        }
    }

    private func magnifierRect(at point: CGPoint) -> CGRect {
        let diameter: CGFloat = 108
        let offset: CGFloat = 20
        var origin = CGPoint(x: point.x + offset, y: point.y + offset)

        if origin.x + diameter > bounds.maxX - 8 {
            origin.x = point.x - offset - diameter
        }
        if origin.y + diameter > bounds.maxY - 8 {
            origin.y = point.y - offset - diameter
        }
        origin.x = min(max(8, origin.x), max(8, bounds.maxX - diameter - 8))
        origin.y = min(max(8, origin.y), max(8, bounds.maxY - diameter - 8))

        return CGRect(origin: origin, size: CGSize(width: diameter, height: diameter))
    }

    private func drawMagnifier(at point: CGPoint) {
        let circleRect = magnifierRect(at: point)
        let diameter = circleRect.width
        let zoom: CGFloat = 6
        let pixelPoint = CGPoint(x: point.x * display.scaleX, y: point.y * display.scaleY)
        let sourceWidth = diameter * display.scaleX / zoom
        let sourceHeight = diameter * display.scaleY / zoom

        let sourceRect = CGRect(
            x: pixelPoint.x - sourceWidth / 2,
            y: pixelPoint.y - sourceHeight / 2,
            width: sourceWidth,
            height: sourceHeight
        ).intersection(CGRect(x: 0, y: 0, width: display.image.width, height: display.image.height))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .none

        if !sourceRect.isNull,
           sourceRect.width > 1,
           sourceRect.height > 1,
           let cropped = display.image.cropping(to: sourceRect.integral) {
            let zoomed = NSImage(
                cgImage: cropped,
                size: NSSize(width: cropped.width, height: cropped.height)
            )
            let circle = NSBezierPath(ovalIn: circleRect)
            circle.addClip()
            NSColor.black.setFill()
            circleRect.fill()
            zoomed.draw(in: circleRect)
        }

        let border = NSBezierPath(ovalIn: circleRect.insetBy(dx: 1, dy: 1))
        border.lineWidth = 2
        NSColor.white.withAlphaComponent(0.85).setStroke()
        border.stroke()

        let crosshair = NSBezierPath()
        crosshair.lineWidth = 1
        NSColor.white.withAlphaComponent(0.65).setStroke()
        crosshair.move(to: CGPoint(x: circleRect.midX, y: circleRect.minY + 12))
        crosshair.line(to: CGPoint(x: circleRect.midX, y: circleRect.maxY - 12))
        crosshair.move(to: CGPoint(x: circleRect.minX + 12, y: circleRect.midY))
        crosshair.line(to: CGPoint(x: circleRect.maxX - 12, y: circleRect.midY))
        crosshair.stroke()

        NSGraphicsContext.restoreGraphicsState()
    }

    private var shouldShowColorReadout: Bool {
        guard let session,
              session.settings.showColorPicker,
              inlineText == nil,
              let mousePoint
        else { return false }

        if let toolbar = session.toolbar,
           toolbar.superview === self,
           toolbar.frame.contains(mousePoint) {
            return false
        }

        switch dragMode {
        case .draw, .erase, .moveAnnotation, .resizeAnnotation:
            return false
        default:
            break
        }

        return true
    }

    private func drawColorReadout(at point: CGPoint) {
        guard let sample = display.pixelSample(atLocalPoint: point),
              let color = sample.color.usingColorSpace(.sRGB)
        else { return }

        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        let hex = String(format: "#%02X%02X%02X", red, green, blue)

        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let detailFont = NSFont.systemFont(ofSize: 10, weight: .regular)
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: valueFont,
            .foregroundColor: NSColor.white
        ]
        let detailColor = colorCopiedUntil.map { $0 > Date() } == true
            ? NSColor.systemGreen
            : NSColor.white.withAlphaComponent(0.66)
        let detailAttributes: [NSAttributedString.Key: Any] = [
            .font: detailFont,
            .foregroundColor: detailColor
        ]

        let valueText = "\(hex)   RGB \(red), \(green), \(blue)"
        let copying = colorCopiedUntil.map { $0 > Date() } == true
        let detailText = copying
            ? "已复制 \(hex)"
            : "X \(sample.x)   Y \(sample.y)   ·   C 复制 HEX"

        let valueSize = (valueText as NSString).size(withAttributes: valueAttributes)
        let detailSize = (detailText as NSString).size(withAttributes: detailAttributes)
        let swatchSize: CGFloat = 14
        let swatchGap: CGFloat = 8
        let padding: CGFloat = 9

        let contentWidth = max(swatchSize + swatchGap + valueSize.width, detailSize.width)
        let width = contentWidth + padding * 2
        let height = padding * 2 + valueSize.height + 4 + detailSize.height

        var origin: CGPoint
        if shouldShowMagnifier, let mousePoint, mousePoint == point {
            let magnifier = magnifierRect(at: point)
            origin = CGPoint(x: magnifier.minX, y: magnifier.maxY + 8)
            if origin.y + height > bounds.maxY - 8 {
                origin.y = magnifier.minY - height - 8
            }
        } else {
            origin = CGPoint(x: point.x + 18, y: point.y + 18)
            if origin.x + width > bounds.maxX - 8 {
                origin.x = point.x - width - 18
            }
            if origin.y + height > bounds.maxY - 8 {
                origin.y = point.y - height - 18
            }
        }

        origin.x = min(max(8, origin.x), max(8, bounds.maxX - width - 8))
        origin.y = min(max(8, origin.y), max(8, bounds.maxY - height - 8))

        let backgroundRect = CGRect(origin: origin, size: CGSize(width: width, height: height))
        let background = NSBezierPath(
            roundedRect: backgroundRect,
            xRadius: 7,
            yRadius: 7
        )
        NSColor.black.withAlphaComponent(0.78).setFill()
        background.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        background.lineWidth = 1
        background.stroke()

        let swatchRect = CGRect(
            x: backgroundRect.minX + padding,
            y: backgroundRect.minY + padding + (valueSize.height - swatchSize) / 2,
            width: swatchSize,
            height: swatchSize
        )
        let swatch = NSBezierPath(
            roundedRect: swatchRect,
            xRadius: 3,
            yRadius: 3
        )
        color.setFill()
        swatch.fill()
        NSColor.white.withAlphaComponent(0.45).setStroke()
        swatch.lineWidth = 1
        swatch.stroke()

        (valueText as NSString).draw(
            at: CGPoint(
                x: swatchRect.maxX + swatchGap,
                y: backgroundRect.minY + padding
            ),
            withAttributes: valueAttributes
        )
        (detailText as NSString).draw(
            at: CGPoint(
                x: backgroundRect.minX + padding,
                y: backgroundRect.minY + padding + valueSize.height + 4
            ),
            withAttributes: detailAttributes
        )
    }

    private func copyColorAtMouse() {
        guard let session,
              session.settings.showColorPicker,
              let mousePoint,
              let sample = display.pixelSample(atLocalPoint: mousePoint),
              let color = sample.color.usingColorSpace(.sRGB)
        else {
            NSSound.beep()
            return
        }

        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        let hex = String(format: "#%02X%02X%02X", red, green, blue)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(hex, forType: .string)

        colorCopiedUntil = Date().addingTimeInterval(1.3)
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) { [weak self] in
            self?.needsDisplay = true
        }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        guard let session else { return }
        let point = clamp(convert(event.locationInWindow, from: nil))
        mousePoint = point

        if inlineText != nil {
            commitInlineText()
            return
        }

        if session.selection != nil {
            guard session.activeView === self else {
                session.focusActiveCanvas()
                return
            }

            window?.makeKeyAndOrderFront(nil)
            window?.makeFirstResponder(self)

            guard let selection = session.selection else { return }

            if session.activeTool == .select {
                let hitAnnotation = selection.contains(point) ? annotation(at: point) : nil

                if event.clickCount >= 2,
                   let hitAnnotation,
                   hitAnnotation.tool == .text {
                    session.selectAnnotation(hitAnnotation.id)
                    beginInlineText(at: hitAnnotation.start, existing: hitAnnotation)
                    return
                }

                if session.selectedAnnotation == nil,
                   let handle = selectionHandle(at: point, in: selection) {
                    dragMode = .resize(handle)
                    dragStart = point
                    originalSelection = selection
                    didDrag = true
                    updateCursor(at: point)
                    return
                }

                if let selected = session.selectedAnnotation,
                   selected.isResizable,
                   let handle = annotationHandle(at: point, in: selected.interactionBounds) {
                    beginAnnotationDrag(
                        selected,
                        mode: .resizeAnnotation(handle),
                        at: point,
                        session: session
                    )
                    updateCursor(at: point)
                    return
                }

                if let hitAnnotation {
                    session.selectAnnotation(hitAnnotation.id)
                    beginAnnotationDrag(
                        hitAnnotation,
                        mode: .moveAnnotation,
                        at: point,
                        session: session
                    )
                    updateCursor(at: point)
                    return
                }

                if session.selectedAnnotationID != nil {
                    session.selectAnnotation(nil)
                }

                if let handle = selectionHandle(at: point, in: selection) {
                    dragMode = .resize(handle)
                    dragStart = point
                    originalSelection = selection
                    didDrag = true
                    updateCursor(at: point)
                    return
                }

                guard selection.contains(point) else { return }
                dragMode = .moveSelection
                dragStart = point
                originalSelection = selection
                didDrag = true
                updateCursor(at: point)
                return
            }

            if let handle = selectionHandle(at: point, in: selection) {
                dragMode = .resize(handle)
                dragStart = point
                originalSelection = selection
                didDrag = true
                updateCursor(at: point)
                return
            }

            if session.activeTool == .eraser {
                guard selection.contains(point) else { return }
                eraserSnapshot = session.annotations
                eraserDidErase = false
                dragMode = .erase
                if session.eraseAnnotations(at: point) {
                    eraserDidErase = true
                }
                needsDisplay = true
                return
            }

            if session.activeTool == .number {
                guard selection.contains(point) else { return }
                let annotation = Annotation(
                    tool: .number,
                    start: point,
                    color: session.currentColor,
                    lineWidth: session.currentLineWidth,
                    fontSize: session.currentFontSize,
                    number: session.nextAnnotationNumber
                )
                session.addAnnotation(annotation)
                return
            }

            if session.activeTool == .text {
                guard selection.contains(point) else { return }
                beginInlineText(at: point)
                return
            }

            guard selection.contains(point) else { return }
            startDraft(at: point, session: session)
            return
        }

        session.canvasBecameActive(self)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)

        dragMode = .newSelection
        dragStart = point
        draftSelection = nil
        didDrag = false

        if session.settings.autoDetectWindows, let candidate = windowCandidate(at: point) {
            candidateWindow = candidate.window
            candidateRect = candidate.rect
            hoveredWindow = candidate.window
            hoveredWindowRect = candidate.rect
        } else {
            candidateWindow = nil
            candidateRect = nil
            hoveredWindow = nil
            hoveredWindowRect = nil
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session else { return }
        let point = clamp(convert(event.locationInWindow, from: nil))
        mousePoint = point

        switch dragMode {
        case .newSelection:
            let distance = hypot(point.x - dragStart.x, point.y - dragStart.y)
            if distance > 4 {
                didDrag = true
                candidateWindow = nil
                candidateRect = nil
                hoveredWindow = nil
                hoveredWindowRect = nil
                draftSelection = selectionRect(from: dragStart, to: point)
                needsDisplay = true
            }

        case .moveSelection:
            let delta = CGSize(width: point.x - dragStart.x, height: point.y - dragStart.y)
            let moved = originalSelection.offsetBy(dx: delta.width, dy: delta.height)
            let clamped = clampSelectionToBounds(moved)
            session.updateSelection(clamped)
            layoutToolbar()
            needsDisplay = true

        case .resize(let handle):
            let resized = handle.resizedRect(
                original: originalSelection,
                point: point,
                bounds: bounds,
                minSize: 8
            )
            session.updateSelection(resized)
            layoutToolbar()
            needsDisplay = true

        case .moveAnnotation:
            guard let originalAnnotation, let selection = session.selection else { return }
            let rawDelta = CGSize(
                width: point.x - dragStart.x,
                height: point.y - dragStart.y
            )
            let delta = clampedAnnotationDelta(
                for: originalAnnotation,
                delta: rawDelta,
                within: selection
            )
            if abs(delta.width) + abs(delta.height) > 0.1 {
                didDrag = true
            }
            let moved = originalAnnotation.translated(by: delta)
            session.updateAnnotationLive(moved)
            needsDisplay = true

        case .resizeAnnotation(let handle):
            guard let originalAnnotation, let selection = session.selection else { return }
            let newRect = handle.resizedRect(
                original: originalAnnotationInteractionRect,
                point: point,
                bounds: selection,
                minSize: 18
            )
            let resized = originalAnnotation.transformed(
                from: originalAnnotationInteractionRect,
                to: newRect
            )
            session.updateAnnotationLive(resized)
            didDrag = true
            needsDisplay = true

        case .draw:
            guard var draft = draftAnnotation else { return }
            if draft.tool.isFreehand {
                if let last = draft.points.last, hypot(point.x - last.x, point.y - last.y) < 1.5 {
                    return
                }
                draft.points.append(point)
                draft.end = point
            } else {
                draft.end = point
            }
            draftAnnotation = draft
            needsDisplay = true

        case .erase:
            guard let selection = session.selection, selection.contains(point) else { return }
            if session.eraseAnnotations(at: point) {
                eraserDidErase = true
            }
            needsDisplay = true

        case .none:
            break
        }

        updateHover(at: point)
        updateCursor(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard let session else { return }
        let point = clamp(convert(event.locationInWindow, from: nil))
        mousePoint = point

        switch dragMode {
        case .newSelection:
            if didDrag, let rect = draftSelection, rect.width >= 8, rect.height >= 8 {
                session.commitInitialSelection(rect, in: self)
            } else if !didDrag, let candidateRect, candidateWindow != nil {
                session.commitInitialSelection(candidateRect, in: self)
            }
            draftSelection = nil
            candidateWindow = nil
            candidateRect = nil
            needsDisplay = true

        case .moveAnnotation, .resizeAnnotation:
            if didDrag, let previousAnnotationsForDrag {
                session.commitAnnotationEdit(previous: previousAnnotationsForDrag)
            }

        case .draw:
            finalizeDraft(session: session)

        case .erase:
            if eraserDidErase, let eraserSnapshot {
                session.commitAnnotationEdit(previous: eraserSnapshot)
            }
            eraserSnapshot = nil
            eraserDidErase = false

        case .moveSelection, .resize, .none:
            break
        }

        dragMode = .none
        originalSelection = .zero
        originalAnnotation = nil
        originalAnnotationInteractionRect = .zero
        previousAnnotationsForDrag = nil
        didDrag = false
        updateHover(at: point)
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        mousePoint = point
        updateHover(at: point)
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        mousePoint = point
        updateHover(at: point)
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        mousePoint = nil
        hoveredWindow = nil
        hoveredWindowRect = nil
        needsDisplay = true
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = clamp(convert(event.locationInWindow, from: nil))
        updateCursor(at: point)
    }

    private func updateHover(at point: CGPoint) {
        guard session?.selection == nil,
              !isDragging,
              session?.activeView == nil || session?.activeView === self
        else {
            hoveredWindow = nil
            hoveredWindowRect = nil
            return
        }
        guard session?.settings.autoDetectWindows == true else {
            hoveredWindow = nil
            hoveredWindowRect = nil
            return
        }

        if let candidate = windowCandidate(at: point) {
            hoveredWindow = candidate.window
            hoveredWindowRect = candidate.rect
        } else {
            hoveredWindow = nil
            hoveredWindowRect = nil
        }
    }

    private func windowCandidate(at point: CGPoint) -> (window: WindowSnapshot, rect: CGRect)? {
        guard let session else { return nil }
        for window in session.capture.windows {
            let local = display.localRect(fromCGRect: window.bounds).intersection(bounds)
            guard local.width >= 24, local.height >= 16, local.contains(point) else { continue }
            return (window, local)
        }
        return nil
    }

    private func updateCursor(at point: CGPoint) {
        guard let session else {
            NSCursor.arrow.set()
            return
        }

        if let toolbar = session.toolbar, toolbar.superview === self, toolbar.frame.contains(point) {
            NSCursor.arrow.set()
            return
        }

        guard let selection = session.selection, session.activeView === self else {
            NSCursor.crosshair.set()
            return
        }

        if session.activeTool == .select {
            if let selected = session.selectedAnnotation {
                if selected.isResizable,
                   let handle = annotationHandle(at: point, in: selected.interactionBounds) {
                    setResizeCursor(for: handle)
                    return
                }
                if selected.interactionBounds.contains(point) {
                    NSCursor.openHand.set()
                    return
                }
            }

            if session.selectedAnnotationID == nil,
               let handle = selectionHandle(at: point, in: selection) {
                setResizeCursor(for: handle)
                return
            }

            if selection.contains(point) {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
            return
        }

        if let handle = selectionHandle(at: point, in: selection) {
            setResizeCursor(for: handle)
            return
        }

        NSCursor.crosshair.set()
    }

    private func setResizeCursor(for handle: SelectionHandle) {
        switch handle {
        case .left, .right:
            NSCursor.resizeLeftRight.set()
        case .top, .bottom:
            NSCursor.resizeUpDown.set()
        default:
            NSCursor.crosshair.set()
        }
    }

    // MARK: - Selection helpers

    private func selectionHandle(at point: CGPoint, in selection: CGRect) -> SelectionHandle? {
        for handle in SelectionHandle.allCases {
            let center = handle.center(in: selection)
            if hypot(point.x - center.x, point.y - center.y) <= 8 {
                return handle
            }
        }
        return nil
    }

    private func annotationHandle(at point: CGPoint, in rect: CGRect) -> SelectionHandle? {
        for handle in SelectionHandle.allCases {
            let center = handle.center(in: rect)
            if hypot(point.x - center.x, point.y - center.y) <= 8 {
                return handle
            }
        }
        return nil
    }

    private func annotation(at point: CGPoint) -> Annotation? {
        guard let session else { return nil }
        return session.annotations.reversed().first {
            $0.interactionBounds.contains(point)
        }
    }

    private func beginAnnotationDrag(
        _ annotation: Annotation,
        mode: DragMode,
        at point: CGPoint,
        session: ScreenshotSession
    ) {
        dragMode = mode
        dragStart = point
        originalAnnotation = annotation
        originalAnnotationInteractionRect = annotation.interactionBounds
        previousAnnotationsForDrag = session.annotations
        didDrag = false
    }

    private func clampedAnnotationDelta(
        for annotation: Annotation,
        delta: CGSize,
        within selection: CGRect
    ) -> CGSize {
        let box = annotation.displayBounds
        var dx = delta.width
        var dy = delta.height

        if box.width <= selection.width {
            dx = min(max(dx, selection.minX - box.minX), selection.maxX - box.maxX)
        } else {
            let centerX = min(max(box.midX + dx, selection.minX), selection.maxX)
            dx = centerX - box.midX
        }
        if box.height <= selection.height {
            dy = min(max(dy, selection.minY - box.minY), selection.maxY - box.maxY)
        } else {
            let centerY = min(max(box.midY + dy, selection.minY), selection.maxY)
            dy = centerY - box.midY
        }
        return CGSize(width: dx, height: dy)
    }

    private func selectionRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        return rect.intersection(bounds)
    }

    private func clampSelectionToBounds(_ rect: CGRect) -> CGRect {
        var result = rect
        if result.minX < bounds.minX { result.origin.x = bounds.minX }
        if result.minY < bounds.minY { result.origin.y = bounds.minY }
        if result.maxX > bounds.maxX { result.origin.x = bounds.maxX - result.width }
        if result.maxY > bounds.maxY { result.origin.y = bounds.maxY - result.height }
        return result
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }

    private func currentSelectionForLayout() -> CGRect? {
        guard session?.activeView === self, let selection = session?.selection else { return nil }
        return selection
    }

    // MARK: - Annotation helpers

    private func startDraft(at point: CGPoint, session: ScreenshotSession) {
        var annotation = Annotation(
            tool: session.activeTool,
            start: point,
            end: point,
            color: session.currentColor,
            lineWidth: session.currentLineWidth,
            fontSize: session.currentFontSize
        )
        if annotation.tool.isFreehand {
            annotation.points = [point]
        }
        draftAnnotation = annotation
        dragMode = .draw
        didDrag = false
        needsDisplay = true
    }

    private func finalizeDraft(session: ScreenshotSession) {
        guard let draft = draftAnnotation else { return }
        defer {
            draftAnnotation = nil
            needsDisplay = true
        }

        let boundsRect = draft.boundingRect
        switch draft.tool {
        case .pen, .highlighter, .mosaic, .blur:
            guard draft.points.count > 1, boundsRect.width > 1 || boundsRect.height > 1 else { return }
        default:
            guard boundsRect.width >= 4 || boundsRect.height >= 4 else { return }
        }

        session.addAnnotation(draft)
    }

    private func beginInlineText(at point: CGPoint, existing: Annotation? = nil) {
        guard let session else { return }
        commitInlineText()

        let editingID = existing?.id
        let origin = existing?.start ?? point
        let initialText = existing?.text ?? ""
        let fontSize = existing?.fontSize ?? session.currentFontSize
        let font = NSFont.systemFont(ofSize: max(14, fontSize), weight: .semibold)
        let textWidth = (initialText as NSString).size(
            withAttributes: [.font: font]
        ).width
        let width = min(400, max(160, textWidth + 32))
        let height: CGFloat = 30
        let x = min(max(8, origin.x), max(8, bounds.maxX - width - 8))
        let y = min(max(8, origin.y), max(8, bounds.maxY - height - 8))
        let frame = CGRect(x: x, y: y, width: width, height: height)

        let field = InlineTextField(frame: frame)
        field.stringValue = initialText
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = NSColor.black.withAlphaComponent(0.68)
        field.textColor = .white
        field.font = font
        field.focusRingType = .none
        field.wantsLayer = true
        field.layer?.cornerRadius = 5
        field.layer?.masksToBounds = true
        field.placeholderString = "输入文字，Enter 确认"
        field.target = self
        field.action = #selector(commitInlineTextAction)
        field.delegate = self
        field.onCancel = { [weak self] in
            self?.cancelInlineText()
        }

        inlineText = field
        inlineTextOrigin = origin
        inlineEditingAnnotationID = editingID
        addSubview(field)
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    @objc private func commitInlineTextAction() {
        commitInlineText()
    }

    private func commitInlineText() {
        guard let field = inlineText else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let editingID = inlineEditingAnnotationID
        inlineText = nil
        inlineEditingAnnotationID = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)

        guard let session else {
            needsDisplay = true
            return
        }

        if let editingID {
            if !text.isEmpty {
                session.updateAnnotationText(id: editingID, text: text)
                session.selectAnnotation(editingID)
            }
        } else if !text.isEmpty {
            let annotation = Annotation(
                tool: .text,
                start: inlineTextOrigin,
                text: text,
                color: session.currentColor,
                lineWidth: session.currentLineWidth,
                fontSize: session.currentFontSize,
                textBackground: session.currentTextBackground
            )
            session.addAnnotation(annotation)
        }
        needsDisplay = true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if inlineText != nil {
            commitInlineText()
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let session else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 {
            session.cancel()
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            session.copyImage()
            return
        }

        if event.keyCode == 51 || event.keyCode == 117,
           session.selectedAnnotationID != nil {
            session.deleteSelectedAnnotation()
            needsDisplay = true
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags.isEmpty,
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            copyColorAtMouse()
            return
        }
        if flags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "s":
                session.saveImage()
                return
            case "z":
                if flags.contains(.shift) {
                    session.redo()
                } else {
                    session.undo()
                }
                return
            default:
                break
            }
        }

        if flags.isEmpty,
           let character = event.charactersIgnoringModifiers?.lowercased(),
           let tool = AnnotationTool.allCases.first(where: { $0.keyboardCharacter == character }) {
            session.setTool(tool)
            return
        }

        if (flags.isEmpty || flags == .shift), session.activeTool == .select {
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            var delta = CGPoint.zero
            switch event.keyCode {
            case 123: delta.x = -step
            case 124: delta.x = step
            case 125: delta.y = step
            case 126: delta.y = -step
            default: break
            }
            if delta != .zero {
                if session.selectedAnnotation != nil {
                    session.nudgeSelectedAnnotation(by: CGSize(width: delta.x, height: delta.y))
                } else if let selection = session.selection {
                    let moved = clampSelectionToBounds(
                        selection.offsetBy(dx: delta.x, dy: delta.y)
                    )
                    session.updateSelection(moved)
                    layoutToolbar()
                }
                needsDisplay = true
                return
            }
        }

        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let session, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "s":
            session.saveImage()
            return true
        case "z":
            if flags.contains(.shift) {
                session.redo()
            } else {
                session.undo()
            }
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        session?.cancel()
    }
}
