import AppKit
import CoreGraphics

enum ScrollAxis {
    case vertical
    case horizontal
}

struct ScrollFrameSignature {
    let axis: ScrollAxis
    let major: Int
    let minor: Int
    let samples: [UInt8]

    init?(image: CGImage, axis: ScrollAxis) {
        guard image.width > 1, image.height > 1 else { return nil }

        let acrossSamples = 56
        let major: Int
        let minor: Int
        let rawWidth: Int
        let rawHeight: Int

        switch axis {
        case .vertical:
            major = image.height
            minor = min(acrossSamples, image.width)
            rawWidth = minor
            rawHeight = major
        case .horizontal:
            major = image.width
            minor = min(acrossSamples, image.height)
            rawWidth = major
            rawHeight = minor
        }

        var raw = [UInt8](repeating: 0, count: rawWidth * rawHeight)
        let ok = raw.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: rawWidth,
                height: rawHeight,
                bitsPerComponent: 8,
                bytesPerRow: rawWidth,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return false
            }
            context.interpolationQuality = .low
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: rawWidth, height: rawHeight)
            )
            return true
        }
        guard ok else { return nil }

        if axis == .vertical {
            self.samples = raw
        } else {
            var transposed = [UInt8](repeating: 0, count: major * minor)
            for majorIndex in 0..<major {
                for minorIndex in 0..<minor {
                    transposed[majorIndex * minor + minorIndex] =
                        raw[minorIndex * major + majorIndex]
                }
            }
            self.samples = transposed
        }

        self.axis = axis
        self.major = major
        self.minor = minor
    }

    func meanDifference(
        to other: ScrollFrameSignature,
        offset: Int,
        sampleMajor: Int = 40,
        ignoringLead: Int = 0,
        ignoringTrailMinor: Int = 2
    ) -> Double? {
        guard axis == other.axis,
              major == other.major,
              minor == other.minor,
              offset >= 0,
              offset < major
        else { return nil }

        let comparisonEnd = major - offset
        let start = max(0, ignoringLead)
        guard comparisonEnd > start + 4 else { return nil }

        let usableMinor = minor - ignoringTrailMinor
        guard usableMinor > 0 else { return nil }

        let count = min(sampleMajor, comparisonEnd - start)
        guard count > 0 else { return nil }

        var sum: Int64 = 0
        var samplesCompared = 0

        samples.withUnsafeBufferPointer { source in
            other.samples.withUnsafeBufferPointer { target in
                for index in 0..<count {
                    let majorIndex = start + Int(
                        Double(comparisonEnd - start - 1)
                            * Double(index)
                            / Double(max(count - 1, 1))
                    )
                    let sourceBase = majorIndex * minor
                    let targetBase = (majorIndex + offset) * minor
                    for minorIndex in 0..<usableMinor {
                        let difference = Int(source[sourceBase + minorIndex])
                            - Int(target[targetBase + minorIndex])
                        sum += Int64(abs(difference))
                        samplesCompared += 1
                    }
                }
            }
        }

        guard samplesCompared > 0 else { return nil }
        return Double(sum) / Double(samplesCompared)
    }
}

enum ScrollFrameResult {
    case appended(Int)
    case unchanged
    case unmatched
}

final class ScrollStitcher {
    let axis: ScrollAxis
    let frameWidth: Int
    let frameHeight: Int
    let maximumLength: Int

    private let initialImage: CGImage
    private var strips: [CGImage] = []
    private var lastSignature: ScrollFrameSignature

    private(set) var totalLength: Int
    private(set) var lastAppendAt: Date?
    private(set) var lastMatchScore: Double?

    var appendedLength: Int {
        totalLength - (axis == .vertical ? frameHeight : frameWidth)
    }

    var totalWidth: Int {
        axis == .vertical ? frameWidth : totalLength
    }

    var totalHeight: Int {
        axis == .vertical ? totalLength : frameHeight
    }

    var hasNewContent: Bool {
        !strips.isEmpty
    }

