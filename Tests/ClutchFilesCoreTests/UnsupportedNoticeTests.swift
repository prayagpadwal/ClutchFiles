import XCTest
@testable import ClutchFilesCore

final class UnsupportedNoticeTests: XCTestCase {
    private func file(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }
    private func folder(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)", isDirectory: true) }

    func test_singleUnsupportedFileNamesItsExtension() {
        XCTAssertEqual(UnsupportedNotice.message(for: [file("notes.md")], wheel: .convert),
                       "ClutchFiles can't convert .md files yet")
        XCTAssertEqual(UnsupportedNotice.message(for: [file("App.swift")], wheel: .tools),
                       "ClutchFiles doesn't have tools for .swift files yet")
    }

    func test_extensionIsLowercased() {
        XCTAssertEqual(UnsupportedNotice.message(for: [file("README.MD")], wheel: .convert),
                       "ClutchFiles can't convert .md files yet")
    }

    func test_fileWithoutExtension() {
        XCTAssertEqual(UnsupportedNotice.message(for: [file("Makefile")], wheel: .convert),
                       "ClutchFiles can't convert this kind of file yet")
    }

    func test_folders() {
        XCTAssertEqual(UnsupportedNotice.message(for: [folder("Photos")], wheel: .convert),
                       "ClutchFiles can't convert folders yet")
    }

    func test_severalFilesOfOneUnsupportedType() {
        XCTAssertEqual(UnsupportedNotice.message(for: [file("a.md"), file("b.md")], wheel: .convert),
                       "ClutchFiles can't convert .md files yet")
    }

    func test_mixedTypesThatCantGoTogether() {
        XCTAssertEqual(UnsupportedNotice.message(for: [file("a.png"), file("b.mp3")], wheel: .convert),
                       "These files can't be converted together (.mp3, .png)")
        XCTAssertEqual(UnsupportedNotice.message(for: [file("a.png"), file("b.mp3")], wheel: .tools),
                       "These files don't share any tools (.mp3, .png)")
    }

    func test_manyTypesAreSummarized() {
        let urls = ["a.png", "b.mp3", "c.zip", "d.key", "e.doc"].map(file)
        XCTAssertEqual(UnsupportedNotice.message(for: urls, wheel: .convert),
                       "These files can't be converted together (5 different types)")
    }

    func test_emptyDragHasNoMessage() {
        XCTAssertNil(UnsupportedNotice.message(for: [], wheel: .convert))
    }
}
