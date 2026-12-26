import Foundation

/// Plain-language explanation shown when a wheel has nothing to offer — never fail silently.
public enum UnsupportedNotice {
    public enum Wheel: Sendable { case convert, tools }

    /// Beyond this many distinct types the message summarizes instead of listing.
    static let maxListedTypes = 3

    public static func message(for urls: [URL], wheel: Wheel) -> String? {
        guard !urls.isEmpty else { return nil }

        let kinds = Set(urls.map(kindLabel))
        if kinds.count == 1, let kind = kinds.first {
            switch (wheel, kind) {
            case (_, folderLabel): return "ClutchFiles can't \(wheel == .convert ? "convert" : "use tools on") folders yet"
            case (.convert, noExtensionLabel): return "ClutchFiles can't convert this kind of file yet"
            case (_, noExtensionLabel): return "ClutchFiles doesn't have tools for this kind of file yet"
            case (.convert, _): return "ClutchFiles can't convert \(kind) files yet"
            default: return "ClutchFiles doesn't have tools for \(kind) files yet"
            }
        }
        let types = kinds.count > maxListedTypes ? "\(kinds.count) different types" : kinds.sorted().joined(separator: ", ")
        return wheel == .convert ? "These files can't be converted together (\(types))" : "These files don't share any tools (\(types))"
    }

    private static let folderLabel = "folders"
    private static let noExtensionLabel = "files without an extension"

    private static func kindLabel(_ url: URL) -> String {
        if url.hasDirectoryPath { return folderLabel }
        let ext = url.pathExtension.lowercased()
        return ext.isEmpty ? noExtensionLabel : ".\(ext)"
    }
}
