import ClutchFilesCore
import SwiftUI

struct CropToolView: View {
    let urls: [URL]
    let close: () -> Void

    var body: some View {
        LoadingToolView(url: urls[0], close: close) { image in
            CropEditor(image: image, otherURLs: Array(urls.dropFirst()), close: close)
        }
    }
}

private struct CropEditor: View {
    static let minimumSide: CGFloat = 4

    let image: PreviewedImage
    let otherURLs: [URL]
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var selection: CGRect
    @State private var aspect: AspectRatio?
    @State private var outputWidth: Double
    @State private var outputHeight: Double
    @State private var exactSize = false
    @State private var dragOrigin: CGRect?

    init(image: PreviewedImage, otherURLs: [URL], close: @escaping () -> Void) {
        self.image = image
        self.otherURLs = otherURLs
        self.close = close
        let full = CGRect(origin: .zero, size: image.fullSize)
        _selection = State(initialValue: full)
        _outputWidth = State(initialValue: full.width)
        _outputHeight = State(initialValue: full.height)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ImageStage(displayed: image.preview, fullSize: image.fullSize,
                           onDragChanged: dragChanged, onDragEnded: { _, _ in dragOrigin = nil }) { geometry in
                    CropOverlay(selection: geometry.viewRect(fromImage: selection), bounds: geometry.displayRect)
                }
                sidebar
            }
            ToolFooter(task: task, actionTitle: otherURLs.isEmpty ? "Crop" : "Crop \(otherURLs.count + 1) Images",
                       actionDisabled: selection.width < Self.minimumSide, close: close, action: save)
        }
    }

    private var sidebar: some View {
        Form {
            Section("Aspect ratio") {
                Picker("Ratio", selection: $aspect) {
                    Text("Free").tag(AspectRatio?.none)
                    ForEach(AspectRatio.presets, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                .onChange(of: aspect) { newValue in
                    guard let newValue else { return }
                    selection = newValue.largestRect(in: image.fullSize)
                }
            }
            Section("Selection") {
                LabeledContent("Size", value: "\(Int(selection.width)) × \(Int(selection.height)) px")
                Button("Select All") { selection = CGRect(origin: .zero, size: image.fullSize); aspect = nil }
            }
            Section("Output size") {
                Toggle("Exact dimensions", isOn: $exactSize)
                if exactSize {
                    TextField("Width", value: $outputWidth, format: .number)
                    TextField("Height", value: $outputHeight, format: .number)
                }
            }
            Section {
                Text("Drag on the image to select. Drag inside the selection to move it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .toolSidePanel(width: 260)
    }

    private func dragChanged(start: CGPoint, current: CGPoint) {
        if dragOrigin == nil { dragOrigin = selection.contains(start) && selection.width < image.fullSize.width ? selection : .null }
        guard let origin = dragOrigin else { return }
        if !origin.isNull {
            // Move the existing selection, kept inside the image.
            var moved = origin.offsetBy(dx: current.x - start.x, dy: current.y - start.y)
            moved.origin.x = min(max(moved.minX, 0), image.fullSize.width - moved.width)
            moved.origin.y = min(max(moved.minY, 0), image.fullSize.height - moved.height)
            selection = moved
            return
        }
        var rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                          width: abs(current.x - start.x), height: abs(current.y - start.y))
        if let aspect {
            rect.size.height = rect.width / aspect.value
            if start.y > current.y { rect.origin.y = start.y - rect.height }
        }
        let clamped = rect.intersection(CGRect(origin: .zero, size: image.fullSize))
        if !clamped.isNull { selection = clamped }
        if !exactSize {
            outputWidth = selection.width.rounded()
            outputHeight = selection.height.rounded()
        }
    }

    private func save() {
        let rect = selection, reference = image.fullSize
        let output = exactSize ? CGSize(width: outputWidth, height: outputHeight) : nil
        let urls = [image.url] + otherURLs
        task.run {
            let saved = try urls.map { url -> URL in
                let size = url == urls[0] ? reference : try SourceImage.load(url).pixelSize
                return try ImageCropper.crop(url, to: ImageCropper.proportionalRect(rect, from: reference, to: size), outputSize: output)
            }
            return (saved, nil)
        }
    }
}

/// Dims everything outside the selection and outlines it with rule-of-thirds guides.
private struct CropOverlay: View {
    let selection: CGRect
    let bounds: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(bounds)
                path.addRect(selection)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
            Path { path in
                for i in 1...2 {
                    let x = selection.minX + selection.width * CGFloat(i) / 3
                    let y = selection.minY + selection.height * CGFloat(i) / 3
                    path.move(to: CGPoint(x: x, y: selection.minY)); path.addLine(to: CGPoint(x: x, y: selection.maxY))
                    path.move(to: CGPoint(x: selection.minX, y: y)); path.addLine(to: CGPoint(x: selection.maxX, y: y))
                }
            }
            .stroke(Color.white.opacity(0.5), lineWidth: 0.5)
            Rectangle()
                .stroke(Color.white, lineWidth: 2)
                .frame(width: selection.width, height: selection.height)
                .offset(x: selection.minX, y: selection.minY)
        }
        .allowsHitTesting(false)
    }
}
