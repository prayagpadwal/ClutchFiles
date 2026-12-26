import Foundation

public struct MediaCompressionResult: Equatable, Sendable {
    public let url: URL
    public let originalBytes: Int
    public let compressedBytes: Int
}

/// High-level audio/video operations. Every call writes a new file next to the original.
public enum MediaEngine {
    /// Probes the file and enforces ProcessingLimits before any encoding starts.
    static func checkedInfo(_ url: URL, operation: ProcessingLimits.Operation) throws -> MediaInfo {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let kind = MediaFormat(url: url)?.kind ?? .video
        // Size first: avoids even probing absurdly large files.
        if let violation = ProcessingLimits.violation(kind: kind, bytes: bytes, duration: 0, operation: operation) { throw violation }
        let info = try MediaProbe.info(for: url)
        if let violation = ProcessingLimits.violation(kind: info.hasVideo ? .video : .audio, bytes: bytes,
                                                      duration: info.duration, operation: operation) {
            throw violation
        }
        return info
    }

    public static func convert(_ url: URL, to format: MediaFormat, cancellation: CancellationToken? = nil,
                               progress: ((Double) -> Void)? = nil) throws -> URL {
        let info = try checkedInfo(url, operation: .convert(format))
        if format.kind == .audio, !info.hasAudio { throw MediaError.noAudio }
        let output = OutputNamer.destination(for: url, fileExtension: format.fileExtension)
        try FFmpegRunner.run(FFmpegArguments.convert(url, to: format, output: output), output: output,
                             duration: info.duration, cancellation: cancellation, progress: progress)
        return output
    }

    public static func trim(_ url: URL, start: Double, end: Double, cancellation: CancellationToken? = nil,
                            progress: ((Double) -> Void)? = nil) throws -> URL {
        guard let format = MediaFormat(url: url), end - start > 0, start >= 0 else { throw MediaError.emptyRange }
        _ = try checkedInfo(url, operation: .trim(keptSeconds: end - start))
        let output = OutputNamer.destination(for: url, fileExtension: format.fileExtension, suffix: "trimmed")
        try FFmpegRunner.run(FFmpegArguments.trim(url, start: start, end: end, format: format, output: output),
                             output: output, duration: end - start, cancellation: cancellation, progress: progress)
        return output
    }

    /// Bitrate targets overshoot a little (encoders aren't exact), so a missed target is retried
    /// with a proportionally lower bitrate this many times before giving up with a clear message.
    static let maxTargetAttempts = 3
    static let retryHeadroom = 0.95

    /// Never writes a copy bigger than the original or over a size target (Output Contract C5).
    public static func compress(_ url: URL, options: MediaCompressionOptions, cancellation: CancellationToken? = nil,
                                progress: ((Double) -> Void)? = nil) throws -> MediaCompressionResult {
        let info = try checkedInfo(url, operation: .compress)
        let originalBytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let limit: Int?
        switch options.target {
        case .quality: limit = nil
        case .maxBytes(let bytes): limit = bytes
        case .percentOfOriginal(let fraction): limit = Int(Double(originalBytes) * fraction)
        }
        let resizes = info.hasVideo && options.maxHeight.map { $0 < (info.height ?? 0) } == true
        if let limit, originalBytes <= limit, !resizes { throw CompressionFailure.alreadyFits(limit: limit) }

        let output = OutputNamer.destination(for: url, fileExtension: (info.hasVideo ? MediaFormat.mp4 : .mp3).fileExtension,
                                             suffix: "compressed")
        var attempt = options
        if let limit { attempt.target = .maxBytes(limit) }
        for attemptNumber in 1...maxTargetAttempts {
            let arguments = info.hasVideo
                ? FFmpegArguments.compressVideo(url, output: output, options: attempt, info: info)
                : FFmpegArguments.compressAudio(url, output: output, options: attempt, info: info)
            try FFmpegRunner.run(arguments, output: output, duration: info.duration, cancellation: cancellation, progress: progress)
            // A copy that can't be measured was not saved properly: never report it as a saving.
            guard let compressedBytes = try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize, compressedBytes > 0 else {
                try? FileManager.default.removeItem(at: output)
                throw MediaError.ffmpegFailed("output missing")
            }

            if let limit, compressedBytes > limit, case .maxBytes(let aimed) = attempt.target {
                try? FileManager.default.removeItem(at: output)
                guard attemptNumber < maxTargetAttempts else {
                    throw CompressionFailure.cannotReach(limit: limit, smallest: compressedBytes)
                }
                attempt.target = .maxBytes(Int(Double(aimed) * Double(limit) / Double(compressedBytes) * retryHeadroom))
                continue
            }
            if limit == nil, !resizes, !CompressionRule.isWorthSaving(original: originalBytes, compressed: compressedBytes) {
                try? FileManager.default.removeItem(at: output)
                throw CompressionFailure.alreadySmall
            }
            return MediaCompressionResult(url: output, originalBytes: originalBytes, compressedBytes: compressedBytes)
        }
        throw CompressionFailure.alreadySmall // unreachable: the loop always returns or throws
    }
}
