// End-to-end driver: posts real mouse/keyboard events against the running ClutchFiles app.
import AppKit

let sourceCenter = CGPoint(x: 400, y: 400) // CG (top-left origin) center of the DragSource window
let workDir = URL(fileURLWithPath: CommandLine.arguments[1])
let sourceBinary = CommandLine.arguments[2]
let fm = FileManager.default

func pause(_ s: Double) { usleep(useconds_t(s * 1_000_000)) }

func waitUntil(_ seconds: Double, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline { if condition() { return true }; pause(0.1) }
    return false
}

func post(_ type: CGEventType, at p: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}

var cursor = CGPoint.zero
func drag(to target: CGPoint, steps: Int = 15) {
    let start = cursor
    for i in 1...steps {
        let t = CGFloat(i) / CGFloat(steps)
        cursor = CGPoint(x: start.x + (target.x - start.x) * t, y: start.y + (target.y - start.y) * t)
        post(.leftMouseDragged, at: cursor)
        pause(0.015)
    }
}

func tapShift(hold: Double = 0.08, key: CGKeyCode = 56, flag: CGEventFlags = .maskShift) {
    let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
    down.flags = flag
    down.post(tap: .cghidEventTap)
    pause(hold)
    let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)!
    up.flags = []
    up.post(tap: .cghidEventTap)
}

/// Bounds of the on-screen ClutchFiles wheel window, in CG coordinates.
func wheelBounds() -> CGRect? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in list where (w[kCGWindowOwnerName as String] as? String) == "ClutchFiles" {
        if let b = w[kCGWindowBounds as String] as? [String: CGFloat], let width = b["Width"], width > 200, width == b["Height"] {
            return CGRect(x: b["X"]!, y: b["Y"]!, width: width, height: b["Height"]!)
        }
    }
    return nil
}

/// Screen point at the middle of slice `index` of `count` (slice 0 at top, clockwise).
func slicePoint(_ index: Int, of count: Int, in wheel: CGRect) -> CGPoint {
    let outer = wheel.width / 2 - 2
    let radius = (outer * 0.32 + outer) / 2
    let angle = CGFloat.pi / 2 - CGFloat(index) * 2 * .pi / CGFloat(count)
    return CGPoint(x: wheel.midX + cos(angle) * radius, y: wheel.midY - sin(angle) * radius) // CG y is down
}

enum Drop { case slice(Int, of: Int), hub, away }

struct Outcome { var wheelShown: Bool; var wheelClosedAfter: Bool }

func runDrag(files: [URL], tap: Bool, holdShift: Double = 0.08, command: Bool = false, drop: Drop) -> Outcome {
    let source = Process()
    source.executableURL = URL(fileURLWithPath: sourceBinary)
    source.arguments = files.map(\.path)
    try! source.run()
    // Wait for the helper's window instead of a fixed delay; first launches of a fresh build are slow.
    _ = waitUntil(10) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerName as String] as? String) == "DragSource" }
    }
    pause(0.4)

    cursor = sourceCenter
    post(.mouseMoved, at: cursor); pause(0.1)
    post(.leftMouseDown, at: cursor); pause(0.1)
    drag(to: CGPoint(x: 520, y: 420))
    pause(0.3)
    if tap { command ? tapShift(hold: holdShift, key: 55, flag: .maskCommand) : tapShift(hold: holdShift) }
    pause(0.4)
    let wheel = wheelBounds()
    switch drop {
    case .slice(let i, let n):
        if let wheel { drag(to: slicePoint(i, of: n, in: wheel)) }
    case .hub:
        if let wheel { drag(to: CGPoint(x: wheel.midX + 3, y: wheel.midY + 3)) }
    case .away:
        drag(to: CGPoint(x: 310, y: 310)) // corner of our own test window: outside the wheel, never another app
    }
    pause(0.25)
    post(.leftMouseUp, at: cursor)
    pause(1.5)
    let closed = wheelBounds() == nil
    source.terminate()
    pause(0.3)
    return Outcome(wheelShown: wheel != nil, wheelClosedAfter: closed)
}

