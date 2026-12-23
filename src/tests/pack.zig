//! Tests of `pack` and `place`: the options, `info`, `forget`,
//! `propagate`, the messages, and the geometry. The expected texts and
//! numbers are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("ztk::style add {Frame { border-width: 0; padding: 0 }}");
}

fn geo(h: *Harness, path: []const u8) ![]const u8 {
    var buf: [256]u8 = undefined;
    return h.eval(try std.fmt.bufPrint(&buf, "list [winfo x {s}] [winfo y {s}] [winfo width {s}] [winfo height {s}]", .{ path, path, path, path }));
}

test "pack: info, slaves, forget, and propagate" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 50 -height 30; frame .b -width 40 -height 20; pack .a -side left -padx {2 5} -fill y -expand 1; pack .b -ipadx 3");
    try t.expectEqualStrings("-in . -anchor center -expand 1 -fill y -ipadx 0 -ipady 0 -padx {2 5} -pady 0 -side left", try h.eval("pack info .a"));
    try t.expectEqualStrings("-in . -anchor center -expand 0 -fill none -ipadx 3 -ipady 0 -padx 0 -pady 0 -side top", try h.eval("pack info .b"));
    try t.expectEqualStrings(".a .b", try h.eval("pack slaves ."));
    try t.expectEqualStrings(".a .b", try h.eval("pack content ."));
    try t.expectEqualStrings("pack", try h.eval("winfo manager .a"));
    try t.expectEqualStrings("1", try h.eval("pack propagate ."));
    _ = try h.eval("frame .c -width 5 -height 5; pack .c -before .a");
    try t.expectEqualStrings(".c .a .b", try h.eval("pack slaves ."));
    _ = try h.eval("pack forget .c");
    try t.expectEqualStrings(".a .b", try h.eval("pack slaves ."));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .c"));
    _ = try h.eval("frame .d -width 5 -height 5; pack .d -after .a");
    try t.expectEqualStrings(".a .d .b", try h.eval("pack slaves ."));
}

test "pack: a window packed again after forget starts from the defaults" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 20 -height 40; pack .a -side left -padx 7 -ipadx 3 -expand 1; pack forget .a; pack .a");
    try t.expectEqualStrings("-in . -anchor center -expand 0 -fill none -ipadx 0 -ipady 0 -padx 0 -pady 0 -side top", try h.eval("pack info .a"));
    _ = try h.eval("pack configure .a -padx 4; pack configure .a -side right");
    try t.expectEqualStrings("-in . -anchor center -expand 0 -fill none -ipadx 0 -ipady 0 -padx 4 -pady 0 -side right", try h.eval("pack info .a"));
}

test "pack: the messages of wish" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a; frame .g; frame .h; pack .h; frame .h.g; grid .h.g");
    const cases = [_][2][]const u8{
        .{ "pack foo", "wrong # args: should be \"pack option arg ?arg ...?\"" },
        .{ "pack .a -side bogus", "bad side \"bogus\": must be top, bottom, left, or right" },
        .{ "pack .a -fill q", "bad fill style \"q\": must be none, x, y, or both" },
        .{ "pack .a -anchor q", "bad anchor \"q\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ "pack .a -expand q", "expected boolean value but got \"q\"" },
        .{ "pack .a -padx -1", "bad pad value \"-1\": must be positive screen distance" },
        .{ "pack .a -ipadx -2", "bad ipadx value \"-2\": must be positive screen distance" },
        .{ "pack .a -after .zz", "bad window path name \".zz\"" },
        .{ "pack .a -foo 1", "bad option \"-foo\": must be -after, -anchor, -before, -expand, -fill, -in, -ipadx, -ipady, -padx, -pady, or -side" },
        .{ "pack configure x", "bad argument \"x\": must be name of window" },
        .{ "pack .a ? 22", "bad option \"?\": must be -after, -anchor, -before, -expand, -fill, -in, -ipadx, -ipady, -padx, -pady, or -side" },
        .{ "pack .a -side", "extra option \"-side\" (option with no value?)" },
        .{ "pack info .g", "window \".g\" isn't packed" },
        .{ "pack bogus .a", "bad option \"bogus\": must be configure, content, forget, info, propagate, or slaves" },
        .{ "pack .a -in .a", "can't pack .a inside itself" },
        .{ "pack .", "can't pack \".\": it's a top-level window" },
        .{ "pack .a -pady {1 2 3}", "wrong number of parts to pad specification" },
        .{ "pack .a -before .a", "window \".a\" isn't packed" },
        .{ "grid .g", "cannot use geometry manager grid inside . which already has slaves managed by pack" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    // A container that grid leaves empty can change to pack.
    _ = try h.eval("pack .h.g");
    try t.expectEqualStrings("pack", try h.eval("winfo manager .h.g"));
    try t.expectEqualStrings("cannot use geometry manager grid inside .h which already has slaves managed by pack", try h.evalError("grid .a -in .h"));
}

test "pack: pack and grid share a container that one of them does not propagate" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .s; label .s.p -text P; label .s.g -text G; grid propagate .s 0; pack .s.p; grid .s.g");
    try t.expectEqualStrings(".s.p", try h.eval("pack content .s"));
    try t.expectEqualStrings(".s.g", try h.eval("grid content .s"));
    // Turning the propagation on with content in both is an error.
    try t.expectEqualStrings("cannot use geometry manager grid inside .s which already has slaves managed by pack", try h.evalError("grid propagate .s 1"));
    _ = try h.eval("destroy .s.p .s.g; destroy .s");
}

