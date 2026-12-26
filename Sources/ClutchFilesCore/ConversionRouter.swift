import Foundation

/// Decides which conversion targets the wheel offers for a dragged selection.
public enum ConversionRouter {
    /// Wheel order: most commonly wanted targets first.
    static let preferredOrder: [ImageFormat] = [.jpg, .png, .webp, .heic, .avif, .pdf, .tiff, .gif, .bmp]

    public static func targets(for urls: [URL]) -> [ImageFormat] {
        let inputFormats = urls.map(ImageFormat.init(detecting:))
        guard !inputFormats.isEmpty, !inputFormats.contains(nil) else { return [] }

        let sources = Set(inputFormats.compactMap { $0 })
        // A target is pointless only when every input is already in that format.
        return preferredOrder.filter { $0.isWritable && !(sources.count == 1 && sources.contains($0)) }
    }
}