func makePNG(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    return url
}

/// An opaque, photo-like PNG (gradient + noise): big enough that Compress really saves space.
func makePhotoPNG(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let width = 600, height = 400
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    var generator = SystemRandomNumberGenerator()
    for y in 0..<height {
        for x in 0..<width {
            var pixel = [x * 255 / width, y * 255 / height, 128].map { min(255, $0 + Int.random(in: 0..<24, using: &generator)) }
            rep.setPixel(&pixel, atX: x, y: y)
        }
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    return url
}

/// A full-quality, photo-like JPEG that Compress can really shrink.
func makePhotoJPG(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let seed = makePhotoPNG("tmp-seed.png")
    let rep = NSBitmapImageRep(data: try! Data(contentsOf: seed))!
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 1.0])!.write(to: url)
    try? fm.removeItem(at: seed)
    return url
}

func makeJPG(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let rep = NSBitmapImageRep(data: try! Data(contentsOf: makePNG("tmp-seed.png")))!
    try! rep.representation(using: .jpeg, properties: [:])!.write(to: url)
    try? fm.removeItem(at: workDir.appendingPathComponent("tmp-seed.png"))
    return url
}

func files() -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: workDir.path)) ?? []) }

var passed = 0, failed = 0
func check(_ name: String, _ condition: Bool, _ detail: String) {
    guard selected(name) else { return }
    if condition { passed += 1; print("PASS  \(name)") } else { failed += 1; print("FAIL  \(name) — \(detail)") }
}

func scenario(_ name: String, setup: () -> [URL], tap: Bool = true, hold: Double = 0.08, drop: Drop,
              expectWheel: Bool, expectNew: Set<String>) {
    guard selected(name) else { return }
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
    let inputs = setup()
    let before = files()
    let outcome = runDrag(files: inputs, tap: tap, holdShift: hold, drop: drop)
    let created = files().subtracting(before)
    check("\(name): wheel \(expectWheel ? "opened" : "stayed closed")", outcome.wheelShown == expectWheel,
          "wheelShown=\(outcome.wheelShown)")
    check("\(name): wheel closed after drop", outcome.wheelClosedAfter, "wheel still on screen")
    check("\(name): files created", created == expectNew, "expected \(expectNew.sorted()) got \(created.sorted())")
}

// PNG targets: [JPG, HEIC, AVIF, PDF, TXT, TIFF, GIF, BMP]; JPG: [PNG, HEIC, …]; mixed is capped at 8.
scenario("PNG → JPG", setup: { [makePNG("tree.png")] }, drop: .slice(0, of: 8), expectWheel: true, expectNew: ["tree.jpg"])
scenario("PNG → HEIC", setup: { [makePNG("tree.png")] }, drop: .slice(1, of: 8), expectWheel: true, expectNew: ["tree.heic"])
scenario("PNG → AVIF", setup: { [makePNG("tree.png")] }, drop: .slice(2, of: 8), expectWheel: true, expectNew: ["tree.avif"])
scenario("PNG → TIFF", setup: { [makePNG("tree.png")] }, drop: .slice(5, of: 8), expectWheel: true, expectNew: ["tree.tiff"])
scenario("PNG → BMP", setup: { [makePNG("tree.png")] }, drop: .slice(7, of: 8), expectWheel: true, expectNew: ["tree.bmp"])
scenario("PNG → GIF", setup: { [makePNG("tree.png")] }, drop: .slice(6, of: 8), expectWheel: true, expectNew: ["tree.gif"])
scenario("PNG → PDF", setup: { [makePNG("tree.png")] }, drop: .slice(3, of: 8), expectWheel: true, expectNew: ["tree.pdf"])
scenario("JPG → PNG", setup: { [makeJPG("photo.jpg")] }, drop: .slice(0, of: 8), expectWheel: true, expectNew: ["photo.png"])
scenario("3 PNGs → JPG", setup: { [makePNG("a.png"), makePNG("b.png"), makePNG("c.png")] },
         drop: .slice(0, of: 8), expectWheel: true, expectNew: ["a.jpg", "b.jpg", "c.jpg"])
