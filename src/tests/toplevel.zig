//! Tests of task 04: a second toplevel with its own window, `grab`,
//! `labelframe`, `message`, and `ztk::tooltip`. The expected texts are
//! from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "toplevel: a second window with its own layout, wm state, and events" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set n 0
        \\toplevel .t; wm title .t "Second"
        \\button .t.b -text Go -command {incr n}; pack .t.b -padx 20 -pady 20
        \\update
    );
    try t.expectEqualStrings(".t Toplevel Second 1", try h.eval("list [winfo toplevel .t.b] [winfo class .t] [wm title .t] [winfo ismapped .t.b]"));
    try t.expectEqualStrings("ztk", try h.eval("wm title ."));
    try t.expectEqualStrings("u", try h.eval("toplevel .u; wm title .u"));
    const top = h.app.find(".t").?;
    const win = h.app.winOf(top).?;
    try t.expect(win != h.win);
    // The window takes the requested size of its content.
    try t.expectEqual(top.req.w, win.size.w);
    // A click in the second window goes to the button in it.
    const b = h.app.find(".t.b").?;
    h.head.click(win, @floatFromInt(b.geom.x + 4), @floatFromInt(b.geom.y + 4));
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set n"));
    // The second window draws its own frames.
    try t.expect(h.head.image(win) != null);
    try t.expectEqualStrings("can't modify -class option after widget is created", try h.evalError(".t configure -class Foo"));
    try t.expectEqualStrings("window name \"t\" already exists in parent", try h.evalError("toplevel .t"));
    _ = try h.eval("destroy .t; update");
    try t.expectEqualStrings("0", try h.eval("winfo exists .t"));
    try t.expectEqual(@as(usize, 1), h.app.tops.items.len);
    _ = try h.eval("toplevel .d -class Dialog");
    try t.expectEqualStrings("Dialog", try h.eval("winfo class .d"));
}

test "toplevel: grab sends the pointer to the grab tree" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\frame .g -width 60 -height 40; frame .o -width 60 -height 40; pack .g .o
        \\bind .g <Button-1> {lappend log g}; bind .o <Button-1> {lappend log o}
        \\update
    );
    const o = h.app.find(".o").?;
    h.head.click(h.win, @floatFromInt(o.geom.x + 5), @floatFromInt(o.geom.y + 5));
    try h.update();
    _ = try h.eval("grab .g");
    try t.expectEqualStrings(".g", try h.eval("grab current"));
    try t.expectEqualStrings("local", try h.eval("grab status .g"));
    try t.expectEqualStrings("none", try h.eval("grab status .o"));
    h.head.click(h.win, @floatFromInt(o.geom.x + 5), @floatFromInt(o.geom.y + 5));
    try h.update();
    _ = try h.eval("grab release .g");
    try t.expectEqualStrings("", try h.eval("grab current"));
    try t.expectEqualStrings("o g", try h.eval("set log"));
    const cases = [_][2][]const u8{
        .{ "grab", "wrong # args: should be \"grab ?-global? window\" or \"grab option ?arg ...?\"" },
        .{ "grab bogus .", "bad option \"bogus\": must be current, release, set, or status" },
        .{ "grab set .zz", "bad window path name \".zz\"" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
}

test "toplevel: labelframe keeps its content below the title" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("labelframe .f -text Options; label .f.l -text Inside; pack .f.l; pack .f; update");
    const l = h.app.find(".f.l").?;
    // The title is above the content.
    try t.expect(l.geom.y > 12);
    try t.expectEqualStrings("-labelanchor labelAnchor LabelAnchor nw nw", try h.eval(".f configure -labelanchor"));
    try t.expectEqualStrings("bad labelanchor \"q\": must be e, en, es, n, ne, nw, s, se, sw, w, wn, or ws", try h.evalError(".f configure -labelanchor q"));
    try t.expectEqualStrings("bad option \"bogus\": must be cget or configure", try h.evalError(".f bogus"));
    _ = try h.eval(".f configure -labelanchor sw; update");
    try t.expect(l.geom.y < 12);
    // #787: w and e put the title at the side of the box, so the content
    // moves right of a title at the left, and stays at the top.
    _ = try h.eval(".f configure -labelanchor w; update");
    try t.expect(l.geom.y < 12);
    try t.expect(l.geom.x > 30);
    const at_w = l.geom.x;
    const wide = try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .f"), 10);
    _ = try h.eval(".f configure -labelanchor e; update");
    try t.expect(l.geom.y < 12);
    try t.expect(l.geom.x < at_w - 30);
    try t.expectEqual(wide, try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .f"), 10));
}

test "toplevel: message breaks its text by -width and by -aspect" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\message .m -text "The quick brown fox jumps over the lazy dog and keeps going for a while."
        \\message .n -width 100 -text "A short line, then more words."
        \\pack .m .n; update
    );
    // A wide message: the width is at least 1.5 times the height.
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .m] * 100 >= 150 * [winfo reqheight .m]}"));
    try t.expectEqualStrings("100", try h.eval("winfo reqwidth .n"));
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError("message .q -aspect x"));
    try t.expectEqualStrings("-padx padX Pad -1 -1", try h.eval(".m configure -padx"));
    try t.expectEqualStrings("left", try h.eval(".m cget -justify"));
}

