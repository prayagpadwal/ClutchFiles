import XCTest
@testable import ClutchFilesCore

final class AnnotationRendererTests: XCTestCase {
    private let white = TestImages.cgImage(width: 200, height: 200, fill: (1, 1, 1, 1))

    func test_rectangleStrokeDrawsOnEdgeNotInside() throws {
        let a = Annotation(shape: .rectangle(CGRect(x: 50, y: 50, width: 100, height: 100)), color: .red, lineWidth: 6)
        let out = try AnnotationRenderer.render([a], on: white)
        XCTAssertLessThan(TestImages.pixel(out, x: 50, y: 100).g, 60)    // left edge is red
        XCTAssertGreaterThan(TestImages.pixel(out, x: 100, y: 100).g, 240) // center untouched
    }

    func test_highlightTintsButKeepsContentVisible() throws {
        let a = Annotation(shape: .highlight(CGRect(x: 0, y: 0, width: 100, height: 100)), color: .yellow, lineWidth: 1)
        let p = TestImages.pixel(try AnnotationRenderer.render([a], on: white), x: 50, y: 50)
        XCTAssertLessThan(p.b, 240)
        XCTAssertGreaterThan(p.r, 200)
    }

    func test_arrowDrawsAlongItsPathFromTopLeftCoordinates() throws {
        let a = Annotation(shape: .arrow(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 180, y: 20)), color: .blue, lineWidth: 8)
        let out = try AnnotationRenderer.render([a], on: white)
        XCTAssertLessThan(TestImages.pixel(out, x: 100, y: 20).r, 60)
        XCTAssertGreaterThan(TestImages.pixel(out, x: 100, y: 180).r, 240)
    }

    func test_calloutFillsCircleWithColor() throws {
        let a = Annotation(shape: .callout(number: 3, center: CGPoint(x: 100, y: 100), radius: 30), color: .red, lineWidth: 1)
        let out = try AnnotationRenderer.render([a], on: white)
        let edge = TestImages.pixel(out, x: 100, y: 75)
        XCTAssertGreaterThan(edge.r, 200)
        XCTAssertLessThan(edge.g, 60)
    }

    func test_textIsDrawn() throws {
        let a = Annotation(shape: .text("HELLO", origin: CGPoint(x: 10, y: 10), fontSize: 60), color: .black, lineWidth: 1)
        let out = try AnnotationRenderer.render([a], on: white)
        var dark = 0
        for x in stride(from: 10, to: 190, by: 3) { for y in stride(from: 10, to: 80, by: 3) where TestImages.brightness(out, x: x, y: y) < 100 { dark += 1 } }
        XCTAssertGreaterThan(dark, 20)
    }

    func test_freehandAndEllipseRenderWithoutChangingSize() throws {
        let shapes: [AnnotationShape] = [.freehand([CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 80), CGPoint(x: 90, y: 20)]),
                                         .ellipse(CGRect(x: 20, y: 20, width: 80, height: 50)),
                                         .line(from: .zero, to: CGPoint(x: 200, y: 200))]
        let out = try AnnotationRenderer.render(shapes.map { Annotation(shape: $0, color: .green, lineWidth: 4) }, on: white)
        XCTAssertEqual(out.width, 200)
        XCTAssertEqual(out.height, 200)
    }

    func test_emptyListReturnsEquivalentImage() throws {
        let out = try AnnotationRenderer.render([], on: white)
        XCTAssertEqual(TestImages.brightness(out, x: 5, y: 5), 255, accuracy: 1)
    }
}
