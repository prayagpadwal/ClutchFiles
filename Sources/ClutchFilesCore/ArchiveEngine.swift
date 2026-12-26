import Foundation

/// Extract and re-pack archives with macOS's own tools (bsdtar, ditto, gzip), with safety limits.
public enum ArchiveEngine {
    public enum Kind: Sendable { case zip, tar, tarGz, gzip }

    public enum Action: String, CaseIterable, Sendable {
        case extract, zip, tarGz
        public var label: String {
            switch self {
            case .extract: return "Extract"
            case .zip: return "ZIP"
            case .tarGz: return "TAR.GZ"
            }
        }
    }

    public struct Limits: Sendable {
        public var maxArchiveBytes: Int
        public var maxExtractedBytes: Int
        public var maxEntries: Int

        public init(maxArchiveBytes: Int, maxExtractedBytes: Int, maxEntries: Int) {
            self.maxArchiveBytes = maxArchiveBytes
            self.maxExtractedBytes = maxExtractedBytes
            self.maxEntries = maxEntries
        }

        /// Quick-fix scale; also stops "zip bombs" that expand to fill the disk.
        public static let standard = Limits(maxArchiveBytes: 1_000_000_000, maxExtractedBytes: 5_000_000_000, maxEntries: 50_000)
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case archiveTooLarge
        case tooLargeWhenExtracted
        case tooManyFiles
        case empty
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .archiveTooLarge: return "This archive is over 1 GB — too big for a quick extract."
            case .tooLargeWhenExtracted: return "This archive would unpack to more than 5 GB, so ClutchFiles won't extract it."
            case .tooManyFiles: return "This archive contains too many files to extract safely."
            case .empty: return "This archive is empty, so there's nothing to extract."
            case .unreadable(let detail): return "The archive couldn't be read. \(detail)"
            }
        }
    }

    static let tarTool = "/usr/bin/tar"
    static let dittoTool = "/usr/bin/ditto"
    static let gzipTool = "/usr/bin/gzip"
    static let ignoredEntries: Set<String> = ["__MACOSX", ".DS_Store"]

    public static func kind(of url: URL) -> Kind? {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") { return .tarGz }
        if name.hasSuffix(".tar") { return .tar }
        if name.hasSuffix(".zip") { return .zip }
        if name.hasSuffix(".gz") { return .gzip }
        return nil
    }

    public static func targets(for urls: [URL]) -> [Action] {
        let kinds = urls.map(kind)
        guard let first = kinds.first, !kinds.contains(nil), kinds.allSatisfy({ $0 == first }) else { return [] }
        switch first {
        case .zip: return [.extract, .tarGz]
        case .tar, .tarGz: return [.extract, .zip]
        case .gzip: return [.extract]
        case nil: return []
        }
    }

    @discardableResult
    public static func run(_ action: Action, on url: URL, limits: Limits = .standard) throws -> URL {
        guard let kind = kind(of: url) else { throw Failure.unreadable("Unsupported archive type.") }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= limits.maxArchiveBytes else { throw Failure.archiveTooLarge }
        let parent = url.deletingLastPathComponent()

        if kind == .gzip {
            return try gunzip(url, limits: limits)
        }
        try checkListing(url, limits: limits)

        switch action {
        case .extract:
            let staging = parent.appendingPathComponent(".clutchfiles-extract-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: staging) }
            try extract(url, into: staging)
            return try place(staging, nextTo: url)
        case .zip, .tarGz:
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent("clutchfiles-repack-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: staging) }
            try extract(url, into: staging)
            let destination = uniqueURL(in: parent, base: stem(of: url), extension: action == .zip ? "zip" : "tar.gz")
            if action == .zip {
                try runTool(dittoTool, ["-c", "-k", "--sequesterRsrc", staging.path, destination.path])
            } else {
                try runTool(tarTool, ["-czf", destination.path, "-C", staging.path, "."])
            }
            return destination
        }
    }

    /// Lists entries without extracting, to enforce size and count limits up front.
    private static func checkListing(_ url: URL, limits: Limits) throws {
        let listing = try runTool(tarTool, ["-tvf", url.path])
        let lines = listing.split(separator: "\n")
        guard !lines.isEmpty else { throw Failure.empty }
        guard lines.count <= limits.maxEntries else { throw Failure.tooManyFiles }
        let total = lines.reduce(0) { sum, line in
            let columns = line.split(separator: " ", omittingEmptySubsequences: true)
            return sum + (columns.count > 4 ? Int(columns[4]) ?? 0 : 0)
        }
        guard total <= limits.maxExtractedBytes else { throw Failure.tooLargeWhenExtracted }
    }

    /// bsdtar reads zip and tar, refuses ".." and absolute paths by default.
    private static func extract(_ url: URL, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try runTool(tarTool, ["-xf", url.path, "-C", folder.path])
        try removeEscapingSymlinks(in: folder)
        for name in ignoredEntries {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func removeEscapingSymlinks(in folder: URL) throws {
        let root = folder.resolvingSymlinksInPath().path
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey])
        while let item = enumerator?.nextObject() as? URL {
            guard (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true else { continue }
            let target = item.resolvingSymlinksInPath().path
            if !(target == root || target.hasPrefix(root + "/")) { try FileManager.default.removeItem(at: item) }
        }
    }

    /// One top-level item → put it directly next to the archive; several → a folder named after the archive.
    private static func place(_ staging: URL, nextTo archive: URL) throws -> URL {
        let parent = archive.deletingLastPathComponent()
        let items = try FileManager.default.contentsOfDirectory(atPath: staging.path).filter { !ignoredEntries.contains($0) }
        if items.count == 1 {
            let item = staging.appendingPathComponent(items[0])
            let ext = item.pathExtension
            let destination = uniqueURL(in: parent, base: ext.isEmpty ? items[0] : item.deletingPathExtension().lastPathComponent, extension: ext)
            try FileManager.default.moveItem(at: item, to: destination)
            return destination
        }
        let destination = uniqueURL(in: parent, base: stem(of: archive), extension: "")
        try FileManager.default.moveItem(at: staging, to: destination)
        return destination
    }

    private static func gunzip(_ url: URL, limits: Limits) throws -> URL {
        // gzip -l reports the uncompressed size in its second column.
        let info = try runTool(gzipTool, ["-l", url.path]).split(separator: "\n").dropFirst().first?.split(separator: " ")
        if let uncompressed = info.flatMap({ $0.count > 1 ? Int($0[1]) : nil }), uncompressed > limits.maxExtractedBytes {
            throw Failure.tooLargeWhenExtracted
        }
        let name = url.deletingPathExtension().lastPathComponent
        let ext = (name as NSString).pathExtension
        let destination = uniqueURL(in: url.deletingLastPathComponent(), base: (name as NSString).deletingPathExtension, extension: ext)
        let data = try runToolData(gzipTool, ["-dc", url.path])
        do { try data.write(to: destination, options: .withoutOverwriting) } catch { throw Failure.unreadable("") }
        return destination
    }

    static func stem(of url: URL) -> String {
        let name = url.lastPathComponent
        for suffix in [".tar.gz", ".tgz", ".tar", ".zip", ".gz"] where name.lowercased().hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func uniqueURL(in folder: URL, base: String, extension ext: String) -> URL {
        func url(_ name: String) -> URL { folder.appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)") }
        var candidate = url(base)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url("\(base) \(counter)")
            counter += 1
        }
        return candidate
    }

    @discardableResult
    private static func runTool(_ tool: String, _ arguments: [String]) throws -> String {
        String(decoding: try runToolData(tool, arguments), as: UTF8.self)
    }

    private static func runToolData(_ tool: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure.unreadable(errorText.split(separator: "\n").last.map(String.init) ?? "")
        }
        return data
    }
}
