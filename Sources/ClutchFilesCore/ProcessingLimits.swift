import Foundation

/// Why a file is outside what ClutchFiles handles as a "quick fix".
public enum LimitViolation: Error, Equatable, LocalizedError {
    case tooLarge(actual: Int, limit: Int, kind: MediaFormat.Kind)
    case tooLong(actual: Double, limit: Double, kind: MediaFormat.Kind)
    case tooManyPages(actual: Int, limit: Int)

    public var message: String {
        switch self {
        case .tooLarge(let actual, let limit, let kind):
            return "This \(kind.noun) is \(ByteCountFormatter.string(fromByteCount: Int64(actual), countStyle: .file)). "
                + "ClutchFiles handles \(kind.noun)s up to \(ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file)) — "
                + "use a dedicated \(kind.noun) app for bigger files."
        case .tooLong(let actual, let limit, let kind):
            return "This is \(ProcessingLimits.describe(seconds: actual)) long. ClutchFiles handles up to "
                + "\(ProcessingLimits.describe(seconds: limit)) here — trim it first, or use a dedicated \(kind.noun) app."
        case .tooManyPages(let actual, let limit):
            return "This PDF has \(actual) pages. ClutchFiles turns up to \(limit) pages into images at once — split it first."
        }
    }

    public var errorDescription: String? { message }
}

private extension MediaFormat.Kind {
    var noun: String { self == .video ? "video" : "audio file" }
}

/// Realistic limits for a quick-fix tool, sized so the worst case waits about a minute on Apple silicon
/// (measured: 10 min of 1080p converts in ~63 s). Checked before any work starts. Tune here.
public enum ProcessingLimits {
    public enum Operation: Equatable, Sendable {
        case convert(MediaFormat)
        case compress
        case trim(keptSeconds: Double)
    }

    public static let maxVideoBytes = 1_000_000_000
    public static let maxVideoSeconds: Double = 10 * 60
    public static let maxGIFSourceSeconds: Double = 15
    public static let maxAudioBytes = 200_000_000
    public static let maxAudioSeconds: Double = 60 * 60
    public static let maxPDFRenderPages = 300

    public static func violation(kind: MediaFormat.Kind, bytes: Int, duration: Double, operation: Operation) -> LimitViolation? {
        let maxBytes = kind == .video ? maxVideoBytes : maxAudioBytes
        if bytes > maxBytes { return .tooLarge(actual: bytes, limit: maxBytes, kind: kind) }

        let maxSeconds: Double
        let measured: Double
        switch operation {
        case .convert(.gif):
            maxSeconds = maxGIFSourceSeconds
            measured = duration
        case .trim(let kept):
            // Only the kept range is processed, so a long source is fine.
            maxSeconds = kind == .video ? maxVideoSeconds : maxAudioSeconds
            measured = kept
        case .convert, .compress:
            maxSeconds = kind == .video ? maxVideoSeconds : maxAudioSeconds
            measured = duration
        }
        return measured > maxSeconds ? .tooLong(actual: measured, limit: maxSeconds, kind: kind) : nil
    }

    public static func pdfViolation(pageCount: Int) -> LimitViolation? {
        pageCount > maxPDFRenderPages ? .tooManyPages(actual: pageCount, limit: maxPDFRenderPages) : nil
    }

    public static func describe(seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        let hours = total / 3600, minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours) h \(minutes) min" : "\(minutes) min"
    }
}
