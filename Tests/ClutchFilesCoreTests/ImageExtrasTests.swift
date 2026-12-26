import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ClutchFilesCore

final class ImageExtrasTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    // MARK: OCR

    func test_readsTextInAPhotoInReadingOrder() throws {
        let image = try AnnotationRenderer.render([
            Annotation(shape: .text("INVOICE 2026", origin: CGPoint(x: 40, y: 40), fontSize: 64), color: .black, lineWidth: 1),
            Annotation(shape: .text("Total 49.99", origin: CGPoint(x: 40, y: 200), fontSize: 64), color: .black, lineWidth: 1),
        ], on: TestImages.cgImage(width: 900, height: 340, fill: (1, 1, 1, 1)))
        let source = try TestImages.write(image, to: dir.appendingPathComponent("scan.png"))
        let output = try TextRecognizer.extractText(from: source)
        XCTAssertEqual(output.lastPathComponent, "scan.txt")
        let text = try String(contentsOf: output, encoding: .utf8)
        let invoice = try XCTUnwrap(text.range(of: "INVOICE"))
        let total = try XCTUnwrap(text.range(of: "49.99"))
        XCTAssertLessThan(invoice.lowerBound, total.lowerBound, "top line comes first")
    }

    func test_photoWithoutTextReportsIt() throws {
        let source = try TestImages.write(TestImages.cgImage(width: 200, height: 200), to: dir.appendingPathComponent("blank.png"))
        XCTAssertThrowsError(try TextRecognizer.extractText(from: source)) { XCTAssertEqual($0 as? TextRecognizer.Failure, .noTextFound) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("blank.txt").path))
    }

    // MARK: SVG

    private func makeSVG() throws -> URL {
        let url = dir.appendingPathComponent("logo.svg")
        try """
        <svg xmlns="http://www.w3.org/2000/svg" width="120" height="80" viewBox="0 0 120 80">
          <rect width="120" height="80" fill="#ff0000"/><circle cx="60" cy="40" r="20" fill="#0000ff"/>
        </svg>
        """.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func test_svgRoutesToImageTargets() {
        XCTAssertEqual(SVGRenderer.targets(for: [URL(fileURLWithPath: "/a/logo.svg")]), [.png, .jpg, .pdf, .heic])
        XCTAssertTrue(SVGRenderer.targets(for: [URL(fileURLWithPath: "/a/logo.svg"), URL(fileURLWithPath: "/a/b.png")]).isEmpty)
    }

    func test_svgRendersCrispAtHighResolution() throws {
        let output = try SVGRenderer.convert(try makeSVG(), to: .png)
        XCTAssertEqual(output.lastPathComponent, "logo.png")
        let image = try TestImages.load(output)
        XCTAssertGreaterThanOrEqual(CGFloat(max(image.width, image.height)), SVGRenderer.minimumLongestSide)
        XCTAssertEqual(Double(image.width) / Double(image.height), 1.5, accuracy: 0.01)
        let center = TestImages.pixel(image, x: image.width / 2, y: image.height / 2)
        XCTAssertGreaterThan(center.b, 200, "blue circle in the middle")
        XCTAssertGreaterThan(TestImages.pixel(image, x: 3, y: 3).r, 200, "red background")
    }

    func test_svgToPDFKeepsAspect() throws {
        let page = try XCTUnwrap(CGPDFDocument(try SVGRenderer.convert(try makeSVG(), to: .pdf) as CFURL)?.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        XCTAssertEqual(box.width / box.height, 1.5, accuracy: 0.01)
    }

    func test_invalidSVGIsRejected() throws {
        let url = dir.appendingPathComponent("bad.svg")
        try "not svg".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try SVGRenderer.convert(url, to: .png))
    }

    // MARK: Animated GIF

    private func makeGIF(frames: Int) throws -> URL {
        let url = dir.appendingPathComponent("anim.gif")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil))
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<frames {
            let shade = CGFloat(i) / CGFloat(max(frames - 1, 1))
            CGImageDestinationAddImage(dest, TestImages.cgImage(width: 64, height: 48, fill: (shade, 0.2, 1 - shade, 1)),
                                       [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func test_detectsAnimatedGIF() throws {
        XCTAssertTrue(AnimatedGIF.isAnimated(try makeGIF(frames: 6)))
        try FileManager.default.removeItem(at: dir.appendingPathComponent("anim.gif"))
        XCTAssertFalse(AnimatedGIF.isAnimated(try makeGIF(frames: 1)))
        XCTAssertFalse(AnimatedGIF.isAnimated(URL(fileURLWithPath: "/nope.gif")))
    }

    func test_animatedGIFBecomesMP4AndWebM() throws {
        guard FFmpegLocator.ffmpeg != nil else { throw XCTSkip("ffmpeg not available") }
        let gif = try makeGIF(frames: 10)
        let mp4 = try AnimatedGIF.convert(gif, to: .mp4)
        XCTAssertEqual(mp4.lastPathComponent, "anim.mp4")
        let info = try MediaProbe.info(for: mp4)
        XCTAssertTrue(info.hasVideo)
        XCTAssertEqual(info.width, 64)
        XCTAssertEqual(info.duration, 1, accuracy: 0.25)
        XCTAssertTrue(try MediaProbe.info(for: try AnimatedGIF.convert(gif, to: .webm)).hasVideo)
    }

    func test_oddSizedGIFIsPaddedForH264() throws {
        guard FFmpegLocator.ffmpeg != nil else { throw XCTSkip("ffmpeg not available") }
        let url = dir.appendingPathComponent("odd.gif")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 2, nil))
        for _ in 0..<2 { CGImageDestinationAddImage(dest, TestImages.cgImage(width: 63, height: 47), nil) }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        XCTAssertTrue(try MediaProbe.info(for: try AnimatedGIF.convert(url, to: .mp4)).hasVideo)
    }
}
