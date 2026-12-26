import XCTest
@testable import ClutchFilesCore

/// Subtitles and archives in the shapes people actually get them (Output Contract).
final class DataContractTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testSubtitlesFromWindowsToolsKeepEveryLine() throws {
        let srt = "\u{FEFF}1\r\n00:00:01,000 --> 00:00:02,500\r\nCafé au lait\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\n<i>Merci</i>\r\n"
        let cases: [(String, Data)] = [
            ("movie.srt", Data(srt.utf8)),
            ("old movie.srt", srt.replacingOccurrences(of: "\u{FEFF}", with: "").data(using: .windowsCP1252)!),
            ("clip.vtt", Data("WEBVTT - Generated\n\nNOTE made by hand\n\n00:01.000 --> 00:02.500\nCafé au lait\n\n00:03.000 --> 00:04.000\nMerci\n".utf8)),
        ]
        for (name, data) in cases {
            let url = dir.appendingPathComponent(name)
            try data.write(to: url)
            for choice in ConversionCatalog.choices(for: [url]) {
                let output = try ConversionExecutor.run(choice, on: url)
                let text = try String(contentsOf: output, encoding: .utf8)
                XCTAssertTrue(text.contains("Café au lait"), "\(name) → \(choice.label): \(text)")
                XCTAssertTrue(text.contains("Merci"), "\(name) → \(choice.label)")
                XCTAssertFalse(text.contains("\u{FEFF}"), "\(name) → \(choice.label): byte-order mark leaked")
            }
        }
    }

    func testArchivesWithUnicodeAndNestedFoldersRoundTrip() throws {
        let folder = dir.appendingPathComponent("Fotos Größe 📁")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sommer/Tag 1"), withIntermediateDirectories: true)
        try Data("été".utf8).write(to: folder.appendingPathComponent("Sommer/Tag 1/notiz é.txt"))
        let zip = dir.appendingPathComponent("Fotos.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        try FileManager.default.moveItem(at: folder, to: dir.appendingPathComponent("moved away"))

        let extracted = try ConversionExecutor.run(.archive(.extract), on: zip)
        let note = extracted.appendingPathComponent("Sommer/Tag 1/notiz é.txt")
        XCTAssertEqual(extracted.lastPathComponent, "Fotos Größe 📁")
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "été", "extracted to \(extracted.path)")
    }

    func testEmptyArchiveSaysSo() throws {
        let empty = dir.appendingPathComponent("nothing.zip")
        // The 22-byte "end of central directory" record is a complete, empty zip.
        try Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18)).write(to: empty)
        let before = try Contract.files(in: dir)
        XCTAssertThrowsError(try ConversionExecutor.run(.archive(.extract), on: empty)) { error in
            XCTAssertTrue(error.localizedDescription.contains("empty"), error.localizedDescription)
        }
        XCTAssertEqual(try Contract.files(in: dir), before)
    }
}
