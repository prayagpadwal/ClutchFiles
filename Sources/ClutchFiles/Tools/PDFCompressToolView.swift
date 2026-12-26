import ClutchFilesCore
import PDFKit
import SwiftUI

/// "Fit for email" choices shared by every Compress window: all files together stay under the limit.
struct SendLimitPicker: View {
    @Binding var limit: SendLimit

    var body: some View {
        Picker("Send by", selection: $limit) {
            ForEach(SendLimit.all) { Text($0.label).tag($0) }
        }
        .pickerStyle(.radioGroup)
        .horizontalRadioGroupLayout()
        .labelsHidden()
    }
}

/// Summary line for a finished batch: what was saved plus anything skipped or failed.
enum BatchSummary {
    static func text(before: Int, after: Int, savedCount: Int, notes: String?) -> String? {
        let percent = before > 0 ? 100 - Int(Double(after) / Double(before) * 100) : 0
        let saved = savedCount == 0 ? nil : "\(ByteCountFormatter.fileSize(before)) → \(ByteCountFormatter.fileSize(after)) (−\(percent)%)"
        let parts = [saved, notes].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// Throws when nothing was saved or skipped, so the footer shows the failure in red.
    static func failIfNothingWorked<Result>(_ report: BatchReport<Result>, count: Int) throws {
        if report.results.isEmpty, report.skipped.isEmpty, let first = report.failed.first {
            throw ToolFailure(count == 1 ? first.reason : report.summary)
        }
    }

    static func notes<Result>(_ report: BatchReport<Result>, count: Int) -> String? {
        count == 1 ? (report.skipped + report.failed).first?.reason : report.summary
    }
}

struct PDFCompressToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case smaller = "Smaller", email = "Fit for email", targetSize = "File size"
        var id: String { rawValue }
    }

    static let defaultTargetMB = 2.0

    let urls: [URL]
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var mode: Mode = .smaller
    @State private var limit: SendLimit = .email
    @State private var targetMB = defaultTargetMB

    private let totalBytes: Int
    private let detail: String

    init(urls: [URL], close: @escaping () -> Void) {
        self.urls = urls
        self.close = close
        totalBytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
        let pages = urls.reduce(0) { $0 + (PDFDocument(url: $1)?.pageCount ?? 0) }
        detail = "\(ByteCountFormatter.fileSize(totalBytes)) · \(pages) \(pages == 1 ? "page" : "pages")"
    }

    var body: some View {
        CompactToolLayout(urls: urls, detail: detail,
                          footer: ToolFooter(task: task, actionTitle: "Compress", actionDisabled: preview.nothingToDo,
                                             close: close, action: compress)) {
            ModePicker(selection: $mode)
            switch mode {
            case .smaller: EmptyView()
            case .email: SendLimitPicker(limit: $limit)
            case .targetSize: SizeLimitRow(title: "Max size", value: $targetMB, unit: "MB per PDF")
            }
            ResultLine(text: preview.text, isWarning: preview.isWarning)
        }
    }

    /// What pressing Compress will do, worked out before it is pressed.
    private var preview: (text: String, isWarning: Bool, nothingToDo: Bool) {
        switch mode {
        case .smaller:
            return ("Shrinks pictures inside the PDF. Text stays sharp and selectable.", false, false)
        case .email:
            if totalBytes <= limit.totalBytes { return ("Already fits. Nothing to do.", false, true) }
            return ("Will fit in one email, with room for what email adds when sending.", false, false)
        case .targetSize:
            let target = Int(targetMB * 1_000_000)
            if target <= 0 { return ("Enter a size above 0.", true, true) }
            if urls.allSatisfy({ SizeBudget.fileSize($0) <= target }) { return ("Already under \(ByteCountFormatter.fileSize(target)). Nothing to do.", false, true) }
            return ("Each PDF ends up at \(ByteCountFormatter.fileSize(target)) or less, or you're told why not.", false, false)
        }
    }

    private func compress() {
        let urls = self.urls, mode = self.mode, limit = self.limit, targetBytes = Int(targetMB * 1_000_000)
        task.run {
            let report: BatchReport<PDFCompressionResult>
            switch mode {
            case .smaller: report = PDFCompressor.compress(urls, target: .standard)
            case .email: report = PDFCompressor.compress(urls, fittingTotal: limit.totalBytes)
            case .targetSize: report = PDFCompressor.compress(urls, target: .maxBytes(targetBytes))
            }
            try BatchSummary.failIfNothingWorked(report, count: urls.count)
            let results = report.results
            let pictureNote = results.first(where: \.pagesBecameImages)?.note
            let notes = [pictureNote, BatchSummary.notes(report, count: urls.count)].compactMap { $0 }.joined(separator: "\n")
            let summary = BatchSummary.text(before: results.reduce(0) { $0 + $1.originalBytes },
                                            after: results.reduce(0) { $0 + $1.compressedBytes },
                                            savedCount: results.count, notes: notes)
            return (results.map(\.url), summary)
        }
    }
}