test "pack: the geometry of fixed layouts" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // Layout 0 of `tools/oracle-pack.tcl 1 1 v`, with the numbers of wish.
    _ = try h.eval(
        \\frame .c -width 100 -height 80; pack propagate .c 0
        \\frame .c.a -width 20 -height 10; pack .c.a -side left -fill y -padx 3
        \\frame .c.b -width 30 -height 15; pack .c.b -side top -expand 1 -anchor ne
        \\frame .c.d -width 10 -height 10; pack .c.d -side bottom -fill x -pady {2 4}
        \\place .c -x 0 -y 0
        \\update
    );
    try t.expectEqualStrings("3 0 20 80", try geo(&h, ".c.a"));
    try t.expectEqualStrings("70 0 30 15", try geo(&h, ".c.b"));
    try t.expectEqualStrings("26 66 74 10", try geo(&h, ".c.d"));
    // With propagation the container gets the size that the list needs.
    _ = try h.eval("pack propagate .c 1; update");
    try t.expectEqualStrings("56 31", try h.eval("list [winfo reqwidth .c] [winfo reqheight .c]"));
}

test "place: info, configure, forget, and the messages" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 50 -height 30; frame .g");
    _ = try h.eval("place .a -x 39 -y 5 -relwidth 0.5");
    try t.expectEqualStrings("-in . -x 39 -relx 0 -y 5 -rely 0 -width {} -relwidth 0.5 -height {} -relheight {} -anchor nw -bordermode inside", try h.eval("place info .a"));
    try t.expectEqualStrings("place", try h.eval("winfo manager .a"));
    try t.expectEqualStrings(".a", try h.eval("place slaves ."));
    try t.expectEqualStrings("-x {} {} 0 39", try h.eval("place configure .a -x"));
    try t.expectEqualStrings("", try h.eval("place info .g"));
    const cases = [_][2][]const u8{
        .{ "place .a -x", "value for \"-x\" missing" },
        .{ "place .a -foo 1", "unknown option \"-foo\"" },
        .{ "place .a -relx q", "expected floating-point number but got \"q\"" },
        .{ "place .a -anchor q", "bad anchor \"q\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ "place .a -bordermode q", "bad bordermode \"q\": must be inside, outside, or ignore" },
        .{ "place bogus", "wrong # args: should be \"place option|pathName args\"" },
        .{ "place bogus .a", "bad option \"bogus\": must be configure, content, forget, info, or slaves" },
        .{ "place {} .a", "ambiguous option \"\": must be configure, content, forget, info, or slaves" },
        .{ "place .a -in .zz", "bad window path name \".zz\"" },
        .{ "place .a -in .a", "can't place .a relative to itself" },
        .{ "place .a -width q", "bad screen distance \"q\"" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    _ = try h.eval("place forget .a");
    try t.expectEqualStrings("", try h.eval("place slaves ."));
    try t.expectEqualStrings("", try h.eval("winfo manager .a"));
}

test "place: the geometry" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // Cases like layouts 3 and 154 of `tools/oracle-place.tcl`, with the numbers of wish.
    _ = try h.eval(
        \\frame .c -width 34 -height 82; place .c -x 0 -y 0
        \\frame .c.f -width 9 -height 12
        \\place .c.f -x -5 -y -20 -relx 0.13 -relwidth 0.26 -anchor nw
        \\update
    );
    const r = try geo(&h, ".c.f");
    try t.expectEqualStrings("-1 -20 9 12", r);
    _ = try h.eval("place .c.f -x 0 -y 0 -relx 0.5 -rely 0.5 -anchor center -width 0 -relwidth {}; update");
    try t.expectEqualStrings("17 35 1 12", try geo(&h, ".c.f"));
    // A placed widget moves with its container.
    _ = try h.eval("frame .c.in -width 10 -height 10; place .c.in -x 4 -y 6; frame .c.p -width 2 -height 2; place .c.p -in .c.in -x 1 -y 1; update");
    try t.expectEqualStrings("5 7 2 2", try geo(&h, ".c.p"));
    _ = try h.eval("destroy .c.in; update");
    try t.expectEqualStrings("place", try h.eval("winfo manager .c.p"));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .c.p"));
}

