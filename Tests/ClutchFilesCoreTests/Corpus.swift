import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ClutchFilesCore

/// Real-world-shaped inputs that break naive tools. Generated per test into a temp folder; never committed.
/// See docs/plan-depth.md §2.
enum Corpus {
    struct Photo {
        let url: URL
        /// Size a viewer shows after applying EXIF orientation.
        let uprightSize: CGSize
    }

    /// Modernizr's 1×1 WebP probes: macOS can read WebP but nothing here can write it.
    static let webpLossy = Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!

    /// Blue picture with a red top-left quadrant, so rotation mistakes show up as moved colors.
    static func quadrantImage(width: Int, height: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitsPerComponent: Int = 8, bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent, bytesPerRow: 0,
                            space: space, bitmapInfo: bitmapInfo)!
        let components = space.numberOfComponents
        func fill(_ rgb: (CGFloat, CGFloat, CGFloat), _ rect: CGRect) {
            switch components {
            case 1: ctx.setFillColor(CGColor(gray: (rgb.0 + rgb.1 + rgb.2) / 3, alpha: 1))
            case 4: ctx.setFillColor(CGColor(genericCMYKCyan: 1 - rgb.0, magenta: 1 - rgb.1, yellow: 1 - rgb.2, black: 0, alpha: 1))
            default: ctx.setFillColor(CGColor(colorSpace: space, components: [rgb.0, rgb.1, rgb.2, 1])!)
            }
            ctx.fill(rect)
        }
        fill((0, 0, 1), CGRect(x: 0, y: 0, width: width, height: height))
        // CG origin is bottom-left: the top-left quadrant starts at half the height.
        fill((1, 0, 0), CGRect(x: 0, y: CGFloat(height) / 2, width: CGFloat(width) / 2, height: CGFloat(height) / 2))
        return ctx.makeImage()!
    }

    static func photos(in dir: URL) throws -> [Photo] {
        var photos: [Photo] = []
        func add(_ name: String, _ image: CGImage, _ type: UTType, orientation: Int = 1, upright: CGSize? = nil) throws {
            let url = dir.appendingPathComponent(name)
            let props: [CFString: Any] = orientation == 1 ? [:] : [kCGImagePropertyOrientation: orientation]
            try TestImages.write(image, to: url, type: type, properties: props)
            photos.append(Photo(url: url, uprightSize: upright ?? CGSize(width: image.width, height: image.height)))
        }
        try add("plain.png", quadrantImage(width: 64, height: 48), .png)
        try add("phone portrait.jpg", quadrantImage(width: 64, height: 48), .jpeg, orientation: 6, upright: CGSize(width: 48, height: 64))
        try add("upside down.heic", quadrantImage(width: 64, height: 48), .heic, orientation: 3)
        try add("rotated left.jpg", quadrantImage(width: 64, height: 48), .jpeg, orientation: 8, upright: CGSize(width: 48, height: 64))
        try add("print.jpg", quadrantImage(width: 64, height: 48, space: CGColorSpaceCreateDeviceCMYK(),
                                           bitmapInfo: CGImageAlphaInfo.none.rawValue), .jpeg)
        try add("gray.jpg", quadrantImage(width: 64, height: 48, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue), .jpeg)
        try add("deep.png", quadrantImage(width: 64, height: 48, bitsPerComponent: 16,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue), .png)
        try add("wide gamut.png", quadrantImage(width: 64, height: 48, space: CGColorSpace(name: CGColorSpace.displayP3)!), .png)
        try add("transparent.png", TestImages.cgImage(width: 64, height: 48, fill: (1, 0, 0, 0)), .png)
        try add("dot.png", quadrantImage(width: 1, height: 1), .png)
        try add("panorama.jpg", quadrantImage(width: 4000, height: 400), .jpeg)
        try add("Café 📷 photo.png", quadrantImage(width: 64, height: 48), .png)
        try add("UPPER.JPG", quadrantImage(width: 64, height: 48), .jpeg)
        // AVIF can't be written lossless (TestImages' quality 1.0), so encode it the app's way.
        let avif = dir.appendingPathComponent("modern.avif")
        try ImageEncoder.encode(quadrantImage(width: 64, height: 48), as: .avif).write(to: avif)
        photos.append(Photo(url: avif, uprightSize: CGSize(width: 64, height: 48)))
        try add("scan.tiff", quadrantImage(width: 64, height: 48), .tiff)
        try add("old.bmp", quadrantImage(width: 64, height: 48), .bmp)
        try add("still.gif", quadrantImage(width: 64, height: 48), .gif)
        for (name, data) in [("web.webp", webpLossy), ("saved from web.jpg", webpLossy)] {
            let url = dir.appendingPathComponent(name)
            try data.write(to: url)
            photos.append(Photo(url: url, uprightSize: CGSize(width: 1, height: 1)))
        }
        return photos
    }

    /// Files that look like photos but can't be decoded.
    static func brokenPhotos(in dir: URL) throws -> [URL] {
        let empty = dir.appendingPathComponent("empty.jpg")
        try Data().write(to: empty)
        let full = try TestImages.write(quadrantImage(width: 64, height: 48), to: dir.appendingPathComponent("full.jpg"), type: .jpeg)
        let bytes = try Data(contentsOf: full)
        let truncated = dir.appendingPathComponent("truncated.jpg")
        try bytes.prefix(40).write(to: truncated)
        try FileManager.default.removeItem(at: full)
        return [empty, truncated]
    }
}

