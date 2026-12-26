import XCTest
@testable import ClutchFilesCore

final class ImageFormatTests: XCTestCase {
    func test_detectsFormatFromExtensionCaseInsensitively() {
        XCTAssertEqual(ImageFormat(url: URL(fileURLWithPath: "/a/photo.PNG")), .png)
        XCTAssertEqual(ImageFormat(url: URL(fileURLWithPath: "/a/photo.jpeg")), .jpg)
        XCTAssertEqual(ImageFormat(url: URL(fileURLWithPath: "/a/scan.tif")), .tiff)
    }

    func test_returnsNilForUnsupportedExtension() {
        XCTAssertNil(ImageFormat(url: URL(fileURLWithPath: "/a/notes.txt")))
        XCTAssertNil(ImageFormat(url: URL(fileURLWithPath: "/a/folder")))
    }
}
