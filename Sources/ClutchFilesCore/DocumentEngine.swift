import AppKit
import Foundation
import PDFKit

public enum DocumentError: Error, Equatable, LocalizedError {
    case tooLarge
    case unreadable
    case renderFailed
    case empty

    public var errorDescription: String? {
        switch self {
        case .tooLarge: return "This document is larger than \(DocumentEngine.maxInputBytes / 1_000_000) MB — too big for a quick conversion."
        case .unreadable: return "The file couldn't be read as text or a document."
        case .renderFailed: return "The document couldn't be laid out."
        case .empty: return "This file is empty, so there's nothing to convert."
        }
    }
}

/// What kind of document a file is, by extension.
public enum DocumentKind: Equatable, Sendable {
    case markdown
    case plainText
    case code(language: String)
    /// DOCX, DOC, RTF, RTFD, ODT, HTML — read by macOS's own text system.
    case rich

    static let codeLanguages: [String: String] = [
        "swift": "swift", "py": "python", "js": "javascript", "mjs": "javascript", "ts": "typescript", "jsx": "jsx", "tsx": "tsx",
        "json": "json", "sql": "sql", "sh": "bash", "bash": "bash", "zsh": "bash", "css": "css", "scss": "scss",
        "yaml": "yaml", "yml": "yaml", "xml": "xml", "java": "java", "kt": "kotlin", "go": "go", "rs": "rust", "rb": "ruby",
        "php": "php", "c": "c", "h": "c", "cpp": "cpp", "cc": "cpp", "hpp": "cpp", "cs": "csharp", "m": "objectivec",
        "mm": "objectivec", "r": "r", "lua": "lua", "toml": "toml", "ini": "ini", "dart": "dart", "scala": "scala",
        "pl": "perl", "ps1": "powershell", "dockerfile": "dockerfile", "gradle": "groovy", "vue": "vue", "svelte": "svelte",
    ]
    static let richTypes: [String: NSAttributedString.DocumentType] = [
        "docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "rtfd": .rtfd, "odt": .openDocument,
        "html": .html, "htm": .html, "webarchive": .webArchive,
    ]

    public init?(url: URL) {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "md", "markdown", "mdown": self = .markdown
        case "txt", "text", "log": self = .plainText
        default:
            if let language = Self.codeLanguages[ext] {
                self = .code(language: language)
            } else if Self.richTypes[ext] != nil {
                self = .rich
            } else {
                return nil
            }
        }
    }
}

public enum DocumentOutput: String, CaseIterable, Sendable {
    case pdf, png, jpg, docx, html, txt, markdown, rtf

    public var label: String { self == .markdown ? "MD" : rawValue.uppercased() }
    public var fileExtension: String { self == .markdown ? "md" : rawValue }
}

public enum DocumentRouter {
    static let textOrder: [DocumentOutput] = [.pdf, .png, .jpg, .docx, .html, .markdown, .rtf]
    static let markdownOrder: [DocumentOutput] = [.pdf, .png, .jpg, .docx, .html, .txt, .rtf]
    static let richOrder: [DocumentOutput] = [.pdf, .docx, .txt, .markdown, .png, .jpg, .html, .rtf]

    public static func targets(for urls: [URL]) -> [DocumentOutput] {
        let kinds = urls.map(DocumentKind.init(url:))
        guard !kinds.isEmpty, !kinds.contains(nil) else { return [] }
        let families = Set(kinds.compactMap { $0 }.map(family))
        guard families.count == 1, let familyName = families.first else { return [] }
        let order: [DocumentOutput]
        switch familyName {
        case "markdown": order = markdownOrder
        case "rich": order = richOrder
        default: order = textOrder
        }
        let ownExtensions = Set(urls.map { $0.pathExtension.lowercased() == "htm" ? "html" : $0.pathExtension.lowercased() })
        return order.filter { !(ownExtensions.count == 1 && ownExtensions.contains($0.fileExtension)) }
    }

    private static func family(_ kind: DocumentKind) -> String {
        switch kind {
        case .markdown: return "markdown"
        case .rich: return "rich"
        case .plainText, .code: return "text"
        }
    }
}

/// Converts Markdown, plain text, code and rich documents using only macOS's own text system.
public enum DocumentEngine {
    public static let maxInputBytes = 20_000_000
    static let imageDPI: CGFloat = 200

    /// A loaded document: structured blocks, plus the original styling for rich inputs.
    struct Loaded {
        let blocks: [DocumentBlock]
        let attributed: NSAttributedString
        let kind: DocumentKind
    }

