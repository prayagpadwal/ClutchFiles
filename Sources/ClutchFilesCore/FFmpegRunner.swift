import Foundation
import os

public enum MediaError: Error, Equatable, LocalizedError {
    case ffmpegMissing
    case unreadable
    case emptyRange
    case cancelled
    case noAudio
    /// The engine's own error text, kept for logs; people see a plain sentence.
    case ffmpegFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ffmpegMissing: return "The media engine (ffmpeg) is missing."
        case .unreadable: return "The file couldn't be read as audio or video."
        case .emptyRange: return "The selected range is empty."
        case .cancelled: return "Cancelled."
        case .noAudio: return "This video has no sound, so there's no audio to save."
        case .ffmpegFailed: return "This file couldn't be converted. It may be damaged or use an unusual format."
        }
    }
}

/// Lets the UI stop a running job from another thread.
public final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

/// Finds ffmpeg/ffprobe: a copy bundled inside the app first, then common Homebrew locations.
public enum FFmpegLocator {
    static let searchFolders = ["/opt/homebrew/bin", "/usr/local/bin"]

    public static var ffmpeg: URL? { locate("ffmpeg") }
    public static var ffprobe: URL? { locate("ffprobe") }

    static func locate(_ name: String) -> URL? {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Tools/\(name)")
        let candidates = [bundled].compactMap { $0 } + searchFolders.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

/// Runs one ffmpeg process synchronously, streaming progress and honoring cancellation.
enum FFmpegRunner {
    private static let log = Logger(subsystem: "app.clutchfiles.ClutchFiles", category: "media")
    static let cancelPollInterval: TimeInterval = 0.1
    static let errorTailLines = 3

    static func run(_ arguments: [String], output: URL, duration: Double,
                    cancellation: CancellationToken?, progress: ((Double) -> Void)?) throws {
        guard let ffmpeg = FFmpegLocator.ffmpeg else { throw MediaError.ffmpegMissing }
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = arguments
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        var parser = FFmpegProgressParser(duration: duration)
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            if let fraction = parser.consume(text) { progress?(fraction) }
        }
        let errorLock = NSLock()
        var errorText = ""
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            errorLock.lock(); errorText += text; errorLock.unlock()
        }

        do {
            try process.run()
        } catch {
            throw MediaError.ffmpegFailed(error.localizedDescription)
        }
        var wasCancelled = false
        while process.isRunning {
            if cancellation?.isCancelled == true {
                wasCancelled = true
                process.terminate()
            }
            Thread.sleep(forTimeInterval: cancelPollInterval)
        }
        process.waitUntilExit()
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil

        guard !wasCancelled, process.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: output)
            if wasCancelled { throw MediaError.cancelled }
            errorLock.lock(); let message = errorText; errorLock.unlock()
            let tail = message.split(separator: "\n").suffix(errorTailLines).joined(separator: " ")
            log.error("ffmpeg exited \(process.terminationStatus): \(tail, privacy: .public)")
            throw MediaError.ffmpegFailed(tail)
        }
        progress?(1)
    }
}

/// Reads stream/duration info with ffprobe.
public enum MediaProbe {
    public static func info(for url: URL) throws -> MediaInfo {
        guard let ffprobe = FFmpegLocator.ffprobe else { throw MediaError.ffmpegMissing }
        let process = Process()
        process.executableURL = ffprobe
        process.arguments = ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw MediaError.unreadable }
        let info = try MediaInfo.parse(data)
        guard info.hasVideo || info.hasAudio else { throw MediaError.unreadable }
        return info
    }
}
