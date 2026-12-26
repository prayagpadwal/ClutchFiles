import XCTest
@testable import ClutchFilesCore

final class ConversionCatalogTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }
    private func choices(_ names: String..., animated: Bool = false) -> [ConversionChoice] {
        ConversionCatalog.choices(for: names.map(url), isAnimatedGIF: { _ in animated })
    }

    func test_photoWheelHasEightSlicesWithTextAfterPDF() {
        XCTAssertEqual(choices("a.png"), [.image(.jpg), .image(.heic), .image(.avif), .image(.pdf), .ocrText,
                                          .image(.tiff), .image(.gif), .image(.bmp)])
    }

    func test_neverMoreThanEightSlices() {
        XCTAssertEqual(choices("a.png", "b.jpg").count, ConversionCatalog.maxSlices)
        XCTAssertEqual(choices("a.png", "b.jpg").first, .image(.jpg))
    }

    func test_animatedGIFOffersVideoFirst() {
        XCTAssertEqual(choices("a.gif", animated: true), [.animatedGIF(.mp4), .animatedGIF(.webm), .image(.png), .image(.jpg), .image(.pdf)])
        XCTAssertEqual(choices("a.gif", animated: false).first, .image(.jpg))
    }

    func test_eachFamilyRoutesToItsEngine() {
        XCTAssertEqual(choices("a.svg").first, .svg(.png))
        XCTAssertEqual(choices("a.pdf").first, .pdf(.jpg))
        XCTAssertEqual(choices("a.md").first, .document(.pdf))
        XCTAssertEqual(choices("a.swift").first, .document(.pdf))
        XCTAssertEqual(choices("a.docx").first, .document(.pdf))
        XCTAssertEqual(choices("a.csv").first, .table(.pdf))
        XCTAssertEqual(choices("a.srt"), [.subtitle(.vtt), .subtitle(.txt)])
        XCTAssertEqual(choices("a.zip"), [.archive(.extract), .archive(.tarGz)])
        XCTAssertEqual(choices("a.mov").first, .media(.mp4))
        XCTAssertEqual(choices("a.wav").first, .media(.mp3))
    }

    func test_unsupportedOrMixedGivesNothing() {
        XCTAssertTrue(choices("a.xyz").isEmpty)
        XCTAssertTrue(choices("a.png", "b.mp3").isEmpty)
        XCTAssertTrue(choices("a.md", "b.csv").isEmpty)
    }

    func test_labels() {
        XCTAssertEqual(ConversionChoice.ocrText.label, "TXT")
        XCTAssertEqual(ConversionChoice.archive(.extract).label, "Extract")
        XCTAssertEqual(ConversionChoice.document(.markdown).label, "MD")
        XCTAssertEqual(ConversionChoice.animatedGIF(.mp4).label, "MP4")
    }

    func test_filesAlreadyInTheTargetFormatAreSkipped() {
        XCTAssertFalse(ConversionCatalog.needsWork(.image(.jpg), url("a.jpg")))
        XCTAssertTrue(ConversionCatalog.needsWork(.image(.jpg), url("a.png")))
        XCTAssertFalse(ConversionCatalog.needsWork(.media(.mp3), url("a.mp3")))
        XCTAssertTrue(ConversionCatalog.needsWork(.ocrText, url("a.png")))
    }

    func test_everyChoiceHasAJobTitle() {
        XCTAssertEqual(ConversionChoice.archive(.extract).jobTitle, "Extracting")
        XCTAssertEqual(ConversionChoice.ocrText.jobTitle, "Reading text")
        XCTAssertEqual(ConversionChoice.image(.png).jobTitle, "Converting to PNG")
    }
}
