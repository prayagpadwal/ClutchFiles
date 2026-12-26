import Foundation

public enum SubtitleOutput: String, CaseIterable, Sendable {
    case srt, vtt, txt
    public var label: String { rawValue.uppercased() }
}

/// SRT ↔ WebVTT, and a plain transcript of the spoken lines.
public enum SubtitleEngine {
    public struct Cue: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let text: String
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case noCues
        public var errorDescription: String? { "No subtitles were found in this file." }
    }

    public static func isSubtitle(_ url: URL) -> Bool { ["srt", "vtt"].contains(url.pathExtension.lowercased()) }

    public static func targets(for urls: [URL]) -> [SubtitleOutput] {
        let extensions = Set(urls.map { $0.pathExtension.lowercased() })
        guard !urls.isEmpty, urls.allSatisfy(isSubtitle), extensions.count == 1 else { return [] }
        return extensions.first == "srt" ? [.vtt, .txt] : [.srt, .txt]
    }

    public static func parse(_ raw: String) -> [Cue] {
        let text = (raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw).replacingOccurrences(of: "\r\n", with: "\n")
        return text.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let parts = lines[timingIndex].components(separatedBy: "-->")
            guard parts.count == 2, let start = seconds(parts[0]),
                  let end = seconds(parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") else { return nil }
            let body = lines[(timingIndex + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? nil : Cue(start: start, end: end, text: body)
        }
    }

    /// "01:02:03,450", "01:02:03.450" or "02:03.450".
    static func seconds(_ value: String) -> Double? {
        let parts = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == parts.count else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 }
    }

    static func timestamp(_ seconds: Double, separator: Character) -> String {
        let totalMillis = Int((seconds * 1000).rounded())
        let hours = totalMillis / 3_600_000, minutes = (totalMillis / 60_000) % 60, secs = (totalMillis / 1000) % 60, millis = totalMillis % 1000
        return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, secs, String(separator), millis)
    }

    static let tagPattern = try! NSRegularExpression(pattern: #"<[^>]*>|\{\\[^}]*\}"#)

    public static func convert(_ url: URL, to output: SubtitleOutput) throws -> URL {
        let cues = parse(try DocumentEngine.readText(url))
        guard !cues.isEmpty else { throw Failure.noCues }
        let text: String
        switch output {
        case .srt:
            text = cues.enumerated().map { "\($0.offset + 1)\n\(timestamp($0.element.start, separator: ",")) --> \(timestamp($0.element.end, separator: ","))\n\($0.element.text)\n" }
                .joined(separator: "\n")
        case .vtt:
            text = "WEBVTT\n\n" + cues.map { "\(timestamp($0.start, separator: ".")) --> \(timestamp($0.end, separator: "."))\n\($0.text)\n" }
                .joined(separator: "\n")
        case .txt:
            var lines: [String] = []
            for cue in cues {
                for line in cue.text.split(separator: "\n") {
                    let clean = tagPattern.stringByReplacingMatches(in: String(line), range: NSRange(line.startIndex..., in: line), withTemplate: "")
                        .trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty, clean != lines.last { lines.append(clean) }
                }
            }
            text = lines.joined(separator: "\n") + "\n"
        }
        let destination = OutputNamer.destination(for: url, fileExtension: output.rawValue)
        do { try Data(text.utf8).write(to: destination, options: .withoutOverwriting) } catch { throw ImageEditError.writeFailed }
        return destination
    }
}
