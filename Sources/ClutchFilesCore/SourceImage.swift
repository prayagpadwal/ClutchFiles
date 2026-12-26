import CoreGraphics
import Foundation
import ImageIO

/// A decoded image, rotated upright, plus what we know about the file it came from.
public struct SourceImage {
    public let url: URL
    public let image: CGImage
    public let format: ImageFormat
    /// Properties of the first frame (EXIF, GPS, TIFF…) as read from the file.
    public let properties: [CFString: Any]
    public let fileSize: Int

    public var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }

    public static func load(_ url: URL) throws -> SourceImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ImageEditError.unreadableSource
        }
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        // Thumbnail API at full size is the simplest way to apply EXIF orientation.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageEditError.unreadableSource
        }
        let detected = (CGImageSourceGetType(source) as String?).flatMap(ImageFormat.init(utTypeIdentifier:))
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return SourceImage(url: url, image: image, format: detected ?? ImageFormat(url: url) ?? .png,
                           properties: properties, fileSize: size)
    }

    /// Format for an edited copy: the source's own format when we can write it, else PNG.
    public var editedFormat: ImageFormat { format.isWritable ? format : .png }

    /// Metadata to carry into an edited copy: everything except orientation and pixel dimensions,
    /// since the pixels we write are already upright and may have a new size.
    public var propertiesForEditedCopy: [CFString: Any] {
        var copy = properties
        copy[kCGImagePropertyOrientation] = 1
        copy.removeValue(forKey: kCGImagePropertyPixelWidth)
        copy.removeValue(forKey: kCGImagePropertyPixelHeight)
        if var tiff = copy[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            copy[kCGImagePropertyTIFFDictionary] = tiff
        }
        return copy
    }
}
