import CoreGraphics
import XCTest
@testable import ClutchFilesCore

final class BackgroundRemoverTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        guard BackgroundRemover.isAvailable else { throw XCTSkip("needs macOS 14") }
        dir = try TestImages.makeDirectory()
    }

    override func tearDownWithError() throws { if let dir { try? FileManager.default.removeItem(at: dir) } }

    /// A red ball on a pale wall, stored sideways like a phone photo.
    private func ballPhoto(orientation: Int = 1) throws -> URL {
        let ctx = try Canvas.make(width: 600, height: 400)
        ctx.setFillColor(CGColor(red: 0.85, green: 0.9, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        ctx.setFillColor(CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 200, y: 100, width: 200, height: 200))
        let props: [CFString: Any] = orientation == 1 ? [:] : [kCGImagePropertyOrientation: orientation]
        return try TestImages.write(try Canvas.image(from: ctx), to: dir.appendingPathComponent("ball.jpg"), type: .jpeg, properties: props)
    }

    func testCutoutKeepsTheSubjectAndClearsTheBackground() throws {
        let photo = try ballPhoto(orientation: 6)
        let output = try BackgroundRemover.save(photo)
        XCTAssertEqual(output.lastPathComponent, "ball no background.png")
        let image = try TestImages.load(output)
        XCTAssertEqual(image.width, 400, "upright, like every other output")
        XCTAssertEqual(image.height, 600)
        XCTAssertGreaterThan(TestImages.pixel(image, x: 200, y: 300).a, 240, "subject kept")
        XCTAssertLessThan(TestImages.pixel(image, x: 10, y: 10).a, 15, "background removed")
    }

    func testOnWhiteMakesAPlainBackground() throws {
        let source = try SourceImage.load(try ballPhoto())
        let image = try BackgroundRemover.onColor(source.image, .white)
        let corner = TestImages.pixel(image, x: 5, y: 5)
        XCTAssertEqual([corner.r, corner.g, corner.b, corner.a], [255, 255, 255, 255])
        XCTAssertGreaterThan(TestImages.pixel(image, x: 300, y: 200).r, 180)
    }

    func testPhotoWithNothingToLiftSaysSo() throws {
        let plain = try TestImages.write(TestImages.cgImage(width: 300, height: 200, fill: (0.5, 0.5, 0.5, 1)),
                                         to: dir.appendingPathComponent("wall.png"))
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try BackgroundRemover.save(plain)) { error in
            XCTAssertEqual(error as? BackgroundRemover.Failure, .noSubject)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }
}
