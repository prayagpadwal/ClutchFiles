import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import ClutchFilesCore

final class ImageConverterEdgeCaseTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeImage(named name: String, type: UTType = .png, width: Int = 8, height: Int = 6,
                           orientation: Int? = nil) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        let props: [CFString: Any] = orientation.map { [kCGImagePropertyOrientation: $0] } ?? [:]
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func info(_ url: URL) throws -> (type: String, width: Int, height: Int, props: [CFString: Any]) {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        return (CGImageSourceGetType(src) as String? ?? "",
                props[kCGImagePropertyPixelWidth] as? Int ?? 0,
                props[kCGImagePropertyPixelHeight] as? Int ?? 0,
                props)
    }

    func test_pngConvertsToEveryOtherFormatWithCorrectTypeAndSize() throws {
        let source = try makeImage(named: "all.png")
        for format in ImageFormat.writable where format != .png && format != .pdf {
            let output = try ImageConverter.convert(source, to: format)
            let result = try info(output)
            XCTAssertEqual(result.type, format.utType.identifier, "\(format)")
            XCTAssertEqual(result.width, 8, "\(format)")
            XCTAssertEqual(result.height, 6, "\(format)")
            XCTAssertEqual(output.pathExtension, format.fileExtension)
        }
    }

    func test_everyFormatCanBeReadBackAsSource() throws {
        let png = try makeImage(named: "seed.png")
        for format in ImageFormat.writable where format != .png && format.isReadable {
            let intermediate = try ImageConverter.convert(png, to: format)
            let back = try ImageConverter.convert(intermediate, to: .png)
            XCTAssertEqual(try info(back).type, UTType.png.identifier, "round trip via \(format)")
        }
    }

    func test_pngConvertsToSinglePagePDFMatchingImageSize() throws {
        let source = try makeImage(named: "page.png", width: 80, height: 60)
        let output = try ImageConverter.convert(source, to: .pdf)
        let document = try XCTUnwrap(CGPDFDocument(output as CFURL))
        XCTAssertEqual(document.numberOfPages, 1)
        XCTAssertEqual(document.page(at: 1)?.getBoxRect(.mediaBox).size, CGSize(width: 80, height: 60))
    }

    func test_pdfOutputBakesInRotation() throws {
        let source = try makeImage(named: "turned.jpg", type: .jpeg, width: 80, height: 60, orientation: 6)
        let output = try ImageConverter.convert(source, to: .pdf)
        let page = try XCTUnwrap(CGPDFDocument(output as CFURL)?.page(at: 1))
        XCTAssertEqual(page.getBoxRect(.mediaBox).size, CGSize(width: 60, height: 80))
    }

    func test_handlesSpacesUnicodeAndUppercaseExtensions() throws {
        let source = try makeImage(named: "Ferien Foto ☀️ é.PNG")
        let output = try ImageConverter.convert(source, to: .jpg)
        XCTAssertEqual(output.lastPathComponent, "Ferien Foto ☀️ é.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }

    func test_neverOverwritesExistingFiles() throws {
        let source = try makeImage(named: "keep.png")
        let first = try ImageConverter.convert(source, to: .jpg)
        let firstData = try Data(contentsOf: first)
        let second = try ImageConverter.convert(source, to: .jpg)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: first), firstData)
    }

    func test_originalFileIsLeftUntouched() throws {
        let source = try makeImage(named: "orig.png")
        let before = try Data(contentsOf: source)
        try ImageConverter.convert(source, to: .heic)
        XCTAssertEqual(try Data(contentsOf: source), before)
    }

    func test_bakesExifOrientationIntoPixels() throws {
        let source = try makeImage(named: "rotated.jpg", type: .jpeg, orientation: 6)
        let output = try info(ImageConverter.convert(source, to: .png))
        XCTAssertEqual(output.props[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertEqual(output.width, 6)
        XCTAssertEqual(output.height, 8)
    }

    func test_largeImageConverts() throws {
        let source = try makeImage(named: "big.png", width: 6000, height: 4000)
        let output = try ImageConverter.convert(source, to: .jpg)
        XCTAssertEqual(try info(output).width, 6000)
    }

    func test_onePixelImageConverts() throws {
        let source = try makeImage(named: "dot.png", width: 1, height: 1)
        XCTAssertNoThrow(try ImageConverter.convert(source, to: .bmp))
    }

    func test_throwsAndLeavesNoPartialFileWhenFolderIsReadOnly() throws {
        let source = try makeImage(named: "locked.png")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        XCTAssertThrowsError(try ImageConverter.convert(source, to: .jpg))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("locked.jpg").path))
    }

    func test_throwsForMissingFile() {
        XCTAssertThrowsError(try ImageConverter.convert(dir.appendingPathComponent("ghost.png"), to: .jpg)) {
            XCTAssertEqual($0 as? ImageConverter.ConversionError, .unreadableSource)
        }
    }

    func test_throwsForEmptyFile() {
        let empty = dir.appendingPathComponent("empty.png")
        FileManager.default.createFile(atPath: empty.path, contents: Data())
        XCTAssertThrowsError(try ImageConverter.convert(empty, to: .jpg))
    }

    func test_jpgMislabeledAsPngStillConverts() throws {
        let real = try makeImage(named: "real.jpg", type: .jpeg)
        let mislabeled = dir.appendingPathComponent("liar.png")
        try FileManager.default.moveItem(at: real, to: mislabeled)
        let output = try ImageConverter.convert(mislabeled, to: .tiff)
        XCTAssertEqual(try info(output).type, UTType.tiff.identifier)
    }
}
