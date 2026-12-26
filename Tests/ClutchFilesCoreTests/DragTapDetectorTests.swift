import XCTest
@testable import ClutchFilesCore

final class DragTapDetectorTests: XCTestCase {
    private var detector = DragTapDetector()

    @discardableResult
    private func feed(mouse: Bool, mods: Set<ModifierKey> = [], drag: Int, at t: TimeInterval) -> DragTapDetector.Event? {
        detector.process(.init(mouseDown: mouse, modifiers: mods, dragPasteboardChangeCount: drag, time: t))
    }

    /// Mouse up, then pressed, then the drag pasteboard changes (a file drag started).
    private func startFileDrag(mods: Set<ModifierKey> = [], changeCount: Int = 2, at t: TimeInterval = 0) -> DragTapDetector.Event? {
        feed(mouse: false, mods: mods, drag: changeCount - 1, at: t)
        feed(mouse: true, mods: mods, drag: changeCount - 1, at: t + 0.1)
        return feed(mouse: true, mods: mods, drag: changeCount, at: t + 0.2)
    }

    func test_pressingShiftDuringFileDragTriggersImmediately() {
        _ = startFileDrag()
        XCTAssertEqual(feed(mouse: true, mods: [.shift], drag: 2, at: 0.3), .triggered(.shift))
    }

    func test_releasingShiftAfterTriggerDoesNotTriggerAgain() {
        _ = startFileDrag()
        feed(mouse: true, mods: [.shift], drag: 2, at: 0.3)
        XCTAssertNil(feed(mouse: true, drag: 2, at: 0.4))
    }

    func test_slowHoldStillTriggers() {
        _ = startFileDrag()
        XCTAssertEqual(feed(mouse: true, mods: [.shift], drag: 2, at: 5.0), .triggered(.shift))
        XCTAssertNil(feed(mouse: true, mods: [.shift], drag: 2, at: 7.0))
    }

    func test_shiftHeldBeforeDragStartsTriggersWhenDragBegins() {
        XCTAssertEqual(startFileDrag(mods: [.shift]), .triggered(.shift))
    }

    func test_keyPressedWithoutDragDoesNothing() {
        feed(mouse: false, drag: 1, at: 0)
        XCTAssertNil(feed(mouse: false, mods: [.shift], drag: 1, at: 0.1))
    }

    func test_clickAndHoldWithoutMovingIsNotAFileDrag() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: true, drag: 1, at: 0.1) // pasteboard unchanged: no drag session started
        XCTAssertNil(feed(mouse: true, mods: [.shift], drag: 1, at: 0.2))
    }

    func test_twoModifiersAtOnceDoNotTrigger() {
        _ = startFileDrag()
        XCTAssertNil(feed(mouse: true, mods: [.shift, .command], drag: 2, at: 0.3))
    }

    func test_latestKeyWinsWhileAnotherIsHeld() {
        _ = startFileDrag()
        XCTAssertEqual(feed(mouse: true, mods: [.control], drag: 2, at: 0.3), .triggered(.control))
        XCTAssertEqual(feed(mouse: true, mods: [.control, .shift], drag: 2, at: 0.4), .triggered(.shift))
    }

    func test_keyTappedJustBeforeDraggingCounts() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: false, mods: [.shift], drag: 1, at: 0.1)
        feed(mouse: false, drag: 1, at: 0.2)
        feed(mouse: true, drag: 1, at: 0.5)
        XCTAssertEqual(feed(mouse: true, drag: 2, at: 0.7), .triggered(.shift))
    }

    func test_keyTappedLongBeforeDraggingIsIgnored() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: false, mods: [.shift], drag: 1, at: 0.1)
        feed(mouse: false, drag: 1, at: 0.2)
        feed(mouse: true, drag: 1, at: 3.0)
        XCTAssertNil(feed(mouse: true, drag: 2, at: 3.2))
    }

    func test_shiftClickSelectionThenDragDoesNotOpenAWheel() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: false, mods: [.shift], drag: 1, at: 0.1)
        feed(mouse: true, mods: [.shift], drag: 1, at: 0.2)   // shift-click to extend the Finder selection
        feed(mouse: false, mods: [.shift], drag: 1, at: 0.3)
        feed(mouse: false, drag: 1, at: 0.4)
        feed(mouse: true, drag: 1, at: 0.6)
        XCTAssertNil(feed(mouse: true, drag: 2, at: 0.7))
    }

    func test_longKeyHoldBeforeDragIsNotATap() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: false, mods: [.command], drag: 1, at: 0.1)
        feed(mouse: false, drag: 1, at: 0.9)
        feed(mouse: true, drag: 1, at: 1.0)
        XCTAssertNil(feed(mouse: true, drag: 2, at: 1.1))
    }

    func test_earlyTapIsUsedOnlyOnce() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: false, mods: [.shift], drag: 1, at: 0.1)
        feed(mouse: false, drag: 1, at: 0.2)
        feed(mouse: true, drag: 1, at: 0.3)
        XCTAssertEqual(feed(mouse: true, drag: 2, at: 0.4), .triggered(.shift))
        XCTAssertEqual(feed(mouse: false, drag: 2, at: 0.6), .dragEnded)
        feed(mouse: true, drag: 2, at: 0.7)
        XCTAssertNil(feed(mouse: true, drag: 3, at: 0.8), "the same early tap must not open a second drag's wheel")
    }

    func test_releasingMouseAfterFileDragReportsDragEnded() {
        _ = startFileDrag()
        XCTAssertEqual(feed(mouse: false, drag: 2, at: 0.5), .dragEnded)
    }

    func test_releasingMouseWithoutFileDragReportsNothing() {
        feed(mouse: false, drag: 1, at: 0)
        feed(mouse: true, drag: 1, at: 0.1)
        XCTAssertNil(feed(mouse: false, drag: 1, at: 0.2))
    }

    func test_eachModifierIsReportedSeparately() {
        for key in [ModifierKey.shift, .command, .control, .option] {
            detector = DragTapDetector()
            _ = startFileDrag()
            XCTAssertEqual(feed(mouse: true, mods: [key], drag: 2, at: 0.3), .triggered(key))
        }
    }

    func test_pressingAgainInSameDragTriggersAgain() {
        _ = startFileDrag()
        XCTAssertEqual(feed(mouse: true, mods: [.shift], drag: 2, at: 0.3), .triggered(.shift))
        feed(mouse: true, drag: 2, at: 0.4)
        XCTAssertEqual(feed(mouse: true, mods: [.shift], drag: 2, at: 0.5), .triggered(.shift))
    }

    func test_secondDragWorksAfterFirstEnds() {
        _ = startFileDrag(changeCount: 2)
        XCTAssertEqual(feed(mouse: false, drag: 2, at: 0.5), .dragEnded)
        feed(mouse: true, drag: 2, at: 1.0)
        feed(mouse: true, drag: 3, at: 1.1)
        XCTAssertEqual(feed(mouse: true, mods: [.shift], drag: 3, at: 1.2), .triggered(.shift))
    }

    func test_firstSampleWithMouseAlreadyDownIsNotAFileDrag() {
        // App launched mid-drag: no baseline yet, so it must not misfire.
        feed(mouse: true, drag: 5, at: 0)
        XCTAssertNil(feed(mouse: true, mods: [.shift], drag: 5, at: 0.1))
    }
}
