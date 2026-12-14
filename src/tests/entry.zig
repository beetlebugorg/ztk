//! Tests of the entry widget: the subcommands, the variable link, the
//! keyboard and pointer paths through the class bindings, the caret
//! timer, and the golden images. The expected texts are from `wish`
//! 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const testing_h = @import("../testing.zig");
const t = std.testing;

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("entry .e; grid .e -padx 10 -pady 10; update");
}

fn get(h: *Harness) ![]const u8 {
    return h.eval(".e get");
}

fn typeKeys(h: *Harness, names: []const []const u8) !void {
    for (names) |n| try h.head.press(h.win, n);
    try h.update();
}

test "entry: insert, index, and icursor" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert 0 hello");
    try t.expectEqualStrings("5", try h.eval(".e index end"));
    _ = try h.eval(".e icursor 2");
    try t.expectEqualStrings("2", try h.eval(".e index insert"));
    try t.expectEqualStrings("5", try h.eval(".e index 99"));
    try t.expectEqualStrings("0", try h.eval(".e index -5"));
    try t.expectEqualStrings("bad entry index \"bogus\"", try h.evalError(".e index bogus"));
    try t.expectEqualStrings("wrong # args: should be \".e insert index text\"", try h.evalError(".e insert 0"));
    try t.expectEqualStrings("bad option \"bogus\": must be bbox, cget, configure, delete, get, icursor, index, insert, scan, selection, validate, or xview", try h.evalError(".e bogus"));
    try t.expectEqualStrings("0.0 1.0", try h.eval(".e xview"));
}

test "entry: selection and delete" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert 0 hello; .e selection range 1 3");
    try t.expectEqualStrings("1 1 3", try h.eval("list [.e selection present] [.e index sel.first] [.e index sel.last]"));
    _ = try h.eval(".e delete sel.first sel.last");
    try t.expectEqualStrings("hlo", try get(&h));
    _ = try h.eval(".e selection clear");
    try t.expectEqualStrings("selection isn't in widget .e", try h.evalError(".e index sel.first"));
    try t.expectEqualStrings("bad selection option \"bogus\": must be adjust, clear, from, present, range, or to", try h.evalError(".e selection bogus"));
    _ = try h.eval(".e delete 0 end; .e insert end abc; .e insert 1 XY");
    try t.expectEqualStrings("aXYbc", try get(&h));
    _ = try h.eval(".e delete 2");
    try t.expectEqualStrings("aXbc", try get(&h));
}

test "entry: readonly and disabled keep the text" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert 0 abc; .e configure -state readonly; .e insert end zzz; .e delete 0");
    try t.expectEqualStrings("abc", try get(&h));
    _ = try h.eval(".e configure -state disabled; .e insert end zzz");
    try t.expectEqualStrings("abc", try get(&h));
    try t.expectEqualStrings("bad state \"foo\": must be disabled, normal, or readonly", try h.evalError(".e configure -state foo"));
}

test "entry: the text variable works in both directions" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("set tv init; .e configure -textvariable tv");
    try t.expectEqualStrings("init", try get(&h));
    _ = try h.eval(".e insert end Q");
    try t.expectEqualStrings("initQ", try h.eval("set tv"));
    _ = try h.eval("set tv new");
    try t.expectEqualStrings("new", try get(&h));
    _ = try h.eval("entry .f -textvariable fresh; .f insert 0 x");
    try t.expectEqualStrings("x", try h.eval("set fresh"));
}

test "entry: show hides the characters in the scene" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert 0 secret; .e configure -show *; update");
    try t.expectEqualStrings("secret", try get(&h));
    var glyphs: usize = 0;
    var first: ?[4]f32 = null;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != 2) continue;
        glyphs += 1;
        if (first == null) first = q.uv;
        // Every glyph is the same star image.
        try t.expectEqual(first.?[2], q.uv[2]);
    }
    try t.expectEqual(@as(usize, 6), glyphs);
}

test "entry: typing and editing keys go through the bindings" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .e");
    try h.head.typeText(h.win, "Ada");
    try h.update();
    try t.expectEqualStrings("Ada", try get(&h));
    try typeKeys(&h, &.{ "Left", "Left" });
    try h.head.typeText(h.win, "x");
    try h.update();
    try t.expectEqualStrings("Axda", try get(&h));
    try typeKeys(&h, &.{"BackSpace"});
    try t.expectEqualStrings("Ada", try get(&h));
    try typeKeys(&h, &.{ "Home", "Delete" });
    try t.expectEqualStrings("da", try get(&h));
    try typeKeys(&h, &.{"End"});
    try h.head.typeText(h.win, "!");
    try h.update();
    try t.expectEqualStrings("da!", try get(&h));
}

