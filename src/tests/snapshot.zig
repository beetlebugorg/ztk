//! Tests of `ztk::snapshot` and `ztk::tree` on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The width and the height in the IHDR chunk of a PNG file.
fn pngSize(b64: []const u8) ![2]u32 {
    var buf: [65536]u8 = undefined;
    const dec = std.base64.standard.Decoder;
    const n = try dec.calcSizeForSlice(b64);
    try dec.decode(buf[0..n], b64);
    try t.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", buf[0..8]);
    return .{ std.mem.readInt(u32, buf[16..20], .big), std.mem.readInt(u32, buf[20..24], .big) };
}

test "snapshot: a PNG of a widget and of the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40 -background red; place .f -x 10 -y 20; update");
    const sz = try pngSize(try h.eval("ztk::snapshot .f"));
    try t.expectEqual(@as(u32, 60), sz[0]);
    try t.expectEqual(@as(u32, 40), sz[1]);
    // The pixels of the frame are red.
    try t.expectEqualStrings("255 0 0", try h.eval("image create photo shot -data [ztk::snapshot .f]; shot get 30 20"));
    const all = try pngSize(try h.eval("ztk::snapshot ."));
    try t.expectEqual(@as(u32, 200), all[0]);
    try t.expectEqual(@as(u32, 100), all[1]);
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::snapshot .nope"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::snapshot pathName ?-format png|webp|pdf?\"", try h.evalError("ztk::snapshot"));
    // -format webp: a lossless WebP with the same pixels as the PNG.
    try t.expectEqualStrings("255 0 0 1", try h.eval(
        \\set w [binary decode base64 [ztk::snapshot .f -format webp]]
        \\image create photo wshot -data [ztk::snapshot .f -format webp]
        \\image create photo pshot -data [ztk::snapshot .f]
        \\set same 1
        \\for {set y 0} {$y < 40} {incr y} {
        \\    for {set x 0} {$x < 60} {incr x} {
        \\        if {[wshot get $x $y] ne [pshot get $x $y]} {set same 0}
        \\    }
        \\}
        \\list {*}[wshot get 30 20] [expr {$same && [string range $w 8 11] eq "WEBP"}]
    ));
    try t.expectEqualStrings("bad format \"gif\": must be png, webp, or pdf", try h.evalError("ztk::snapshot .f -format gif"));
    try t.expectEqualStrings("bad option \"-x\": must be -format", try h.evalError("ztk::snapshot .f -x png"));
}

/// A frame of 200 by 120 at 10 20 with a label, and `check SCALE`, which
/// opens the PDF of PATH and gives its count of pages, its boxes, 1 when
/// its page drawn at SCALE pixels for each point has the pixels of the
/// PNG, and the size of the PNG.
const pdf_script =
    \\package require ztcl::pdf
    \\wm geometry . 300x200
    \\frame .f -width 200 -height 120 -background red
    \\pack propagate .f 0
    \\label .f.l -text "PDF page" -background yellow; pack .f.l -pady 30
    \\place .f -x 10 -y 20
    \\proc check {path scale} {
    \\    set bytes [binary decode base64 [ztk::snapshot $path -format pdf]]
    \\    if {[string range $bytes 0 4] ne "%PDF-"} {return "no PDF"}
    \\    set d [ztcl::pdf open $bytes]
    \\    catch {ztk::draw delete pg}
    \\    catch {image delete want}
    \\    catch {image delete got}
    \\    ztk::draw create pg
    \\    ztk::draw pdfpage pg $d 1 -scale $scale
    \\    image create photo want -data [ztk::snapshot $path]
    \\    set w [image width want]; set h [image height want]
    \\    image create photo got
    \\    ztk::draw render pg got $w $h
    \\    set out [list [ztcl::pdf pages $d] [ztcl::pdf get $d {Root Pages Kids 0 MediaBox} -plain 1] [expr {[got data] eq [want data]}] $w $h]
    \\    ztcl::pdf delete $d
    \\    return $out
    \\}
    \\update
;

