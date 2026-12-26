import Foundation

/// Picks which dropped files actually need converting to a target format.
public enum ConversionPlan {
    public static func sources(from urls: [URL], to target: ImageFormat) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { url in
            guard let format = ImageFormat(detecting: url), format != target else { return false }
            return seen.insert(url.standardizedFileURL).inserted
        }
    }
}
