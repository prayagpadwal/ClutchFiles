import AppKit
import SwiftUI

/// The window shown when someone opens ClutchFiles from Applications, Launchpad or the menu bar:
/// proof that it is running, how to use it, and the few settings it has.
final class HomeWindow: NSObject, NSWindowDelegate {
    static let title = "ClutchFiles"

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
        let hosting = NSHostingView(rootView: HomeView { [weak window] in window?.close() })
        window.contentView = hosting
        // Measure only once the view is in the window; an unattached view reports 0 × 0.
        hosting.layoutSubtreeIfNeeded()
        window.setContentSize(hosting.fittingSize)
        window.center()
        return window
    }
}

private struct HomeView: View {
    static let width: CGFloat = 400

    let close: () -> Void
    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginNote = LoginItem.approvalNote

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("While dragging any file, tap a key:").font(.callout).foregroundStyle(.secondary)
                KeyRow(key: "⇧", name: "Shift", action: "Convert it to another format")
                KeyRow(key: "⌘", name: "Command", action: "Compress, edit, crop and more")
                KeyRow(key: "⌃", name: "Control", action: "Copy, move, AirDrop and more")
                Text("A wheel opens. Drop the file on what you want.").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Open ClutchFiles when you log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { setOpensAtLogin($0) }
                if let loginNote {
                    Text(loginNote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("Quit ClutchFiles") { NSApp.terminate(nil) }.buttonStyle(.bordered)
                Spacer()
                Button("Done", action: close).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(FrostedBackground().ignoresSafeArea())
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text("ClutchFiles is running").font(.system(size: 17, weight: .semibold))
                Label { Text("It lives in your menu bar") } icon: { Image(nsImage: MenuBarGlyph.image()) }
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.set(enabled)
            loginNote = LoginItem.approvalNote
        } catch {
            loginNote = "Couldn't change this: \(error.localizedDescription)"
            opensAtLogin = LoginItem.isEnabled
        }
    }
}

/// "⇧  Shift   Convert it to another format"
private struct KeyRow: View {
    let key: String
    let name: String
    let action: String

    var body: some View {
        HStack(spacing: 10) {
            Text(key)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
            Text(name).fontWeight(.medium).frame(width: 74, alignment: .leading)
            Text(action).foregroundStyle(.secondary)
        }
    }
}
