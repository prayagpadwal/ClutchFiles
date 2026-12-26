import AppKit
import ClutchFilesCore
import SwiftUI

/// A full-resolution source plus a smaller copy for fast on-screen previews.
struct PreviewedImage {
    static let maxPreviewSide: CGFloat = 1600

    let source: SourceImage
    let preview: CGImage
    /// preview pixels per full-resolution pixel (≤ 1).
    let previewScale: CGFloat

    var url: URL { source.url }
    var fullSize: CGSize { source.pixelSize }

    static func load(_ url: URL) throws -> PreviewedImage {
        let source = try SourceImage.load(url)
        let longest = max(source.pixelSize.width, source.pixelSize.height)
        guard longest > maxPreviewSide else { return PreviewedImage(source: source, preview: source.image, previewScale: 1) }
        let scale = maxPreviewSide / longest
        let preview = try PreviewResizer.resize(source.image, scale: scale)
        return PreviewedImage(source: source, preview: preview, previewScale: scale)
    }
}

enum PreviewResizer {
    static func resize(_ image: CGImage, scale: CGFloat) throws -> CGImage {
        let width = max(1, Int(CGFloat(image.width) * scale)), height = max(1, Int(CGFloat(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ImageEditError.renderFailed
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { throw ImageEditError.renderFailed }
        return result
    }
}

extension CGImage {
    var nsImage: NSImage { NSImage(cgImage: self, size: NSSize(width: width, height: height)) }
}

extension RGBAColor {
    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(red: ns.redComponent, green: ns.greenComponent, blue: ns.blueComponent, alpha: ns.alphaComponent)
    }

    var swiftUI: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

/// Busy / error / saved state shared by every tool window.
final class ToolTask: ObservableObject {
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var savedURLs: [URL] = []
    @Published var summary: String?
    /// Shown when the work finished but nothing needed saving (e.g. already small enough).
    @Published var infoMessage: String?

    /// Runs `work` off the main thread; it returns the files it wrote and an optional summary line.
    func run(_ work: @escaping () throws -> (urls: [URL], summary: String?)) {
        isBusy = true
        errorMessage = nil
        infoMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try work() }
            DispatchQueue.main.async {
                self.isBusy = false
                switch outcome {
                case .success(let result) where result.urls.isEmpty:
                    self.infoMessage = result.summary ?? "Nothing needed changing."
                case .success(let result):
                    self.savedURLs = result.urls
                    self.summary = result.summary
                    NSSound(named: "Glass")?.play()
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}

/// Bottom bar: error/summary text, Cancel and the primary action; after saving, Show in Finder and Done.
struct ToolFooter: View {
    @ObservedObject var task: ToolTask
    let actionTitle: String
    var actionDisabled = false
    let close: () -> Void
    let action: () -> Void
    /// Compact windows: same background as the window, status above the buttons, accent-filled main button.
    var plain = false

    var body: some View {
        if plain {
            VStack(alignment: .leading, spacing: 12) {
                if hasStatus { HStack(spacing: 6) { status }.font(.callout) }
                HStack(spacing: 8) {
                    Spacer()
                    buttons.buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
            .padding(20)
        } else {
            HStack(spacing: 12) {
                status.font(.callout)
                Spacer()
                buttons.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(FrostedBackground())
            .overlay(alignment: .top) { Divider() }
        }
    }

    @ViewBuilder private var buttons: some View {
        if task.savedURLs.isEmpty {
            Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(.bordered)
            Button(actionTitle, action: action)
                .keyboardShortcut(.defaultAction)
                .disabled(task.isBusy || actionDisabled)
        } else {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(task.savedURLs) }.buttonStyle(.bordered)
            Button("Done", action: close).keyboardShortcut(.defaultAction)
        }
    }

    /// The same footer in the compact-window look.
    func plainStyle() -> ToolFooter {
        var copy = self
        copy.plain = true
        return copy
    }

    private var hasStatus: Bool {
        task.isBusy || task.errorMessage != nil || task.infoMessage != nil || !task.savedURLs.isEmpty
    }

    @ViewBuilder private var status: some View {
        if task.isBusy {
            ProgressView().controlSize(.small)
            Text("Working…").foregroundStyle(.secondary)
        } else if let error = task.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).lineLimit(2)
        } else if let info = task.infoMessage {
            Label(info, systemImage: "info.circle.fill").foregroundStyle(.secondary).lineLimit(3)
        } else if !task.savedURLs.isEmpty {
            Label(task.summary ?? savedText, systemImage: "checkmark.circle.fill").foregroundStyle(.green).lineLimit(2)
        }
    }

    private var savedText: String {
        task.savedURLs.count == 1 ? "Saved \(task.savedURLs[0].lastPathComponent)" : "Saved \(task.savedURLs.count) files"
    }
}

/// Loads an image off the main thread, then shows the tool's content.
struct LoadingToolView<Content: View>: View {
    let url: URL
    let close: () -> Void
    @ViewBuilder let content: (PreviewedImage) -> Content
    @State private var image: PreviewedImage?
    @State private var error: String?

    var body: some View {
        Group {
            if let image {
                content(image)
            } else if let error {
                VStack(spacing: 12) {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("Close", action: close)
                }
            } else {
                ProgressView("Opening \(url.lastPathComponent)…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let loaded = await Task.detached { Result { try PreviewedImage.load(url) } }.value
            switch loaded {
            case .success(let value): image = value
            case .failure(let failure): error = failure.localizedDescription
            }
        }
    }
}

/// Aspect-fit image with an overlay and a drag gesture, both in full-resolution image coordinates.
struct ImageStage<Overlay: View>: View {
    let displayed: CGImage
    let fullSize: CGSize
    var onDragChanged: ((CGPoint, CGPoint) -> Void)?
    var onDragEnded: ((CGPoint, CGPoint) -> Void)?
    @ViewBuilder var overlay: (FittedImageGeometry) -> Overlay

    var body: some View {
        GeometryReader { proxy in
            let geometry = FittedImageGeometry(imageSize: fullSize, containerSize: proxy.size)
            let rect = geometry.displayRect
            ZStack(alignment: .topLeading) {
                Color.clear
                Image(nsImage: displayed.nsImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .shadow(radius: 4)
                overlay(geometry)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        onDragChanged?(geometry.imagePoint(fromView: value.startLocation), geometry.imagePoint(fromView: value.location))
                    }
                    .onEnded { value in
                        onDragEnded?(geometry.imagePoint(fromView: value.startLocation), geometry.imagePoint(fromView: value.location))
                    }
            )
        }
        .padding(16)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// Labeled slider row used by several tools.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: (Double) -> String = { String(format: "%.2f", $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
            Slider(value: $value, in: range)
        }
    }
}

/// Top of a compact window: the file's icon, its name, and a grey detail line (size, pages).
struct FileHeader: View {
    let urls: [URL]
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path))
                .resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
    }
}

/// Every compact tool window: file header, the tool's controls, then the footer, on a frosted backdrop.
/// The window takes this view's size and follows it as controls appear or disappear.
struct CompactToolLayout<Controls: View>: View {
    static var standardWidth: CGFloat { 420 }

    let urls: [URL]
    let detail: String
    var width = standardWidth
    let footer: ToolFooter
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FileHeader(urls: urls, detail: detail)
            VStack(alignment: .leading, spacing: 14) { controls() }
                .padding(.horizontal, 20)
            footer.plainStyle()
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background(FrostedBackground().ignoresSafeArea())
    }
}

extension View {
    /// The settings column beside a picture or page grid: frosted, like the compact windows.
    func toolSidePanel(width: CGFloat) -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(width: width)
            .background(FrostedBackground())
            .overlay(alignment: .leading) { Divider() }
    }

    /// The row of tool buttons above a picture or page grid.
    func toolStrip() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(FrostedBackground())
            .overlay(alignment: .bottom) { Divider() }
    }
}

/// The big segmented mode switch at the top of a compact window.
struct ModePicker<Mode: CaseIterable & Identifiable & Hashable & RawRepresentable>: View
where Mode.AllCases: RandomAccessCollection, Mode.RawValue == String {
    @Binding var selection: Mode

    var body: some View {
        Picker("Mode", selection: $selection) {
            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.large)
    }
}

/// A frosted, see-through backdrop for compact windows (shows the desktop softly behind the window).
struct FrostedBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The live "what will happen" line under a compact window's controls.
struct ResultLine: View {
    let text: String
    var isWarning = false

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(isWarning ? Color.red : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Max size   [ 2 ] MB per PDF": label on the left, number and unit together on one line.
struct SizeLimitRow: View {
    let title: String
    @Binding var value: Double
    let unit: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: $value, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                Text(unit).fixedSize()
            }
        }
    }
}

extension ByteCountFormatter {
    static func fileSize(_ bytes: Int) -> String { string(fromByteCount: Int64(bytes), countStyle: .file) }
}

/// A message for the tool footer that is already in plain words.
struct ToolFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
