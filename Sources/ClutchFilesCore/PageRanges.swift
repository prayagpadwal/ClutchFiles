import Foundation

public enum PageRangeError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let part): return "“\(part)” isn't a valid page range."
        }
    }
}

/// 1-based page ranges, as typed by users ("1-3, 5, 8-").
public enum PageRanges {
    public static func parse(_ text: String, pageCount: Int) throws -> [ClosedRange<Int>] {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { throw PageRangeError.invalid(text) }
        return try parts.map { part in
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard (1...2).contains(bounds.count), let first = Int(bounds[0]) else { throw PageRangeError.invalid(part) }
            let last: Int
            if bounds.count == 1 {
                last = first
            } else if bounds[1].isEmpty {
                last = pageCount
            } else if let value = Int(bounds[1]) {
                last = value
            } else {
                throw PageRangeError.invalid(part)
            }
            guard first >= 1, last <= pageCount, first <= last else { throw PageRangeError.invalid(part) }
            return first...last
        }
    }

    public static func chunks(of size: Int, pageCount: Int) -> [ClosedRange<Int>] {
        guard size > 0, pageCount > 0 else { return [] }
        return stride(from: 1, through: pageCount, by: size).map { $0...min($0 + size - 1, pageCount) }
    }

    public static func label(_ range: ClosedRange<Int>) -> String {
        range.count == 1 ? "p\(range.lowerBound)" : "p\(range.lowerBound)-\(range.upperBound)"
    }
}
