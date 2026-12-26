import AppKit
import CoreGraphics
import Foundation
import PDFKit

public enum PDFEngineError: Error, Equatable, LocalizedError {
    case unreadable
    case locked
    case emptyLayout
    case writeFailed
    case noText

    public var errorDescription: String? {
        switch self {
        case .unreadable: return "The file couldn't be opened as a PDF."
        case .locked: return "This PDF is password-protected."
        case .emptyLayout: return "There are no pages to save."
        case .writeFailed: return "Writing the PDF failed."
        case .noText: return "No readable text was found in this PDF."
        }
    }
}

/// Text outputs from a PDF.
public enum PDFTextFormat: Sendable {
    case txt, markdown
    var fileExtension: String { self == .txt ? "txt" : "md" }
}

/// What the Shift wheel offers for PDFs.
public enum PDFOutput: Equatable, Sendable {
    case jpg, png, heic, tiff, txt, markdown, docx, html

    public var label: String {
        switch self {
        case .jpg: return "JPG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        case .txt: return "TXT"
        case .markdown: return "MD"
        case .docx: return "DOCX"
        case .html: return "HTML"
        }
    }
}

public enum PDFRouter {
    public static func targets(for urls: [URL]) -> [PDFOutput] {
        guard !urls.isEmpty, urls.allSatisfy(PDFEngine.isPDF) else { return [] }
        return [.jpg, .png, .txt, .markdown, .docx, .html, .heic, .tiff]
    }
}

public enum PDFTool: String, CaseIterable, Sendable {
    case compress, organize, split, merge

    public var title: String {
        switch self {
        case .compress: return "Compress"
        case .organize: return "Organize"
        case .split: return "Split"
        case .merge: return "Merge"
        }
    }

    public var windowTitle: String {
        switch self {
        case .compress: return "Compress PDF"
        case .organize: return "Organize PDF Pages"
        case .split: return "Split PDF"
        case .merge: return "Merge PDFs"
        }
    }

    public var symbolName: String {
        switch self {
        case .compress: return "arrow.down.right.and.arrow.up.left"
        case .organize: return "square.grid.2x2"
        case .split: return "scissors"
        case .merge: return "doc.on.doc"
        }
    }
}

public enum PDFToolRouter {
    public static func tools(for urls: [URL]) -> [PDFTool] {
        guard !urls.isEmpty, urls.allSatisfy(PDFEngine.isPDF) else { return [] }
        return urls.count == 1 ? [.compress, .organize, .split] : [.compress, .merge]
    }
}

/// One page in an organized output: which source page, and extra rotation in degrees.
public struct OrganizedPage: Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var sourceIndex: Int
    public var rotation: Int

    public init(id: UUID = UUID(), sourceIndex: Int, rotation: Int = 0) {
        self.id = id
        self.sourceIndex = sourceIndex
        self.rotation = rotation
    }
}

public enum PDFSplitMode: Equatable, Sendable {
    case everyPage
    case everyNPages(Int)
    case ranges([ClosedRange<Int>])
}

/// PDF operations built on PDFKit. Every operation writes new files; the original is never modified.
public enum PDFEngine {
    public static let defaultDPI: CGFloat = 300
    static let pointsPerInch: CGFloat = 72

