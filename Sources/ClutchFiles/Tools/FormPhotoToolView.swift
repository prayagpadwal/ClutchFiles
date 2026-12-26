import ClutchFilesCore
import SwiftUI

struct FormPhotoToolView: View {
    static let minimumZoom = 0.15
    static let resultDebounce = 0.25

    let image: PreviewedImage
    let close: () -> Void
    @StateObject private var task = ToolTask()
    static let defaultPreset = FormPhotoSpec.presets[1] // "Under 20 KB": the most-searched need
    static let fallbackSize = 600.0

    @State private var presetName = defaultPreset.name
    @State private var exactSize = defaultPreset.spec.size != nil
    @State private var width = Double(defaultPreset.spec.size?.width ?? Int(fallbackSize))
    @State private var height = Double(defaultPreset.spec.size?.height ?? Int(fallbackSize))
    @State private var maxKB = Double(defaultPreset.spec.maxBytes) / 1000
    @State private var useMinimum = false
    @State private var minKB = 10.0
    @State private var dpi = 300.0
    @State private var face: CGRect?
    @State private var crop = CGRect.zero
    @State private var zoom = 1.0
    @State private var dragOrigin: CGRect?
    @State private var result: Result<FormPhotoResult, Error>?
    @State private var resultPreview: CGImage?
    @State private var generation = 0
    @State private var whiteBackground = false
    /// The photo with a plain white background, computed once when the toggle is turned on.
    @State private var whitened: CGImage?
    @State private var backgroundError: String?

