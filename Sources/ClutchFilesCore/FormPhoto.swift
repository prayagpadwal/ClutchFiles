import CoreGraphics
import Foundation
import ImageIO

public struct PixelSize: Equatable, Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    static let centimetersPerInch = 2.54

    /// Physical print size at a DPI, the way forms usually state it ("3.5 × 4.5 cm").
    public init(centimetersWide width: Double, high height: Double, dpi: Int) {
        self.width = Int((width / Self.centimetersPerInch * Double(dpi)).rounded())
        self.height = Int((height / Self.centimetersPerInch * Double(dpi)).rounded())
    }
}

/// What an upload form demands: optionally an exact pixel size, and a file-size window.
public struct FormPhotoSpec: Equatable, Hashable, Sendable {
    /// nil = keep the crop's shape and only shrink as much as needed ("compress to 20 KB").
    public var size: PixelSize?
    public var maxBytes: Int
    public var minBytes: Int?
    public var dpi: Int

    public init(size: PixelSize?, maxBytes: Int, minBytes: Int? = nil, dpi: Int = 300) {
        self.size = size
        self.maxBytes = maxBytes
        self.minBytes = minBytes
        self.dpi = dpi
    }

    public init(width: Int, height: Int, maxBytes: Int, minBytes: Int? = nil, dpi: Int = 300) {
        self.init(size: PixelSize(width: width, height: height), maxBytes: maxBytes, minBytes: minBytes, dpi: dpi)
    }

    /// Crop shape required by the size, or nil when any shape is allowed.
    public var aspect: CGFloat? { size.map { CGFloat($0.width) / CGFloat($0.height) } }

    public struct Preset: Hashable, Sendable {
        public let name: String
        public let spec: FormPhotoSpec
    }

    private static func underKB(_ kb: Int) -> Preset {
        Preset(name: "Under \(kb) KB (any size)", spec: FormPhotoSpec(size: nil, maxBytes: kb * 1000))
    }

    /// Mirrors what the most-used online resizers offer (Pi7, GovtPhotoResizer, IMResizer, SimpleImageResizer):
    /// plain KB targets plus form presets whose size *and* KB window those sites publish.
    public static let presets: [Preset] = [
        underKB(10), underKB(20), underKB(50), underKB(100), underKB(200),
        Preset(name: "Passport-size 3.5×4.5 cm · 20–50 KB (SSC photo)",
               spec: FormPhotoSpec(size: PixelSize(centimetersWide: 3.5, high: 4.5, dpi: 300), maxBytes: 50_000, minBytes: 20_000)),
        Preset(name: "NEET 275×354 px · 10–200 KB",
               spec: FormPhotoSpec(width: 275, height: 354, maxBytes: 200_000, minBytes: 10_000)),
        Preset(name: "RRB 200×230 px · 20–50 KB",
               spec: FormPhotoSpec(width: 200, height: 230, maxBytes: 50_000, minBytes: 20_000)),
        Preset(name: "Signature 6×2 cm · 10–20 KB (SSC signature)",
               spec: FormPhotoSpec(size: PixelSize(centimetersWide: 6, high: 2, dpi: 300), maxBytes: 20_000, minBytes: 10_000)),
        Preset(name: "US visa/passport 2×2 in · 600×600 · under 240 KB",
               spec: FormPhotoSpec(width: 600, height: 600, maxBytes: 240_000)),
    ]
}

public enum FormPhotoError: Error, Equatable, LocalizedError {
    case invalidSpec
    /// Even the lowest quality is bigger than allowed; carries that smallest size.
    case cannotFit(smallestBytes: Int)
    /// Even the highest quality is smaller than the required minimum.
    case tooSmall(largestBytes: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidSpec:
            return "Check the numbers: width, height and size must be positive, and the minimum below the maximum."
        case .cannotFit(let bytes):
            return "At this pixel size the smallest possible file is \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)). Use smaller dimensions or a larger size limit."
        case .tooSmall(let bytes):
            return "At this pixel size the largest possible file is \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)), below the minimum. Use larger dimensions or a lower minimum."
        }
    }
}