    public static func isPDF(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" }

    public static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url) else { throw PDFEngineError.unreadable }
        guard !document.isLocked else { throw PDFEngineError.locked }
        return document
    }

    public static func pageCount(_ url: URL) throws -> Int { try open(url).pageCount }

    // MARK: Render

    /// One page → "name.png" next to the PDF; several → "name PNG Pages/Page 001.png".
    public static func renderPages(_ url: URL, as format: ImageFormat, dpi: CGFloat = defaultDPI,
                                   progress: ((Double) -> Void)? = nil) throws -> [URL] {
        try renderPages(of: try open(url), namedAfter: url, as: format, dpi: dpi, progress: progress)
    }

    /// Same, for an in-memory document (e.g. a converted Markdown file) named after `source`.
    public static func renderPages(of document: PDFDocument, namedAfter source: URL, as format: ImageFormat,
                                   dpi: CGFloat = defaultDPI, progress: ((Double) -> Void)? = nil) throws -> [URL] {
        guard document.pageCount > 0 else { throw PDFEngineError.emptyLayout }
        if let violation = ProcessingLimits.pdfViolation(pageCount: document.pageCount) { throw violation }
        let folder: URL?
        if document.pageCount > 1 {
            folder = uniqueFolder(next: source, named: "\(source.deletingPathExtension().lastPathComponent) \(format.label) Pages")
            try FileManager.default.createDirectory(at: folder!, withIntermediateDirectories: false)
        } else {
            folder = nil
        }
        var outputs: [URL] = []
        do {
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let image = try render(page, dpi: dpi)
                let data = try ImageEncoder.encode(image, as: format, properties: dpiProperties(dpi))
                if let folder {
                    let destination = folder.appendingPathComponent(String(format: "Page %03d", index + 1)).appendingPathExtension(format.fileExtension)
                    try data.write(to: destination, options: .withoutOverwriting)
                    outputs.append(destination)
                } else {
                    outputs.append(try ImageEncoder.write(data, nextTo: source, format: format))
                }
                progress?(Double(index + 1) / Double(document.pageCount))
            }
        } catch {
            // Never leave a half-filled pages folder behind (Output Contract C6).
            if let folder { try? FileManager.default.removeItem(at: folder) }
            throw error
        }
        return outputs
    }

    /// Renders a page upright on white at the given resolution.
    public static func render(_ page: PDFPage, dpi: CGFloat) throws -> CGImage {
        let bounds = page.bounds(for: .mediaBox)
        let quarterTurns = ((page.rotation % 360) + 360) % 360 / 90
        let upright = quarterTurns % 2 == 1 ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let scale = dpi / pointsPerInch
        let width = max(1, Int((upright.width * scale).rounded())), height = max(1, Int((upright.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ImageEditError.renderFailed
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        // PDFKit applies the page's rotation and maps the media box into the upright rect.
        page.draw(with: .mediaBox, to: context)
        guard let image = context.makeImage() else { throw ImageEditError.renderFailed }
        return image
    }

    static func dpiProperties(_ dpi: CGFloat) -> [CFString: Any] {
        [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
    }

    // MARK: Text

    public static func extractText(_ url: URL, as format: PDFTextFormat) throws -> URL {
        let document = try open(url)
        let title = url.deletingPathExtension().lastPathComponent
        let pages = try pageTexts(document)
        let text: String
        switch format {
        case .txt:
            text = pages.joined(separator: "\n\n\u{000C}\n\n") // form feed between pages
        case .markdown:
            text = "# \(title)\n\n" + pages.enumerated().map { "## Page \($0.offset + 1)\n\n\($0.element)" }.joined(separator: "\n\n") + "\n"
        }
        let destination = OutputNamer.destination(for: url, fileExtension: format.fileExtension)
        guard let data = text.data(using: .utf8) else { throw PDFEngineError.writeFailed }
        try data.write(to: destination, options: .withoutOverwriting)
        return destination
    }

    /// Resolution scanned pages are read at; enough for body text, fast enough for long scans.
    static let ocrDPI: CGFloat = 200

    /// Text of each page. Scans (no text layer anywhere) are read with on-device OCR instead of
    /// producing an empty file (Output Contract C4).
    static func pageTexts(_ document: PDFDocument) throws -> [String] {
        let embedded = (0..<document.pageCount).map {
            document.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        guard embedded.allSatisfy(\.isEmpty) else { return embedded }
        if let violation = ProcessingLimits.pdfViolation(pageCount: document.pageCount) { throw violation }
        let recognized = try (0..<document.pageCount).map { index -> String in
            guard let page = document.page(at: index) else { return "" }
            return try TextRecognizer.recognizeLines(in: render(page, dpi: ocrDPI)).joined(separator: "\n")
        }
        guard recognized.contains(where: { !$0.isEmpty }) else { throw PDFEngineError.noText }
        return recognized
    }

    // MARK: Word / HTML

    public enum DocumentExport: Sendable { case docx, html }

    /// Text and basic styling per page, with page breaks. Complex layouts (columns, positioned art) are simplified.
    public static func exportDocument(_ url: URL, as format: DocumentExport) throws -> URL {
        let document = try open(url)
        let combined = NSMutableAttributedString()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.attributedString else { continue }
            if combined.length > 0 { combined.append(NSAttributedString(string: "\u{000C}")) } // page break
            combined.append(page)
        }
        if combined.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A scan: no text layer, so use what OCR reads, one page per page.
            combined.setAttributedString(NSAttributedString(string: try pageTexts(document).joined(separator: "\u{000C}")))
        }
        let type: NSAttributedString.DocumentType = format == .docx ? .officeOpenXML : .html
        let data: Data
        do {
            data = try combined.data(from: NSRange(location: 0, length: combined.length), documentAttributes: [.documentType: type])
        } catch {
            throw PDFEngineError.writeFailed
        }
        let destination = OutputNamer.destination(for: url, fileExtension: format == .docx ? "docx" : "html")
        do { try data.write(to: destination, options: .withoutOverwriting) } catch { throw PDFEngineError.writeFailed }
        return destination
    }

    // MARK: Merge / split / organize

    /// Merges in the given order into "Merged.pdf" next to the first file.
    public static func merge(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw PDFEngineError.emptyLayout }
        let output = PDFDocument()
        for url in urls {
            let document = try open(url)
            for index in 0..<document.pageCount {
                if let page = document.page(at: index)?.copy() as? PDFPage {
                    output.insert(page, at: output.pageCount)
                }
            }
        }
        let anchor = first.deletingLastPathComponent().appendingPathComponent("Merged.pdf")
        return try write(output, to: OutputNamer.destination(for: anchor, fileExtension: "pdf"))
    }

    /// Writes each part into "name Split/name p1-3.pdf".
    public static func split(_ url: URL, mode: PDFSplitMode) throws -> [URL] {
        let document = try open(url)
        let ranges: [ClosedRange<Int>]
        switch mode {
        case .everyPage: ranges = PageRanges.chunks(of: 1, pageCount: document.pageCount)
        case .everyNPages(let size): ranges = PageRanges.chunks(of: size, pageCount: document.pageCount)
        case .ranges(let custom): ranges = custom
        }
        guard !ranges.isEmpty, ranges.allSatisfy({ $0.lowerBound >= 1 && $0.upperBound <= document.pageCount }) else {
            throw PDFEngineError.emptyLayout
        }
        let stem = url.deletingPathExtension().lastPathComponent
        let folder = uniqueFolder(next: url, named: "\(stem) Split")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return try ranges.map { range in
            let part = PDFDocument()
            for pageNumber in range {
                if let page = document.page(at: pageNumber - 1)?.copy() as? PDFPage { part.insert(page, at: part.pageCount) }
            }
            let anchor = folder.appendingPathComponent("\(stem) \(PageRanges.label(range)).pdf")
            return try write(part, to: OutputNamer.destination(for: anchor, fileExtension: "pdf"))
        }
    }

    /// Builds a new PDF from source pages in any order, with duplicates and extra rotation.
    public static func organize(_ url: URL, pages layout: [OrganizedPage]) throws -> URL {
        let document = try open(url)
        guard !layout.isEmpty, layout.allSatisfy({ (0..<document.pageCount).contains($0.sourceIndex) }) else {
            throw PDFEngineError.emptyLayout
        }
        let output = PDFDocument()
        for entry in layout {
            guard let page = document.page(at: entry.sourceIndex)?.copy() as? PDFPage else { continue }
            page.rotation = ((page.rotation + entry.rotation) % 360 + 360) % 360
            output.insert(page, at: output.pageCount)
        }
        return try write(output, to: OutputNamer.destination(for: url, fileExtension: "pdf", suffix: "organized"))
    }

    private static func write(_ document: PDFDocument, to url: URL) throws -> URL {
        guard document.write(to: url) else { throw PDFEngineError.writeFailed }
        return url
    }

    private static func uniqueFolder(next url: URL, named name: String) -> URL {
        let parent = url.deletingLastPathComponent()
        var candidate = parent.appendingPathComponent(name)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name) \(counter)")
            counter += 1
        }
        return candidate
    }
}
