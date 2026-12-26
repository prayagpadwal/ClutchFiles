import ClutchFilesCore
import SwiftUI

struct CompressToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case preset = "Preset", email = "Fit for email", targetSize = "File size", percentage = "Percentage"
        var id: String { rawValue }
    }

    enum Preset: String, CaseIterable, Identifiable {
        case high = "High quality", balanced = "Balanced", smallest = "Smallest"
        var id: String { rawValue }
        var quality: Double {
            switch self {
            case .high: return 0.8
            case .balanced: return 0.6
            case .smallest: return 0.35
            }
        }
    }

    static let defaultTargetKB = 500.0
    static let defaultReduction = 50.0
    static let defaultMaxSide = 2048.0

    let urls: [URL]
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var mode: Mode = .preset
    @State private var preset: Preset = .balanced
    @State private var limit: SendLimit = .email
    @State private var targetKB = defaultTargetKB
    @State private var reductionPercent = defaultReduction
    @State private var resize = false
    @State private var maxSide = defaultMaxSide

    /// Read once: the window shows the size the files had when it opened.
    private let totalBytes: Int

    init(urls: [URL], close: @escaping () -> Void) {
        self.urls = urls
        self.close = close
        totalBytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
    }

    var body: some View {
        CompactToolLayout(urls: urls, detail: ByteCountFormatter.fileSize(totalBytes), width: 460,
                          footer: ToolFooter(task: task, actionTitle: "Compress", actionDisabled: preview.nothingToDo,
                                             close: close, action: compress)) {
            ModePicker(selection: $mode)
            switch mode {
            case .preset:
                Picker("Preset", selection: $preset) {
                    ForEach(Preset.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .labelsHidden()
            case .email:
                SendLimitPicker(limit: $limit)
            case .targetSize:
                SizeLimitRow(title: "Max size", value: $targetKB, unit: "KB per image")
            case .percentage:
                SliderRow(title: "Reduce by", value: $reductionPercent, range: 10...95) { "\(Int($0))%" }
            }
            HStack(spacing: 6) {
                Toggle("Limit longest side to", isOn: $resize)
                TextField("Pixels", value: $maxSide, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .disabled(!resize)
                Text("px").foregroundStyle(resize ? .primary : .secondary)
            }
            ResultLine(text: preview.text, isWarning: preview.isWarning)
        }
    }

    /// What pressing Compress will do, worked out before it is pressed.
    private var preview: (text: String, isWarning: Bool, nothingToDo: Bool) {
        if resize && maxSide <= 0 { return ("Enter a side length above 0.", true, true) }
        switch mode {
        case .preset:
            return ("Saves a smaller copy next to each original.", false, false)
        case .email:
            if totalBytes <= limit.totalBytes { return ("Already fits. Nothing to do.", false, true) }
            return ("All images together will fit in one email.", false, false)
        case .targetSize:
            if targetKB <= 0 { return ("Enter a size above 0.", true, true) }
            let target = ByteCountFormatter.fileSize(Int(targetKB * Self.bytesPerKB))
            return ("Each image ends up at \(target) or less, or you're told why not.", false, false)
        case .percentage:
            return ("Each image ends up about \(Int(reductionPercent))% smaller.", false, false)
        }
    }

    /// Sizes count in 1000s, like Finder, so "under 240 KB" holds for portals that count either way.
    private static let bytesPerKB = 1000.0

    private var options: CompressionOptions {
        let target: CompressionOptions.Target
        switch mode {
        case .preset, .email: target = .quality(preset.quality)
        case .targetSize: target = .maxBytes(Int(targetKB * Self.bytesPerKB))
        case .percentage: target = .percentOfOriginal(1 - reductionPercent / 100)
        }
        return CompressionOptions(target: target, maxDimension: resize ? Int(maxSide) : nil)
    }

    private func compress() {
        let options = self.options, urls = self.urls, mode = self.mode, limit = self.limit
        task.run {
            let report = mode == .email
                ? ImageCompressor.compress(urls, fittingTotal: limit.totalBytes, maxDimension: options.maxDimension)
                : ImageCompressor.compress(urls, options: options)
            try BatchSummary.failIfNothingWorked(report, count: urls.count)
            let results = report.results
            let summary = BatchSummary.text(before: results.reduce(0) { $0 + $1.originalBytes },
                                            after: results.reduce(0) { $0 + $1.compressedBytes },
                                            savedCount: results.count, notes: BatchSummary.notes(report, count: urls.count))
            return (results.map(\.url), summary)
        }
    }
}
