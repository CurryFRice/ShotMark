import AppKit

enum AnnotationRenderer {
    static func drawEffects(
        _ annotations: [Annotation],
        mapPoint: (CGPoint) -> CGPoint,
        mosaicImage: NSImage?,
        blurImage: NSImage?,
        destinationRect: CGRect,
        scale: CGFloat = 1
    ) {
        for annotation in annotations where annotation.tool.isEffectBrush {
            let effectImage = annotation.tool == .mosaic ? mosaicImage : blurImage
            guard let effectImage,
                  let clipPath = effectClipPath(
                      for: annotation,
                      mapPoint: mapPoint,
                      scale: scale
                  )
            else { continue }

            NSGraphicsContext.saveGraphicsState()
            clipPath.addClip()
            NSGraphicsContext.current?.imageInterpolation =
                annotation.tool == .mosaic ? .none : .high
            effectImage.draw(in: destinationRect)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func effectClipPath(
        for annotation: Annotation,
        mapPoint: (CGPoint) -> CGPoint,
        scale: CGFloat
    ) -> NSBezierPath? {
        let width = max(1, annotation.brushWidth * scale)

        if annotation.points.count > 1 {
            let path = NSBezierPath()
            path.move(to: mapPoint(annotation.points[0]))
            for point in annotation.points.dropFirst() {
                path.line(to: mapPoint(point))
            }
            path.lineWidth = width
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            let stroked = path.cgPath.copy(
                strokingWithWidth: width,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 10
            )
            return NSBezierPath(cgPath: stroked)
        }

        if let point = annotation.points.first {
            let center = mapPoint(point)
            return NSBezierPath(
                ovalIn: CGRect(
                    x: center.x - width / 2,
                    y: center.y - width / 2,
                    width: width,
                    height: width
                )
            )
        }

        let start = mapPoint(annotation.start)
        let end = mapPoint(annotation.end)
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        ).standardized
        guard rect.width > 0, rect.height > 0 else { return nil }
        let cornerRadius = min(8 * scale, min(rect.width, rect.height) / 2)
        return NSBezierPath(
            roundedRect: rect,
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )
    }

    static func drawAnnotations(
        _ annotations: [Annotation],
        mapPoint: (CGPoint) -> CGPoint,
        scale: CGFloat,
        pixelScale: CGSize = CGSize(width: 1, height: 1),
        arrowStyle: ArrowStyle = .open
    ) {
        for annotation in annotations where !annotation.tool.isEffectBrush {
            switch annotation.tool {
            case .rectangle:
                let start = mapPoint(annotation.start)
                let end = mapPoint(annotation.end)
                let rect = CGRect(
                    x: min(start.x, end.x),
                    y: min(start.y, end.y),
                    width: abs(end.x - start.x),
                    height: abs(end.y - start.y)
                )
                let path = NSBezierPath(rect: rect)
                style(path, annotation: annotation, scale: scale)
                path.stroke()

            case .ellipse:
                let start = mapPoint(annotation.start)
                let end = mapPoint(annotation.end)
                let rect = CGRect(
                    x: min(start.x, end.x),
                    y: min(start.y, end.y),
                    width: abs(end.x - start.x),
                    height: abs(end.y - start.y)
                )
                let path = NSBezierPath(ovalIn: rect)
                style(path, annotation: annotation, scale: scale)
                path.stroke()

            case .arrow:
                drawArrow(
                    from: mapPoint(annotation.start),
                    to: mapPoint(annotation.end),
                    color: annotation.color,
                    lineWidth: annotation.lineWidth * scale,
                    style: arrowStyle
                )

            case .pen, .highlighter:
                guard annotation.points.count > 1 else { continue }
                let path = NSBezierPath()
                path.move(to: mapPoint(annotation.points[0]))
                for point in annotation.points.dropFirst() {
                    path.line(to: mapPoint(point))
                }
                let isHighlighter = annotation.tool == .highlighter
                path.lineWidth = annotation.lineWidth * scale * (isHighlighter ? 4 : 1)
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                annotation.color.withAlphaComponent(isHighlighter ? 0.32 : 1).setStroke()
                path.stroke()

            case .text:
                drawText(annotation, at: mapPoint(annotation.start), scale: scale)

            case .number:
                drawNumber(annotation, at: mapPoint(annotation.start), scale: scale)

            case .ruler:
                drawRuler(
                    annotation,
                    start: mapPoint(annotation.start),
                    end: mapPoint(annotation.end),
                    scale: scale,
                    pixelScale: pixelScale
                )

            case .select, .eraser, .mosaic, .blur:
                break
            }
        }
    }

    private static func style(_ path: NSBezierPath, annotation: Annotation, scale: CGFloat) {
        path.lineWidth = annotation.lineWidth * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        annotation.color.setStroke()
    }

    private static func drawArrow(
        from start: CGPoint,
        to end: CGPoint,
        color: NSColor,
        lineWidth: CGFloat,
        style: ArrowStyle
    ) {
        let path = NSBezierPath()
        path.lineWidth = max(lineWidth, 1)
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()

        path.move(to: start)
        path.line(to: end)
        path.stroke()

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = max(10, lineWidth * 4)
        let headAngle = CGFloat.pi / 7.0

        let p1 = CGPoint(
            x: end.x - headLength * cos(angle - headAngle),
            y: end.y - headLength * sin(angle - headAngle)
        )
        let p2 = CGPoint(
            x: end.x - headLength * cos(angle + headAngle),
            y: end.y - headLength * sin(angle + headAngle)
        )

        switch style {
        case .filled:
            let head = NSBezierPath()
            head.move(to: end)
            head.line(to: p1)
            head.line(to: p2)
            head.close()
            color.setFill()
            head.fill()
        case .open:
            let head = NSBezierPath()
            head.lineWidth = max(lineWidth, 1)
            head.lineCapStyle = .round
            head.lineJoinStyle = .round
            head.move(to: p1)
            head.line(to: end)
            head.line(to: p2)
            head.stroke()
        }
    }

    private static func drawText(_ annotation: Annotation, at point: CGPoint, scale: CGFloat) {
        let font = NSFont.systemFont(ofSize: max(8, annotation.fontSize * scale), weight: .semibold)

        let srgb = annotation.color.usingColorSpace(.sRGB) ?? .white
        let luminance = 0.2126 * srgb.redComponent
            + 0.7152 * srgb.greenComponent
            + 0.0722 * srgb.blueComponent
        let textColor = annotation.textBackground && luminance < 0.38
            ? NSColor.white
            : annotation.color

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = max(1, 2 * scale)
        shadow.shadowOffset = NSSize(width: 0, height: -1 * scale)

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        if !annotation.textBackground {
            attributes[.shadow] = shadow
        }

        if annotation.textBackground {
            let textSize = (annotation.text as NSString).size(withAttributes: attributes)
            let paddingX = 5 * scale
            let paddingY = 2.5 * scale
            let backgroundRect = CGRect(
                x: point.x - paddingX,
                y: point.y - paddingY,
                width: max(1, textSize.width + paddingX * 2),
                height: max(1, textSize.height + paddingY * 2)
            )
            let background = NSBezierPath(
                roundedRect: backgroundRect,
                xRadius: max(2, 4 * scale),
                yRadius: max(2, 4 * scale)
            )
            NSColor.black.withAlphaComponent(0.66).setFill()
            background.fill()
            NSColor.white.withAlphaComponent(0.16).setStroke()
            background.lineWidth = max(0.75, scale)
            background.stroke()
        }

        (annotation.text as NSString).draw(at: point, withAttributes: attributes)
    }

    private static func drawRuler(
        _ annotation: Annotation,
        start: CGPoint,
        end: CGPoint,
        scale: CGFloat,
        pixelScale: CGSize
    ) {
        let lineWidth = max(1, annotation.lineWidth * scale)
        let tickLength = 6 * scale
        let angle = atan2(end.y - start.y, end.x - start.x)
        let perpendicular = angle + .pi / 2
        let perpendicularX = cos(perpendicular) * tickLength
        let perpendicularY = sin(perpendicular) * tickLength

        let line = NSBezierPath()
        line.lineWidth = lineWidth
        line.lineCapStyle = .round
        annotation.color.setStroke()
        line.move(to: start)
        line.line(to: end)
        line.stroke()

        let ticks = NSBezierPath()
        ticks.lineWidth = lineWidth
        ticks.lineCapStyle = .round
        ticks.move(to: CGPoint(x: start.x - perpendicularX, y: start.y - perpendicularY))
        ticks.line(to: CGPoint(x: start.x + perpendicularX, y: start.y + perpendicularY))
        ticks.move(to: CGPoint(x: end.x - perpendicularX, y: end.y - perpendicularY))
        ticks.line(to: CGPoint(x: end.x + perpendicularX, y: end.y + perpendicularY))
        ticks.stroke()

        let pixelWidth = Int(round(abs(end.x - start.x) * pixelScale.width))
        let pixelHeight = Int(round(abs(end.y - start.y) * pixelScale.height))
        let pixelLength = Int(round(hypot(
            abs(end.x - start.x) * pixelScale.width,
            abs(end.y - start.y) * pixelScale.height
        )))
        let labelText = "\(pixelWidth) × \(pixelHeight) px   L \(pixelLength)"

        let font = NSFont.monospacedDigitSystemFont(
            ofSize: max(9, 11 * scale),
            weight: .semibold
        )
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let textSize = (labelText as NSString).size(withAttributes: attributes)
        let paddingX = 6 * scale
        let paddingY = 4 * scale
        let labelSize = CGSize(
            width: textSize.width + paddingX * 2,
            height: textSize.height + paddingY * 2
        )

        let midpoint = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        var origin = CGPoint(
            x: midpoint.x - labelSize.width / 2,
            y: min(start.y, end.y) - labelSize.height - 8 * scale
        )
        if origin.y < 2 * scale {
            origin.y = max(start.y, end.y) + 8 * scale
        }
        origin.x = max(2 * scale, origin.x)

        let labelRect = CGRect(origin: origin, size: labelSize)
        let labelBackground = NSBezierPath(
            roundedRect: labelRect,
            xRadius: 5 * scale,
            yRadius: 5 * scale
        )
        NSColor.black.withAlphaComponent(0.74).setFill()
        labelBackground.fill()
        annotation.color.withAlphaComponent(0.7).setStroke()
        labelBackground.lineWidth = max(1, scale)
        labelBackground.stroke()

        (labelText as NSString).draw(
            at: CGPoint(
                x: labelRect.minX + paddingX,
                y: labelRect.minY + paddingY
            ),
            withAttributes: attributes
        )
    }

    private static func drawNumber(_ annotation: Annotation, at point: CGPoint, scale: CGFloat) {
        let radius = max(12 * scale, 9)
        let circleRect = CGRect(
            x: point.x - radius,
            y: point.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        let circle = NSBezierPath(ovalIn: circleRect)
        annotation.color.setFill()
        circle.fill()

        let border = NSBezierPath(ovalIn: circleRect.insetBy(dx: 0.75, dy: 0.75))
        border.lineWidth = max(1, 1.5 * scale)
        NSColor.white.withAlphaComponent(0.88).setStroke()
        border.stroke()

        let text = "\(annotation.number)"
        let font = NSFont.systemFont(ofSize: max(10, radius * 0.95), weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let textPoint = CGPoint(
            x: circleRect.midX - size.width / 2,
            y: circleRect.midY - size.height / 2
        )
        (text as NSString).draw(at: textPoint, withAttributes: attributes)
    }
}
