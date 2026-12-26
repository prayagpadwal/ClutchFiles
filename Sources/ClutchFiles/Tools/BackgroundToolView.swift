import AppKit
import ClutchFilesCore
import SwiftUI

struct BackgroundToolView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case gradient = "Gradient", solid = "Color", blurred = "Blurred photo", image = "Image", none = "None (transparent)"
        var id: String { rawValue }
    }

    static let gradients: [(RGBAColor, RGBAColor)] = [
        (RGBAColor(red: 1, green: 0.62, blue: 0.2), RGBAColor(red: 0.95, green: 0.3, blue: 0.45)),
        (RGBAColor(red: 0.35, green: 0.45, blue: 1), RGBAColor(red: 0.75, green: 0.35, blue: 0.95)),
        (RGBAColor(red: 0.2, green: 0.8, blue: 0.7), RGBAColor(red: 0.15, green: 0.4, blue: 0.85)),
        (RGBAColor(red: 0.15, green: 0.15, blue: 0.2), RGBAColor(red: 0.4, green: 0.4, blue: 0.5)),
        (RGBAColor(red: 0.98, green: 0.95, blue: 0.9), RGBAColor(red: 0.9, green: 0.85, blue: 0.8)),
    ]

    let image: PreviewedImage
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var options = FrameOptions()
    @State private var kind: Kind = .gradient
    @State private var gradientIndex = 0
    @State private var solidColor = Color.white
    @State private var customBackground: CGImage?
    @State private var rendered: CGImage?
    @State private var removeBackground = false
    /// Cut-out subject at preview and full size, computed once when "Remove" is turned on.
    @State private var cutout: (preview: CGImage, full: CGImage)?
    @State private var isCutting = false
    @State private var cutoutError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ImageStage(displayed: rendered ?? image.preview, fullSize: renderedSize) { _ in EmptyView() }
                sidebar
            }
            ToolFooter(task: task, actionTitle: "Save Copy", close: close, action: save)
        }
        .onAppear(perform: renderPreview)
        .onChange(of: options) { _ in renderPreview() }
    }

    /// Stage size must follow the canvas, which is bigger than the photo.
    private var renderedSize: CGSize {
        guard let rendered else { return image.fullSize }
        return CGSize(width: rendered.width, height: rendered.height)
    }

    private var sidebar: some View {
        Form {
            if BackgroundRemover.isAvailable {
                Section("Subject") {
                    Toggle("Remove the photo's own background", isOn: $removeBackground)
                        .onChange(of: removeBackground) { _ in toggleCutout() }
                    if isCutting { ProgressView().controlSize(.small) }
                    if let cutoutError { Text(cutoutError).font(.caption).foregroundStyle(.red) }
                }
            }
            Section("Background") {
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: kind) { _ in applyBackground() }
                switch kind {
                case .gradient:
                    HStack {
                        ForEach(Self.gradients.indices, id: \.self) { index in
                            let pair = Self.gradients[index]
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LinearGradient(colors: [pair.0.swiftUI, pair.1.swiftUI], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 32, height: 32)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary, lineWidth: index == gradientIndex ? 2 : 0))
                                .onTapGesture { gradientIndex = index; applyBackground() }
                        }
                    }
                case .solid:
                    ColorPicker("Color", selection: $solidColor, supportsOpacity: false)
                        .onChange(of: solidColor) { _ in applyBackground() }
                case .blurred, .none:
                    EmptyView()
                case .image:
                    Button(customBackground == nil ? "Choose Image…" : "Change Image…", action: chooseBackground)
                }
            }
            Section("Canvas") {
                Picker("Aspect ratio", selection: $options.aspectRatio) {
                    Text("Fit photo").tag(AspectRatio?.none)
                    ForEach(AspectRatio.presets, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                SliderRow(title: "Spacing", value: $options.padding, range: 0...0.4) { "\(Int($0 * 100))%" }
                SliderRow(title: "Corner radius", value: $options.cornerRadius, range: 0...0.25) { "\(Int($0 * 100))%" }
                SliderRow(title: "Shadow", value: $options.shadow, range: 0...1) { "\(Int($0 * 100))%" }
            }
        }
        .toolSidePanel(width: 280)
    }

    private func applyBackground() {
        switch kind {
        case .gradient: options.background = .gradient(Self.gradients[gradientIndex].0, Self.gradients[gradientIndex].1)
        case .solid: options.background = .solid(RGBAColor(solidColor))
        case .blurred: options.background = .blurredPhoto
        case .image: options.background = .customImage
        case .none: options.background = .transparent
        }
    }

    private func chooseBackground() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url, let loaded = try? SourceImage.load(url) else { return }
        customBackground = loaded.image
        renderPreview()
    }

    private func renderPreview() {
        rendered = try? BackgroundFramer.render(cutout?.preview ?? image.preview, options: options, customBackground: customBackground)
    }

    private func toggleCutout() {
        options.subjectOnly = removeBackground
        cutoutError = nil
        guard removeBackground, cutout == nil else { return renderPreview() }
        isCutting = true
        let preview = image.preview, full = image.source.image
        Task.detached {
            let result = Result { (try BackgroundRemover.cutout(preview), try BackgroundRemover.cutout(full)) }
            await MainActor.run {
                isCutting = false
                switch result {
                case .success(let images): cutout = (images.0, images.1)
                case .failure(let error):
                    cutoutError = error.localizedDescription
                    removeBackground = false
                    options.subjectOnly = false
                }
                renderPreview()
            }
        }
    }

    private func save() {
        let source = image.source, snapshot = options, background = customBackground
        let photo = removeBackground ? cutout?.full : nil
        task.run {
            let output = try BackgroundFramer.render(photo ?? source.image, options: snapshot, customBackground: background)
            // A framed image always gets PNG so rounded corners and shadows stay crisp.
            return ([try ImageEncoder.save(output, as: .png, nextTo: source.url, suffix: "framed")], nil)
        }
    }
}
