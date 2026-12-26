import XCTest
@testable import ClutchFilesCore

final class OutputNamerTests: XCTestCase {
    func test_placesOutputNextToSourceWithNewExtension() {
        let out = OutputNamer.destination(for: URL(fileURLWithPath: "/d/tree.png"), format: .jpg) { _ in false }
        XCTAssertEqual(out.path, "/d/tree.jpg")
    }

    func test_appendsCounterWhenNameIsTaken() {
        let taken: Set<String> = ["/d/tree.jpg", "/d/tree 2.jpg"]
        let out = OutputNamer.destination(for: URL(fileURLWithPath: "/d/tree.png"), format: .jpg) { taken.contains($0.path) }
        XCTAssertEqual(out.path, "/d/tree 3.jpg")
    }
}