test "pack and place: the window of . gets the size of the content" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 120 -height 40; frame .b -width 60 -height 30; pack .a .b; update");
    try t.expectEqualStrings("120 70", try h.eval("list [winfo width .] [winfo height .]"));
    _ = try h.eval("pack .b -side left -after .a; update");
    try t.expectEqualStrings("120 70", try h.eval("list [winfo width .] [winfo height .]"));
}

test "pack: a container with propagation off keeps its last requested size, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc req {w} { return [winfo reqwidth $w]x[winfo reqheight $w] }
        \\frame .f; pack .f
        \\frame .f.a -width 120 -height 80; grid .f.a
        \\update
    );
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "req .f", "120x80" },
        .{ "grid propagate .f 0; update; list [req .f] [winfo width .f]x[winfo height .f]", "120x80 120x80" },
        .{ ".f.a configure -width 300; update; req .f", "120x80" },
        // A size of the frame is a request.
        .{ ".f configure -width 50; update; req .f", "50x1" },
        .{ ".f configure -width 0; update; req .f", "50x1" },
        .{ "grid propagate .f 1; update; req .f", "300x80" },
        // With no layout before the propagation goes off, the frame has no request.
        .{ "frame .g; pack .g; frame .g.a -width 120 -height 80; pack .g.a; pack propagate .g 0; update; req .g", "1x1" },
        .{ "frame .h; pack .h; frame .h.a -width 120 -height 80; pack .h.a; update; pack propagate .h 0; update; req .h", "120x80" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "pack: a pack in a Configure binding of the toplevel works in the same frame" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // A game packs its side panel beside or under its canvas by the shape
    // of the window, in a binding of <Configure> of `.`. The change of the
    // binding came only with the frame after the next change, so after a
    // turn of a phone the layout was one turn behind.
    _ = try h.eval(
        \\frame .c -width 200 -height 150
        \\frame .side -width 100 -height 100
        \\proc layout {} {
        \\    set tall [expr {[winfo height .] > [winfo width .] * 1.15}]
        \\    if {[info exists ::tall] && $::tall == $tall} return
        \\    set ::tall $tall
        \\    if {$tall} {
        \\        pack .c -side top; pack .side -side top -fill both -expand 1
        \\    } else {
        \\        pack .c -side left; pack .side -side left -fill both -expand 1
        \\    }
        \\}
        \\wm geometry . 400x800
        \\update
        \\layout
        \\bind . <Configure> {+if {"%W" eq "."} layout}
        \\update
    );
    try t.expectEqualStrings("0 150", try h.eval("list [winfo x .side] [winfo y .side]"));
    _ = try h.eval("wm geometry . 800x400; update");
    try t.expectEqualStrings("0 200 0", try h.eval("list $::tall [winfo x .side] [winfo y .side]"));
    _ = try h.eval("wm geometry . 400x800; update");
    try t.expectEqualStrings("1 0 150", try h.eval("list $::tall [winfo x .side] [winfo y .side]"));
}

