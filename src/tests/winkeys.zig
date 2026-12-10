//! Tests of the keys and the context menu of a text box of Windows in the
//! Windows look (ztk#1080). The tests send the keys with `event generate`
//! to an entry and a text, and read the insert cursor, the selection, the
//! text, and the entries of the menu.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn key(h: *Harness, w: []const u8, k: []const u8) !void {
    var buf: [128]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, "event generate {s} <{s}>", .{ w, k }));
}

test "winkeys: an entry has the keys of a text box of Windows" {
    var h: Harness = undefined;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; .e insert 0 {one two three}; focus -force .e; update");
    _ = try h.eval(".e icursor 13");
    try key(&h, ".e", "Control-Shift-Key-Left");
    try t.expectEqualStrings("8 13", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    // Control-BackSpace with a selection deletes the selection alone.
    try key(&h, ".e", "Control-Key-BackSpace");
    try t.expectEqualStrings("one two ", try h.eval(".e get"));
    try key(&h, ".e", "Control-Key-BackSpace");
    try t.expectEqualStrings("one ", try h.eval(".e get"));
    _ = try h.eval(".e icursor 0");
    try key(&h, ".e", "Control-Key-Delete");
    try t.expectEqualStrings("", try h.eval("string trim [.e get]"));
    try key(&h, ".e", "Control-Key-z");
    try t.expectEqualStrings("one ", try h.eval(".e get"));
    try key(&h, ".e", "Control-Key-a");
    try t.expectEqualStrings("0 4", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    _ = try h.eval(".e selection clear; .e icursor 2");
    try key(&h, ".e", "Control-Key-End");
    try t.expectEqualStrings("4", try h.eval(".e index insert"));
    try key(&h, ".e", "Control-Shift-Key-Home");
    try t.expectEqualStrings("0 4", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    // The keys of the clipboard with Insert and Delete.
    try key(&h, ".e", "Control-Key-Insert");
    try t.expectEqualStrings("one ", try h.eval("clipboard get"));
    try key(&h, ".e", "Shift-Key-Delete");
    try t.expectEqualStrings("", try h.eval(".e get"));
    try key(&h, ".e", "Shift-Key-Insert");
    try t.expectEqualStrings("one ", try h.eval(".e get"));
}

test "winkeys: a text has the keys of a text box of Windows" {
    var h: Harness = undefined;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert 1.0 \"one two\nthree four\"; focus -force .t; .t mark set insert 2.10; update");
    try key(&h, ".t", "Control-Key-BackSpace");
    try t.expectEqualStrings("three ", try h.eval(".t get 2.0 2.end"));
    _ = try h.eval(".t mark set insert 1.0");
    try key(&h, ".t", "Control-Key-Delete");
    try t.expectEqualStrings("two", try h.eval("string trim [.t get 1.0 1.end]"));
    try key(&h, ".t", "Control-Key-a");
    try t.expectEqualStrings("1.0", try h.eval("lindex [.t tag ranges sel] 0"));
}

test "winkeys: the context menu of text has the commands of the edit box of Windows" {
    var h: Harness = undefined;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("entry .e; text .t -height 3 -undo 1; pack .e .t; .e insert 0 {one two}; .t insert 1.0 {alpha beta}; clipboard clear; update");
    const labels = "lmap i {0 2 3 4 5 7} {.__ztk_textmenu entrycget $i -label}";
    const states = "lmap i {0 2 3 4 5 7} {.__ztk_textmenu entrycget $i -state}";
    // A right click keeps the selection: with none, no Cut, Copy, or
    // Delete, and an empty clipboard gives no Paste.
    _ = try h.eval("::ztk::priv::wintextmenu .e 0 0");
    try t.expectEqualStrings("Undo Cut Copy Paste Delete {Select All}", try h.eval(labels));
    try t.expectEqualStrings("Ctrl+X", try h.eval(".__ztk_textmenu entrycget 2 -accelerator"));
    try t.expectEqualStrings("normal disabled disabled disabled disabled normal", try h.eval(states));
    try t.expectEqualStrings("0", try h.eval(".e selection present"));
    _ = try h.eval(".e selection range 4 7; clipboard append xyz; ::ztk::priv::wintextmenu .e 0 0");
    try t.expectEqualStrings("normal normal normal normal normal normal", try h.eval(states));
    try t.expectEqualStrings("4 7", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    // Delete of the menu deletes the selection.
    _ = try h.eval(".__ztk_textmenu invoke 5");
    try t.expectEqualStrings("one ", try h.eval(".e get"));
    // A readonly entry has Copy and Select All.
    _ = try h.eval(".e insert end two; .e selection range 0 3; .e configure -state readonly; ::ztk::priv::wintextmenu .e 0 0");
    try t.expectEqualStrings("disabled disabled normal disabled disabled normal", try h.eval(states));
    // A text: Undo follows `edit canundo`.
    _ = try h.eval(".t edit reset; ::ztk::priv::wintextmenu .t 0 0");
    try t.expectEqualStrings("disabled", try h.eval(".__ztk_textmenu entrycget 0 -state"));
    _ = try h.eval(".t insert end x; ::ztk::priv::wintextmenu .t 0 0");
    try t.expectEqualStrings("normal", try h.eval(".__ztk_textmenu entrycget 0 -state"));
    // The Menu key and Shift-F10 show the menu at the insert cursor.
    _ = try h.eval(".__ztk_textmenu unpost; destroy .__ztk_textmenu; focus -force .t; update");
    try key(&h, ".t", "Key-Menu");
    try t.expectEqualStrings("1", try h.eval("winfo exists .__ztk_textmenu"));
    _ = try h.eval(".__ztk_textmenu unpost; destroy .__ztk_textmenu; focus -force .e; update");
    try key(&h, ".e", "Shift-Key-F10");
    try t.expectEqualStrings("1", try h.eval("winfo exists .__ztk_textmenu"));
}
