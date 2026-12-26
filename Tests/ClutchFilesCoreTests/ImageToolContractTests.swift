import CoreGraphics
import ImageIO
import XCTest
@testable import ClutchFilesCore

/// Crop, Edit, Redact and Metadata × every corpus photo: upright, right type, original untouched.
final class ImageToolContractTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func check(_ tool: String, _ photo: Corpus.Photo, expectedSize: CGSize? = nil,
                       _ work: (URL) throws -> URL) throws {
        let name = "\(tool) \(photo.url.lastPathComponent)"
        let before = try Contract.sha256(photo.url)
        let output = try work(photo.url)
        XCTAssertEqual(try Contract.sha256(photo.url), before, "\(name): original changed")
        XCTAssertEqual(output.deletingLastPathComponent().standardizedFileURL, dir.standardizedFileURL, name)
        let format = try XCTUnwrap(ImageFormat(detecting: output), name)
        XCTAssertTrue(format.isWritable, name)
        try Contract.assertUprightImage(output, format: format, matches: photo.url,
                                        uprightSize: expectedSize ?? photo.uprightSize, context: name)
    }

    func testFullFrameCropKeepsThePicture() throws {
        for photo in try Corpus.photos(in: dir) {
            try check("crop", photo) { try ImageCropper.crop($0, to: CGRect(origin: .zero, size: photo.uprightSize)) }
        }
    }

    func testNeutralEditKeepsThePicture() throws {
        for photo in try Corpus.photos(in: dir) {
            try check("edit", photo) { try PhotoEditor.save($0, with: PhotoAdjustments()) }
        }
    }

    func testRedactWithNoBoxesKeepsThePicture() throws {
        for photo in try Corpus.photos(in: dir) {
            try check("redact", photo) { try Redactor.save($0, redactions: []) }
        }
    }

    /// Metadata edits keep the stored pixels, so check what a viewer shows rather than raw pixels.
    func testRemovingAllMetadataStillDisplaysTheSamePicture() throws {
        for photo in try Corpus.photos(in: dir) {
            let name = photo.url.lastPathComponent
            let output = try MetadataEditor.apply(MetadataChanges(removeAll: true), to: photo.url)
            let shown = try SourceImage.load(output).image, original = try SourceImage.load(photo.url).image
            XCTAssertEqual(CGSize(width: shown.width, height: shown.height), photo.uprightSize, name)
            XCTAssertFalse(try MetadataEditor.hasLocation(output), name)
            let x = shown.width / 4, y = shown.height / 4
            let got = Contract.shownPixel(shown, x: x, y: y), want = Contract.shownPixel(original, x: x, y: y)
            XCTAssertLessThan(max(abs(got.r - want.r), abs(got.g - want.g), abs(got.b - want.b)), 48, name)
        }
    }
}
