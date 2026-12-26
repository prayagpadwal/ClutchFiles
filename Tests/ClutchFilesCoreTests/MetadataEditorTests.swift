import XCTest
@testable import ClutchFilesCore

final class MetadataEditorTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws { dir = try TestImages.makeDirectory() }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func photoWithMetadata() throws -> URL {
        let props: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Canon", kCGImagePropertyTIFFModel: "EOS R5",
                                             kCGImagePropertyTIFFArtist: "Alice"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:05:01 10:00:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 48.85, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 2.35, kCGImagePropertyGPSLongitudeRef: "E"],
        ]
        return try TestImages.write(TestImages.cgImage(width: 40, height: 30), to: dir.appendingPathComponent("trip.jpg"),
                                    type: .jpeg, properties: props)
    }

    func test_listsFieldsGroupedWithReadableValues() throws {
        let fields = try MetadataEditor.fields(of: try photoWithMetadata())
        XCTAssertTrue(fields.contains { $0.group == "Camera" && $0.name == "Make" && $0.value == "Canon" })
        XCTAssertTrue(fields.contains { $0.group == "Location" && $0.name == "Latitude" })
        XCTAssertTrue(fields.contains { $0.group == "Exif" && $0.name == "DateTimeOriginal" })
    }

    func test_readsEditableValues() throws {
        let values = try MetadataEditor.editableValues(of: try photoWithMetadata())
        XCTAssertEqual(values[.author], "Alice")
        XCTAssertEqual(values[.cameraModel], "EOS R5")
        XCTAssertEqual(values[.dateTaken], "2024:05:01 10:00:00")
    }

    func test_removeLocationStripsGPSOnly() throws {
        let output = try MetadataEditor.apply(MetadataChanges(removeLocation: true), to: try photoWithMetadata())
        let props = try TestImages.properties(output)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        XCTAssertEqual((props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] as? String, "Canon")
        XCTAssertFalse(try MetadataEditor.hasLocation(output))
    }

    func test_removeAllStripsCameraLocationAndDates() throws {
        let source = try photoWithMetadata()
        XCTAssertTrue(try MetadataEditor.hasLocation(source))
        let output = try MetadataEditor.apply(MetadataChanges(removeAll: true), to: source)
        let props = try TestImages.properties(output)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        XCTAssertNil((props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake])
        XCTAssertNil((props[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal])
        XCTAssertEqual(try TestImages.load(output).width, 40)
    }

    func test_setsEditableFields() throws {
        let changes = MetadataChanges(values: [.author: "Bob", .copyright: "© Bob 2026", .description: "Eiffel"])
        let output = try MetadataEditor.apply(changes, to: try photoWithMetadata())
        let values = try MetadataEditor.editableValues(of: output)
        XCTAssertEqual(values[.author], "Bob")
        XCTAssertEqual(values[.copyright], "© Bob 2026")
        XCTAssertEqual(values[.description], "Eiffel")
        XCTAssertEqual(values[.cameraMake], "Canon")
        XCTAssertEqual(output.lastPathComponent, "trip metadata.jpg")
    }

    func test_originalIsUntouched() throws {
        let source = try photoWithMetadata()
        let before = try Data(contentsOf: source)
        _ = try MetadataEditor.apply(MetadataChanges(removeAll: true), to: source)
        XCTAssertEqual(try Data(contentsOf: source), before)
    }

    func test_worksOnPNG() throws {
        let source = try TestImages.write(TestImages.cgImage(width: 10, height: 10), to: dir.appendingPathComponent("p.png"))
        let output = try MetadataEditor.apply(MetadataChanges(values: [.author: "Zed"]), to: source)
        XCTAssertEqual(try MetadataEditor.editableValues(of: output)[.author], "Zed")
    }
}
