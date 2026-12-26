import CoreGraphics
import Foundation
import ImageIO

public struct MetadataField: Identifiable, Equatable, Sendable {
    public let group: String
    public let name: String
    public let value: String
    public var id: String { "\(group).\(name)" }
}

/// Fields the user can type new values into.
public enum MetadataKey: String, CaseIterable, Sendable {
    case author, description, copyright, cameraMake, cameraModel, dateTaken

    public var title: String {
        switch self {
        case .author: return "Author"
        case .description: return "Description"
        case .copyright: return "Copyright"
        case .cameraMake: return "Camera make"
        case .cameraModel: return "Camera model"
        case .dateTaken: return "Date taken"
        }
    }

    var dictionary: CFString {
        self == .dateTaken ? kCGImagePropertyExifDictionary : kCGImagePropertyTIFFDictionary
    }

    /// PNG files store a few text fields in their own chunk.
    var pngProperty: CFString? {
        switch self {
        case .author: return kCGImagePropertyPNGAuthor
        case .description: return kCGImagePropertyPNGDescription
        case .copyright: return kCGImagePropertyPNGCopyright
        case .cameraMake, .cameraModel, .dateTaken: return nil
        }
    }

    var property: CFString {
        switch self {
        case .author: return kCGImagePropertyTIFFArtist
        case .description: return kCGImagePropertyTIFFImageDescription
        case .copyright: return kCGImagePropertyTIFFCopyright
        case .cameraMake: return kCGImagePropertyTIFFMake
        case .cameraModel: return kCGImagePropertyTIFFModel
        case .dateTaken: return kCGImagePropertyExifDateTimeOriginal
        }
    }
}

public struct MetadataChanges: Equatable, Sendable {
    public var removeAll: Bool
    public var removeLocation: Bool
    public var values: [MetadataKey: String]

    public init(removeAll: Bool = false, removeLocation: Bool = false, values: [MetadataKey: String] = [:]) {
        self.removeAll = removeAll
        self.removeLocation = removeLocation
        self.values = values
    }
}

/// Reads, edits and strips EXIF/GPS/TIFF/IPTC metadata without re-encoding the pixels.
public enum MetadataEditor {
    static let groupNames: [(CFString, String)] = [
        (kCGImagePropertyTIFFDictionary, "Camera"), (kCGImagePropertyExifDictionary, "Exif"),
        (kCGImagePropertyGPSDictionary, "Location"), (kCGImagePropertyIPTCDictionary, "IPTC"),
        (kCGImagePropertyPNGDictionary, "PNG"), (kCGImagePropertyExifAuxDictionary, "Lens"),
    ]

    public static func fields(of url: URL) throws -> [MetadataField] {
        let properties = try loadProperties(url)
        var result: [MetadataField] = []
        for (key, value) in properties {
            if let text = displayString(value) {
                result.append(MetadataField(group: "File", name: key as String, value: text))
            }
        }
        for (dictionaryKey, group) in groupNames {
            guard let dictionary = properties[dictionaryKey] as? [CFString: Any] else { continue }
            for (key, value) in dictionary {
                if let text = displayString(value) {
                    result.append(MetadataField(group: group, name: key as String, value: text))
                }
            }
        }
        return result.sorted { ($0.group, $0.name) < ($1.group, $1.name) }
    }

    public static func editableValues(of url: URL) throws -> [MetadataKey: String] {
        let properties = try loadProperties(url)
        var values: [MetadataKey: String] = [:]
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        for key in MetadataKey.allCases {
            let value = (properties[key.dictionary] as? [CFString: Any])?[key.property] ?? key.pngProperty.flatMap { png?[$0] }
            if let value, let text = displayString(value) {
                values[key] = text
            }
        }
        return values
    }

    public static func hasLocation(_ url: URL) throws -> Bool {
        let gps = try loadProperties(url)[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        return gps?[kCGImagePropertyGPSLatitude] != nil
    }

    /// Writes an edited copy next to the original.
    public static func apply(_ changes: MetadataChanges, to url: URL) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source), CGImageSourceGetCount(source) > 0 else {
            throw ImageEditError.unreadableSource
        }
        let format = ImageFormat(utTypeIdentifier: type as String) ?? ImageFormat(url: url) ?? .png
        let data = try rewrite(source, type: type, format: format, changes: changes)
        return try ImageEncoder.write(data, nextTo: url, format: format.isWritable ? format : .png, suffix: "metadata")
    }

    /// Re-encodes the decoded pixels with an explicit property set; works for every format.
    /// Lossy formats use maximum quality so the copy is visually identical.
    /// (Editing a copied CGImageMetadata crashes ImageIO when dc:creator is an array, so we don't.)
    private static func rewrite(_ source: CGImageSource, type: CFString, format: ImageFormat,
                                changes: MetadataChanges) throws -> Data {
        // Upright pixels, like every other output: removing metadata must not remove the rotation.
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, uprightOptions(source) as CFDictionary) else {
            throw ImageEditError.unreadableSource
        }
        var original = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        if var tiff = original[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            original[kCGImagePropertyTIFFDictionary] = tiff
        }
        var properties: [CFString: Any] = [kCGImagePropertyOrientation: 1]
        if !changes.removeAll {
            for (key, _) in groupNames {
                if let dictionary = original[key] { properties[key] = dictionary }
            }
            if changes.removeLocation { properties.removeValue(forKey: kCGImagePropertyGPSDictionary) }
        }
        for (key, value) in changes.values {
            var dictionary = (properties[key.dictionary] as? [CFString: Any]) ?? [:]
            dictionary[key.property] = value
            properties[key.dictionary] = dictionary
            if let pngKey = key.pngProperty {
                var png = (properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]) ?? [:]
                png[pngKey] = value
                properties[kCGImagePropertyPNGDictionary] = png
            }
        }
        let target = format.isWritable ? format : .png
        let data = try ImageEncoder.encode(image, as: target, quality: 1.0, properties: properties)
        guard changes.removeAll else { return data }
        return strippedOfXMP(data, type: target.utType.identifier as CFString)
    }

    private static func uprightOptions(_ source: CGImageSource) -> [CFString: Any] {
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let longest = max(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0, 1)
        return [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true]
    }

    /// ImageIO may carry fields in XMP even when the property dictionaries are gone; drop it losslessly.
    private static func strippedOfXMP(_ data: Data, type: CFString) -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return data }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil) else { return data }
        let options: [CFString: Any] = [kCGImageMetadataShouldExcludeXMP: true, kCGImageMetadataShouldExcludeGPS: true]
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else { return data }
        return output as Data
    }

    private static func loadProperties(_ url: URL) throws -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw ImageEditError.unreadableSource
        }
        return properties
    }

    private static func displayString(_ value: Any) -> String? {
        switch value {
        case let string as String: return string.isEmpty ? nil : string
        case let number as NSNumber: return number.stringValue
        case let array as [Any]:
            let parts = array.compactMap(displayString)
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        default: return nil
        }
    }
}
