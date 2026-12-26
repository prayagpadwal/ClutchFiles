import XCTest
@testable import ClutchFilesCore

/// Every audio/video slice × real-world clip shapes (Output Contract). Needs ffmpeg; skipped without it.
final class MediaContractTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        guard FFmpegLocator.ffmpeg != nil else { throw XCTSkip("ffmpeg not available") }
        dir = try TestImages.makeDirectory()
    }

    override func tearDownWithError() throws { if let dir { try? FileManager.default.removeItem(at: dir) } }

    private struct Clip {
        let url: URL
        let uprightSize: CGSize?
        let duration: Double
        let hasAudio: Bool
    }

    private func ffmpeg(_ args: [String]) throws {
        let process = Process()
        process.executableURL = FFmpegLocator.ffmpeg
        process.arguments = ["-hide_banner", "-loglevel", "error", "-y"] + args
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, args.joined(separator: " "))
    }

    private func clips() throws -> [Clip] {
        func video(_ name: String, size: String, seconds: Double, audio: Bool = true, extra: [String] = [],
                   upright: CGSize) throws -> Clip {
            let url = dir.appendingPathComponent(name)
            var args = ["-f", "lavfi", "-i", "testsrc=size=\(size):rate=30:duration=\(seconds)"]
            if audio { args += ["-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)", "-c:a", "aac"] }
            try ffmpeg(args + ["-c:v", "libx264", "-pix_fmt", "yuv420p"] + extra + [url.path])
            return Clip(url: url, uprightSize: upright, duration: seconds, hasAudio: audio)
        }
        func audio(_ name: String, seconds: Double, channels: Int) throws -> Clip {
            let url = dir.appendingPathComponent(name)
            try ffmpeg(["-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)", "-ac", "\(channels)", url.path])
            return Clip(url: url, uprightSize: nil, duration: seconds, hasAudio: true)
        }
        // Phones store portrait video as landscape pixels plus a rotation tag.
        func portrait() throws -> Clip {
            let landscape = try video("raw portrait.mp4", size: "320x180", seconds: 2, upright: .zero)
            let url = dir.appendingPathComponent("phone portrait.mov")
            try ffmpeg(["-display_rotation", "90", "-i", landscape.url.path, "-c", "copy", url.path])
            try FileManager.default.removeItem(at: landscape.url)
            return Clip(url: url, uprightSize: CGSize(width: 180, height: 320), duration: 2, hasAudio: true)
        }
        return [
            try video("landscape.mp4", size: "320x180", seconds: 2, upright: CGSize(width: 320, height: 180)),
            try portrait(),
            try video("odd size.mp4", size: "321x181", seconds: 1, extra: ["-pix_fmt", "yuv444p"], upright: CGSize(width: 321, height: 181)),
            try video("silent.mp4", size: "320x180", seconds: 1, audio: false, upright: CGSize(width: 320, height: 180)),
            try video("blink.mp4", size: "320x180", seconds: 0.3, upright: CGSize(width: 320, height: 180)),
            try audio("voice memo.m4a", seconds: 2, channels: 1),
            try audio("song.mp3", seconds: 2, channels: 2),
            try audio("master.flac", seconds: 2, channels: 2),
        ]
    }

    /// Size a player shows: stored size with the rotation tag applied.
    private func shownSize(_ url: URL) throws -> CGSize? {
        let process = Process()
        process.executableURL = FFmpegLocator.ffprobe
        process.arguments = ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height:stream_side_data=rotation",
                             "-of", "json", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let stream = (json?["streams"] as? [[String: Any]])?.first,
              let width = stream["width"] as? Int, let height = stream["height"] as? Int else { return nil }
        let rotation = ((stream["side_data_list"] as? [[String: Any]])?.first?["rotation"] as? Int) ?? 0
        return abs(rotation) % 180 == 90 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    func testEveryMediaConversionKeepsTheContract() throws {
        for clip in try clips() {
            for choice in ConversionCatalog.choices(for: [clip.url]) {
                guard case .media(let format) = choice else { return XCTFail("unexpected \(choice)") }
                let context = "\(clip.url.lastPathComponent) → \(format.label)"
                let before = try Contract.sha256(clip.url)
                let output: URL
                do {
                    output = try ConversionExecutor.run(choice, on: clip.url)
                } catch MediaError.noAudio where !clip.hasAudio && format.kind == .audio {
                    continue // the honest answer for a silent video → MP3
                } catch {
                    XCTFail("\(context): \(error.localizedDescription)")
                    continue
                }
                XCTAssertEqual(try Contract.sha256(clip.url), before, "\(context): original changed")
                let info = try MediaProbe.info(for: output)
                XCTAssertEqual(info.duration, clip.duration, accuracy: 0.25, "\(context): duration")
                if format.kind == .audio {
                    XCTAssertTrue(info.hasAudio && !info.hasVideo, "\(context): streams")
                    continue
                }
                XCTAssertTrue(info.hasVideo, "\(context): no video")
                XCTAssertEqual(info.hasAudio, clip.hasAudio && format != .gif, "\(context): audio")
                if let upright = clip.uprightSize, format != .gif, let shown = try shownSize(output) {
                    // Encoders need even sizes, so allow 1 px rounding.
                    XCTAssertEqual(shown.width, upright.width, accuracy: 1, "\(context): shown size \(shown)")
                    XCTAssertEqual(shown.height, upright.height, accuracy: 1, "\(context): shown size \(shown)")
                }
            }
        }
    }

    func testEngineErrorsReadLikeSentences() throws {
        let broken = dir.appendingPathComponent("broken.mp4")
        try Data(repeating: 7, count: 4096).write(to: broken)
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try MediaEngine.convert(broken, to: .mov)) { error in
            let message = error.localizedDescription
            XCTAssertFalse(message.contains("Invalid data found"), "raw ffmpeg text: \(message)")
            XCTAssertTrue(message.hasSuffix("."), message)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }

    func testCompressNeverGrowsAFileAndMeetsSizeTargets() throws {
        for clip in try clips() {
            let name = clip.url.lastPathComponent
            let original = try XCTUnwrap(clip.url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let before = try Contract.files(in: dir)
            do {
                let result = try MediaEngine.compress(clip.url, options: .init(target: .quality(.balanced)))
                XCTAssertLessThan(result.compressedBytes, original, name)
                try FileManager.default.removeItem(at: result.url)
            } catch let failure as CompressionFailure {
                XCTAssertEqual(failure, .alreadySmall, name)
                XCTAssertEqual(try Contract.files(in: dir), before, "\(name): left a file")
            }

            let target = original / 2
            do {
                let result = try MediaEngine.compress(clip.url, options: .init(target: .maxBytes(target)))
                XCTAssertLessThanOrEqual(result.compressedBytes, target, "\(name): missed \(target)")
                try FileManager.default.removeItem(at: result.url)
            } catch let failure as CompressionFailure {
                guard case .cannotReach = failure else { return XCTFail("\(name): \(failure)") }
                XCTAssertEqual(try Contract.files(in: dir), before, "\(name): left a file")
            }
        }
    }

    func testCompressLeavesAFileAlreadyUnderTheTargetAlone() throws {
        let clip = try XCTUnwrap(clips().first)
        XCTAssertThrowsError(try MediaEngine.compress(clip.url, options: .init(target: .maxBytes(500_000_000)))) { error in
            XCTAssertEqual(error as? CompressionFailure, .alreadyFits(limit: 500_000_000))
        }
    }
}
