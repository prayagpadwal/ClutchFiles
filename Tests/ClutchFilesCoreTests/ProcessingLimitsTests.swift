import XCTest
@testable import ClutchFilesCore

final class ProcessingLimitsTests: XCTestCase {
    private let gb = 1_000_000_000
    private let mb = 1_000_000

    func test_shortSmallVideoIsAllowed() {
        XCTAssertNil(ProcessingLimits.violation(kind: .video, bytes: 300 * mb, duration: 600, operation: .convert(.mp4)))
        XCTAssertNotNil(ProcessingLimits.violation(kind: .video, bytes: 300 * mb, duration: 601, operation: .convert(.mp4)))
    }

    func test_longVideoIsRejectedWithFriendlyMessage() throws {
        let v = try XCTUnwrap(ProcessingLimits.violation(kind: .video, bytes: 1 * gb, duration: 6720, operation: .convert(.mp4)))
        XCTAssertEqual(v, .tooLong(actual: 6720, limit: 600, kind: .video))
        XCTAssertTrue(v.message.contains("1 h 52 min"))
        XCTAssertTrue(v.message.contains("10 min"))
    }

    func test_hugeVideoFileIsRejectedBeforeLength() {
        XCTAssertEqual(ProcessingLimits.violation(kind: .video, bytes: 1 * gb + 1, duration: 60, operation: .compress),
                       .tooLarge(actual: 1 * gb + 1, limit: 1 * gb, kind: .video))
    }

    func test_gifHasItsOwnShortLimit() {
        XCTAssertNotNil(ProcessingLimits.violation(kind: .video, bytes: 50 * mb, duration: 16, operation: .convert(.gif)))
        XCTAssertNil(ProcessingLimits.violation(kind: .video, bytes: 50 * mb, duration: 15, operation: .convert(.gif)))
    }

    func test_trimChecksKeptLengthNotSourceLength() {
        XCTAssertNil(ProcessingLimits.violation(kind: .video, bytes: 1 * gb, duration: 7200, operation: .trim(keptSeconds: 120)))
        XCTAssertNotNil(ProcessingLimits.violation(kind: .video, bytes: 1 * gb, duration: 7200, operation: .trim(keptSeconds: 601)))
        XCTAssertNotNil(ProcessingLimits.violation(kind: .video, bytes: 1 * gb + 1, duration: 7200, operation: .trim(keptSeconds: 60)))
    }

    func test_audioLimits() {
        XCTAssertNil(ProcessingLimits.violation(kind: .audio, bytes: 100 * mb, duration: 3600, operation: .convert(.mp3)))
        XCTAssertNotNil(ProcessingLimits.violation(kind: .audio, bytes: 100 * mb, duration: 3601, operation: .convert(.mp3)))
        XCTAssertNotNil(ProcessingLimits.violation(kind: .audio, bytes: 201 * mb, duration: 60, operation: .compress))
    }

    func test_pdfPageLimit() {
        XCTAssertNil(ProcessingLimits.pdfViolation(pageCount: 300))
        XCTAssertEqual(ProcessingLimits.pdfViolation(pageCount: 301), .tooManyPages(actual: 301, limit: 300))
    }

    func test_durationFormatting() {
        XCTAssertEqual(ProcessingLimits.describe(seconds: 45), "45 s")
        XCTAssertEqual(ProcessingLimits.describe(seconds: 1800), "30 min")
        XCTAssertEqual(ProcessingLimits.describe(seconds: 6720), "1 h 52 min")
    }
}