    init?(initialFrame: CGImage, maximumLength: Int, axis: ScrollAxis) {
        guard initialFrame.width > 1, initialFrame.height > 1,
              let signature = ScrollFrameSignature(image: initialFrame, axis: axis)
        else { return nil }

        let initialLength = axis == .vertical ? initialFrame.height : initialFrame.width
        self.axis = axis
        self.initialImage = initialFrame
        self.frameWidth = initialFrame.width
        self.frameHeight = initialFrame.height
        self.maximumLength = max(initialLength, maximumLength)
        self.totalLength = initialLength
        self.lastSignature = signature
    }

    func process(_ frame: CGImage, now: Date = Date()) -> ScrollFrameResult {
        guard frame.width == frameWidth,
              frame.height == frameHeight,
              let newSignature = ScrollFrameSignature(image: frame, axis: axis)
        else {
            return .unmatched
        }

        let majorLength = axis == .vertical ? frameHeight : frameWidth
        let ignoreLead = min(160, max(12, Int(Double(majorLength) * 0.18)))
        let minimumComparisonLength = max(32, majorLength / 10)
        let maximumOffset = majorLength - ignoreLead - minimumComparisonLength

        // If the frame is effectively unchanged, ignore it. This keeps animations
        // and repeated captures from being treated as scrolling.
        let unchangedScore = newSignature.meanDifference(
            to: lastSignature,
            offset: 0,
            sampleMajor: 48,
            ignoringLead: 0
        ) ?? .greatestFiniteMagnitude

        if unchangedScore < 2.2 {
            lastSignature = newSignature
            lastMatchScore = unchangedScore
            return .unchanged
        }

        guard maximumOffset > 2 else { return .unmatched }

        var bestOffset = 0
        var bestScore = Double.greatestFiniteMagnitude
        for offset in 2...maximumOffset {
            guard let score = newSignature.meanDifference(
                to: lastSignature,
                offset: offset,
                sampleMajor: 32,
                ignoringLead: ignoreLead
            ) else {
                continue
            }
            if score < bestScore {
                bestScore = score
                bestOffset = offset
            }
        }

        guard bestOffset > 1, bestScore < 13.0 else {
            lastMatchScore = nil
            return .unmatched
        }

        let remaining = maximumLength - totalLength
        guard remaining > 0 else { return .unmatched }
        let appendLength = min(bestOffset, remaining)
        guard appendLength > 0 else { return .unmatched }

        let stripRect: CGRect
        switch axis {
        case .vertical:
            stripRect = CGRect(
                x: 0,
                y: frameHeight - bestOffset,
                width: frameWidth,
                height: appendLength
            )
        case .horizontal:
            stripRect = CGRect(
                x: frameWidth - bestOffset,
                y: 0,
                width: appendLength,
                height: frameHeight
            )
        }

        guard let strip = frame.cropping(to: stripRect) else {
            return .unmatched
        }

        strips.append(strip)
        totalLength += appendLength
        lastAppendAt = now
        lastMatchScore = bestScore
        lastSignature = newSignature
        return .appended(appendLength)
    }

    func composedBitmap() -> NSBitmapImageRep? {
        let width = totalWidth
        let height = totalHeight
        guard totalLength > 0, width > 0, height > 0 else { return nil }

        var pieces: [(CGImage, CGPoint)] = [(initialImage, .zero)]
        var offset = axis == .vertical ? frameHeight : frameWidth
        for strip in strips {
            let position: CGPoint = axis == .vertical
                ? CGPoint(x: 0, y: offset)
                : CGPoint(x: offset, y: 0)
            pieces.append((strip, position))
            offset += axis == .vertical ? strip.height : strip.width
        }

        let view = ScrollCompositeView(
            frame: CGRect(x: 0, y: 0, width: width, height: height),
            pieces: pieces
        )

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }
}

private final class ScrollCompositeView: NSView {
    let pieces: [(CGImage, CGPoint)]

    init(frame: CGRect, pieces: [(CGImage, CGPoint)]) {
        self.pieces = pieces
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        for (image, origin) in pieces {
            let nsImage = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
            nsImage.draw(
                in: CGRect(
                    x: origin.x,
                    y: origin.y,
                    width: CGFloat(image.width),
                    height: CGFloat(image.height)
                )
            )
        }
    }
}
