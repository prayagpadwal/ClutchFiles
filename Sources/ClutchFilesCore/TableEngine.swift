import Foundation

public enum TableOutput: String, CaseIterable, Sendable {
    case pdf, png, html, markdown, csv, tsv

    public var label: String { self == .markdown ? "MD" : rawValue.uppercased() }
}

/// CSV/TSV → clean tables in PDF, PNG, HTML and Markdown, and CSV ↔ TSV.
public enum TableEngine {
    /// Laying out a huge table as pages is slow and produces hundreds of pages; text formats have no such limit.
    public static let maxRenderedRows = 2_000

    public enum Failure: Error, Equatable, LocalizedError {
        case tooManyRowsToRender(Int)
        case empty

        public var errorDescription: String? {
            switch self {
            case .tooManyRowsToRender(let rows):
                return "This table has \(rows) rows. ClutchFiles makes PDFs and images of tables up to \(TableEngine.maxRenderedRows) rows — try HTML or Markdown instead."
            case .empty: return "This file doesn't contain any rows."
            }
        }
    }

    static func delimiter(for url: URL) -> Character? {
        switch url.pathExtension.lowercased() {
        case "csv": return ","
        case "tsv", "tab": return "\t"
        default: return nil
        }
    }

    /// Excel in much of Europe saves ".csv" with semicolons; pick whichever separator the header line uses most.
    static func detectedDelimiter(in text: String, fallback: Character) -> Character {
        guard fallback == "," else { return fallback }
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var quoted = false
        for char in text {
            if char == "\"" { quoted.toggle() }
            if !quoted, char == "\n" { break }
            if !quoted, counts[char] != nil { counts[char, default: 0] += 1 }
        }
        let best = counts.max { $0.value < $1.value || ($0.value == $1.value && $1.key == ",") }
        return (best?.value ?? 0) > 0 ? best!.key : fallback
    }

    public static func targets(for urls: [URL]) -> [TableOutput] {
        let delimiters = Set(urls.compactMap(delimiter))
        guard !urls.isEmpty, urls.allSatisfy({ delimiter(for: $0) != nil }), delimiters.count == 1 else { return [] }
        return [.pdf, .png, .html, .markdown, delimiters.first == "," ? .tsv : .csv]
    }

    /// RFC 4180: quoted fields may contain delimiters, newlines and doubled quotes.
    public static func parse(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = Array(text.replacingOccurrences(of: "\r\n", with: "\n")).makeIterator()
        var pending = iterator.next()
        while let char = pending {
            pending = iterator.next()
            if quoted {
                if char == "\"" {
                    if pending == "\"" { field.append("\""); pending = iterator.next() } else { quoted = false }
                } else {
                    field.append(char)
                }
            } else if char == "\"" && field.isEmpty {
                quoted = true
            } else if char == delimiter {
                row.append(field); field = ""
            } else if char == "\n" {
                row.append(field); rows.append(row); row = []; field = ""
            } else {
                field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    static func serialize(_ rows: [[String]], delimiter: Character) -> String {
        rows.map { row in
            row.map { field in
                field.contains(delimiter) || field.contains("\"") || field.contains("\n")
                    ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
            }.joined(separator: String(delimiter))
        }.joined(separator: "\n") + "\n"
    }

    public static func convert(_ url: URL, to output: TableOutput) throws -> URL {
        guard let delimiter = delimiter(for: url) else { throw DocumentError.unreadable }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= DocumentEngine.maxInputBytes else { throw DocumentError.tooLarge }
        let text = try DocumentEngine.readText(url)
        let rows = parse(text, delimiter: detectedDelimiter(in: text, fallback: delimiter))
        guard !rows.isEmpty else { throw Failure.empty }

        switch output {
        case .csv, .tsv:
            let text = serialize(rows, delimiter: output == .csv ? "," : "\t")
            let destination = OutputNamer.destination(for: url, fileExtension: output.rawValue)
            do { try Data(text.utf8).write(to: destination, options: .withoutOverwriting) } catch { throw ImageEditError.writeFailed }
            return destination
        case .pdf, .png:
            guard rows.count <= maxRenderedRows else { throw Failure.tooManyRowsToRender(rows.count) }
            fallthrough
        case .html, .markdown:
            let blocks: [DocumentBlock] = [.table(rows)]
            let loaded = DocumentEngine.Loaded(blocks: blocks, attributed: DocumentStyler.attributedString(blocks), kind: .markdown)
            let documentOutput: DocumentOutput = output == .pdf ? .pdf : output == .png ? .png : output == .html ? .html : .markdown
            return try DocumentEngine.write(loaded, nextTo: url, as: documentOutput)
        }
    }
}
