//! Tests of `ztk::inject` on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "inject: a press and a release invoke a button" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; set n 0; button .b -text go -command {incr n}; place .b -x 10 -y 10 -width 80 -height 30; update");
    // The generated events of `event generate` leave the hover flag clear.
    _ = try h.eval("event generate .b <ButtonPress-1> -x 5 -y 5; event generate .b <ButtonRelease-1> -x 5 -y 5");
    try t.expectEqualStrings("0", try h.eval("set n"));
    _ = try h.eval("ztk::inject . motion 20 20; ztk::inject . press 1 20 20; ztk::inject . release 1 20 20");
    try t.expectEqualStrings("1", try h.eval("set n"));
    // A release away from the button does not invoke it.
    _ = try h.eval("ztk::inject . press 1 20 20; ztk::inject . motion 150 80; ztk::inject . release 1 150 80");
    try t.expectEqualStrings("1", try h.eval("set n"));
}

test "inject: keys and text go to the widget with the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; entry .e; place .e -x 10 -y 10 -width 150; focus .e; update");
    _ = try h.eval(".e insert end abc; ztk::inject . key BackSpace");
    try t.expectEqualStrings("ab", try h.eval(".e get"));
    _ = try h.eval(".e delete 0 end; ztk::inject . text {hé there}; ztk::inject . key BackSpace; ztk::inject . key x");
    try t.expectEqualStrings("hé therx", try h.eval(".e get"));
    _ = try h.eval("ztk::inject . key a -state 4");
    try t.expectEqualStrings("hé therx", try h.eval(".e get"));
}

test "inject: the wheel goes to the widget under the point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 50 -height 50; place .f -x 100 -y 10; set d {}; bind .f <MouseWheel> {lappend d %D}; update");
    _ = try h.eval("ztk::inject . wheel 120 30 -120; ztk::inject . wheel 10 30 -120");
    try t.expectEqualStrings("-120", try h.eval("set d"));
}

test "inject: bad arguments" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::inject .nope motion 1 1"));
    try t.expectEqualStrings("bad form \"jump\": must be motion, press, release, wheel, pan, touch, key, text, url, file, dialog, or focus", try h.evalError("ztk::inject . jump"));
    try t.expectEqualStrings("bad keysym \"nosuch\"", try h.evalError("ztk::inject . key nosuch"));
    try t.expectEqualStrings("expected number but got \"a\"", try h.evalError("ztk::inject . motion a 1"));
}

test "inject: a tap of a finger invokes a button, and a drag pans a canvas" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x200; set n 0; button .b -text go -command {incr n}; place .b -x 10 -y 10 -width 80 -height 30; update");
    _ = try h.eval("ztk::inject . touch down 0 20 20; ztk::inject . touch up 0 20 20; update");
    try t.expectEqualStrings("1", try h.eval("set n"));
    // A drag of 60 pixels up on a canvas with more content than its window
    // moves its view down by the same pixels, with no click.
    _ = try h.eval("destroy .b; canvas .c -yscrollincrement 1 -highlightthickness 0 -scrollregion {0 0 200 1000}; place .c -x 0 -y 0 -width 200 -height 200; set p 0; bind .c <ButtonPress-1> {incr p}; update");
    _ = try h.eval("ztk::inject . touch down 0 100 150; ztk::inject . touch move 0 100 120; ztk::inject . touch move 0 100 90; update");
    try t.expectEqualStrings("60.0", try h.eval("expr {[.c canvasy 0]}"));
    _ = try h.eval("ztk::inject . touch cancel 0 100 90; update");
    try t.expectEqualStrings("0", try h.eval("set p"));
    try t.expectEqualStrings("bad touch phase \"swipe\": must be down, move, up, or cancel", try h.evalError("ztk::inject . touch swipe 0 1 1"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::inject toplevel touch down|move|up|cancel id x y\"", try h.evalError("ztk::inject . touch down 0"));
}

test "inject: a URL and a file that the system opens give <<OpenURL>> and <<OpenFile>> (#904)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set got {}; bind . <<OpenURL>> {lappend got url %d}; bind . <<OpenFile>> {lappend got file %d}; update");
    _ = try h.eval("ztk::inject . url {cards://card/42?q=a b}; ztk::inject . file {/tmp/My Cards.cards}");
    try t.expectEqualStrings("url {cards://card/42?q=a b} file {/tmp/My Cards.cards}", try h.eval("set got"));
    // The procs of Tk for macOS run first, with the URL or the path.
    _ = try h.eval("set got {}; proc ::tk::mac::LaunchURL {u} {lappend ::got launch $u}; proc ::tk::mac::OpenDocument {args} {lappend ::got doc {*}$args}");
    _ = try h.eval("ztk::inject . url x:y; ztk::inject . file /a");
    try t.expectEqualStrings("launch x:y url x:y doc /a file /a", try h.eval("set got"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::inject toplevel url URL\"", try h.evalError("ztk::inject . url"));
}

test "inject: a file out of the root folder is copied to /ztk-opened (#904)" {
    const io = std.testing.io;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var root = std.testing.tmpDir(.{});
    defer root.cleanup();
    var other = std.testing.tmpDir(.{});
    defer other.cleanup();
    try other.dir.writeFile(io, .{ .sub_path = "deck.cards", .data = "ace" });
    const root_path = try root.dir.realPathFileAlloc(io, ".", t.allocator);
    defer t.allocator.free(root_path);
    const other_path = try other.dir.realPathFileAlloc(io, "deck.cards", t.allocator);
    defer t.allocator.free(other_path);
    const ztcl = @import("ztcl");
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, root_path);
    _ = try h.eval("set got {}; bind . <<OpenFile>> {lappend got %d}; update");
    const script = try std.fmt.allocPrint(t.allocator, "ztk::inject . file {{{s}}}", .{other_path});
    defer t.allocator.free(script);
    _ = try h.eval(script);
    try t.expectEqualStrings("/ztk-opened/deck.cards", try h.eval("set got"));
    try t.expectEqualStrings("ace", try h.eval("set f [open /ztk-opened/deck.cards]; set d [read $f]; close $f; set d"));
    // A file in the root keeps its path of the script, with no copy.
    _ = try h.eval("set got {}");
    const inside = try std.fmt.allocPrint(t.allocator, "ztk::inject . file {{{s}/ztk-opened/deck.cards}}", .{root_path});
    defer t.allocator.free(inside);
    _ = try h.eval(inside);
    try t.expectEqualStrings("/ztk-opened/deck.cards", try h.eval("set got"));
}

test "inject: the window loses and gains the keyboard, with FocusOut and FocusIn up the tree (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; entry .f.e; pack .f; pack .f.e; focus .f.e; update; set got {}; bind all <FocusIn> {lappend got [list in %W %d]}; bind all <FocusOut> {lappend got [list out %W %d]}");
    _ = try h.eval("ztk::inject . focus out; update");
    try t.expectEqualStrings("{out .f.e NotifyAncestor} {out .f NotifyVirtual} {out . NotifyVirtual}", try h.eval("set got"));
    _ = try h.eval("set got {}; ztk::inject . focus in; update");
    try t.expectEqualStrings("{in . NotifyVirtual} {in .f NotifyVirtual} {in .f.e NotifyAncestor}", try h.eval("set got"));
    try t.expectEqualStrings("bad focus \"up\": must be in or out", try h.evalError("ztk::inject . focus up"));
}
