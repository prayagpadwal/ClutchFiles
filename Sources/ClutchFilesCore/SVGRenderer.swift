import AppKit
import Foundation

/// Converts SVG vector images using macOS's own SVG support.
public enum SVGRenderer {
    /// Raster outputs are at least this many pixels on the longest side, so they look crisp.
    public static let minimumLongestSide: CGFloat = 2048
    static let minimumScale: CGFloat = 2

    public static func isSVG(_ url: URL) -> Bool { url.pathExtension.lowercased() == "svg" }

    public static func targets(for urls: [URL]) -> [ImageFormat] {
        guard !urls.isEmpty, urls.allSatisfy(isSVG) else { return [] }
        return [.png, .jpg, .pdf, .heic]
    }

    public static func convert(_ url: URL, to format: ImageFormat) throws -> URL {
        guard let image = NSImage(contentsOf: url), !image.representations.isEmpty,
              image.size.width > 0, image.size.height > 0 else {
            throw ImageEditError.unreadableSource
        }
        let data = format == .pdf ? try vectorPDF(image) : try ImageEncoder.encode(try raster(image), as: format)
        return try ImageEncoder.write(data, nextTo: url, format: format)
    }

    private static func raster(_ image: NSImage) throws -> CGImage {
        let longest = max(image.size.width, image.size.height)
        let scale = max(minimumScale, minimumLongestSide / longest)
        let width = Int((image.size.width * scale).rounded()), height = Int((image.size.height * scale).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ImageEditError.renderFailed
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        guard let output = context.makeImage() else { throw ImageEditError.renderFailed }
        return output
    }

    /// Drawing into a PDF context keeps the shapes as vectors.
    private static func vectorPDF(_ image: NSImage) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: image.size)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw ImageEditError.encodeFailed(.pdf)
        }
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: box)
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