    public static func convert(_ url: URL, to output: DocumentOutput) throws -> URL {
        let loaded = try load(url)
        // A blank PDF or image looks like a bug; say what happened instead (Output Contract C6).
        guard !loaded.attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DocumentError.empty }
        return try write(loaded, nextTo: url, as: output)
    }

    /// One page → a single image trimmed to the text; several → "name PNG Pages/Page 001.png".
    public static func convertToImages(_ url: URL, as format: ImageFormat, progress: ((Double) -> Void)? = nil) throws -> [URL] {
        try images(of: try load(url).attributed, nextTo: url, as: format, progress: progress)
    }

    /// Writes an already-loaded document (also used by the table engine). Images return the file or the pages folder.
    static func write(_ loaded: Loaded, nextTo url: URL, as output: DocumentOutput) throws -> URL {
        switch output {
        case .png, .jpg:
            let outputs = try images(of: loaded.attributed, nextTo: url, as: output == .png ? .png : .jpg)
            return outputs.count > 1 ? outputs[0].deletingLastPathComponent() : outputs[0]
        default:
            let data = try self.data(for: loaded, output: output, title: url.deletingPathExtension().lastPathComponent)
            let destination = OutputNamer.destination(for: url, fileExtension: output.fileExtension)
            do { try data.write(to: destination, options: .withoutOverwriting) } catch { throw ImageEditError.writeFailed }
            return destination
        }
    }

    static func images(of attributed: NSAttributedString, nextTo url: URL, as format: ImageFormat,
                       progress: ((Double) -> Void)? = nil) throws -> [URL] {
        let layout = try DocumentLayout.render(attributed)
        guard let document = PDFDocument(data: layout.pdf) else { throw DocumentError.renderFailed }
        guard layout.pageCount == 1, let page = document.page(at: 0) else {
            return try PDFEngine.renderPages(of: document, namedAfter: url, as: format, dpi: imageDPI, progress: progress)
        }
        let full = try PDFEngine.render(page, dpi: imageDPI)
        let scale = imageDPI / 72
        let keep = min(CGFloat(full.height), (layout.firstPageUsedHeight + DocumentLayout.margin * 2) * scale).rounded()
        let trimmed = full.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(full.width), height: max(keep, 1))) ?? full
        let data = try ImageEncoder.encode(trimmed, as: format, properties: PDFEngine.dpiProperties(imageDPI))
        progress?(1)
        return [try ImageEncoder.write(data, nextTo: url, format: format)]
    }

    static func data(for loaded: Loaded, output: DocumentOutput, title: String) throws -> Data {
        let isRich = loaded.kind == .rich
        switch output {
        case .pdf:
            return try DocumentLayout.render(loaded.attributed).pdf
        case .txt:
            return Data((isRich ? loaded.attributed.string : DocumentWriters.plainText(loaded.blocks)).utf8)
        case .markdown:
            return Data(DocumentWriters.markdown(loaded.blocks).utf8)
        case .html:
            if isRich { return try export(loaded.attributed, as: .html) }
            return Data(DocumentWriters.html(loaded.blocks, title: title).utf8)
        case .docx:
            return try export(loaded.attributed, as: .officeOpenXML)
        case .rtf:
            return try export(loaded.attributed, as: .rtf)
        case .png, .jpg:
            preconditionFailure("images are written by convertToImages")
        }
    }

    private static func export(_ attributed: NSAttributedString, as type: NSAttributedString.DocumentType) throws -> Data {
        do {
            return try attributed.data(from: NSRange(location: 0, length: attributed.length), documentAttributes: [.documentType: type])
        } catch {
            throw DocumentError.renderFailed
        }
    }

    // MARK: Loading

    static func load(_ url: URL) throws -> Loaded {
        guard let kind = DocumentKind(url: url) else { throw DocumentError.unreadable }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxInputBytes else { throw DocumentError.tooLarge }

        switch kind {
        case .markdown:
            let blocks = DocumentModel.parseMarkdown(try readText(url))
            return Loaded(blocks: blocks, attributed: DocumentStyler.attributedString(blocks), kind: kind)
        case .plainText:
            let blocks: [DocumentBlock] = [.preformatted(try readText(url))]
            return Loaded(blocks: blocks, attributed: DocumentStyler.attributedString(blocks), kind: kind)
        case .code(let language):
            let blocks: [DocumentBlock] = [.codeBlock(language: language, try readText(url))]
            return Loaded(blocks: blocks, attributed: DocumentStyler.attributedString(blocks, standaloneCode: true), kind: kind)
        case .rich:
            let attributed = try readRich(url)
            return Loaded(blocks: DocumentModel.blocks(from: attributed), attributed: attributed, kind: kind)
        }
    }

    /// Above this share of control characters, a "text" file is really binary.
    static let maxControlCharacterRatio = 0.02

    /// UTF-8 or BOM-marked UTF-16, else Windows-1252 for old files; binary data is rejected.
    static func readText(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard data.count % 2 == 0 else { throw DocumentError.unreadable }
            text = String(data: data, encoding: .utf16)
        } else if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8.hasPrefix("\u{FEFF}") ? String(utf8.dropFirst()) : utf8
        } else if !data.contains(0) {
            text = String(data: data, encoding: .windowsCP1252)
        } else {
            text = nil
        }
        guard let text, !text.contains("\u{0}"), !text.contains("\u{FFFD}"), !looksBinary(text) else { throw DocumentError.unreadable }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    private static func looksBinary(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty else { return false }
        let control = scalars.filter { $0.value < 0x20 && ![0x09, 0x0A, 0x0C, 0x0D].contains($0.value) }.count
        let unassignedOrPrivate = scalars.filter { $0.properties.generalCategory == .unassigned || $0.properties.generalCategory == .privateUse }.count
        return Double(control + unassignedOrPrivate) / Double(scalars.count) > maxControlCharacterRatio
    }

    private static func readRich(_ url: URL) throws -> NSAttributedString {
        let type = DocumentKind.richTypes[url.pathExtension.lowercased()]
        let read = { () throws -> NSAttributedString in
            var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
            if let type { options[.documentType] = type }
            if type == .html { options[.characterEncoding] = String.Encoding.utf8.rawValue }
            return try NSAttributedString(url: url, options: options, documentAttributes: nil)
        }
        do {
            // The HTML importer uses WebKit and must run on the main thread.
            if type == .html || type == .webArchive, !Thread.isMainThread {
                return try DispatchQueue.main.sync(execute: read)
            }
            return try read()
        } catch {
            throw DocumentError.unreadable
        }
    }
}
