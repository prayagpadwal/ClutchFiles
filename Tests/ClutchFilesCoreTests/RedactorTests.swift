import XCTest
@testable import ClutchFilesCore

final class RedactorTests: XCTestCase {
    func test_solidRedactionCoversRegionOnly() throws {
        let image = TestImages.cgImage(width: 100, height: 100, fill: (1, 1, 1, 1))
        let out = try Redactor.apply([Redaction(rect: CGRect(x: 10, y: 10, width: 30, height: 30), style: .solid(.black))], to: image)
        XCTAssertLessThan(TestImages.brightness(out, x: 20, y: 20), 10)
        XCTAssertGreaterThan(TestImages.brightness(out, x: 80, y: 80), 245)
    }

    func test_blurAndPixelateChangeSharpDetail() throws {
        // Checkerboard-ish: a small black patch inside a white region.
        let image = TestImages.cgImage(width: 100, height: 100, fill: (1, 1, 1, 1),
                                       patch: (CGRect(x: 45, y: 45, width: 10, height: 10), (0, 0, 0)))
        for style in [RedactionStyle.blur, .pixelate] {
            let out = try Redactor.apply([Redaction(rect: CGRect(x: 20, y: 20, width: 60, height: 60), style: style)], to: image)
            XCTAssertGreaterThan(TestImages.brightness(out, x: 50, y: 50), 40, "\(style) should smear the black patch")
            XCTAssertGreaterThan(TestImages.brightness(out, x: 95, y: 95), 245, "\(style) must not touch outside")
        }
    }

    func test_convertsVisionNormalizedBoxToTopLeftPixels() {
        let rect = Redactor.pixelRect(fromNormalized: CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.2),
                                      imageSize: CGSize(width: 1000, height: 500), padding: 0)
        XCTAssertEqual(rect.minX, 100, accuracy: 0.01)
        XCTAssertEqual(rect.minY, 50, accuracy: 0.01)
        XCTAssertEqual(rect.width, 200, accuracy: 0.01)
        XCTAssertEqual(rect.height, 100, accuracy: 0.01)
    }

    func test_paddingGrowsBoxButStaysInsideImage() {
        let rect = Redactor.pixelRect(fromNormalized: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                                      imageSize: CGSize(width: 100, height: 100), padding: 0.2)
        XCTAssertEqual(rect.minX, 0)
        XCTAssertGreaterThan(rect.width, 50)
        XCTAssertLessThanOrEqual(rect.maxY, 100)
    }

    func test_detectsRenderedText() throws {
        let annotated = try AnnotationRenderer.render(
            [Annotation(shape: .text("SECRET 1234", origin: CGPoint(x: 40, y: 80), fontSize: 72), color: .black, lineWidth: 1)],
            on: TestImages.cgImage(width: 800, height: 300, fill: (1, 1, 1, 1)))
        let boxes = try Redactor.detectText(in: annotated)
        XCTAssertFalse(boxes.isEmpty)
        XCTAssertTrue(boxes.contains { $0.intersects(CGRect(x: 40, y: 80, width: 500, height: 90)) })
    }

    func test_faceDetectionOnBlankImageFindsNothing() throws {
        XCTAssertTrue(try Redactor.detectFaces(in: TestImages.cgImage(width: 200, height: 200, fill: (1, 1, 1, 1))).isEmpty)
    }
}