/// Checks for the Output Contract (docs/plan-depth.md §1).
enum Contract {
    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    static func files(in dir: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: dir.path))
    }

    /// Pixel blended over white, as a viewer would show it.
    static func shownPixel(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    /// C3 + C4 for an image output: right type by content, pixels upright *without* relying on
    /// EXIF orientation, and the same picture as the upright source.
    static func assertUprightImage(_ output: URL, format: ImageFormat, matches source: URL, uprightSize: CGSize,
                                   context: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let raw: CGImage
        if format == .pdf {
            let document = try XCTUnwrap(CGPDFDocument(output as CFURL), "\(context): not a PDF", file: file, line: line)
            XCTAssertEqual(document.numberOfPages, 1, context, file: file, line: line)
            let box = try XCTUnwrap(document.page(at: 1)).getBoxRect(.mediaBox)
            let page = PhotoPDF.pageSize(for: uprightSize)
            XCTAssertEqual(box.width, page.width, accuracy: 0.5, "\(context): page size", file: file, line: line)
            XCTAssertEqual(box.height, page.height, accuracy: 0.5, "\(context): page size", file: file, line: line)
            return
        }
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil), "\(context): unreadable", file: file, line: line)
        XCTAssertEqual(CGImageSourceGetType(src) as String?, format.utType.identifier, "\(context): wrong type", file: file, line: line)
        raw = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil), file: file, line: line)
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        XCTAssertEqual(orientation, 1, "\(context): output relies on EXIF orientation", file: file, line: line)
        XCTAssertEqual(CGSize(width: raw.width, height: raw.height), uprightSize, "\(context): pixel size", file: file, line: line)

        let reference = try SourceImage.load(source).image
        guard raw.width == reference.width, raw.height == reference.height else { return }
        let samples = [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]
        for (fx, fy) in samples {
            let x = min(raw.width - 1, Int(Double(raw.width) * fx)), y = min(raw.height - 1, Int(Double(raw.height) * fy))
            let got = shownPixel(raw, x: x, y: y), want = shownPixel(reference, x: x, y: y)
            let diff = max(abs(got.r - want.r), abs(got.g - want.g), abs(got.b - want.b))
            XCTAssertLessThan(diff, 48, "\(context): color at (\(x),\(y)) \(got) vs \(want)", file: file, line: line)
        }
    }
}
