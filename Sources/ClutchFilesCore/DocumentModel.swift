import AppKit
import Foundation

/// A span of text with inline styling.
public struct InlineRun: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    public var strikethrough = false
    public var link: URL?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, code: Bool = false,
                strikethrough: Bool = false, link: URL? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.code = code
        self.strikethrough = strikethrough
        self.link = link
    }
}

public extension Array where Element == InlineRun {
    var plainText: String { map(\.text).joined() }
}

/// Format-neutral document structure: every input is read into this, every output is written from it.
public enum DocumentBlock: Equatable, Sendable {
    case heading(level: Int, [InlineRun])
    case paragraph([InlineRun])
    case listItem(ordered: Bool, number: Int, depth: Int, [InlineRun])
    case quote([InlineRun])
    case codeBlock(language: String?, String)
    /// Plain text kept exactly as written, line breaks included.
    case preformatted(String)
    /// First row is the header.
    case table([[String]])
    case rule
}

public enum DocumentModel {
    // MARK: Markdown → blocks (Apple's CommonMark/GFM parser)

    public static func parseMarkdown(_ markdown: String) -> [DocumentBlock] {
        guard let parsed = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full)) else {
            return [.preformatted(markdown)]
        }
        var builder = MarkdownBlockBuilder()
        for run in parsed.runs {
            builder.add(text: String(parsed[run.range].characters), intent: run.presentationIntent,
                        inline: run.inlinePresentationIntent, link: run.link)
        }
        return builder.finish()
    }

    // MARK: Rich text (DOCX, RTF, HTML…) → blocks, recovering structure from styling

    static let listMarker = try! NSRegularExpression(pattern: #"^\s*(?:([•◦▪‣\-\*])|(\d+)[.)])\t?\s*"#)

    public static func blocks(from attributed: NSAttributedString) -> [DocumentBlock] {
        let base = bodyFontSize(of: attributed)
        let string = attributed.string as NSString
        var blocks: [DocumentBlock] = []
        var codeLines: [String] = []

        func flushCode() {
            if !codeLines.isEmpty { blocks.append(.codeBlock(language: nil, codeLines.joined(separator: "\n"))) }
            codeLines = []
        }

        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byParagraphs) { text, range, _, _ in
            guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { flushCode(); return }
            let font = attributed.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
            if font?.isFixedPitch == true || font?.fontDescriptor.symbolicTraits.contains(.monoSpace) == true {
                codeLines.append(text)
                return
            }
            flushCode()
            let style = attributed.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            var runs = inlineRuns(attributed.attributedSubstring(from: range))
            if let match = listMarker.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                let markerLength = match.range.length
                runs = dropPrefix(markerLength, from: runs)
                let ordered = match.range(at: 2).location != NSNotFound
                let number = ordered ? Int((text as NSString).substring(with: match.range(at: 2))) ?? 1 : 1
                let depth = max((style?.textLists.count ?? 1) - 1, Int((style?.headIndent ?? 0) / 36) - 1, 0)
                blocks.append(.listItem(ordered: ordered, number: number, depth: depth, runs))
                return
            }
            let size = font?.pointSize ?? base
            let isBold = font?.fontDescriptor.symbolicTraits.contains(.bold) == true
            if size >= base * 1.6 {
                blocks.append(.heading(level: 1, unstyled(runs)))
            } else if size >= base * 1.3 {
                blocks.append(.heading(level: 2, unstyled(runs)))
            } else if size >= base * 1.1 || (isBold && text.count < 80 && runs.allSatisfy(\.bold)) {
                blocks.append(.heading(level: 3, unstyled(runs)))
            } else {
                blocks.append(.paragraph(runs))
            }
        }
        flushCode()
        return blocks
    }

    /// Most common font size, weighted by character count — that's the body text.
    static func bodyFontSize(of attributed: NSAttributedString) -> CGFloat {
        var counts: [CGFloat: Int] = [:]
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            if let font = value as? NSFont { counts[font.pointSize.rounded(), default: 0] += range.length }
        }
        return counts.max { $0.value < $1.value }?.key ?? 12
    }

    static func inlineRuns(_ attributed: NSAttributedString) -> [InlineRun] {
        var runs: [InlineRun] = []
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
            let text = (attributed.string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: "")
            guard !text.isEmpty else { return }
            let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            let link = (attributes[.link] as? URL) ?? (attributes[.link] as? String).flatMap(URL.init(string:))
            runs.append(InlineRun(text, bold: traits.contains(.bold), italic: traits.contains(.italic),
                                  strikethrough: (attributes[.strikethroughStyle] as? Int ?? 0) != 0, link: link))
        }
        return merge(runs)
    }

    private static func unstyled(_ runs: [InlineRun]) -> [InlineRun] {
        [InlineRun(runs.plainText.trimmingCharacters(in: .whitespaces))]
    }

    private static func dropPrefix(_ count: Int, from runs: [InlineRun]) -> [InlineRun] {
        var remaining = count
        var result: [InlineRun] = []
        for var run in runs {
            if remaining > 0 {
                let drop = min(remaining, (run.text as NSString).length)
                run.text = (run.text as NSString).substring(from: drop)
                remaining -= drop
            }
            if !run.text.isEmpty { result.append(run) }
        }
        return result
    }

    /// Joins neighbouring runs that share every style.
    static func merge(_ runs: [InlineRun]) -> [InlineRun] {
        var merged: [InlineRun] = []
        for run in runs {
            if var last = merged.last, last.bold == run.bold, last.italic == run.italic, last.code == run.code,
               last.strikethrough == run.strikethrough, last.link == run.link {
                last.text += run.text
                merged[merged.count - 1] = last
            } else {
                merged.append(run)
            }
        }
        return merged
    }
}

