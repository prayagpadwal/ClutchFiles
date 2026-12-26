import CoreGraphics
import Foundation

/// Crops an upright image to a top-left pixel rect, optionally resizing to exact output dimensions.
public enum ImageCropper {
    public static func crop(_ url: URL, to rect: CGRect, outputSize: CGSize? = nil) throws -> URL {
        let source = try SourceImage.load(url)
        let bounds = CGRect(origin: .zero, size: source.pixelSize)
        let clamped = rect.integral.intersection(bounds)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1,
              var image = source.image.cropping(to: clamped) else {
            throw ImageEditError.emptySelection
        }
        if let outputSize, outputSize.width >= 1, outputSize.height >= 1 {
            image = try Canvas.resized(image, to: outputSize)
        }
        return try ImageEncoder.save(image, as: source.editedFormat, nextTo: url, suffix: "cropped",
                                     properties: source.propertiesForEditedCopy)
    }

    /// Applies the same rect, scaled proportionally, to images of different sizes (batch crop).
    public static func proportionalRect(_ rect: CGRect, from reference: CGSize, to target: CGSize) -> CGRect {
        guard reference.width > 0, reference.height > 0 else { return .zero }
        let sx = target.width / reference.width, sy = target.height / reference.height
        return CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy)
    }
}
