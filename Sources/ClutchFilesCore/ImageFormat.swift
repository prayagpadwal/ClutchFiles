import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image formats the app converts between. PDF is output-only; WebP is input-only
/// until a WebP encoder is bundled (macOS can read WebP but not write it).
public enum ImageFormat: String, CaseIterable, Sendable {
    case jpg, png, webp, heic, avif, tiff, bmp, gif, pdf

    private static let extensionAliases: [String: ImageFormat] = [
        "jpg": .jpg, "jpeg": .jpg, "png": .png, "webp": .webp, "heic": .heic, "heif": .heic,
        "avif": .avif, "tif": .tiff, "tiff": .tiff, "bmp": .bmp, "gif": .gif,
    ]

    /// Detects a readable input format from the file extension. PDFs are not image inputs.
    public init?(url: URL) {
        guard let format = Self.extensionAliases[url.pathExtension.lowercased()] else { return nil }
        self = format
    }

    /// The format the file really is, read from its first bytes; falls back to the extension when the
    /// header isn't a known image (e.g. a truncated file). Catches WebPs saved from the web as ".jpg".
    public init?(detecting url: URL) {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let type = CGImageSourceGetType(source) as String?,
           let sniffed = ImageFormat(utTypeIdentifier: type), sniffed.isReadable {
            self = sniffed
            return
        }
        self.init(url: url)
    }

    public init?(utTypeIdentifier: String) {
        guard let match = Self.allCases.first(where: { $0.utType.identifier == utTypeIdentifier }) else { return nil }
        self = match
    }

    public static var readable: [ImageFormat] { allCases.filter(\.isReadable) }
    public static var writable: [ImageFormat] { allCases.filter(\.isWritable) }

    public var isReadable: Bool { self != .pdf }
    public var isWritable: Bool { self != .webp }

    public var fileExtension: String { rawValue }

    public var label: String { rawValue.uppercased() }

    public var utType: UTType {
        switch self {
        case .jpg: return .jpeg
        case .png: return .png
        case .webp: return .webP
        case .heic: return .heic
        case .avif: return UTType("public.avif") ?? .image
        case .tiff: return .tiff
        case .bmp: return .bmp
        case .gif: return .gif
        case .pdf: return .pdf
        }
    }

    /// Formats without an alpha channel need transparency flattened before encoding.
    public var supportsTransparency: Bool {
        switch self {
        case .png, .webp, .heic, .avif, .tiff, .gif, .pdf: return true
        case .jpg, .bmp: return false
        }
    }

    /// Whether a quality setting changes the encoded output.
    public var isLossy: Bool {
        switch self {
        case .jpg, .webp, .heic, .avif: return true
        case .png, .tiff, .bmp, .gif, .pdf: return false
        }
    }
}