test "toplevel: a message keeps its lines, and makes them again for a new text, aspect, width, or font" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const Size = struct {
        w: i32,
        h: i32,
        fn of(hh: *Harness, script: []const u8) !@This() {
            _ = try hh.eval(script);
            _ = try hh.eval("update");
            return .{
                .w = try std.fmt.parseInt(i32, try hh.eval("winfo reqwidth .m"), 10),
                .h = try std.fmt.parseInt(i32, try hh.eval("winfo reqheight .m"), 10),
            };
        }
    };
    const long = "The quick brown fox jumps over the lazy dog and keeps going for a while, and then for a while more.";
    const first = try Size.of(&h, "message .m -text {" ++ long ++ "}; pack .m");
    // The same text another time: the same size, from the kept lines.
    const again = try Size.of(&h, ".m configure -text {" ++ long ++ "}");
    try t.expectEqual(first, again);
    // A shorter text is smaller.
    const short = try Size.of(&h, ".m configure -text {The quick brown fox jumps over the lazy dog.}");
    try t.expect(short.w < first.w);
    // The long text again, and a wider aspect: wider and lower.
    const back = try Size.of(&h, ".m configure -text {" ++ long ++ "}");
    try t.expectEqual(first, back);
    const flat = try Size.of(&h, ".m configure -aspect 2000");
    try t.expect(flat.w > first.w);
    try t.expect(flat.h < first.h);
    try t.expectEqual(first, try Size.of(&h, ".m configure -aspect 150"));
    // A width in place of the aspect, and the aspect again.
    const narrow = try Size.of(&h, ".m configure -width 60");
    try t.expectEqual(@as(i32, 60), narrow.w);
    try t.expect(narrow.h > first.h);
    try t.expectEqual(first, try Size.of(&h, ".m configure -width 0"));
    // A larger font: larger lines.
    const large = try Size.of(&h, ".m configure -font {Helvetica 30}");
    try t.expect(large.h > first.h);
}

test "toplevel: a tooltip shows after 600 ms and hides on a leave" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text Save; pack .b -padx 30 -pady 30; ztk::tooltip .b {Saves the file}; update");
    try t.expectEqualStrings("Saves the file", try h.eval("ztk::tooltip .b"));
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 4), @floatFromInt(b.geom.y + 4));
    try h.update();
    try t.expect(!h.app.tip.shown);
    h.head.advance(700);
    try h.update();
    try t.expect(h.app.tip.shown);
    h.head.pointerMove(h.win, 1, 1);
    try h.update();
    try t.expect(!h.app.tip.shown);
    _ = try h.eval("ztk::tooltip .b {}");
    try t.expectEqualStrings("", try h.eval("ztk::tooltip .b"));
}

test "toplevel: tk_focusFollowsMouse" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .a; entry .b; pack .a .b; update; tk_focusFollowsMouse");
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 4), @floatFromInt(b.geom.y + 4));
    try h.update();
    try t.expectEqualStrings(".b", try h.eval("focus"));
}

