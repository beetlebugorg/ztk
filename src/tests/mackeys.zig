//! Tests of the keys of the text system of Cocoa in the macOS look
//! (ztk#1075): Command is Mod1 and Option is Mod2, as in Tk on macOS. The
//! tests send the keys with `event generate` to an entry and a text, and
//! read the insert cursor, the selection, and the text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn key(h: *Harness, w: []const u8, k: []const u8) !void {
    var buf: [128]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, "event generate {s} <{s}>", .{ w, k }));
}

test "mackeys: an entry has the keys of a text field of macOS" {
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; .e insert 0 {one two three}; focus -force .e; update");
    _ = try h.eval(".e icursor 5");
    try key(&h, ".e", "Command-Key-Left");
    try t.expectEqualStrings("0", try h.eval(".e index insert"));
    try key(&h, ".e", "Command-Key-Right");
    try t.expectEqualStrings("13", try h.eval(".e index insert"));
    try key(&h, ".e", "Option-Key-Left");
    try t.expectEqualStrings("8", try h.eval(".e index insert"));
    try key(&h, ".e", "Option-Shift-Key-Left");
    try t.expectEqualStrings("4 8", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    // Option-BackSpace with a selection deletes the selection alone.
    try key(&h, ".e", "Option-Key-BackSpace");
    try t.expectEqualStrings("one three", try h.eval(".e get"));
    try key(&h, ".e", "Option-Key-BackSpace");
    try t.expectEqualStrings("three", try h.eval(".e get"));
    try key(&h, ".e", "Option-Key-Delete");
    try t.expectEqualStrings("", try h.eval(".e get"));
    try key(&h, ".e", "Command-Key-z");
    try t.expectEqualStrings("three", try h.eval(".e get"));
    try key(&h, ".e", "Command-Key-a");
    try t.expectEqualStrings("0 5", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    _ = try h.eval(".e selection clear; .e icursor 2");
    try key(&h, ".e", "Control-Key-k");
    try t.expectEqualStrings("th", try h.eval(".e get"));
    try key(&h, ".e", "Control-Key-b");
    try key(&h, ".e", "Control-Key-d");
    try t.expectEqualStrings("t", try h.eval(".e get"));
    try key(&h, ".e", "Command-Key-BackSpace");
    try t.expectEqualStrings("", try h.eval(".e get"));
}

test "mackeys: a text has the keys of a text view of macOS" {
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert 1.0 \"one two\\nthree four\"; focus -force .t; .t mark set insert 2.4; update");
    try key(&h, ".t", "Command-Key-Left");
    try t.expectEqualStrings("2.0", try h.eval(".t index insert"));
    try key(&h, ".t", "Command-Key-Up");
    try t.expectEqualStrings("1.0", try h.eval(".t index insert"));
    try key(&h, ".t", "Command-Key-Down");
    try t.expectEqualStrings("2.10", try h.eval(".t index insert"));
    try key(&h, ".t", "Option-Key-BackSpace");
    try t.expectEqualStrings("one two\nthree ", try h.eval(".t get 1.0 end-1c"));
    try key(&h, ".t", "Command-Key-BackSpace");
    try t.expectEqualStrings("one two\n", try h.eval(".t get 1.0 end-1c"));
    // Control-k at the end of a line deletes the newline.
    _ = try h.eval(".t mark set insert 1.7");
    try key(&h, ".t", "Control-Key-k");
    try t.expectEqualStrings("one two", try h.eval(".t get 1.0 end-1c"));
    _ = try h.eval(".t mark set insert 1.3");
    try key(&h, ".t", "Control-Key-k");
    try t.expectEqualStrings("one", try h.eval(".t get 1.0 end-1c"));
    try key(&h, ".t", "Command-Key-a");
    try t.expectEqualStrings("1.0 2.0", try h.eval(".t tag ranges sel"));
}

test "mackeys: the other looks keep the keys of Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; .e insert 0 {one two}; focus -force .e; .e icursor 4; update");
    // Command is Alt there: Command-a types nothing and selects nothing.
    try key(&h, ".e", "Command-Key-a");
    try t.expectEqualStrings("one two", try h.eval(".e get"));
    try t.expectEqualStrings("0", try h.eval(".e selection present"));
}

