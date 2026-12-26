import XCTest
@testable import ClutchFilesCore

final class MediaInfoTests: XCTestCase {
    func test_parsesFFprobeJSON() throws {
        let json = """
        {"streams":[{"codec_type":"video","width":1280,"height":720},{"codec_type":"audio"}],
         "format":{"duration":"12.480000"}}
        """
        let info = try MediaInfo.parse(Data(json.utf8))
        XCTAssertEqual(info.duration, 12.48, accuracy: 0.001)
        XCTAssertTrue(info.hasVideo)
        XCTAssertTrue(info.hasAudio)
        XCTAssertEqual(info.width, 1280)
    }

    func test_coverArtIsNotTreatedAsVideo() throws {
        let json = """
        {"streams":[{"codec_type":"audio"},{"codec_type":"video","width":500,"height":500,"disposition":{"attached_pic":1}}],
         "format":{"duration":"3.0"}}
        """
        let info = try MediaInfo.parse(Data(json.utf8))
        XCTAssertFalse(info.hasVideo)
    }

    func test_rejectsGarbage() {
        XCTAssertThrowsError(try MediaInfo.parse(Data("nope".utf8)))
    }

    func test_progressParsing() {
        var parser = FFmpegProgressParser(duration: 10)
        XCTAssertNil(parser.consume("frame=12\n"))
        XCTAssertEqual(parser.consume("out_time_us=2500000\n")!, 0.25, accuracy: 0.0001)
        XCTAssertEqual(parser.consume("out_time_us=99000000\n")!, 1, accuracy: 0.0001, "clamped")
        XCTAssertEqual(parser.consume("progress=end\n")!, 1, accuracy: 0.0001)
    }

    func test_progressHandlesSplitLines() {
        var parser = FFmpegProgressParser(duration: 4)
        XCTAssertNil(parser.consume("out_time_u"))
        XCTAssertEqual(parser.consume("s=1000000\n")!, 0.25, accuracy: 0.0001)
    }

    func test_timecodeFormatting() {
        XCTAssertEqual(Timecode.string(from: 75.25), "1:15.25")
        XCTAssertEqual(Timecode.string(from: 3725), "1:02:05.00")
        XCTAssertEqual(Timecode.seconds(from: "1:15.25")!, 75.25, accuracy: 0.001)
        XCTAssertEqual(Timecode.seconds(from: "90")!, 90, accuracy: 0.001)
        XCTAssertNil(Timecode.seconds(from: "abc"))
    }
}
