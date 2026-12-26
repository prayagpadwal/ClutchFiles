import AppKit

/// The menu-bar icon: the app icon's wheel of six slices around a file, in brushed silver.
/// Light silver on a dark menu bar, graphite on a light one; the top-right slice is lit,
/// as in the app icon.
enum MenuBarGlyph {
    static let size = NSSize(width: 18, height: 18)
    private static let center = CGPoint(x: 9, y: 9)
    private static let outerRadius: CGFloat = 8.4
    private static let innerRadius: CGFloat = 5.1
    private static let sliceCount = 6
    /// Slices are centred every 60°; this one (top right) is lit.
    private static let litSliceCenter: CGFloat = 60
    private static let gap: CGFloat = 1.3

    private struct Palette {
        let top: NSColor, bottom: NSColor, lit: NSColor, file: NSColor
    }

    private static let onDark = Palette(top: NSColor(white: 0.96, alpha: 1), bottom: NSColor(white: 0.66, alpha: 1),
                                        lit: .white, file: NSColor(white: 0.97, alpha: 1))
    private static let onLight = Palette(top: NSColor(white: 0.42, alpha: 1), bottom: NSColor(white: 0.16, alpha: 1),
                                         lit: NSColor(white: 0.05, alpha: 1), file: NSColor(white: 0.1, alpha: 1))

    static func image() -> NSImage {
        // Drawn on demand, so it follows the menu bar between light and dark.
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            draw(in: context, palette: isDark ? onDark : onLight)
            return true
        }
        image.accessibilityDescription = "ClutchFiles"
        return image
    }

    private static func draw(in context: CGContext, palette: Palette) {
        let silver = NSGradient(colors: [palette.top, palette.bottom])!
        for index in 0..<sliceCount {
            let middle = litSliceCenter - CGFloat(index) * 360 / CGFloat(sliceCount)
            let slice = slicePath(centeredOn: middle)
            if index == 0 {
                palette.lit.setFill()
                slice.fill()
            } else {
                silver.draw(in: slice, angle: -90)
            }
        }
        cutGaps(in: context)
        drawFile(palette.file)
    }

    private static func slicePath(centeredOn middle: CGFloat) -> NSBezierPath {
        let half = 180 / CGFloat(sliceCount)
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: outerRadius, startAngle: middle - half, endAngle: middle + half)
        path.appendArc(withCenter: center, radius: innerRadius, startAngle: middle + half, endAngle: middle - half, clockwise: true)
        path.close()
        return path
    }

    /// Even-width gaps between slices (a gap of constant angle would widen toward the rim).
    private static func cutGaps(in context: CGContext) {
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineWidth(gap)
        for index in 0..<sliceCount {
            let angle = (litSliceCenter + 180 / CGFloat(sliceCount) - CGFloat(index) * 360 / CGFloat(sliceCount)) * .pi / 180
            context.move(to: center)
            context.addLine(to: CGPoint(x: center.x + cos(angle) * (outerRadius + 1), y: center.y + sin(angle) * (outerRadius + 1)))
        }
        context.strokePath()
        context.restoreGState()
    }

    private static func drawFile(_ color: NSColor) {
        let width: CGFloat = 4.4, height: CGFloat = 5.4, fold: CGFloat = 1.6
        let origin = CGPoint(x: center.x - width / 2, y: center.y - height / 2)
        let file = NSBezierPath()
        file.move(to: origin)
        file.line(to: CGPoint(x: origin.x + width, y: origin.y))
        file.line(to: CGPoint(x: origin.x + width, y: origin.y + height - fold))
        file.line(to: CGPoint(x: origin.x + width - fold, y: origin.y + height))
        file.line(to: CGPoint(x: origin.x, y: origin.y + height))
        file.close()
        color.setFill()
        file.fill()
    }
}