test "pack: the old syntax of Tk 3" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .p -width 100 -height 100; pack .p; foreach n {a b c d} {frame .p.$n -width 10 -height 20}; pack propagate .p 0");
    // The answers of wish 8.6.16, from oldpack.test and probes.
    const cases = [_][2][]const u8{
        .{ "pack append .p .p.a {t padx 20}; pack info .p.a", "-in .p -anchor center -expand 0 -fill none -ipadx 0 -ipady 0 -padx 10 -pady 0 -side top" },
        .{ "pack append .p .p.a {left pady 3 expand fill}; pack info .p.a", "-in .p -anchor center -expand 1 -fill both -ipadx 0 -ipady 0 -padx 0 -pady {1 2} -side left" },
        .{ "pack append .p .p.a {fillx filly fr ne}; pack info .p.a", "-in .p -anchor ne -expand 0 -fill both -ipadx 0 -ipady 0 -padx 0 -pady 0 -side top" },
        .{ "pack append .p .p.b top .p.c top; pack before .p.b .p.d bottom; pack slaves .p", ".p.a .p.d .p.b .p.c" },
        .{ "pack after .p.a .p.c top .p.b top; pack slaves .p", ".p.a .p.c .p.b .p.d" },
        .{ "pack unpack .p.c; pack slaves .p", ".p.a .p.b .p.d" },
        .{ "pack b .p.a .p.c right; pack slaves .p", ".p.c .p.a .p.b .p.d" },
        .{ "pack after .p.a .p.a {left expand}; list [pack slaves .p] [lindex [pack info .p.a] 5]", "{.p.c .p.a .p.b .p.d} 1" },
        .{ "pack configure .p.a -side top; pack info .p.a", "-in .p -anchor center -expand 1 -fill none -ipadx 0 -ipady 0 -padx 0 -pady 0 -side top" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
    const errors = [_][2][]const u8{
        .{ "pack append .p .p.a", "wrong # args: window \".p.a\" should be followed by options" },
        .{ "pack append .p .p.a {fil}", "bad option \"fil\": should be top, bottom, left, right, expand, fill, fillx, filly, padx, pady, or frame" },
        .{ "pack append .p .p.a {padx}", "wrong # args: \"padx\" option must be followed by screen distance" },
        .{ "pack append .p .p.a {padx -1}", "bad pad value \"-1\": must be positive screen distance" },
        .{ "pack append .p .p.a {frame}", "wrong # args: \"frame\" option must be followed by anchor point" },
        .{ "pack append .p .p.a {frame zz}", "bad anchor \"zz\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ "pack append .p . top", "can't pack . inside .p" },
        .{ "pack append .x .p.a top", "bad window path name \".x\"" },
        .{ "pack unpack", "wrong # args: should be \"pack option arg ?arg ...?\"" },
        .{ "pack unpack .p.a extra", "wrong # args: should be \"pack unpack window\"" },
        .{ "pack a .p .p.a top", "bad option \"a\": must be configure, content, forget, info, propagate, or slaves" },
        .{ "pack forget .p.d; pack before .p.d .p.a top", "window \".p.d\" isn't packed" },
    };
    for (errors) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    // A bad word leaves a packed window in its place, with the defaults
    // and the words before the error.
    _ = try h.evalError("pack append .p .p.b {right padx 6 bogus}");
    try t.expectEqualStrings("-in .p -anchor center -expand 0 -fill none -ipadx 0 -ipady 0 -padx 3 -pady 0 -side right", try h.eval("pack info .p.b"));
    // The padding of the old syntax makes the parcel larger, and the
    // window sits at its anchor in the whole parcel (oldpack-3.2).
    _ = try h.eval("foreach w [pack slaves .p] {pack forget $w}; pack append .p .p.a {bottom padx 20 pady 30 fr n}; update");
    try t.expectEqualStrings("45 50 10 20", try geo(&h, ".p.a"));
    _ = try h.eval("pack configure .p.a -side bottom -padx 10 -pady 15 -anchor n; update");
    try t.expectEqualStrings("45 65 10 20", try geo(&h, ".p.a"));
}

test "pack and grid: a width that shrinks right after a change waits 1 s (ztk#1938)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\pack [frame .p] [frame .g] -side top
        \\pack [label .p.a -text 9] [label .p.b -text x] -in .p -side left
        \\grid [label .g.a -text 9] [label .g.b -text x]
        \\proc spots {} {
        \\    list [winfo reqwidth .p.a] [winfo x .p.b] [winfo reqwidth .g.a] [winfo x .g.b]
        \\}
    );
    try h.update();
    const start = try std.fmt.allocPrint(t.allocator, "{s}", .{try h.eval("spots")});
    defer t.allocator.free(start);
    // A first change, a growth, moves the next widget at once.
    _ = try h.eval(".p.a configure -text 10; .g.a configure -text 10");
    try h.update();
    const grown = try std.fmt.allocPrint(t.allocator, "{s}", .{try h.eval("spots")});
    defer t.allocator.free(grown);
    try t.expect(!std.mem.eql(u8, start, grown));
    // Back to 9 within 1 s: the request is exact, as in Tk, and the next
    // widget stays where it is.
    h.head.advance(100);
    _ = try h.eval(".p.a configure -text 9; .g.a configure -text 9");
    try h.update();
    const held = try h.eval("spots");
    var it = std.mem.tokenizeScalar(u8, held, ' ');
    var gt = std.mem.tokenizeScalar(u8, grown, ' ');
    var st = std.mem.tokenizeScalar(u8, start, ' ');
    for (0..4) |k| {
        const v = it.next().?;
        const g = gt.next().?;
        const s = st.next().?;
        try t.expectEqualStrings(if (k % 2 == 0) s else g, v);
    }
    // 1 s after the last change, the width shrinks.
    h.head.advance(1000);
    try h.update();
    try h.update();
    try t.expectEqualStrings(start, try h.eval("spots"));
    // With width-hold: none, the width shrinks at once.
    _ = try h.eval("ztk::style add {Label { width-hold: none }}; .p.a configure -text 10; update");
    h.head.advance(100);
    _ = try h.eval(".p.a configure -text 9");
    try h.update();
    try t.expectEqualStrings("1", try h.eval("expr {[winfo x .p.b] == [winfo reqwidth .p.a]}"));
}

