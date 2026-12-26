import CoreGraphics

/// A width:height ratio used by crop and background canvases.
public struct AspectRatio: Equatable, Hashable, Sendable {
    public let width: CGFloat
    public let height: CGFloat

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public static let square = AspectRatio(width: 1, height: 1)
    public static let presets: [AspectRatio] = [
        .square, AspectRatio(width: 4, height: 3), AspectRatio(width: 3, height: 2), AspectRatio(width: 16, height: 9),
        AspectRatio(width: 3, height: 4), AspectRatio(width: 4, height: 5), AspectRatio(width: 9, height: 16),
    ]

    public var value: CGFloat { width / height }
    public var label: String { "\(Int(width)):\(Int(height))" }

    /// Largest rect of this ratio centered inside `size`.
    public func largestRect(in size: CGSize) -> CGRect {
        let fitted = size.width / size.height > value
            ? CGSize(width: size.height * value, height: size.height)
            : CGSize(width: size.width, height: size.width / value)
        return CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                      width: fitted.width, height: fitted.height)
    }
}

/// Maps between an aspect-fit image preview (top-left view coordinates) and image pixels.
public struct FittedImageGeometry: Equatable, Sendable {
    public let imageSize: CGSize
    public let containerSize: CGSize

    public init(imageSize: CGSize, containerSize: CGSize) {
        self.imageSize = imageSize
        self.containerSize = containerSize
    }

    public var scale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 0 }
        return max(0, min(containerSize.width / imageSize.width, containerSize.height / imageSize.height))
    }

    public var displayRect: CGRect {
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (containerSize.width - size.width) / 2, y: (containerSize.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    /// Image pixel under a view point, clamped to the image.
    public func imagePoint(fromView point: CGPoint) -> CGPoint {
        guard scale > 0 else { return .zero }
        let x = (point.x - displayRect.minX) / scale
        let y = (point.y - displayRect.minY) / scale
        return CGPoint(x: min(max(x, 0), imageSize.width), y: min(max(y, 0), imageSize.height))
    }

    public func viewPoint(fromImage point: CGPoint) -> CGPoint {
        CGPoint(x: displayRect.minX + point.x * scale, y: displayRect.minY + point.y * scale)
    }

    public func viewRect(fromImage rect: CGRect) -> CGRect {
        CGRect(origin: viewPoint(fromImage: rect.origin),
               size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }

    /// Image rect spanned by a drag between two view points, in either direction.
    public func imageRect(fromViewPoint a: CGPoint, to b: CGPoint) -> CGRect {
        let p = imagePoint(fromView: a), q = imagePoint(fromView: b)
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    }
}
