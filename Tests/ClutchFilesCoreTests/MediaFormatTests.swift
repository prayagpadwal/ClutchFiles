import XCTest
@testable import ClutchFilesCore

final class MediaFormatTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    func test_detectsVideoAndAudioByExtension() {
        XCTAssertEqual(MediaFormat(url: url("a.MOV")), .mov)
        XCTAssertEqual(MediaFormat(url: url("a.m4v")), .mp4)
        XCTAssertEqual(MediaFormat(url: url("a.aif")), .aiff)
        XCTAssertEqual(MediaFormat(url: url("a.mp3"))?.kind, .audio)
        XCTAssertEqual(MediaFormat(url: url("a.webm"))?.kind, .video)
        XCTAssertNil(MediaFormat(url: url("a.png")))
        XCTAssertNil(MediaFormat(url: url("a.gif")), "GIF input is handled by the image engine")
    }

    func test_videoOffersVideoFormatsGifAndMp3() {
        let targets = MediaRouter.targets(for: [url("clip.mov")])
        XCTAssertEqual(targets.first, .mp4)
        XCTAssertTrue(targets.contains(.gif))
        XCTAssertTrue(targets.contains(.mp3))
        XCTAssertFalse(targets.contains(.mov))
    }

    func test_audioOffersOnlyAudioFormats() {
        let targets = MediaRouter.targets(for: [url("song.wav")])
        XCTAssertEqual(Set(targets), [.mp3, .m4a, .flac, .ogg, .opus, .aiff, .wma])
    }

    func test_mixedVideoAndAudioOffersAudioTargets() {
        let targets = MediaRouter.targets(for: [url("a.mp4"), url("b.wav")])
        XCTAssertTrue(targets.contains(.mp3))
        XCTAssertFalse(targets.contains(.gif))
    }

    func test_unsupportedOrEmptySelectionOffersNothing() {
        XCTAssertTrue(MediaRouter.targets(for: []).isEmpty)
        XCTAssertTrue(MediaRouter.targets(for: [url("a.mp4"), url("b.png")]).isEmpty)
    }

    func test_toolsForMedia() {
        XCTAssertEqual(MediaToolRouter.tools(for: [url("a.mp4")]), [.compress, .trim])
        XCTAssertEqual(MediaToolRouter.tools(for: [url("a.mp4"), url("b.mov")]), [.compress])
        XCTAssertTrue(MediaToolRouter.tools(for: [url("a.png")]).isEmpty)
    }
}
