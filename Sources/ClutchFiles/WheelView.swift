import AppKit
import ClutchFilesCore

/// One slice of a wheel: a label and an optional SF Symbol drawn above it.
struct WheelItem {
    let title: String
    let symbolName: String?
}

/// The radial menu. It is a drag destination: hovering a slice highlights it, dropping picks it.
/// It draws on a frosted disc (see `WheelController`): slices separated by even gaps, no outlines,
/// and the hovered slice lit in the system accent colour, like the app icon.
final class WheelView: NSView {
    static let innerRadiusRatio: CGFloat = 0.32
    /// Space between the frosted disc's edge and the slices.
    static let rimInset: CGFloat = 8
    /// How far the hovered slice grows outwards.
    static let highlightGrowth: CGFloat = 4
    static let sliceGap: CGFloat = 5
    static let symbolSize: CGFloat = 17
    static let restingFill = NSColor.labelColor.withAlphaComponent(0.07)
    /// A neutral veil over the frosted glass, so bright colours behind the wheel don't tint it.
    static let glassTint = NSColor.windowBackgroundColor.withAlphaComponent(0.6)

    var onDrop: ((Int, [URL]) -> Void)?

    private let items: [WheelItem]
    private let centerTitle: String
    private let centerDetail: String
    private let geometry: WheelGeometry
    private var highlighted: Int? {
        didSet {
            guard highlighted != oldValue else { return }
            needsDisplay = true
            if highlighted != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
    }

    init(frame: NSRect, items: [WheelItem], centerTitle: String, centerDetail: String) {
        self.items = items
        self.centerTitle = centerTitle
        self.centerDetail = centerDetail
        let outer = min(frame.width, frame.height) / 2 - 2
        geometry = WheelGeometry(sliceCount: items.count, innerRadius: outer * Self.innerRadiusRatio, outerRadius: outer)
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Self.glassTint.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
        // Slices go in their own layer so the gaps can be cut out cleanly.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for index in items.indices { fillSlice(index) }
        cutGaps(in: context)
        context.endTransparencyLayer()
        for index in items.indices { drawLabel(index) }
        drawHub()
    }

    private func slicePath(_ index: Int) -> NSBezierPath {
        let half = geometry.sliceWidth / 2 * 180 / .pi
        let mid = geometry.centerAngle(of: index) * 180 / .pi
        let grows = index == highlighted ? Self.highlightGrowth : 0
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: geometry.outerRadius - Self.rimInset + grows, startAngle: mid - half, endAngle: mid + half)
        path.appendArc(withCenter: center, radius: geometry.innerRadius + Self.sliceGap / 2, startAngle: mid + half, endAngle: mid - half, clockwise: true)
        path.close()
        return path
    }

    private func fillSlice(_ index: Int) {
        (index == highlighted ? NSColor.controlAccentColor : Self.restingFill).setFill()
        slicePath(index).fill()
    }

    /// Even-width gaps between slices (a gap of constant angle would widen toward the rim).
    private func cutGaps(in context: CGContext) {
        guard items.count > 1 else { return }
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineWidth(Self.sliceGap)
        for index in items.indices {
            let edge = geometry.centerAngle(of: index) + geometry.sliceWidth / 2
            context.move(to: center)
            context.addLine(to: CGPoint(x: center.x + cos(edge) * geometry.outerRadius, y: center.y + sin(edge) * geometry.outerRadius))
        }
        context.strokePath()
        context.restoreGState()
    }

    private func drawLabel(_ index: Int) {
        let mid = geometry.centerAngle(of: index)
        let labelRadius = (geometry.innerRadius + geometry.outerRadius - Self.rimInset) / 2
        let labelCenter = CGPoint(x: center.x + cos(mid) * labelRadius, y: center.y + sin(mid) * labelRadius)
        let isHighlighted = index == highlighted
        let item = items[index]
        if let symbolName = item.symbolName {
            drawSymbol(symbolName, at: CGPoint(x: labelCenter.x, y: labelCenter.y + 9),
                       color: isHighlighted ? .white : .secondaryLabelColor)
            drawCentered(item.title, at: CGPoint(x: labelCenter.x, y: labelCenter.y - 11), size: 11, weight: .medium,
                         color: isHighlighted ? .white : .labelColor)
        } else {
            drawCentered(item.title, at: labelCenter, size: 14, weight: .medium, color: isHighlighted ? .white : .labelColor)
        }
    }

    /// The middle shows the file (name and size) and, while a slice is hovered, what dropping will do.
    private func drawHub() {
        let maxWidth = geometry.innerRadius * 1.7
        if let highlighted {
            drawCentered(items[highlighted].title, at: center, size: 13, weight: .semibold, color: .labelColor, maxWidth: maxWidth)
            return
        }
        guard !centerDetail.isEmpty else {
            return drawCentered(centerTitle, at: center, size: 12, weight: .medium, color: .labelColor, maxWidth: maxWidth)
        }
        drawCentered(centerTitle, at: CGPoint(x: center.x, y: center.y + 8), size: 12, weight: .medium, color: .labelColor, maxWidth: maxWidth)
        drawCentered(centerDetail, at: CGPoint(x: center.x, y: center.y - 9), size: 11, weight: .regular, color: .secondaryLabelColor, maxWidth: maxWidth)
    }

    private func drawSymbol(_ name: String, at point: CGPoint, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: Self.symbolSize, weight: .regular)
            .applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        image.draw(in: NSRect(x: point.x - image.size.width / 2, y: point.y - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }

    /// Draws one line of text centred on `point`, shortened in the middle ("Holiday…photo.jpg") if too wide.
    private func drawCentered(_ text: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight, color: NSColor,
                              maxWidth: CGFloat = .greatestFiniteMagnitude) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                         .foregroundColor: color, .paragraphStyle: style]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let width = min(textSize.width, maxWidth)
        (text as NSString).draw(in: NSRect(x: point.x - width / 2, y: point.y - textSize.height / 2, width: width, height: textSize.height),
                                withAttributes: attributes)
    }

    // MARK: Drag destination

    private func slice(for sender: NSDraggingInfo) -> Int? {
        let local = convert(sender.draggingLocation, from: nil)
        return geometry.sliceIndex(at: CGPoint(x: local.x - center.x, y: local.y - center.y))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = slice(for: sender)
        return highlighted == nil ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let index = slice(for: sender) else { return false }
        let urls = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        guard !urls.isEmpty else { return false }
        onDrop?(index, urls)
        return true
    }
}
