import XCTest
@testable import ClutchFilesCore

final class OneTimeDefaultTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "OneTimeDefaultTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testAppliesOnTheFirstRunOnly() throws {
        let setting = OneTimeDefault(key: "openAtLogin", defaults: defaults)
        var applied = 0
        try setting.applyIfNeeded { applied += 1 }
        try setting.applyIfNeeded { applied += 1 }
        XCTAssertEqual(applied, 1, "after the first run the user's own choice stands")
    }

    func testFailedAttemptIsRetriedNextRun() throws {
        let setting = OneTimeDefault(key: "openAtLogin", defaults: defaults)
        struct Refused: Error {}
        XCTAssertThrowsError(try setting.applyIfNeeded { throw Refused() })
        var applied = 0
        try setting.applyIfNeeded { applied += 1 }
        XCTAssertEqual(applied, 1)
    }

    func testDifferentKeysAreIndependent() throws {
        var applied: [String] = []
        for key in ["a", "b", "a"] {
            try OneTimeDefault(key: key, defaults: defaults).applyIfNeeded { applied.append(key) }
        }
        XCTAssertEqual(applied, ["a", "b"])
    }
}
