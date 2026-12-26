import AppKit
import ClutchFilesCore

/// Owns the floating wheel panel and dispatches the chosen slice.
final class WheelController {
    static let wheelDiameter: CGFloat = 300
    /// Finder's mouse-up can arrive just before our drop callback; wait before closing.
    static let dropGracePeriod: TimeInterval = 0.35
    static let appearDuration: TimeInterval = 0.15
    static let disappearDuration: TimeInterval = 0.12
    /// The wheel grows from this scale to full size as it appears.
    static let appearScale: CGFloat = 0.94

    private var panel: NSPanel?
    private let tools = ToolWindowManager()

    func showConvertWheel(for urls: [URL], at screenPoint: NSPoint) {
        let choices = ConversionCatalog.choices(for: urls)
        guard !choices.isEmpty else { return notice(for: urls, wheel: .convert, at: screenPoint) }
        show(items: choices.map { WheelItem(title: $0.label, symbolName: nil) }, for: urls, at: screenPoint) { index, dropped in
            let choice = choices[index]
            let sources = dropped.filter { ConversionCatalog.needsWork(choice, $0) }
            guard !sources.isEmpty else { return }
            if choice.combinesFiles {
                return JobWindow.run(title: choice.jobTitle, urls: [sources[0]]) { _, _, progress in
                    try ConversionExecutor.runCombined(choice, on: sources, progress: progress)
                }
            }
            JobWindow.run(title: choice.jobTitle, urls: sources) { url, token, progress in
                try ConversionExecutor.run(choice, on: url, cancellation: token, progress: progress)
            }
        }
    }

    func showToolsWheel(for urls: [URL], at screenPoint: NSPoint) {
        let imageTools = ToolRouter.tools(for: urls)
        if !imageTools.isEmpty {
            show(items: imageTools.map { WheelItem(title: $0.title, symbolName: $0.symbolName) }, for: urls, at: screenPoint) { [tools] index, dropped in
                tools.open(imageTools[index], for: dropped)
            }
            return
        }
        let pdfTools = PDFToolRouter.tools(for: urls)
        if !pdfTools.isEmpty {
            show(items: pdfTools.map { WheelItem(title: $0.title, symbolName: $0.symbolName) }, for: urls, at: screenPoint) { [tools] index, dropped in
                tools.open(pdfTools[index], for: dropped)
            }
            return
        }
        let mediaTools = MediaToolRouter.tools(for: urls)
        guard !mediaTools.isEmpty else { return notice(for: urls, wheel: .tools, at: screenPoint) }
        show(items: mediaTools.map { WheelItem(title: $0.title, symbolName: $0.symbolName) }, for: urls, at: screenPoint) { [tools] index, dropped in
            tools.open(mediaTools[index], for: dropped)
        }
    }

    func showActionsWheel(for urls: [URL], at screenPoint: NSPoint) {
        let actions = ActionRouter.actions(for: urls)
        guard !actions.isEmpty else { return }
        show(items: actions.map { WheelItem(title: $0.title, symbolName: $0.symbolName) }, for: urls, at: screenPoint) { index, dropped in
            FileActionRunner.perform(actions[index], on: dropped, at: NSEvent.mouseLocation)
        }
    }

    /// Explains why nothing is offered instead of failing silently.
    private func notice(for urls: [URL], wheel: UnsupportedNotice.Wheel, at screenPoint: NSPoint) {
        dismiss()
        if let message = UnsupportedNotice.message(for: urls, wheel: wheel) {
            NoticeBubble.show(message, at: screenPoint)
        }
    }

    func dismissAfterDrop() {
        guard panel != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dropGracePeriod) { [weak self] in self?.dismiss() }
    }

    private func show(items: [WheelItem], for urls: [URL], at screenPoint: NSPoint, onSelect: @escaping (Int, [URL]) -> Void) {
        dismiss()

        let summary = Self.summary(of: urls)
        let view = WheelView(frame: NSRect(x: 0, y: 0, width: Self.wheelDiameter, height: Self.wheelDiameter),
                             items: items, centerTitle: summary.title, centerDetail: summary.detail)
        view.onDrop = { [weak self] index, dropped in
            self?.dismiss()
            onSelect(index, dropped)
        }

        let panel = Self.makePanel(wheel: view)
        panel.setFrameOrigin(NSPoint(x: screenPoint.x - Self.wheelDiameter / 2, y: screenPoint.y - Self.wheelDiameter / 2))
        Self.appear(panel)
        self.panel = panel
    }

    private func dismiss() {
        guard let panel else { return }
        self.panel = nil
        Self.disappear(panel)
    }

    /// The wheel sits on a frosted glass disc with the window's soft shadow, like a macOS popover.
    private static func makePanel(wheel: WheelView) -> NSPanel {
        let panel = NSPanel(contentRect: wheel.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let disc = NSVisualEffectView(frame: wheel.frame)
        disc.material = .menu // the frosting of macOS menus: soft, but solid enough to read over anything
        disc.blendingMode = .behindWindow
        disc.state = .active
        disc.maskImage = circleMask(diameter: wheel.frame.width)
        disc.addSubview(wheel)
        panel.contentView = disc
        return panel
    }

    private static func circleMask(diameter: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }

    // MARK: Motion

    /// Fades in while growing slightly; with Reduce Motion, it simply appears.
    private static func appear(_ panel: NSPanel) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let layer = makeLayer(panel) else {
            panel.orderFrontRegardless()
            return
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = appearScale
        grow.toValue = 1
        grow.duration = appearDuration
        grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(grow, forKey: "appear")
        NSAnimationContext.runAnimationGroup { context in
            context.duration = appearDuration
            panel.animator().alphaValue = 1
        }
    }

    private static func disappear(_ panel: NSPanel) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.orderOut(nil) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = disappearDuration
            panel.animator().alphaValue = 0
        } completionHandler: {
            panel.orderOut(nil)
        }
    }

    /// Gives the disc a layer that scales around its centre.
    private static func makeLayer(_ panel: NSPanel) -> CALayer? {
        guard let view = panel.contentView else { return nil }
        view.wantsLayer = true
        guard let layer = view.layer else { return nil }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        return layer
    }

    /// The hub's two lines: the file's name and its size, or "3 files" and their total size.
    private static func summary(of urls: [URL]) -> (title: String, detail: String) {
        let bytes = urls.reduce(0) { $0 + SizeBudget.fileSize($1) }
        let size = bytes > 0 ? ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) : ""
        guard urls.count == 1, let url = urls.first else { return ("\(urls.count) files", size) }
        return (url.lastPathComponent, size)
    }
}
