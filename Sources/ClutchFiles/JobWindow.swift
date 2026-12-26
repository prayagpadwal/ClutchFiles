import AppKit
import ClutchFilesCore
import SwiftUI

/// Progress for one batch of media jobs, shared with its window.
final class JobProgress: ObservableObject {
    @Published var title = ""
    @Published var currentFile = ""
    @Published var fraction = 0.0
    @Published var completed = 0
    @Published var total = 0
    let cancellation = CancellationToken()
}

/// Small floating window that runs conversion jobs one after another, with progress and Cancel.
/// It only appears if the work takes a moment, so instant conversions don't flash a window.
final class JobWindow {
    static let size = NSSize(width: 380, height: 150)
    static let appearanceDelay: TimeInterval = 0.5
    private static var open: Set<NSWindow> = []

    /// `job` runs off the main thread for each URL and reports 0…1 progress.
    static func run(title: String, urls: [URL],
                    job: @escaping (URL, CancellationToken, @escaping (Double) -> Void) throws -> URL) {
        let progress = JobProgress()
        progress.title = title
        progress.total = urls.count
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .utilityWindow],
                             backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = NSHostingView(rootView: JobView(progress: progress))
        window.center()
        open.insert(window)
        DispatchQueue.main.asyncAfter(deadline: .now() + appearanceDelay) {
            if open.contains(window) { window.orderFrontRegardless() }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            var saved: [URL] = []
            var failures: [(URL, Error)] = []
            for (index, url) in urls.enumerated() {
                if progress.cancellation.isCancelled { break }
                DispatchQueue.main.async {
                    progress.currentFile = url.lastPathComponent
                    progress.completed = index
                    progress.fraction = 0
                }
                do {
                    saved.append(try job(url, progress.cancellation) { value in
                        DispatchQueue.main.async { progress.fraction = value }
                    })
                } catch MediaError.cancelled {
                    break
                } catch {
                    failures.append((url, error))
                }
            }
            DispatchQueue.main.async {
                window.close()
                open.remove(window)
                finish(saved: saved, failures: failures, cancelled: progress.cancellation.isCancelled)
            }
        }
    }

    private static func finish(saved: [URL], failures: [(URL, Error)], cancelled: Bool) {
        guard !cancelled else { return }
        guard !failures.isEmpty else {
            NSSound(named: "Glass")?.play()
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failures.count == 1 ? "This file couldn't be processed" : "\(failures.count) files couldn't be processed"
        alert.informativeText = failures.map { "\($0.0.lastPathComponent): \($0.1.localizedDescription)" }.joined(separator: "\n")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

private struct JobView: View {
    @ObservedObject var progress: JobProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(progress.currentFile).font(.headline).lineLimit(1).truncationMode(.middle)
            ProgressView(value: progress.fraction)
            HStack {
                Text(progress.total > 1 ? "File \(progress.completed + 1) of \(progress.total)" : "\(Int(progress.fraction * 100))%")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { progress.cancellation.cancel() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: JobWindow.size.width)
    }
}
