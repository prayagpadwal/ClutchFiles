import XCTest
@testable import ClutchFilesCore

/// C5 + C6 + C8 for image Compress: never bigger, target met or explained, batches keep going.
final class CompressContractTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func smallJPEG(_ name: String = "small.jpg") throws -> URL {
        let url = dir.appendingPathComponent(name)
        try ImageEncoder.encode(Corpus.quadrantImage(width: 300, height: 200), as: .jpg, quality: 0.2).write(to: url)
        return url
    }

    func testNeverWritesAFileBiggerThanTheOriginal() throws {
        let source = try smallJPEG()
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try ImageCompressor.compress(source, options: .init(target: .quality(0.95)))) { error in
            XCTAssertEqual(error as? CompressionFailure, .alreadySmall)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }

    func testFileAlreadyUnderTheTargetIsLeftAlone() throws {
        let source = try smallJPEG()
        XCTAssertThrowsError(try ImageCompressor.compress(source, options: .init(target: .maxBytes(5_000_000)))) { error in
            XCTAssertEqual(error as? CompressionFailure, .alreadyFits(limit: 5_000_000))
        }
    }

    func testResizeStillHappensWhenTheFileAlreadyFits() throws {
        let source = try TestImages.write(TestImages.noisyImage(width: 400, height: 400), to: dir.appendingPathComponent("n.png"))
        let result = try ImageCompressor.compress(source, options: .init(target: .maxBytes(50_000_000), maxDimension: 100))
        XCTAssertEqual(try TestImages.load(result.url).width, 100)
    }

    func testUnreachableTargetFailsWithTheSmallestPossibleSize() throws {
        let source = try TestImages.write(TestImages.noisyImage(width: 40, height: 40), to: dir.appendingPathComponent("n.png"))
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try ImageCompressor.compress(source, options: .init(target: .maxBytes(50)))) { error in
            guard case .cannotReach(let limit, let smallest) = error as? CompressionFailure else { return XCTFail("\(error)") }
            XCTAssertEqual(limit, 50)
            XCTAssertGreaterThan(smallest, 50)
            XCTAssertTrue(error.localizedDescription.contains("50 bytes"), error.localizedDescription)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }

    func testBatchKeepsGoingAndExplainsEveryFile() throws {
        let good = try TestImages.write(TestImages.noisyImage(width: 300, height: 300), to: dir.appendingPathComponent("good.png"))
        let small = try smallJPEG()
        let broken = dir.appendingPathComponent("broken.jpg")
        try Data("nope".utf8).write(to: broken)

        let report = ImageCompressor.compress([good, small, broken], options: .init(target: .quality(0.6)))

        XCTAssertEqual(report.results.map { $0.url.lastPathComponent }, ["good compressed.jpg"])
        XCTAssertEqual(report.skipped.map(\.file), ["small.jpg"])
        XCTAssertEqual(report.failed.map(\.file), ["broken.jpg"])
        XCTAssertTrue(report.summary.contains("small.jpg"), report.summary)
        XCTAssertTrue(report.summary.contains("broken.jpg"), report.summary)
    }

    func testEveryCorpusPhotoCompressesUprightOrIsExplained() throws {
        for photo in try Corpus.photos(in: dir) {
            let name = photo.url.lastPathComponent
            let before = try Contract.sha256(photo.url)
            do {
                let result = try ImageCompressor.compress(photo.url, options: .init(target: .quality(0.6)))
                XCTAssertLessThan(result.compressedBytes, result.originalBytes, name)
                let format = try XCTUnwrap(ImageFormat(detecting: result.url), name)
                try Contract.assertUprightImage(result.url, format: format, matches: photo.url,
                                                uprightSize: photo.uprightSize, context: "compress \(name)")
            } catch let failure as CompressionFailure {
                XCTAssertEqual(failure, .alreadySmall, name)
            }
            XCTAssertEqual(try Contract.sha256(photo.url), before, "\(name): original changed")
        }
    }
}
