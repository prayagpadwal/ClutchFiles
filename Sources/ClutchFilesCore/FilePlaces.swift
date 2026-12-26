import Foundation

/// The places people keep files that macOS guards: it asks once per place before an app may read
/// or save there. ClutchFiles asks for all of them in its first-run setup, so a drag never stops
/// for a permission prompt later.
public enum FilePlaces {
    public struct Place: Identifiable, Equatable {
        public let name: String
        public let url: URL
        public var id: URL { url }
    }

    private static let standardFolders = ["Desktop", "Documents", "Downloads"]
    private static let iCloudDrivePath = "Library/Mobile Documents/com~apple~CloudDocs"
    private static let cloudStoragePath = "Library/CloudStorage"
    /// Providers whose folder names don't read well as they are.
    private static let providerNames = ["GoogleDrive": "Google Drive"]

    /// Desktop, Documents and Downloads, then iCloud Drive and each cloud folder (OneDrive, Dropbox…)
    /// that exists on this Mac.
    public static func all(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Place] {
        let fm = FileManager.default
        var places = standardFolders.map { Place(name: $0, url: home.appendingPathComponent($0)) }
        let iCloud = home.appendingPathComponent(iCloudDrivePath)
        if fm.fileExists(atPath: iCloud.path) { places.append(Place(name: "iCloud Drive", url: iCloud)) }
        let cloudFolders = (try? fm.contentsOfDirectory(at: home.appendingPathComponent(cloudStoragePath),
                                                        includingPropertiesForKeys: nil,
                                                        options: .skipsHiddenFiles)) ?? []
        let cloud = cloudFolders
            .map { Place(name: displayName(ofCloudFolder: $0.lastPathComponent), url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return places + cloud
    }

    /// "OneDrive-Personal" → "OneDrive (Personal)", "GoogleDrive-me@example.com" → "Google Drive (me@example.com)".
    public static func displayName(ofCloudFolder folder: String) -> String {
        guard let dash = folder.firstIndex(of: "-") else { return providerNames[folder] ?? folder }
        let provider = String(folder[..<dash])
        let account = folder[folder.index(after: dash)...]
        return "\(providerNames[provider] ?? provider) (\(account))"
    }
}