public struct FormPhotoResult: Equatable, Sendable {
    public let data: Data
    public let quality: Double
}

/// Makes a JPEG with exact dimensions that is guaranteed to land inside the size window.
public enum FormPhotoMaker {
    /// Face height as a share of the photo height — typical of passport-style framing.
    public static let faceHeightFraction: CGFloat = 0.5
    /// Where the face center sits, from the top of the crop.
    static let faceCenterFromTop: CGFloat = 0.45
    static let minimumQuality = 0.02
    static let searchSteps = 12

    public static func suggestedCrop(imageSize: CGSize, face: CGRect?, aspect: CGFloat) -> CGRect {
        let largest = AspectRatio(width: aspect, height: 1).largestRect(in: imageSize)
        guard let face, face.height > 0 else { return largest }
        var height = min(face.height / faceHeightFraction, largest.height)
        var width = height * aspect
        if width > largest.width {
            width = largest.width
            height = width / aspect
        }
        var crop = CGRect(x: face.midX - width / 2, y: face.midY - height * faceCenterFromTop, width: width, height: height)
        crop.origin.x = min(max(crop.minX, 0), imageSize.width - width)
        crop.origin.y = min(max(crop.minY, 0), imageSize.height - height)
        return crop
    }

    static let downscaleFactor: CGFloat = 0.85
    static let minimumSide: CGFloat = 32

    public static func make(from image: CGImage, crop: CGRect, spec: FormPhotoSpec) throws -> FormPhotoResult {
        guard spec.maxBytes > 0, (spec.minBytes ?? 0) <= spec.maxBytes,
              spec.size.map({ $0.width > 0 && $0.height > 0 }) ?? true else {
            throw FormPhotoError.invalidSpec
        }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let cropped = image.cropping(to: crop.integral.intersection(bounds)) else { throw ImageEditError.emptySelection }

        if let size = spec.size {
            let sized = try ImageEncoder.flattened(try Canvas.resized(cropped, to: CGSize(width: size.width, height: size.height)))
            return try fit(sized, spec: spec)
        }
        // Size-only: keep the shape, shrink step by step until the file fits.
        var current = try ImageEncoder.flattened(cropped)
        while true {
            do {
                return try fit(current, spec: spec)
            } catch FormPhotoError.cannotFit(let smallest) {
                let next = CGSize(width: CGFloat(current.width) * downscaleFactor, height: CGFloat(current.height) * downscaleFactor)
                guard min(next.width, next.height) >= minimumSide else { throw FormPhotoError.cannotFit(smallestBytes: smallest) }
                current = try Canvas.resized(current, to: next)
            }
        }
    }

    /// Highest JPEG quality inside [minBytes, maxBytes] at the image's current pixel size.
    private static func fit(_ image: CGImage, spec: FormPhotoSpec) throws -> FormPhotoResult {
        let properties: [CFString: Any] = [kCGImagePropertyDPIWidth: spec.dpi, kCGImagePropertyDPIHeight: spec.dpi]
        let encode = { (quality: Double) in try ImageEncoder.encode(image, as: .jpg, quality: quality, properties: properties) }

        let floor = try encode(minimumQuality)
        guard floor.count <= spec.maxBytes else { throw FormPhotoError.cannotFit(smallestBytes: floor.count) }

        var best = FormPhotoResult(data: floor, quality: minimumQuality)
        var low = minimumQuality, high = 1.0
        for _ in 0..<searchSteps {
            let quality = (low + high) / 2
            let data = try encode(quality)
            if data.count <= spec.maxBytes {
                best = FormPhotoResult(data: data, quality: quality)
                low = quality
            } else {
                high = quality
            }
        }
        if let minBytes = spec.minBytes, best.data.count < minBytes {
            let top = try encode(1.0)
            guard top.count >= minBytes, top.count <= spec.maxBytes else { throw FormPhotoError.tooSmall(largestBytes: top.count) }
            best = FormPhotoResult(data: top, quality: 1.0)
        }
        return best
    }
}
