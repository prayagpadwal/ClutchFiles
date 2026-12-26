import CoreGraphics
import Foundation
import ImageIO

/// The convert engine: decodes the first frame and re-encodes it to the target format.
public enum ImageConverter {
    public enum ConversionError: Error, Equatable, LocalizedError {
        case unreadableSource
        case cannotCreateDestination
        case writeFailed

        public var errorDescription: String? {
            switch self {
            case .unreadableSource: return "The file couldn't be read as an image."
            case .cannotCreateDestination: return "The converted file couldn't be created."
            case .writeFailed: return "Writing the converted file failed."
            }
        }
    }

    public static let defaultQuality = ImageEncoder.defaultQuality

    @discardableResult
    public static func convert(_ source: URL, to format: ImageFormat, quality: Double = defaultQuality) throws -> URL {
        if format == .pdf { return try PhotoPDF.make(from: source) }
        // Always write upright pixels: AVIF, BMP, GIF and many upload sites ignore the EXIF
        // orientation tag, so a phone photo that relied on it would come out sideways.
        guard let loaded = try? SourceImage.load(source) else { throw ConversionError.unreadableSource }
        let image = loaded.image
        let carried = loaded.propertiesForEditedCopy

        let data: Data
        do {
            data = try ImageEncoder.encode(image, as: format, quality: quality, properties: carried)
        } catch {
            throw ConversionError.cannotCreateDestination
        }
        do {
            return try ImageEncoder.write(data, nextTo: source, format: format)
        } catch {
            throw ConversionError.writeFailed
        }
    }
}
