import AppKit
import CoreGraphics

/// Shapes in image pixel coordinates (top-left origin).
public enum AnnotationShape: Equatable, Sendable {
    case arrow(from: CGPoint, to: CGPoint)
    case line(from: CGPoint, to: CGPoint)
    case rectangle(CGRect)
    case ellipse(CGRect)
    case highlight(CGRect)
    case text(String, origin: CGPoint, fontSize: CGFloat)
    case callout(number: Int, center: CGPoint, radius: CGFloat)
    case freehand([CGPoint])
}

public struct Annotation: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var shape: AnnotationShape
    public var color: RGBAColor
    public var lineWidth: CGFloat

    public init(id: UUID = UUID(), shape: AnnotationShape, color: RGBAColor, lineWidth: CGFloat) {
        self.id = id
        self.shape = shape
        self.color = color
        self.lineWidth = lineWidth
    }
}

/// Burns annotations into a copy of an image.
public enum AnnotationRenderer {
    static let highlightAlpha: CGFloat = 0.35
    static let arrowHeadAngle: CGFloat = .pi / 7

    public static func render(_ annotations: [Annotation], on image: CGImage) throws -> CGImage {
        let context = try Canvas.make(width: image.width, height: image.height)
        Canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), context: context)
        for annotation in annotations {
            draw(annotation, in: context)
        }
        return try Canvas.image(from: context)
    }

    static func draw(_ annotation: Annotation, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(annotation.color.cgColor)
        context.setFillColor(annotation.color.cgColor)
        context.setLineWidth(annotation.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.shape {
        case .arrow(let from, let to):
            strokeLine(from, to, in: context)
            fillArrowHead(from: from, to: to, size: max(annotation.lineWidth * 4, 12), in: context)
        case .line(let from, let to):
            strokeLine(from, to, in: context)
        case .rectangle(let rect):
            context.stroke(rect)
        case .ellipse(let rect):
            context.strokeEllipse(in: rect)
        case .highlight(let rect):
            context.setFillColor(annotation.color.withAlpha(highlightAlpha).cgColor)
            context.fill(rect)
        case .text(let string, let origin, let fontSize):
            drawText(string, at: origin, size: fontSize, color: annotation.color, in: context)
        case .callout(let number, let center, let radius):
            drawCallout(number, center: center, radius: radius, color: annotation.color, in: context)
        case .freehand(let points):
            guard let first = points.first else { return }
            context.move(to: first)
            points.dropFirst().forEach { context.addLine(to: $0) }
            context.strokePath()
        }
    }

    private static func strokeLine(_ a: CGPoint, _ b: CGPoint, in context: CGContext) {
        context.move(to: a)
        context.addLine(to: b)
        context.strokePath()
    }

    private static func fillArrowHead(from: CGPoint, to: CGPoint, size: CGFloat, in context: CGContext) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let left = CGPoint(x: to.x - size * cos(angle - arrowHeadAngle), y: to.y - size * sin(angle - arrowHeadAngle))
        let right = CGPoint(x: to.x - size * cos(angle + arrowHeadAngle), y: to.y - size * sin(angle + arrowHeadAngle))
        context.move(to: to)
        context.addLine(to: left)
        context.addLine(to: right)
        context.closePath()
        context.fillPath()
    }

    private static func drawCallout(_ number: Int, center: CGPoint, radius: CGFloat, color: RGBAColor, in context: CGContext) {
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        let label = "\(number)" as NSString
        let font = NSFont.systemFont(ofSize: radius * 1.1, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let size = label.size(withAttributes: attributes)
        withFlippedGraphics(context) {
            label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attributes)
        }
    }

    private static func drawText(_ string: String, at origin: CGPoint, size: CGFloat, color: RGBAColor, in context: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor(cgColor: color.cgColor) ?? .black,
        ]
        withFlippedGraphics(context) {
            (string as NSString).draw(at: origin, withAttributes: attributes)
        }
    }

    /// AppKit text drawing in our top-left (flipped) canvas.
    private static func withFlippedGraphics(_ context: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }
}
