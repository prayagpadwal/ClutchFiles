import Foundation

/// Chooses a non-clobbering output path next to the source file.
public enum OutputNamer {
    /// Upper bound on " 2", " 3"… candidates tried before giving up.
    public static let maxAttempts = 10_000

    public static func destination(
        for source: URL,
        format: ImageFormat,
        suffix: String? = nil,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        destination(for: source, fileExtension: format.fileExtension, suffix: suffix, fileExists: fileExists)
    }

    public static func destination(
        for source: URL,
        fileExtension: String,
        suffix: String? = nil,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let folder = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        let base = suffix.map { "\(stem) \($0)" } ?? stem
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(fileExtension)
        var counter = 2
        while fileExists(candidate), counter < maxAttempts {
            candidate = folder.appendingPathComponent("\(base) \(counter)").appendingPathExtension(fileExtension)
            counter += 1
        }
        return candidate
    }
}
