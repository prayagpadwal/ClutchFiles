import CoreGraphics
import Foundation
import ImageIO

/// Photos → PDF: one photo per page, upright, at full resolution but a printable page size,
/// with photos stored as JPEG inside so a phone photo doesn't become a 30 MB PDF.
public enum PhotoPDF {
    /// Long side of an A4 page in points. Bigger photos get a page this size (still full resolution);
    /// smaller ones keep 1 pixel = 1 point.
    public static let maxPageSide: CGFloat = 842
    static let jpegQuality = 0.85
    public static let combinedName = "Photos"

    public enum Failure: Error, Equatable, LocalizedError {
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .unreadable(let name): return "\(name) couldn't be read as a photo, so no PDF was made."
            }
        }
    }

    public static func pageSize(for pixels: CGSize) -> CGSize {
        let longest = max(pixels.width, pixels.height)
        guard longest > maxPageSide else { return pixels }
        let scale = maxPageSide / longest
        return CGSize(width: pixels.width * scale, height: pixels.height * scale)
    }

    /// One photo → "name.pdf" next to it.
    public static func make(from url: URL) throws -> URL {
        try make(from: [url], named: url.deletingPathExtension().lastPathComponent)
    }

    /// Several photos, in the given order → one "Photos.pdf" next to the first.
    public static func combine(_ urls: [URL], progress: ((Double) -> Void)? = nil) throws -> URL {
        try make(from: urls, named: combinedName, progress: progress)
    }

    private static func make(from urls: [URL], named name: String, progress: ((Double) -> Void)? = nil) throws -> URL {
        guard let first = urls.first else { throw ImageEditError.emptySelection }
        let data = NSMutableData()
        var firstBox = CGRect(x: 0, y: 0, width: maxPageSide, height: maxPageSide)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &firstBox, nil) else {
            throw ImageEditError.encodeFailed(.pdf)
        }
        for (index, url) in urls.enumerated() {
            guard let source = try? SourceImage.load(url) else { throw Failure.unreadable(url.lastPathComponent) }
            let picture = try embeddable(source.image)
            var box = CGRect(origin: .zero, size: pageSize(for: source.pixelSize))
            let info = [kCGPDFContextMediaBox as String: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary
            context.beginPDFPage(info)
            context.interpolationQuality = .high
            context.draw(picture, in: box)
            context.endPDFPage()
            progress?(Double(index + 1) / Double(urls.count))
        }
        context.closePDF()
        let anchor = first.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension("pdf")
        return try ImageEncoder.write(data as Data, nextTo: anchor, format: .pdf)
    }

    /// Opaque photos are re-backed by JPEG data, which Quartz embeds as-is (DCT) instead of
    /// storing raw pixels; transparent ones stay lossless so their see-through parts survive.
    private static func embeddable(_ image: CGImage) throws -> CGImage {
        if ImageCompressor.hasTransparency(image) { return image }
        let jpeg = try ImageEncoder.encode(image, as: .jpg, quality: jpegQuality)
        guard let provider = CGDataProvider(data: jpeg as CFData),
              let backed = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            return image
        }
        return backed
    }
}
