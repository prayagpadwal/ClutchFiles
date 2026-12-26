import AVFoundation
import XCTest
@testable import ClutchFilesCore

/// Integration tests: run real ffmpeg on tiny generated clips. Skipped when ffmpeg isn't installed.
final class MediaEngineTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        guard FFmpegLocator.ffmpeg != nil else { throw XCTSkip("ffmpeg not available") }
        dir = try TestImages.makeDirectory()
    }

    override func tearDownWithError() throws { if let dir { try? FileManager.default.removeItem(at: dir) } }

    /// 3-second 320x240 test pattern with a 440 Hz tone.
    private func makeClip(_ name: String = "clip.mov", seconds: Int = 3, audio: Bool = true) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var args = ["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=25:duration=\(seconds)"]
        if audio { args += ["-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)", "-c:a", "aac"] }
        args += ["-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p", url.path]
        try run(args)
        return url
    }

    private func makeTone(_ name: String = "tone.wav", seconds: Int = 3) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try run(["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)", url.path])
        return url
    }

    private func run(_ args: [String]) throws {
        let process = Process()
        process.executableURL = FFmpegLocator.ffmpeg
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    func test_probeReadsDurationAndStreams() throws {
        let info = try MediaProbe.info(for: try makeClip())
        XCTAssertEqual(info.duration, 3, accuracy: 0.2)
        XCTAssertTrue(info.hasVideo && info.hasAudio)
        XCTAssertEqual(info.width, 320)
    }

    func test_convertsVideoToMp4WithProgress() throws {
        var updates: [Double] = []
        let output = try MediaEngine.convert(try makeClip(), to: .mp4) { updates.append($0) }
        XCTAssertEqual(output.lastPathComponent, "clip.mp4")
        XCTAssertEqual(try MediaProbe.info(for: output).duration, 3, accuracy: 0.2)
        XCTAssertEqual(updates.last ?? 0, 1, accuracy: 0.01)
    }

    func test_convertsVideoToEveryVideoFormat() throws {
        let clip = try makeClip(seconds: 1)
        for format in [MediaFormat.mkv, .webm, .avi, .wmv] {
            let output = try MediaEngine.convert(clip, to: format)
            XCTAssertTrue(try MediaProbe.info(for: output).hasVideo, "\(format)")
        }
    }

    func test_extractsMp3FromVideo() throws {
        let output = try MediaEngine.convert(try makeClip(), to: .mp3)
        let info = try MediaProbe.info(for: output)
        XCTAssertTrue(info.hasAudio)
        XCTAssertFalse(info.hasVideo)
    }

    func test_makesAnimatedGif() throws {
        let output = try MediaEngine.convert(try makeClip(), to: .gif)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertGreaterThan(CGImageSourceGetCount(source), 10)
    }

    func test_convertsAudioToEveryAudioFormat() throws {
        let tone = try makeTone(seconds: 1)
        for format in MediaFormat.allCases where format.kind == .audio && format != .wav {
            let output = try MediaEngine.convert(tone, to: format)
            XCTAssertEqual(try MediaProbe.info(for: output).duration, 1, accuracy: 0.2, "\(format)")
        }
    }

    func test_trimKeepsOnlySelectedRange() throws {
        let output = try MediaEngine.trim(try makeClip(seconds: 4), start: 1, end: 2.5)
        XCTAssertEqual(output.lastPathComponent, "clip trimmed.mov")
        XCTAssertEqual(try MediaProbe.info(for: output).duration, 1.5, accuracy: 0.15)
    }

    func test_trimAudio() throws {
        let output = try MediaEngine.trim(try makeTone(seconds: 3), start: 0.5, end: 1.5)
        XCTAssertEqual(try MediaProbe.info(for: output).duration, 1, accuracy: 0.1)
    }

    func test_trimRejectsEmptyRange() throws {
        XCTAssertThrowsError(try MediaEngine.trim(try makeClip(), start: 2, end: 2))
    }

    func test_compressVideoHitsTargetSize() throws {
        let clip = try makeClip(seconds: 3)
        let target = try XCTUnwrap(clip.resourceValues(forKeys: [.fileSizeKey]).fileSize) / 2
        let result = try MediaEngine.compress(clip, options: MediaCompressionOptions(target: .maxBytes(target), maxHeight: 240))
        XCTAssertEqual(result.url.lastPathComponent, "clip compressed.mp4")
        XCTAssertLessThanOrEqual(result.compressedBytes, target, "overshoots are retried until the target is met")
    }

    func test_compressAudioLowersBitrate() throws {
        let tone = try makeTone(seconds: 3)
        let result = try MediaEngine.compress(tone, options: MediaCompressionOptions(target: .quality(.smallest)))
        XCTAssertEqual(result.url.pathExtension, "mp3")
        XCTAssertLessThan(result.compressedBytes, result.originalBytes)
    }

    func test_compressVideoReportsTheRealSavedSize() throws {
        let clip = try makeClip(seconds: 3)
        let result = try MediaEngine.compress(clip, options: MediaCompressionOptions(target: .quality(.balanced)))
        let onDisk = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: result.url.path)[.size] as? Int)
        XCTAssertGreaterThan(result.compressedBytes, 0)
        XCTAssertEqual(result.compressedBytes, onDisk, "the summary shows the size actually written")
    }

    func test_failedConversionLeavesNoPartialFileAndReportsError() throws {
        let bogus = dir.appendingPathComponent("broken.mp4")
        try Data("not a video".utf8).write(to: bogus)
        XCTAssertThrowsError(try MediaEngine.convert(bogus, to: .mov))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("broken.mov").path))
    }

    func test_cancellationStopsAndCleansUp() throws {
        let clip = try makeClip(seconds: 20)
        let token = CancellationToken()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { token.cancel() }
        XCTAssertThrowsError(try MediaEngine.convert(clip, to: .webm, cancellation: token)) {
            XCTAssertEqual($0 as? MediaError, .cancelled)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("clip.webm").path))
    }
}

final class MediaLimitIntegrationTests: XCTestCase {
    func test_gifFromLongClipIsRefusedBeforeEncoding() throws {
        guard FFmpegLocator.ffmpeg != nil else { throw XCTSkip("ffmpeg not available") }
        let dir = try TestImages.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let clip = dir.appendingPathComponent("long.mp4")
        let p = Process()
        p.executableURL = FFmpegLocator.ffmpeg
        // 16 s of 16x16 video: tiny file, but over the GIF limit.
        p.arguments = ["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=red:size=16x16:rate=1:duration=16",
                       "-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p", clip.path]
        try p.run(); p.waitUntilExit()
        XCTAssertThrowsError(try MediaEngine.convert(clip, to: .gif)) {
            guard case .tooLong? = $0 as? LimitViolation else { return XCTFail("expected tooLong, got \($0)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("long.gif").path))
    }
}
