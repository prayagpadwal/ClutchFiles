import Foundation

/// "Fit for email": a total size every attachment together must stay under.
public struct SendLimit: Hashable, Identifiable, Sendable {
    public let label: String
    public let totalBytes: Int
    public var id: String { label }

    /// Attachments grow about 37% when an email is sent (base64), and providers count the grown size:
    /// Outlook.com allows 20 MB, Gmail 25 MB, many work (Exchange) servers 10 MB.
    /// These totals fit all of them after encoding, so "fits" is a guarantee, not a hope.
    public static let email = SendLimit(label: "Email · 14 MB", totalBytes: 14_000_000)
    public static let workEmail = SendLimit(label: "Work email · 7 MB", totalBytes: 7_000_000)
    public static let all: [SendLimit] = [.email, .workEmail]
}

public enum SizeBudget {
    /// Splits a total across files in proportion to their current sizes, so big files get the room they need.
    /// The parts always add up to at most `total`.
    public static func split(total: Int, sizes: [Int]) -> [Int] {
        let sum = sizes.reduce(0, +)
        guard sum > 0 else { return sizes.map { _ in sizes.isEmpty ? 0 : total / sizes.count } }
        return sizes.map { Int(Double(total) * Double($0) / Double(sum)) }
    }

    /// Each file's share of `total`, keyed by file.
    public static func shares(of total: Int, across urls: [URL]) -> [URL: Int] {
        Dictionary(zip(urls, split(total: total, sizes: urls.map(fileSize))), uniquingKeysWith: { first, _ in first })
    }

    public static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
