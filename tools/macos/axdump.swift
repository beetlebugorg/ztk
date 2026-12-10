// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// axdump PID [LABEL]: prints the accessibility tree of the first window of
// a process, one line per element: depth, role, label, value, frame. With
// LABEL, presses the first element with that label (AXPress).
import ApplicationServices
import Foundation

let args = CommandLine.arguments
let pid = pid_t(args[1])!
let press = args.count > 2 ? args[2] : nil
let app = AXUIElementCreateApplication(pid)

func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func str(_ o: AnyObject?) -> String {
    if let s = o as? String { return s }
    if let n = o as? NSNumber { return n.stringValue }
    return ""
}
func frame(_ e: AXUIElement) -> String {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return "\(Int(p.x)),\(Int(p.y)),\(Int(s.width)),\(Int(s.height))"
}
var pressed = false
func walk(_ e: AXUIElement, _ depth: Int) {
    let role = str(attr(e, kAXRoleAttribute))
    let label = str(attr(e, kAXDescriptionAttribute)) + str(attr(e, kAXTitleAttribute))
    let value = str(attr(e, kAXValueAttribute))
    let enabled = str(attr(e, kAXEnabledAttribute))
    print("ax: \(depth)|\(role)|\(label)|\(value)|\(enabled)|\(frame(e))")
    if let p = press, !pressed, label == p {
        pressed = AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
        print(pressed ? "ax: pressed" : "ax: press failed")
    }
    if let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] { for k in kids { walk(k, depth + 1) } }
}
guard AXIsProcessTrusted() else { print("ax: not trusted"); exit(2) }
guard let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement], let w = wins.first else { print("ax: no window"); exit(1) }
walk(w, 0)