test "mackeys: a right click on text shows the menu of Cocoa with the word under the pointer" {
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("entry .e; text .t -height 3; pack .e .t; .e insert 0 {one two}; .t insert 1.0 {alpha beta}; update");
    // The entry: the word under the pointer is selected, and the menu
    // looks it up.
    const m = try h.eval("set x [lindex [.e bbox 5] 0]; ::ztk::priv::textmenu .e $x 5 0 0");
    _ = m;
    try t.expectEqualStrings("4 7", try h.eval("list [.e index sel.first] [.e index sel.last]"));
    try t.expectEqualStrings("Look Up \u{201c}two\u{201d}", try h.eval(".__ztk_textmenu entrycget 0 -label"));
    try t.expectEqualStrings("normal normal normal", try h.eval("lmap i {2 3 4} {.__ztk_textmenu entrycget $i -state}"));
    try t.expect(std.mem.startsWith(u8, try h.eval(".__ztk_textmenu entrycget 0 -command"), "ztk::mac::lookup . two "));
    // Share… gives the selected word to the share sheet (ztk#1075).
    try t.expectEqualStrings("Share\u{2026} normal {ztk::share::sheet show -text two -parent .e}", try h.eval("lmap o {-label -state -command} {.__ztk_textmenu entrycget 6 $o}"));
    // A readonly entry has no Cut and no Paste.
    _ = try h.eval(".e selection clear; .e configure -state readonly; ::ztk::priv::textmenu .e $x 5 0 0");
    try t.expectEqualStrings("disabled normal disabled", try h.eval("lmap i {2 3 4} {.__ztk_textmenu entrycget $i -state}"));
    // The text.
    _ = try h.eval("lassign [.t bbox 1.7] x y; ::ztk::priv::textmenu .t $x [expr {$y + 2}] 0 0");
    try t.expectEqualStrings("1.6 1.10", try h.eval(".t tag ranges sel"));
    try t.expectEqualStrings("Look Up \u{201c}beta\u{201d}", try h.eval(".__ztk_textmenu entrycget 0 -label"));
    // Without the backend of macOS, Look Up gives the error of a mac command.
    try t.expectEqualStrings("ZTK MAC UNAVAILABLE", try h.eval("catch {ztk::mac::lookup . beta 1 1}; set ::errorCode"));
}

test "mackeys: the backend hears of the selected text for the Services" {
    var h: Harness = undefined;
    try h.initServices();
    defer h.deinit();
    _ = try h.eval("ttk::entry .e; text .t; ttk::entry .r; pack .e .t .r; .e insert 0 {abc def}; focus -force .e; update");
    try t.expectEqualStrings("", h.head.sel_text.items);
    try t.expect(h.head.sel_editable);
    _ = try h.eval(".e selection range 4 7; update");
    try t.expectEqualStrings("def", h.head.sel_text.items);
    // No change: no call.
    const calls = h.head.sel_calls;
    _ = try h.eval("update");
    try t.expectEqual(calls, h.head.sel_calls);
    // A text, over two lines.
    _ = try h.eval(".t insert end \"line1\\nline2\"; .t tag add sel 1.2 2.3; focus -force .t; update");
    try t.expectEqualStrings("ne1\nlin", h.head.sel_text.items);
    try t.expect(h.head.sel_editable);
    _ = try h.eval(".t configure -state disabled; update");
    try t.expect(!h.head.sel_editable);
    // A readonly entry gives its text and accepts none.
    _ = try h.eval(".r insert 0 xyz; .r state readonly; .r selection range 0 2; focus -force .r; update");
    try t.expectEqualStrings("xy", h.head.sel_text.items);
    try t.expect(!h.head.sel_editable);
    // No text widget with the focus: no text.
    _ = try h.eval("button .b; pack .b; focus -force .b; update");
    try t.expectEqualStrings("", h.head.sel_text.items);
    try t.expect(!h.head.sel_editable);
}

const keydict = @import("../widgets/keydict.zig");

test "keybinding: a dict of the user gives the bind lines" {
    const dict =
        \\/* my keys */
        \\{
        \\  // delete a word
        \\  "^w" = "deleteWordBackward:";
        \\  "~\UF702" = ("moveWordLeft:", "moveToBeginningOfLine:");
        \\  "^x" = { "^c" = "copy:"; };
        \\  "^q" = "frobnicate:";
        \\  "$\UF703" = moveRightAndModifySelection:;
        \\}
    ;
    const s = try keydict.script(t.allocator, dict);
    defer t.allocator.free(s);
    try t.expect(std.mem.indexOf(u8, s, "bind Text <Control-Key-w> {if {[%W tag ranges sel] eq \"\"} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordleft 1}; ::ztk::priv::text backspace %W}\n") != null);
    try t.expect(std.mem.indexOf(u8, s, "bind Entry <Control-Key-w> {if {![%W selection present]}") != null);
    try t.expect(std.mem.indexOf(u8, s, "bind Text <Option-Key-Left> {::ztk::priv::text move %W wordleft 0; ::ztk::priv::text move %W home 0}\n") != null);
    try t.expect(std.mem.indexOf(u8, s, "bind Entry <Shift-Key-Right> {::ztk::priv::entry move %W next_char 1}\n") != null);
    try t.expect(std.mem.indexOf(u8, s, "Key-x") == null);
    try t.expect(std.mem.indexOf(u8, s, "Key-q") == null);
    const bad = try keydict.script(t.allocator, "{ \"a\" = ");
    defer t.allocator.free(bad);
    try t.expectEqualStrings("", bad);
}

test "keybinding: a key of the dict deletes a word in the macOS look" {
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    const s = try keydict.script(t.allocator, "{ \"^w\" = \"deleteWordBackward:\"; }");
    defer t.allocator.free(s);
    _ = try h.eval(s);
    _ = try h.eval("text .t; entry .e; pack .t .e; .t insert 1.0 {one two}; .e insert 0 {one two}; focus -force .t; update");
    try key(&h, ".t", "Control-Key-w");
    try t.expectEqualStrings("one ", try h.eval(".t get 1.0 end-1c"));
    _ = try h.eval("focus -force .e; update");
    try key(&h, ".e", "Control-Key-w");
    try t.expectEqualStrings("one ", try h.eval(".e get"));
}
