import AppKit
import XCTest
@testable import ClutchFilesCore

final class FileActionsTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func file(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? dir).appendingPathComponent(name)
        try "x".write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: Routing

    func test_everyFileOrFolderGetsAllSixActionsInWheelOrder() {
        let expected: [FileAction] = [.airDrop, .float, .copy, .move, .copyPath, .terminal]
        XCTAssertEqual(ActionRouter.actions(for: [URL(fileURLWithPath: "/a/weird.xyz")]), expected)
        XCTAssertEqual(ActionRouter.actions(for: [URL(fileURLWithPath: "/a/Folder", isDirectory: true)]), expected)
        XCTAssertEqual(ActionRouter.actions(for: [URL(fileURLWithPath: "/a/x.png"), URL(fileURLWithPath: "/b/y.mp3")]), expected)
        XCTAssertTrue(ActionRouter.actions(for: []).isEmpty)
    }

    func test_actionsHaveTitlesAndSymbols() {
        for action in FileAction.allCases {
            XCTAssertFalse(action.title.isEmpty)
            XCTAssertFalse(action.symbolName.isEmpty)
        }
        XCTAssertEqual(FileAction.copyPath.title, "Copy Path")
    }

    // MARK: Copy path

    func test_copyPathTextIsOnePathPerLine() {
        let text = FileActions.pathText(for: [URL(fileURLWithPath: "/Users/me/a b.txt"), URL(fileURLWithPath: "/tmp/c.png")])
        XCTAssertEqual(text, "/Users/me/a b.txt\n/tmp/c.png")
    }

    func test_copyFilesAndPathsToPasteboard() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("clutchfiles-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let a = try file("a.txt"), b = try file("b.txt")

        FileActions.copyFiles([a, b], to: pasteboard)
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(urls?.map(\.lastPathComponent), ["a.txt", "b.txt"])

        FileActions.copyPaths([a, b], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "\(a.path)\n\(b.path)")
    }

    // MARK: Terminal

    func test_terminalOpensTheFolderItselfOrTheFilesFolder() throws {
        let sub = dir.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        XCTAssertEqual(FileActions.terminalFolder(for: [sub]).standardizedFileURL, sub.standardizedFileURL)
        XCTAssertEqual(FileActions.terminalFolder(for: [try file("a.txt", in: sub)]).standardizedFileURL, sub.standardizedFileURL)
    }

    // MARK: Move

    func test_moveRelocatesFilesAndNeverOverwrites() throws {
        let target = dir.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        _ = try file("a.txt", in: target)
        let a = try file("a.txt"), b = try file("b.txt")

        let moved = try FileActions.move([a, b], to: target)
        XCTAssertEqual(moved.map(\.lastPathComponent), ["a 2.txt", "b.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.path).sorted(), ["a 2.txt", "a.txt", "b.txt"])
    }

    func test_moveFolderWorks() throws {
        let folder = dir.appendingPathComponent("photos", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try file("p.jpg", in: folder)
        let target = dir.appendingPathComponent("archive", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let moved = try FileActions.move([folder], to: target)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved[0].appendingPathComponent("p.jpg").path))
    }

    func test_movingAFolderIntoItselfIsRefused() throws {
        let folder = dir.appendingPathComponent("loop", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("inner"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try FileActions.move([folder], to: folder.appendingPathComponent("inner"))) {
            XCTAssertEqual($0 as? FileActions.Failure, .moveIntoItself)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func test_movingToTheSameFolderIsANoOp() throws {
        let a = try file("a.txt")
        XCTAssertEqual(try FileActions.move([a], to: dir), [a])
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
    }

    // MARK: Float shelf

    func test_shelfAddsWithoutDuplicatesRemovesAndClears() {
        var shelf = FloatShelf()
        shelf.add([URL(fileURLWithPath: "/a/1.png"), URL(fileURLWithPath: "/a/2.png")])
        shelf.add([URL(fileURLWithPath: "/a/2.png"), URL(fileURLWithPath: "/a/3.png")])
        XCTAssertEqual(shelf.items.map(\.lastPathComponent), ["1.png", "2.png", "3.png"])
        shelf.remove(URL(fileURLWithPath: "/a/2.png"))
        XCTAssertEqual(shelf.items.map(\.lastPathComponent), ["1.png", "3.png"])
        shelf.removeMissing { $0.lastPathComponent != "3.png" }
        XCTAssertEqual(shelf.items.map(\.lastPathComponent), ["1.png"])
        shelf.clear()
        XCTAssertTrue(shelf.items.isEmpty)
    }

    func test_shelfHasACapacity() {
        var shelf = FloatShelf()
        shelf.add((0..<(FloatShelf.capacity + 10)).map { URL(fileURLWithPath: "/a/\($0).txt") })
        XCTAssertEqual(shelf.items.count, FloatShelf.capacity)
        XCTAssertEqual(shelf.items.last?.lastPathComponent, "\(FloatShelf.capacity + 9).txt", "newest items are kept")
    }
}
