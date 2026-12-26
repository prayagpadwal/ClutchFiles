import CoreGraphics
import Foundation

public struct CompressionOptions: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        /// Encoder quality 0…1.
        case quality(Double)
        /// Largest acceptable file size in bytes.
        case maxBytes(Int)
        /// Fraction of the original file size, e.g. 0.3 for "30% of original".
        case percentOfOriginal(Double)
    }

    public var target: Target
    /// Longest side in pixels; never upscales.
    public var maxDimension: Int?

    public init(target: Target, maxDimension: Int? = nil) {
        self.target = target
        self.maxDimension = maxDimension
    }
}

public struct CompressionResult: Equatable, Sendable {
    public let url: URL
    public let originalBytes: Int
    public let compressedBytes: Int

    public var reductionPercent: Int {
        guard originalBytes > 0 else { return 0 }
        return 100 - Int((Double(compressedBytes) / Double(originalBytes) * 100).rounded())
    }
}

/// Why Compress wrote nothing. The first two mean the original is already fine.
public enum CompressionFailure: Error, Equatable, SkippableError {
    case alreadySmall
    case alreadyFits(limit: Int)
    case cannotReach(limit: Int, smallest: Int)

    public var errorDescription: String? {
        switch self {
        case .alreadySmall:
            return "Already as small as these settings make it, so no copy was made."
        case .alreadyFits(let limit):
            return "Already under \(ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file)), so no copy was made."
        case .cannotReach(let limit, let smallest):
            return "Can't get under \(ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file)). "
                + "The smallest possible is \(ByteCountFormatter.string(fromByteCount: Int64(smallest), countStyle: .file))."
        }
    }
}

/// Shrinks images by re-encoding (and optionally resizing) them.
/// Never writes a copy that is bigger than the original or misses a size target (Output Contract C5).
public enum ImageCompressor {
    static let minimumQuality = 0.05
    static let maximumQuality = 0.95
    static let searchSteps = 8
    static let downscaleFactor: CGFloat = 0.8
    static let minimumDimension: CGFloat = 32

    /// Lossy formats stay as they are; everything else becomes JPG.
    public static func outputFormat(for source: ImageFormat) -> ImageFormat {
        switch source {
        case .heic, .avif, .jpg: return source
        default: return .jpg
        }
    }

    /// Compresses every file; files that fail or need nothing are listed instead of stopping the batch.
    public static func compress(_ urls: [URL], options: CompressionOptions) -> BatchReport<CompressionResult> {
        BatchReport.run(urls) { try compress($0, options: options) }
    }

    /// All results together stay under `total` (e.g. an email limit); each file gets a share by size.
    public static func compress(_ urls: [URL], fittingTotal total: Int, maxDimension: Int? = nil) -> BatchReport<CompressionResult> {
        let shares = SizeBudget.shares(of: total, across: urls)
        return BatchReport.run(urls) { url in
            try compress(url, options: CompressionOptions(target: .maxBytes(shares[url] ?? total), maxDimension: maxDimension))
        }
    }

    public static func compress(_ url: URL, options: CompressionOptions) throws -> CompressionResult {
        let source = try SourceImage.load(url)
        var image = source.image
        if let maxDimension = options.maxDimension {
            image = try downscaled(image, longestSide: CGFloat(maxDimension))
        }
        let resized = image.width != source.image.width

        // Transparent PNGs would turn white as JPG; keep them PNG (resize is their main saving).
        let transparent = source.format.supportsTransparency && image.alphaInfo.hasAlpha && hasTransparency(image)
        let format = transparent ? .png : outputFormat(for: source.format)
        let properties = source.propertiesForEditedCopy

        let limit: Int?
        switch options.target {
        case .quality: limit = nil
        case .maxBytes(let bytes): limit = bytes
        case .percentOfOriginal(let fraction): limit = Int(Double(source.fileSize) * fraction)
        }
        if let limit, source.fileSize <= limit, !resized { throw CompressionFailure.alreadyFits(limit: limit) }

        let data: Data
        if case .quality(let quality) = options.target {
            data = try ImageEncoder.encode(image, as: format, quality: quality, properties: properties)
        } else {
            data = try encode(image, as: format, fitting: limit ?? 0, properties: properties)
        }
        if let limit, data.count > limit { throw CompressionFailure.cannotReach(limit: limit, smallest: data.count) }
        if limit == nil, !resized, !CompressionRule.isWorthSaving(original: source.fileSize, compressed: data.count) {
            throw CompressionFailure.alreadySmall
        }

        let output = try ImageEncoder.write(data, nextTo: url, format: format, suffix: "compressed")
        return CompressionResult(url: output, originalBytes: source.fileSize, compressedBytes: data.count)
    }

    /// Binary-searches quality; if even the lowest quality is too big, shrinks the image and retries.
    static func encode(_ image: CGImage, as format: ImageFormat, fitting limit: Int,
                       properties: [CFString: Any]) throws -> Data {
        var current = image
        while true {
            if let data = try bestQualityData(current, as: format, fitting: limit, properties: properties) {
                return data
            }
            let longest = CGFloat(max(current.width, current.height))
            guard longest * downscaleFactor >= minimumDimension else {
                return try ImageEncoder.encode(current, as: format, quality: minimumQuality, properties: properties)
            }
            current = try downscaled(current, longestSide: longest * downscaleFactor)
        }
    }

    private static func bestQualityData(_ image: CGImage, as format: ImageFormat, fitting limit: Int,
                                        properties: [CFString: Any]) throws -> Data? {
        guard format.isLossy else {
            let data = try ImageEncoder.encode(image, as: format, properties: properties)
            return data.count <= limit ? data : nil
        }
        var low = minimumQuality, high = maximumQuality
        var best: Data?
        for _ in 0..<searchSteps {
            let quality = (low + high) / 2
            let data = try ImageEncoder.encode(image, as: format, quality: quality, properties: properties)
            if data.count <= limit {
                best = data
                low = quality
            } else {
                high = quality
            }
        }
        if best == nil {
            let floor = try ImageEncoder.encode(image, as: format, quality: minimumQuality, properties: properties)
            if floor.count <= limit { best = floor }
        }
        return best
    }

    static func downscaled(_ image: CGImage, longestSide: CGFloat) throws -> CGImage {
        let current = CGFloat(max(image.width, image.height))
        guard longestSide < current else { return image }
        let scale = longestSide / current
        return try Canvas.resized(image, to: CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale))
    }

    static func hasTransparency(_ image: CGImage) -> Bool {
        guard image.alphaInfo.hasAlpha, let rgba = try? Canvas.make(width: image.width, height: image.height) else { return false }
        Canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), context: rgba)
        guard let data = rgba.data else { return false }
        let bytes = data.bindMemory(to: UInt8.self, capacity: rgba.bytesPerRow * image.height)
        for row in 0..<image.height {
            for column in 0..<image.width where bytes[row * rgba.bytesPerRow + column * 4 + 3] < 255 {
                return true
            }
        }
        return false
    }
}

private extension CGImageAlphaInfo {
    var hasAlpha: Bool {
        switch self {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }
}
