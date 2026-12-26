import XCTest
@testable import ClutchFilesCore

final class FilePlacesTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("FilePlaces-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testStandardFoldersAlwaysComeFirst() {
        let names = FilePlaces.all(home: home).map(\.name)
        XCTAssertEqual(names, ["Desktop", "Documents", "Downloads"])
    }

    func testICloudDriveAndCloudFoldersAreAddedWhenPresent() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"),
                               withIntermediateDirectories: true)
        for name in ["OneDrive-Personal", "Dropbox", "GoogleDrive-me@example.com"] {
            try fm.createDirectory(at: home.appendingPathComponent("Library/CloudStorage/\(name)"), withIntermediateDirectories: true)
        }
        let places = FilePlaces.all(home: home)
        XCTAssertEqual(places.map(\.name), ["Desktop", "Documents", "Downloads", "iCloud Drive",
                                            "Dropbox", "Google Drive (me@example.com)", "OneDrive (Personal)"])
        XCTAssertEqual(places.last?.url.lastPathComponent, "OneDrive-Personal")
    }

    func testCloudFolderNames() {
        XCTAssertEqual(FilePlaces.displayName(ofCloudFolder: "OneDrive-Personal"), "OneDrive (Personal)")
        XCTAssertEqual(FilePlaces.displayName(ofCloudFolder: "OneDrive-SharedLibraries-Contoso"), "OneDrive (SharedLibraries-Contoso)")
        XCTAssertEqual(FilePlaces.displayName(ofCloudFolder: "Box-Box"), "Box (Box)")
        XCTAssertEqual(FilePlaces.displayName(ofCloudFolder: "Dropbox"), "Dropbox")
        XCTAssertEqual(FilePlaces.displayName(ofCloudFolder: "GoogleDrive-me@example.com"), "Google Drive (me@example.com)")
    }

    func testHiddenFoldersInCloudStorageAreIgnored() throws {
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/CloudStorage/.Trash"),
                                                withIntermediateDirectories: true)
        XCTAssertEqual(FilePlaces.all(home: home).count, 3)
    }
}
