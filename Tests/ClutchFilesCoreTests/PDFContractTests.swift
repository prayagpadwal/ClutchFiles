import AppKit
import PDFKit
import XCTest
@testable import ClutchFilesCore

extension Corpus {
    struct PDF {
        let url: URL
        /// Upright page sizes in points, after each page's rotation.
        let pageSizes: [CGSize]
        /// Words a reader must get back from TXT/MD/DOCX/HTML.
        let words: [String]
    }

    static let letter = CGSize(width: 612, height: 792)

    /// Each page draws "<word> <page number>" in 36 pt, either as real text or as a picture of text (a scan).
    static func makePDF(_ url: URL, sizes: [CGSize], word: String, scanned: Bool = false, rotation: Int = 0) throws {
        var first = CGRect(origin: .zero, size: sizes[0])
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &first, nil))
        for (index, size) in sizes.enumerated() {
            var box = CGRect(origin: .zero, size: size)
            let info = [kCGPDFContextMediaBox as String: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary
            context.beginPDFPage(info)
            let text = "\(word) \(index + 1)"
            if scanned {
                context.draw(textPicture(text, size: size), in: box)
            } else {
                drawText(text, in: context, size: size)
            }
            context.endPDFPage()
        }
        context.closePDF()
        guard rotation != 0 else { return }
        let document = try XCTUnwrap(PDFDocument(url: url))
        for i in 0..<document.pageCount { document.page(at: i)?.rotation = rotation }
        XCTAssertTrue(document.write(to: url))
    }

    private static func drawText(_ text: String, in context: CGContext, size: CGSize) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        (text as NSString).draw(at: CGPoint(x: 72, y: size.height - 120), withAttributes: [.font: NSFont.systemFont(ofSize: 36)])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// A 150-dpi bitmap of the page, like a phone scan: no selectable text.
    private static func textPicture(_ text: String, size: CGSize) -> CGImage {
        let scale: CGFloat = 150 / 72
        let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        drawText(text, in: ctx, size: size)
        return ctx.makeImage()!
    }

    static func pdfs(in dir: URL) throws -> [PDF] {
        let a4 = CGSize(width: 595, height: 842), landscape = CGSize(width: 792, height: 612)
        let specs: [(String, [CGSize], String, Bool, Int)] = [
            ("report.pdf", [letter, letter, letter], "Invoice", false, 0),
            ("phone scan.pdf", [letter, letter], "Receipt", true, 0),
            ("sideways.pdf", [letter], "Landscape", false, 90),
            ("mixed sizes.pdf", [a4, landscape], "Mixed", false, 0),
            ("Résumé 2026 ✓.pdf", [letter], "Resume", false, 0),
        ]
        return try specs.map { name, sizes, word, scanned, rotation in
            let url = dir.appendingPathComponent(name)
            try makePDF(url, sizes: sizes, word: word, scanned: scanned, rotation: rotation)
            let upright = sizes.map { rotation % 180 == 0 ? $0 : CGSize(width: $0.height, height: $0.width) }
            return PDF(url: url, pageSizes: upright, words: [word])
        }
    }

    static func lockedPDF(in dir: URL) throws -> URL {
        let plain = dir.appendingPathComponent("plain.pdf")
        try makePDF(plain, sizes: [letter], word: "Secret")
        let locked = dir.appendingPathComponent("locked.pdf")
        let document = try XCTUnwrap(PDFDocument(url: plain))
        XCTAssertTrue(document.write(to: locked, withOptions: [.userPasswordOption: "pw", .ownerPasswordOption: "owner"]))
        try FileManager.default.removeItem(at: plain)
        return locked
    }
}

