import AppKit
import ClutchFilesCore
import os

/// Samples global mouse/modifier state and the drag pasteboard on a timer.
/// Class-level NSEvent state is readable without Accessibility permission.
final class InputPoller {
    static let interval: TimeInterval = 1.0 / 60.0

    var onEvent: ((DragTapDetector.Event) -> Void)?

    private static let log = Logger(subsystem: "app.clutchfiles.ClutchFiles", category: "input")
    private var detector = DragTapDetector()
    private var lastLogged = ""
    private var timer: Timer?
    private let dragPasteboard = NSPasteboard(name: .drag)

    func start() {
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common) // keep firing during drag/event-tracking loops
        self.timer = timer
    }

    static func draggedFileURLs() -> [URL] {
        let objects = NSPasteboard(name: .drag).readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        )
        return (objects as? [URL]) ?? []
    }

    private func tick() {
        let sample = DragTapDetector.Sample(
            mouseDown: NSEvent.pressedMouseButtons & 1 == 1,
            modifiers: Self.modifierKeys(NSEvent.modifierFlags),
            dragPasteboardChangeCount: dragPasteboard.changeCount,
            time: ProcessInfo.processInfo.systemUptime
        )
        let summary = "mouse=\(sample.mouseDown) mods=\(sample.modifiers.count) drag=\(sample.dragPasteboardChangeCount)"
        if summary != lastLogged {
            Self.log.debug("sample \(summary, privacy: .public)")
            lastLogged = summary
        }
        if let event = detector.process(sample) {
            Self.log.debug("event \(String(describing: event), privacy: .public)")
            onEvent?(event)
        }
    }

    private static func modifierKeys(_ flags: NSEvent.ModifierFlags) -> Set<ModifierKey> {
        var keys: Set<ModifierKey> = []
        if flags.contains(.shift) { keys.insert(.shift) }
        if flags.contains(.command) { keys.insert(.command) }
        if flags.contains(.control) { keys.insert(.control) }
        if flags.contains(.option) { keys.insert(.option) }
        return keys
    }
}
