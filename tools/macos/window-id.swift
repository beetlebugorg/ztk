// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Prints the id of the largest window on screen of the app with the name
// OWNER, or of the process PID, for `screencapture -l ID`, or nothing when
// the app shows none:
//   swift tools/macos/window-id.swift OWNER
//   swift tools/macos/window-id.swift -pid PID
// tools/showcase-shots.tcl takes the window of the device of DeviceHub
// ("Device Hub", the Simulator of Xcode) and of the Android emulator with it.
import CoreGraphics
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 1 || (args.count == 2 && args[0] == "-pid") else {
    FileHandle.standardError.write("usage: window-id.swift OWNER | -pid PID\n".data(using: .utf8)!)
    exit(2)
}
let owner: String? = args.count == 1 ? args[0] : nil
let pid: Int? = args.count == 2 ? Int(args[1]) : nil
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (id: Int, area: Double)? = nil
for w in list {
    guard owner == nil || (w[kCGWindowOwnerName as String] as? String) == owner,
          pid == nil || (w[kCGWindowOwnerPID as String] as? Int) == pid,
          (w[kCGWindowLayer as String] as? Int) == 0,
          let id = w[kCGWindowNumber as String] as? Int,
          let b = w[kCGWindowBounds as String] as? [String: Double] else { continue }
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    if best == nil || area > best!.area { best = (id, area) }
}
if let b = best { print(b.id) }
