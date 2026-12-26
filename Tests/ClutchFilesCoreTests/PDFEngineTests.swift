import AppKit
import PDFKit
import XCTest
@testable import ClutchFilesCore

final class PDFEngineTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// Builds a PDF whose pages say "Page 1", "Page 2"… (Letter size unless given).
    @discardableResult
    private func makePDF(_ name: String, pages: Int, size: CGSize = CGSize(width: 612, height: 792), rotation: Int = 0) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: size)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        for index in 1...pages {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(box)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("Page \(index)" as NSString).draw(at: CGPoint(x: 72, y: size.height - 120),
                                                withAttributes: [.font: NSFont.systemFont(ofSize: 36)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        if rotation != 0 {
            let document = try XCTUnwrap(PDFDocument(url: url))
            for i in 0..<document.pageCount { document.page(at: i)?.rotation = rotation }
            XCTAssertTrue(document.write(to: url))
        }
        return url
    }

    private func texts(_ url: URL) throws -> [String] {
        let document = try XCTUnwrap(PDFDocument(url: url))
        return (0..<document.pageCount).map { document.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    }

    // MARK: Render

    func test_singlePagePDFBecomesOneImageAt300DPI() throws {
        let pdf = try makePDF("one.pdf", pages: 1)
        let outputs = try PDFEngine.renderPages(pdf, as: .png)
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["one.png"])
        let image = try TestImages.load(outputs[0])
        XCTAssertEqual(image.width, 2550)  // 8.5in × 300
        XCTAssertEqual(image.height, 3300) // 11in × 300
    }

    func test_multiPagePDFBecomesFolderOfNumberedPages() throws {
        let pdf = try makePDF("report.pdf", pages: 3)
        var progress: [Double] = []
        let outputs = try PDFEngine.renderPages(pdf, as: .jpg, dpi: 72) { progress.append($0) }
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["Page 001.jpg", "Page 002.jpg", "Page 003.jpg"])
        XCTAssertEqual(outputs[0].deletingLastPathComponent().lastPathComponent, "report JPG Pages")
        XCTAssertEqual(progress.last ?? 0, 1, accuracy: 0.001)
    }

    func test_renderedPageIsWhiteNotTransparent() throws {
        let image = try TestImages.load(try PDFEngine.renderPages(try makePDF("w.pdf", pages: 1), as: .png, dpi: 36)[0])
        let p = TestImages.pixel(image, x: image.width - 2, y: image.height - 2)
        XCTAssertEqual(p.a, 255)
        XCTAssertGreaterThan(p.r, 250)
    }

    func test_rotatedPagesRenderUpright() throws {
        let pdf = try makePDF("turned.pdf", pages: 1, rotation: 90)
        let image = try TestImages.load(try PDFEngine.renderPages(pdf, as: .png, dpi: 72)[0])
        XCTAssertEqual(image.width, 792)
        XCTAssertEqual(image.height, 612)
    }

    func test_lockedPDFIsRejected() throws {
        let pdf = try makePDF("plain.pdf", pages: 1)
        let document = try XCTUnwrap(PDFDocument(url: pdf))
        let locked = dir.appendingPathComponent("locked.pdf")
        XCTAssertTrue(document.write(to: locked, withOptions: [.userPasswordOption: "secret", .ownerPasswordOption: "secret"]))
        XCTAssertThrowsError(try PDFEngine.renderPages(locked, as: .png)) { XCTAssertEqual($0 as? PDFEngineError, .locked) }
    }

    func test_notAPDFIsRejected() throws {
        let bogus = dir.appendingPathComponent("bogus.pdf")
        try Data("nope".utf8).write(to: bogus)
        XCTAssertThrowsError(try PDFEngine.pageCount(bogus)) { XCTAssertEqual($0 as? PDFEngineError, .unreadable) }
    }

    // MARK: Text

    func test_extractsTextAndMarkdown() throws {
        let pdf = try makePDF("notes.pdf", pages: 2)
        let txt = try String(contentsOf: try PDFEngine.extractText(pdf, as: .txt), encoding: .utf8)
        XCTAssertTrue(txt.contains("Page 1") && txt.contains("Page 2"))
        let mdURL = try PDFEngine.extractText(pdf, as: .markdown)
        XCTAssertEqual(mdURL.lastPathComponent, "notes.md")
        let md = try String(contentsOf: mdURL, encoding: .utf8)
        XCTAssertTrue(md.hasPrefix("# notes"))
        XCTAssertTrue(md.contains("## Page 2"))
    }

    // MARK: Word / HTML

    func test_pdfToDOCXKeepsTextOfEveryPage() throws {
        let output = try PDFEngine.exportDocument(try makePDF("report.pdf", pages: 3), as: .docx)
        XCTAssertEqual(output.lastPathComponent, "report.docx")
        let text = try NSAttributedString(url: output, options: [:], documentAttributes: nil).string
        XCTAssertTrue(text.contains("Page 1") && text.contains("Page 3"))
    }

    func test_pdfToHTMLKeepsText() throws {
        let html = try String(contentsOf: try PDFEngine.exportDocument(try makePDF("report.pdf", pages: 2), as: .html), encoding: .utf8)
        XCTAssertTrue(html.lowercased().contains("<html"))
        XCTAssertTrue(html.contains("Page 2"))
    }

    // MARK: Merge

    func test_mergeKeepsGivenOrder() throws {
        let a = try makePDF("a.pdf", pages: 2), b = try makePDF("b.pdf", pages: 1)
        let merged = try PDFEngine.merge([b, a])
        XCTAssertEqual(merged.lastPathComponent, "Merged.pdf")
        XCTAssertEqual(try texts(merged), ["Page 1", "Page 1", "Page 2"])
    }

    func test_mergeDoesNotOverwrite() throws {
        let a = try makePDF("a.pdf", pages: 1)
        _ = try PDFEngine.merge([a, a])
        XCTAssertEqual(try PDFEngine.merge([a, a]).lastPathComponent, "Merged 2.pdf")
    }

    // MARK: Split

    func test_splitEveryPage() throws {
        let outputs = try PDFEngine.split(try makePDF("book.pdf", pages: 3), mode: .everyPage)
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["book p1.pdf", "book p2.pdf", "book p3.pdf"])
        XCTAssertEqual(outputs[0].deletingLastPathComponent().lastPathComponent, "book Split")
        XCTAssertEqual(try texts(outputs[2]), ["Page 3"])
    }

    func test_splitEveryNPages() throws {
        let outputs = try PDFEngine.split(try makePDF("book.pdf", pages: 5), mode: .everyNPages(2))
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["book p1-2.pdf", "book p3-4.pdf", "book p5.pdf"])
    }

    func test_splitCustomRanges() throws {
        let pdf = try makePDF("book.pdf", pages: 6)
        let outputs = try PDFEngine.split(pdf, mode: .ranges(try PageRanges.parse("1-2, 5", pageCount: 6)))
        XCTAssertEqual(outputs.count, 2)
        XCTAssertEqual(try texts(outputs[1]), ["Page 5"])
    }

    // MARK: Organize

    func test_organizeReordersRotatesDuplicatesAndDeletes() throws {
        let pdf = try makePDF("deck.pdf", pages: 3)
        let layout = [OrganizedPage(sourceIndex: 2, rotation: 90), OrganizedPage(sourceIndex: 0), OrganizedPage(sourceIndex: 0)]
        let output = try PDFEngine.organize(pdf, pages: layout)
        XCTAssertEqual(output.lastPathComponent, "deck organized.pdf")
        XCTAssertEqual(try texts(output), ["Page 3", "Page 1", "Page 1"])
        XCTAssertEqual(PDFDocument(url: output)?.page(at: 0)?.rotation, 90)
    }

    func test_organizeRejectsEmptyOrInvalidLayout() throws {
        let pdf = try makePDF("deck.pdf", pages: 2)
        XCTAssertThrowsError(try PDFEngine.organize(pdf, pages: []))
        XCTAssertThrowsError(try PDFEngine.organize(pdf, pages: [OrganizedPage(sourceIndex: 9)]))
    }

    func test_originalIsNeverModified() throws {
        let pdf = try makePDF("keep.pdf", pages: 3)
        let before = try Data(contentsOf: pdf)
        _ = try PDFEngine.organize(pdf, pages: [OrganizedPage(sourceIndex: 1)])
        _ = try PDFEngine.split(pdf, mode: .everyPage)
        XCTAssertEqual(try Data(contentsOf: pdf), before)
    }
}

