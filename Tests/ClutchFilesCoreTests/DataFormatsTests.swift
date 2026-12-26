import PDFKit
import XCTest
@testable import ClutchFilesCore

final class TableEngineTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func test_parsesQuotedFieldsCommasNewlinesAndEscapedQuotes() {
        let rows = TableEngine.parse("name,quote\n\"Smith, J\",\"He said \"\"hi\"\"\"\n\"multi\nline\",x\n", delimiter: ",")
        XCTAssertEqual(rows, [["name", "quote"], ["Smith, J", "He said \"hi\""], ["multi\nline", "x"]])
    }

    func test_handlesCRLFAndMissingTrailingNewline() {
        XCTAssertEqual(TableEngine.parse("a,b\r\n1,2", delimiter: ","), [["a", "b"], ["1", "2"]])
    }

    func test_targets() {
        XCTAssertEqual(TableEngine.targets(for: [URL(fileURLWithPath: "/a/x.csv")]), [.pdf, .png, .html, .markdown, .tsv])
        XCTAssertEqual(TableEngine.targets(for: [URL(fileURLWithPath: "/a/x.tsv")]), [.pdf, .png, .html, .markdown, .csv])
    }

    func test_csvToTSVAndBackRoundTrips() throws {
        let csv = try write("data.csv", "city,note\nParis,\"a, b\"\nRome,\"tab\there\"\n")
        let tsv = try TableEngine.convert(csv, to: .tsv)
        XCTAssertEqual(tsv.lastPathComponent, "data.tsv")
        let back = try TableEngine.convert(tsv, to: .csv)
        XCTAssertEqual(TableEngine.parse(try String(contentsOf: back, encoding: .utf8), delimiter: ","),
                       [["city", "note"], ["Paris", "a, b"], ["Rome", "tab\there"]])
    }

    func test_csvToMarkdownAndHTMLTables() throws {
        let csv = try write("data.csv", "city,nights\nParis,3\n")
        XCTAssertTrue(try String(contentsOf: try TableEngine.convert(csv, to: .markdown), encoding: .utf8).contains("| Paris | 3 |"))
        let html = try String(contentsOf: try TableEngine.convert(csv, to: .html), encoding: .utf8)
        XCTAssertTrue(html.contains("<th>city</th>") && html.contains("<td>Paris</td>"))
    }

    func test_csvToPDFAndPNG() throws {
        let csv = try write("data.csv", "city,nights\nParis,3\nRome,2\n")
        XCTAssertTrue(PDFDocument(url: try TableEngine.convert(csv, to: .pdf))?.string?.contains("Paris") == true)
        XCTAssertEqual(try TableEngine.convert(csv, to: .png).pathExtension, "png")
    }

    func test_hugeTableIsRefusedForPDFButFineForTSV() throws {
        let csv = try write("big.csv", (0...TableEngine.maxRenderedRows).map { "row\($0),x" }.joined(separator: "\n"))
        XCTAssertThrowsError(try TableEngine.convert(csv, to: .pdf))
        XCTAssertNoThrow(try TableEngine.convert(csv, to: .tsv))
    }
}

final class SubtitleEngineTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private let srt = "\u{FEFF}1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hello</i> there\r\n\r\n2\r\n00:01:02,250 --> 00:01:04,000\r\nSecond line\r\n"
    private let vtt = "WEBVTT\n\nNOTE comment\n\nintro\n00:01.000 --> 00:02.500 align:start\nHello there\n\n00:01:02.250 --> 00:01:04.000\nSecond line\n"

    func test_parsesSRTAndVTTIntoTheSameCues() {
        let a = SubtitleEngine.parse(srt), b = SubtitleEngine.parse(vtt)
        XCTAssertEqual(a.count, 2)
        XCTAssertEqual(a.map(\.start), [1.0, 62.25])
        XCTAssertEqual(a.map(\.end), b.map(\.end))
        XCTAssertEqual(b[0].text, "Hello there")
    }

    func test_srtToVTTFormat() throws {
        let url = dir.appendingPathComponent("movie.srt")
        try srt.write(to: url, atomically: true, encoding: .utf8)
        let out = try String(contentsOf: try SubtitleEngine.convert(url, to: .vtt), encoding: .utf8)
        XCTAssertTrue(out.hasPrefix("WEBVTT\n\n"))
        XCTAssertTrue(out.contains("00:00:01.000 --> 00:00:02.500"))
        XCTAssertTrue(out.contains("<i>Hello</i> there"), "styling tags are valid in VTT")
    }

    func test_vttToSRTFormat() throws {
        let url = dir.appendingPathComponent("movie.vtt")
        try vtt.write(to: url, atomically: true, encoding: .utf8)
        let out = try String(contentsOf: try SubtitleEngine.convert(url, to: .srt), encoding: .utf8)
        XCTAssertTrue(out.hasPrefix("1\n00:00:01,000 --> 00:00:02,500\nHello there\n\n2\n"))
    }

    func test_toTXTKeepsOnlySpokenLinesWithoutTags() throws {
        let url = dir.appendingPathComponent("movie.srt")
        try srt.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(try String(contentsOf: try SubtitleEngine.convert(url, to: .txt), encoding: .utf8), "Hello there\nSecond line\n")
    }

    func test_targets() {
        XCTAssertEqual(SubtitleEngine.targets(for: [URL(fileURLWithPath: "/a/m.srt")]), [.vtt, .txt])
        XCTAssertEqual(SubtitleEngine.targets(for: [URL(fileURLWithPath: "/a/m.vtt")]), [.srt, .txt])
    }

    func test_fileWithNoCuesIsRejected() throws {
        let url = dir.appendingPathComponent("empty.srt")
        try "nothing here".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try SubtitleEngine.convert(url, to: .vtt))
    }
}

