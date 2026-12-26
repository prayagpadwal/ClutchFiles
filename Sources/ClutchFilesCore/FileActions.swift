import AppKit
import Foundation

/// The Control-wheel actions. They work on any file or folder, convertible or not.
public enum FileAction: String, CaseIterable, Sendable {
    case airDrop, float, copy, move, copyPath, terminal

    public var title: String {
        switch self {
        case .airDrop: return "AirDrop"
        case .float: return "Float"
        case .copy: return "Copy"
        case .move: return "Move"
        case .copyPath: return "Copy Path"
        case .terminal: return "Terminal"
        }
    }

    public var symbolName: String {
        switch self {
        case .airDrop: return "dot.radiowaves.left.and.right"
        case .float: return "pin"
        case .copy: return "doc.on.doc"
        case .move: return "folder"
        case .copyPath: return "link"
        case .terminal: return "terminal"
        }
    }
}

public enum ActionRouter {
    /// Clockwise from the top, as on the wheel.
    public static func actions(for urls: [URL]) -> [FileAction] {
        urls.isEmpty ? [] : FileAction.allCases
    }
}

/// The file-system and clipboard parts of the actions (the UI parts live in the app).
public enum FileActions {
    public enum Failure: Error, Equatable, LocalizedError {
        case moveIntoItself
        case moveFailed(String)

        public var errorDescription: String? {
            switch self {
            case .moveIntoItself: return "A folder can't be moved into itself."
            case .moveFailed(let name): return "“\(name)” couldn't be moved."
            }
        }
    }

    public static func pathText(for urls: [URL]) -> String {
        urls.map(\.path).joined(separator: "\n")
    }

    /// Puts the files on the clipboard the way Finder's Copy does, ready to paste in Finder.
    public static func copyFiles(_ urls: [URL], to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
    }

    public static func copyPaths(_ urls: [URL], to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(pathText(for: urls), forType: .string)
    }

    /// A folder opens itself; a file opens the folder it's in.
    public static func terminalFolder(for urls: [URL]) -> URL {
        guard let first = urls.first else { return FileManager.default.homeDirectoryForCurrentUser }
        let isFolder = (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        return isFolder ? first : first.deletingLastPathComponent()
    }

    /// iTerm2 when installed (people who install it prefer it), otherwise Terminal.
    public static var terminalApplication: URL? {
        let workspace = NSWorkspace.shared
        return workspace.urlForApplication(withBundleIdentifier: "com.googlecode.iterm2")
            ?? workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    }

    /// Moves files into `folder`, renaming instead of overwriting. Returns the new locations.
    public static func move(_ urls: [URL], to folder: URL) throws -> [URL] {
        let destination = folder.standardizedFileURL.resolvingSymlinksInPath()
        for url in urls {
            let source = url.standardizedFileURL.resolvingSymlinksInPath()
            if destination.path == source.path || destination.path.hasPrefix(source.path + "/") { throw Failure.moveIntoItself }
        }
        return try urls.map { url in
            if url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path == destination.path { return url }
            let ext = url.pathExtension
            let base = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            let target = ArchiveEngine.uniqueURL(in: folder, base: base, extension: ext)
            do {
                try FileManager.default.moveItem(at: url, to: target)
            } catch {
                throw Failure.moveFailed(url.lastPathComponent)
            }
            return target
        }
    }
}

/// Files parked on the Float shelf, oldest first.
public struct FloatShelf: Equatable, Sendable {
    /// Enough to be useful, small enough to stay a tidy strip on screen.
    public static let capacity = 30

    public private(set) var items: [URL] = []

    public init() {}

    public mutating func add(_ urls: [URL]) {
        for url in urls where !items.contains(url) { items.append(url) }
        if items.count > Self.capacity { items.removeFirst(items.count - Self.capacity) }
    }

    public mutating func remove(_ url: URL) { items.removeAll { $0 == url } }

    /// Drops files that were deleted or moved away since they were shelved.
    public mutating func removeMissing(exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) {
        items.removeAll { !exists($0) }
    }

    public mutating func clear() { items.removeAll() }
}
