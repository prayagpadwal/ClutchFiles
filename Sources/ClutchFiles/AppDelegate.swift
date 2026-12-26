import AppKit
import ClutchFilesCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let poller = InputPoller()
    private let wheel = WheelController()
    private let home = HomeWindow()
    private let setup = SetupWindow()
    private static let setupOnFirstRun = OneTimeDefault(key: "fileAccessSetup")
    private static let launchMenuDelay: TimeInterval = 0.5

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = makeStatusItem()
        poller.onEvent = { [weak self] event in self?.handle(event) }
        poller.start()
        LoginItem.turnOnByDefault()
        guard !Self.launchedAtLogin else { return }
        var isFirstRun = false
        Self.setupOnFirstRun.applyIfNeeded { isFirstRun = true }
        // First run: ask for every file place now, so no drag stops for a permission prompt later.
        // After that, opening the app drops the menu down; the icon needs a moment after launch first.
        if isFirstRun { setup.show() } else { showMenu(after: Self.launchMenuDelay) }
    }

    /// True when macOS started the app as a login item; the window then stays hidden until asked for.
    private static var launchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Opening the app again (Applications, Launchpad, Spotlight) while it runs drops its menu down.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenu()
        return false
    }

    /// Opens the menu-bar menu, the way menu-bar apps answer being opened. Deferred so the caller
    /// returns first: the open menu holds the run loop until it closes.
    private func showMenu(after delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.statusItem?.button?.performClick(nil)
        }
    }

    private func handle(_ event: DragTapDetector.Event) {
        switch event {
        case .triggered(.shift):
            wheel.showConvertWheel(for: InputPoller.draggedFileURLs(), at: NSEvent.mouseLocation)
        case .triggered(.command):
            wheel.showToolsWheel(for: InputPoller.draggedFileURLs(), at: NSEvent.mouseLocation)
        case .triggered(.control):
            wheel.showActionsWheel(for: InputPoller.draggedFileURLs(), at: NSEvent.mouseLocation)
        case .triggered:
            break // Option has no wheel.
        case .dragEnded:
            wheel.dismissAfterDrop()
        }
    }

    @objc private func showSetup() {
        setup.show()
    }

    @objc private func showHome() {
        home.show()
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuBarGlyph.image()
        let menu = NSMenu()
        for text in ["While dragging any file:", "  ⇧ Shift — convert", "  ⌘ Command — tools", "  ⌃ Control — file actions"] {
            let hint = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open ClutchFiles…", action: #selector(showHome), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        let access = NSMenuItem(title: "Set Up File Access…", action: #selector(showSetup), keyEquivalent: "")
        access.target = self
        menu.addItem(access)
        menu.addItem(NSMenuItem(title: "Quit ClutchFiles", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        return item
    }
}
