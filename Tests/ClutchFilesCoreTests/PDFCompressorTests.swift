import PDFKit
import XCTest
@testable import ClutchFilesCore

final class PDFCompressorTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A phone-scan-like PDF: each page is a big photo with a caption in real text.
    private func heavyPDF(_ name: String = "scan.pdf", pages: Int = 3) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: Corpus.letter)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        let photo = TestImages.noisyImage(width: 1700, height: 2200)
        for index in 1...pages {
            context.beginPDFPage(nil)
            context.draw(photo, in: box)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("Page \(index)" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: NSFont.systemFont(ofSize: 30)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    private func size(_ url: URL) throws -> Int { try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize) }

    func testStandardCompressionShrinksAndKeepsTextAndPages() throws {
        let pdf = try heavyPDF()
        let before = try Contract.sha256(pdf)
        let result = try PDFCompressor.compress(pdf, target: .standard)
        XCTAssertEqual(try Contract.sha256(pdf), before)
        XCTAssertEqual(result.url.lastPathComponent, "scan compressed.pdf")
        XCTAssertLessThan(result.compressedBytes, try size(pdf) / 2)
        XCTAssertEqual(result.compressedBytes, try size(result.url))
        XCTAssertFalse(result.pagesBecameImages)
        let document = try XCTUnwrap(PDFDocument(url: result.url))
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertTrue(document.page(at: 2)?.string?.contains("Page 3") == true)
    }

    func testTargetSizeIsMetEvenIfPagesBecomeImages() throws {
        let pdf = try heavyPDF()
        let target = 400_000
        let result = try PDFCompressor.compress(pdf, target: .maxBytes(target))
        XCTAssertLessThanOrEqual(try size(result.url), target)
        XCTAssertEqual(PDFDocument(url: result.url)?.pageCount, 3)
        if result.pagesBecameImages {
            XCTAssertTrue(result.note?.contains("text") == true, result.note ?? "")
        }
    }

    func testUnreachableTargetExplainsAndWritesNothing() throws {
        let pdf = try heavyPDF()
        let files = try Contract.files(in: dir)
        XCTAssertThrowsError(try PDFCompressor.compress(pdf, target: .maxBytes(2_000))) { error in
            guard case .cannotReach(2_000, _) = error as? CompressionFailure else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(try Contract.files(in: dir), files)
    }

    func testSmallTextPDFIsLeftAlone() throws {
        let pdf = dir.appendingPathComponent("letter.pdf")
        try Corpus.makePDF(pdf, sizes: [Corpus.letter], word: "Hello")
        XCTAssertThrowsError(try PDFCompressor.compress(pdf, target: .standard)) { error in
            XCTAssertEqual(error as? CompressionFailure, .alreadySmall)
        }
        XCTAssertThrowsError(try PDFCompressor.compress(pdf, target: .maxBytes(10_000_000))) { error in
            XCTAssertEqual(error as? CompressionFailure, .alreadyFits(limit: 10_000_000))
        }
    }

    func testLockedPDFSaysItIsLocked() throws {
        let locked = try Corpus.lockedPDF(in: dir)
        XCTAssertThrowsError(try PDFCompressor.compress(locked, target: .standard)) { error in
            XCTAssertEqual(error as? PDFEngineError, .locked)
        }
    }

    func testCompressIsTheFirstPDFTool() {
        XCTAssertEqual(PDFToolRouter.tools(for: [URL(fileURLWithPath: "/a.pdf")]).first, .compress)
    }
}

final class FitForEmailTests: XCTestCase {
    func testSeveralFilesTogetherFitTheEmailLimit() throws {
        let dir = try TestImages.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let photos = try (1...3).map { index in
            try TestImages.write(TestImages.noisyImage(width: 900, height: 900), to: dir.appendingPathComponent("photo \(index).png"))
        }
        let total = 600_000
        let report = ImageCompressor.compress(photos, fittingTotal: total)
        XCTAssertEqual(report.results.count, 3, report.summary)
        XCTAssertLessThanOrEqual(report.results.reduce(0) { $0 + $1.compressedBytes }, total)
    }
}
