import AppKit

/// Turns DocumentBlocks into a styled NSAttributedString for PDF, images, DOCX and RTF.
enum DocumentStyler {
    static let bodySize: CGFloat = 12
    static let codeSize: CGFloat = 10.5
    static let headingSizes: [CGFloat] = [24, 19, 16, 14, 13, 12]
    static let listIndent: CGFloat = 22
    /// Vertical breathing room around boxed blocks (code, quotes, tables).
    static let blockSpacing: CGFloat = 8
    static let textColor = NSColor(calibratedWhite: 0.11, alpha: 1)
    static let secondaryColor = NSColor(calibratedWhite: 0.38, alpha: 1)
    static let codeBackground = NSColor(calibratedWhite: 0.955, alpha: 1)
    static let linkColor = NSColor(calibratedRed: 0, green: 0.4, blue: 0.85, alpha: 1)

    /// `standaloneCode` = the whole file is code: monospaced, no shaded box.
    static func attributedString(_ blocks: [DocumentBlock], standaloneCode: Bool = false) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            let isLast = index == blocks.count - 1
            output.append(attributed(block, standaloneCode: standaloneCode))
            if !isLast { output.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: bodySize)])) }
        }
        return output
    }

    private static func paragraph(spacingBefore: CGFloat = 0, after: CGFloat = 8, lineHeight: CGFloat = 1.25,
                                  indent: CGFloat = 0) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = spacingBefore
        style.paragraphSpacing = after
        style.lineHeightMultiple = lineHeight
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        return style
    }

    private static func attributed(_ block: DocumentBlock, standaloneCode: Bool) -> NSAttributedString {
        switch block {
        case .heading(let level, let runs):
            let size = headingSizes[min(max(level, 1), 6) - 1]
            return inline(runs, size: size, weight: .bold, style: paragraph(spacingBefore: level == 1 ? 4 : 10, after: 6, lineHeight: 1.1))
        case .paragraph(let runs):
            return inline(runs, size: bodySize, style: paragraph())
        case .listItem(let ordered, let number, let depth, let runs):
            let indent = listIndent * CGFloat(depth + 1)
            let style = paragraph(after: 3)
            style.firstLineHeadIndent = indent - listIndent
            style.headIndent = indent
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            let marker = NSAttributedString(string: (ordered ? "\(number)." : (depth == 0 ? "•" : "◦")) + "\t",
                                            attributes: [.font: NSFont.systemFont(ofSize: bodySize), .foregroundColor: textColor, .paragraphStyle: style])
            let line = NSMutableAttributedString(attributedString: marker)
            line.append(inline(runs, size: bodySize, style: style))
            return line
        case .quote(let runs):
            // One block with a grey bar on the left, like a printed blockquote.
            let bar = NSTextBlock()
            bar.setContentWidth(100, type: .percentageValueType)
            bar.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
            bar.setBorderColor(NSColor(calibratedWhite: 0.82, alpha: 1), for: .minX)
            bar.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
            bar.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .minY)
            bar.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .maxY)
            let style = paragraph(after: 0)
            style.textBlocks = [bar]
            let quoted = NSMutableAttributedString(attributedString: inline(runs, size: bodySize, style: style, italic: true))
            quoted.addAttribute(.foregroundColor, value: secondaryColor, range: NSRange(location: 0, length: quoted.length))
            return quoted
        case .codeBlock(_, let code):
            if standaloneCode {
                return NSAttributedString(string: code, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular), .foregroundColor: textColor,
                    .paragraphStyle: paragraph(after: 0, lineHeight: 1.15),
                ])
            }
            // All lines share one shaded box with padding, instead of per-line highlights.
            let box = NSTextBlock()
            box.setContentWidth(100, type: .percentageValueType)
            box.backgroundColor = codeBackground
            box.setWidth(10, type: .absoluteValueType, for: .padding)
            box.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .minY)
            box.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .maxY)
            let style = paragraph(after: 0, lineHeight: 1.15)
            style.textBlocks = [box]
            return NSAttributedString(string: code, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular), .foregroundColor: textColor, .paragraphStyle: style,
            ])
        case .preformatted(let raw):
            return NSAttributedString(string: raw, attributes: [.font: NSFont.systemFont(ofSize: bodySize), .foregroundColor: textColor,
                                                               .paragraphStyle: paragraph(after: 0)])
        case .table(let rows):
            return table(rows)
        case .rule:
            let style = paragraph(spacingBefore: 4, after: 10)
            style.alignment = .center
            return NSAttributedString(string: "———", attributes: [.font: NSFont.systemFont(ofSize: bodySize), .foregroundColor: secondaryColor,
                                                                  .paragraphStyle: style])
        }
    }

    private static func inline(_ runs: [InlineRun], size: CGFloat, weight: NSFont.Weight = .regular,
                               style: NSParagraphStyle, italic: Bool = false) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for run in runs {
            var font = run.code ? NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular)
                : NSFont.systemFont(ofSize: size, weight: run.bold ? .bold : weight)
            if run.italic || italic {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor, .paragraphStyle: style]
            if run.code { attributes[.backgroundColor] = codeBackground }
            if run.strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                attributes[.link] = link
                attributes[.foregroundColor] = linkColor
            }
            output.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        if output.length == 0 {
            output.append(NSAttributedString(string: "", attributes: [.font: NSFont.systemFont(ofSize: size), .paragraphStyle: style]))
        }
        return output
    }

    /// Real table layout via TextKit text tables (also exported to DOCX/RTF as tables).
    static func table(_ rows: [[String]]) -> NSAttributedString {
        let columns = max(rows.map(\.count).max() ?? 1, 1)
        let table = NSTextTable()
        table.numberOfColumns = columns
        table.collapsesBorders = true
        let output = NSMutableAttributedString()
        for (rowIndex, row) in rows.enumerated() {
            for column in 0..<columns {
                let cell = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: column, columnSpan: 1)
                cell.setBorderColor(NSColor(calibratedWhite: 0.8, alpha: 1))
                cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                cell.setWidth(4, type: .absoluteValueType, for: .padding)
                if rowIndex == 0 { cell.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .minY) }
                if rowIndex == rows.count - 1 { cell.setWidth(blockSpacing, type: .absoluteValueType, for: .margin, edge: .maxY) }
                if rowIndex == 0 { cell.backgroundColor = codeBackground }
                let style = NSMutableParagraphStyle()
                style.textBlocks = [cell]
                let text = column < row.count ? row[column] : ""
                output.append(NSAttributedString(string: text + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: bodySize - 1, weight: rowIndex == 0 ? .semibold : .regular),
                    .foregroundColor: textColor, .paragraphStyle: style,
                ]))
            }
        }
        if output.length > 0 { output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1)) }
        return output
    }
}
