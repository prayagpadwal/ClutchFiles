import CoreGraphics

/// Maps points (relative to the wheel center, AppKit y-up) to slices.
/// Slice 0 is centered at 12 o'clock; indices increase clockwise.
public struct WheelGeometry: Sendable {
    public let sliceCount: Int
    public let innerRadius: CGFloat
    public let outerRadius: CGFloat

    public init(sliceCount: Int, innerRadius: CGFloat, outerRadius: CGFloat) {
        self.sliceCount = sliceCount
        self.innerRadius = innerRadius
        self.outerRadius = outerRadius
    }

    public var sliceWidth: CGFloat { sliceCount > 0 ? 2 * .pi / CGFloat(sliceCount) : 0 }

    public func sliceIndex(at point: CGPoint) -> Int? {
        guard sliceCount > 0 else { return nil }
        let distance = hypot(point.x, point.y)
        guard distance >= innerRadius, distance <= outerRadius else { return nil }

        // Clockwise angle from 12 o'clock, shifted half a slice so slice 0 straddles the top.
        let clockwiseFromTop = CGFloat.pi / 2 - atan2(point.y, point.x)
        let shifted = (clockwiseFromTop + sliceWidth / 2).truncatingRemainder(dividingBy: 2 * .pi)
        let normalized = shifted < 0 ? shifted + 2 * .pi : shifted
        return min(Int(normalized / sliceWidth), sliceCount - 1)
    }

    /// Standard math angle (radians, counter-clockwise from 3 o'clock) of a slice's center.
    public func centerAngle(of index: Int) -> CGFloat {
        CGFloat.pi / 2 - CGFloat(index) * sliceWidth
    }
}
