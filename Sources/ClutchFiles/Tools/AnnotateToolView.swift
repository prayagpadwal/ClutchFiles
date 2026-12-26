import AppKit
import ClutchFilesCore
import SwiftUI

struct AnnotateToolView: View {
    enum Tool: String, CaseIterable, Identifiable {
        case move, arrow, line, rectangle, ellipse, highlight, pen, text, callout
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .move: return "hand.point.up.left"
            case .arrow: return "arrow.up.right"
            case .line: return "line.diagonal"
            case .rectangle: return "rectangle"
            case .ellipse: return "circle"
            case .highlight: return "highlighter"
            case .pen: return "scribble"
            case .text: return "textformat"
            case .callout: return "1.circle.fill"
            }
        }
    }

    static let palette: [RGBAColor] = [.red, .orange, .yellow, .green, .blue, .black, .white]
    static let tapThreshold: CGFloat = 3

    let image: PreviewedImage
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var annotations: [Annotation] = []
    @State private var draft: Annotation?
    @State private var tool: Tool = .arrow
    @State private var color: RGBAColor = .red
    @State private var lineWidthFraction = 0.006
    @State private var rendered: CGImage?
    @State private var moving: (id: UUID, original: AnnotationShape)?

    /// Stroke width in full-resolution pixels, relative to the image so it looks the same on any size.
    private var lineWidth: CGFloat { max(2, max(image.fullSize.width, image.fullSize.height) * lineWidthFraction) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            ImageStage(displayed: rendered ?? image.preview, fullSize: image.fullSize,
                       onDragChanged: dragChanged, onDragEnded: dragEnded) { _ in EmptyView() }
            ToolFooter(task: task, actionTitle: "Save Copy", actionDisabled: annotations.isEmpty, close: close, action: save)
        }
        .onChange(of: annotations) { _ in renderPreview() }
        .onChange(of: draft) { _ in renderPreview() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases) { Image(systemName: $0.symbol).help($0.rawValue.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 360)
            ForEach(Self.palette, id: \.self) { swatch in
                Circle()
                    .fill(swatch.swiftUI)
                    .overlay(Circle().stroke(Color.primary.opacity(swatch == color ? 0.9 : 0.2), lineWidth: swatch == color ? 3 : 1))
                    .frame(width: 20, height: 20)
                    .onTapGesture { color = swatch }
            }
            Slider(value: $lineWidthFraction, in: 0.002...0.02).frame(width: 90).help("Line width")
            Spacer()
            Button { _ = annotations.popLast() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(annotations.isEmpty).keyboardShortcut("z")
            Button("Clear") { annotations.removeAll() }.disabled(annotations.isEmpty)
        }
        .toolStrip()
    }

    private func dragChanged(start: CGPoint, current: CGPoint) {
        if tool == .move {
            if moving == nil, let hit = annotations.last(where: { $0.contains(start, tolerance: lineWidth * 2) }) {
                moving = (hit.id, hit.shape)
            }
            guard let moving, let index = annotations.firstIndex(where: { $0.id == moving.id }) else { return }
            annotations[index].shape = moving.original.translated(by: CGSize(width: current.x - start.x, height: current.y - start.y))
            return
        }
        let rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
        let shape: AnnotationShape?
        switch tool {
        case .arrow: shape = .arrow(from: start, to: current)
        case .line: shape = .line(from: start, to: current)
        case .rectangle: shape = .rectangle(rect)
        case .ellipse: shape = .ellipse(rect)
        case .highlight: shape = .highlight(rect)
        case .pen:
            if case .freehand(let points)? = draft?.shape { shape = .freehand(points + [current]) } else { shape = .freehand([start, current]) }
        case .move, .text, .callout: shape = nil
        }
        draft = shape.map { Annotation(id: draft?.id ?? UUID(), shape: $0, color: color, lineWidth: lineWidth) }
    }

    private func dragEnded(start: CGPoint, end: CGPoint) {
        defer { draft = nil; moving = nil }
        let isTap = hypot(end.x - start.x, end.y - start.y) < Self.tapThreshold
        switch tool {
        case .text where isTap:
            if let text = promptForText() {
                annotations.append(Annotation(shape: .text(text, origin: end, fontSize: lineWidth * 6), color: color, lineWidth: lineWidth))
            }
        case .callout where isTap:
            let next = annotations.filter { if case .callout = $0.shape { return true } else { return false } }.count + 1
            annotations.append(Annotation(shape: .callout(number: next, center: end, radius: lineWidth * 3.5), color: color, lineWidth: lineWidth))
        default:
            if let draft, !isTap { annotations.append(draft) }
        }
    }

    private func promptForText() -> String? {
        let alert = NSAlert()
        alert.messageText = "Add text"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    private func renderPreview() {
        let scale = image.previewScale
        let all = (annotations + (draft.map { [$0] } ?? [])).map { $0.scaled(by: scale) }
        rendered = try? AnnotationRenderer.render(all, on: image.preview)
    }

    private func save() {
        let source = image.source, list = annotations
        task.run {
            let output = try AnnotationRenderer.render(list, on: source.image)
            return ([try ImageEncoder.save(output, as: source.editedFormat, nextTo: source.url, suffix: "annotated",
                                           properties: source.propertiesForEditedCopy)], nil)
        }
    }
}
