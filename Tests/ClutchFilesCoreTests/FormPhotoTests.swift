import ImageIO
import XCTest
@testable import ClutchFilesCore

final class FormPhotoTests: XCTestCase {
    private let photo = TestImages.noisyImage(width: 1200, height: 1600)

    func test_outputHasExactDimensionsAndFitsUnderLimit() throws {
        let spec = FormPhotoSpec(width: 600, height: 600, maxBytes: 240_000)
        let result = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 200, width: 1200, height: 1200), spec: spec)
        XCTAssertLessThanOrEqual(result.data.count, 240_000)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(result.data as CFData, nil)!, 0, nil))
        XCTAssertEqual(image.width, 600)
        XCTAssertEqual(image.height, 600)
    }

    func test_tinyLimitLikeGovernmentSitesIsMet() throws {
        let spec = FormPhotoSpec(width: 300, height: 300, maxBytes: 25_000)
        let result = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 1200, height: 1200), spec: spec)
        XCTAssertLessThanOrEqual(result.data.count, 25_000)
    }

    func test_usesTheHighestQualityThatFits() throws {
        let tight = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 1200, height: 1200),
                                            spec: FormPhotoSpec(width: 300, height: 300, maxBytes: 20_000))
        let loose = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 1200, height: 1200),
                                            spec: FormPhotoSpec(width: 300, height: 300, maxBytes: 200_000))
        XCTAssertGreaterThan(loose.quality, tight.quality)
        XCTAssertGreaterThan(tight.data.count, 20_000 * 7 / 10, "should use most of the allowed budget")
    }

    func test_minimumSizeIsRespected() throws {
        // A flat color compresses to almost nothing; the minimum forces higher quality.
        let flat = TestImages.cgImage(width: 400, height: 400, fill: (0.3, 0.5, 0.7, 1))
        let spec = FormPhotoSpec(width: 400, height: 400, maxBytes: 100_000, minBytes: 4_000)
        let result = try? FormPhotoMaker.make(from: flat, crop: CGRect(x: 0, y: 0, width: 400, height: 400), spec: spec)
        if let result { XCTAssertGreaterThanOrEqual(result.data.count, 4_000) }
    }

    func test_reportsWhenRequirementsAreImpossible() {
        let spec = FormPhotoSpec(width: 4000, height: 4000, maxBytes: 2_000)
        XCTAssertThrowsError(try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 1200, height: 1200), spec: spec)) {
            guard case FormPhotoError.cannotFit(let smallest)? = $0 as? FormPhotoError else { return XCTFail("\($0)") }
            XCTAssertGreaterThan(smallest, 2_000)
        }
    }

    func test_minAboveMaxIsInvalid() {
        XCTAssertThrowsError(try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 100, height: 100),
                                                     spec: FormPhotoSpec(width: 100, height: 100, maxBytes: 10_000, minBytes: 20_000)))
    }

    func test_setsDPIAndStripsOtherMetadata() throws {
        let result = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 600, height: 600),
                                             spec: FormPhotoSpec(width: 200, height: 200, maxBytes: 50_000, dpi: 300))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(result.data as CFData, nil)!, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyDPIWidth] as? Int, 300)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
    }

    // MARK: Crop suggestion

    func test_cropIsCenteredOnFaceWithRequestedAspect() {
        let face = CGRect(x: 500, y: 400, width: 200, height: 260)
        let crop = FormPhotoMaker.suggestedCrop(imageSize: CGSize(width: 1200, height: 1600), face: face, aspect: 3.0 / 4.0)
        XCTAssertEqual(crop.width / crop.height, 0.75, accuracy: 0.01)
        XCTAssertEqual(crop.midX, face.midX, accuracy: 1)
        XCTAssertTrue(crop.contains(face))
        XCTAssertEqual(face.height / crop.height, FormPhotoMaker.faceHeightFraction, accuracy: 0.02)
    }

    func test_cropStaysInsideImageWhenFaceIsNearEdge() {
        let crop = FormPhotoMaker.suggestedCrop(imageSize: CGSize(width: 1000, height: 1000),
                                                face: CGRect(x: 0, y: 0, width: 300, height: 300), aspect: 1)
        XCTAssertGreaterThanOrEqual(crop.minX, 0)
        XCTAssertGreaterThanOrEqual(crop.minY, 0)
        XCTAssertLessThanOrEqual(crop.maxX, 1000)
        XCTAssertLessThanOrEqual(crop.maxY, 1000)
    }

    func test_withoutFaceUsesLargestCenteredCrop() {
        let crop = FormPhotoMaker.suggestedCrop(imageSize: CGSize(width: 1200, height: 800), face: nil, aspect: 1)
        XCTAssertEqual(crop, CGRect(x: 200, y: 0, width: 800, height: 800))
    }

    func test_presetsAreSane() {
        for preset in FormPhotoSpec.presets {
            XCTAssertGreaterThan(preset.spec.maxBytes, 0)
            XCTAssertLessThanOrEqual(preset.spec.minBytes ?? 0, preset.spec.maxBytes)
            XCTAssertFalse(preset.name.isEmpty)
            if let size = preset.spec.size { XCTAssertTrue(size.width > 0 && size.height > 0) }
        }
        XCTAssertEqual(Set(FormPhotoSpec.presets.map(\.name)).count, FormPhotoSpec.presets.count, "names are unique")
    }

    func test_presetsMatchPublishedRules() throws {
        let neet = try XCTUnwrap(FormPhotoSpec.presets.first { $0.name.hasPrefix("NEET") }).spec
        XCTAssertEqual(neet.size, PixelSize(width: 275, height: 354))
        XCTAssertEqual(neet.minBytes, 10_000)
        XCTAssertEqual(neet.maxBytes, 200_000)
        let passport = try XCTUnwrap(FormPhotoSpec.presets.first { $0.name.hasPrefix("Passport-size") }).spec
        XCTAssertEqual(passport.size, PixelSize(width: 413, height: 531)) // 3.5×4.5 cm at 300 DPI
        XCTAssertEqual(passport.minBytes, 20_000)
        XCTAssertEqual(passport.maxBytes, 50_000)
    }

    func test_centimetersToPixels() {
        XCTAssertEqual(PixelSize(centimetersWide: 3.5, high: 4.5, dpi: 300), PixelSize(width: 413, height: 531))
        XCTAssertEqual(PixelSize(centimetersWide: 6, high: 2, dpi: 300), PixelSize(width: 709, height: 236))
    }

    // MARK: Size-only mode ("compress to 20 KB")

    func test_sizeOnlyKeepsCropShapeAndFitsLimit() throws {
        let spec = FormPhotoSpec(size: nil, maxBytes: 20_000)
        let result = try FormPhotoMaker.make(from: photo, crop: CGRect(x: 0, y: 0, width: 1200, height: 1600), spec: spec)
        XCTAssertLessThanOrEqual(result.data.count, 20_000)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(result.data as CFData, nil)!, 0, nil))
        XCTAssertEqual(Double(image.width) / Double(image.height), 0.75, accuracy: 0.02)
        XCTAssertLessThan(image.width, 1200, "noisy 1200×1600 can't fit 20 KB without shrinking")
    }

    func test_sizeOnlyDoesNotShrinkWhenItAlreadyFits() throws {
        let flat = TestImages.cgImage(width: 800, height: 600, fill: (0.2, 0.4, 0.6, 1))
        let result = try FormPhotoMaker.make(from: flat, crop: CGRect(x: 0, y: 0, width: 800, height: 600),
                                             spec: FormPhotoSpec(size: nil, maxBytes: 200_000))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(result.data as CFData, nil)!, 0, nil))
        XCTAssertEqual(image.width, 800)
    }
}
