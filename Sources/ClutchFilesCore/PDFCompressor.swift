import CoreGraphics
import Foundation
import ImageIO
import PDFKit

public struct PDFCompressionResult: Equatable, Sendable {
    public let url: URL
    public let originalBytes: Int
    public let compressedBytes: Int
    /// True when the size target could only be met by turning pages into pictures.
    public let pagesBecameImages: Bool

    /// What the person should know about the result, if anything.
    public var note: String? {
        pagesBecameImages ? "To reach this size, pages were saved as pictures, so their text can't be selected or searched." : nil
    }
}

/// Shrinks PDFs. First keeps everything (text stays text) and only re-encodes images; if a size
/// target still isn't met, pages are saved as JPEG pictures at falling resolutions.
/// Never writes a bigger file or one over the target (Output Contract C5).
public enum PDFCompressor {
    public enum Target: Equatable, Sendable {
        /// Best size that keeps text selectable.
        case standard
        case maxBytes(Int)
    }

    /// Only used as the context's initial box; every page sets its own.
    static let defaultPageSize = CGSize(width: 612, height: 792)

    /// Picture fallbacks, best first: (dots per inch, JPEG quality).
    static let pictureLevels: [(dpi: CGFloat, quality: Double)] = [(150, 0.7), (120, 0.6), (96, 0.5), (72, 0.4), (60, 0.3)]

    /// Same target for every file; bad files are listed instead of stopping the batch.
    public static func compress(_ urls: [URL], target: Target) -> BatchReport<PDFCompressionResult> {
        BatchReport.run(urls) { try compress($0, target: target) }
    }

    /// All results together stay under `total` (e.g. an email limit).
    public static func compress(_ urls: [URL], fittingTotal total: Int) -> BatchReport<PDFCompressionResult> {
        let shares = SizeBudget.shares(of: total, across: urls)
        return BatchReport.run(urls) { try compress($0, target: .maxBytes(shares[$0] ?? total)) }
    }

    public static func compress(_ url: URL, target: Target) throws -> PDFCompressionResult {
        let document = try PDFEngine.open(url)
        let originalBytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let limit: Int? = { if case .maxBytes(let bytes) = target { return bytes } else { return nil } }()
        if let limit, originalBytes <= limit { throw CompressionFailure.alreadyFits(limit: limit) }

        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("clutchfiles-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        var best = try keepingText(document, in: workspace)
        var becameImages = false
        if let limit, best.bytes > limit {
            for (index, level) in pictureLevels.enumerated() {
                let candidate = try asPictures(document, dpi: level.dpi, quality: level.quality,
                                               to: workspace.appendingPathComponent("pictures-\(index).pdf"))
                if candidate.bytes < best.bytes {
                    best = candidate
                    becameImages = true
                }
                if candidate.bytes <= limit { break }
            }
            if best.bytes > limit { throw CompressionFailure.cannotReach(limit: limit, smallest: best.bytes) }
        }
        // With a target the file is over it, so any copy under it is worth saving.
        guard limit != nil || CompressionRule.isWorthSaving(original: originalBytes, compressed: best.bytes) else {
            throw CompressionFailure.alreadySmall
        }

        let destination = try place(best.url, nextTo: url)
        return PDFCompressionResult(url: destination, originalBytes: originalBytes, compressedBytes: best.bytes,
                                    pagesBecameImages: becameImages)
    }

    private struct Candidate {
        let url: URL
        let bytes: Int
    }

    /// PDFKit's own optimizer: downsamples and JPEG-encodes images, leaves text and vectors alone.
    private static func keepingText(_ document: PDFDocument, in folder: URL) throws -> Candidate {
        let output = folder.appendingPathComponent("optimized.pdf")
        var options: [PDFDocumentWriteOption: Any] = [:]
        if #available(macOS 13.4, *) {
            options = [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true]
        } // older macOS: only the picture fallback can shrink images
        guard document.write(to: output, withOptions: options) else { throw PDFEngineError.writeFailed }
        return Candidate(url: output, bytes: try size(of: output))
    }

    /// Every page rendered on white and stored as one JPEG, keeping each page's printed size.
    private static func asPictures(_ document: PDFDocument, dpi: CGFloat, quality: Double, to output: URL) throws -> Candidate {
        var firstBox = CGRect(origin: .zero, size: defaultPageSize)
        guard let context = CGContext(output as CFURL, mediaBox: &firstBox, nil) else { throw PDFEngineError.writeFailed }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let rendered = try PDFEngine.render(page, dpi: dpi)
            let jpeg = try ImageEncoder.encode(rendered, as: .jpg, quality: quality)
            guard let provider = CGDataProvider(data: jpeg as CFData),
                  let picture = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                throw PDFEngineError.writeFailed
            }
            var box = CGRect(x: 0, y: 0, width: CGFloat(picture.width) * 72 / dpi, height: CGFloat(picture.height) * 72 / dpi)
            let info = [kCGPDFContextMediaBox as String: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary
            context.beginPDFPage(info)
            context.draw(picture, in: box)
            context.endPDFPage()
        }
        context.closePDF()
        return Candidate(url: output, bytes: try size(of: output))
    }

    private static func place(_ file: URL, nextTo source: URL) throws -> URL {
        for _ in 0..<OutputNamer.maxAttempts {
            let destination = OutputNamer.destination(for: source, fileExtension: "pdf", suffix: "compressed")
            do {
                try FileManager.default.copyItem(at: file, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw PDFEngineError.writeFailed
    }

    private static func size(of url: URL) throws -> Int {
        guard let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw PDFEngineError.writeFailed }
        return bytes
    }
}
