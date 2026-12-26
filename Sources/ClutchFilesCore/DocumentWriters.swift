import AppKit
import Foundation

/// Writes DocumentBlocks as HTML, Markdown, plain text or a styled NSAttributedString.
enum DocumentWriters {
    // MARK: Markdown

    static func markdown(_ blocks: [DocumentBlock]) -> String {
        var parts: [String] = []
        var previousWasList = false
        for block in blocks {
            let isList: Bool
            let text: String
            switch block {
            case .heading(let level, let runs): text = String(repeating: "#", count: min(max(level, 1), 6)) + " " + inlineMarkdown(runs); isList = false
            case .paragraph(let runs): text = inlineMarkdown(runs); isList = false
            case .listItem(let ordered, let number, let depth, let runs):
                text = String(repeating: "  ", count: depth) + (ordered ? "\(number). " : "- ") + inlineMarkdown(runs); isList = true
            case .quote(let runs): text = "> " + inlineMarkdown(runs); isList = false
            case .codeBlock(let language, let code): text = "```\(language ?? "")\n\(code)\n```"; isList = false
            case .preformatted(let raw): text = raw; isList = false
            case .table(let rows): text = markdownTable(rows); isList = false
            case .rule: text = "---"; isList = false
            }
            if isList && previousWasList, let last = parts.popLast() {
                parts.append(last + "\n" + text)
            } else {
                parts.append(text)
            }
            previousWasList = isList
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    private static func inlineMarkdown(_ runs: [InlineRun]) -> String {
        runs.map { run in
            var text = run.text
            if run.code { text = "`\(text)`" }
            if run.bold { text = "**\(text)**" }
            if run.italic { text = "*\(text)*" }
            if run.strikethrough { text = "~~\(text)~~" }
            if let link = run.link { text = "[\(text)](\(link.absoluteString))" }
            return text
        }.joined()
    }

    static func markdownTable(_ rows: [[String]]) -> String {
        guard let header = rows.first else { return "" }
        let width = rows.map(\.count).max() ?? header.count
        func line(_ cells: [String]) -> String {
            "| " + (0..<width).map { $0 < cells.count ? cells[$0].replacingOccurrences(of: "|", with: "\\|") : "" }.joined(separator: " | ") + " |"
        }
        return ([line(header), "| " + Array(repeating: "---", count: width).joined(separator: " | ") + " |"] + rows.dropFirst().map(line))
            .joined(separator: "\n")
    }

    // MARK: Plain text

    static func plainText(_ blocks: [DocumentBlock]) -> String {
        var parts: [String] = []
        var previousWasList = false
        for block in blocks {
            var isList = false
            let text: String
            switch block {
            case .heading(_, let runs), .paragraph(let runs): text = runs.plainText
            case .listItem(let ordered, let number, let depth, let runs):
                text = String(repeating: "    ", count: depth) + (ordered ? "\(number). " : "• ") + runs.plainText; isList = true
            case .quote(let runs): text = "    " + runs.plainText
            case .codeBlock(_, let code): text = code
            case .preformatted(let raw): text = raw
            case .table(let rows): text = rows.map { $0.joined(separator: "\t") }.joined(separator: "\n")
            case .rule: text = "* * *"
            }
            if isList && previousWasList, let last = parts.popLast() { parts.append(last + "\n" + text) } else { parts.append(text) }
            previousWasList = isList
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    // MARK: HTML

    static let css = """
    body{font:16px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;max-width:760px;margin:40px auto;padding:0 20px;color:#1d1d1f}
    pre{background:#f5f5f7;padding:12px 14px;border-radius:8px;overflow:auto}code{font-family:ui-monospace,Menlo,monospace;font-size:.92em}
    p code,li code{background:#f5f5f7;padding:1px 4px;border-radius:4px}blockquote{border-left:4px solid #d2d2d7;margin:0;padding-left:16px;color:#555}
    table{border-collapse:collapse}th,td{border:1px solid #d2d2d7;padding:6px 10px;text-align:left}th{background:#f5f5f7}hr{border:0;border-top:1px solid #d2d2d7}
    """

    static func html(_ blocks: [DocumentBlock], title: String) -> String {
        var body = ""
        var openLists: [(ordered: Bool, depth: Int)] = []

        func closeLists(downTo depth: Int) {
            while let last = openLists.last, last.depth >= depth {
                body += last.ordered ? "</li></ol>\n" : "</li></ul>\n"
                openLists.removeLast()
            }
        }

        for block in blocks {
            if case .listItem(let ordered, let number, let depth, let runs) = block {
                if let last = openLists.last, last.depth == depth, last.ordered == ordered {
                    body += "</li>\n<li>"
                } else if let last = openLists.last, last.depth >= depth {
                    closeLists(downTo: depth)
                    openLists.append((ordered, depth))
                    body += listOpening(ordered: ordered, number: number)
                } else {
                    openLists.append((ordered, depth))
                    body += listOpening(ordered: ordered, number: number)
                }
                body += inlineHTML(runs)
                continue
            }
            closeLists(downTo: 0)
            switch block {
            case .heading(let level, let runs):
                let tag = "h\(min(max(level, 1), 6))"
                body += "<\(tag)>\(inlineHTML(runs))</\(tag)>\n"
            case .paragraph(let runs): body += "<p>\(inlineHTML(runs))</p>\n"
            case .quote(let runs): body += "<blockquote><p>\(inlineHTML(runs))</p></blockquote>\n"
            case .codeBlock(let language, let code):
                let attribute = language.map { " class=\"language-\(escape($0))\"" } ?? ""
                body += "<pre><code\(attribute)>\(escape(code))</code></pre>\n"
            case .preformatted(let raw): body += "<pre>\(escape(raw))</pre>\n"
            case .table(let rows): body += htmlTable(rows)
            case .rule: body += "<hr>\n"
            case .listItem: break
            }
        }
        closeLists(downTo: 0)
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(escape(title))</title><style>\(css)</style></head>
        <body>
        \(body)</body></html>

        """
    }

    private static func listOpening(ordered: Bool, number: Int) -> String {
        guard ordered else { return "<ul>\n<li>" }
        return number == 1 ? "<ol>\n<li>" : "<ol start=\"\(number)\">\n<li>"
    }

    static func htmlTable(_ rows: [[String]]) -> String {
        guard let header = rows.first else { return "" }
        let head = "<tr>" + header.map { "<th>\(escape($0))</th>" }.joined() + "</tr>"
        let rest = rows.dropFirst().map { "<tr>" + $0.map { "<td>\(escape($0))</td>" }.joined() + "</tr>" }.joined(separator: "\n")
        return "<table>\n<thead>\(head)</thead>\n<tbody>\n\(rest)\n</tbody>\n</table>\n"
    }

    private static func inlineHTML(_ runs: [InlineRun]) -> String {
        runs.map { run in
            var text = escape(run.text)
            if run.code { text = "<code>\(text)</code>" }
            if run.bold { text = "<strong>\(text)</strong>" }
            if run.italic { text = "<em>\(text)</em>" }
            if run.strikethrough { text = "<del>\(text)</del>" }
            if let link = run.link, ["http", "https", "mailto"].contains(link.scheme?.lowercased() ?? "") {
                text = "<a href=\"\(escape(link.absoluteString))\">\(text)</a>"
            }
            return text
        }.joined()
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
