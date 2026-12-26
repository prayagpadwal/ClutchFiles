import XCTest
@testable import ClutchFilesCore

final class ToolRouterTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    func test_singleImageOffersAllEightToolsInWheelOrder() {
        XCTAssertEqual(ToolRouter.tools(for: [url("a.png")]),
                       [.compress, .formPhoto, .metadata, .edit, .annotate, .background, .crop, .redact])
    }

    func test_multipleImagesOfferOnlyBatchTools() {
        let tools = ToolRouter.tools(for: [url("a.png"), url("b.jpg")])
        XCTAssertEqual(tools, [.compress, .metadata, .crop])
        XCTAssertTrue(tools.allSatisfy(\.supportsBatch))
    }

    func test_nonImagesOfferNothing() {
        XCTAssertTrue(ToolRouter.tools(for: [url("a.txt")]).isEmpty)
        XCTAssertTrue(ToolRouter.tools(for: [url("a.png"), url("b.pdf")]).isEmpty)
        XCTAssertTrue(ToolRouter.tools(for: []).isEmpty)
    }

    func test_everyToolHasTitleAndSymbol() {
        for tool in ImageTool.allCases {
            XCTAssertFalse(tool.title.isEmpty)
            XCTAssertFalse(tool.symbolName.isEmpty)
        }
    }
}