test "toplevel: wm geometry has grid units for a toplevel with a grid" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -setgrid 1 -width 40 -height 10
        \\pack .t -fill both -expand 1
        \\update
        \\set f [.t cget -font]
        \\set cw [font measure $f 0]; set lh [font metrics $f -linespace]
        \\set w0 [winfo width .t]; set h0 [winfo height .t]
        \\proc size {top} { lindex [split [wm geometry $top] +] 0 }
        \\proc grew {} { global w0 h0 cw lh; list [expr {([winfo width .t] - $w0) / $cw}] [expr {([winfo height .t] - $h0) / $lh}] }
        \\toplevel .p; frame .p.f -width 200 -height 100; pack .p.f
        \\wm grid .p 10 5 20 20
        \\update
    );
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "size .", "40x10" },
        .{ "wm geometry . 60x20; update; size .", "60x20" },
        .{ "grew", "20 10" },
        .{ "wm geometry . 50x12+10+10; update; size .", "50x12" },
        .{ "grew", "10 2" },
        .{ "wm geometry . {}; update; size .", "40x10" },
        .{ "grew", "0 0" },
        .{ "wm grid .p", "10 5 20 20" },
        .{ "size .p", "10x5" },
        .{ "wm geometry .p 12x6; update; size .p", "12x6" },
        .{ "list [winfo width .p] [winfo height .p]", "240 120" },
        .{ "wm grid .p {} {} {} {}; update; wm grid .p", "" },
        .{ "size .p", "240x120" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "toplevel: wm manage makes a frame a window, and wm forget a frame again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set n 0
        \\set log {}
        \\frame .f
        \\button .f.b -text Go -command {incr n}
        \\pack .f.b -padx 10 -pady 10
        \\label .l -text Below
        \\pack .f .l
        \\foreach e {Map Unmap} { bind .f <$e> [list lappend log "$e %W"] }
        \\update
        \\set log {}
    );
    // wm manage: the frame leaves pack and gets a window with its children.
    try t.expectEqualStrings("", try h.eval("wm manage .f; update; set x {}"));
    try t.expectEqualStrings(".f wm .l Frame f normal 1", try h.eval("list [winfo toplevel .f.b] [winfo manager .f] [pack slaves .] [winfo class .f] [wm title .f] [wm state .f] [winfo ismapped .f.b]"));
    try t.expectEqualStrings("{Unmap .f} {Map .f} {Map .f.b}", try h.eval("set log"));
    const f = h.app.find(".f").?;
    const win = h.app.winOf(f).?;
    try t.expect(win != h.win);
    try t.expectEqual(f.req.w, win.size.w);
    try t.expectEqual(f.req.h, win.size.h);
    // The children keep their geometry and their bindings in the window.
    const b = h.app.find(".f.b").?;
    try t.expectEqual(@as(i32, 10), b.geom.x);
    h.head.click(win, @floatFromInt(b.geom.x + 4), @floatFromInt(b.geom.y + 4));
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set n"));
    try t.expect(h.head.image(win) != null);
    // The wm commands of a toplevel work, and a second manage has no effect.
    try t.expectEqualStrings("Panel", try h.eval("wm title .f Panel; wm manage .f; wm title .f"));
    try t.expectEqualStrings("can't pack \".f\": it's a top-level window", try h.evalError("pack .f"));
    // wm forget: the frame is a frame again, unmapped until pack places it.
    _ = try h.eval("set log {}; wm forget .f; update");
    try t.expect(h.app.winOf(f) == null);
    try t.expectEqualStrings(". {} 0 .l", try h.eval("list [winfo toplevel .f.b] [winfo manager .f] [winfo ismapped .f] [pack slaves .]"));
    try t.expectEqualStrings("{Unmap .f}", try h.eval("set log"));
    try t.expectEqualStrings("window \".f\" isn't a top-level window", try h.evalError("wm title .f"));
    _ = try h.eval("pack .f -before .l; update");
    try t.expectEqualStrings(".f .l 1 1", try h.eval("list {*}[pack slaves .] [winfo ismapped .f] [winfo ismapped .f.b]"));
    h.head.click(h.win, @floatFromInt(f.geom.x + b.geom.x + 4), @floatFromInt(f.geom.y + b.geom.y + 4));
    try h.update();
    try t.expectEqualStrings("2", try h.eval("set n"));
    try t.expectEqual(@as(usize, 0), h.app.tops.items.len);
}

