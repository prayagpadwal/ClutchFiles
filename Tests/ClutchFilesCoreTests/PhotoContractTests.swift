import Foundation
import XCTest
@testable import ClutchFilesCore

/// Every photo slice on the Shift wheel × every real-world photo shape must honor the Output Contract.
final class PhotoContractTests: XCTestCase {
    func testEveryPhotoConversionKeepsTheContract() throws {
        let dir = try TestImages.makeDirectory()
        for photo in try Corpus.photos(in: dir) {
            let formats = ConversionCatalog.choices(for: [photo.url]).compactMap { choice -> ImageFormat? in
                if case .image(let format) = choice { return format } else { return nil }
            }
            XCTAssertFalse(formats.isEmpty, "\(photo.url.lastPathComponent): no targets offered")
            for format in formats {
                let context = "\(photo.url.lastPathComponent) → \(format.label)"
                let before = try Contract.sha256(photo.url)
                let output = try ConversionExecutor.run(.image(format), on: photo.url)
                XCTAssertEqual(try Contract.sha256(photo.url), before, "\(context): original changed")
                XCTAssertEqual(output.deletingLastPathComponent().standardizedFileURL, dir.standardizedFileURL, context)
                XCTAssertNotEqual(output.standardizedFileURL, photo.url.standardizedFileURL, context)
                try Contract.assertUprightImage(output, format: format, matches: photo.url,
                                                uprightSize: photo.uprightSize, context: context)
            }
        }
    }

    func testFileWhoseExtensionLiesIsOfferedItsRealConversion() throws {
        let dir = try TestImages.makeDirectory()
        let disguised = dir.appendingPathComponent("saved from web.jpg")
        try Corpus.webpLossy.write(to: disguised)

        let choices = ConversionCatalog.choices(for: [disguised])
        XCTAssertTrue(choices.contains(.image(.jpg)), "a WebP named .jpg must be offered a real JPG")
        XCTAssertTrue(ConversionCatalog.needsWork(.image(.jpg), disguised))

        let output = try ConversionExecutor.run(.image(.jpg), on: disguised)
        XCTAssertEqual(output.lastPathComponent, "saved from web 2.jpg", "never overwrites the disguised original")
    }

    func testBrokenPhotosFailWithAReasonAndLeaveNothingBehind() throws {
        let dir = try TestImages.makeDirectory()
        for url in try Corpus.brokenPhotos(in: dir) {
            let before = try Contract.files(in: dir)
            XCTAssertThrowsError(try ConversionExecutor.run(.image(.png), on: url), url.lastPathComponent) { error in
                XCTAssertFalse(error.localizedDescription.isEmpty)
                XCTAssertFalse(error.localizedDescription.contains("ClutchFilesCore"), "\(error) leaks internals")
            }
            XCTAssertEqual(try Contract.files(in: dir), before, "\(url.lastPathComponent): left a file behind")
        }
    }

    func testConversionNeverOverwritesAnExistingFile() throws {
        let dir = try TestImages.makeDirectory()
        let source = try TestImages.write(Corpus.quadrantImage(width: 8, height: 8), to: dir.appendingPathComponent("a.png"))
        let decoy = dir.appendingPathComponent("a.jpg")
        try Data("keep me".utf8).write(to: decoy)

        let output = try ConversionExecutor.run(.image(.jpg), on: source)

        XCTAssertEqual(output.lastPathComponent, "a 2.jpg")
        XCTAssertEqual(try String(contentsOf: decoy, encoding: .utf8), "keep me")
    }
}
