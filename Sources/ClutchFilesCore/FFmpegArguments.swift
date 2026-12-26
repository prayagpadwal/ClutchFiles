import Foundation

public struct MediaCompressionOptions: Equatable, Sendable {
    public enum Quality: String, CaseIterable, Sendable {
        case high, balanced, smallest

        /// VideoToolbox constant-quality value (1…100).
        var videoQuality: Int {
            switch self {
            case .high: return 65
            case .balanced: return 50
            case .smallest: return 35
            }
        }

        var audioKbps: Int {
            switch self {
            case .high: return 192
            case .balanced: return 128
            case .smallest: return 64
            }
        }
    }

    public enum Target: Equatable, Sendable {
        case quality(Quality)
        case maxBytes(Int)
        case percentOfOriginal(Double)
    }

    public var target: Target
    /// Limit on output height in pixels (never upscales).
    public var maxHeight: Int?

    public init(target: Target, maxHeight: Int? = nil) {
        self.target = target
        self.maxHeight = maxHeight
    }
}

/// Builds ffmpeg command lines. Only LGPL-compatible encoders are used, so a commercial build
/// of the app can bundle an LGPL ffmpeg: VideoToolbox (Apple), libvpx, mpeg4, wmv2, LAME, Opus, FLAC, AAC.
public enum FFmpegArguments {
    public static let minimumVideoKbps = 100
    public static let compressedAudioKbps = 128
    static let minimumAudioKbps = 32
    static let maximumAudioKbps = 320
    static let gifFrameRate = 12
    static let gifMaxWidth = 480

    /// Most video encoders reject odd widths/heights and unusual pixel formats (e.g. 4:4:4 screen recordings).
    static let evenSizeFilter = "scale=trunc(iw/2)*2:trunc(ih/2)*2"

    public static func convert(_ input: URL, to format: MediaFormat, output: URL) -> [String] {
        prefix(input) + codecArguments(for: format) + [output.path]
    }

    public static func trim(_ input: URL, start: Double, end: Double, format: MediaFormat, output: URL) -> [String] {
        prefix(input, seek: start) + ["-t", seconds(end - start)] + codecArguments(for: format) + [output.path]
    }

    private static func video(_ codec: [String]) -> [String] {
        codec + ["-vf", evenSizeFilter, "-pix_fmt", "yuv420p"]
    }

    public static func compressVideo(_ input: URL, output: URL, options: MediaCompressionOptions, info: MediaInfo) -> [String] {
        var args = prefix(input) + ["-c:v", "h264_videotoolbox"]
        switch options.target {
        case .quality(let quality):
            args += ["-q:v", "\(quality.videoQuality)"]
        case .maxBytes(let bytes):
            args += ["-b:v", "\(videoKbps(forBytes: bytes, info: info))k", "-maxrate", "\(videoKbps(forBytes: bytes, info: info))k",
                     "-bufsize", "\(videoKbps(forBytes: bytes, info: info) * 2)k"]
        case .percentOfOriginal:
            preconditionFailure("percentOfOriginal is resolved to maxBytes by MediaEngine")
        }
        if let maxHeight = options.maxHeight {
            args += ["-vf", "scale=-2:'trunc(min(\(maxHeight),ih)/2)*2'"]
        } else {
            args += ["-vf", evenSizeFilter]
        }
        args += ["-pix_fmt", "yuv420p", "-tag:v", "avc1", "-movflags", "+faststart"]
        args += info.hasAudio ? ["-c:a", "aac", "-b:a", "\(audioKbps(for: options.target, info: info))k"] : ["-an"]
        return args + [output.path]
    }

    public static func compressAudio(_ input: URL, output: URL, options: MediaCompressionOptions, info: MediaInfo) -> [String] {
        let kbps: Int
        switch options.target {
        case .quality(let quality):
            kbps = quality.audioKbps
        case .maxBytes(let bytes):
            let raw = info.duration > 0 ? Int(Double(bytes) * 8 / info.duration / 1000) : maximumAudioKbps
            kbps = min(max(raw, minimumAudioKbps), maximumAudioKbps)
        case .percentOfOriginal:
            preconditionFailure("percentOfOriginal is resolved to maxBytes by MediaEngine")
        }
        return prefix(input) + ["-vn", "-c:a", "libmp3lame", "-b:a", "\(kbps)k", output.path]
    }

    /// Share of a size budget given to sound; small targets (e.g. email) would otherwise spend it all on audio.
    static let audioBudgetShare = 0.15

    static func totalKbps(forBytes bytes: Int, info: MediaInfo) -> Double {
        info.duration > 0 ? Double(bytes) * 8 / info.duration / 1000 : 0
    }

    static func audioKbps(for target: MediaCompressionOptions.Target, info: MediaInfo) -> Int {
        guard case .maxBytes(let bytes) = target else { return compressedAudioKbps }
        let share = Int(totalKbps(forBytes: bytes, info: info) * audioBudgetShare)
        return min(max(share, minimumAudioKbps), compressedAudioKbps)
    }

    static func videoKbps(forBytes bytes: Int, info: MediaInfo) -> Int {
        guard info.duration > 0 else { return minimumVideoKbps }
        let audio = info.hasAudio ? Double(audioKbps(for: .maxBytes(bytes), info: info)) : 0
        return max(Int(totalKbps(forBytes: bytes, info: info) - audio), minimumVideoKbps)
    }

    /// Never overwrite (-n), machine-readable progress on stdout, errors only on stderr.
    private static func prefix(_ input: URL, seek: Double? = nil) -> [String] {
        var args = ["-hide_banner", "-nostdin", "-n", "-loglevel", "error", "-progress", "pipe:1", "-nostats"]
        if let seek { args += ["-ss", seconds(seek)] }
        return args + ["-i", input.path, "-map_metadata", "0"]
    }

    private static func seconds(_ value: Double) -> String { String(format: "%.3f", value) }

    static func codecArguments(for format: MediaFormat) -> [String] {
        let h264 = video(["-c:v", "h264_videotoolbox", "-q:v", "65"])
        switch format {
        case .mp4, .mov:
            return h264 + ["-tag:v", "avc1", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart"]
        case .mkv:
            return h264 + ["-c:a", "aac", "-b:a", "192k"]
        case .webm:
            return video(["-c:v", "libvpx-vp9", "-crf", "32", "-b:v", "0", "-row-mt", "1", "-deadline", "good", "-cpu-used", "4"])
                + ["-c:a", "libopus", "-b:a", "128k"]
        case .avi:
            return video(["-c:v", "mpeg4", "-q:v", "4"]) + ["-c:a", "libmp3lame", "-q:a", "4"]
        case .wmv:
            return video(["-c:v", "wmv2", "-q:v", "4"]) + ["-c:a", "wmav2", "-b:a", "192k"]
        case .gif:
            let filter = "fps=\(gifFrameRate),scale='min(\(gifMaxWidth),iw)':-2:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
            return ["-an", "-vf", filter, "-loop", "0"]
        case .mp3: return ["-vn", "-c:a", "libmp3lame", "-q:a", "2"]
        case .m4a: return ["-vn", "-c:a", "aac", "-b:a", "192k"]
        case .wav: return ["-vn", "-c:a", "pcm_s16le"]
        case .flac: return ["-vn", "-c:a", "flac"]
        case .ogg, .opus: return ["-vn", "-c:a", "libopus", "-b:a", "128k"]
        case .aiff: return ["-vn", "-c:a", "pcm_s16be"]
        case .wma: return ["-vn", "-c:a", "wmav2", "-b:a", "192k"]
        }
    }
}