test "toplevel: wm manage and wm forget of other widgets, a toplevel, and destroy" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; button .f.b; labelframe .lf -text L; ttk::frame .tf; toplevel .t; label .t.l -text x; pack .t.l; update");
    try t.expectEqualStrings("window \".f.b\" is not manageable: must be a frame, labelframe or toplevel", try h.evalError("wm manage .f.b"));
    try t.expectEqualStrings("window \".tf\" is not manageable: must be a frame, labelframe or toplevel", try h.evalError("wm manage .tf"));
    try t.expectEqualStrings("", try h.eval("wm forget .f.b; wm forget .f; wm manage .; wm forget ."));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("wm manage .nope"));
    try t.expectEqualStrings(".lf lf", try h.eval("wm manage .lf; update; list [winfo toplevel .lf] [wm title .lf]"));
    // A toplevel of the command toplevel is a frame after wm forget, and
    // a toplevel again after wm manage.
    _ = try h.eval("wm forget .t; update");
    try t.expectEqualStrings("{} 0 . Toplevel", try h.eval("list [winfo manager .t] [winfo ismapped .t] [winfo toplevel .t.l] [winfo class .t]"));
    try t.expectEqualStrings("pack 1 .", try h.eval("pack .t; update; list [winfo manager .t] [winfo ismapped .t] [winfo toplevel .t.l]"));
    try t.expectEqualStrings("wm 1 t", try h.eval("wm manage .t; update; list [winfo manager .t] [winfo ismapped .t] [wm title .t]"));
    try t.expectEqualStrings(". .lf .t", try h.eval("wm stackorder ."));
    // A managed frame closes its window at destroy.
    _ = try h.eval("destroy .lf .t; update");
    try t.expectEqual(@as(usize, 0), h.app.tops.items.len);
}

test "toplevel: the first text with -setgrid holds the grid of its toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -setgrid 1 -width 40 -height 10
        \\pack .t
        \\set f [.t cget -font]
        \\set g "[font measure $f 0] [font metrics $f -linespace]"
        \\proc grid? {} { string map [list $::g G] [wm grid .] }
    );
    // Each expected value is the output of wish 8.6.14 (TkDiff 5.7 needs
    // this order of calls).
    const cases = [_][2][]const u8{
        .{ "grid?", "40 10 G" },
        // The holder has priority over values of wm grid.
        .{ "wm grid . 30 5 7 15; grid?", "40 10 G" },
        // Empty values hide the grid, and values are still ignored.
        .{ "wm grid . {} {} {} {}; grid?", "" },
        .{ "wm grid . 30 5 7 15; grid?", "" },
        // A second text with -setgrid does not take the grid.
        .{ "text .u -setgrid 1 -width 20 -height 3; pack .u; grid?", "" },
        // A configure of the holder gives the grid back.
        .{ ".t configure -bg red; grid?", "40 10 G" },
        .{ ".t configure -width 50; grid?", "50 10 G" },
        // -setgrid 0 frees the grid, and the other text did not take it.
        .{ ".t configure -setgrid 0; grid?", "" },
        // With no holder, wm grid keeps its values.
        .{ "wm grid . 30 5 7 15; grid?", "30 5 7 15" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "toplevel: the least size is the request of the content, or the size of wm minsize" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 120 -height 80; pack .f; update");
    var m = h.head.minSize(h.win);
    try t.expectEqual(@as(i32, 120), m.w);
    try t.expectEqual(@as(i32, 80), m.h);
    // The request grows, and the least size with it.
    _ = try h.eval(".f configure -width 150; update");
    m = h.head.minSize(h.win);
    try t.expectEqual(@as(i32, 150), m.w);
    // wm minsize chooses the least size, and wm minsize gives it back.
    _ = try h.eval("wm minsize . 40 30; update");
    m = h.head.minSize(h.win);
    try t.expectEqual(@as(i32, 40), m.w);
    try t.expectEqual(@as(i32, 30), m.h);
    _ = try h.eval(".f configure -width 200; update");
    try t.expectEqual(@as(i32, 40), h.head.minSize(h.win).w);
    const got = try h.eval("wm minsize .");
    try t.expectEqualStrings("40 30", got);
}

test "toplevel: with no propagation, the least size is that of Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("pack propagate . 0; frame .f -width 120 -height 80; pack .f; update");
    try t.expectEqual(@as(i32, 1), h.head.minSize(h.win).w);
    try t.expectEqualStrings("1 1", try h.eval("wm minsize ."));
}

test "toplevel: -use embeds a toplevel in a container of the same app" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f1 -container 1 -width 200 -height 50; pack .f1; toplevel .t1 -use [winfo id .f1] -width 150 -height 80; update");
    // The container takes the size of the embedded toplevel, and a move does nothing.
    _ = try h.eval("wm geometry .t1 +40+50; update");
    try t.expectEqualStrings("150x80+0+0", try h.eval("wm geometry .t1"));
    try t.expectEqualStrings("150 80", try h.eval("list [winfo width .f1] [winfo height .f1]"));
    _ = try h.eval("wm geometry .t1 70x300; update");
    try t.expectEqualStrings("70x300+0+0", try h.eval("wm geometry .t1"));
    // The container goes away with the toplevel, as in Tk (unixEmbed-3.7a).
    // Tk on Windows keeps the container (winfo-13.2).
    _ = try h.eval("destroy .t1; update");
    const kept = if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "win32")) "1" else "0";
    try t.expectEqualStrings(kept, try h.eval("winfo exists .f1"));
}

