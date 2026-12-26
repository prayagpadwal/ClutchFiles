import ClutchFilesCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Reads a PDF on a background thread for the tool windows.
private struct PDFLoader<Content: View>: View {
    let url: URL
    let close: () -> Void
    @ViewBuilder let content: (PDFDocument) -> Content
    @State private var document: PDFDocument?
    @State private var error: String?

    var body: some View {
        Group {
            if let document {
                content(document)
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
            switch await Task.detached(operation: { [url] in Result { try PDFEngine.open(url) } }).value {
            case .success(let value): document = value
            case .failure(let failure): error = failure.localizedDescription
            }
        }
    }
}

// MARK: Organize

struct OrganizePDFView: View {
    let url: URL
    let close: () -> Void

    var body: some View {
        PDFLoader(url: url, close: close) { OrganizeEditor(url: url, document: $0, close: close) }
    }
}

private struct OrganizeEditor: View {
    static let thumbnailSize = CGSize(width: 140, height: 180)

    let url: URL
    let document: PDFDocument
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var pages: [OrganizedPage]
    @State private var selection: Set<UUID> = []
    @State private var thumbnails: [Int: NSImage] = [:]
    @State private var dragging: OrganizedPage?

    init(url: URL, document: PDFDocument, close: @escaping () -> Void) {
        self.url = url
        self.document = document
        self.close = close
        _pages = State(initialValue: (0..<document.pageCount).map { OrganizedPage(sourceIndex: $0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.thumbnailSize.width + 20))], spacing: 16) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { position, page in
                        tile(page, position: position)
                    }
                }
                .padding(16)
            }
            .background(Color(nsColor: .underPageBackgroundColor))
            ToolFooter(task: task, actionTitle: "Save Copy", actionDisabled: pages.isEmpty, close: close, action: save)
        }
    }

    private var toolbar: some View {
        HStack {
            Button { rotate(-90) } label: { Label("Rotate Left", systemImage: "rotate.left") }
            Button { rotate(90) } label: { Label("Rotate Right", systemImage: "rotate.right") }
            Button { duplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Button(role: .destructive) { pages.removeAll { selection.contains($0.id) }; selection = [] } label: {
                Label("Delete", systemImage: "trash")
            }
            .keyboardShortcut(.delete, modifiers: [])
            Spacer()
            Text("\(pages.count) pages · drag to reorder · ⌘-click to select several").font(.caption).foregroundStyle(.secondary)
        }
        .disabled(task.isBusy)
        .toolStrip()
    }

    private func tile(_ page: OrganizedPage, position: Int) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image = thumbnails[page.sourceIndex] {
                    Image(nsImage: image).resizable().scaledToFit()
                } else {
                    Color.white.task { thumbnails[page.sourceIndex] = makeThumbnail(page.sourceIndex) }
                }
            }
            .rotationEffect(.degrees(Double(page.rotation)))
            .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
            .shadow(radius: 2)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.accentColor, lineWidth: selection.contains(page.id) ? 3 : 0))
            Text("\(position + 1)").font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleSelection(page.id) }
        .onDrag {
            dragging = page
            return NSItemProvider(object: page.id.uuidString as NSString)
        }
        .onDrop(of: [.text], delegate: ReorderDelegate(target: page, pages: $pages, dragging: $dragging))
    }

    private func toggleSelection(_ id: UUID) {
        if NSEvent.modifierFlags.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
    }

    private func rotate(_ degrees: Int) {
        for index in pages.indices where selection.contains(pages[index].id) {
            pages[index].rotation = ((pages[index].rotation + degrees) % 360 + 360) % 360
        }
    }

    private func duplicate() {
        var result: [OrganizedPage] = []
        for page in pages {
            result.append(page)
            if selection.contains(page.id) { result.append(OrganizedPage(sourceIndex: page.sourceIndex, rotation: page.rotation)) }
        }
        pages = result
    }

    private func makeThumbnail(_ index: Int) -> NSImage? {
        document.page(at: index)?.thumbnail(of: Self.thumbnailSize, for: .mediaBox)
    }

    private func save() {
        let layout = pages, url = self.url
        task.run { ([try PDFEngine.organize(url, pages: layout)], nil) }
    }
}