test "snapshot: -format pdf gives one page with the pixels of the PNG (ztk#181)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(pdf_script);
    // 200 by 120 logical pixels are 150 by 90 points.
    try t.expectEqualStrings("1 {0 0 150 90} 1 200 120", try h.eval("check .f [expr {4 / 3.0}]"));
    // At the scale 2 the page keeps its size and has four times the pixels.
    h.head.setScale(h.win, 2);
    _ = try h.eval("update");
    try t.expectEqualStrings("1 {0 0 150 90} 1 400 240", try h.eval("check .f [expr {8 / 3.0}]"));
}

test "snapshot: -format pdf of a native screen has the picture of the backend (ztk#181)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(pdf_script);
    // A backend whose native screen is a PNG of 4 by 2 pixels.
    const Native = struct {
        var text: []const u8 = "";
        fn run(_: *anyopaque, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
            if (args.len == 1 and std.mem.eql(u8, args[0], "snapshot")) out.appendSlice(gpa, text) catch return false;
            return true;
        }
    };
    Native.text = try t.allocator.dupe(u8, try h.eval(
        \\image create photo native -width 4 -height 2
        \\native put {{#ff0000 #ff0000 #00ff00 #00ff00} {#0000ff #0000ff #ffffff #ffffff}}
        \\binary encode base64 [native data -format png]
    ));
    defer t.allocator.free(Native.text);
    const old = h.app.platform.vtable;
    defer h.app.platform.vtable = old;
    var table = old.*;
    table.native = Native.run;
    h.app.platform.vtable = &table;
    try t.expectEqualStrings("1 {0 0 3 1.5} 1 4 2", try h.eval("check . [expr {4 / 3.0}]"));
}

test "snapshot: the image shows the widgets after the last pass of the flush" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40 -background red; place .f -x 10 -y 20; update");
    // Each step changes the color and adds the next step, so the work
    // lasts longer than the passes of one flush, as a `fileevent` of gitk does.
    _ = try h.eval(
        \\set ::n 0
        \\proc step {} {
        \\    incr ::n
        \\    .f configure -background [expr {$::n % 2 ? "blue" : "red"}]
        \\    if {$::n < 40} {after 0 step}
        \\}
        \\after 0 step
        \\image create photo shot -data [ztk::snapshot .f]
        \\set ::got [shot get 30 20]
        \\set ::want [expr {[.f cget -background] eq {blue} ? {0 0 255} : {255 0 0}}]
    );
    try t.expectEqualStrings(try h.eval("set ::want"), try h.eval("set ::got"));
    // The steps did not end in the flush, so the test checks a state in the middle.
    try t.expect(!std.mem.eql(u8, try h.eval("set ::n"), "40"));
}

test "snapshot: the picture of a window has the app of a child embedded with safe::loadTk -use (ztk#2448)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100; frame .f -container 1 -width 80 -height 50 -background blue; place .f -x 100 -y 20
        \\update; interp create -safe c; safe::loadTk c -use [winfo id .f]
        \\c eval {. configure -background red; frame .g -width 20 -height 10 -background green; place .g -x 0 -y 0}; update
    );
    _ = try h.eval("image create photo shot -data [ztk::snapshot .]");
    // The child fills the container: red in its middle, its own frame
    // green at its corner, and the parent its own color outside.
    try t.expectEqualStrings("255 0 0", try h.eval("shot get 140 45"));
    try t.expectEqualStrings("0 128 0", try h.eval("shot get 105 25"));
    try t.expectEqualStrings("1", try h.eval("expr {[shot get 50 50] ni {{255 0 0} {0 128 0}}}"));
    // A picture of the container alone has the child too.
    try t.expectEqualStrings("255 0 0", try h.eval("image create photo f2 -data [ztk::snapshot .f]; f2 get 40 25"));
}

test "tree: the widgets with their geometry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40; place .f -x 10 -y 20; label .f.l -text hi; place .f.l -x 5 -y 6 -width 30 -height 10; update");
    try t.expectEqualStrings("{.f Frame 10 20 60 40 1} {.f.l Label 15 26 30 10 1}", try h.eval("ztk::tree .f"));
    try t.expectEqualStrings(". Ztk 0 0 200 100 1", try h.eval("lindex [ztk::tree] 0"));
}

test "tree: a sealed widget is not listed" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .s; frame .f; update");
    h.app.lookup(".s").?.sealed = true;
    try t.expectEqualStrings(".f", try h.eval("lrange [lmap e [ztk::tree] {lindex $e 0}] 1 end"));
}