test "pack: a packed window keeps its place unless -in or another reference moves it" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 5 -height 5; frame .b -width 5 -height 5; frame .c -width 5 -height 5; pack .a .b .c");
    _ = try h.eval("pack .a -padx 0");
    try t.expectEqualStrings(".a .b .c", try h.eval("pack slaves ."));
    _ = try h.eval("pack .a -after .a");
    try t.expectEqualStrings(".a .b .c", try h.eval("pack slaves ."));
    _ = try h.eval("pack .b -after .c");
    try t.expectEqualStrings(".a .c .b", try h.eval("pack slaves ."));
}

test "pack: pack a b -after x moves a packed b after a" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 5 -height 5; frame .b -width 5 -height 5; frame .x -width 5 -height 5; pack .b .x");
    _ = try h.eval("pack .a .b -after .x");
    try t.expectEqualStrings(".x .a .b", try h.eval("pack slaves ."));
}

test "pack: forget skips a window that does not exist" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 5 -height 5; pack .a");
    _ = try h.eval("pack forget .missing .a");
    try t.expectEqualStrings("", try h.eval("pack slaves ."));
}

test "pack: a bad first argument gives the code of Tk" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.evalError("pack configure x");
    try t.expectEqualStrings("TK VALUE WINDOW_PATH", try h.eval("set errorCode"));
}

test "pack: with no propagation only -width and -height set the toplevel size" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("toplevel .t -width 200 -height 100; frame .t.big -width 300 -height 150; pack .t.big; update");
    _ = try h.eval(".t configure -width 0 -height 0; update");
    try t.expectEqualStrings("300 150", try h.eval("list [winfo width .t] [winfo height .t]"));
    _ = try h.eval("pack propagate .t 0; update");
    try t.expectEqualStrings("300 150", try h.eval("list [winfo width .t] [winfo height .t]"));
    _ = try h.eval(".t configure -width 250 -height 120; update");
    try t.expectEqualStrings("250 120", try h.eval("list [winfo width .t] [winfo height .t]"));
}

test "place: the loop check follows the containers, as TkGetContainer does" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // The texts are from Tk 8.6.16.
    _ = try h.eval("frame .c; frame .c.d; frame .a; frame .b");
    try t.expectEqualStrings("can't put .c inside .c.d, would cause management loop", try h.evalError("place .c -in .c.d"));
    try t.expectEqualStrings("TK GEOMETRY LOOP", try h.eval("catch {place .c -in .c.d} m o; lrange [dict get $o -errorcode] 0 2"));
    _ = try h.eval("pack .a .b; pack .b -in .a");
    try t.expectEqualStrings("can't put .a inside .b, would cause management loop", try h.evalError("place .a -in .b"));
    try t.expectEqualStrings("can't put .a inside .b, would cause management loop", try h.evalError("pack .a -in .b"));
    try t.expectEqualStrings("can't put .a inside .b, would cause management loop", try h.evalError("grid .a -in .b"));
    try t.expectEqualStrings("can't place .a relative to itself", try h.evalError("place .a -in .a"));
    try t.expectEqualStrings("TK GEOMETRY LOOP", try h.eval("catch {place .a -in .a} m o; lrange [dict get $o -errorcode] 0 2"));
    try t.expectEqualStrings("TK GEOMETRY HIERARCHY", try h.eval("catch {place .c.d -in .a} m o; lrange [dict get $o -errorcode] 0 2"));
}