/// Groups parser runs into blocks by their innermost block identity.
private struct MarkdownBlockBuilder {
    private var blocks: [DocumentBlock] = []
    private var currentIdentity: Int?
    private var currentKind: (PresentationIntent) -> DocumentBlock = { _ in .rule }
    private var runs: [InlineRun] = []
    private var codeText = ""
    private var intent: PresentationIntent?
    private var table: (identity: Int, rows: [Int: [Int: String]])?

    mutating func add(text: String, intent: PresentationIntent?, inline: InlinePresentationIntent?, link: URL?) {
        guard let intent, let innermost = intent.components.first else {
            runs.append(InlineRun(text))
            return
        }
        if let tableComponent = intent.components.first(where: { if case .table = $0.kind { return true } else { return false } }) {
            addTableCell(text, intent: intent, tableIdentity: tableComponent.identity)
            return
        }
        flushTable()
        if innermost.identity != currentIdentity {
            flush()
            currentIdentity = innermost.identity
            self.intent = intent
        }
        if case .codeBlock = innermost.kind {
            codeText += text
            return
        }
        let style = inline ?? []
        runs.append(InlineRun(text, bold: style.contains(.stronglyEmphasized), italic: style.contains(.emphasized),
                              code: style.contains(.code), strikethrough: style.contains(.strikethrough), link: link))
    }

    private mutating func addTableCell(_ text: String, intent: PresentationIntent, tableIdentity: Int) {
        flush()
        if table?.identity != tableIdentity {
            flushTable()
            table = (tableIdentity, [:])
        }
        var row = -1, column = 0
        for component in intent.components {
            switch component.kind {
            case .tableHeaderRow: row = -1
            case .tableRow(let index): row = index
            case .tableCell(let index): column = index
            default: break
            }
        }
        table?.rows[row, default: [:]][column, default: ""] += text
    }

    private mutating func flushTable() {
        guard let table else { return }
        let rows = table.rows.keys.sorted().map { key -> [String] in
            let cells = table.rows[key] ?? [:]
            return (0...(cells.keys.max() ?? 0)).map { cells[$0] ?? "" }
        }
        blocks.append(.table(rows))
        self.table = nil
    }

    private mutating func flush() {
        defer {
            runs = []
            codeText = ""
            currentIdentity = nil
            intent = nil
        }
        guard let intent, let innermost = intent.components.first else {
            if !runs.isEmpty { blocks.append(.paragraph(DocumentModel.merge(runs))) }
            return
        }
        let merged = DocumentModel.merge(runs)
        switch innermost.kind {
        case .codeBlock(let language):
            blocks.append(.codeBlock(language: language, codeText.hasSuffix("\n") ? String(codeText.dropLast()) : codeText))
            return
        case .thematicBreak:
            blocks.append(.rule)
            return
        case .header(let level):
            blocks.append(.heading(level: level, merged))
            return
        default:
            break
        }
        let lists = intent.components.filter {
            switch $0.kind {
            case .orderedList, .unorderedList: return true
            default: return false
            }
        }
        if let item = intent.components.first(where: { if case .listItem = $0.kind { return true } else { return false } }),
           case .listItem(let ordinal) = item.kind, let innermostList = lists.first {
            let ordered: Bool
            if case .orderedList = innermostList.kind { ordered = true } else { ordered = false }
            blocks.append(.listItem(ordered: ordered, number: ordinal, depth: lists.count - 1, merged))
        } else if intent.components.contains(where: { if case .blockQuote = $0.kind { return true } else { return false } }) {
            blocks.append(.quote(merged))
        } else {
            blocks.append(.paragraph(merged))
        }
    }

    mutating func finish() -> [DocumentBlock] {
        flush()
        flushTable()
        return blocks
    }
}
