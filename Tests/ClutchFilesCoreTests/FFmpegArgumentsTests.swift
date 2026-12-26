import XCTest
@testable import ClutchFilesCore

final class FFmpegArgumentsTests: XCTestCase {
    private let input = URL(fileURLWithPath: "/in/a b.mov")
    private let output = URL(fileURLWithPath: "/out/a b.mp4")

    func test_conversionNeverOverwritesAndReportsProgress() {
        let args = FFmpegArguments.convert(input, to: .mp4, output: output)
        XCTAssertTrue(args.contains("-n"))
        XCTAssertFalse(args.contains("-y"))
        XCTAssertEqual(args.value(after: "-progress"), "pipe:1")
        XCTAssertEqual(args.value(after: "-i"), "/in/a b.mov")
        XCTAssertEqual(args.last, "/out/a b.mp4")
    }

    func test_mp4UsesHardwareH264AndAAC() {
        let args = FFmpegArguments.convert(input, to: .mp4, output: output)
        XCTAssertEqual(args.value(after: "-c:v"), "h264_videotoolbox")
        XCTAssertEqual(args.value(after: "-c:a"), "aac")
        XCTAssertTrue(args.contains("+faststart"))
    }

    func test_mp3DropsVideoAndUsesLame() {
        let args = FFmpegArguments.convert(input, to: .mp3, output: URL(fileURLWithPath: "/out/a.mp3"))
        XCTAssertTrue(args.contains("-vn"))
        XCTAssertEqual(args.value(after: "-c:a"), "libmp3lame")
    }

    func test_gifUsesPaletteAndNoAudio() {
        let args = FFmpegArguments.convert(input, to: .gif, output: URL(fileURLWithPath: "/out/a.gif"))
        XCTAssertTrue(args.contains("-an"))
        XCTAssertTrue(args.value(after: "-vf")?.contains("palettegen") == true)
    }

    func test_onlyLGPLSafeEncodersAreUsed() {
        for format in MediaFormat.allCases {
            let args = FFmpegArguments.convert(input, to: format, output: output)
            XCTAssertFalse(args.contains { $0.contains("libx264") || $0.contains("libx265") }, "\(format)")
        }
    }

    func test_trimSeeksAccuratelyAndLimitsDuration() {
        let args = FFmpegArguments.trim(input, start: 1.5, end: 4, format: .mov, output: output)
        XCTAssertEqual(args.value(after: "-ss"), "1.500")
        XCTAssertEqual(args.value(after: "-t"), "2.500")
        XCTAssertLessThan(args.firstIndex(of: "-ss")!, args.firstIndex(of: "-i")!, "input seeking is fast and frame-accurate when re-encoding")
    }

    func test_compressForTargetSizeComputesVideoBitrate() {
        // 10 MB over 20 s = 4 Mbit/s total, minus 128 kbit/s audio.
        let args = FFmpegArguments.compressVideo(input, output: output,
                                                  options: MediaCompressionOptions(target: .maxBytes(10_000_000), maxHeight: 720),
                                                  info: MediaInfo(duration: 20, hasVideo: true, hasAudio: true, width: 1920, height: 1080))
        XCTAssertEqual(args.value(after: "-b:v"), "3872k")
        XCTAssertTrue(args.value(after: "-vf")?.contains("720") == true)
    }

    func test_compressNeverRequestsAbsurdlyLowBitrate() {
        let args = FFmpegArguments.compressVideo(input, output: output,
                                                  options: MediaCompressionOptions(target: .maxBytes(1_000)),
                                                  info: MediaInfo(duration: 600, hasVideo: true, hasAudio: true, width: 640, height: 360))
        XCTAssertEqual(args.value(after: "-b:v"), "\(FFmpegArguments.minimumVideoKbps)k")
    }

    func test_compressWithoutAudioTrackSkipsAudioCodec() {
        let args = FFmpegArguments.compressVideo(input, output: output, options: MediaCompressionOptions(target: .quality(.balanced)),
                                                  info: MediaInfo(duration: 5, hasVideo: true, hasAudio: false, width: 640, height: 360))
        XCTAssertTrue(args.contains("-an"))
    }
}

private extension Array where Element == String {
    func value(after flag: String) -> String? {
        guard let i = firstIndex(of: flag), i + 1 < count else { return nil }
        return self[i + 1]
    }
}
