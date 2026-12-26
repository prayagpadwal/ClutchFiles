import CoreGraphics

public extension AnnotationShape {
    /// Smallest rect containing the shape's geometry (stroke width not included).
    var bounds: CGRect {
        switch self {
        case .arrow(let a, let b), .line(let a, let b):
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        case .rectangle(let r), .ellipse(let r), .highlight(let r):
            return r
        case .text(let string, let origin, let size):
            // Approximation good enough for hit-testing.
            return CGRect(x: origin.x, y: origin.y, width: CGFloat(string.count) * size * 0.6, height: size * 1.25)
        case .callout(_, let c, let r):
            return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        case .freehand(let points):
            guard let first = points.first else { return .null }
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
    }

    func translated(by delta: CGSize) -> AnnotationShape {
        mapped(point: { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }, length: { $0 })
    }

    func scaled(by factor: CGFloat) -> AnnotationShape {
        mapped(point: { CGPoint(x: $0.x * factor, y: $0.y * factor) }, length: { $0 * factor })
    }

    private func mapped(point p: (CGPoint) -> CGPoint, length l: (CGFloat) -> CGFloat) -> AnnotationShape {
        func rect(_ r: CGRect) -> CGRect { CGRect(origin: p(r.origin), size: CGSize(width: l(r.width), height: l(r.height))) }
        switch self {
        case .arrow(let a, let b): return .arrow(from: p(a), to: p(b))
        case .line(let a, let b): return .line(from: p(a), to: p(b))
        case .rectangle(let r): return .rectangle(rect(r))
        case .ellipse(let r): return .ellipse(rect(r))
        case .highlight(let r): return .highlight(rect(r))
        case .text(let s, let o, let size): return .text(s, origin: p(o), fontSize: l(size))
        case .callout(let n, let c, let r): return .callout(number: n, center: p(c), radius: l(r))
        case .freehand(let points): return .freehand(points.map(p))
        }
    }
}

public extension Annotation {
    func scaled(by factor: CGFloat) -> Annotation {
        Annotation(id: id, shape: shape.scaled(by: factor), color: color, lineWidth: lineWidth * factor)
    }

    func contains(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        shape.bounds.insetBy(dx: -tolerance - lineWidth / 2, dy: -tolerance - lineWidth / 2).contains(point)
    }
}

public extension Redaction {
    func scaled(by factor: CGFloat) -> Redaction {
        Redaction(id: id, rect: CGRect(x: rect.minX * factor, y: rect.minY * factor,
                                       width: rect.width * factor, height: rect.height * factor), style: style)
    }
}
