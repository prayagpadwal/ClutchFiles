import Foundation

/// Audio/video formats handled by the ffmpeg engine. GIF is a video *output* only;
/// GIF inputs belong to the image engine.
public enum MediaFormat: String, CaseIterable, Sendable {
    case mp4, mov, mkv, webm, avi, wmv, gif
    case mp3, m4a, wav, flac, ogg, opus, aiff, wma

    public enum Kind: Sendable { case video, audio }

    private static let extensionAliases: [String: MediaFormat] = [
        "mp4": .mp4, "m4v": .mp4, "mov": .mov, "mkv": .mkv, "webm": .webm, "avi": .avi, "wmv": .wmv,
        "mp3": .mp3, "m4a": .m4a, "aac": .m4a, "wav": .wav, "flac": .flac, "ogg": .ogg, "oga": .ogg,
        "opus": .opus, "aiff": .aiff, "aif": .aiff, "wma": .wma,
    ]

    public init?(url: URL) {
        guard let format = Self.extensionAliases[url.pathExtension.lowercased()] else { return nil }
        self = format
    }

    public var kind: Kind {
        switch self {
        case .mp4, .mov, .mkv, .webm, .avi, .wmv, .gif: return .video
        case .mp3, .m4a, .wav, .flac, .ogg, .opus, .aiff, .wma: return .audio
        }
    }

    public var fileExtension: String { rawValue }
    public var label: String { rawValue.uppercased() }
}

/// Decides which conversion targets the Shift wheel offers for dragged media.
public enum MediaRouter {
    static let videoTargets: [MediaFormat] = [.mp4, .mov, .gif, .mp3, .webm, .mkv, .avi, .wmv]
    static let audioTargets: [MediaFormat] = [.mp3, .m4a, .wav, .flac, .ogg, .opus, .aiff, .wma]

    public static func targets(for urls: [URL]) -> [MediaFormat] {
        let formats = urls.map(MediaFormat.init(url:))
        guard !formats.isEmpty, !formats.contains(nil) else { return [] }
        let sources = Set(formats.compactMap { $0 })
        // Any audio in the selection means only audio outputs make sense for all of it.
        let candidates = sources.allSatisfy { $0.kind == .video } ? videoTargets : audioTargets
        return candidates.filter { !(sources.count == 1 && sources.contains($0)) }
    }
}

/// Command-wheel tools for audio and video.
public enum MediaTool: String, CaseIterable, Sendable {
    case compress, trim

    public var title: String { self == .compress ? "Compress" : "Trim" }
    public var windowTitle: String { self == .compress ? "Compress Media" : "Trim" }
    public var symbolName: String { self == .compress ? "arrow.down.right.and.arrow.up.left" : "scissors" }
    public var supportsBatch: Bool { self == .compress }
}

public enum MediaToolRouter {
    public static func tools(for urls: [URL]) -> [MediaTool] {
        guard !urls.isEmpty, urls.allSatisfy({ MediaFormat(url: $0) != nil }) else { return [] }
        return urls.count == 1 ? MediaTool.allCases : MediaTool.allCases.filter(\.supportsBatch)
    }
}
