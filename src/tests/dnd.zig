//! Tests of `tkdnd::drop_target` with the headless backend, which
//! records the types of the window and queues the phases of a drag.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "dnd: a drop of files and of text on a target and on its child" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 200 -height 100
        \\pack .f
        \\label .f.l -text in
        \\place .f.l -x 0 -y 0 -width 50 -height 50
        \\set ::log {}
        \\tkdnd::drop_target register .f DND_Files
        \\bind .f <<DropEnter>> {lappend ::log enter}
        \\bind .f <<DropLeave>> {lappend ::log leave}
        \\bind .f <<Drop:DND_Files>> {lappend ::log files [llength %D]}
        \\bind .f <<Drop>> {lappend ::log drop %D}
    );
    try h.update();
    try t.expect(h.head.drop_types.files and !h.head.drop_types.text);
    // The label is not a target, so its parent .f takes the drop.
    h.head.dragAt(h.win, .enter, 10, 10, "", "");
    h.head.dragAt(h.win, .over, 20, 20, "", "");
    h.head.dragAt(h.win, .drop, 20, 20, "C:/a b/x.txt\x00C:/y.png", "");
    try h.update();
    try t.expectEqualStrings("enter leave files 2 drop {{C:/a b/x.txt} C:/y.png}", try h.eval("set ::log"));
    // .f takes no text, so a drop of text has no target.
    _ = try h.eval("set ::log {}");
    h.head.dragAt(h.win, .enter, 10, 10, "", "");
    h.head.dragAt(h.win, .drop, 10, 10, "", "hello");
    try h.update();
    try t.expectEqualStrings("enter leave", try h.eval("set ::log"));
    _ = try h.eval("tkdnd::drop_target register .f {DND_Files DND_Text}; set ::log {}");
    h.head.dragAt(h.win, .drop, 10, 10, "", "hello there");
    try h.update();
    try t.expectEqualStrings("drop {hello there}", try h.eval("set ::log"));
    _ = try h.eval("tkdnd::drop_target unregister .f");
    try t.expect(!h.head.drop_types.files and !h.head.drop_types.text);
}

test "dnd: the errors of the arguments" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("tkdnd::drop_target register .nope"));
    try t.expectEqualStrings("bad type \"DND_Color\": must be DND_Files, DND_Text, or *", try h.evalError("tkdnd::drop_target register . DND_Color"));
    try t.expectEqualStrings("bad option \"list\": must be register or unregister", try h.evalError("tkdnd::drop_target list ."));
}

test "dnd: a drag checks its options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("a drag needs -files or -text", try h.evalError("ztk::dnd drag ."));
    try t.expectEqualStrings("bad option \"-url\": must be -command, -files, -move, or -text", try h.evalError("ztk::dnd drag . -url x"));
    try t.expectEqualStrings("expected boolean value but got \"x\"", try h.evalError("ztk::dnd drag . -text a -move x"));
}

test "dnd: an in-app drag from one widget to a target of the same window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .src -text drag
        \\label .dst -text here
        \\place .src -x 0 -y 0 -width 50 -height 30
        \\place .dst -x 100 -y 0 -width 50 -height 30
        \\. configure -width 200 -height 100
        \\set ::log {}
        \\tkdnd::drop_target register .dst DND_Text
        \\bind .dst <<DropEnter>> {lappend ::log enter}
        \\bind .dst <<DropLeave>> {lappend ::log leave}
        \\bind .dst <<DropPosition>> {lappend ::log pos %x %y %X}
        \\bind .dst <<Drop:DND_Text>> {lappend ::log text %D}
        \\bind .src <B1-Motion> {ztk::dnd drag .src -text "a b" -move 1 -command {lappend ::log end}}
        \\bind .src <ButtonRelease-1> {lappend ::log release}
        \\update
        \\ztk::inject . motion 10 10
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 20 10 -state 256
        \\ztk::inject . motion 110 12 -state 256
        \\ztk::inject . release 1 110 12
        \\update
    );
    try t.expectEqualStrings("enter pos 10 12 110 leave text {a b} end move release", try h.eval("set ::log"));
    // Escape cancels, and a release off each target gives none.
    _ = try h.eval(
        \\set ::log {}
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 110 12 -state 256
        \\ztk::inject . key Escape
        \\ztk::inject . release 1 110 12
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 30 12 -state 256
        \\ztk::inject . release 1 30 12
        \\update
    );
    try t.expectEqualStrings("enter pos 10 12 110 leave end none release end none release", try h.eval("set ::log"));
}

test "dnd: the files of a drop of the web page are a mount that ztk::dnd read reads" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const dnd = @import("../dnd.zig");
    const Entry = @import("ztcl").zipwrite.Entry;
    const paths = try dnd.mountFiles(h.app, &[_]Entry{
        .{ .name = "notes.txt", .data = "line one\nline two\n" },
        .{ .name = "a/../notes.txt", .data = "x" },
        .{ .name = "..", .data = "" },
    });
    defer h.app.gpa.free(paths);
    try t.expectEqualStrings("//zipfs:/drop/1/notes.txt\x00//zipfs:/drop/1/a_.._notes.txt\x00//zipfs:/drop/1/file", paths);
    try t.expectEqualStrings("line one\nline two\n", try h.eval("ztk::dnd read //zipfs:/drop/1/notes.txt"));
    try t.expectEqualStrings("read \"//zipfs:/drop/1/nope\": no such file or directory", try h.evalError("ztk::dnd read //zipfs:/drop/1/nope"));
    // The files of the oldest drop go when a drop past the kept count comes.
    var k: usize = 0;
    while (k < dnd.kept_drops) : (k += 1) {
        const p = try dnd.mountFiles(h.app, &[_]Entry{.{ .name = "b.txt", .data = "b" }});
        h.app.gpa.free(p);
    }
    try t.expectEqualStrings("1 b", try h.eval("list [catch {ztk::dnd read //zipfs:/drop/1/notes.txt}] [ztk::dnd read //zipfs:/drop/5/b.txt]"));
    const big = try h.app.gpa.alloc(u8, dnd.max_file_bytes + 1);
    defer h.app.gpa.free(big);
    try t.expectError(error.TooLarge, dnd.mountFiles(h.app, &[_]Entry{.{ .name = "big", .data = big }}));
}

test "dnd: a finger on a drag source starts an in-app drag, and the list does not scroll" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x200
        \\listbox .lb
        \\for {set i 0} {$i < 100} {incr i} {.lb insert end row$i}
        \\label .dst -text here
        \\place .lb -x 0 -y 0 -width 150 -height 200
        \\place .dst -x 200 -y 0 -width 100 -height 200
        \\set ::log {}
        \\tkdnd::drop_target register .dst DND_Text
        \\bind .dst <<Drop:DND_Text>> {lappend ::log %D}
        \\bind .lb <B1-Motion> {ztk::dnd drag .lb -text [.lb get 0] -command {lappend ::log}}
        \\update
    );
    h.head.touch(h.win, 1, .began, 50, 100);
    var i: u32 = 1;
    while (i <= 10) : (i += 1) {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, 50 + 20 * @as(f32, @floatFromInt(i)), 100 - 5 * @as(f32, @floatFromInt(i)));
    }
    h.head.touch(h.win, 1, .ended, 250, 50);
    try h.update();
    try t.expectEqualStrings("row0 copy", try h.eval("set ::log"));
    try t.expectEqualStrings("0.0", try h.eval("lindex [.lb yview] 0"));
}