final class ArchiveEngineTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func run(_ tool: String, _ args: [String], in folder: URL? = nil) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        if let folder { p.currentDirectoryURL = folder }
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
    }

    /// project/ { a.txt, sub/b.txt } zipped with or without the parent folder.
    private func makeZip(keepParent: Bool) throws -> URL {
        let project = dir.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try "A".write(to: project.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "B".write(to: project.appendingPathComponent("sub/b.txt"), atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("bundle.zip")
        try run("/usr/bin/ditto", ["-c", "-k"] + (keepParent ? ["--keepParent"] : []) + [project.path, zip.path])
        try FileManager.default.removeItem(at: project)
        return zip
    }

    func test_targets() {
        XCTAssertEqual(ArchiveEngine.targets(for: [URL(fileURLWithPath: "/a/x.zip")]), [.extract, .tarGz])
        XCTAssertEqual(ArchiveEngine.targets(for: [URL(fileURLWithPath: "/a/x.tar.gz")]), [.extract, .zip])
        XCTAssertEqual(ArchiveEngine.targets(for: [URL(fileURLWithPath: "/a/x.tgz")]), [.extract, .zip])
        XCTAssertEqual(ArchiveEngine.targets(for: [URL(fileURLWithPath: "/a/x.gz")]), [.extract])
        XCTAssertTrue(ArchiveEngine.targets(for: [URL(fileURLWithPath: "/a/x.rar")]).isEmpty)
    }

    func test_extractsLooseFilesIntoFolderNamedAfterArchive() throws {
        let output = try ArchiveEngine.run(.extract, on: try makeZip(keepParent: false))
        XCTAssertEqual(output.lastPathComponent, "bundle")
        XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("sub/b.txt"), encoding: .utf8), "B")
    }

    func test_singleTopFolderIsNotDoubleNested() throws {
        let output = try ArchiveEngine.run(.extract, on: try makeZip(keepParent: true))
        XCTAssertEqual(output.lastPathComponent, "project")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.appendingPathComponent("a.txt").path))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).allSatisfy { !$0.hasPrefix(".clutchfiles") }, "no temp folders left")
    }

    func test_zipToTarGzAndBack() throws {
        let targz = try ArchiveEngine.run(.tarGz, on: try makeZip(keepParent: false))
        XCTAssertEqual(targz.lastPathComponent, "bundle.tar.gz")
        let zip = try ArchiveEngine.run(.zip, on: targz)
        XCTAssertEqual(zip.lastPathComponent, "bundle 2.zip")
        let extracted = try ArchiveEngine.run(.extract, on: zip)
        XCTAssertEqual(try String(contentsOf: extracted.appendingPathComponent("a.txt"), encoding: .utf8), "A")
    }

    func test_gzipSingleFile() throws {
        let file = dir.appendingPathComponent("notes.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        try run("/usr/bin/gzip", [file.path])
        let output = try ArchiveEngine.run(.extract, on: dir.appendingPathComponent("notes.txt.gz"))
        XCTAssertEqual(output.lastPathComponent, "notes.txt")
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "hello")
    }

    func test_pathTraversalEntriesCannotEscapeTheFolder() throws {
        let inner = dir.appendingPathComponent("payload")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try "evil".write(to: inner.appendingPathComponent("evil.txt"), atomically: true, encoding: .utf8)
        let tar = dir.appendingPathComponent("trap.tar")
        try run("/usr/bin/tar", ["-cf", tar.path, "-s", ",^,../../,", "evil.txt"], in: inner)
        _ = try? ArchiveEngine.run(.extract, on: tar)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.deletingLastPathComponent().appendingPathComponent("evil.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("evil.txt").path))
    }

    func test_zipBombStyleArchivesAreRefusedBeforeExtracting() throws {
        let zip = try makeZip(keepParent: false)
        let tight = ArchiveEngine.Limits(maxArchiveBytes: 1_000_000_000, maxExtractedBytes: 1, maxEntries: 50_000)
        XCTAssertThrowsError(try ArchiveEngine.run(.extract, on: zip, limits: tight)) {
            guard case ArchiveEngine.Failure.tooLargeWhenExtracted? = $0 as? ArchiveEngine.Failure else { return XCTFail("\($0)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("bundle").path))
    }

    func test_corruptArchiveFailsCleanly() throws {
        let bad = dir.appendingPathComponent("bad.zip")
        try Data("not a zip".utf8).write(to: bad)
        XCTAssertThrowsError(try ArchiveEngine.run(.extract, on: bad))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["bad.zip"])
    }
}