test "entry: Shift-Left selects, Control-a goes to the start" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .e; .e insert 0 abcdef; .e icursor end");
    h.head.setMods(.{ .shift = true });
    try typeKeys(&h, &.{ "Left", "Left" });
    h.head.setMods(.{});
    try h.head.typeText(h.win, "x");
    try h.update();
    try t.expectEqualStrings("abcdx", try get(&h));
    h.head.setMods(.{ .control = true });
    try typeKeys(&h, &.{"a"});
    h.head.setMods(.{});
    try h.head.typeText(h.win, "z");
    try h.update();
    try t.expectEqualStrings("zabcdx", try get(&h));
}

test "entry: Return and Tab make no edit, and other bindings still run" {
    var h: Harness = undefined;
    try h.init();
    _ = try h.eval("entry .e; entry .g; grid .e .g; update; set got none");
    defer h.deinit();
    _ = try h.eval("focus .e; bind .e <Return> {set got [.e get]}");
    try h.head.typeText(h.win, "ab");
    try typeKeys(&h, &.{"Return"});
    try t.expectEqualStrings("ab", try h.eval("set got"));
    try t.expectEqualStrings("ab", try get(&h));
    try typeKeys(&h, &.{"Tab"});
    try t.expectEqualStrings(".g", try h.eval("focus"));
    try t.expectEqualStrings("ab", try get(&h));
}

test "entry: the pointer sets the caret, selects, and picks words" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert 0 {foo bar baz}; update");
    const w = h.app.find(".e").?;
    // The x of the character boundaries, from the widget command.
    const x4 = try std.fmt.parseInt(i32, try h.eval("expr {[winfo x .e] + 10}"), 10);
    _ = x4;
    const y: f32 = @floatFromInt(w.geom.y + @divTrunc(w.geom.h, 2));
    const x0: f32 = @floatFromInt(w.geom.x);
    // Click far right: the caret goes to the end.
    h.head.click(h.win, x0 + 150, y);
    try h.update();
    try t.expectEqualStrings("11", try h.eval(".e index insert"));
    try t.expectEqualStrings(".e", try h.eval("focus"));
    // A press, a move, and a release select.
    h.head.pointerMove(h.win, x0 + 6, y);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, x0 + 150, y);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("1", try h.eval(".e selection present"));
    // A double click selects a word.
    _ = try h.eval(".e selection clear");
    h.head.pointerMove(h.win, x0 + 8 + 4 * 7, y);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("1", try h.eval(".e selection present"));
}

test "entry: a long text scrolls and keeps the caret inside" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .e");
    var i: u32 = 0;
    while (i < 60) : (i += 1) try h.head.typeText(h.win, "m");
    try h.update();
    try t.expectEqualStrings("60", try h.eval(".e index end"));
    const w = h.app.find(".e").?;
    var caret_ok = false;
    for (h.app.lastScene().quads.items) |q| {
        // The caret is a box with the text color fill and a width of 2 device pixels.
        if (q.kind == 0 and q.rect[2] == 2 and q.rect[3] > 8) {
            caret_ok = q.rect[0] >= @as(f32, @floatFromInt(w.geom.x)) and q.rect[0] + 2 <= @as(f32, @floatFromInt(w.geom.x + w.geom.w));
        }
    }
    try t.expect(caret_ok);
}

fn caretQuads(h: *Harness) usize {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == 0 and q.rect[2] == 2 and q.rect[3] > 8) n += 1;
    }
    return n;
}

test "entry: the caret blinks with the clock, and an idle entry draws no frame" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqual(@as(usize, 0), caretQuads(&h));
    _ = try h.eval("focus .e");
    try h.update();
    try t.expectEqual(@as(usize, 1), caretQuads(&h));
    h.head.advance(700);
    try h.update();
    try t.expectEqual(@as(usize, 0), caretQuads(&h));
    h.head.advance(250);
    try h.update();
    try t.expectEqual(@as(usize, 1), caretQuads(&h));
    // With no focus there is no timer and no frame.
    _ = try h.eval("focus .");
    try h.update();
    const drawn = h.head.frames_drawn;
    h.head.advance(5000);
    try h.update();
    try t.expectEqual(drawn, h.head.frames_drawn);
    try t.expectEqual(@as(usize, 0), caretQuads(&h));
}

fn shot(h: *Harness, name: []const u8) !void {
    try h.update();
    try testing_h.expectGolden(name, h.head.image(h.win).?, .{});
    try testing_h.expectScene(name, h.app.lastScene());
}

fn field(h: *Harness, extra: []const u8) !void {
    try h.init();
    _ = try h.eval("wm geometry . 260x60; entry .e -width 20");
    _ = try h.eval("grid .e -padx 10 -pady 12");
    _ = try h.eval(extra);
}

test "entry-empty-focus" {
    var h: Harness = undefined;
    try field(&h, "focus .e");
    defer h.deinit();
    try shot(&h, "entry-empty-focus");
}

test "entry-text" {
    var h: Harness = undefined;
    try field(&h, ".e insert 0 {Hello, entry}");
    defer h.deinit();
    try shot(&h, "entry-text");
}

