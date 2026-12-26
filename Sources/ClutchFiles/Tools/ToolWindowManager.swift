import AppKit
import ClutchFilesCore
import SwiftUI

/// Opens one window per tool invocation and keeps it alive until closed.
final class ToolWindowManager: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 980, height: 680)
    static let compactSize = NSSize(width: 560, height: 520)

    private var windows: Set<NSWindow> = []

    func open(_ tool: ImageTool, for urls: [URL]) {
        present(title: tool.windowTitle, size: Self.size(for: tool),
                fitsContent: tool == .compress || tool == .metadata) { close in Self.rootView(for: tool, urls: urls, close: close) }
    }

    func open(_ tool: MediaTool, for urls: [URL]) {
        present(title: tool.windowTitle, size: tool == .compress ? Self.compactSize : Self.defaultSize,
                fitsContent: tool == .compress) { close in
            switch tool {
            case .compress: return AnyView(MediaCompressToolView(urls: urls, close: close))
            case .trim: return AnyView(TrimToolView(url: urls[0], close: close))
            }
        }
    }

    func open(_ tool: PDFTool, for urls: [URL]) {
        present(title: tool.windowTitle, size: tool == .organize ? Self.defaultSize : Self.compactSize,
                fitsContent: tool != .organize) { close in
            switch tool {
            case .compress: return AnyView(PDFCompressToolView(urls: urls, close: close))
            case .organize: return AnyView(OrganizePDFView(url: urls[0], close: close))
            case .split: return AnyView(SplitPDFView(url: urls[0], close: close))
            case .merge: return AnyView(MergePDFView(urls: urls, close: close))
            }
        }
    }

    /// `fitsContent`: the window takes the view's own size and grows or shrinks with it (compact windows).
    private func present(title: String, size: NSSize, fitsContent: Bool = false,
                         content: (@escaping () -> Void) -> AnyView) {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        style.insert(fitsContent ? .fullSizeContentView : .resizable)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style,
                              backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingView(rootView: content { [weak window] in window?.close() })
        window.contentView = hosting
        if fitsContent {
            // Compact windows: the title bar blends into the frosted content below it.
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            // Measure only once the view is in the window; an unattached view reports 0 × 0.
            hosting.layoutSubtreeIfNeeded()
            let fitting = hosting.fittingSize
            if fitting.width > 0, fitting.height > 0 { window.setContentSize(fitting) }
        }
        window.center()
        windows.insert(window)
        NSApp.activate(ignoringOtherApps: true) // menu-bar apps must activate to take keyboard focus
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows.remove(window)
    }

    private static func size(for tool: ImageTool) -> NSSize {
        switch tool {
        case .compress, .metadata: return compactSize
        default: return defaultSize
        }
    }

    private static func rootView(for tool: ImageTool, urls: [URL], close: @escaping () -> Void) -> AnyView {
        switch tool {
        case .compress: return AnyView(CompressToolView(urls: urls, close: close))
        case .formPhoto: return AnyView(LoadingToolView(url: urls[0], close: close) { FormPhotoToolView(image: $0, close: close) })
        case .metadata: return AnyView(MetadataToolView(urls: urls, close: close))
        case .crop: return AnyView(CropToolView(urls: urls, close: close))
        case .edit: return AnyView(LoadingToolView(url: urls[0], close: close) { EditToolView(image: $0, close: close) })
        case .annotate: return AnyView(LoadingToolView(url: urls[0], close: close) { AnnotateToolView(image: $0, close: close) })
        case .background: return AnyView(LoadingToolView(url: urls[0], close: close) { BackgroundToolView(image: $0, close: close) })
        case .redact: return AnyView(LoadingToolView(url: urls[0], close: close) { RedactToolView(image: $0, close: close) })
        }
    }
}
