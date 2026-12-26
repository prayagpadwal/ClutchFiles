import XCTest
@testable import ClutchFilesCore

final class ImageCompressorTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func noisyPNG(_ name: String = "photo.png", size: Int = 600) throws -> URL {
        try TestImages.write(TestImages.noisyImage(width: size, height: size), to: dir.appendingPathComponent(name))
    }

    func test_targetSizeIsRespected() throws {
        let source = try noisyPNG()
        let result = try ImageCompressor.compress(source, options: .init(target: .maxBytes(100_000)))
        XCTAssertLessThanOrEqual(result.compressedBytes, 100_000)
        XCTAssertEqual(try Data(contentsOf: result.url).count, result.compressedBytes)
        XCTAssertEqual(result.url.lastPathComponent, "photo compressed.jpg")
    }

    func test_tinyTargetDownscalesUntilItFits() throws {
        let source = try noisyPNG()
        let result = try ImageCompressor.compress(source, options: .init(target: .maxBytes(8_000)))
        XCTAssertLessThanOrEqual(result.compressedBytes, 8_000)
        XCTAssertLessThan(try TestImages.load(result.url).width, 600)
    }

    func test_percentTargetIsRelativeToOriginalSize() throws {
        let source = try noisyPNG()
        let result = try ImageCompressor.compress(source, options: .init(target: .percentOfOriginal(0.2)))
        XCTAssertLessThanOrEqual(Double(result.compressedBytes), Double(result.originalBytes) * 0.2)
        XCTAssertEqual(result.reductionPercent, 100 - Int((Double(result.compressedBytes) / Double(result.originalBytes) * 100).rounded()))
    }

    func test_lowerQualityGivesSmallerFile() throws {
        let source = try noisyPNG()
        let high = try ImageCompressor.compress(source, options: .init(target: .quality(0.9)))
        let low = try ImageCompressor.compress(source, options: .init(target: .quality(0.2)))
        XCTAssertLessThan(low.compressedBytes, high.compressedBytes)
    }

    func test_maxDimensionResizesKeepingAspect() throws {
        let image = TestImages.noisyImage(width: 800, height: 400)
        let source = try TestImages.write(image, to: dir.appendingPathComponent("wide.png"))
        let result = try ImageCompressor.compress(source, options: .init(target: .quality(0.8), maxDimension: 200))
        let out = try TestImages.load(result.url)
        XCTAssertEqual(out.width, 200)
        XCTAssertEqual(out.height, 100)
    }

    func test_maxDimensionNeverUpscales() throws {
        let source = try noisyPNG(size: 100)
        let result = try ImageCompressor.compress(source, options: .init(target: .quality(0.8), maxDimension: 5000))
        XCTAssertEqual(try TestImages.load(result.url).width, 100)
    }

    func test_heicStaysHeicOthersBecomeJpg() {
        XCTAssertEqual(ImageCompressor.outputFormat(for: .heic), .heic)
        XCTAssertEqual(ImageCompressor.outputFormat(for: .avif), .avif)
        XCTAssertEqual(ImageCompressor.outputFormat(for: .png), .jpg)
        XCTAssertEqual(ImageCompressor.outputFormat(for: .tiff), .jpg)
    }

    func test_keepsTransparentPNGAsPNGWhenAskedToPreserveTransparency() throws {
        let image = TestImages.cgImage(width: 50, height: 50, fill: (0, 0, 0, 0))
        let source = try TestImages.write(image, to: dir.appendingPathComponent("clear.png"))
        let result = try ImageCompressor.compress(source, options: .init(target: .quality(0.5), maxDimension: 20))
        XCTAssertEqual(result.url.pathExtension, "png")
    }

    func test_originalIsUntouched() throws {
        let source = try noisyPNG()
        let before = try Data(contentsOf: source)
        _ = try ImageCompressor.compress(source, options: .init(target: .quality(0.5)))
        XCTAssertEqual(try Data(contentsOf: source), before)
    }
}
