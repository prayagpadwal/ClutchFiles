import Foundation

/// A reason a file in a batch got no output, in words a person can act on.
public struct BatchNote: Equatable, Sendable {
    public let file: String
    public let reason: String
}

/// Outcome of running one tool over several files: one bad file never stops the rest (Output Contract C8).
public struct BatchReport<Result> {
    public private(set) var results: [Result] = []
    /// Files that needed no work (e.g. already small enough). Not errors.
    public private(set) var skipped: [BatchNote] = []
    public private(set) var failed: [BatchNote] = []

    public init() {}

    /// Runs `work` on each URL; a `SkippableError` lands in `skipped`, anything else in `failed`.
    public static func run(_ urls: [URL], _ work: (URL) throws -> Result) -> BatchReport {
        var report = BatchReport()
        for url in urls {
            do {
                report.results.append(try work(url))
            } catch let skip as SkippableError {
                report.skipped.append(BatchNote(file: url.lastPathComponent, reason: skip.localizedDescription))
            } catch {
                report.failed.append(BatchNote(file: url.lastPathComponent, reason: error.localizedDescription))
            }
        }
        return report
    }

    /// One line per skipped or failed file; empty when everything just worked.
    public var summary: String {
        (skipped + failed).map { "\($0.file): \($0.reason)" }.joined(separator: "\n")
    }
}

/// An outcome that means "nothing to do", not "something broke".
public protocol SkippableError: LocalizedError {}

/// Shared rule for every Compress: a copy must be meaningfully smaller to be worth a new file.
public enum CompressionRule {
    /// A copy that saves less than this share of the original isn't written.
    public static let minimumSaving = 0.05

    public static func isWorthSaving(original: Int, compressed: Int) -> Bool {
        Double(compressed) <= Double(original) * (1 - minimumSaving)
    }
}