// The reliefs of Tk (ztk#821): in each theme, a frame and a label give six
// different pictures for the six reliefs, and `raised` has a top edge
// lighter than its bottom edge, both from the background as in Tk. In the
// classic theme a button does too, and its `solid` line is black.
test "snapshot: the six reliefs differ, with the shades of the background" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc ::shots {theme w} {
        \\    ztk::style theme $theme
        \\    set seen {}
        \\    foreach r {flat raised sunken groove ridge solid} {
        \\        destroy .x
        \\        if {$w eq "frame"} { frame .x -width 40 -height 20 -relief $r -borderwidth 4 -background #808080 } else { $w .x -text Save -relief $r -borderwidth 4 -background #808080 }
        \\        place .x -x 10 -y 10
        \\        update
        \\        set png [ztk::snapshot .x]
        \\        dict set seen $png $r
        \\        if {$r in {raised solid}} {
        \\            catch {image delete shot}
        \\            image create photo shot -data $png
        \\            set ::edge($r) [list [shot get 20 1] [shot get 20 [expr {[image height shot] - 2}]]]
        \\        }
        \\    }
        \\    return [dict size $seen]
        \\}
        \\wm geometry . 300x100
    );
    for ([_][]const u8{ "modern", "classic" }) |theme| {
        for ([_][]const u8{ "frame", "label" }) |w| {
            var buf: [64]u8 = undefined;
            try t.expectEqualStrings("6", try h.eval(try std.fmt.bufPrint(&buf, "shots {s} {s}", .{ theme, w })));
            // The light shade of #808080 is #bfbfbf, and the dark one #4c4c4c, as TkpGetShadows gives them.
            try t.expectEqualStrings("{191 191 191} {76 76 76}", try h.eval("set ::edge(raised)"));
        }
    }
    try t.expectEqualStrings("6", try h.eval("shots classic button"));
    try t.expectEqualStrings("{0 0 0} {0 0 0}", try h.eval("set ::edge(solid)"));
}

test "screenshot: ztcl::screen capture -command gives the picture of the app, as on iOS" {
    const ztcl = @import("ztcl");
    const snapshot = @import("../snapshot.zig");
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.screen) | @backingInt(ztcl.interp.Capability.event));
    // The table of the iOS host, with the screenshot of the app.
    snapshot.host_interp = &h.it;
    defer snapshot.host_interp = null;
    h.it.hosts.device = .{ .screenshot = snapshot.screenshot };
    // The job of the picture waits in the event loop, which needs a
    // clock, as the runner gives.
    const clock = struct {
        fn now(_: ?*anyopaque) i64 {
            return 0;
        }
        fn sleep(_: ?*anyopaque, _: i64) void {}
    };
    h.it.hosts.event = .{ .now = clock.now, .sleep = clock.sleep };
    _ = try h.eval("wm geometry . 200x100; . configure -background red; update");
    // The whole window, in a dict with result.
    try t.expectEqualStrings("200 100", try h.eval(
        \\ztcl::screen capture -data -command {set ::got}
        \\update
        \\binary scan [dict get $::got result] @16IuIu w h
        \\list $w $h
    ));
    try t.expectEqualStrings("255 0 0", try h.eval("image create photo shot2 -data [binary encode base64 [dict get $::got result]]; shot2 get 10 10"));
    // -region crops it.
    try t.expectEqualStrings("4 3", try h.eval(
        \\ztcl::screen capture -data -region {5 5 4 3} -command {set ::got}
        \\update
        \\binary scan [dict get $::got result] @16IuIu w h
        \\list $w $h
    ));
    // iOS has no picture of a display, of a window, or of a picker.
    for ([_][]const u8{ "-display 1", "-window 5", "-interactive" }) |opt| {
        const script = try std.fmt.allocPrint(h.it.alloc(), "ztcl::screen capture {s} -command {{set ::got}}; update; dict get $::got code", .{opt});
        try t.expectEqualStrings("ZTCL SCREEN UNSUPPORTED", try h.eval(script));
    }
    // The host takes its time on iOS, so the command needs -command.
    try t.expectEqualStrings("ZTCL SCREEN UNSUPPORTED", try h.eval("catch {ztcl::screen capture -data} m o; dict get $o -errorcode"));
}
