import Foundation

/// What ffprobe tells us about a file.
public struct MediaInfo: Equatable, Sendable {
    public let duration: Double
    public let hasVideo: Bool
    public let hasAudio: Bool
    public let width: Int?
    public let height: Int?

    public init(duration: Double, hasVideo: Bool, hasAudio: Bool, width: Int?, height: Int?) {
        self.duration = duration
        self.hasVideo = hasVideo
        self.hasAudio = hasAudio
        self.width = width
        self.height = height
    }

    private struct Probe: Decodable {
        struct Stream: Decodable {
            struct Disposition: Decodable { let attached_pic: Int? }
            let codec_type: String?
            let width: Int?
            let height: Int?
            let disposition: Disposition?
        }
        struct Format: Decodable { let duration: String? }
        let streams: [Stream]
        let format: Format?
    }

    /// Parses `ffprobe -print_format json -show_format -show_streams` output.
    public static func parse(_ data: Data) throws -> MediaInfo {
        let probe: Probe
        do {
            probe = try JSONDecoder().decode(Probe.self, from: data)
        } catch {
            throw MediaError.unreadable
        }
        // Album art in audio files shows up as a one-frame "video" stream.
        let video = probe.streams.first { $0.codec_type == "video" && $0.disposition?.attached_pic != 1 }
        return MediaInfo(duration: probe.format?.duration.flatMap(Double.init) ?? 0,
                         hasVideo: video != nil,
                         hasAudio: probe.streams.contains { $0.codec_type == "audio" },
                         width: video?.width, height: video?.height)
    }
}

/// Turns ffmpeg `-progress pipe:1` output into a 0…1 fraction.
public struct FFmpegProgressParser {
    private let duration: Double
    private var buffer = ""

    public init(duration: Double) { self.duration = duration }

    /// Feed raw output (may contain partial lines); returns the latest progress if a line completed it.
    public mutating func consume(_ chunk: String) -> Double? {
        buffer += chunk
        var latest: Double?
        while let newline = buffer.firstIndex(of: "\n") {
            let line = String(buffer[..<newline])
            buffer.removeSubrange(...newline)
            if line == "progress=end" {
                latest = 1
            } else if line.hasPrefix("out_time_us="), duration > 0, let micros = Double(line.dropFirst("out_time_us=".count)) {
                latest = min(max(micros / 1_000_000 / duration, 0), 1)
            }
        }
        return latest
    }
}

/// m:ss.cc / h:mm:ss.cc formatting and parsing for trim fields.
public enum Timecode {
    public static func string(from seconds: Double) -> String {
        let total = max(seconds, 0)
        let hours = Int(total) / 3600, minutes = (Int(total) % 3600) / 60
        let rest = total - Double(hours * 3600 + minutes * 60)
        let secondsPart = String(format: "%05.2f", rest)
        return hours > 0 ? String(format: "%d:%02d:", hours, minutes) + secondsPart : "\(minutes):\(secondsPart)"
    }

    public static func seconds(from text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
}
