// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Drags the bottom right corner of the largest window of the process PID
// by DX and DY points, in STEPS moves of 16 ms, as a user resizes a
// window, then prints the bounds of the window. It moves the real mouse,
// so it needs a desktop and the permission of Accessibility for the
// terminal: tests/macos-live-resize.sh runs it by hand.
//   swiftc -O tools/macos/drag-corner.swift -o drag-corner
//   drag-corner PID DX DY STEPS
import CoreGraphics
import Foundation

let a = Array(CommandLine.arguments.dropFirst())
guard a.count == 4, let pid = Int(a[0]), let dx = Double(a[1]), let dy = Double(a[2]), let steps = Int(a[3]), steps > 0 else {
    FileHandle.standardError.write("usage: drag-corner PID DX DY STEPS\n".data(using: .utf8)!)
    exit(2)
}

func bounds() -> CGRect? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var best: CGRect? = nil
    for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid {
        guard let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { continue }
        if best == nil || r.width * r.height > best!.width * best!.height { best = r }
    }
    return best
}

func post(_ t: CGEventType, _ x: Double, _ y: Double) {
    CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(16000)
}

guard let r = bounds() else {
    FileHandle.standardError.write("drag-corner: no window of the process \(pid)\n".data(using: .utf8)!)
    exit(1)
}
let x0 = Double(r.maxX) - 2, y0 = Double(r.maxY) - 2
post(.mouseMoved, x0, y0)
post(.leftMouseDown, x0, y0)
for i in 1...steps {
    let f = Double(i) / Double(steps)
    post(.leftMouseDragged, x0 + dx * f, y0 + dy * f)
}
usleep(200000)
post(.leftMouseUp, x0 + dx, y0 + dy)
usleep(300000)
if let e = bounds() { print("drag-corner: \(Int(r.width))x\(Int(r.height)) -> \(Int(e.width))x\(Int(e.height))") }