test "entry-selection" {
    var h: Harness = undefined;
    try field(&h, ".e insert 0 {Hello, entry}; .e selection range 2 8");
    defer h.deinit();
    try shot(&h, "entry-selection");
}

test "entry-scrolled" {
    var h: Harness = undefined;
    try field(&h, ".e insert 0 {A long text that does not fit in the field at all}; focus .e; .e icursor end");
    defer h.deinit();
    try shot(&h, "entry-scrolled");
}

test "entry-disabled" {
    var h: Harness = undefined;
    try field(&h, ".e insert 0 {Disabled text}; .e configure -state disabled");
    defer h.deinit();
    try shot(&h, "entry-disabled");
}

test "entry-show" {
    var h: Harness = undefined;
    try field(&h, ".e insert 0 secret; .e configure -show *");
    defer h.deinit();
    try shot(&h, "entry-show");
}

test "entry: an empty -cursor is good for an entry, a spinbox, and a menu, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings(".e {}", try h.eval("list [entry .e -cursor {}] [.e cget -cursor]"));
    try t.expectEqualStrings(".s {}", try h.eval("list [spinbox .s -cursor {}] [.s cget -cursor]"));
    try t.expectEqualStrings(".m {}", try h.eval("list [menu .m -cursor {}] [.m cget -cursor]"));
    try t.expectEqualStrings("xterm", try h.eval("entry .e2; .e2 cget -cursor"));
    try t.expectEqualStrings("bad cursor spec \"nocursor\"", try h.evalError("entry .e3 -cursor nocursor"));
}

test "entry: a focused entry does not keep a headless run alive" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; focus .e; update");
    try h.app.run();
    try t.expect(h.app.frames >= 1);
}

test "entry: update idletasks runs the scroll command of each change" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("set ::sc {}; .e configure -xscrollcommand {lappend ::sc}; update idletasks");
    try t.expectEqualStrings("0.0 1.0", try h.eval("set ::sc"));
    _ = try h.eval("set ::sc {}; .e insert 0 hello; update idletasks");
    try t.expectEqualStrings("0.0 1.0", try h.eval("set ::sc"));
    // A scroll command that destroys the entry runs in the same update.
    _ = try h.eval(".e configure -xscrollcommand {destroy .e}; update idletasks");
    try t.expectEqualStrings("0", try h.eval("winfo exists .e"));
}

test "entry: bbox of a Hebrew word gives the box of each letter (#1036)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".e insert end \"ab \\u05e9\\u05dc\\u05d5\\u05dd cd\"; update");
    // The letters 3 to 6 go from right to left, each at the left edge of
    // the one before it, between the spaces 2 and 7.
    const check =
        \\set ok 1
        \\proc r {i} { lassign [.e bbox $i] x y w; list $x [expr {$x + $w}] $w }
        \\foreach i {0 1 2 3 4 5 6 7 8 9} { if {[lindex [r $i] 2] <= 0} { set ok 0 } }
        \\if {[lindex [r 2] 1] != [lindex [r 6] 0]} { set ok 0 }
        \\foreach i {3 4 5} { if {[lindex [r [expr {$i + 1}]] 1] != [lindex [r $i] 0]} { set ok 0 } }
        \\if {[lindex [r 3] 1] != [lindex [r 7] 0]} { set ok 0 }
        \\set ok
    ;
    try t.expectEqualStrings("1", try h.eval(check));
}

/// The boxes of pure red fill of the last scene.
fn redBoxes(h: *Harness) usize {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == 0 and q.fill[0] == 1 and q.fill[1] == 0 and q.fill[2] == 0 and q.fill[3] == 1) n += 1;
    }
    return n;
}

test "entry: a selection across a run from right to left draws a box for each piece (ztk#2390)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e -selectbackground #ff0000 -exportselection 0; pack .e; .e insert 0 {abc שלום}; .e selection range 0 2");
    try h.update();
    try t.expectEqual(@as(usize, 1), redBoxes(&h));
    // "c", the space, and the first Hebrew letter: the letter is at the
    // right end of the Hebrew word, apart from "c ".
    _ = try h.eval(".e selection range 2 5");
    try h.update();
    try t.expectEqual(@as(usize, 2), redBoxes(&h));
}

test "entry: a composition at the end of a full field shows inside it (ztk#1884)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e -width 10; pack .e; .e insert 0 mmmmmmmmmmmmmmmmmmmm; .e icursor end; .e xview end; focus -force .e");
    try h.update();
    @import("../textinput.zig").setPreedit(h.app, "WW", 2);
    try h.update();
    const w = h.app.find(".e").?;
    const right: f32 = @floatFromInt(w.geom.x + w.geom.w);
    // The underline of the composition ends inside the entry.
    var under_end: f32 = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == 0 and q.rect[3] == 1 and q.rect[2] > 4) under_end = @max(under_end, q.rect[0] + q.rect[2]);
    }
    try t.expect(under_end > 0);
    try t.expect(under_end <= right);
    @import("../textinput.zig").setPreedit(h.app, "", 0);
}
