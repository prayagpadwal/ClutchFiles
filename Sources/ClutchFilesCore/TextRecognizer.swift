import CoreGraphics
import Foundation
import Vision

/// Reads the text in a photo on-device (Apple Vision) and saves it as a .txt next to the photo.
public enum TextRecognizer {
    public enum Failure: Error, Equatable, LocalizedError {
        case noTextFound

        public var errorDescription: String? { "No readable text was found in this image." }
    }

    public static func extractText(from url: URL) throws -> URL {
        let lines = try recognizeLines(in: try SourceImage.load(url).image)
        guard !lines.isEmpty else { throw Failure.noTextFound }
        let destination = OutputNamer.destination(for: url, fileExtension: "txt")
        do {
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: destination, options: .withoutOverwriting)
        } catch {
            throw ImageEditError.writeFailed
        }
        return destination
    }

    /// Lines in reading order: top to bottom, then left to right.
    public static func recognizeLines(in image: CGImage) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let observations = (request.results ?? []).sorted {
            // Vision's origin is bottom-left; treat boxes whose centers are within half a line as the same row.
            let rowTolerance = min($0.boundingBox.height, $1.boundingBox.height) / 2
            if abs($0.boundingBox.midY - $1.boundingBox.midY) > rowTolerance { return $0.boundingBox.midY > $1.boundingBox.midY }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        return observations.compactMap { $0.topCandidates(1).first?.string }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
