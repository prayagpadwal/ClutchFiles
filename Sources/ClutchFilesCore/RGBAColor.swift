import CoreGraphics

/// A plain color value usable outside AppKit (and in tests).
public struct RGBAColor: Equatable, Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
    public static let white = RGBAColor(red: 1, green: 1, blue: 1)
    public static let red = RGBAColor(red: 0.95, green: 0.15, blue: 0.1)
    public static let orange = RGBAColor(red: 1, green: 0.5, blue: 0)
    public static let yellow = RGBAColor(red: 1, green: 0.85, blue: 0)
    public static let green = RGBAColor(red: 0.2, green: 0.75, blue: 0.3)
    public static let blue = RGBAColor(red: 0.1, green: 0.4, blue: 1)

    public var cgColor: CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [red, green, blue, alpha])!
    }

    public func withAlpha(_ value: CGFloat) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: value)
    }
}

/// Shared CoreGraphics canvas helpers. Canvases are flipped so callers draw in top-left coordinates.
enum Canvas {
    static func make(width: Int, height: Int) throws -> CGContext {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ImageEditError.renderFailed
        }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    /// Draws an image into a flipped context at a top-left rect without turning it upside down.
    static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    static func image(from context: CGContext) throws -> CGImage {
        guard let image = context.makeImage() else { throw ImageEditError.renderFailed }
        return image
    }

    static func resized(_ image: CGImage, to size: CGSize) throws -> CGImage {
        let width = max(1, Int(size.width.rounded())), height = max(1, Int(size.height.rounded()))
        let context = try make(width: width, height: height)
        draw(image, in: CGRect(x: 0, y: 0, width: width, height: height), context: context)
        return try self.image(from: context)
    }
}
