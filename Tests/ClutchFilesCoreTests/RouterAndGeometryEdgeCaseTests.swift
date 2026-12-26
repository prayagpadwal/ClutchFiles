import XCTest
@testable import ClutchFilesCore

final class RouterAndGeometryEdgeCaseTests: XCTestCase {
    func test_everyReadableSourceOffersEveryOtherWritableFormat() {
        for format in ImageFormat.readable {
            let targets = ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/a.\(format.fileExtension)")])
            XCTAssertEqual(Set(targets), Set(ImageFormat.writable).subtracting([format]), "\(format)")
        }
    }

    func test_pdfIsOfferedAsTargetButNotAcceptedAsInput() {
        XCTAssertTrue(ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/a.png")]).contains(.pdf))
        XCTAssertTrue(ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/a.pdf")]).isEmpty)
    }

    func test_webpIsAcceptedAsInputButNotOfferedAsTarget() {
        XCTAssertFalse(ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/a.webp")]).isEmpty)
        XCTAssertFalse(ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/a.png")]).contains(.webp))
    }

    func test_folderOffersNothing() {
        XCTAssertTrue(ConversionRouter.targets(for: [URL(fileURLWithPath: "/x/Folder", isDirectory: true)]).isEmpty)
    }

    func test_everyPointOnTheRingMapsToExactlyOneValidSlice() {
        for count in 1...8 {
            let wheel = WheelGeometry(sliceCount: count, innerRadius: 40, outerRadius: 140)
            for degree in stride(from: 0.0, to: 360.0, by: 0.5) {
                let angle = degree * .pi / 180
                let index = wheel.sliceIndex(at: CGPoint(x: cos(angle) * 90, y: sin(angle) * 90))
                XCTAssertNotNil(index)
                XCTAssertTrue((0..<count).contains(index!), "count \(count) degree \(degree)")
            }
        }
    }

    func test_sliceCenterAnglesMapBackToTheirOwnSlice() {
        let wheel = WheelGeometry(sliceCount: 5, innerRadius: 40, outerRadius: 140)
        for index in 0..<5 {
            let a = wheel.centerAngle(of: index)
            XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: cos(a) * 90, y: sin(a) * 90)), index)
        }
    }

    func test_ringBoundariesAreInclusive() {
        let wheel = WheelGeometry(sliceCount: 4, innerRadius: 40, outerRadius: 140)
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: 0, y: 40)), 0)
        XCTAssertEqual(wheel.sliceIndex(at: CGPoint(x: 0, y: 140)), 0)
        XCTAssertNil(wheel.sliceIndex(at: CGPoint(x: 0, y: 140.5)))
    }
}
