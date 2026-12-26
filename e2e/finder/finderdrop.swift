// Real-Finder test helper: drags a file from Finder, taps Shift, drops on the top wheel slice. Usage: finderdrop <x> <y>
import AppKit
let start = CGPoint(x: Double(CommandLine.arguments[1])!, y: Double(CommandLine.arguments[2])!)
func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
var p = start
func dragTo(_ q: CGPoint) { let s = p; for i in 1...15 { let t = CGFloat(i)/15; p = CGPoint(x: s.x+(q.x-s.x)*t, y: s.y+(q.y-s.y)*t); post(.leftMouseDragged, p); usleep(15000) } }
post(.mouseMoved, p); usleep(100000); post(.leftMouseDown, p); usleep(150000)
dragTo(CGPoint(x: start.x + 120, y: start.y + 80)); usleep(300000)
let d = CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: true)!; d.flags = .maskShift; d.post(tap: .cghidEventTap)
usleep(80000)
let u = CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: false)!; u.flags = []; u.post(tap: .cghidEventTap)
usleep(400000)
let w = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
    .first { ($0[kCGWindowOwnerName as String] as? String) == "ClutchFiles" && (($0[kCGWindowBounds as String] as? [String: CGFloat])?["Width"] ?? 0) > 200 }
guard let b = w?[kCGWindowBounds as String] as? [String: CGFloat] else { print("NO WHEEL"); post(.leftMouseUp, p); exit(1) }
let cx = b["X"]! + b["Width"]! / 2, cy = b["Y"]! + b["Height"]! / 2
dragTo(CGPoint(x: cx, y: cy - 97)); usleep(250000)   // slice 0 (top) = JPG for a PNG
post(.leftMouseUp, p); usleep(1500000)
print("wheel opened at", cx, cy)
