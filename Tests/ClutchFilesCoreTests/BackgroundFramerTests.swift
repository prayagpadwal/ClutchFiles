import XCTest
@testable import ClutchFilesCore

final class BackgroundFramerTests: XCTestCase {
    private let photo = TestImages.cgImage(width: 400, height: 200, fill: (1, 0, 0, 1))

    func test_canvasAddsPaddingOnEverySide() {
        var options = FrameOptions()
        options.padding = 0.1 // 10% of longer side = 40px
        XCTAssertEqual(BackgroundFramer.canvasSize(for: CGSize(width: 400, height: 200), options: options),
                       CGSize(width: 480, height: 280))
    }

    func test_canvasExpandsToRequestedAspectRatio() {
        var options = FrameOptions()
        options.padding = 0
        options.aspectRatio = .square
        XCTAssertEqual(BackgroundFramer.canvasSize(for: CGSize(width: 400, height: 200), options: options),
                       CGSize(width: 400, height: 400))
    }

    func test_solidBackgroundFillsCornersAndPhotoStaysInCenter() throws {
        var options = FrameOptions()
        options.background = .solid(.blue)
        options.shadow = 0
        options.cornerRadius = 0
        let out = try BackgroundFramer.render(photo, options: options)
        XCTAssertGreaterThan(TestImages.pixel(out, x: 2, y: 2).b, 240)
        XCTAssertGreaterThan(TestImages.pixel(out, x: out.width / 2, y: out.height / 2).r, 240)
    }

    func test_gradientBackgroundDiffersAcrossCanvas() throws {
        var options = FrameOptions()
        options.background = .gradient(.black, .white)
        let out = try BackgroundFramer.render(photo, options: options)
        XCTAssertNotEqual(TestImages.brightness(out, x: 2, y: 2), TestImages.brightness(out, x: out.width - 3, y: out.height - 3))
    }

    func test_roundedCornersRevealBackground() throws {
        var options = FrameOptions()
        options.background = .solid(.white)
        options.padding = 0.1
        options.cornerRadius = 0.25
        options.shadow = 0
        let out = try BackgroundFramer.render(photo, options: options)
        // Photo's top-left corner pixel (40,40) is clipped away by the radius.
        XCTAssertGreaterThan(TestImages.pixel(out, x: 41, y: 41).g, 200)
    }

    func test_customAndBlurredBackgroundsRender() throws {
        var options = FrameOptions()
        options.background = .blurredPhoto
        XCTAssertNoThrow(try BackgroundFramer.render(photo, options: options))
        options.background = .customImage
        let bg = TestImages.cgImage(width: 50, height: 50, fill: (0, 1, 0, 1))
        options.shadow = 0
        let out = try BackgroundFramer.render(photo, options: options, customBackground: bg)
        XCTAssertGreaterThan(TestImages.pixel(out, x: 2, y: 2).g, 200)
    }
}
