import AppKit
import PDFKit
import XCTest
@testable import ClutchFilesCore

final class DocumentEngineTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private let markdown = """
    # Trip Plan

    Some **bold** and *italic* text with a [link](https://example.com).

    ## Packing

    - Passport
    - Charger
      - USB-C cable

    1. Book flight
    2. Book hotel

    > Travel light.

    ```swift
    let answer = 42
    ```

    ---

    Done.
    """

    // MARK: Kinds and routing

    func test_detectsDocumentKinds() {
        XCTAssertEqual(DocumentKind(url: URL(fileURLWithPath: "/a/notes.MD")), .markdown)
        XCTAssertEqual(DocumentKind(url: URL(fileURLWithPath: "/a/App.swift")), .code(language: "swift"))
        XCTAssertEqual(DocumentKind(url: URL(fileURLWithPath: "/a/readme.txt")), .plainText)
        XCTAssertEqual(DocumentKind(url: URL(fileURLWithPath: "/a/report.docx")), .rich)
        XCTAssertEqual(DocumentKind(url: URL(fileURLWithPath: "/a/page.html")), .rich)
        XCTAssertNil(DocumentKind(url: URL(fileURLWithPath: "/a/photo.png")))
    }

    func test_outputsPerKindAreOrderedAndExcludeSelf() {
        XCTAssertEqual(DocumentRouter.targets(for: [URL(fileURLWithPath: "/a/n.md")]), [.pdf, .png, .jpg, .docx, .html, .txt, .rtf])
        XCTAssertEqual(DocumentRouter.targets(for: [URL(fileURLWithPath: "/a/a.swift")]), [.pdf, .png, .jpg, .docx, .html, .markdown, .rtf])
        XCTAssertFalse(DocumentRouter.targets(for: [URL(fileURLWithPath: "/a/r.docx")]).contains(.docx))
        XCTAssertTrue(DocumentRouter.targets(for: [URL(fileURLWithPath: "/a/r.docx")]).contains(.markdown))
        XCTAssertTrue(DocumentRouter.targets(for: [URL(fileURLWithPath: "/a/n.md"), URL(fileURLWithPath: "/a/p.png")]).isEmpty)
    }

    // MARK: Markdown parsing

    func test_markdownParsesIntoBlocks() throws {
        let blocks = DocumentModel.parseMarkdown(markdown)
        XCTAssertEqual(blocks.first, .heading(level: 1, [.init("Trip Plan")]))
        XCTAssertTrue(blocks.contains(.heading(level: 2, [.init("Packing")])))
        XCTAssertTrue(blocks.contains { if case .listItem(ordered: false, number: _, depth: 1, let runs) = $0 { return runs.plainText == "USB-C cable" } else { return false } })
        XCTAssertTrue(blocks.contains { if case .listItem(ordered: true, number: 2, depth: 0, _) = $0 { return true } else { return false } })
        XCTAssertTrue(blocks.contains(.codeBlock(language: "swift", "let answer = 42")))
        XCTAssertTrue(blocks.contains(.rule))
        XCTAssertTrue(blocks.contains { if case .quote(let runs) = $0 { return runs.plainText == "Travel light." } else { return false } })
        let paragraph = try XCTUnwrap(blocks.first { if case .paragraph = $0 { return true } else { return false } })
        guard case .paragraph(let runs) = paragraph else { return XCTFail() }
        XCTAssertTrue(runs.contains { $0.text == "bold" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "italic" && $0.italic })
        XCTAssertTrue(runs.contains { $0.text == "link" && $0.link == URL(string: "https://example.com") })
    }

    // MARK: Outputs

    func test_markdownToPDFHasStyledText() throws {
        let output = try DocumentEngine.convert(try write("plan.md", markdown), to: .pdf)
        XCTAssertEqual(output.lastPathComponent, "plan.pdf")
        let document = try XCTUnwrap(PDFDocument(url: output))
        let text = document.string ?? ""
        XCTAssertTrue(text.contains("Trip Plan"))
        XCTAssertTrue(text.contains("let answer = 42"))
        XCTAssertFalse(text.contains("**"), "markup must not leak into the rendered PDF")
    }

    func test_longDocumentPaginates() throws {
        let long = (1...400).map { "Line number \($0) of a long document." }.joined(separator: "\n\n")
        let document = try XCTUnwrap(PDFDocument(url: try DocumentEngine.convert(try write("long.md", long), to: .pdf)))
        XCTAssertGreaterThan(document.pageCount, 5)
    }

    func test_shortDocumentToPNGIsOneImageTrimmedToContent() throws {
        let outputs = try DocumentEngine.convertToImages(try write("snippet.swift", "let x = 1\nprint(x)"), as: .png)
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["snippet.png"])
        let image = try TestImages.load(outputs[0])
        XCTAssertLessThan(image.height, image.width, "a 2-line snippet should not be a full blank page")
    }

    func test_longDocumentToJPGBecomesNumberedPages() throws {
        let long = (1...300).map { "Paragraph \($0)." }.joined(separator: "\n\n")
        let outputs = try DocumentEngine.convertToImages(try write("book.md", long), as: .jpg)
        XCTAssertGreaterThan(outputs.count, 1)
        XCTAssertEqual(outputs[0].lastPathComponent, "Page 001.jpg")
        XCTAssertEqual(outputs[0].deletingLastPathComponent().lastPathComponent, "book JPG Pages")
    }

    func test_markdownToDOCXRoundTripsText() throws {
        let output = try DocumentEngine.convert(try write("plan.md", markdown), to: .docx)
        let read = try NSAttributedString(url: output, options: [:], documentAttributes: nil)
        XCTAssertTrue(read.string.contains("Trip Plan"))
        XCTAssertTrue(read.string.contains("Passport"))
        XCTAssertFalse(read.string.contains("#"))
    }

    func test_markdownToHTMLIsCleanSemanticHTML() throws {
        let html = try String(contentsOf: try DocumentEngine.convert(try write("plan.md", markdown), to: .html), encoding: .utf8)
        XCTAssertTrue(html.contains("<h1>Trip Plan</h1>"))
        XCTAssertTrue(html.contains("<strong>bold</strong>"))
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">link</a>"))
        XCTAssertTrue(html.contains("<ol>"))
        XCTAssertTrue(html.contains("<code class=\"language-swift\">"))
        XCTAssertTrue(html.contains("<title>plan</title>"))
    }

    func test_htmlEscapesUserText() throws {
        let html = try String(contentsOf: try DocumentEngine.convert(try write("x.md", "a <script>alert(1)</script> & b"), to: .html), encoding: .utf8)
        XCTAssertFalse(html.contains("<script>"))
        XCTAssertTrue(html.contains("&lt;script&gt;"))
    }

    func test_markdownToTXTDropsMarkupKeepsStructure() throws {
        let text = try String(contentsOf: try DocumentEngine.convert(try write("plan.md", markdown), to: .txt), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("Trip Plan"))
        XCTAssertTrue(text.contains("• Passport"))
        XCTAssertTrue(text.contains("2. Book hotel"))
        XCTAssertFalse(text.contains("**"))
    }

    func test_codeToMarkdownIsFenced() throws {
        let md = try String(contentsOf: try DocumentEngine.convert(try write("App.swift", "let a = 1"), to: .markdown), encoding: .utf8)
        XCTAssertEqual(md, "```swift\nlet a = 1\n```\n")
    }

    func test_richTextToMarkdownRecoversHeadingsBoldAndLists() throws {
        let docx = try DocumentEngine.convert(try write("plan.md", markdown), to: .docx)
        let md = try String(contentsOf: try DocumentEngine.convert(docx, to: .markdown), encoding: .utf8)
        XCTAssertTrue(md.contains("# Trip Plan"))
        XCTAssertTrue(md.contains("**bold**"))
        XCTAssertTrue(md.contains("- Passport") || md.contains("* Passport"))
    }

    func test_rtfAndHTMLInputsConvert() throws {
        let rtf = try DocumentEngine.convert(try write("note.md", "Hello **world**"), to: .rtf)
        XCTAssertEqual(rtf.pathExtension, "rtf")
        XCTAssertTrue(try String(contentsOf: try DocumentEngine.convert(rtf, to: .txt), encoding: .utf8).contains("Hello world"))
        let html = try write("page.html", "<h1>Title</h1><p>Body <b>bold</b></p>")
        XCTAssertTrue(try PDFDocument(url: try DocumentEngine.convert(html, to: .pdf))?.string?.contains("Title") == true)
    }

    func test_emptyFileIsReportedNotConvertedToABlankPDF() throws {
        XCTAssertThrowsError(try DocumentEngine.convert(try write("empty.txt", ""), to: .pdf)) { error in
            XCTAssertEqual(error as? DocumentError, .empty)
        }
    }

    func test_binaryGarbageWithTextExtensionIsRejected() throws {
        let url = dir.appendingPathComponent("weird.txt")
        try Data([0xFF, 0xFE, 0x00, 0xD8, 0x00, 0xDC, 0xFF]).write(to: url)
        XCTAssertThrowsError(try DocumentEngine.convert(url, to: .pdf))
    }

    func test_hugeTextFileIsRefused() throws {
        let url = dir.appendingPathComponent("huge.txt")
        try Data(repeating: 0x61, count: DocumentEngine.maxInputBytes + 1).write(to: url)
        XCTAssertThrowsError(try DocumentEngine.convert(url, to: .pdf)) { XCTAssertEqual($0 as? DocumentError, .tooLarge) }
    }

    func test_neverOverwrites() throws {
        let source = try write("a.md", "# A")
        _ = try DocumentEngine.convert(source, to: .pdf)
        XCTAssertEqual(try DocumentEngine.convert(source, to: .pdf).lastPathComponent, "a 2.pdf")
    }
}
