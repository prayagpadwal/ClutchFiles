import XCTest
@testable import ClutchFilesCore

final class ImageCropperTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func test_cropsExactRegionFromTopLeftCoordinates() throws {
        // Red 100x80 image with a blue 20x20 patch at (10,10).
        let image = TestImages.cgImage(width: 100, height: 80, patch: (CGRect(x: 10, y: 10, width: 20, height: 20), (0, 0, 1)))
        let source = try TestImages.write(image, to: dir.appendingPathComponent("a.png"))
        let output = try ImageCropper.crop(source, to: CGRect(x: 10, y: 10, width: 20, height: 20))
        let out = try TestImages.load(output)
        XCTAssertEqual(out.width, 20)
        XCTAssertEqual(out.height, 20)
        XCTAssertGreaterThan(TestImages.pixel(out, x: 10, y: 10).b, 200)
        XCTAssertEqual(output.lastPathComponent, "a cropped.png")
    }

    func test_clampsRectToImageBounds() throws {
        let source = try TestImages.write(TestImages.cgImage(width: 50, height: 50), to: dir.appendingPathComponent("b.png"))
        let out = try TestImages.load(try ImageCropper.crop(source, to: CGRect(x: 40, y: 40, width: 100, height: 100)))
        XCTAssertEqual(out.width, 10)
        XCTAssertEqual(out.height, 10)
    }

    func test_throwsForRectOutsideImage() throws {
        let source = try TestImages.write(TestImages.cgImage(width: 50, height: 50), to: dir.appendingPathComponent("c.png"))
        XCTAssertThrowsError(try ImageCropper.crop(source, to: CGRect(x: 60, y: 60, width: 10, height: 10))) {
            XCTAssertEqual($0 as? ImageEditError, .emptySelection)
        }
    }

    func test_resizesToExactOutputDimensions() throws {
        let source = try TestImages.write(TestImages.cgImage(width: 100, height: 100), to: dir.appendingPathComponent("d.png"))
        let out = try TestImages.load(try ImageCropper.crop(source, to: CGRect(x: 0, y: 0, width: 100, height: 50),
                                                            outputSize: CGSize(width: 400, height: 200)))
        XCTAssertEqual(out.width, 400)
        XCTAssertEqual(out.height, 200)
    }

    func test_cropUsesUprightOrientation() throws {
        // Stored 80x60 but EXIF says rotate 90°: user sees 60x80.
        let source = try TestImages.write(TestImages.cgImage(width: 80, height: 60), to: dir.appendingPathComponent("r.jpg"),
                                          type: .jpeg, properties: [kCGImagePropertyOrientation: 6])
        let output = try ImageCropper.crop(source, to: CGRect(x: 0, y: 0, width: 60, height: 80))
        let out = try TestImages.load(output)
        XCTAssertEqual(out.width, 60)
        XCTAssertEqual(out.height, 80)
        XCTAssertEqual(try TestImages.properties(output)[kCGImagePropertyOrientation] as? Int ?? 1, 1)
    }
}
