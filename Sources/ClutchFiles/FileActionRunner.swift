import AppKit
import ClutchFilesCore
import os

/// Performs a Control-wheel action and confirms it with a bubble near the pointer.
enum FileActionRunner {
    private static let log = Logger(subsystem: "app.clutchfiles.ClutchFiles", category: "actions")

    static func perform(_ action: FileAction, on urls: [URL], at point: NSPoint) {
        log.debug("action \(action.rawValue, privacy: .public) urls=\(urls.map(\.absoluteString).joined(separator: " "), privacy: .public)")
        switch action {
        case .airDrop:
            shareViaAirDrop(urls, at: point)
        case .float:
            FloatShelfWindow.shared.add(urls)
        case .copy:
            FileActions.copyFiles(urls)
            NoticeBubble.show(urls.count == 1 ? "Copied — paste it in Finder" : "Copied \(urls.count) items — paste them in Finder", at: point)
        case .copyPath:
            FileActions.copyPaths(urls)
            NoticeBubble.show(urls.count == 1 ? "Path copied" : "\(urls.count) paths copied", at: point)
        case .move:
            move(urls, at: point)
        case .terminal:
            openTerminal(for: urls, at: point)
        }
    }

    /// Sharing services refuse to run mid drag-and-drop while we're a background menu-bar app, so wait for
    /// the drop to finish and activate first. Apple's own AirDrop window explains if AirDrop is turned off.
    static let airDropDelay: TimeInterval = 0.3

    private static func shareViaAirDrop(_ urls: [URL], at point: NSPoint) {
        DispatchQueue.main.asyncAfter(deadline: .now() + airDropDelay) {
            guard let service = NSSharingService(named: .sendViaAirDrop) else {
                return NoticeBubble.show("AirDrop isn't available on this Mac", at: point)
            }
            NSApp.activate(ignoringOtherApps: true)
            log.debug("airdrop canPerform=\(service.canPerform(withItems: urls))")
            service.perform(withItems: urls)
        }
    }

    private static func move(_ urls: [URL], at point: NSPoint) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Move Here"
        panel.message = urls.count == 1 ? "Move “\(urls[0].lastPathComponent)” to…" : "Move \(urls.count) items to…"
        panel.directoryURL = urls.first?.deletingLastPathComponent()
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            let moved = try FileActions.move(urls, to: folder)
            NoticeBubble.show("Moved \(moved.count == 1 ? "1 item" : "\(moved.count) items") to \(folder.lastPathComponent)", at: NSEvent.mouseLocation)
        } catch {
            NoticeBubble.show(error.localizedDescription, at: NSEvent.mouseLocation)
        }
    }

    private static func openTerminal(for urls: [URL], at point: NSPoint) {
        guard let terminal = FileActions.terminalApplication else {
            return NoticeBubble.show("No Terminal app was found", at: point)
        }
        let folder = FileActions.terminalFolder(for: urls)
        NSWorkspace.shared.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { NoticeBubble.show("Couldn't open Terminal: \(error.localizedDescription)", at: point) }
        }
    }
}
