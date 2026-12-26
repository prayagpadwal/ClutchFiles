import CoreGraphics
import CoreImage
import Foundation
import Vision

public enum RedactionStyle: Equatable, Sendable {
    case solid(RGBAColor)
    case blur
    case pixelate
}

public struct Redaction: Equatable, Identifiable, Sendable {
    public let id: UUID
    /// Top-left pixel coordinates.
    public var rect: CGRect
    public var style: RedactionStyle

    public init(id: UUID = UUID(), rect: CGRect, style: RedactionStyle) {
        self.id = id
        self.rect = rect
        self.style = style
    }
}

/// Covers private regions and finds faces/text on-device with Vision.
public enum Redactor {
    /// Detected boxes are grown by this fraction so edges of faces/text are fully covered.
    public static let detectionPadding: CGFloat = 0.15
    static let pixelBlocksAcross: CGFloat = 6

    public static func apply(_ redactions: [Redaction], to image: CGImage) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var composite = CIImage(cgImage: image)
        for redaction in redactions {
            let rect = redaction.rect.intersection(bounds)
            guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { continue }
            // Core Image uses a bottom-left origin.
            let ciRect = CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
            switch redaction.style {
            case .solid(let color):
                let fill = CIImage(color: CIColor(cgColor: color.withAlpha(1).cgColor)).cropped(to: ciRect)
                composite = fill.composited(over: composite)
            case .blur:
                let sigma = max(rect.width, rect.height) / 8
                let patch = composite.cropped(to: ciRect).clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: ciRect)
                composite = patch.composited(over: composite)
            case .pixelate:
                let scale = max(max(rect.width, rect.height) / pixelBlocksAcross, 4)
                let patch = composite.cropped(to: ciRect).clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: scale,
                                                                kCIInputCenterKey: CIVector(x: ciRect.minX, y: ciRect.minY)])
                    .cropped(to: ciRect)
                composite = patch.composited(over: composite)
            }
        }
        guard let output = PhotoEditor.context.createCGImage(composite, from: bounds) else { throw ImageEditError.renderFailed }
        return output
    }

    public static func save(_ url: URL, redactions: [Redaction]) throws -> URL {
        let source = try SourceImage.load(url)
        let output = try apply(redactions, to: source.image)
        // Redacted copies drop metadata: location or names there would defeat the point.
        return try ImageEncoder.save(output, as: source.editedFormat, nextTo: url, suffix: "redacted")
    }

    public static func detectFaces(in image: CGImage) throws -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).map { pixelRect(fromNormalized: $0.boundingBox, imageSize: size, padding: detectionPadding) }
    }

    public static func detectText(in image: CGImage) throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).map { pixelRect(fromNormalized: $0.boundingBox, imageSize: size, padding: 0.05) }
    }

    /// Vision boxes are normalized with a bottom-left origin; convert to top-left pixels and pad.
    public static func pixelRect(fromNormalized box: CGRect, imageSize: CGSize, padding: CGFloat) -> CGRect {
        let rect = CGRect(x: box.minX * imageSize.width, y: (1 - box.maxY) * imageSize.height,
                          width: box.width * imageSize.width, height: box.height * imageSize.height)
        let padded = rect.insetBy(dx: -rect.width * padding, dy: -rect.height * padding)
        return padded.intersection(CGRect(origin: .zero, size: imageSize))
    }
}