/// Live reordering while a page tile is dragged over another.
private struct ReorderDelegate: DropDelegate {
    let target: OrganizedPage
    @Binding var pages: [OrganizedPage]
    @Binding var dragging: OrganizedPage?

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
              let from = pages.firstIndex(of: dragging), let to = pages.firstIndex(of: target) else { return }
        withAnimation { pages.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

// MARK: Split

struct SplitPDFView: View {
    let url: URL
    let close: () -> Void

    var body: some View {
        PDFLoader(url: url, close: close) { SplitEditor(url: url, pageCount: $0.pageCount, close: close) }
    }
}

private struct SplitEditor: View {
    enum Mode: String, CaseIterable, Identifiable {
        case everyPage = "Every page", everyN = "Every N pages", custom = "Custom ranges"
        var id: String { rawValue }
    }

    static let defaultChunk = 2

    let url: URL
    let pageCount: Int
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var mode: Mode = .everyPage
    @State private var chunk = defaultChunk
    @State private var rangesText = ""

    private var parsedRanges: Result<[ClosedRange<Int>], Error> {
        Result { try PageRanges.parse(rangesText, pageCount: pageCount) }
    }

    private var splitMode: PDFSplitMode? {
        switch mode {
        case .everyPage: return .everyPage
        case .everyN: return .everyNPages(chunk)
        case .custom: return try? parsedRanges.get().isEmpty ? nil : .ranges(try parsedRanges.get())
        }
    }

    private var partCount: Int {
        switch splitMode {
        case .everyPage: return pageCount
        case .everyNPages(let size): return PageRanges.chunks(of: size, pageCount: pageCount).count
        case .ranges(let ranges): return ranges.count
        case nil: return 0
        }
    }

    var body: some View {
        CompactToolLayout(urls: [url], detail: detail,
                          footer: ToolFooter(task: task, actionTitle: "Split", actionDisabled: splitMode == nil,
                                             close: close, action: split)) {
            ModePicker(selection: $mode)
            switch mode {
            case .everyPage:
                EmptyView()
            case .everyN:
                Stepper("\(chunk) \(chunk == 1 ? "page" : "pages") per file", value: $chunk, in: 1...max(pageCount, 1))
            case .custom:
                TextField("Pages", text: $rangesText, prompt: Text("e.g. 1-3, 5, 8-"))
                    .labelsHidden()
                    .controlSize(.large)
            }
            ResultLine(text: preview.text, isWarning: preview.isWarning)
        }
    }

    private var detail: String {
        "\(ByteCountFormatter.fileSize(SizeBudget.fileSize(url))) · \(pageCount) \(pageCount == 1 ? "page" : "pages")"
    }

    /// What pressing Split will do, worked out before it is pressed.
    private var preview: (text: String, isWarning: Bool) {
        if mode == .custom {
            if rangesText.isEmpty { return ("Type the pages for each new PDF, separated by commas.", false) }
            if case .failure(let error) = parsedRanges { return (error.localizedDescription, true) }
        }
        guard partCount > 0 else { return ("Nothing to split.", true) }
        return ("Creates \(partCount) PDF\(partCount == 1 ? "" : "s") in a new folder.", false)
    }

    private func split() {
        guard let splitMode else { return }
        let url = self.url
        task.run {
            let outputs = try PDFEngine.split(url, mode: splitMode)
            return (outputs, "Saved \(outputs.count) PDFs in “\(outputs.first?.deletingLastPathComponent().lastPathComponent ?? "")”")
        }
    }
}

// MARK: Merge

struct MergePDFView: View {
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var urls: [URL]
    @State private var pageCounts: [URL: Int] = [:]
    private let totalBytes: Int

    init(urls: [URL], close: @escaping () -> Void) {
        self.close = close
        _urls = State(initialValue: urls)
        totalBytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
    }

    static let rowHeight: CGFloat = 28
    static let maxListHeight: CGFloat = 240

    var body: some View {
        CompactToolLayout(urls: urls, detail: detail,
                          footer: ToolFooter(task: task, actionTitle: "Merge \(urls.count) PDFs", close: close, action: merge)) {
            List {
                ForEach(urls, id: \.self) { url in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(pageCounts[url].map { "\($0) \($0 == 1 ? "page" : "pages")" } ?? "…")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .onMove { urls.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .frame(height: min(CGFloat(urls.count) * Self.rowHeight + 8, Self.maxListHeight))
            ResultLine(text: "Drag files to change the order. The first file comes first.")
        }
        .task {
            for url in urls { pageCounts[url] = try? PDFEngine.pageCount(url) }
        }
    }

    private var detail: String {
        let known = pageCounts.values.reduce(0, +)
        let pages = pageCounts.count == urls.count ? " · \(known) \(known == 1 ? "page" : "pages") in all" : ""
        return ByteCountFormatter.fileSize(totalBytes) + pages
    }

    private func merge() {
        let ordered = urls
        task.run { ([try PDFEngine.merge(ordered)], nil) }
    }
}
