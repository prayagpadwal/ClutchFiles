import AppKit
import ClutchFilesCore
import SwiftUI
import UniformTypeIdentifiers

/// Observable wrapper around the shelf so the window updates as files come and go.
final class FloatShelfModel: ObservableObject {
    @Published private(set) var shelf = FloatShelf()

    func add(_ urls: [URL]) { shelf.add(urls) }
    func remove(_ url: URL) { shelf.remove(url) }
    func clear() { shelf.clear() }
    func pruneMissing() { shelf.removeMissing() }
}

/// A slim, always-on-top strip on the right edge of the screen holding files for later.
final class FloatShelfWindow {
    static let shared = FloatShelfWindow()
    static let width: CGFloat = 220
    static let maxHeight: CGFloat = 520
    static let edgeInset: CGFloat = 12
    /// Accessibility title, so UI tests can find the shelf.
    static let title = "Float"

    private let model = FloatShelfModel()
    private var panel: NSPanel?

    func add(_ urls: [URL]) {
        model.add(urls)
        show()
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func show() {
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.maxHeight),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = Self.title
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: FloatShelfView(model: model) { [weak self] in self?.close() })
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.maxX - Self.width - Self.edgeInset, y: visible.midY - Self.maxHeight / 2))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private struct FloatShelfView: View {
    static let rowHeight: CGFloat = 40

    @ObservedObject var model: FloatShelfModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.shelf.items, id: \.self) { url in row(url) }
                }
                .padding(6)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: FloatShelfWindow.width, height: FloatShelfWindow.maxHeight)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onDrop(of: [.fileURL], isTargeted: nil, perform: acceptDrop)
        .onAppear { model.pruneMissing() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .help("Drag to carry all files")
                .onDrag { allFilesProvider() }
            Text("Float · \(model.shelf.items.count)").font(.headline)
            Spacer()
            Button("Clear") { model.clear(); close() }.buttonStyle(.borderless).font(.caption)
            Button { close() } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).help("Hide shelf")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func row(_ url: URL) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
            Text(url.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Button { model.remove(url) } label: { Image(systemName: "xmark").font(.caption2) }
                .buttonStyle(.borderless).help("Remove from shelf")
        }
        .frame(height: Self.rowHeight)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .help("\(url.lastPathComponent). Double-click to open; drag to carry the file.")
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
    }

    /// Several files dragged at once, via a provider per file.
    private func allFilesProvider() -> NSItemProvider {
        let provider = NSItemProvider()
        for url in model.shelf.items {
            provider.registerFileRepresentation(forTypeIdentifier: UTType(filenameExtension: url.pathExtension)?.identifier ?? UTType.data.identifier,
                                                visibility: .all) { completion in
                completion(url, false, nil)
                return nil
            }
        }
        return provider
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { model.add([url]) }
            }
        }
        return true
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
