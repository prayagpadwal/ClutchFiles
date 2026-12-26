import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// Shared fixtures: build images on disk and read pixels back.
enum TestImages {
    static func makeDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Solid-color image, optionally with a differently colored rectangle (top-left pixel coordinates).
    static func cgImage(width: Int, height: Int, fill: (CGFloat, CGFloat, CGFloat, CGFloat) = (1, 0, 0, 1),
                        patch: (rect: CGRect, color: (CGFloat, CGFloat, CGFloat))? = nil) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: fill.0, green: fill.1, blue: fill.2, alpha: fill.3))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let patch {
            ctx.setFillColor(CGColor(red: patch.color.0, green: patch.color.1, blue: patch.color.2, alpha: 1))
            let flipped = CGRect(x: patch.rect.minX, y: CGFloat(height) - patch.rect.maxY,
                                 width: patch.rect.width, height: patch.rect.height)
            ctx.fill(flipped)
        }
        return ctx.makeImage()!
    }

    /// Noisy image: compresses poorly, so size targets are meaningful.
    static func noisyImage(width: Int, height: Int) -> CGImage {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = UInt8.random(in: 0...255, using: &generator)
            bytes[i + 1] = UInt8.random(in: 0...255, using: &generator)
            bytes[i + 2] = UInt8.random(in: 0...255, using: &generator)
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    @discardableResult
    static func write(_ image: CGImage, to url: URL, type: UTType = .png, properties: [CFString: Any] = [:]) throws -> URL {
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = 1.0
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    static func load(_ url: URL) throws -> CGImage {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    static func properties(_ url: URL) throws -> [CFString: Any] {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
    }

    /// RGBA of one pixel, top-left origin.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]), Int(data[3]))
    }

    static func brightness(_ image: CGImage, x: Int, y: Int) -> Int {
        let p = pixel(image, x: x, y: y)
        return (p.r + p.g + p.b) / 3
    }
}
