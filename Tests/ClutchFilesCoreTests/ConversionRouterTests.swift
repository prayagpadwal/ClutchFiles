import XCTest
@testable import ClutchFilesCore

final class ConversionRouterTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    func test_pngOffersJpgFirstAndExcludesPng() {
        let targets = ConversionRouter.targets(for: [url("a.png")])
        XCTAssertEqual(targets.first, .jpg)
        XCTAssertFalse(targets.contains(.png))
    }

    func test_mixedImageSelectionOnlyExcludesFormatsEveryInputAlreadyHas() {
        let targets = ConversionRouter.targets(for: [url("a.png"), url("b.jpg")])
        XCTAssertTrue(targets.contains(.png))
        XCTAssertTrue(targets.contains(.jpg))
    }

    func test_returnsNoTargetsWhenAnyInputIsUnsupported() {
        XCTAssertTrue(ConversionRouter.targets(for: [url("a.png"), url("b.txt")]).isEmpty)
    }

    func test_returnsNoTargetsForEmptySelection() {
        XCTAssertTrue(ConversionRouter.targets(for: []).isEmpty)
    }
}