scenario("3 PNGs → one PDF", setup: { [makePNG("a.png"), makePNG("b.png"), makePNG("c.png")] },
         drop: .slice(3, of: 8), expectWheel: true, expectNew: ["Photos.pdf"])
scenario("PNG+JPG → JPG skips the JPG", setup: { [makePNG("a.png"), makeJPG("b.jpg")] },
         drop: .slice(0, of: 8), expectWheel: true, expectNew: ["a.jpg"])
scenario("Unicode name ☀️ é → JPG", setup: { [makePNG("Ferien ☀️ é.png")] }, drop: .slice(0, of: 8),
         expectWheel: true, expectNew: ["Ferien ☀️ é.jpg"])
scenario("Existing output gets ' 2'", setup: { let u = makePNG("dup.png"); _ = makePNG("dup.jpg"); return [u] },
         drop: .slice(0, of: 8), expectWheel: true, expectNew: ["dup 2.jpg"])
scenario("Drop on center hub does nothing", setup: { [makePNG("tree.png")] }, drop: .hub, expectWheel: true, expectNew: [])
scenario("Drop outside wheel does nothing", setup: { [makePNG("tree.png")] }, drop: .away, expectWheel: true, expectNew: [])
scenario("No Shift tap → no wheel", setup: { [makePNG("tree.png")] }, tap: false, drop: .away, expectWheel: false, expectNew: [])
scenario("Slow Shift hold still opens wheel", setup: { [makePNG("tree.png")] }, hold: 1.0, drop: .slice(0, of: 8), expectWheel: true, expectNew: ["tree.jpg"])
scenario("Unsupported file → no wheel", setup: {
    let u = workDir.appendingPathComponent("data.xyz"); try! "hi".write(to: u, atomically: true, encoding: .utf8); return [u]
}, drop: .away, expectWheel: false, expectNew: [])

// MARK: Tools wheel (Command)

func clutchFilesApp() -> AXUIElement {
    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "app.clutchfiles.ClutchFiles").first!.processIdentifier
    return AXUIElementCreateApplication(pid)
}

/// ONLY=<text> runs just the scenarios whose name contains it; KEEP_OPEN=1 leaves the last tool window open.
let onlyScenario = ProcessInfo.processInfo.environment["ONLY"]
let keepOpen = ProcessInfo.processInfo.environment["KEEP_OPEN"] != nil
func selected(_ name: String) -> Bool { onlyScenario.map { name.contains($0) } ?? true }

func windowSize(_ w: AXUIElement) -> CGSize {
    guard let value = axAttr(w, kAXSizeAttribute) else { return .zero }
    var size = CGSize.zero
    AXValueGetValue(value as! AXValue, .cgSize, &size)
    return size
}

func axAttr(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, a as CFString, &v); return v }

func toolWindows() -> [AXUIElement] { (axAttr(clutchFilesApp(), kAXWindowsAttribute) as? [AXUIElement]) ?? [] }

func windowTitle(_ w: AXUIElement) -> String { axAttr(w, kAXTitleAttribute) as? String ?? "" }

func findButton(_ e: AXUIElement, titled title: String, depth: Int = 0) -> AXUIElement? {
    if depth > 25 { return nil }
    if (axAttr(e, kAXRoleAttribute) as? String) == kAXButtonRole as String,
       (axAttr(e, kAXTitleAttribute) as? String) == title || (axAttr(e, kAXDescriptionAttribute) as? String) == title { return e }
    for child in (axAttr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
        if let hit = findButton(child, titled: title, depth: depth + 1) { return hit }
    }
    return nil
}

func waitFor<T>(_ seconds: Double, _ probe: () -> T?) -> T? {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline { if let value = probe() { return value }; pause(0.2) }
    return nil
}

func closeAllToolWindows() {
    for w in toolWindows() {
        if let close = axAttr(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) }
    }
    pause(0.4)
}

