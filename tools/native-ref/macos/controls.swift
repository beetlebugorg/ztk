// The controls of ztk#1071 in a real AppKit window, for a capture of the
// screen next to the golden pictures of src/tests/aqua_look.zig. AppKit
// draws glass, the tabs of a tab view, and the focus ring only on the
// screen, which cacheDisplayInRect (main.zig) does not give.
//
//   swiftc -O tools/native-ref/macos/controls.swift -o controls
//   ./controls light|dark login|controls   # prints the window number
//   screencapture -x -o -l NUMBER out.png
//
// The window shows only made-up text and quits after 6 seconds.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import AppKit

let args = CommandLine.arguments
let dark = args.count > 1 && args[1] == "dark"
let which = args.count > 2 ? args[2] : "login"
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let size = which == "login" ? NSSize(width: 340, height: 210) : NSSize(width: 360, height: 330)
let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: size), styleMask: [.titled], backing: .buffered, defer: false)
win.title = which == "login" ? "Login" : "Controls"
win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
let v = win.contentView!

// y from the top of the window, as the grid of the Tcl script places it.
func at(_ c: NSView, _ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) {
    c.frame = NSRect(x: x, y: size.height - top - h, width: w, height: h)
    v.addSubview(c)
}

if which == "login" {
    let tv = NSTabView()
    for (i, t) in ["Account", "Server"].enumerated() {
        let item = NSTabViewItem(identifier: i); item.label = t; tv.addTabViewItem(item)
    }
    at(tv, 6, 6, 328, 160)
    let page = tv.tabViewItem(at: 0).view!
    func put(_ c: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { c.frame = NSRect(x: x, y: y, width: w, height: h); page.addSubview(c) }
    put(NSTextField(labelWithString: "Name:"), 8, 80, 80, 20)
    let name = NSTextField(frame: .zero); name.stringValue = "ada"; put(name, 90, 78, 190, 24)
    put(NSTextField(labelWithString: "Password:"), 8, 50, 80, 20)
    let pw = NSSecureTextField(frame: .zero); pw.stringValue = "secret"; put(pw, 90, 48, 190, 24)
    let cb = NSButton(checkboxWithTitle: "Remember the password", target: nil, action: nil); cb.state = .on; put(cb, 8, 16, 220, 20)
    let cancel = NSButton(title: "Cancel", target: nil, action: nil); at(cancel, 180, 176, 70, 24)
    let ok = NSButton(title: "Login", target: nil, action: nil); ok.keyEquivalent = "\r"; at(ok, 258, 176, 70, 24)
} else {
    let pop = NSPopUpButton(frame: .zero, pullsDown: false); pop.addItems(withTitles: ["Medium", "Small"]); at(pop, 8, 4, 110, 24)
    let pull = NSPopUpButton(frame: .zero, pullsDown: true); pull.addItems(withTitles: ["Actions", "Open"]); at(pull, 180, 4, 110, 24)
    let combo = NSComboBox(frame: .zero); combo.addItems(withObjectValues: ["Red", "Green", "Blue"]); combo.stringValue = "Green"; at(combo, 8, 36, 150, 24)
    let field = NSTextField(frame: .zero); field.stringValue = "3"; at(field, 180, 36, 50, 24)
    let step = NSStepper(frame: .zero); at(step, 232, 36, 19, 24)
    let seg = NSSegmentedControl(labels: ["Day", "Week"], trackingMode: .selectOne, target: nil, action: nil)
    seg.selectedSegment = 0; seg.segmentDistribution = .fillEqually; at(seg, 8, 68, 344, 24)
    let bar = NSProgressIndicator(frame: .zero); bar.isIndeterminate = false; bar.doubleValue = 40; at(bar, 8, 100, 344, 20)
    let spin = NSProgressIndicator(frame: .zero); spin.style = .spinning; spin.controlSize = .small; at(spin, 8, 128, 16, 16)
    let sep = NSBox(frame: .zero); sep.boxType = .separator; at(sep, 8, 156, 344, 1)
    let table = NSTableView()
    for (id, title) in [("name", "Name"), ("size", "Size")] {
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id)); col.title = title; col.width = 150; table.addTableColumn(col)
    }
    final class Rows: NSObject, NSTableViewDataSource {
        let rows = [("Notes", "12"), ("Photos", "340"), ("Music", "1200"), ("Mail", "56"), ("Code", "88"), ("Books", "7")]
        func numberOfRows(in t: NSTableView) -> Int { rows.count }
        func tableView(_ t: NSTableView, objectValueFor c: NSTableColumn?, row: Int) -> Any? { c?.identifier.rawValue == "name" ? rows[row].0 : rows[row].1 }
    }
    let rows = Rows(); table.dataSource = rows
    table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .legacy
    at(scroll, 8, 166, 344, 130)
    withExtendedLifetime(rows) {}
    objc_setAssociatedObject(table, "rows", rows, .OBJC_ASSOCIATION_RETAIN)
}
win.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
print(win.windowNumber); fflush(stdout)
DispatchQueue.main.asyncAfter(deadline: .now() + 6) { app.terminate(nil) }
app.run()
