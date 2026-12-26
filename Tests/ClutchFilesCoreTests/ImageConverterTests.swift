import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import ClutchFilesCore

final class ImageConverterTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Writes a 4x4 fully transparent PNG.
    private func makeTransparentPNG(named name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: 4, height: 4))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func test_convertsPngToJpgNextToOriginal() throws {
        let source = try makeTransparentPNG(named: "tree.png")

        let output = try ImageConverter.convert(source, to: .jpg)

        XCTAssertEqual(output.path, dir.appendingPathComponent("tree.jpg").path)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.jpeg.identifier)
    }

    func test_flattensTransparencyOntoWhiteForJpg() throws {
        let source = try makeTransparentPNG(named: "clear.png")

        let output = try ImageConverter.convert(source, to: .jpg)

        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(output as CFURL, nil)!, 0, nil))
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertGreaterThan(pixel[0], 240)
        XCTAssertGreaterThan(pixel[1], 240)
        XCTAssertGreaterThan(pixel[2], 240)
    }

    func test_throwsForUnreadableSource() {
        let bogus = dir.appendingPathComponent("broken.png")
        FileManager.default.createFile(atPath: bogus.path, contents: Data("nope".utf8))
        XCTAssertThrowsError(try ImageConverter.convert(bogus, to: .jpg)) { error in
            XCTAssertEqual(error as? ImageConverter.ConversionError, .unreadableSource)
        }
    }
}