/// Tool order on the wheel for a single image: Compress, Metadata, Edit, Annotate, Add BG, Crop, Redact.
func toolScenario(_ name: String, slice: Int, of count: Int = 7, files: () -> [URL], expectTitle: String,
                  saveButton: String? = nil, expectNew: Set<String> = []) {
    guard selected(name) else { return }
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
    let inputs = files()
    let snapshot = Set((try? fm.contentsOfDirectory(atPath: workDir.path)) ?? [])
    let outcome = runDrag(files: inputs, tap: true, command: true, drop: .slice(slice, of: count))
    check("\(name): tools wheel opened", outcome.wheelShown, "no wheel")
    let window = waitFor(5) { toolWindows().first { windowTitle($0) == expectTitle } }
    check("\(name): '\(expectTitle)' window opened", window != nil, "windows: \(toolWindows().map(windowTitle))")
    if let window {
        let size = windowSize(window)
        check("\(name): window is visible size", size.width >= 300 && size.height >= 150, "size \(size)")
    }
    if let window, let saveButton {
        let button = waitFor(5) { findButton(window, titled: saveButton) }
        check("\(name): '\(saveButton)' button found", button != nil, "missing button")
        if let button {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            let newFiles = { Set((try? fm.contentsOfDirectory(atPath: workDir.path)) ?? []).subtracting(snapshot) }
            // A batch writes files one by one: wait for all of them, not just the first.
            let created = waitFor(10) { () -> Set<String>? in
                let now = newFiles()
                return now.isEmpty || now.count < expectNew.count ? nil : now
            } ?? newFiles()
            check("\(name): saved files", created == expectNew, "expected \(expectNew.sorted()) got \(created.sorted())")
            // A file appears as soon as writing starts: wait for the window to finish before the folder is cleared.
            if !expectNew.isEmpty {
                check("\(name): finished", waitFor(60) { findButton(window, titled: "Done") } != nil, "no Done button")
            }
        }
    }
    if !keepOpen { closeAllToolWindows() }
}

closeAllToolWindows()
toolScenario("Compress", slice: 0, of: 8, files: { [makePhotoPNG("pic.png")] }, expectTitle: "Compress Images",
             saveButton: "Compress", expectNew: ["pic compressed.jpg"])
toolScenario("Form Photo", slice: 1, of: 8, files: { [makeJPG("pic.jpg")] }, expectTitle: "Photo for a Form",
             saveButton: "Save Photo", expectNew: ["pic form.jpg"])
toolScenario("Metadata", slice: 2, of: 8, files: { [makeJPG("pic.jpg")] }, expectTitle: "Edit Metadata",
             saveButton: "Save Copy", expectNew: ["pic metadata.jpg"])
toolScenario("Edit", slice: 3, of: 8, files: { [makePNG("pic.png")] }, expectTitle: "Edit Photo")
toolScenario("Annotate", slice: 4, of: 8, files: { [makePNG("pic.png")] }, expectTitle: "Annotate Photo")
toolScenario("Background", slice: 5, of: 8, files: { [makePNG("pic.png")] }, expectTitle: "Background",
             saveButton: "Save Copy", expectNew: ["pic framed.png"])
toolScenario("Crop", slice: 6, of: 8, files: { [makePNG("pic.png")] }, expectTitle: "Crop Images",
             saveButton: "Crop", expectNew: ["pic cropped.png"])
toolScenario("Redact", slice: 7, of: 8, files: { [makePNG("pic.png")] }, expectTitle: "Redact Photo")
toolScenario("Batch compress (2 files)", slice: 0, of: 3, files: { [makePhotoPNG("a.png"), makePhotoJPG("b.jpg")] },
             expectTitle: "Compress Images", saveButton: "Compress", expectNew: ["a compressed.jpg", "b compressed.jpg"])

// MARK: Video and audio

func ffmpeg(_ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    p.arguments = ["-hide_banner", "-loglevel", "error"] + args
    try! p.run(); p.waitUntilExit()
}

func makeClip(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    ffmpeg(["-f", "lavfi", "-i", "testsrc=size=320x240:rate=25:duration=2", "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p", "-c:a", "aac", url.path])
    return url
}

func makeTone(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    ffmpeg(["-f", "lavfi", "-i", "sine=frequency=440:duration=2", url.path])
    return url
}

