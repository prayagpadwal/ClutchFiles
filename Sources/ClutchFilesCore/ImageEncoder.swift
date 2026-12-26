import CoreGraphics
import Foundation
import ImageIO

/// Encodes CGImages into file data for every writable output format.
public enum ImageEncoder {
    public static let defaultQuality = 0.9
    /// Apple's AVIF encoder refuses quality 1.0 (lossless) and writes nothing; 0.99 is visually identical.
    static let maxAVIFQuality = 0.99

    public static func encode(_ image: CGImage, as format: ImageFormat, quality: Double = defaultQuality,
                              properties: [CFString: Any] = [:]) throws -> Data {
        guard format.isWritable else { throw ImageEditError.encodeFailed(format) }
        let prepared = format.supportsTransparency ? image : try flattened(image)
        if format == .pdf { return try encodePDF(prepared) }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else {
            throw ImageEditError.encodeFailed(format)
        }
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = format == .avif ? min(quality, maxAVIFQuality) : quality
        CGImageDestinationAddImage(destination, prepared, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageEditError.encodeFailed(format) }
        return data as Data
    }

    /// Writes data next to `source`, never overwriting an existing file.
    public static func write(_ data: Data, nextTo source: URL, format: ImageFormat, suffix: String? = nil) throws -> URL {
        for _ in 0..<OutputNamer.maxAttempts {
            let destination = OutputNamer.destination(for: source, format: format, suffix: suffix)
            do {
                try data.write(to: destination, options: .withoutOverwriting)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue // lost a race with another writer; pick the next free name
            } catch {
                throw ImageEditError.writeFailed
            }
        }
        throw ImageEditError.writeFailed
    }

    @discardableResult
    public static func save(_ image: CGImage, as format: ImageFormat, nextTo source: URL, suffix: String? = nil,
                            quality: Double = defaultQuality, properties: [CFString: Any] = [:]) throws -> URL {
        let data = try encode(image, as: format, quality: quality, properties: properties)
        return try write(data, nextTo: source, format: format, suffix: suffix)
    }

    /// One page sized to the image (1 px = 1 pt).
    private static func encodePDF(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw ImageEditError.encodeFailed(.pdf)
        }
        context.beginPDFPage(nil)
        context.draw(image, in: box)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    /// Composites the image over white, removing the alpha channel.
    public static func flattened(_ image: CGImage) throws -> CGImage {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw ImageEditError.renderFailed
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        guard let result = context.makeImage() else { throw ImageEditError.renderFailed }
        return result
    }
}
