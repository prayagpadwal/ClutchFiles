import ClutchFilesCore
import SwiftUI

struct MediaCompressToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case preset = "Preset", email = "Fit for email", targetSize = "File size", percentage = "Percentage"
        var id: String { rawValue }
    }

    enum Resolution: Int, CaseIterable, Identifiable {
        case original = 0, p1080 = 1080, p720 = 720, p480 = 480
        var id: Int { rawValue }
        var label: String { self == .original ? "Keep original" : "\(rawValue)p" }
    }

    static let defaultTargetMB = 10.0
    static let defaultReduction = 50.0

    let urls: [URL]
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var mode: Mode = .preset
    @State private var quality: MediaCompressionOptions.Quality = .balanced
    @State private var limit: SendLimit = .email
    @State private var targetMB = defaultTargetMB
    @State private var reductionPercent = defaultReduction
    @State private var resolution: Resolution = .original
    @State private var fraction = 0.0
    @State private var token = CancellationToken()

    /// Read once: the window shows the size the files had when it opened.
    private let totalBytes: Int

    init(urls: [URL], close: @escaping () -> Void) {
        self.urls = urls
        self.close = close
        totalBytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
    }

    private var hasVideo: Bool { urls.contains { MediaFormat(url: $0)?.kind == .video } }

    var body: some View {
        CompactToolLayout(urls: urls, detail: ByteCountFormatter.fileSize(totalBytes), width: 460,
                          footer: ToolFooter(task: task, actionTitle: "Compress", actionDisabled: preview.nothingToDo,
                                             close: close, action: compress)) {
            ModePicker(selection: $mode)
            switch mode {
            case .preset:
                Picker("Quality", selection: $quality) {
                    Text("High quality").tag(MediaCompressionOptions.Quality.high)
                    Text("Balanced").tag(MediaCompressionOptions.Quality.balanced)
                    Text("Smallest").tag(MediaCompressionOptions.Quality.smallest)
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .labelsHidden()
            case .email:
                SendLimitPicker(limit: $limit)
            case .targetSize:
                SizeLimitRow(title: "Max size", value: $targetMB, unit: "MB per file")
            case .percentage:
                SliderRow(title: "Reduce by", value: $reductionPercent, range: 10...95) { "\(Int($0))%" }
            }
            if hasVideo {
                Picker("Video size", selection: $resolution) {
                    ForEach(Resolution.allCases) { Text($0.label).tag($0) }
                }
                .fixedSize()
            }
            if task.isBusy {
                HStack(spacing: 10) {
                    ProgressView(value: fraction)
                    Button("Stop") { token.cancel() }
                }
            } else {
                ResultLine(text: preview.text, isWarning: preview.isWarning)
            }
        }
    }

    /// What pressing Compress will do, worked out before it is pressed.
    private var preview: (text: String, isWarning: Bool, nothingToDo: Bool) {
        switch mode {
        case .preset:
            return ("Saves a smaller copy next to each original.", false, false)
        case .email:
            if totalBytes <= limit.totalBytes { return ("Already fits. Nothing to do.", false, true) }
            return ("All files together will fit in one email.", false, false)
        case .targetSize:
            if targetMB <= 0 { return ("Enter a size above 0.", true, true) }
            let target = ByteCountFormatter.fileSize(Int(targetMB * 1_000_000))
            return ("Each file ends up at \(target) or less, or you're told why not.", false, false)
        case .percentage:
            return ("Each file ends up about \(Int(reductionPercent))% smaller.", false, false)
        }
    }

    private var options: MediaCompressionOptions {
        let target: MediaCompressionOptions.Target
        switch mode {
        case .preset, .email: target = .quality(quality)
        case .targetSize: target = .maxBytes(Int(targetMB * 1_000_000))
        case .percentage: target = .percentOfOriginal(1 - reductionPercent / 100)
        }
        return MediaCompressionOptions(target: target, maxHeight: resolution == .original ? nil : resolution.rawValue)
    }

    private func compress() {
        let options = self.options, urls = self.urls
        let shares = mode == .email ? SizeBudget.shares(of: limit.totalBytes, across: urls) : [:]
        token = CancellationToken()
        let token = self.token
        fraction = 0
        task.run {
            var index = 0
            let report = BatchReport.run(urls) { url -> MediaCompressionResult in
                defer { index += 1 }
                if token.isCancelled { throw MediaError.cancelled }
                var fileOptions = options
                if let share = shares[url] { fileOptions.target = .maxBytes(share) }
                let position = Double(index)
                return try MediaEngine.compress(url, options: fileOptions, cancellation: token) { value in
                    DispatchQueue.main.async { fraction = (position + value) / Double(urls.count) }
                }
            }
            if token.isCancelled { throw MediaError.cancelled }
            try BatchSummary.failIfNothingWorked(report, count: urls.count)
            let results = report.results
            let summary = BatchSummary.text(before: results.reduce(0) { $0 + $1.originalBytes },
                                            after: results.reduce(0) { $0 + $1.compressedBytes },
                                            savedCount: results.count, notes: BatchSummary.notes(report, count: urls.count))
            return (results.map(\.url), summary)
        }
    }
}
