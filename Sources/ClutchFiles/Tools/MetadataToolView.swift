import ClutchFilesCore
import SwiftUI

struct MetadataToolView: View {
    let urls: [URL]
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var fields: [MetadataField] = []
    @State private var values: [MetadataKey: String] = [:]
    @State private var original: [MetadataKey: String] = [:]
    @State private var search = ""
    @State private var removeLocation = false
    @State private var removeAll = false
    @State private var hasLocation = false

    /// Read once: the window shows the size the files had when it opened.
    private let totalBytes: Int

    init(urls: [URL], close: @escaping () -> Void) {
        self.urls = urls
        self.close = close
        totalBytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
    }

    private var filtered: [MetadataField] {
        search.isEmpty ? fields : fields.filter {
            $0.name.localizedCaseInsensitiveContains(search) || $0.value.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        CompactToolLayout(urls: urls, detail: detail, width: 460,
                          footer: ToolFooter(task: task, actionTitle: "Save Copy", close: close, action: save)) {
            Toggle("Remove location", isOn: $removeLocation).disabled(removeAll)
            if hasLocation && !removeAll && !removeLocation {
                Text("This photo contains GPS location.").font(.callout).foregroundStyle(.orange)
            }
            Toggle("Remove all metadata (camera, dates, location…)", isOn: $removeAll)
            Divider()
            if urls.count > 1 {
                Text("Changes apply to all \(urls.count) images.").font(.callout).foregroundStyle(.secondary)
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(MetadataKey.allCases, id: \.self) { key in
                    GridRow {
                        Text(key.title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        TextField(key.title, text: binding(for: key)).labelsHidden()
                    }
                }
            }
            .disabled(removeAll)
            if urls.count == 1 {
                DisclosureGroup("All fields (\(fields.count))") { allFields }
            }
        }
        .task { load() }
    }

    private var detail: String {
        ByteCountFormatter.fileSize(totalBytes) + (hasLocation ? " · has location" : "")
    }

    private var allFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search", text: $search)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(filtered) { field in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(field.group) · \(field.name)").foregroundStyle(.secondary)
                            Spacer()
                            Text(field.value).textSelection(.enabled).lineLimit(2).multilineTextAlignment(.trailing)
                        }
                        .font(.callout)
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(.top, 6)
    }

    private func binding(for key: MetadataKey) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    private func load() {
        guard let first = urls.first else { return }
        fields = (try? MetadataEditor.fields(of: first)) ?? []
        hasLocation = urls.contains { (try? MetadataEditor.hasLocation($0)) == true }
        if urls.count == 1 {
            original = (try? MetadataEditor.editableValues(of: first)) ?? [:]
            values = original
        }
    }

    private func save() {
        // Only write fields the user actually changed.
        let changed = values.filter { original[$0.key] != $0.value && !$0.value.isEmpty }
        let changes = MetadataChanges(removeAll: removeAll, removeLocation: removeLocation, values: removeAll ? [:] : changed)
        let urls = self.urls
        task.run { (try urls.map { try MetadataEditor.apply(changes, to: $0) }, nil) }
    }
}
