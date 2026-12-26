import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Lifts the people/objects out of a photo on-device (Apple Vision), leaving a transparent
/// or plain-colored background. Needs macOS 14; earlier systems get a clear message.
public enum BackgroundRemover {
    public enum Failure: Error, Equatable, LocalizedError {
        case noSubject
        case needsNewerMacOS

        public var errorDescription: String? {
            switch self {
            case .noSubject: return "No person or object stands out from the background in this photo."
            case .needsNewerMacOS: return "Removing backgrounds needs macOS 14 or later."
            }
        }
    }

    public static var isAvailable: Bool {
        if #available(macOS 14, *) { return true } else { return false }
    }

    /// The subject on transparency, same size as the photo.
    public static func cutout(_ image: CGImage) throws -> CGImage {
        guard #available(macOS 14, *) else { throw Failure.needsNewerMacOS }
        let photo = CIImage(cgImage: image)
        let mask = try subjectMask(image)
        let output = photo.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: photo.extent),
            kCIInputMaskImageKey: mask,
        ])
        guard let result = PhotoEditor.context.createCGImage(output, from: photo.extent, format: .RGBA8,
                                                             colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else {
            throw ImageEditError.renderFailed
        }
        return result
    }

    /// The subject on a solid color (e.g. white for ID and form photos).
    public static func onColor(_ image: CGImage, _ color: RGBAColor) throws -> CGImage {
        let subject = try cutout(image)
        let context = try Canvas.make(width: image.width, height: image.height)
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(color.cgColor)
        context.fill(full)
        Canvas.draw(subject, in: full, context: context)
        return try Canvas.image(from: context)
    }

    /// "name no background.png" next to the photo: PNG, because only it keeps transparency everywhere.
    public static func save(_ url: URL) throws -> URL {
        let source = try SourceImage.load(url)
        return try ImageEncoder.save(try cutout(source.image), as: .png, nextTo: url, suffix: "no background",
                                     properties: source.propertiesForEditedCopy)
    }

    @available(macOS 14, *)
    private static func subjectMask(_ image: CGImage) throws -> CIImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.noSubject }
        let buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        return CIImage(cvPixelBuffer: buffer)
    }
}
