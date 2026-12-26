import AppKit

/// A small, non-blocking message near the pointer that fades away on its own.
enum NoticeBubble {
    static let visibleDuration: TimeInterval = 2.2
    static let fadeDuration: TimeInterval = 0.3
    static let pointerOffset: CGFloat = 24
    static let padding = NSSize(width: 16, height: 10)
    /// Accessibility title, so UI tests can find the bubble.
    static let windowTitle = "ClutchFiles Notice"

    private static var current: NSPanel?

    static func show(_ text: String, at screenPoint: NSPoint) {
        current?.orderOut(nil)

        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + padding.width * 2, height: label.frame.height + padding.height * 2)

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = size.height / 2
        background.layer?.masksToBounds = true
        label.frame.origin = NSPoint(x: padding.width, y: padding.height)
        background.addSubview(label)

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = windowTitle
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = background
        panel.setFrameOrigin(NSPoint(x: screenPoint.x - size.width / 2, y: screenPoint.y + pointerOffset))
        panel.orderFrontRegardless()
        current = panel

        DispatchQueue.main.asyncAfter(deadline: .now() + visibleDuration) {
            guard current === panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = fadeDuration
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if current === panel { current = nil }
            })
        }
    }
}