    private var spec: FormPhotoSpec {
        FormPhotoSpec(size: exactSize ? PixelSize(width: Int(width), height: Int(height)) : nil, maxBytes: Int(maxKB * 1000),
                      minBytes: useMinimum ? Int(minKB * 1000) : nil, dpi: Int(dpi))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ImageStage(displayed: image.preview, fullSize: image.fullSize,
                           onDragChanged: moveCrop, onDragEnded: { _, _ in dragOrigin = nil; refresh() }) { geometry in
                    CropDim(selection: geometry.viewRect(fromImage: crop), bounds: geometry.displayRect)
                }
                sidebar
            }
            ToolFooter(task: task, actionTitle: "Save Photo", actionDisabled: !fits, close: close, action: save)
        }
        .task { await findFace() }
        .onChange(of: spec) { _ in resetCrop() }
        .onChange(of: zoom) { _ in applyZoom() }
    }

    private var fits: Bool { if case .success = result { return true } else { return false } }

    private var sidebar: some View {
        Form {
            Section("Requirements") {
                Picker("Preset", selection: $presetName) {
                    ForEach(FormPhotoSpec.presets, id: \.name) { Text($0.name).tag($0.name) }
                    Text("Custom").tag("Custom")
                }
                .onChange(of: presetName) { name in
                    guard let preset = FormPhotoSpec.presets.first(where: { $0.name == name }) else { return }
                    exactSize = preset.spec.size != nil
                    if let size = preset.spec.size {
                        width = Double(size.width)
                        height = Double(size.height)
                    }
                    maxKB = Double(preset.spec.maxBytes) / 1000
                    useMinimum = preset.spec.minBytes != nil
                    if let minBytes = preset.spec.minBytes { minKB = Double(minBytes) / 1000 }
                    dpi = Double(preset.spec.dpi)
                }
                Toggle("Exact dimensions", isOn: $exactSize)
                if exactSize {
                    numberField("Width (px)", value: $width)
                    numberField("Height (px)", value: $height)
                } else {
                    Text("Keeps the photo's shape and only shrinks it if needed.").font(.caption).foregroundStyle(.secondary)
                }
                numberField("Max size (KB)", value: $maxKB)
                Toggle("Minimum size", isOn: $useMinimum)
                if useMinimum { numberField("Min size (KB)", value: $minKB) }
                numberField("DPI", value: $dpi)
            }
            Section("Framing") {
                SliderRow(title: "Zoom", value: $zoom, range: Self.minimumZoom...1) { "\(Int((1 / $0) * 100))%" }
                Button("Re-center on Face") { resetCrop() }.disabled(face == nil)
                Text(face == nil ? "No face found — drag the box to frame the photo." : "Drag the box to adjust.")
                    .font(.caption).foregroundStyle(.secondary)
                if BackgroundRemover.isAvailable {
                    Toggle("Plain white background", isOn: $whiteBackground)
                        .onChange(of: whiteBackground) { _ in toggleWhiteBackground() }
                    if let backgroundError { Text(backgroundError).font(.caption).foregroundStyle(.red) }
                }
            }
            Section("Result") { resultView }
        }
        .toolSidePanel(width: 300)
    }

    private func numberField(_ title: String, value: Binding<Double>) -> some View {
        TextField(title, value: value, format: .number)
            .onChange(of: value.wrappedValue) { _ in
                if FormPhotoSpec.presets.first(where: { $0.name == presetName })?.spec != spec { presetName = "Custom" }
            }
    }

    @ViewBuilder private var resultView: some View {
        switch result {
        case .success(let made):
            HStack(alignment: .top) {
                if let resultPreview {
                    Image(nsImage: resultPreview.nsImage).resizable().scaledToFit().frame(width: 72, height: 72).border(Color.secondary)
                }
                VStack(alignment: .leading) {
                    Label("Fits", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
                    Text(resultPreview.map { "\($0.width) × \($0.height) px" } ?? "").monospacedDigit()
                    Text(String(format: "%.1f KB", Double(made.data.count) / 1000)).monospacedDigit()
                }
            }
        case .failure(let error):
            Label(error.localizedDescription, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.callout)
        case nil:
            ProgressView().controlSize(.small)
        }
    }

    // MARK: Crop

    private func findFace() async {
        let preview = image.preview, scale = image.previewScale
        let faces = await Task.detached { (try? Redactor.detectFaces(in: preview)) ?? [] }.value
        face = faces.max { $0.width * $0.height < $1.width * $1.height }
            .map { CGRect(x: $0.minX / scale, y: $0.minY / scale, width: $0.width / scale, height: $0.height / scale) }
        resetCrop()
    }

    /// Crop shape: the required size's shape, or the whole photo's shape in size-only mode.
    private var cropAspect: CGFloat { spec.aspect ?? image.fullSize.width / image.fullSize.height }

    private func resetCrop() {
        guard cropAspect.isFinite, cropAspect > 0 else { return }
        // Size-only mode keeps the whole photo; exact sizes frame the face like an ID photo.
        crop = spec.size == nil ? CGRect(origin: .zero, size: image.fullSize)
            : FormPhotoMaker.suggestedCrop(imageSize: image.fullSize, face: face, aspect: cropAspect)
        let largest = AspectRatio(width: cropAspect, height: 1).largestRect(in: image.fullSize)
        zoom = largest.height > 0 ? max(Self.minimumZoom, crop.height / largest.height) : 1
        refresh()
    }

    private func applyZoom() {
        let largest = AspectRatio(width: cropAspect, height: 1).largestRect(in: image.fullSize)
        let size = CGSize(width: largest.width * zoom, height: largest.height * zoom)
        guard abs(size.height - crop.height) > 0.5 else { return }
        var next = CGRect(x: crop.midX - size.width / 2, y: crop.midY - size.height / 2, width: size.width, height: size.height)
        next.origin.x = min(max(next.minX, 0), image.fullSize.width - size.width)
        next.origin.y = min(max(next.minY, 0), image.fullSize.height - size.height)
        crop = next
        refresh()
    }

    private func moveCrop(start: CGPoint, current: CGPoint) {
        if dragOrigin == nil { dragOrigin = crop }
        guard let origin = dragOrigin else { return }
        var moved = origin.offsetBy(dx: current.x - start.x, dy: current.y - start.y)
        moved.origin.x = min(max(moved.minX, 0), image.fullSize.width - moved.width)
        moved.origin.y = min(max(moved.minY, 0), image.fullSize.height - moved.height)
        crop = moved
    }

    // MARK: Result

    /// Recomputes the exact output in the background; only the latest request wins.
    private func refresh() {
        generation += 1
        let ticket = generation, crop = self.crop, spec = self.spec
        let source = whiteBackground ? (whitened ?? image.source.image) : image.source.image
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resultDebounce) {
            guard ticket == generation else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let made = Result { try FormPhotoMaker.make(from: source, crop: crop, spec: spec) }
                let thumbnail = (try? made.get()).flatMap { CGImageSourceCreateWithData($0.data as CFData, nil) }
                    .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
                DispatchQueue.main.async {
                    guard ticket == generation else { return }
                    result = made
                    resultPreview = thumbnail
                }
            }
        }
    }

    private func toggleWhiteBackground() {
        backgroundError = nil
        guard whiteBackground, whitened == nil else { return refresh() }
        let full = image.source.image
        Task.detached {
            let made = Result { try BackgroundRemover.onColor(full, .white) }
            await MainActor.run {
                switch made {
                case .success(let image): whitened = image
                case .failure(let error):
                    backgroundError = error.localizedDescription
                    whiteBackground = false
                }
                refresh()
            }
        }
    }

    private func save() {
        guard case .success(let made) = result else { return }
        let url = image.url, size = made.data.count
        task.run {
            let output = try ImageEncoder.write(made.data, nextTo: url, format: .jpg, suffix: "form")
            return ([output], "Saved \(output.lastPathComponent) · \(String(format: "%.1f KB", Double(size) / 1000))")
        }
    }
}

/// Darkens everything outside the crop box.
private struct CropDim: View {
    let selection: CGRect
    let bounds: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(bounds)
                path.addRect(selection)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            Rectangle()
                .stroke(Color.white, lineWidth: 2)
                .frame(width: selection.width, height: selection.height)
                .offset(x: selection.minX, y: selection.minY)
        }
        .allowsHitTesting(false)
    }
}
