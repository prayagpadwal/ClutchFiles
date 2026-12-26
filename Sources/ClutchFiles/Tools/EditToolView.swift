import ClutchFilesCore
import SwiftUI

struct EditToolView: View {
    let image: PreviewedImage
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var adjustments = PhotoAdjustments()
    @State private var rendered: CGImage?
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ImageStage(displayed: showOriginal ? image.preview : (rendered ?? image.preview), fullSize: image.fullSize) { _ in
                    EmptyView()
                }
                sliders
            }
            ToolFooter(task: task, actionTitle: "Save Copy", actionDisabled: adjustments.isIdentity, close: close, action: save)
        }
        .onChange(of: adjustments) { _ in renderPreview() }
    }

    private var sliders: some View {
        Form {
            Section {
                HStack {
                    Button("Reset") { adjustments = PhotoAdjustments() }.disabled(adjustments.isIdentity)
                    Spacer()
                    Toggle("Show original", isOn: $showOriginal).toggleStyle(.button)
                }
            }
            Section("Light") {
                SliderRow(title: "Exposure", value: $adjustments.exposure, range: -2...2)
                SliderRow(title: "Brightness", value: $adjustments.brightness, range: -0.5...0.5)
                SliderRow(title: "Contrast", value: $adjustments.contrast, range: 0.5...1.5)
                SliderRow(title: "Highlights", value: $adjustments.highlights, range: 0...1)
                SliderRow(title: "Shadows", value: $adjustments.shadows, range: -1...1)
            }
            Section("Color") {
                SliderRow(title: "Saturation", value: $adjustments.saturation, range: 0...2)
                SliderRow(title: "Vibrance", value: $adjustments.vibrance, range: -1...1)
                SliderRow(title: "Warmth", value: $adjustments.warmth, range: -1...1)
            }
            Section("Detail") {
                SliderRow(title: "Dehaze", value: $adjustments.dehaze, range: 0...1)
                SliderRow(title: "Clarity", value: $adjustments.clarity, range: 0...1)
                SliderRow(title: "Sharpness", value: $adjustments.sharpness, range: 0...2)
                SliderRow(title: "Noise reduction", value: $adjustments.noiseReduction, range: 0...1)
            }
            Section("Effects") {
                SliderRow(title: "Vignette", value: $adjustments.vignette, range: 0...2)
                SliderRow(title: "Grain", value: $adjustments.grain, range: 0...1)
            }
        }
        .toolSidePanel(width: 280)
    }

    private func renderPreview() {
        let snapshot = adjustments, preview = image.preview
        DispatchQueue.global(qos: .userInteractive).async {
            let output = try? PhotoEditor.render(preview, with: snapshot)
            DispatchQueue.main.async {
                if snapshot == adjustments { rendered = output } // drop stale renders
            }
        }
    }

    private func save() {
        let url = image.url, snapshot = adjustments
        task.run { ([try PhotoEditor.save(url, with: snapshot)], nil) }
    }
}