test "toplevel: with the windowing system aqua, a raise goes above an overrideredirect toplevel, and an empty iconphoto is an error (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; toplevel .t; wm overrideredirect .t 1; update; raise .; update");
    try t.expectEqualStrings("0", try h.eval("wm stackorder . isabove .t"));
    try t.expectEqualStrings("", try h.eval("wm iconphoto . -default [image create photo e1]"));
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua; raise .; update");
    try t.expectEqualStrings("1", try h.eval("wm stackorder . isabove .t"));
    try t.expectEqualStrings("failed to create an iconphoto with image \"e2\"", try h.evalError("wm iconphoto . -default [image create photo e2]"));
}

test "toplevel: with aqua, the frame of a window has a title bar and no border for winfo containing (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("toplevel .t -width 300 -height 400; wm geom .t +100+100; toplevel .t2 -width 100 -height 200; wm geom .t2 +200+200; update; raise .t2; update");
    const probe = "set x [winfo rootx .t]; set y [winfo rooty .t]; list [winfo containing [expr {$x + 99}] [expr {$y + 250}]] [winfo containing [expr {$x + 150}] [expr {$y + 90}]] [winfo containing [expr {$x + 200}] [expr {$y + 250}]]";
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("{} {} {}", try h.eval(probe));
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua");
    try t.expectEqualStrings(".t {} .t", try h.eval(probe));
}

test "toplevel: winfo geometry and Configure give the place on the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("toplevel .t; wm geometry .t 60x50+600+10; bind .t <Configure> {lappend log %W %x %y}");
    // A toplevel that was never on the screen has no place yet.
    try t.expectEqualStrings("+0+0", try h.eval("regexp -inline {[+-].*} [winfo geometry .t]"));
    _ = try h.eval("update");
    try t.expectEqualStrings("60x50+600+10 600 10", try h.eval("list [winfo geometry .t] [winfo x .t] [winfo y .t]"));
    try t.expectEqualStrings(".t 600 10", try h.eval("set log"));
    _ = try h.eval("set log {}; wm geometry .t +70+80; update");
    try t.expectEqualStrings("60x50+70+80", try h.eval("winfo geometry .t"));
    try t.expectEqualStrings(".t 70 80", try h.eval("set log"));
    // A widget in it still counts from its parent.
    try t.expectEqualStrings("20x10+5+6", try h.eval("frame .t.f -width 20 -height 10; place .t.f -x 5 -y 6; update; winfo geometry .t.f"));
}

test "grab current gives the grab for a window of each toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "toplevel .t; button .t.b; pack .t.b; update; grab .t; set r [list [grab current .] [grab current .t.b] [grab current]]; grab release .t; set r", ".t .t .t" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "tk_focusNext does not stop in a withdrawn toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "toplevel .t; button .t.b; pack .t.b; wm withdraw .t; update; list [tk_focusNext .t] [tk_focusNext .t.b] [tk_focusPrev .t]", ".t .t.b .t" },
        .{ "toplevel .t; button .t.b; pack .t.b; update; list [tk_focusNext .t] [tk_focusNext .t.b]", ".t.b .t.b" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "toplevel: one of -width and -height gives the size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "toplevel .t -width 20; update; wm geometry .t", "20x1+0+0" },
        .{ "toplevel .t -height 30; update; wm geometry .t", "1x30+0+0" },
        .{ "toplevel .t; update; wm geometry .t", "200x200+0+0" },
        .{ "toplevel .t -width 20; frame .t.f -width 50 -height 50; pack .t.f; pack propagate .t 0; update; wm geometry .t", "20x1+0+0" },
        .{ "toplevel .t; frame .t.f -width 50 -height 50; pack .t.f; pack propagate .t 0; update; wm geometry .t", "200x200+0+0" },
        .{ "toplevel .t; update; .t configure -width 20; update; wm geometry .t", "20x1+0+0" },
        .{ "toplevel .t; wm geometry .t 100x100; update; .t configure -width 20; update; wm geometry .t", "100x100+0+0" },
        .{ "toplevel .t; wm minsize .t 40 40; .t configure -width 20; update; wm geometry .t", "40x40+0+0" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}
