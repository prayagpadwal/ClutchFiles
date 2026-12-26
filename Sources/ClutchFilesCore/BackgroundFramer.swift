import CoreGraphics
import CoreImage
import Foundation

public enum FrameBackground: Equatable, Sendable {
    case solid(RGBAColor)
    case gradient(RGBAColor, RGBAColor)
    /// The photo itself, enlarged and blurred.
    case blurredPhoto
    /// A separate image supplied at render time.
    case customImage
    /// Nothing behind the photo (for a cut-out subject saved as PNG).
    case transparent
}

public struct FrameOptions: Equatable, Sendable {
    public var background: FrameBackground = .gradient(RGBAColor(red: 1, green: 0.62, blue: 0.2), RGBAColor(red: 0.95, green: 0.3, blue: 0.45))
    /// nil = canvas follows the photo's shape.
    public var aspectRatio: AspectRatio?
    /// Space around the photo as a fraction of its longer side.
    public var padding: Double = 0.1
    /// Corner radius as a fraction of the photo's shorter side.
    public var cornerRadius: Double = 0.04
    /// Shadow strength 0…1.
    public var shadow: Double = 0.5
    /// The photo is a cut-out subject: shadow follows its outline and corners aren't rounded.
    public var subjectOnly = false

    public init() {}
}

/// Places a photo on a new canvas (solid, gradient, blurred or custom background).
public enum BackgroundFramer {
    static let blurRadiusFraction: CGFloat = 0.04

    public static func canvasSize(for imageSize: CGSize, options: FrameOptions) -> CGSize {
        let pad = max(imageSize.width, imageSize.height) * CGFloat(options.padding)
        var size = CGSize(width: imageSize.width + pad * 2, height: imageSize.height + pad * 2)
        if let ratio = options.aspectRatio {
            if size.width / size.height > ratio.value {
                size.height = size.width / ratio.value
            } else {
                size.width = size.height * ratio.value
            }
        }
        return CGSize(width: size.width.rounded(), height: size.height.rounded())
    }

    public static func render(_ image: CGImage, options: FrameOptions, customBackground: CGImage? = nil) throws -> CGImage {
        let photoSize = CGSize(width: image.width, height: image.height)
        let canvas = canvasSize(for: photoSize, options: options)
        let context = try Canvas.make(width: Int(canvas.width), height: Int(canvas.height))
        let full = CGRect(origin: .zero, size: canvas)

        try drawBackground(options.background, in: full, photo: image, custom: customBackground, context: context)

        let photoRect = CGRect(x: ((canvas.width - photoSize.width) / 2).rounded(), y: ((canvas.height - photoSize.height) / 2).rounded(),
                               width: photoSize.width, height: photoSize.height)
        let radius = min(photoSize.width, photoSize.height) * CGFloat(options.cornerRadius)
        let path = CGPath(roundedRect: photoRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        if options.subjectOnly {
            context.saveGState()
            if options.shadow > 0 { setShadow(options.shadow, photoSize: photoSize, context: context) }
            Canvas.draw(image, in: photoRect, context: context) // the shadow follows the cut-out's alpha
            context.restoreGState()
            return try Canvas.image(from: context)
        }
        if options.shadow > 0 {
            context.saveGState()
            setShadow(options.shadow, photoSize: photoSize, context: context)
            context.addPath(path)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            context.restoreGState()
        }
        context.saveGState()
        context.addPath(path)
        context.clip()
        Canvas.draw(image, in: photoRect, context: context)
        context.restoreGState()
        return try Canvas.image(from: context)
    }

    private static func setShadow(_ strength: Double, photoSize: CGSize, context: CGContext) {
        let blur = max(photoSize.width, photoSize.height) * 0.04 * CGFloat(strength)
        context.setShadow(offset: CGSize(width: 0, height: blur * 0.4), blur: blur, color: CGColor(gray: 0, alpha: 0.55 * strength))
    }

    private static func drawBackground(_ background: FrameBackground, in rect: CGRect, photo: CGImage,
                                       custom: CGImage?, context: CGContext) throws {
        switch background {
        case .solid(let color):
            context.setFillColor(color.cgColor)
            context.fill(rect)
        case .gradient(let start, let end):
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      colors: [start.cgColor, end.cgColor] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        case .blurredPhoto:
            Canvas.draw(try blurred(photo, filling: rect.size), in: aspectFill(photo, in: rect), context: context)
        case .transparent:
            break
        case .customImage:
            guard let custom else {
                context.setFillColor(RGBAColor.white.cgColor)
                context.fill(rect)
                return
            }
            Canvas.draw(custom, in: aspectFill(custom, in: rect), context: context)
        }
    }

    private static func aspectFill(_ image: CGImage, in rect: CGRect) -> CGRect {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    private static func blurred(_ image: CGImage, filling size: CGSize) throws -> CGImage {
        let input = CIImage(cgImage: image)
        let radius = max(size.width, size.height) * blurRadiusFraction
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: input.extent)
        guard let result = PhotoEditor.context.createCGImage(output, from: input.extent) else { throw ImageEditError.renderFailed }
        return result
    }
}