test "place: configure shows a double as Tcl does" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .d; place .d -relx 1e20 -rely 1e-7");
    try t.expectEqualStrings("1e+20", try h.eval("lindex [place configure .d -relx] 4"));
    try t.expectEqualStrings("1e-7", try h.eval("lindex [place configure .d -rely] 4"));
    _ = try h.eval("place .d -relx 1");
    try t.expectEqualStrings("1.0", try h.eval("lindex [place configure .d -relx] 4"));
}

test "labelframe: the widget of -labelwidget gives its own height" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .lw -width 20 -height 30; labelframe .lf -labelwidget .lw; pack .lf -fill both -expand 1; frame .lf.f; place .lf.f -x 0 -y 0 -relwidth 1.0 -relheight 1.0; wm geometry . 200x200; update");
    // The content starts below the label widget, which has its own height.
    try t.expectEqualStrings("1", try h.eval("expr {[winfo y .lf.f] >= 30}"));
}

test "pack and grid: a container keeps its requested size after its last content goes (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // As pack-20.3 and grid-24.4 of Tk 9.1: no new request, so no <Configure>.
    _ = try h.eval("frame .c -width 200 -height 200; place .c -x 0 -y 0; pack [frame .c.1 -width 30 -height 20] -in .c; update");
    try t.expectEqualStrings("30x20", try h.eval("return [winfo reqwidth .c]x[winfo reqheight .c]"));
    _ = try h.eval("pack forget .c.1; update");
    try t.expectEqualStrings("30x20", try h.eval("return [winfo reqwidth .c]x[winfo reqheight .c]"));
    _ = try h.eval("grid [frame .c.2 -width 40 -height 10] -in .c; update; grid forget .c.2; update");
    try t.expectEqualStrings("40x10", try h.eval("return [winfo reqwidth .c]x[winfo reqheight .c]"));
    // A configure of the container asks for its own size again.
    _ = try h.eval(".c configure -width 200; update");
    try t.expectEqualStrings("200x200", try h.eval("return [winfo reqwidth .c]x[winfo reqheight .c]"));
}

test "pack and grid: the results and error codes of wish" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a");
    const cases = [_][2][]const u8{
        .{ "pack .", "1 {can't pack \".\": it's a top-level window} {TK GEOMETRY TOPLEVEL}" },
        .{ "pack info .a", "1 {window \".a\" isn't packed} {TK PACK NOT_PACKED}" },
        .{ "pack forget .zz", "0 {bad window path name \".zz\"}" },
        .{ "grid configure -1", "1 {bad argument \"-1\": must be name of window} {TK GRID BAD_PARAMETER}" },
        .{ "grid configure {}", "1 {invalid window shortcut, \"\" should be '-', 'x', or '^'} {TK GRID SHORTCUT_USAGE}" },
        .{ "grid x", "1 {can't determine master window} {TK GRID SHORTCUT_USAGE}" },
        .{ "grid .", "1 {can't manage \".\": it's a top-level window} {TK GEOMETRY TOPLEVEL}" },
    };
    for (cases) |c| {
        var buf: [128]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(s));
    }
}

/// Runs each script of CASES and compares its result with the output of wish.
fn check(h: *Harness, cases: []const [2][]const u8) !void {
    _ = try h.eval(
        \\proc g args { lmap w $args {string cat [winfo width $w]x[winfo height $w] , [winfo ismapped $w]} }
        \\proc box {w wd ht} { frame $w -width $wd -height $ht }
    );
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; pack propagate . 1; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "pack and grid: a frame shows its content inside a container made after it" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try check(&h, &.{
        .{ "wm geometry . 300x300; frame .a; box .a.x 30 20; frame .b; pack .a.x; pack .a -in .b -fill x; pack .b -fill x; update; g .a .a.x .b", "300x20,1 30x20,1 300x20,1" },
        .{ "frame .a; box .a.x 30 20; frame .b; frame .b.k; grid .a.x; grid .a -in .b.k; pack .b.k; place .b -x 5 -y 5; update; g .a .a.x .b .b.k", "30x20,1 30x20,1 30x20,1 30x20,1" },
        // A chain of containers settles in one update.
        .{ "foreach w {a b c d e} {frame .$w; box .$w.x 30 20; pack .$w.x}; pack .a -in .b; pack .b -in .c; pack .c -in .d; pack .d -in .e; pack .e; update; g .a.x .b.x .c.x .d.x .e.x .e", "30x20,1 30x20,1 30x20,1 30x20,1 30x20,1 30x100,1" },
    });
}

