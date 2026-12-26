import Foundation

/// One slice on the Shift wheel, across every engine.
public enum ConversionChoice: Equatable, Sendable {
    case image(ImageFormat)
    /// Several photos → one PDF, one photo per page.
    case combinedPDF
    case ocrText
    case svg(ImageFormat)
    case animatedGIF(MediaFormat)
    case media(MediaFormat)
    case pdf(PDFOutput)
    case document(DocumentOutput)
    case table(TableOutput)
    case subtitle(SubtitleOutput)
    case archive(ArchiveEngine.Action)

    public var label: String {
        switch self {
        case .image(let format), .svg(let format): return format.label
        case .ocrText: return "TXT"
        case .combinedPDF: return "PDF"
        case .animatedGIF(let format), .media(let format): return format.label
        case .pdf(let output): return output.label
        case .document(let output): return output.label
        case .table(let output): return output.label
        case .subtitle(let output): return output.label
        case .archive(let action): return action.label
        }
    }

    /// True when the choice makes one output from all dropped files instead of one per file.
    public var combinesFiles: Bool { self == .combinedPDF }

    public var jobTitle: String {
        switch self {
        case .ocrText: return "Reading text"
        case .combinedPDF: return "Making one PDF"
        case .archive(.extract): return "Extracting"
        default: return "Converting to \(label)"
        }
    }
}

/// Decides what the Shift wheel offers for a drop, in popularity order, never more than `maxSlices`.
public enum ConversionCatalog {
    /// Beyond eight, slices get too thin to hit while dragging.
    public static let maxSlices = 8

    public static func choices(for urls: [URL], isAnimatedGIF: (URL) -> Bool = AnimatedGIF.isAnimated) -> [ConversionChoice] {
        Array(unbounded(for: urls, isAnimatedGIF: isAnimatedGIF).prefix(maxSlices))
    }

    private static func unbounded(for urls: [URL], isAnimatedGIF: (URL) -> Bool) -> [ConversionChoice] {
        guard !urls.isEmpty else { return [] }
        let svg = SVGRenderer.targets(for: urls)
        if !svg.isEmpty { return svg.map(ConversionChoice.svg) }

        if urls.allSatisfy({ $0.pathExtension.lowercased() == "gif" }), urls.allSatisfy(isAnimatedGIF) {
            return AnimatedGIF.videoTargets.map(ConversionChoice.animatedGIF) + [.image(.png), .image(.jpg), .image(.pdf)]
        }
        var images = ConversionRouter.targets(for: urls).map(ConversionChoice.image)
        if urls.count > 1, let pdf = images.firstIndex(of: .image(.pdf)) {
            images[pdf] = .combinedPDF // scans and applications want one document, not a PDF per photo
        }
        if !images.isEmpty {
            let textSlot = images.firstIndex { $0 == .image(.pdf) || $0 == .combinedPDF }.map { $0 + 1 } ?? images.endIndex
            images.insert(.ocrText, at: textSlot)
            return images
        }
        let families: [[ConversionChoice]] = [
            PDFRouter.targets(for: urls).map(ConversionChoice.pdf),
            DocumentRouter.targets(for: urls).map(ConversionChoice.document),
            TableEngine.targets(for: urls).map(ConversionChoice.table),
            SubtitleEngine.targets(for: urls).map(ConversionChoice.subtitle),
            ArchiveEngine.targets(for: urls).map(ConversionChoice.archive),
            MediaRouter.targets(for: urls).map(ConversionChoice.media),
        ]
        return families.first { !$0.isEmpty } ?? []
    }

    /// False when a dropped file is already in the chosen format (e.g. a JPG in a "→ JPG" batch).
    public static func needsWork(_ choice: ConversionChoice, _ url: URL) -> Bool {
        switch choice {
        case .image(let format): return ImageFormat(detecting: url) != format
        case .media(let format): return MediaFormat(url: url) != format
        default: return true
        }
    }
}

/// Runs one ConversionChoice on one file and returns what it wrote (a file, or a folder of pages).
public enum ConversionExecutor {
    /// For choices that combine files: one output from every source, in order.
    public static func runCombined(_ choice: ConversionChoice, on urls: [URL], progress: ((Double) -> Void)? = nil) throws -> URL {
        switch choice {
        case .combinedPDF: return try PhotoPDF.combine(urls, progress: progress)
        default: throw ImageEditError.emptySelection
        }
    }

    public static func run(_ choice: ConversionChoice, on url: URL, cancellation: CancellationToken? = nil,
                           progress: ((Double) -> Void)? = nil) throws -> URL {
        switch choice {
        case .image(let format): return try ImageConverter.convert(url, to: format)
        case .combinedPDF: return try PhotoPDF.make(from: url)
        case .ocrText: return try TextRecognizer.extractText(from: url)
        case .svg(let format): return try SVGRenderer.convert(url, to: format)
        case .animatedGIF(let format): return try AnimatedGIF.convert(url, to: format, cancellation: cancellation, progress: progress)
        case .media(let format): return try MediaEngine.convert(url, to: format, cancellation: cancellation, progress: progress)
        case .pdf(let output): return try convertPDF(url, to: output, progress: progress)
        case .document(let output): return try DocumentEngine.convert(url, to: output)
        case .table(let output): return try TableEngine.convert(url, to: output)
        case .subtitle(let output): return try SubtitleEngine.convert(url, to: output)
        case .archive(let action): return try ArchiveEngine.run(action, on: url)
        }
    }

    private static func convertPDF(_ url: URL, to output: PDFOutput, progress: ((Double) -> Void)?) throws -> URL {
        let format: ImageFormat
        switch output {
        case .txt: return try PDFEngine.extractText(url, as: .txt)
        case .markdown: return try PDFEngine.extractText(url, as: .markdown)
        case .docx: return try PDFEngine.exportDocument(url, as: .docx)
        case .html: return try PDFEngine.exportDocument(url, as: .html)
        case .jpg: format = .jpg
        case .png: format = .png
        case .heic: format = .heic
        case .tiff: format = .tiff
        }
        let pages = try PDFEngine.renderPages(url, as: format, progress: progress)
        return pages.count > 1 ? pages[0].deletingLastPathComponent() : pages[0]
    }
}
