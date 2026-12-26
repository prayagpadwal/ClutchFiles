import XCTest
@testable import ClutchFilesCore

final class ConversionPlanTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    func test_skipsInputsAlreadyInTargetFormat() {
        let plan = ConversionPlan.sources(from: [url("a.png"), url("b.jpg"), url("c.JPEG")], to: .jpg)
        XCTAssertEqual(plan.map(\.lastPathComponent), ["a.png"])
    }

    func test_dropsDuplicateURLs() {
        let plan = ConversionPlan.sources(from: [url("a.png"), url("a.png")], to: .jpg)
        XCTAssertEqual(plan.count, 1)
    }

    func test_dropsUnsupportedFiles() {
        XCTAssertTrue(ConversionPlan.sources(from: [url("notes.txt")], to: .jpg).isEmpty)
    }
}
