import AVKit
import ClutchFilesCore
import SwiftUI

struct TrimToolView: View {
    static let minimumLength = 0.1
    static let timeObserverInterval = 0.05

    let url: URL
    let close: () -> Void
    @StateObject private var task = ToolTask()
    @State private var player: AVPlayer
    @State private var duration = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var startText = ""
    @State private var endText = ""
    @State private var fraction = 0.0
    @State private var token = CancellationToken()
    @State private var loadError: String?

    init(url: URL, close: @escaping () -> Void) {
        self.url = url
        self.close = close
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        VStack(spacing: 0) {
            PlayerView(player: player)
                .background(Color.black)
            Form {
                if let loadError {
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                Section("Keep") {
                    SliderRow(title: "Start", value: $start, range: 0...max(duration, Self.minimumLength), format: Timecode.string)
                    SliderRow(title: "End", value: $end, range: 0...max(duration, Self.minimumLength), format: Timecode.string)
                    HStack {
                        TextField("Start", text: $startText).onSubmit { if let s = Timecode.seconds(from: startText) { start = s } }
                        TextField("End", text: $endText).onSubmit { if let e = Timecode.seconds(from: endText) { end = e } }
                        Button("Set Start Here") { start = player.currentTime().seconds }
                        Button("Set End Here") { end = player.currentTime().seconds }
                        Button("Preview") { preview() }
                    }
                    LabeledContent("Length", value: Timecode.string(from: max(end - start, 0)))
                }
                if task.isBusy {
                    ProgressView(value: fraction)
                    Button("Stop") { token.cancel() }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: 250)
            .background(FrostedBackground())
            ToolFooter(task: task, actionTitle: "Save Trimmed Copy", actionDisabled: end - start < Self.minimumLength,
                       close: { player.pause(); close() }, action: save)
        }
        .task { await loadDuration() }
        .onChange(of: start) { value in
            if value > end - Self.minimumLength { start = max(0, end - Self.minimumLength) }
            startText = Timecode.string(from: start)
            player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        .onChange(of: end) { value in
            if value < start + Self.minimumLength { end = min(duration, start + Self.minimumLength) }
            endText = Timecode.string(from: end)
        }
    }

    private func loadDuration() async {
        do {
            let info = try await Task.detached { [url] in try MediaProbe.info(for: url) }.value
            duration = info.duration
            end = info.duration
            startText = Timecode.string(from: 0)
            endText = Timecode.string(from: info.duration)
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Plays just the kept range.
    private func preview() {
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        let stop = end
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + max(stop - start, 0)) { player.pause() }
    }

    private func save() {
        player.pause()
        token = CancellationToken()
        let token = self.token, url = self.url, start = self.start, end = self.end
        fraction = 0
        task.run {
            let output = try MediaEngine.trim(url, start: start, end: end, cancellation: token) { value in
                DispatchQueue.main.async { fraction = value }
            }
            return ([output], nil)
        }
    }
}

/// AVKit's player view (works for audio too, showing controls only).
private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .inline
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}
