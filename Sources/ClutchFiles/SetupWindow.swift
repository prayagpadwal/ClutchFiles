import AppKit
import ClutchFilesCore
import SwiftUI

/// First-run setup: asks macOS for every file place at once (Desktop, Documents, Downloads,
/// iCloud Drive, cloud folders), so no drag is ever interrupted by a permission prompt.
final class SetupWindow: NSObject, NSWindowDelegate {
    static let title = "Set Up ClutchFiles"
    static let filesAndFoldersSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!

    private var window: NSWindow?

    func show() {
        if window == nil { window = makeWindow() }
        NSApp.activate(ignoringOtherApps: true) // menu-bar apps must activate to come to the front
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = Self.title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingView(rootView: SetupView { [weak window] in window?.close() })
        window.contentView = hosting
        // Measure only once the view is in the window; an unattached view reports 0 × 0.
        hosting.layoutSubtreeIfNeeded()
        window.setContentSize(hosting.fittingSize)
        window.center()
        return window
    }
}

private struct SetupView: View {
    enum Access { case notAsked, asking, allowed, notAllowed }

    static let width: CGFloat = 420

    let close: () -> Void
    private let places = FilePlaces.all()
    @State private var access: [URL: Access] = [:]
    @State private var isAsking = false

    private var hasAsked: Bool { !access.isEmpty && !isAsking }
    private var anyRefused: Bool { access.values.contains(.notAllowed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("One-time setup").font(.system(size: 17, weight: .semibold))
                    Text("So ClutchFiles never stops to ask again.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Text("ClutchFiles saves its results right next to your files. macOS asks once for each place your files live. Click **Allow** each time.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(places) { place in
                    PlaceRow(name: place.name, access: access[place.url] ?? .notAsked)
                    if place != places.last { Divider().padding(.leading, 34) }
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
            if anyRefused {
                Text("Not allowed? Turn it on in System Settings → Privacy & Security → Files & Folders → ClutchFiles.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            buttons.controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(FrostedBackground().ignoresSafeArea())
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            if anyRefused {
                Button("Open System Settings") { NSWorkspace.shared.open(SetupWindow.filesAndFoldersSettings) }
                    .buttonStyle(.bordered)
            } else if !hasAsked {
                Button("Not Now", action: close).buttonStyle(.bordered).disabled(isAsking)
            }
            Spacer()
            if hasAsked {
                Button("Done", action: close).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button("Allow Access", action: askForAll)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(isAsking)
            }
        }
    }

    /// Asks for each place in turn. Listing a folder is what makes macOS ask; it then remembers the
    /// answer, so this never prompts twice for the same place.
    private func askForAll() {
        isAsking = true
        let places = self.places
        DispatchQueue.global(qos: .userInitiated).async {
            for place in places {
                DispatchQueue.main.async { access[place.url] = .asking }
                let allowed = (try? FileManager.default.contentsOfDirectory(atPath: place.url.path)) != nil
                DispatchQueue.main.async { access[place.url] = allowed ? .allowed : .notAllowed }
            }
            DispatchQueue.main.async { isAsking = false }
        }
    }
}

/// "📁 Desktop                ✓ Allowed"
private struct PlaceRow: View {
    let name: String
    let access: SetupView.Access

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary).frame(width: 24)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            status.font(.callout)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder private var status: some View {
        switch access {
        case .notAsked: EmptyView()
        case .asking: ProgressView().controlSize(.small)
        case .allowed: Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .notAllowed: Label("Not allowed", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        }
    }
}
