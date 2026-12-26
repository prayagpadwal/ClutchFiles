import XCTest
@testable import ClutchFilesCore

final class SizeBudgetTests: XCTestCase {
    func testSplitIsProportionalAndNeverExceedsTheTotal() {
        let parts = SizeBudget.split(total: 14_000_000, sizes: [30_000_000, 10_000_000, 0])
        XCTAssertEqual(parts, [10_500_000, 3_500_000, 0])
        XCTAssertLessThanOrEqual(parts.reduce(0, +), 14_000_000)
    }

    func testSplitHandlesUnknownSizes() {
        XCTAssertEqual(SizeBudget.split(total: 9, sizes: [0, 0, 0]), [3, 3, 3])
        XCTAssertEqual(SizeBudget.split(total: 9, sizes: []), [])
    }

    func testEmailLimitsSurviveBase64Growth() {
        let base64Growth = 1.37
        XCTAssertLessThanOrEqual(Double(SendLimit.email.totalBytes) * base64Growth, 20_000_000) // Outlook.com
        XCTAssertLessThanOrEqual(Double(SendLimit.workEmail.totalBytes) * base64Growth, 10_000_000) // Exchange default
    }
}
