// Test helper: a window that starts a real file drag (like Finder) for the URLs passed as arguments.
import AppKit

final class SourceView: NSView, NSDraggingSource {
    let urls = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.setFill()
        bounds.fill()
    }

    override func mouseDragged(with event: NSEvent) {
        let items = urls.map { url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(NSRect(x: 50, y: 50, width: 64, height: 64), contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let screenHeight = NSScreen.screens[0].frame.height
let window = NSWindow(contentRect: NSRect(x: 300, y: screenHeight - 500, width: 200, height: 200),
                      styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = SourceView()
window.level = .floating
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