test "pack and grid: a forget before the first layout keeps the size of the container" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try check(&h, &.{
        .{ "box .f 100 50; box .f.a 9 9; pack .f.a; pack forget .f.a; pack .f; update; g .f", "100x50,1" },
        .{ "ttk::frame .f -width 100 -height 50; box .f.a 9 9; grid .f.a; grid forget .f.a; pack .f; update; g .f", "100x50,1" },
        .{ "toplevel .t -width 100 -height 50; box .t.a 9 9; pack .t.a; pack forget .t.a; update; g .t", "100x50,1" },
        // A configure requests the size at once, so the forget after it keeps that size.
        .{ "box .f 100 50; box .f.a 9 9; pack .f.a; pack .f; update; .f configure -width 80; pack forget .f.a; update; g .f", "80x50,1" },
        // With no configure, the container keeps the size of its content.
        .{ "box .f 100 50; box .f.a 9 9; box .f.b 20 20; pack .f.a; pack .f; update; pack .f.b; pack forget .f.a .f.b; update; g .f", "9x9,1" },
        .{ "box .f 100 50; box .f.a 9 9; pack .f.a; pack .f; update; pack forget .f.a; update; .f configure -bg red; update; g .f", "100x50,1" },
    });
}

test "pack and grid: propagate 0 after a layout keeps the size of the content" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try check(&h, &.{
        .{ "box .f 40 40; box .f.a 90 70; pack .f.a; pack .f; update; pack propagate .f 0; update; g .f", "90x70,1" },
        .{ "box .f 40 40; box .f.a 90 70; grid .f.a; pack .f; update; grid propagate .f 0; update; .f.a configure -width 200; update; g .f", "90x70,1" },
        .{ "toplevel .t -width 40 -height 40; box .t.a 90 70; pack .t.a; update; pack propagate .t 0; update; g .t", "90x70,1" },
        // Before the first layout, and after a configure, its own size counts.
        .{ "box .f 40 40; box .f.a 90 70; pack .f.a; pack .f; pack propagate .f 0; update; g .f", "40x40,1" },
        .{ "box .f 40 40; box .f.a 90 70; pack .f.a; pack .f; update; pack propagate .f 0; .f configure -bg red; update; g .f", "40x40,1" },
    });
}

