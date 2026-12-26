import Foundation

public enum ModifierKey: Hashable, Sendable {
    case shift, command, control, option
}

/// Pure state machine that recognizes "press a modifier key while dragging files".
/// It is fed polled snapshots of global input state, so it needs no Accessibility permission.
/// It is forgiving: it fires on key press during a drag (the latest key wins), when a drag begins with one
/// modifier held, or when a modifier was tapped just before the drag began.
public struct DragTapDetector {
    public struct Sample: Sendable {
        public let mouseDown: Bool
        public let modifiers: Set<ModifierKey>
        /// `NSPasteboard(name: .drag).changeCount`; it changes when a drag session writes items.
        public let dragPasteboardChangeCount: Int
        public let time: TimeInterval

        public init(mouseDown: Bool, modifiers: Set<ModifierKey>, dragPasteboardChangeCount: Int, time: TimeInterval) {
            self.mouseDown = mouseDown
            self.modifiers = modifiers
            self.dragPasteboardChangeCount = dragPasteboardChangeCount
            self.time = time
        }
    }

    public enum Event: Equatable, Sendable {
        case triggered(ModifierKey)
        case dragEnded
    }

    /// A key tapped this soon before a drag starts still counts.
    public static let preDragWindow: TimeInterval = 1.0

    private var baselineChangeCount: Int?
    /// Longest press that still counts as a tap before dragging.
    public static let maxTapDuration: TimeInterval = 0.5

    private var earlyTap: (key: ModifierKey, time: TimeInterval)?
    /// A key pressed while not dragging; becomes an early tap only if released quickly with no click in between.
    private var pendingTap: (key: ModifierKey, pressed: TimeInterval, clicked: Bool)?
    private var isFileDrag = false
    private var previousModifiers: Set<ModifierKey> = []

    public init() {}

    public mutating func process(_ sample: Sample) -> Event? {
        defer { previousModifiers = sample.modifiers }

        if !isFileDrag { trackEarlyTap(sample) }

        guard sample.mouseDown else {
            let ended = isFileDrag
            baselineChangeCount = sample.dragPasteboardChangeCount
            isFileDrag = false
            return ended ? .dragEnded : nil
        }

        guard let baseline = baselineChangeCount else {
            // First sample arrived mid-press (e.g. app launched during a drag): don't guess.
            baselineChangeCount = sample.dragPasteboardChangeCount
            return nil
        }

        if !isFileDrag {
            guard sample.dragPasteboardChangeCount != baseline else { return nil }
            isFileDrag = true
            defer { earlyTap = nil }
            if let held = Self.soleModifier(sample.modifiers) { return .triggered(held) }
            if let tap = earlyTap, sample.time - tap.time <= Self.preDragWindow { return .triggered(tap.key) }
            return nil
        }

        // Exactly one newly pressed key wins, even if others are still held.
        guard let key = Self.soleModifier(sample.modifiers.subtracting(previousModifiers)) else { return nil }
        return .triggered(key)
    }

    /// Pure taps only: shift-/command-click selection holds the key across a click and never counts.
    private mutating func trackEarlyTap(_ sample: Sample) {
        if let key = Self.soleModifier(sample.modifiers.subtracting(previousModifiers)), previousModifiers.isEmpty {
            pendingTap = (key, sample.time, sample.mouseDown)
            return
        }
        guard var pending = pendingTap else { return }
        if sample.mouseDown { pending.clicked = true }
        if !sample.modifiers.contains(pending.key) {
            if !pending.clicked, sample.time - pending.pressed <= Self.maxTapDuration { earlyTap = (pending.key, sample.time) }
            pendingTap = nil
        } else {
            pendingTap = pending
        }
    }

    private static func soleModifier(_ keys: Set<ModifierKey>) -> ModifierKey? {
        keys.count == 1 ? keys.first : nil
    }
}