/// Waits until `names` exist and the encoder has finished writing them.
func waitForFiles(_ names: Set<String>, seconds: Double = 20) -> Set<String> {
    let found = waitFor(seconds) { () -> Set<String>? in
        let now = Set((try? fm.contentsOfDirectory(atPath: workDir.path)) ?? [])
        return names.isSubset(of: now) ? now : nil
    }
    pause(1.0)
    return found ?? Set((try? fm.contentsOfDirectory(atPath: workDir.path)) ?? [])
}

func mediaConvertScenario(_ name: String, make: () -> URL, slice: Int, of count: Int, expect: String) {
    guard selected(name) else { return }
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
    let input = make()
    let outcome = runDrag(files: [input], tap: true, drop: .slice(slice, of: count))
    check("\(name): wheel opened", outcome.wheelShown, "no wheel")
    let files = waitForFiles([expect])
    check("\(name): created \(expect)", files.contains(expect), "got \(files.sorted())")
}

// .mov targets: MP4, GIF, MP3, WEBM, MKV, AVI, WMV. .wav targets: MP3, M4A, FLAC, OGG, OPUS, AIFF, WMA.
mediaConvertScenario("MOV → MP4", make: { makeClip("clip.mov") }, slice: 0, of: 7, expect: "clip.mp4")
mediaConvertScenario("MOV → GIF", make: { makeClip("clip.mov") }, slice: 1, of: 7, expect: "clip.gif")
mediaConvertScenario("MOV → MP3", make: { makeClip("clip.mov") }, slice: 2, of: 7, expect: "clip.mp3")
mediaConvertScenario("MOV → WEBM", make: { makeClip("clip.mov") }, slice: 3, of: 7, expect: "clip.webm")
mediaConvertScenario("WAV → MP3", make: { makeTone("tone.wav") }, slice: 0, of: 7, expect: "tone.mp3")
mediaConvertScenario("WAV → FLAC", make: { makeTone("tone.wav") }, slice: 2, of: 7, expect: "tone.flac")
toolScenario("Video Compress", slice: 0, of: 2, files: { [makeClip("clip.mov")] }, expectTitle: "Compress Media",
             saveButton: "Compress", expectNew: ["clip compressed.mp4"])
toolScenario("Video Trim", slice: 1, of: 2, files: { [makeClip("clip.mov")] }, expectTitle: "Trim",
             saveButton: "Save Trimmed Copy", expectNew: ["clip trimmed.mov"])
toolScenario("Audio Trim", slice: 1, of: 2, files: { [makeTone("tone.wav")] }, expectTitle: "Trim",
             saveButton: "Save Trimmed Copy", expectNew: ["tone trimmed.wav"])

// MARK: PDF

