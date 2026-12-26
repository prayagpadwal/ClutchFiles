import XCTest
@testable import ClutchFilesCore

final class PhotoEditorTests: XCTestCase {
    private let gray = TestImages.cgImage(width: 40, height: 40, fill: (0.5, 0.5, 0.5, 1))

    func test_defaultAdjustmentsAreIdentity() throws {
        XCTAssertTrue(PhotoAdjustments().isIdentity)
        let out = try PhotoEditor.render(gray, with: PhotoAdjustments())
        XCTAssertEqual(TestImages.brightness(out, x: 20, y: 20), TestImages.brightness(gray, x: 20, y: 20), accuracy: 2)
    }

    func test_positiveExposureBrightens() throws {
        var adjustments = PhotoAdjustments()
        adjustments.exposure = 1
        let out = try PhotoEditor.render(gray, with: adjustments)
        XCTAssertGreaterThan(TestImages.brightness(out, x: 20, y: 20), TestImages.brightness(gray, x: 20, y: 20) + 30)
    }

    func test_zeroSaturationRemovesColor() throws {
        let red = TestImages.cgImage(width: 20, height: 20, fill: (0.9, 0.1, 0.1, 1))
        var adjustments = PhotoAdjustments()
        adjustments.saturation = 0
        let p = TestImages.pixel(try PhotoEditor.render(red, with: adjustments), x: 10, y: 10)
        XCTAssertEqual(p.r, p.g, accuracy: 4)
        XCTAssertEqual(p.g, p.b, accuracy: 4)
    }

    func test_vignetteDarkensCornersMoreThanCenter() throws {
        var adjustments = PhotoAdjustments()
        adjustments.vignette = 1
        let out = try PhotoEditor.render(TestImages.cgImage(width: 200, height: 200, fill: (0.8, 0.8, 0.8, 1)), with: adjustments)
        XCTAssertLessThan(TestImages.brightness(out, x: 2, y: 2), TestImages.brightness(out, x: 100, y: 100))
    }

    func test_outputKeepsSize() throws {
        var adjustments = PhotoAdjustments()
        adjustments.sharpness = 1
        adjustments.grain = 1
        adjustments.noiseReduction = 1
        adjustments.warmth = 0.5
        adjustments.dehaze = 0.5
        let out = try PhotoEditor.render(TestImages.cgImage(width: 64, height: 48), with: adjustments)
        XCTAssertEqual(out.width, 64)
        XCTAssertEqual(out.height, 48)
    }

    func test_savesEditedCopyNextToOriginal() throws {
        let dir = try TestImages.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = try TestImages.write(gray, to: dir.appendingPathComponent("g.png"))
        var adjustments = PhotoAdjustments()
        adjustments.contrast = 1.3
        let output = try PhotoEditor.save(source, with: adjustments)
        XCTAssertEqual(output.lastPathComponent, "g edited.png")
    }
}