test "pack: a container in another toplevel is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "frame .a; toplevel .t; catch {pack .a -in .t} e; set e", "can't pack .a inside .t" },
        .{ "frame .a; toplevel .t; frame .t.f; catch {pack .a -in .t.f} e; set e", "can't pack .a inside .t.f" },
        .{ "frame .a; toplevel .t; frame .t.f; pack .t.f; catch {pack .a -after .t.f} e; set e", "can't pack .a inside .t" },
        .{ "frame .a; toplevel .t; catch {place .a -in .t} e; set e", "can't place .a relative to .t" },
        .{ "frame .a; frame .b; pack .a -in .b; toplevel .t; frame .t.a; frame .t.b; pack .t.a -in .t.b; pack slaves .t.b", ".t.a" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "place: the content has the newest widget first" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "frame .f; foreach w {a b c} {frame .f.$w; place .f.$w -x 1}; place slaves .f", ".f.c .f.b .f.a" },
        .{ "frame .f; foreach w {a b c} {frame .f.$w; place .f.$w -x 1}; place .f.a -x 3; place slaves .f", ".f.c .f.b .f.a" },
        .{ "frame .f; foreach w {a b c} {frame .f.$w; place .f.$w -x 1}; place forget .f.a; place .f.a -x 3; place slaves .f", ".f.a .f.c .f.b" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "place: the content follows the container and the toplevel off the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "set log {}; frame .f -width 50 -height 50; place .f -x 0; frame .f.a; place .f.a -x 1 -y 1 -width 9 -height 9; frame .f.p -width 5 -height 5; pack .f.p; update; foreach w {.f .f.a .f.p} {bind $w <Map> {lappend log M%W}; bind $w <Unmap> {lappend log U%W}}; place forget .f; update; list [winfo ismapped .f.a] [winfo ismapped .f.p] [lindex $log end]", "0 0 U.f" },
        .{ "set log {}; frame .f -width 50 -height 50; place .f -x 0; frame .f.a; place .f.a -x 1 -y 1 -width 9 -height 9; frame .f.p -width 5 -height 5; pack .f.p; update; foreach w {.f .f.a .f.p} {bind $w <Map> {lappend log M%W}; bind $w <Unmap> {lappend log U%W}}; place forget .f; update; place .f -x 0; update; lsort $log", "M.f M.f.a M.f.p U.f U.f.a U.f.p" },
        .{ "set log {}; frame .f -width 50 -height 50; pack .f; frame .f.a; place .f.a -x 1 -y 1 -width 9 -height 9; frame .f.p -width 5 -height 5; pack .f.p; update; foreach w {.f .f.a .f.p} {bind $w <Map> {lappend log M%W}; bind $w <Unmap> {lappend log U%W}}; pack forget .f; list [winfo ismapped .f.a] [winfo ismapped .f.p]", "0 0" },
        .{ "set log {}; toplevel .t; frame .t.a; place .t.a -x 1 -y 1 -width 9 -height 9; frame .t.p -width 5 -height 5; pack .t.p; update; foreach w {.t.a .t.p} {bind $w <Map> {lappend log M%W}; bind $w <Unmap> {lappend log U%W}}; wm withdraw .t; update; lappend log [winfo ismapped .t.a] [winfo ismapped .t.p]; wm deiconify .t; update; set log", "U.t.a U.t.p 0 0 M.t.a M.t.p" },
    };
    for (cases) |c| {
        _ = try h.eval("destroy {*}[winfo children .]; update");
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "pack: a window embedded in a text stays mapped when the text goes off the screen, as in wish (textWind-16.4)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .o; text .o.t -width 10 -height 3; pack .o.t; frame .o.t.f; button .o.t.f.b -text x; pack .o.t.f.b
        \\.o.t window create end -window .o.t.f
        \\foreach w {.o.t .o.t.f .o.t.f.b} {bind $w <Unmap> {lappend log U%W}; bind $w <Map> {lappend log M%W}}
        \\proc run {script} {
        \\    set ::log {}
        \\    uplevel #0 $script
        \\    set r [lmap w {.o.t .o.t.f .o.t.f.b} {winfo ismapped $w}]
        \\    update
        \\    list {*}$r {*}[lmap w {.o.t .o.t.f .o.t.f.b} {winfo ismapped $w}] $::log
        \\}
    );
    for ([_][2][]const u8{ .{ "pack .o", "pack forget .o" }, .{ "grid .o", "grid forget .o" }, .{ "place .o -x 0 -y 0", "place forget .o" }, .{ "wm deiconify .; pack .o", "wm withdraw ." } }) |c| {
        _ = try h.eval(c[0]);
        _ = try h.eval("update");
        try t.expectEqualStrings("0 1 1 0 1 1 U.o.t", try h.eval(try std.fmt.allocPrint(h.it.alloc(), "run {{{s}}}", .{c[1]})));
        _ = try h.eval(c[0]);
        try t.expectEqualStrings("1 1 1 M.o.t", try h.eval("lrange [run update] 3 end"));
    }
    // A window that scrolls out of the text is not mapped.
    try t.expectEqualStrings("1 1 1 1 0 0 {U.o.t.f.b U.o.t.f}", try h.eval("run {.o.t insert 1.0 \"a\\nb\\nc\\nd\\ne\\nf\\n\"}"));
}

test "pack: a binding of <Unmap> that packs the container again gets each event one time, as in wish" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .h; button .h.b -text x; pack .h .h.b; update; set log {}; bind .h.b <Unmap> {lappend log Ub; pack .h; update}; bind .h.b <Map> {lappend log Mb}; bind .h <Unmap> {lappend log Uh}; bind .h <Map> {lappend log Mh}");
    try t.expectEqualStrings("Ub Mh Mb Uh 1 1", try h.eval("pack forget .h; update; update; list {*}$log [winfo ismapped .h] [winfo ismapped .h.b]"));
}