/// Every PDF slice on the Shift wheel × every PDF shape (Output Contract).
final class PDFContractTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testEveryPDFConversionKeepsTheContract() throws {
        for pdf in try Corpus.pdfs(in: dir) {
            for choice in ConversionCatalog.choices(for: [pdf.url]) {
                guard case .pdf(let output) = choice else { return XCTFail("unexpected \(choice)") }
                let context = "\(pdf.url.lastPathComponent) → \(output.label)"
                let before = try Contract.sha256(pdf.url)
                let result = try ConversionExecutor.run(choice, on: pdf.url)
                XCTAssertEqual(try Contract.sha256(pdf.url), before, "\(context): original changed")
                try checkOutput(result, of: pdf, as: output, context: context)
            }
        }
    }

    private func checkOutput(_ result: URL, of pdf: Corpus.PDF, as output: PDFOutput, context: String) throws {
        switch output {
        case .jpg, .png, .heic, .tiff:
            let format: ImageFormat = [.jpg: .jpg, .png: .png, .heic: .heic, .tiff: .tiff][output]!
            let pages = pdf.pageSizes.count == 1 ? [result]
                : try FileManager.default.contentsOfDirectory(at: result, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
            XCTAssertEqual(pages.count, pdf.pageSizes.count, "\(context): page count")
            for (page, size) in zip(pages, pdf.pageSizes) {
                let expected = CGSize(width: (size.width * 300 / 72).rounded(), height: (size.height * 300 / 72).rounded())
                try Contract.assertUprightImage(page, format: format, matches: page, uprightSize: expected, context: context)
            }
        case .txt, .markdown:
            let text = try String(contentsOf: result, encoding: .utf8)
            for word in pdf.words { XCTAssertTrue(text.contains(word), "\(context): missing \(word) in \(text.prefix(80))") }
        case .docx, .html:
            let type: NSAttributedString.DocumentType = output == .docx ? .officeOpenXML : .html
            let text = try NSAttributedString(url: result, options: [.documentType: type], documentAttributes: nil).string
            for word in pdf.words { XCTAssertTrue(text.contains(word), "\(context): missing \(word)") }
        }
    }

    func testLockedPDFExplainsItselfAndWritesNothing() throws {
        let locked = try Corpus.lockedPDF(in: dir)
        for choice in ConversionCatalog.choices(for: [locked]) {
            let before = try Contract.files(in: dir)
            XCTAssertThrowsError(try ConversionExecutor.run(choice, on: locked)) { error in
                XCTAssertTrue(error.localizedDescription.contains("password"), error.localizedDescription)
            }
            XCTAssertEqual(try Contract.files(in: dir), before, "\(choice.label) left files behind")
        }
    }

    func testFailedRenderLeavesNoHalfFilledPagesFolder() throws {
        let pdf = dir.appendingPathComponent("long.pdf")
        try Corpus.makePDF(pdf, sizes: Array(repeating: Corpus.letter, count: 3), word: "Page")
        let before = try Contract.files(in: dir)
        let folder = dir.appendingPathComponent("long PNG Pages")
        // After page 1, something else takes page 2's name, so writing page 2 fails.
        XCTAssertThrowsError(try PDFEngine.renderPages(pdf, as: .png, dpi: 30) { fraction in
            if fraction < 0.5 { try? Data().write(to: folder.appendingPathComponent("Page 002.png")) }
        })
        XCTAssertEqual(try Contract.files(in: dir), before)
    }

    func testPageToolsKeepEveryPage() throws {
        let pdfs = try Corpus.pdfs(in: dir)
        let merged = try PDFEngine.merge(pdfs.map(\.url))
        XCTAssertEqual(try PDFEngine.pageCount(merged), pdfs.reduce(0) { $0 + $1.pageSizes.count })

        let report = try XCTUnwrap(pdfs.first)
        let parts = try PDFEngine.split(report.url, mode: .everyPage)
        XCTAssertEqual(parts.count, report.pageSizes.count)
        for part in parts { XCTAssertEqual(try PDFEngine.pageCount(part), 1) }

        let reversed = (0..<report.pageSizes.count).reversed().map { OrganizedPage(sourceIndex: $0, rotation: 0) }
        let organized = try PDFEngine.organize(report.url, pages: reversed)
        let first = try XCTUnwrap(PDFDocument(url: organized)?.page(at: 0)?.string)
        XCTAssertTrue(first.contains("Invoice 3"), first)
    }
}
