import ClutchFilesCore
import SwiftUI

struct RedactToolView: View {
    enum Style: String, CaseIterable, Identifiable {
        case black = "Black", white = "White", blur = "Blur", pixelate = "Pixelate"
        var id: String { rawValue }
        var redactionStyle: RedactionStyle {
            switch self {
            case .black: return .solid(.black)
            case .white: return .solid(.white)
            case .blur: return .blur
            case .pixelate: return .pixelate
            }
        }
    }

    static let minimumSide: CGFloat = 4

    let image: PreviewedImage
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var redactions: [Redaction] = []
    @State private var selectedID: UUID?
    @State private var draft: CGRect?
    @State private var style: Style = .blur
    @State private var moving: (id: UUID, original: CGRect)?
    @State private var rendered: CGImage?
    @State private var detecting = false
    @State private var detectionMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ImageStage(displayed: rendered ?? image.preview, fullSize: image.fullSize,
                           onDragChanged: dragChanged, onDragEnded: dragEnded) { geometry in
                    ZStack(alignment: .topLeading) {
                        ForEach(redactions) { redaction in
                            outline(geometry.viewRect(fromImage: redaction.rect), selected: redaction.id == selectedID)
                        }
                        if let draft { outline(geometry.viewRect(fromImage: draft), selected: true) }
                    }
                    .allowsHitTesting(false)
                }
                sidebar
            }
            ToolFooter(task: task, actionTitle: "Save Copy", actionDisabled: redactions.isEmpty, close: close, action: save)
        }
        .onChange(of: redactions) { _ in renderPreview() }
    }

    private func outline(_ rect: CGRect, selected: Bool) -> some View {
        Rectangle()
            .stroke(selected ? Color.orange : Color.white.opacity(0.8), style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: [5, 3]))
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
    }

    private var sidebar: some View {
        Form {
            Section("Style") {
                Picker("Cover with", selection: $style) {
                    ForEach(Style.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .onChange(of: style) { newValue in
                    guard let id = selectedID, let index = redactions.firstIndex(where: { $0.id == id }) else { return }
                    redactions[index].style = newValue.redactionStyle
                }
            }
            Section("Detect automatically") {
                Button("Find Faces") { detect(faces: true) }.disabled(detecting)
                Button("Find Text") { detect(faces: false) }.disabled(detecting)
                if detecting { ProgressView().controlSize(.small) }
                if let detectionMessage { Text(detectionMessage).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Areas (\(redactions.count))") {
                Button("Delete Selected") { redactions.removeAll { $0.id == selectedID }; selectedID = nil }
                    .disabled(selectedID == nil)
                    .keyboardShortcut(.delete, modifiers: [])
                Button("Remove All") { redactions.removeAll(); selectedID = nil }.disabled(redactions.isEmpty)
                Text("Drag on the image to cover an area. Drag an area to move it.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .toolSidePanel(width: 260)
    }

    private func dragChanged(start: CGPoint, current: CGPoint) {
        if moving == nil, draft == nil, let hit = redactions.last(where: { $0.rect.contains(start) }) {
            moving = (hit.id, hit.rect)
            selectedID = hit.id
        }
        if let moving, let index = redactions.firstIndex(where: { $0.id == moving.id }) {
            redactions[index].rect = moving.original.offsetBy(dx: current.x - start.x, dy: current.y - start.y)
            return
        }
        draft = CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    private func dragEnded(start: CGPoint, end: CGPoint) {
        defer { draft = nil; moving = nil }
        guard moving == nil else { return }
        guard let draft, draft.width >= Self.minimumSide, draft.height >= Self.minimumSide else {
            selectedID = redactions.last(where: { $0.rect.contains(end) })?.id
            return
        }
        let redaction = Redaction(rect: draft, style: style.redactionStyle)
        redactions.append(redaction)
        selectedID = redaction.id
    }

    private func detect(faces: Bool) {
        detecting = true
        detectionMessage = nil
        let cgImage = image.source.image, currentStyle = style.redactionStyle
        DispatchQueue.global(qos: .userInitiated).async {
            let boxes = (try? (faces ? Redactor.detectFaces(in: cgImage) : Redactor.detectText(in: cgImage))) ?? []
            DispatchQueue.main.async {
                detecting = false
                redactions += boxes.map { Redaction(rect: $0, style: currentStyle) }
                let noun = faces ? "face" : "text area"
                detectionMessage = boxes.isEmpty ? "No \(noun)s found." : "Found \(boxes.count) \(noun)\(boxes.count == 1 ? "" : "s")."
            }
        }
    }

    private func renderPreview() {
        let scaled = redactions.map { $0.scaled(by: image.previewScale) }
        rendered = try? Redactor.apply(scaled, to: image.preview)
    }

    private func save() {
        let url = image.url, list = redactions
        task.run { ([try Redactor.save(url, redactions: list)], nil) }
    }
}