func makePDF(_ name: String, pages: Int) -> URL {
    let url = workDir.appendingPathComponent(name)
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
    for i in 1...pages {
        ctx.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ("Page \(i)" as NSString).draw(at: CGPoint(x: 72, y: 600), withAttributes: [.font: NSFont.systemFont(ofSize: 40)])
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return url
}

// PDF targets: JPG, PNG, TXT, MD, DOCX, HTML, HEIC, TIFF.
mediaConvertScenario("PDF → JPG pages", make: { makePDF("doc.pdf", pages: 3) }, slice: 0, of: 8, expect: "doc JPG Pages")
check("PDF → JPG pages: 3 page images",
      ((try? fm.contentsOfDirectory(atPath: workDir.appendingPathComponent("doc JPG Pages").path)) ?? []).sorted()
        == ["Page 001.jpg", "Page 002.jpg", "Page 003.jpg"], "wrong page files")
mediaConvertScenario("PDF → TXT", make: { makePDF("doc.pdf", pages: 2) }, slice: 2, of: 8, expect: "doc.txt")
toolScenario("PDF Compress (already small: nothing written)", slice: 0, of: 3, files: { [makePDF("doc.pdf", pages: 3)] },
             expectTitle: "Compress PDF", saveButton: "Compress", expectNew: [])
toolScenario("PDF Organize", slice: 1, of: 3, files: { [makePDF("doc.pdf", pages: 3)] }, expectTitle: "Organize PDF Pages",
             saveButton: "Save Copy", expectNew: ["doc organized.pdf"])
toolScenario("PDF Split", slice: 2, of: 3, files: { [makePDF("doc.pdf", pages: 3)] }, expectTitle: "Split PDF",
             saveButton: "Split", expectNew: ["doc Split"])
toolScenario("PDF Merge", slice: 1, of: 2, files: { [makePDF("a.pdf", pages: 1), makePDF("b.pdf", pages: 2)] },
             expectTitle: "Merge PDFs", saveButton: "Merge 2 PDFs", expectNew: ["Merged.pdf"])

// MARK: Unsupported-file notice bubble

func noticeText() -> String? {
    for w in toolWindows() where windowTitle(w) == "ClutchFiles Notice" {
        func find(_ e: AXUIElement, _ d: Int) -> String? {
            if d > 10 { return nil }
            if (axAttr(e, kAXRoleAttribute) as? String) == "AXStaticText", let v = axAttr(e, kAXValueAttribute) as? String { return v }
            for c in (axAttr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { if let t = find(c, d + 1) { return t } }
            return nil
        }
        return find(w, 0)
    }
    return nil
}

func noticeScenario(_ name: String, files make: () -> [URL], key: CGKeyCode, flag: CGEventFlags, expect: String) {
    guard selected(name) else { return }
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
    let source = Process()
    source.executableURL = URL(fileURLWithPath: sourceBinary)
    source.arguments = make().map(\.path)
    try! source.run()
    _ = waitUntil(10) {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
            .contains { ($0[kCGWindowOwnerName as String] as? String) == "DragSource" }
    }
    pause(0.4)
    cursor = sourceCenter
    post(.mouseMoved, at: cursor); pause(0.1)
    post(.leftMouseDown, at: cursor); pause(0.1)
    drag(to: CGPoint(x: 520, y: 420))
    pause(0.3)
    tapShift(key: key, flag: flag)
    let text = waitFor(2) { noticeText() }
    drag(to: CGPoint(x: 310, y: 310))
    post(.leftMouseUp, at: cursor)
    pause(0.5)
    source.terminate()
    pause(0.3)
    check("\(name): bubble says “\(expect)”", text == expect, "got \(text ?? "no bubble")")
    check("\(name): no wheel", wheelBounds() == nil, "a wheel is showing")
}

func makeText(_ name: String) -> URL {
    let u = workDir.appendingPathComponent(name); try! "hello".write(to: u, atomically: true, encoding: .utf8); return u
}

noticeScenario("Shift on .xyz", files: { [makeText("data.xyz")] }, key: 56, flag: .maskShift,
               expect: "ClutchFiles can't convert .xyz files yet")
noticeScenario("Command on .swift", files: { [makeText("App.swift")] }, key: 55, flag: .maskCommand,
               expect: "ClutchFiles doesn't have tools for .swift files yet")
noticeScenario("Shift on PNG + MP3", files: { [makePNG("a.png"), makeTone("b.mp3")] }, key: 56, flag: .maskShift,
               expect: "These files can't be converted together (.mp3, .png)")

// MARK: Control wheel (file actions): AirDrop, Float, Copy, Move, Copy Path, Terminal

/// Drag a file, tap Control, drop on a slice. Returns whether the wheel opened.
func actionDrag(_ files: [URL], slice: Int?) -> Bool {
    guard onlyScenario == nil else { return false }
    let source = Process()
    source.executableURL = URL(fileURLWithPath: sourceBinary)
    source.arguments = files.map(\.path)
    try! source.run()
    _ = waitUntil(10) {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
            .contains { ($0[kCGWindowOwnerName as String] as? String) == "DragSource" }
    }
    pause(0.4)
    cursor = sourceCenter
    post(.mouseMoved, at: cursor); pause(0.1)
    post(.leftMouseDown, at: cursor); pause(0.1)
    drag(to: CGPoint(x: 520, y: 420)); pause(0.3)
    tapShift(key: 59, flag: .maskControl)
    pause(0.4)
    let wheel = wheelBounds()
    if let wheel, let slice { drag(to: slicePoint(slice, of: 6, in: wheel)) } else { drag(to: CGPoint(x: 310, y: 310)) }
    pause(0.25)
    post(.leftMouseUp, at: cursor)
    pause(1.0)
    source.terminate(); pause(0.3)
    return wheel != nil
}

func resetWorkDir() {
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
}

let savedClipboard = NSPasteboard.general.string(forType: .string)

resetWorkDir()
let pathFile = makePNG("report card.png")
check("Control → Copy Path: wheel opened", actionDrag([pathFile], slice: 4), "no wheel")
check("Control → Copy Path: clipboard has the path", NSPasteboard.general.string(forType: .string) == pathFile.path,
      "clipboard: \(NSPasteboard.general.string(forType: .string) ?? "nil")")

resetWorkDir()
let copyFile = makePNG("copy me.png")
check("Control → Copy: wheel opened", actionDrag([copyFile], slice: 2), "no wheel")
let copied = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
check("Control → Copy: clipboard has the file", copied?.map(\.lastPathComponent) == ["copy me.png"], "clipboard: \(String(describing: copied))")

resetWorkDir()
check("Control → Float: wheel opened", actionDrag([makePNG("shelf.png")], slice: 1), "no wheel")
let shelf = waitFor(3) { toolWindows().first { windowTitle($0) == "Float" } }
check("Control → Float: shelf window opened", shelf != nil, "windows: \(toolWindows().map(windowTitle))")
if let shelf, let clear = waitFor(2, { findButton(shelf, titled: "Clear") }) {
    AXUIElementPerformAction(clear, kAXPressAction as CFString)
    pause(0.4)
}
check("Control → Float: Clear closes the shelf", !toolWindows().contains { windowTitle($0) == "Float" }, "shelf still open")

resetWorkDir()
check("Control on unsupported .xyz: actions wheel still opens", actionDrag([makeText("data.xyz")], slice: nil), "no wheel")

if let savedClipboard {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(savedClipboard, forType: .string)
}

// MARK: v1 formats

func makeFile(_ name: String, _ text: String) -> URL {
    let u = workDir.appendingPathComponent(name); try! text.write(to: u, atomically: true, encoding: .utf8); return u
}

func makeDocx(_ name: String) -> URL {
    let html = makeFile("seed.html", "<h1>Report</h1><p>Hello <b>world</b></p>")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
    p.arguments = ["-convert", "docx", html.path, "-output", workDir.appendingPathComponent(name).path]
    try! p.run(); p.waitUntilExit()
    try? fm.removeItem(at: html)
    return workDir.appendingPathComponent(name)
}

/// A screenshot-like PNG with real text in it, for OCR.
func makeTextPNG(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 240, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 900, height: 240).fill()
    ("INVOICE 2026" as NSString).draw(at: NSPoint(x: 40, y: 90), withAttributes: [.font: NSFont.systemFont(ofSize: 72, weight: .bold)])
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    return url
}

func makeAnimatedGIF(_ name: String) -> URL {
    let url = workDir.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 8, nil)!
    for i in 0..<8 {
        let ctx = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: CGFloat(i) / 8, green: 0.3, blue: 0.6, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    return url
}

func makeZip(_ name: String) -> URL {
    let folder = workDir.appendingPathComponent("pack")
    try! fm.createDirectory(at: folder, withIntermediateDirectories: true)
    _ = makeFile("pack/one.txt", "1"); _ = makeFile("pack/two.txt", "2")
    let zip = workDir.appendingPathComponent(name)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-c", "-k", folder.path, zip.path]
    try! p.run(); p.waitUntilExit()
    try? fm.removeItem(at: folder)
    return zip
}

// Markdown: PDF, PNG, JPG, DOCX, HTML, TXT, RTF. Code: PDF, PNG, JPG, DOCX, HTML, MD, RTF. DOCX: PDF, TXT, MD, PNG, JPG, HTML, RTF.
mediaConvertScenario("Markdown → PDF", make: { makeFile("notes.md", "# Hello\n\nSome **bold** text.") }, slice: 0, of: 7, expect: "notes.pdf")
mediaConvertScenario("Markdown → PNG", make: { makeFile("notes.md", "# Hello\n\n- one\n- two") }, slice: 1, of: 7, expect: "notes.png")
mediaConvertScenario("Swift code → PNG", make: { makeFile("App.swift", "let answer = 42\nprint(answer)") }, slice: 1, of: 7, expect: "App.png")
mediaConvertScenario("Word → PDF", make: { makeDocx("report.docx") }, slice: 0, of: 7, expect: "report.pdf")
mediaConvertScenario("Photo text → TXT", make: { makeTextPNG("scan.png") }, slice: 4, of: 8, expect: "scan.txt")
check("Photo text → TXT: reads the words",
      (try? String(contentsOf: workDir.appendingPathComponent("scan.txt"), encoding: .utf8))?.contains("INVOICE") == true, "text not recognized")
mediaConvertScenario("SVG → PNG", make: { makeFile("logo.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"60\" height=\"40\"><rect width=\"60\" height=\"40\" fill=\"red\"/></svg>") },
                     slice: 0, of: 4, expect: "logo.png")
mediaConvertScenario("Animated GIF → MP4", make: { makeAnimatedGIF("anim.gif") }, slice: 0, of: 5, expect: "anim.mp4")
mediaConvertScenario("CSV → PDF", make: { makeFile("data.csv", "city,nights\nParis,3\nRome,2\n") }, slice: 0, of: 5, expect: "data.pdf")
mediaConvertScenario("SRT → VTT", make: { makeFile("movie.srt", "1\n00:00:01,000 --> 00:00:02,000\nHello\n") }, slice: 0, of: 2, expect: "movie.vtt")
mediaConvertScenario("ZIP → Extract", make: { makeZip("bundle.zip") }, slice: 0, of: 2, expect: "bundle")
check("ZIP → Extract: files unpacked",
      fm.fileExists(atPath: workDir.appendingPathComponent("bundle/one.txt").path), "missing bundle/one.txt")

// Forgiving keys: Control then Shift → the Shift (convert) wheel opens.
if selected("Control then Shift") {
    try? fm.removeItem(at: workDir)
    try! fm.createDirectory(at: workDir, withIntermediateDirectories: true)
    let input = makePNG("keys.png")
    let source = Process()
    source.executableURL = URL(fileURLWithPath: sourceBinary)
    source.arguments = [input.path]
    try! source.run()
    _ = waitUntil(10) {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
            .contains { ($0[kCGWindowOwnerName as String] as? String) == "DragSource" }
    }
    pause(0.4)
    cursor = sourceCenter
    post(.mouseMoved, at: cursor); pause(0.1)
    post(.leftMouseDown, at: cursor); pause(0.1)
    drag(to: CGPoint(x: 520, y: 420)); pause(0.3)
    let ctrl = CGEvent(keyboardEventSource: nil, virtualKey: 59, keyDown: true)!; ctrl.flags = .maskControl; ctrl.post(tap: .cghidEventTap)
    pause(0.15)
    let both = CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: true)!; both.flags = [.maskControl, .maskShift]; both.post(tap: .cghidEventTap)
    pause(0.15)
    for (key, flags) in [(CGKeyCode(56), CGEventFlags.maskControl), (CGKeyCode(59), CGEventFlags())] {
        let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)!; up.flags = flags; up.post(tap: .cghidEventTap)
    }
    pause(0.4)
    let wheel = wheelBounds()
    if let wheel { drag(to: slicePoint(0, of: 8, in: wheel)) }
    pause(0.25)
    post(.leftMouseUp, at: cursor)
    let files = waitForFiles(["keys.jpg"], seconds: 5)
    source.terminate(); pause(0.3)
    check("Control then Shift: convert wheel opened", wheel != nil, "no wheel")
    check("Control then Shift: converted", files.contains("keys.jpg"), "got \(files.sorted())")
}

print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