final class PageRangesTests: XCTestCase {
    func test_parsesListsAndRanges() throws {
        XCTAssertEqual(try PageRanges.parse("1-3, 5 ,7-8", pageCount: 10), [1...3, 5...5, 7...8])
    }

    func test_openEndedRangeRunsToLastPage() throws {
        XCTAssertEqual(try PageRanges.parse("4-", pageCount: 6), [4...6])
    }

    func test_rejectsOutOfBoundsBackwardsAndGarbage() {
        XCTAssertThrowsError(try PageRanges.parse("0-2", pageCount: 5))
        XCTAssertThrowsError(try PageRanges.parse("3-9", pageCount: 5))
        XCTAssertThrowsError(try PageRanges.parse("4-2", pageCount: 5))
        XCTAssertThrowsError(try PageRanges.parse("abc", pageCount: 5))
        XCTAssertThrowsError(try PageRanges.parse("", pageCount: 5))
    }

    func test_chunking() {
        XCTAssertEqual(PageRanges.chunks(of: 2, pageCount: 5), [1...2, 3...4, 5...5])
        XCTAssertEqual(PageRanges.chunks(of: 10, pageCount: 3), [1...3])
    }

    func test_label() {
        XCTAssertEqual(PageRanges.label(3...3), "p3")
        XCTAssertEqual(PageRanges.label(1...4), "p1-4")
    }
}

final class PDFRoutingTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    func test_pdfConvertTargets() {
        XCTAssertEqual(PDFRouter.targets(for: [url("a.pdf")]), [.jpg, .png, .txt, .markdown, .docx, .html, .heic, .tiff])
        XCTAssertTrue(PDFRouter.targets(for: [url("a.pdf"), url("b.png")]).isEmpty)
    }

    func test_pdfTools() {
        XCTAssertEqual(PDFToolRouter.tools(for: [url("a.pdf")]), [.compress, .organize, .split])
        XCTAssertEqual(PDFToolRouter.tools(for: [url("a.pdf"), url("b.pdf")]), [.compress, .merge])
        XCTAssertTrue(PDFToolRouter.tools(for: [url("a.txt")]).isEmpty)
    }
}
