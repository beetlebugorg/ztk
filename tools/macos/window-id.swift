// SPDX-License-Identifier: BSD-2-Clause
// Prints the id of the largest window on screen of the app with the name
// OWNER, for `screencapture -l ID`, or nothing when the app shows none:
//   swift tools/macos/window-id.swift OWNER
// tools/showcase-shots.tcl takes the window of the device of DeviceHub
// ("Device Hub", the Simulator of Xcode) and of the Android emulator with it.
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: window-id.swift OWNER\n".data(using: .utf8)!)
    exit(2)
}
let owner = CommandLine.arguments[1]
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (id: Int, area: Double)? = nil
for w in list {
    guard (w[kCGWindowOwnerName as String] as? String) == owner,
          (w[kCGWindowLayer as String] as? Int) == 0,
          let id = w[kCGWindowNumber as String] as? Int,
          let b = w[kCGWindowBounds as String] as? [String: Double] else { continue }
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    if best == nil || area > best!.area { best = (id, area) }
}
if let b = best { print(b.id) }
