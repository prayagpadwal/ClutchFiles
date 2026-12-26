import XCTest
@testable import ClutchFilesCore

final class WheelGeometryTests: XCTestCase {
    private let wheel = WheelGeometry(sliceCount: 4, innerRadius: 40, outerRadius: 140)

    func test_sliceZeroIsAtTwelveOClockAndSlicesRunClockwise() {
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: 0, y: 100)), 0)  // up (AppKit y-up)
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: 100, y: 0)), 1)  // right
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: 0, y: -100)), 2) // down
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: -100, y: 0)), 3) // left
    }

    func test_returnsNilInsideCenterHubOrOutsideWheel() {
        XCTAssertNil(wheel.sliceIndex(at: CGPoint(x: 10, y: 10)))
        XCTAssertNil(wheel.sliceIndex(at: CGPoint(x: 0, y: 500)))
    }

    func test_returnsNilWhenWheelHasNoSlices() {
        let empty = WheelGeometry(sliceCount: 0, innerRadius: 40, outerRadius: 140)
        XCTAssertNil(empty.sliceIndex(at: CGPoint(x: 0, y: 100)))
    }

    func test_centerAngleOfSliceZeroPointsUp() {
        XCTAssertEqual(wheel.centerAngle(of: 0), .pi / 2, accuracy: 0.0001)
        XCTAssertEqual(wheel.centerAngle(of: 1), 0, accuracy: 0.0001)
    }
}
