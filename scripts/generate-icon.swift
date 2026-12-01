import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

let canvas = NSRect(x: 0, y: 0, width: size, height: size)
NSGraphicsContext.current?.cgContext.clear(canvas)

let backgroundRect = canvas.insetBy(dx: 56, dy: 56)
let backgroundPath = NSBezierPath(roundedRect: backgroundRect, xRadius: 212, yRadius: 212)
NSGraphicsContext.saveGraphicsState()
backgroundPath.addClip()
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.10, green: 0.36, blue: 0.98, alpha: 1),
    NSColor(srgbRed: 0.38, green: 0.20, blue: 0.90, alpha: 1)
])!
gradient.draw(in: backgroundPath, angle: -55)

let glow = NSBezierPath(ovalIn: NSRect(x: 420, y: -100, width: 760, height: 760))
NSColor.white.withAlphaComponent(0.10).setFill()
glow.fill()

let selection = NSRect(x: 220, y: 270, width: 584, height: 484)
let selectionFill = NSBezierPath(roundedRect: selection, xRadius: 26, yRadius: 26)
NSColor.white.withAlphaComponent(0.10).setFill()
selectionFill.fill()

let border = NSBezierPath(roundedRect: selection, xRadius: 26, yRadius: 26)
border.lineWidth = 22
NSColor.white.withAlphaComponent(0.96).setStroke()
border.stroke()

let handles: [CGPoint] = [
    CGPoint(x: selection.minX, y: selection.minY),
    CGPoint(x: selection.midX, y: selection.minY),
    CGPoint(x: selection.maxX, y: selection.minY),
    CGPoint(x: selection.minX, y: selection.midY),
    CGPoint(x: selection.maxX, y: selection.midY),
    CGPoint(x: selection.minX, y: selection.maxY),
    CGPoint(x: selection.midX, y: selection.maxY),
    CGPoint(x: selection.maxX, y: selection.maxY)
]
for center in handles {
    let rect = NSRect(x: center.x - 30, y: center.y - 30, width: 60, height: 60)
    let handle = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
    NSColor.white.setFill()
    handle.fill()
}

let dot = NSBezierPath(ovalIn: NSRect(x: 690, y: 630, width: 128, height: 128))
NSColor(srgbRed: 1.0, green: 0.56, blue: 0.16, alpha: 1).setFill()
dot.fill()
let dotRing = NSBezierPath(ovalIn: NSRect(x: 690, y: 630, width: 128, height: 128).insetBy(dx: 9, dy: 9))
dotRing.lineWidth = 10
NSColor.white.withAlphaComponent(0.9).setStroke()
dotRing.stroke()

NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))
print("wrote icon")
