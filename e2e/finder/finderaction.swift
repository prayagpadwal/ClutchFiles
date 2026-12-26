// Real-Finder action driver: drag the file at (x,y), tap Control, drop on slice <n> of the 6-slice actions wheel.
import AppKit
let start = CGPoint(x: Double(CommandLine.arguments[1])!, y: Double(CommandLine.arguments[2])!)
let slice = Int(CommandLine.arguments[3])!
func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
var p = start
func dragTo(_ q: CGPoint) { let s = p; for i in 1...15 { let t = CGFloat(i)/15; p = CGPoint(x: s.x+(q.x-s.x)*t, y: s.y+(q.y-s.y)*t); post(.leftMouseDragged, p); usleep(15000) } }
post(.mouseMoved, p); usleep(100000); post(.leftMouseDown, p); usleep(150000)
dragTo(CGPoint(x: start.x + 120, y: start.y + 80)); usleep(300000)
let d = CGEvent(keyboardEventSource: nil, virtualKey: 59, keyDown: true)!; d.flags = .maskControl; d.post(tap: .cghidEventTap)
usleep(80000)
let u = CGEvent(keyboardEventSource: nil, virtualKey: 59, keyDown: false)!; u.flags = []; u.post(tap: .cghidEventTap)
usleep(400000)
let w = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
    .first { ($0[kCGWindowOwnerName as String] as? String) == "ClutchFiles" && (($0[kCGWindowBounds as String] as? [String: CGFloat])?["Width"] ?? 0) == 300 }
guard let b = w?[kCGWindowBounds as String] as? [String: CGFloat] else { print("NO WHEEL"); post(.leftMouseUp, p); exit(1) }
let cx = b["X"]! + 150, cy = b["Y"]! + 150
let angle = CGFloat.pi / 2 - CGFloat(slice) * 2 * .pi / 6
let outer: CGFloat = 148, radius = (outer * 0.32 + outer) / 2
dragTo(CGPoint(x: cx + cos(angle) * radius, y: cy - sin(angle) * radius)); usleep(250000)
post(.leftMouseUp, p); usleep(800000)
print("dropped on slice \(slice)")
