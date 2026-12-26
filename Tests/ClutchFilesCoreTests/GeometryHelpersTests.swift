import XCTest
@testable import ClutchFilesCore

final class AspectRatioTests: XCTestCase {
    func test_largestCenteredRectForSquareInLandscape() {
        let rect = AspectRatio.square.largestRect(in: CGSize(width: 400, height: 200))
        XCTAssertEqual(rect, CGRect(x: 100, y: 0, width: 200, height: 200))
    }

    func test_largestCenteredRectForWideInPortrait() {
        let rect = AspectRatio(width: 16, height: 9).largestRect(in: CGSize(width: 160, height: 400))
        XCTAssertEqual(rect.width, 160, accuracy: 0.01)
        XCTAssertEqual(rect.height, 90, accuracy: 0.01)
        XCTAssertEqual(rect.midY, 200, accuracy: 0.01)
    }

    func test_presetsAreNamedAndPositive() {
        for preset in AspectRatio.presets {
            XCTAssertGreaterThan(preset.width, 0)
            XCTAssertGreaterThan(preset.height, 0)
            XCTAssertFalse(preset.label.isEmpty)
        }
    }
}

final class FittedImageGeometryTests: XCTestCase {
    private let geometry = FittedImageGeometry(imageSize: CGSize(width: 2000, height: 1000),
                                               containerSize: CGSize(width: 400, height: 400))

    func test_fitsImageCenteredInContainer() {
        XCTAssertEqual(geometry.displayRect, CGRect(x: 0, y: 100, width: 400, height: 200))
        XCTAssertEqual(geometry.scale, 0.2, accuracy: 0.0001)
    }

    func test_convertsViewPointsToImagePixelsAndBack() {
        XCTAssertEqual(geometry.imagePoint(fromView: CGPoint(x: 200, y: 200)), CGPoint(x: 1000, y: 500))
        XCTAssertEqual(geometry.viewRect(fromImage: CGRect(x: 0, y: 0, width: 1000, height: 500)),
                       CGRect(x: 0, y: 100, width: 200, height: 100))
    }

    func test_clampsPointsOutsideTheImage() {
        XCTAssertEqual(geometry.imagePoint(fromView: CGPoint(x: -50, y: 5)), CGPoint(x: 0, y: 0))
        XCTAssertEqual(geometry.imagePoint(fromView: CGPoint(x: 999, y: 999)), CGPoint(x: 2000, y: 1000))
    }

    func test_imageRectFromViewNormalizesDragDirection() {
        let rect = geometry.imageRect(fromViewPoint: CGPoint(x: 200, y: 200), to: CGPoint(x: 100, y: 150))
        XCTAssertEqual(rect, CGRect(x: 500, y: 250, width: 500, height: 250))
    }

    func test_zeroSizedContainerDoesNotCrash() {
        let empty = FittedImageGeometry(imageSize: CGSize(width: 10, height: 10), containerSize: .zero)
        XCTAssertEqual(empty.scale, 0)
        XCTAssertEqual(empty.imagePoint(fromView: CGPoint(x: 5, y: 5)), .zero)
    }
}
