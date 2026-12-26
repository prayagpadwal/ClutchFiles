import AppKit
import CoreGraphics

/// Lays an attributed string out on paper-sized pages and draws them into a PDF.
enum DocumentLayout {
    static let margin: CGFloat = 54 // 0.75 inch
    static let maxPages = 500

    struct Result {
        let pdf: Data
        let pageCount: Int
        /// Height actually used by text on page 1 (points), for trimming single-page images.
        let firstPageUsedHeight: CGFloat
        let pageSize: CGSize
    }

    /// A4 where the metric system is used, US Letter elsewhere.
    static var pageSize: CGSize {
        Locale.current.measurementSystem == .metric ? CGSize(width: 595, height: 842) : CGSize(width: 612, height: 792)
    }

    static func render(_ text: NSAttributedString, pageSize: CGSize = pageSize) throws -> Result {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let textSize = CGSize(width: pageSize.width - margin * 2, height: pageSize.height - margin * 2)

        var containers: [NSTextContainer] = []
        repeat {
            let container = NSTextContainer(size: textSize)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            containers.append(container)
            _ = layout.glyphRange(for: container)
        } while NSMaxRange(layout.glyphRange(for: containers.last!)) < layout.numberOfGlyphs && containers.count < maxPages

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw DocumentError.renderFailed
        }
        for container in containers {
            context.beginPDFPage(nil)
            context.saveGState()
            context.translateBy(x: 0, y: pageSize.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let range = layout.glyphRange(for: container)
            let origin = CGPoint(x: margin, y: margin)
            layout.drawBackground(forGlyphRange: range, at: origin)
            layout.drawGlyphs(forGlyphRange: range, at: origin)
            NSGraphicsContext.restoreGraphicsState()
            context.restoreGState()
            context.endPDFPage()
        }
        context.closePDF()
        let used = containers.first.map { layout.usedRect(for: $0).height } ?? 0
        return Result(pdf: data as Data, pageCount: containers.count, firstPageUsedHeight: used, pageSize: pageSize)
    }
}
