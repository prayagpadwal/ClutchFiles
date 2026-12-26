// Real-Finder test helper: locates a file icon in a Finder window via Accessibility. Usage: findicon <file name>
import AppKit
let name = CommandLine.arguments[1]
let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!
let root = AXUIElementCreateApplication(finder.processIdentifier)
func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, a as CFString, &v); return v }
func search(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
    if depth > 14 { return nil }
    for a in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
        if let s = attr(e, a) as? String, s == name { return e }
    }
    for c in (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { if let f = search(c, depth + 1) { return f } }
    return nil
}
guard let el = search(root, 0) else { print("notfound"); exit(1) }
var e = el
// climb to a parent with a frame bigger than text label if needed
var pos = CGPoint.zero, size = CGSize.zero
AXValueGetValue(attr(e, kAXPositionAttribute) as! AXValue, .cgPoint, &pos)
AXValueGetValue(attr(e, kAXSizeAttribute) as! AXValue, .cgSize, &size)
print(Int(pos.x + size.width / 2), Int(pos.y + size.height / 2), "role=\(attr(e, kAXRoleAttribute) as? String ?? "")", "size=\(size)")
