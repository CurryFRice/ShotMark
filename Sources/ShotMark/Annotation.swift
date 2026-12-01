import AppKit

enum ArrowStyle: String, CaseIterable, Identifiable {
    case filled
    case open

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .filled: return "实心箭头"
        case .open: return "线框箭头"
        }
    }
}

enum AnnotationTool: String, CaseIterable, Identifiable {
    case select
    case eraser
    case rectangle
    case ellipse
    case arrow
    case pen
    case highlighter
    case text
    case number
    case ruler
    case mosaic
    case blur

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .eraser: return "eraser"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .number: return "1.circle"
        case .ruler: return "ruler"
        case .mosaic: return "squareshape.split.2x2"
        case .blur: return "drop.halffull"
        }
    }

    var label: String {
        switch self {
        case .select: return "选择/移动标注"
        case .eraser: return "橡皮擦（点击或拖动删除标注）"
        case .rectangle: return "矩形"
        case .ellipse: return "椭圆"
        case .arrow: return "箭头"
        case .pen: return "画笔"
        case .highlighter: return "荧光笔"
        case .text: return "文字"
        case .number: return "序号"
        case .ruler: return "标尺"
        case .mosaic: return "马赛克笔刷"
        case .blur: return "模糊笔刷"
        }
    }

    var keyboardCharacter: String? {
        switch self {
        case .select: return "v"
        case .eraser: return "e"
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .arrow: return "a"
        case .pen: return "p"
        case .highlighter: return "h"
        case .text: return "t"
        case .number: return "n"
        case .ruler: return "l"
        case .mosaic: return "m"
        case .blur: return "b"
        }
    }

    var isFreehand: Bool {
        switch self {
        case .pen, .highlighter, .mosaic, .blur:
            return true
        default:
            return false
        }
    }

    var isEffectBrush: Bool {
        self == .mosaic || self == .blur
    }
}

struct Annotation: Identifiable {
    let id: UUID
    var tool: AnnotationTool
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint]
    var text: String
    var color: NSColor
    var lineWidth: CGFloat
    var fontSize: CGFloat
    var number: Int
    var textBackground: Bool

    init(
        tool: AnnotationTool,
        start: CGPoint,
        end: CGPoint? = nil,
        points: [CGPoint] = [],
        text: String = "",
        color: NSColor,
        lineWidth: CGFloat,
        fontSize: CGFloat,
        number: Int = 0,
        textBackground: Bool = false
    ) {
        self.id = UUID()
        self.tool = tool
        self.start = start
        self.end = end ?? start
        self.points = points
        self.text = text
        self.color = color
        self.lineWidth = lineWidth
        self.fontSize = fontSize
        self.number = number
        self.textBackground = textBackground
    }

    var brushWidth: CGFloat {
        max(2, lineWidth * 6)
    }

    var rect: CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    var boundingRect: CGRect {
        if tool.isFreehand {
            guard let first = points.first else { return .zero }
            var minX = first.x
            var minY = first.y
            var maxX = first.x
            var maxY = first.y
            for point in points.dropFirst() {
                minX = min(minX, point.x)
                minY = min(minY, point.y)
                maxX = max(maxX, point.x)
                maxY = max(maxY, point.y)
            }
            var result = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            if tool.isEffectBrush {
                result = result.insetBy(dx: -brushWidth / 2, dy: -brushWidth / 2)
            }
            return result
        }
        return rect
    }

    var displayBounds: CGRect {
        switch tool {
        case .text:
            let font = NSFont.systemFont(ofSize: max(8, fontSize), weight: .semibold)
            let displayText = text.isEmpty ? " " : text
            let size = (displayText as NSString).size(
                withAttributes: [.font: font]
            )
            let box = CGRect(
                x: start.x,
                y: start.y,
                width: max(size.width, 8),
                height: max(size.height, 12)
            )
            if textBackground {
                return box.insetBy(dx: -5, dy: -2.5)
            }
            return box
        case .number:
            let radius: CGFloat = 16
            return CGRect(
                x: start.x - radius,
                y: start.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        default:
            return boundingRect.standardized
        }
    }

    var interactionBounds: CGRect {
        var box = displayBounds
        if box.width < 14 {
            box = box.insetBy(dx: -(14 - box.width) / 2, dy: 0)
        }
        if box.height < 14 {
            box = box.insetBy(dx: 0, dy: -(14 - box.height) / 2)
        }
        return box.insetBy(dx: -4, dy: -4)
    }

    var isResizable: Bool {
        tool != .text && tool != .number
    }

    func translated(by delta: CGSize) -> Annotation {
        var result = self
        result.start.x += delta.width
        result.start.y += delta.height
        result.end.x += delta.width
        result.end.y += delta.height
        result.points = points.map {
            CGPoint(x: $0.x + delta.width, y: $0.y + delta.height)
        }
        return result
    }

    func transformed(from oldRect: CGRect, to newRect: CGRect) -> Annotation {
        guard oldRect.width > 0.01, oldRect.height > 0.01 else { return self }

        func map(_ point: CGPoint) -> CGPoint {
            let nx = (point.x - oldRect.minX) / oldRect.width
            let ny = (point.y - oldRect.minY) / oldRect.height
            return CGPoint(
                x: newRect.minX + nx * newRect.width,
                y: newRect.minY + ny * newRect.height
            )
        }

        var result = self
        result.start = map(start)
        result.end = map(end)
        result.points = points.map(map)
        return result
    }
}

enum AnnotationPalette {
    static let colors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.20, blue: 0.18, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.58, blue: 0.10, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.85, blue: 0.12, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.80, blue: 0.36, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.56, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 1)
    ]
}
