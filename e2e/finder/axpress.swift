// Real-Finder test helper: presses a button by title via Accessibility. Usage: axpress <bundle-id> <title>
// Presses a button by title in an app's windows via Accessibility. Usage: axpress <bundle-id> <title>
import AppKit
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: CommandLine.arguments[1])
func a(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
func find(_ e: AXUIElement, _ t: String, _ d: Int = 0) -> AXUIElement? {
    if d > 30 { return nil }
    if (a(e, kAXRoleAttribute) as? String) == "AXButton", (a(e, kAXTitleAttribute) as? String) == t || (a(e, kAXDescriptionAttribute) as? String) == t { return e }
    for c in (a(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { if let h = find(c, t, d + 1) { return h } }
    return nil
}
for app in apps {
    let root = AXUIElementCreateApplication(app.processIdentifier)
    for w in (a(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
        if let b = find(w, CommandLine.arguments[2]) { print("pressed in", a(w, kAXTitleAttribute) as? String ?? "?"); AXUIElementPerformAction(b, kAXPressAction as CFString); exit(0) }
    }
}
print("not found"); exit(1)
