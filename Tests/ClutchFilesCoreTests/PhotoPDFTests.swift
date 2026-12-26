import PDFKit
import XCTest
@testable import ClutchFilesCore

final class PhotoPDFTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testSeveralPhotosAreOfferedAsOnePDF() throws {
        let a = try TestImages.write(Corpus.quadrantImage(width: 8, height: 8), to: dir.appendingPathComponent("a.png"))
        let b = try TestImages.write(Corpus.quadrantImage(width: 8, height: 8), to: dir.appendingPathComponent("b.jpg"), type: .jpeg)
        XCTAssertTrue(ConversionCatalog.choices(for: [a, b]).contains(.combinedPDF))
        XCTAssertFalse(ConversionCatalog.choices(for: [a, b]).contains(.image(.pdf)))
        XCTAssertTrue(ConversionCatalog.choices(for: [a]).contains(.image(.pdf)))
    }

    func testCombinesInOrderUprightWithPrintablePages() throws {
        let photos = try Corpus.photos(in: dir).filter {
            ["phone portrait.jpg", "panorama.jpg", "dot.png", "transparent.png"].contains($0.url.lastPathComponent)
        }
        let pdf = try ConversionExecutor.runCombined(.combinedPDF, on: photos.map(\.url))
        XCTAssertEqual(pdf.lastPathComponent, "Photos.pdf")
        let document = try XCTUnwrap(CGPDFDocument(pdf as CFURL))
        XCTAssertEqual(document.numberOfPages, photos.count)
        for (index, photo) in photos.enumerated() {
            let box = try XCTUnwrap(document.page(at: index + 1)).getBoxRect(.mediaBox)
            let expected = PhotoPDF.pageSize(for: photo.uprightSize)
            XCTAssertEqual(box.width, expected.width, accuracy: 0.5, photo.url.lastPathComponent)
            XCTAssertEqual(box.height, expected.height, accuracy: 0.5, photo.url.lastPathComponent)
            XCTAssertLessThanOrEqual(max(box.width, box.height), PhotoPDF.maxPageSide + 0.5)
        }
    }

    func testPhonePhotoMakesASmallPDF() throws {
        let photo = try TestImages.write(Corpus.quadrantImage(width: 4000, height: 3000), to: dir.appendingPathComponent("big.png"))
        let pdf = try ImageConverter.convert(photo, to: .pdf)
        let bytes = try XCTUnwrap(pdf.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        XCTAssertLessThan(bytes, 2_000_000, "photos must be stored as JPEG inside the PDF")
    }

    func testOneUnreadablePhotoStopsTheDocumentWithItsName() throws {
        let good = try TestImages.write(Corpus.quadrantImage(width: 8, height: 8), to: dir.appendingPathComponent("good.png"))
        let bad = dir.appendingPathComponent("bad.jpg")
        try Data("x".utf8).write(to: bad)
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try PhotoPDF.combine([good, bad])) { error in
            XCTAssertTrue(error.localizedDescription.contains("bad.jpg"), error.localizedDescription)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }
}
