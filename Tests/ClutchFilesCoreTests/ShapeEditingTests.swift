import XCTest
@testable import ClutchFilesCore

final class ShapeEditingTests: XCTestCase {
    func test_boundsCoverEachShape() {
        XCTAssertEqual(AnnotationShape.rectangle(CGRect(x: 1, y: 2, width: 3, height: 4)).bounds, CGRect(x: 1, y: 2, width: 3, height: 4))
        XCTAssertEqual(AnnotationShape.arrow(from: CGPoint(x: 10, y: 50), to: CGPoint(x: 2, y: 5)).bounds,
                       CGRect(x: 2, y: 5, width: 8, height: 45))
        XCTAssertEqual(AnnotationShape.callout(number: 1, center: CGPoint(x: 10, y: 10), radius: 5).bounds,
                       CGRect(x: 5, y: 5, width: 10, height: 10))
        XCTAssertEqual(AnnotationShape.freehand([CGPoint(x: 0, y: 9), CGPoint(x: 4, y: 1)]).bounds,
                       CGRect(x: 0, y: 1, width: 4, height: 8))
    }

    func test_translatedMovesEveryPoint() {
        let moved = AnnotationShape.line(from: .zero, to: CGPoint(x: 5, y: 5)).translated(by: CGSize(width: 10, height: -2))
        XCTAssertEqual(moved, .line(from: CGPoint(x: 10, y: -2), to: CGPoint(x: 15, y: 3)))
        let text = AnnotationShape.text("a", origin: CGPoint(x: 1, y: 1), fontSize: 20).translated(by: CGSize(width: 1, height: 1))
        XCTAssertEqual(text, .text("a", origin: CGPoint(x: 2, y: 2), fontSize: 20))
    }

    func test_scaledScalesGeometryAndLineWidth() {
        let a = Annotation(shape: .ellipse(CGRect(x: 10, y: 10, width: 20, height: 20)), color: .red, lineWidth: 4)
        let s = a.scaled(by: 0.5)
        XCTAssertEqual(s.shape, .ellipse(CGRect(x: 5, y: 5, width: 10, height: 10)))
        XCTAssertEqual(s.lineWidth, 2)
        XCTAssertEqual(s.id, a.id)
    }

    func test_hitTestUsesPaddedBounds() {
        let a = Annotation(shape: .line(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 100, y: 50)), color: .red, lineWidth: 2)
        XCTAssertTrue(a.contains(CGPoint(x: 50, y: 55), tolerance: 8))
        XCTAssertFalse(a.contains(CGPoint(x: 50, y: 80), tolerance: 8))
    }

    func test_redactionScaled() {
        let r = Redaction(rect: CGRect(x: 10, y: 20, width: 30, height: 40), style: .blur).scaled(by: 2)
        XCTAssertEqual(r.rect, CGRect(x: 20, y: 40, width: 60, height: 80))
    }
}
