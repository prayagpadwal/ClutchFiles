import AppKit
import PDFKit
import XCTest
@testable import ClutchFilesCore

/// Text, Markdown, code, rich documents and tables × every Shift slice (Output Contract).
final class DocumentContractTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// Every file says "Hello café" somehow; the accent catches encoding mistakes.
    private func documents() throws -> [URL] {
        func write(_ name: String, _ data: Data) throws -> URL {
            let url = dir.appendingPathComponent(name)
            try data.write(to: url)
            return url
        }
        let hello = "Hello café"
        let rich = NSAttributedString(string: hello, attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
        let range = NSRange(location: 0, length: rich.length)
        return [
            try write("notes.txt", Data(hello.utf8)),
            try write("windows notes.txt", Data([0xFF, 0xFE]) + hello.data(using: .utf16LittleEndian)!),
            try write("old notes.txt", hello.data(using: .windowsCP1252)!),
            try write("readme.md", Data("# Title\r\n\r\n\(hello) with **bold**\r\n".utf8)),
            try write("one line.txt", Data((hello + " " + String(repeating: "x", count: 20_000)).utf8)),
            try write("app.swift", Data("let greeting = \"\(hello)\"\n".utf8)),
            try write("letter.rtf", try rich.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])),
            try write("letter.docx", try rich.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])),
            try write("page.html", Data("<html><body><p>\(hello)</p></body></html>".utf8)),
        ]
    }

    /// The text a person would see in the output.
    private func visibleText(_ url: URL) throws -> String? {
        switch url.pathExtension {
        case "pdf": return PDFDocument(url: url)?.string
        case "docx": return try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil).string
        case "rtf": return try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        case "html": return try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.html,
                                                                         .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil).string
        case "txt", "md": return try String(contentsOf: url, encoding: .utf8)
        default: return nil // images: checked for type and size only
        }
    }

    func testEveryDocumentConversionKeepsTheText() throws {
        for url in try documents() {
            for choice in ConversionCatalog.choices(for: [url]) {
                let context = "\(url.lastPathComponent) → \(choice.label)"
                let before = try Contract.sha256(url)
                let output = try ConversionExecutor.run(choice, on: url)
                XCTAssertEqual(try Contract.sha256(url), before, "\(context): original changed")
                var isFolder: ObjCBool = false
                XCTAssertTrue(FileManager.default.fileExists(atPath: output.path, isDirectory: &isFolder), context)
                if isFolder.boolValue { continue } // multi-page images, covered by PDF contract
                if let text = try visibleText(output) {
                    XCTAssertTrue(text.contains("café"), "\(context): got \(text.prefix(60))")
                } else {
                    let format = try XCTUnwrap(ImageFormat(detecting: output), context)
                    let image = try TestImages.load(output)
                    XCTAssertEqual(format.fileExtension, output.pathExtension, context)
                    XCTAssertLessThan(image.width, 5000, "\(context): long line didn't wrap")
                }
            }
        }
    }

    func testEmptyFileSaysSoInsteadOfWritingABlankDocument() throws {
        let empty = dir.appendingPathComponent("empty.txt")
        try Data().write(to: empty)
        for choice in ConversionCatalog.choices(for: [empty]) {
            let before = try Contract.files(in: dir)
            XCTAssertThrowsError(try ConversionExecutor.run(choice, on: empty), choice.label) { error in
                XCTAssertTrue(error.localizedDescription.contains("empty"), error.localizedDescription)
            }
            XCTAssertEqual(try Contract.files(in: dir), before)
        }
    }

    func testTablesKeepEveryCellWhateverTheSeparator() throws {
        let cases: [(String, String)] = [
            ("excel europe.csv", "name;city\nAnna;Zürich\nBo;\"Oslo; Norway\"\n"),
            ("bom.csv", "\u{FEFF}name,city\nAnna,Zürich\nBo,\"Oslo, Norway\"\n"),
            ("ragged.csv", "name,city,extra\nAnna,Zürich\nBo,\"Oslo, Norway\",x,y\n"),
            ("multiline.csv", "name,city\n\"Anna\nMaria\",Zürich\nBo,\"Oslo, Norway\"\n"),
            ("tabs.tsv", "name\tcity\nAnna\tZürich\nBo\tOslo, Norway\n"),
        ]
        for (name, text) in cases {
            let url = dir.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            let markdown = try String(contentsOf: try TableEngine.convert(url, to: .markdown), encoding: .utf8)
            XCTAssertTrue(markdown.contains("| name"), "\(name): header lost:\n\(markdown)")
            XCTAssertFalse(markdown.contains("\u{FEFF}"), "\(name): byte-order mark leaked")
            XCTAssertTrue(markdown.contains("Zürich"), "\(name): cell lost:\n\(markdown)")
            XCTAssertTrue(markdown.contains("Oslo") && !markdown.contains("\"Oslo"), "\(name): quotes leaked:\n\(markdown)")
            XCTAssertFalse(markdown.contains("name;city"), "\(name): separator not detected")
        }
    }
}
