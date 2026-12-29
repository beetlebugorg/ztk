//! Tests of the `flex` command and of the CSS flex properties in the
//! headless backend: the options, `info`, `forget`, the messages, the
//! geometry, the precedence of an explicit manager, and the items that a
//! style rule manages. The solver has its table tests in `flex_solve.zig`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;
const flex = @import("../flex.zig");
const css_value = @import("../css/value.zig");

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("ztk::style add {Frame { border-width: 0; padding: 0 }}");
}

fn geo(h: *Harness, path: []const u8) ![]const u8 {
    var buf: [256]u8 = undefined;
    return h.eval(try std.fmt.bufPrint(&buf, "update; list [winfo x {s}] [winfo y {s}] [winfo width {s}] [winfo height {s}]", .{ path, path, path, path }));
}

/// The computed `color` of each path, joined by a space, in `buf`.
fn colors(h: *Harness, buf: []u8, paths: []const []const u8) ![]const u8 {
    var n: usize = 0;
    for (paths, 0..) |p, i| {
        if (i > 0) {
            buf[n] = ' ';
            n += 1;
        }
        const w = h.app.find(p).?;
        h.app.ensureStyle(w);
        var cbuf: [7]u8 = undefined;
        const s = w.style.color.formatTk(&cbuf);
        @memcpy(buf[n..][0..s.len], s);
        n += s.len;
    }
    return buf[0..n];
}

test "flex: the command lays out a row" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\frame .c; place .c -x 0 -y 0 -width 300 -height 50
        \\frame .c.a -width 50 -height 20; frame .c.b -width 30 -height 20; frame .c.d -width 20 -height 10
        \\flex .c.a; flex .c.b -grow 1 -margin {0 10}; flex .c.d -align center
    );
    try t.expectEqualStrings("0 0 50 50", try geo(&h, ".c.a"));
    try t.expectEqualStrings("60 0 210 50", try geo(&h, ".c.b"));
    try t.expectEqualStrings("280 20 20 10", try geo(&h, ".c.d"));
    try t.expectEqualStrings("flex", try h.eval("winfo manager .c.a"));
    // The requested size is one line: 50 + 10 + 30 + 10 + 20, and the tallest.
    try t.expectEqualStrings("120 20", try h.eval("list [winfo reqwidth .c] [winfo reqheight .c]"));
    _ = try h.eval("place .c -height 100; flex container .c -direction column -gap 5 -padding 4 -align start");
    try t.expectEqualStrings("4 4 50 20", try geo(&h, ".c.a"));
    try t.expectEqualStrings("14 29 30 52", try geo(&h, ".c.b"));
    try t.expectEqualStrings("140 86 20 10", try geo(&h, ".c.d"));
}

test "flex: info, slaves, forget, container, and propagate" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a -width 10 -height 10; frame .b -width 10 -height 10; flex .a -grow 2 -shrink 0.5 -basis 40 -order -1 -margin {1 2 3 4}; flex .b");
    try t.expectEqualStrings("-in . -align auto -basis 40 -grow 2 -margin {1 2 3 4} -order -1 -shrink 0.5", try h.eval("flex info .a"));
    try t.expectEqualStrings("-in . -align auto -basis auto -grow 0 -margin 0 -order 0 -shrink 1", try h.eval("flex info .b"));
    try t.expectEqualStrings(".a .b", try h.eval("flex slaves ."));
    try t.expectEqualStrings(".a .b", try h.eval("flex content ."));
    // ztk::flex is a second name of the same command.
    try t.expectEqualStrings(".a .b", try h.eval("ztk::flex slaves ."));
    try t.expectEqualStrings("-in . -align auto -basis 40 -grow 2 -margin {1 2 3 4} -order -1 -shrink 0.5", try h.eval("ztk::flex info .a"));
    try t.expectEqualStrings("-align stretch -aligncontent stretch -direction row -gap 0 -justify start -padding 0 -wrap nowrap", try h.eval("flex container ."));
    _ = try h.eval("flex container . -justify space-between -wrap wrap -gap {4 8} -aligncontent center -padding {1 2}");
    try t.expectEqualStrings("-align stretch -aligncontent center -direction row -gap {4 8} -justify space-between -padding {1 2 1 2} -wrap wrap", try h.eval("flex container ."));
    try t.expectEqualStrings("1", try h.eval("flex propagate ."));
    _ = try h.eval("flex propagate . 0");
    try t.expectEqualStrings("0", try h.eval("flex propagate ."));
    _ = try h.eval("flex forget .a");
    try t.expectEqualStrings(".b", try h.eval("flex slaves ."));
    try t.expectEqualStrings("", try h.eval("winfo manager .a"));
    _ = try h.eval("destroy .b");
    try t.expectEqualStrings("", try h.eval("flex slaves ."));
}

test "flex: the messages" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .a; frame .p; pack .p; frame .p.x; pack .p.x; frame .p.y");
    const cases = [_][2][]const u8{
        .{ "flex", "wrong # args: should be \"flex option arg ?arg ...?\"" },
        .{ "flex bogus .a", "bad option \"bogus\": must be configure, container, content, forget, info, propagate, scroll, see, or slaves" },
        .{ "flex .a -grow x", "expected floating-point number but got \"x\"" },
        .{ "flex .a -grow -1", "bad grow value \"-1\": must be a number that is 0 or more" },
        .{ "flex .a -basis -3", "bad basis value \"-3\": must be positive screen distance" },
        .{ "flex .a -align top", "bad align \"top\": must be auto, start, end, center, or stretch" },
        .{ "flex .a -order 1.5", "expected integer but got \"1.5\"" },
        .{ "flex .a -margin {1 2 3 4 5}", "wrong number of parts to margin specification" },
        .{ "flex .a -foo 1", "bad option \"-foo\": must be -align, -basis, -grow, -margin, -order, or -shrink" },
        .{ "flex .a -grow", "extra option \"-grow\" (option with no value?)" },
        .{ "flex container . -direction up", "bad direction \"up\": must be row, row-reverse, column, or column-reverse" },
        .{ "flex container . -wrap x", "bad wrap \"x\": must be nowrap, wrap, or wrap-reverse" },
        .{ "flex container . -align auto", "bad align \"auto\": must be start, end, center, or stretch" },
        .{ "flex container . -bogus 1", "bad option \"-bogus\": must be -align, -aligncontent, -direction, -gap, -justify, -padding, or -wrap" },
        .{ "flex info .a", "window \".a\" isn't managed by flex" },
        .{ "flex .", "can't manage \".\": it's a top-level window" },
        .{ "flex .zz", "bad window path name \".zz\"" },
        .{ "flex .p.y", "cannot use geometry manager flex inside .p which already has slaves managed by pack" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    _ = try h.eval("frame .f; frame .f.a; flex .f.a");
    try t.expectEqualStrings("cannot use geometry manager pack inside .f which already has slaves managed by flex", try h.evalError("frame .f.q; pack .f.q"));
}

test "flex: a style rule lays out the children with no layout call" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    Frame.bar { display: flex; gap: 10px; align-items: center; padding: 5px; }
        \\    Frame.bar > .grow { flex: 1; }
        \\    Frame.bar > .tall { align-self: stretch; margin: 0 4px; }
        \\}
        \\frame .bar; ztk::class .bar add bar
        \\frame .bar.a -width 40 -height 20
        \\frame .bar.b -width 40 -height 20; ztk::class .bar.b add grow
        \\frame .bar.c -width 30 -height 10; ztk::class .bar.c add tall
        \\place .bar -x 0 -y 0 -width 300 -height 40
    );
    try t.expectEqualStrings("flex", try h.eval("update; winfo manager .bar.a"));
    try t.expectEqualStrings(".bar.a .bar.b .bar.c", try h.eval("flex slaves .bar"));
    // `flex: 1` has the basis 0: 5 + 40 + 10 + 0 + 10 + 4 + 30 + 4 + 5 by 5 + 20 + 5.
    try t.expectEqualStrings("108 30", try h.eval("list [winfo reqwidth .bar] [winfo reqheight .bar]"));
    try t.expectEqualStrings("5 10 40 20", try geo(&h, ".bar.a"));
    try t.expectEqualStrings("55 10 192 20", try geo(&h, ".bar.b"));
    try t.expectEqualStrings("261 5 30 30", try geo(&h, ".bar.c"));
    // A child made later joins the end of the line.
    _ = try h.eval("frame .bar.d -width 8 -height 8");
    try t.expectEqualStrings(".bar.a .bar.b .bar.c .bar.d", try h.eval("update; flex slaves .bar"));
    try t.expectEqualStrings("287 16 8 8", try geo(&h, ".bar.d"));
    // An option of the command wins over the CSS value.
    _ = try h.eval("flex .bar.b -grow 0 -basis auto");
    try t.expectEqualStrings("55 10 40 20", try geo(&h, ".bar.b"));
    try t.expectEqualStrings("-in .bar -align auto -basis auto -grow 0 -margin 0 -order 0 -shrink 1", try h.eval("flex info .bar.b"));
    try t.expectEqualStrings("-in .bar -align stretch -basis auto -grow 0 -margin {0 4 0 4} -order 0 -shrink 1", try h.eval("flex info .bar.c"));
}

test "flex: an explicit manager wins over the style of the parent" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Frame.row { display: flex }}
        \\frame .r; ztk::class .r add row; pack .r
        \\frame .r.a -width 10 -height 10; frame .r.b -width 10 -height 10; frame .r.c -width 10 -height 10
        \\place .r.c -x 0 -y 0
    );
    try t.expectEqualStrings(".r.a .r.b", try h.eval("update; flex slaves .r"));
    try t.expectEqualStrings("place", try h.eval("winfo manager .r.c"));
    // `flex forget` keeps a child out of the CSS items.
    _ = try h.eval("flex forget .r.b");
    try t.expectEqualStrings(".r.a", try h.eval("update; flex slaves .r"));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .r.b"));
    _ = try h.eval("flex .r.b");
    try t.expectEqualStrings(".r.a .r.b", try h.eval("update; flex slaves .r"));
    // pack becomes the manager of a container with CSS items only. The other items have no manager.
    _ = try h.eval("frame .s; ztk::class .s add row; pack .s; frame .s.a; frame .s.b; update; pack .s.a");
    try t.expectEqualStrings("pack", try h.eval("update; winfo manager .s.a"));
    try t.expectEqualStrings("", try h.eval("winfo manager .s.b"));
    try t.expectEqualStrings("pack", try h.eval("winfo manager .s.a"));
    try t.expectEqualStrings("", try h.eval("flex slaves .s"));
}

test "flex: a style change adds and releases the items" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    Frame.grid { display: flex; flex-flow: row wrap; gap: 4px 6px; align-content: flex-start; }
        \\    Frame.col { display: flex; flex-direction: column-reverse; justify-content: flex-end; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 100 -height 100
        \\for {set i 0} {$i < 3} {incr i} { frame .g.$i -width 40 -height 20 }
        \\update
    );
    try t.expectEqualStrings("", try h.eval("winfo manager .g.0"));
    _ = try h.eval("ztk::class .g add grid");
    try t.expectEqualStrings("0 0 40 20", try geo(&h, ".g.0"));
    try t.expectEqualStrings("46 0 40 20", try geo(&h, ".g.1"));
    try t.expectEqualStrings("0 24 40 20", try geo(&h, ".g.2"));
    _ = try h.eval("ztk::class .g set col");
    // column-reverse with flex-end puts the group at the top, last item first.
    try t.expectEqualStrings("0 40 100 20", try geo(&h, ".g.0"));
    try t.expectEqualStrings("0 0 100 20", try geo(&h, ".g.2"));
    _ = try h.eval("ztk::class .g set");
    try t.expectEqualStrings("", try h.eval("update; winfo manager .g.0"));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .g.0"));
}

test "flex: the CSS values parse and reject" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    Frame.a { flex: 2 3 10px; order: 2; width: 30px; max-height: 5px; margin-left: 7px; }
        \\    Frame.b { flex: none; flex-basis: 12px; }
        \\    Frame.c { flex: 3; flex-grow: -1; order: 1.5; align-self: baseline; }
        \\    Frame.d { flex: auto; }
        \\    Frame.box { display: flex; }
        \\}
        \\frame .p; ztk::class .p add box
        \\foreach n {a b c d} { frame .p.$n; ztk::class .p.$n add $n }
        \\update
    );
    try t.expectEqualStrings("-in .p -align auto -basis 10 -grow 2 -margin {0 0 0 7} -order 2 -shrink 3", try h.eval("flex info .p.a"));
    try t.expectEqualStrings("-in .p -align auto -basis 12 -grow 0 -margin 0 -order 0 -shrink 0", try h.eval("flex info .p.b"));
    try t.expectEqualStrings("-in .p -align auto -basis 0 -grow 3 -margin 0 -order 0 -shrink 1", try h.eval("flex info .p.c"));
    try t.expectEqualStrings("-in .p -align auto -basis auto -grow 1 -margin 0 -order 0 -shrink 1", try h.eval("flex info .p.d"));
}

fn solves(h: *Harness, path: []const u8) u64 {
    const w = h.app.find(path).?;
    const c: *flex.Container = @ptrCast(@alignCast(w.container_data.?));
    return c.solves;
}

test "flex: a container with the same size makes no solve" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\frame .c; place .c -x 0 -y 0 -width 300 -height 50
        \\for {set i 0} {$i < 20} {incr i} { frame .c.f$i -width 20 -height 10; flex .c.f$i -grow 1 }
        \\wm geometry . 400x300; update
    );
    const s0 = solves(&h, ".c");
    // A new size of the toplevel leaves the rectangle of .c the same.
    _ = try h.eval("wm geometry . 420x320; update");
    try t.expectEqual(s0, solves(&h, ".c"));
    _ = try h.eval("place .c -width 300; update");
    try t.expectEqual(s0, solves(&h, ".c"));
    _ = try h.eval("place .c -width 310; update");
    try t.expectEqual(s0 + 1, solves(&h, ".c"));
    try t.expectEqualStrings("0 0 16 50", try geo(&h, ".c.f0"));
}

test "flex: a resize of 1,000 items stays under a bound" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\frame .p; pack .p -fill both -expand 1
        \\flex container .p -wrap wrap -gap 4
        \\for {set i 0} {$i < 1000} {incr i} { label .p.l$i -text "Item $i"; flex .p.l$i -basis 60 -grow 1 }
        \\wm geometry . 800x600; update
    );
    const st = &h.app.stats;
    const li = @backingInt(@import("../stats.zig").Stage.layout);
    // The fastest of 20 layouts: the load of the machine adds time to some
    // of them, and a slower layout adds time to each one (#927).
    var best: i64 = std.math.maxInt(i64);
    for (0..20) |i| {
        var buf: [64]u8 = undefined;
        const c0 = st.counts[li];
        _ = try h.eval(try std.fmt.bufPrint(&buf, "wm geometry . {d}x{d}; update", .{ 700 + i * 7, 500 + i * 5 }));
        try t.expect(st.counts[li] > c0);
        var k = c0;
        var frame: i64 = 0;
        while (k < st.counts[li]) : (k += 1) frame = @max(frame, st.rings.?.samples[li][@intCast(k % 4096)]);
        best = @min(best, frame);
    }
    // The bound is for a Debug build. ReleaseFast needs about 0.4 ms
    // (docs/flex.md).
    if (best > 8_000) {
        std.debug.print("flex: the fastest layout of 1,000 items took {d} us\n", .{best});
        return error.TestUnexpectedResult;
    }
}

test "flex: a container that wraps asks for the height of its lines" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x300
        \\frame .c; pack .c -fill x
        \\flex container .c -wrap wrap
        \\foreach i {1 2 3 4} { frame .c.f$i -width 56 -height 17; flex .c.f$i }
    );
    try t.expectEqualStrings("0 0 200 34", try geo(&h, ".c"));
    try t.expectEqualStrings("0 17 56 17", try geo(&h, ".c.f4"));
    try t.expectEqualStrings("34", try h.eval("winfo reqheight .c"));
}

test "flex: a resize changes the count of lines and the height" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x300
        \\frame .c; pack .c -fill x
        \\flex container .c -wrap wrap -gap {2 0}
        \\foreach i {1 2 3 4} { frame .c.f$i -width 56 -height 17; flex .c.f$i }
    );
    try t.expectEqualStrings("0 0 200 36", try geo(&h, ".c"));
    _ = try h.eval("wm geometry . 100x300");
    try t.expectEqualStrings("0 0 100 74", try geo(&h, ".c"));
    try t.expectEqualStrings("0 57 56 17", try geo(&h, ".c.f4"));
    _ = try h.eval("wm geometry . 300x300");
    try t.expectEqualStrings("0 0 300 17", try geo(&h, ".c"));
    try t.expectEqualStrings("168 0 56 17", try geo(&h, ".c.f4"));
}

test "flex: an item past the end of its container keeps its size" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\frame .c; place .c -x 0 -y 0 -width 200 -height 15
        \\flex container .c -wrap wrap
        \\foreach i {1 2 3 4} { frame .c.f$i -width 56 -height 17; flex .c.f$i }
    );
    try t.expectEqualStrings("0 17 56 17", try geo(&h, ".c.f4"));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .c.f4"));
}

test "flex: a container that wraps in a scrolled canvas" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\canvas .cv -width 200 -height 50 -highlightthickness 0 -bd 0 -yscrollcommand {.sb set}
        \\scrollbar .sb -command {.cv yview}
        \\pack .sb -side right -fill y; pack .cv -side left -fill both -expand 1
        \\frame .cv.f
        \\flex container .cv.f -wrap wrap
        \\for {set i 0} {$i < 10} {incr i} { frame .cv.f.x$i -width 56 -height 20; flex .cv.f.x$i }
        \\.cv create window 0 0 -window .cv.f -anchor nw -width 200 -tags inner
        \\update
        \\.cv configure -scrollregion [.cv bbox all]
    );
    // Three items in each line of 200: four lines.
    try t.expectEqualStrings("80", try h.eval("winfo height .cv.f"));
    try t.expectEqualStrings("0 0 200 80", try h.eval("update; .cv bbox inner"));
    try t.expectEqualStrings("0 60 56 20", try geo(&h, ".cv.f.x9"));
    _ = try h.eval(".cv itemconfigure inner -width 120");
    try t.expectEqualStrings("100", try h.eval("update; winfo height .cv.f"));
}

test "flex: the items of a display: flex container follow the order of creation (#944)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Frame.row { display: flex; }}
        \\frame .r; ztk::class .r add row; place .r -x 0 -y 0 -width 300 -height 30
        \\foreach n {g n c k} { frame .r.$n -width 20 -height 10 }
        \\flex .r.c -grow 0
        \\update
    );
    // An item of the command before the first style pass keeps its place.
    try t.expectEqualStrings(".r.g .r.n .r.c .r.k", try h.eval("flex slaves .r"));
    // A hide and a show keep the place too.
    _ = try h.eval("flex forget .r.c; update; flex .r.c; update");
    try t.expectEqualStrings(".r.g .r.n .r.c .r.k", try h.eval("flex slaves .r"));
    try t.expectEqualStrings("40", try h.eval("winfo x .r.c"));
    // raise changes the stacking order and keeps the flex order.
    _ = try h.eval("raise .r.g; update");
    try t.expectEqualStrings(".r.g .r.n .r.c .r.k", try h.eval("flex slaves .r"));
    // -order still moves an item.
    _ = try h.eval("flex .r.c -order -1; update");
    try t.expectEqualStrings("0", try h.eval("winfo x .r.c"));
}

test "flex: an item with display: none takes no space and is not mapped" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // The case of ztk#626: a class hides a child of a flex container.
    _ = try h.eval(
        \\ztk::style add {
        \\    Frame.row { display: flex; gap: 10px; }
        \\    Frame.gone { display: none; }
        \\}
        \\frame .r; ztk::class .r add row; place .r -x 0 -y 0
        \\foreach n {a b c} { frame .r.$n -width 30 -height 20 }
    );
    try t.expectEqualStrings("80 0 30 20", try geo(&h, ".r.c"));
    try t.expectEqualStrings("110", try h.eval("winfo reqwidth .r"));
    _ = try h.eval("ztk::class .r.b add gone");
    try t.expectEqualStrings("40 0 30 20", try geo(&h, ".r.c"));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .r.b"));
    try t.expectEqualStrings("70", try h.eval("winfo reqwidth .r"));
    // The item stays in the list and comes back at its place.
    try t.expectEqualStrings(".r.a .r.b .r.c", try h.eval("flex slaves .r"));
    _ = try h.eval("ztk::class .r.b remove gone");
    try t.expectEqualStrings("40 0 30 20", try geo(&h, ".r.b"));
    try t.expectEqualStrings("80 0 30 20", try geo(&h, ".r.c"));
    try t.expectEqualStrings("1", try h.eval("winfo ismapped .r.b"));
    // An item of the command hides the same way, and all hidden is empty.
    _ = try h.eval("ztk::class .r.a add gone; ztk::class .r.c add gone; ztk::class .r.b add gone");
    try t.expectEqualStrings("0 0 0", try h.eval("update; list [winfo ismapped .r.a] [winfo ismapped .r.b] [winfo ismapped .r.c]"));
}

test "flex: a window that a forget command left stays out of a flex container (ztk#1501)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Frame.r { display: flex; }}
        \\frame .r; ztk::class .r add r; pack .r
        \\label .r.a -text A; label .r.b -text B
        \\flex forget .r.b
        \\ttk::panedwindow .r.pw; frame .r.p; .r.pw add .r.p
        \\update
        \\.r.pw forget .r.p
        \\update
    );
    const cases = [_][2][]const u8{
        .{ "winfo manager .r.b", "" },
        .{ "winfo manager .r.a", "flex" },
        .{ "winfo manager .r.p", "" },
        .{ "winfo ismapped .r.p", "0" },
        .{ "flex .r.b; update; winfo manager .r.b", "flex" },
    };
    for (cases) |c| {
        std.testing.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("{s}\n", .{c[0]});
            return e;
        };
    }
}

// ---- overflow: a container that scrolls (#767) ----

/// A column of 200 by 200 pixels with `overflow-y: scroll` and three rows of
/// 150 pixels.
fn scroller(h: *Harness) !void {
    try setup(h);
    _ = try h.eval(
        \\ztk::animate reduce 1
        \\ztk::style add {#f { display: flex; flex-direction: column; overflow-y: scroll; } #f > Frame { background: #c00000; }}
        \\wm geometry . 300x300
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 200
        \\foreach i {1 2 3} { frame .f.c$i -height 150 -width 100 }
        \\update
    );
}

fn rows(h: *Harness) ![]const u8 {
    return h.eval("update; lmap i {1 2 3} {list [winfo y .f.c$i] [winfo height .f.c$i] [winfo ismapped .f.c$i]}");
}

test "flex: overflow-y scroll keeps the rows at their size, and the wheel scrolls them" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    // The rows do not shrink below their content on the axis that
    // scrolls. The third row is outside the box and not mapped.
    try t.expectEqualStrings("{0 150 1} {150 150 1} {300 150 0}", try rows(&h));
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .f"));
    // One step of the wheel down is 48 pixels.
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try t.expectEqualStrings("0 48", try h.eval("flex scroll .f"));
    try t.expectEqualStrings("{-48 150 1} {102 150 1} {252 150 0}", try rows(&h));
    // The view stops at the end of the content: 450 - 200.
    _ = try h.eval("ztk::inject . wheel 50 50 -1200");
    try t.expectEqualStrings("0 250", try h.eval("flex scroll .f"));
    try t.expectEqualStrings("{-250 150 0} {-100 150 1} {50 150 1}", try rows(&h));
    // A script sets the offset; it stays inside the content.
    _ = try h.eval("flex scroll .f 0 100");
    try t.expectEqualStrings("{-100 150 1} {50 150 1} {200 150 0}", try rows(&h));
    _ = try h.eval("flex scroll .f 0 9999; update");
    try t.expectEqualStrings("0 250", try h.eval("flex scroll .f"));
    // A widget with a wheel binding keeps the wheel.
    _ = try h.eval("flex scroll .f 0 0; set got {}; bind .f.c1 <MouseWheel> {lappend got %D}; update");
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try t.expectEqualStrings("-120", try h.eval("set got"));
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .f"));
}

test "flex: a step of the wheel moves 16 pixels for each line of the system (ztk#1079)" {
    // A backend with no setting keeps 3 lines.
    try t.expectEqual(@as(f64, 48), flex.wheelStep(null));
    try t.expectEqual(@as(f64, 48), flex.wheelStep(3));
    try t.expectEqual(@as(f64, 80), flex.wheelStep(5));
    try t.expectEqual(@as(f64, 320), flex.wheelStep(20));
}

test "flex: a drag of the thumb scrolls the container (ztk#2281)" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval("set got {}; bind .f.c1 <ButtonPress-1> {lappend got press}");
    // With no thumb in view, a press at the right edge goes to the row.
    _ = try h.eval("ztk::inject . press 1 195 20; ztk::inject . release 1 195 20; update");
    try t.expectEqualStrings("press", try h.eval("set got"));
    // The pointer on the band shows the thumb: 84 pixels of a track of
    // 190, from y 2. A press on it takes the drag, and the row gets no press.
    _ = try h.eval("set got {}; ztk::inject . motion 195 20; update; ztk::inject . press 1 195 20; update");
    try t.expectEqualStrings("", try h.eval("set got"));
    // The thumb follows the pointer: 53 of the 105.6 pixels of its way
    // are 125.5 of the 250 of the view.
    _ = try h.eval("ztk::inject . motion 195 73; update");
    try t.expectEqualStrings("0 126", try h.eval("flex scroll .f"));
    _ = try h.eval("ztk::inject . motion 195 400; update");
    try t.expectEqualStrings("0 250", try h.eval("flex scroll .f"));
    _ = try h.eval("ztk::inject . motion 195 0; update");
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .f"));
    _ = try h.eval("ztk::inject . release 1 195 0; update");
    try t.expectEqualStrings("", try h.eval("set got"));
    // A press on the band below the thumb moves its middle there.
    _ = try h.eval("ztk::inject . motion 195 150; update; ztk::inject . press 1 195 150; ztk::inject . release 1 195 150; update");
    try t.expectEqualStrings("0 250", try h.eval("flex scroll .f"));
}

test "flex: a scroll step moves the items with no new solve" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval("for {set i 4} {$i < 400} {incr i} { frame .f.c$i -height 20 }; update");
    const w = h.app.widgets.get(".f").?;
    const c: *flex.Container = @ptrCast(@alignCast(w.container_data.?));
    const before = c.solves;
    for (0..10) |_| _ = try h.eval("ztk::inject . wheel 50 50 -120; update");
    try t.expectEqual(before, c.solves);
    try t.expectEqualStrings("0 480", try h.eval("flex scroll .f"));
}

test "flex: the wheel and the touchpad over a canvas with nothing to scroll scroll the page" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval(
        \\canvas .f.c1.c -width 100 -height 150 -highlightthickness 0 -bd 0; place .f.c1.c -x 0 -y 0
        \\proc over {args} {
        \\    flex scroll .f 0 0; .f.c1.c yview moveto 0; update
        \\    ztk::inject . {*}$args; update
        \\    list [flex scroll .f] [.f.c1.c canvasy 0]
        \\}
    );
    try t.expectEqualStrings("{0 48} 0.0", try h.eval("over wheel 50 50 -120"));
    try t.expectEqualStrings("{0 40} 0.0", try h.eval("over pan 50 50 0 40"));
    // A canvas with a region, and a binding of the app, take the wheel.
    try t.expectEqualStrings("{0 0} 30.0", try h.eval(".f.c1.c configure -scrollregion {0 0 100 900}; update; over wheel 50 50 -120"));
    try t.expectEqualStrings("{0 0} 40.0", try h.eval("over pan 50 50 0 40"));
    try t.expectEqualStrings("{{0 0} 0.0} x", try h.eval(".f.c1.c configure -scrollregion {}; set got {}; bind .f.c1.c <MouseWheel> {lappend got x}; set r [over wheel 50 50 -120]; list $r $got"));
}

test "flex: the wheel over a field of a form scrolls the form, except in the themes of Tk (#2503)" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval("ttk::spinbox .f.c1.s -from 0 -to 10; ttk::combobox .f.c1.c -values {a b c}; place .f.c1.s -x 0 -y 0 -width 90 -height 60; place .f.c1.c -x 0 -y 70 -width 90 -height 60; proc wheel {y} {flex scroll .f 0 0; .f.c1.s set 5; .f.c1.c set b; update; ztk::inject . wheel 20 $y -120; update; list [flex scroll .f] [.f.c1.s get] [.f.c1.c get]}");
    try t.expectEqualStrings("{0 48} 5 b", try h.eval("wheel 30"));
    try t.expectEqualStrings("{0 48} 5 b", try h.eval("wheel 100"));
    // A binding of the app takes the wheel, also one of the class.
    try t.expectEqualStrings("{{0 0} 5 b} x", try h.eval("set got {}; bind .f.c1.s <MouseWheel> {lappend got x}; set r [list [wheel 30] $got]; bind .f.c1.s <MouseWheel> {}; set r"));
    try t.expectEqualStrings("{{0 0} 5 b} x", try h.eval("set got {}; set old [bind TSpinbox <MouseWheel>]; bind TSpinbox <MouseWheel> {+lappend got x}; set r [list [wheel 30] $got]; bind TSpinbox <MouseWheel> $old; set r"));
    // In a theme of Tk the field takes the wheel and steps.
    _ = try h.eval("ttk::style theme use clam; update");
    try t.expectEqualStrings("{0 0} 4 b", try h.eval("wheel 30"));
    try t.expectEqualStrings("{0 0} 5 c", try h.eval("wheel 100"));
}

test "flex: an inner container takes the wheel until its end" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::animate reduce 1
        \\ztk::style add {.col { display: flex; flex-direction: column; overflow-y: auto; }}
        \\wm geometry . 300x300
        \\frame .o; ztk::class .o add col; place .o -x 0 -y 0 -width 200 -height 200
        \\frame .o.in; ztk::class .o.in add col
        \\frame .o.tail -height 300
        \\foreach i {1 2 3} { frame .o.in.r$i -height 60 }
        \\flex .o.in -basis 100 -shrink 0
        \\update
    );
    // The inner list is 100 high with 180 of rows: it scrolls by 80.
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try t.expectEqualStrings("0 48", try h.eval("flex scroll .o.in"));
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .o"));
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try t.expectEqualStrings("0 80", try h.eval("flex scroll .o.in"));
    // At its end, the outer container takes the wheel.
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try t.expectEqualStrings("0 80", try h.eval("flex scroll .o.in"));
    try t.expectEqualStrings("0 48", try h.eval("flex scroll .o"));
}

test "flex: the focus scrolls a child into view, and flex see" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval("entry .f.c3.e; place .f.c3.e -x 0 -y 0; update; focus -force .f.c3.e; update");
    // The bottom of the entry comes to the bottom of the box.
    try t.expectEqualStrings("200", try h.eval("expr {[winfo y .f.c3] + [winfo height .f.c3.e]}"));
    _ = try h.eval("flex see .f.c1");
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .f"));
}

test "flex: the keys Next and Prior with no binding scroll a page" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    _ = try h.eval("frame .f.c1.k -takefocus 1; place .f.c1.k -x 0 -y 0 -width 10 -height 10; update; focus -force .f.c1.k; update");
    _ = try h.eval("ztk::inject . key Next");
    try t.expectEqualStrings("0 180", try h.eval("flex scroll .f"));
    _ = try h.eval("ztk::inject . key Prior");
    try t.expectEqualStrings("0 0", try h.eval("flex scroll .f"));
}

test "flex: a finger drags the content of a container that scrolls" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Frame { border-width: 0; padding: 0 }}");
    _ = try h.eval(
        \\ztk::animate reduce 1
        \\ztk::style add {#f { display: flex; flex-direction: column; overflow-y: scroll; }}
        \\wm geometry . 300x300
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 200
        \\foreach i {1 2 3} { frame .f.c$i -height 150 -width 100 }
        \\update
    );
    _ = try h.eval("ztk::inject . touch down 0 100 150; ztk::inject . touch move 0 100 120; ztk::inject . touch move 0 100 90; ztk::inject . touch up 0 100 90; update");
    try t.expectEqualStrings("0 60", try h.eval("flex scroll .f"));
    try t.expectEqualStrings("{-60 150 1} {90 150 1} {240 150 0}", try rows(&h));
}

test "flex: the clip and the thumb of a container that scrolls in a picture" {
    var h: Harness = undefined;
    try scroller(&h);
    defer h.deinit();
    // A shadow of a row does not reach out of a container with overflow.
    _ = try h.eval(". configure -background #ffffff; ztk::style add {#f > Frame { box-shadow: 0 0 0 20px #0000c0; }}; update");
    _ = try h.eval("ztk::inject . wheel 50 50 -120");
    try h.update();
    const img = h.head.image(h.win).?;
    const px = struct {
        fn at(i: anytype, x: usize, y: usize) [4]u8 {
            const k = (y * i.width + x) * 4;
            return i.pixels[k..][0..4].*;
        }
    }.at;
    // Below the box of the container: no shadow of the rows.
    const below = px(img, 50, 215);
    try t.expect(!(below[2] > 150 and below[0] < 80));
    // The thumb shows at the right edge after the scroll: not the red of the row.
    const thumb = px(img, 195, 40);
    const row = px(img, 50, 40);
    try t.expect(!std.mem.eql(u8, &thumb, &row));
}

test "flex: the diagnostics of overflow" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#f { overflow: hidden scroll; overflow-x: auto; overflow-y: clip }}]"));
    try t.expectEqualStrings("{1 {overflow-y: banana is not supported}}", try h.eval("ztk::style diagnostics [ztk::style add {#f { overflow-y: banana }}]"));
}

test "flex: display none under pack, grid, and place, and the values with no effect (#2374)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\set id [ztk::style add {
        \\  Frame.gone { display: none; }
        \\  Frame.half { width: 50%; }
        \\}]
        \\frame .a -width 200 -height 40; frame .b -width 200 -height 40
        \\frame .g; frame .g.c -width 50 -height 30; frame .p -width 30 -height 30
        \\pack .a .b .g; grid .g.c; place .p -x 0 -y 0
        \\foreach w {.a .g.c .p} { ztk::class $w add gone }
        \\ztk::class .b add half
        \\update
    );
    try t.expectEqualStrings("0 0 0 1 200", try h.eval("list [winfo ismapped .a] [winfo ismapped .g.c] [winfo ismapped .p] [winfo ismapped .b] [winfo width .b]"));
    // A hidden widget has no space: .b is at the top.
    try t.expectEqualStrings("0", try h.eval("winfo y .b"));
    try t.expectEqualStrings("{3 {width: a percent has no effect on .b: its parent has no display: flex or grid}}", try h.eval("ztk::style diagnostics $id"));
    // The widgets come back when the class goes away.
    _ = try h.eval("foreach w {.a .g.c .p} { ztk::class $w remove gone }; update");
    try t.expectEqualStrings("1 1 1 200 50", try h.eval("list [winfo ismapped .a] [winfo ismapped .g.c] [winfo ismapped .p] [winfo width .a] [winfo width .g.c]"));
}

// ---- percent lengths and display: grid (#754) ----

test "flex: lengths in percent of the content box of the container" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #c { display: flex; padding: 10px; column-gap: 5%; }
        \\  #a { width: 50%; height: 50%; flex-shrink: 0; }
        \\  #b { flex: 1 1 10%; margin-left: 10%; max-height: 25%; }
        \\}
        \\frame .c; place .c -x 0 -y 0 -width 220 -height 120
        \\frame .c.a; frame .c.b -height 100
    );
    // The content box is 200 by 100: a is 100 by 50; the gap is 10, the
    // margin of b is 20, and b grows into the 70 that are left.
    try t.expectEqualStrings("10 10 100 50", try geo(&h, ".c.a"));
    try t.expectEqualStrings("140 10 70 25", try geo(&h, ".c.b"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#x { width: 50%; min-height: 10%; flex-basis: 30%; margin: 5% 0; gap: 2% 4%; }}]"));
}

test "flex: display grid with px, percent, fr, and auto tracks" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: 40px 25% 1fr 2fr; grid-template-rows: 30px auto; gap: 5px 10px; }
        \\  #g > Frame { min-width: 0; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 400 -height 100
        \\foreach i {1 2 3 4 5 6} { frame .g.f$i -width 10 -height 10 }
        \\frame .g.f7 -width 10 -height 10
        \\update
    );
    // 40 + 100 + 3 gaps of 10 = 170; 230 left: 1fr is 76.7.
    try t.expectEqualStrings("0 0 40 30", try geo(&h, ".g.f1"));
    try t.expectEqualStrings("50 0 100 30", try geo(&h, ".g.f2"));
    try t.expectEqualStrings("160 0 77 30", try geo(&h, ".g.f3"));
    try t.expectEqualStrings("247 0 153 30", try geo(&h, ".g.f4"));
    // The second row is auto: it grows into the 55 pixels that are left.
    try t.expectEqualStrings("0 35 40 65", try geo(&h, ".g.f5"));
    try t.expectEqualStrings("160 35 77 65", try geo(&h, ".g.f7"));
    // The requested size: the tracks at their content, a percent as
    // auto, and the gaps.
    try t.expectEqualStrings("110 45", try h.eval("list [winfo reqwidth .g] [winfo reqheight .g]"));
    // order places an item first.
    _ = try h.eval("ztk::style add {#f7 { order: -1; }}; update");
    try t.expectEqualStrings("0 0 40 30", try geo(&h, ".g.f7"));
    try t.expectEqualStrings("50 0 100 30", try geo(&h, ".g.f1"));
}

test "flex: grid-column and grid-row place an item on lines and spans (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: 100px 100px 100px; grid-template-rows: 50px 50px; gap: 10px; }
        \\  #a { grid-column: 2 / span 2; grid-row: 1 / 3; }
        \\  #d { grid-column-start: -2; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 320 -height 110
        \\foreach i {b a c d} { frame .g.$i -width 10 -height 10 }
        \\update
    );
    // The item with lines has columns 2 and 3 of rows 1 and 2.
    try t.expectEqualStrings("110 0 210 110", try geo(&h, ".g.a"));
    // The auto items fill the first column.
    try t.expectEqualStrings("0 0 100 50", try geo(&h, ".g.b"));
    try t.expectEqualStrings("0 60 100 50", try geo(&h, ".g.c"));
    // Line -2 is the start of the last column, in a new auto row.
    try t.expectEqualStrings("220 120 100 10", try geo(&h, ".g.d"));
}

test "flex: minmax() tracks and grid-auto-rows (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: minmax(150px, 1fr) 1fr; grid-auto-rows: 30px; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 200 -height 100
        \\foreach i {a b c} { frame .g.$i -width 10 -height 10 }
        \\update
    );
    // 1fr is 100, below the minimum of 150 of the first column.
    try t.expectEqualStrings("0 0 150 30", try geo(&h, ".g.a"));
    try t.expectEqualStrings("150 0 50 30", try geo(&h, ".g.b"));
    // The rows past the template are 30 pixels.
    try t.expectEqualStrings("0 30 150 30", try geo(&h, ".g.c"));
    // At 400 wide the columns share the width.
    _ = try h.eval("place .g -width 400; update");
    try t.expectEqualStrings("200 0 200 30", try geo(&h, ".g.b"));
}

test "flex: fit-content() tracks (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: fit-content(50px) fit-content(50px) auto; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 200 -height 100
        \\frame .g.a -width 10 -height 10; frame .g.b -width 80 -height 10; frame .g.c -width 10 -height 10
        \\update
    );
    // The first column fits its item of 10 and takes no free space. A
    // frame of 80 has a minimum of 80, above the limit of 50, as in
    // CSS. The auto column takes the rest.
    try t.expectEqualStrings("0", try h.eval("winfo x .g.a"));
    try t.expectEqualStrings("10", try h.eval("winfo x .g.b"));
    try t.expectEqualStrings("90 110", try h.eval("list [winfo x .g.c] [winfo width .g.c]"));
}

test "flex: grid-template-areas and grid-area (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: 50px 1fr; grid-template-rows: 20px 1fr 20px;
        \\       grid-template-areas: "head head" "side main" ". foot"; }
        \\  #g > #h { grid-area: head; }  #g > #s { grid-area: side; }
        \\  #g > #m { grid-area: main; }  #g > #f { grid-area: foot; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 200 -height 100
        \\foreach i {f m s h} { frame .g.$i -width 10 -height 10 }
        \\update
    );
    try t.expectEqualStrings("0 0 200 20", try geo(&h, ".g.h"));
    try t.expectEqualStrings("0 20 50 60", try geo(&h, ".g.s"));
    try t.expectEqualStrings("50 20 150 60", try geo(&h, ".g.m"));
    try t.expectEqualStrings("50 80 150 20", try geo(&h, ".g.f"));
}

test "flex: grid-auto-flow column (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-rows: 20px 20px; grid-auto-columns: 30px; grid-auto-flow: column; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 200 -height 40
        \\foreach i {a b c} { frame .g.$i -width 10 -height 10 }
        \\update
    );
    try t.expectEqualStrings("0 0 30 20", try geo(&h, ".g.a"));
    try t.expectEqualStrings("0 20 30 20", try geo(&h, ".g.b"));
    try t.expectEqualStrings("30 0 30 20", try geo(&h, ".g.c"));
    try t.expectEqualStrings("{1 {grid-auto-flow: must be row or column, and dense}}", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-auto-flow: row column; }}]"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-auto-flow: dense row; }}]"));
}

test "flex: justify-items and justify-self in a grid (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: 100px; justify-items: end; align-items: start; }
        \\  #g > #b { justify-self: center; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 100 -height 40
        \\foreach i {a b} { frame .g.$i -width 20 -height 10 }
        \\update
    );
    try t.expectEqualStrings("80 0 20 10", try geo(&h, ".g.a"));
    try t.expectEqualStrings("40 20 20 10", try geo(&h, ".g.b"));
}

test "flex: padding in percent of the width of the container (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #f { display: flex; align-items: start; }
        \\  #f > #p { padding: 10%; }
        \\  #f > #q { padding-left: 5%; }
        \\}
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 100
        \\frame .f.p; frame .f.p.in -width 30 -height 10; pack .f.p.in
        \\frame .f.q -width 10 -height 10
        \\update
    );
    // 10% of 200 is 20 on each side: 30 + 40 wide, 10 + 40 high.
    try t.expectEqualStrings("0 0 70 50", try geo(&h, ".f.p"));
    try t.expectEqualStrings("20 20 30 10", try geo(&h, ".f.p.in"));
    // At 400 wide the padding is 40.
    _ = try h.eval("place .f -width 400; update");
    try t.expectEqualStrings("40 40 30 10", try geo(&h, ".f.p.in"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#f > #p { padding: 4px 5%; }}]"));
}

test "flex: subgrid takes the tracks of the parent grid (ztk#2281)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #g { display: grid; grid-template-columns: 50px 30px 1fr; column-gap: 10px; align-items: start; }
        \\  #g > #s { display: grid; grid-column: 1 / 4; grid-template-columns: subgrid; align-items: start; }
        \\}
        \\frame .g; place .g -x 0 -y 0 -width 200 -height 100
        \\frame .g.s
        \\foreach i {a b c} { frame .g.s.$i -width 10 -height 10 }
        \\update
    );
    // The columns of the subgrid are 50, 30, and 100, with gaps of 10.
    try t.expectEqualStrings("0 0 50 10", try geo(&h, ".g.s.a"));
    try t.expectEqualStrings("60 0 30 10", try geo(&h, ".g.s.b"));
    try t.expectEqualStrings("100 0 100 10", try geo(&h, ".g.s.c"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#x { grid-template-rows: subgrid; }}]"));
}

test "flex: the diagnostics of grid values" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#g { display: grid; grid-template-columns: repeat(3, 1fr) 20px; grid-template-rows: none; }}]"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-template-columns: minmax(10px, 1fr) repeat(2, minmax(auto, 50%)); grid-auto-rows: 20px minmax(5px, auto); grid-auto-columns: 1fr; }}]"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-template-columns: fit-content(10px) repeat(2, fit-content(20%)); }}]"));
    try t.expectEqualStrings("{1 {grid-template-columns: fold() is not supported}}", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-template-columns: fold(10px); }}]"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-column: 1 / 3; grid-row: span 2 / -1; grid-column-start: auto; grid-row-end: 3 span; }}]"));
    try t.expectEqualStrings("{1 {grid-column: named lines are not supported}}", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-column: main / 3; }}]"));
    try t.expectEqualStrings("{1 {grid-row-start: this value is not supported}}", try h.eval("ztk::style diagnostics [ztk::style add {#g { grid-row-start: 0; }}]"));
    try t.expectEqualStrings("{1 {display: inline-grid is not supported}}", try h.eval("ztk::style diagnostics [ztk::style add {#g { display: inline-grid; }}]"));
}

test "flex: a grid item past line 1000 is cut at the limit" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {#g { display: grid; align-items: start } #a { grid-column: 1000 / span 2; grid-row: 1 } #b { grid-column: 1000 / span 2 } #c { grid-row: 1000 / span 9; grid-column: 1 }}
        \\frame .g; place .g -x 0 -y 0
        \\foreach i {a b c} { frame .g.$i -width 10 -height 10 }
    );
    try t.expectEqualStrings("10 0 10 10", try geo(&h, ".g.a"));
    try t.expectEqualStrings("10 10 10 10", try geo(&h, ".g.b"));
    try t.expectEqualStrings("0 20 10 10", try geo(&h, ".g.c"));
}

test "flex: grid items with only a row go side by side in columns past the template" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {#g { display: grid; align-items: start; justify-items: start } #a, #b, #c { grid-row: 1 }}
        \\frame .g; place .g -x 0 -y 0
        \\foreach i {a b c} { frame .g.$i -width 10 -height 10 }
    );
    try t.expectEqualStrings("20 0 10 10", try geo(&h, ".g.c"));
    _ = try h.eval("ztk::style add {#g { grid-template-columns: 50px 50px }}");
    try t.expectEqualStrings("50 0 10 10", try geo(&h, ".g.b"));
    try t.expectEqualStrings("100 0 10 10", try geo(&h, ".g.c"));
    // In the column flow, the items with only a column go below each other.
    _ = try h.eval("ztk::style add {#g { grid-auto-flow: column; grid-template-columns: none; grid-template-rows: 20px } #a, #b, #c { grid-row: auto; grid-column: 1 }}");
    try t.expectEqualStrings("0 20 10 10", try geo(&h, ".g.b"));
    try t.expectEqualStrings("0 30 10 10", try geo(&h, ".g.c"));
}

test "flex: a negative margin in percent" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {#f { display: flex; align-items: start } #a { margin-left: 10% } #b { margin-left: -5% } #c { margin: 0 0 0 -10% }}
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 50
        \\foreach i {a b c} { frame .f.$i -width 40 -height 10 }
    );
    try t.expectEqualStrings("20 0 40 10", try geo(&h, ".f.a"));
    try t.expectEqualStrings("50 0 40 10", try geo(&h, ".f.b"));
    try t.expectEqualStrings("70 0 40 10", try geo(&h, ".f.c"));
    // A length after the percent has effect again.
    _ = try h.eval("ztk::style add {#b { margin-left: -5px }}");
    try t.expectEqualStrings("55 0 40 10", try geo(&h, ".f.b"));
}

test "flex: a container that wraps has room for the lines of lengths in percent (ztk#2505)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // The script of the issue: 60% and 100% make two lines, as 60% and
    // 360 px do.
    _ = try h.eval(
        \\ztk::style add {
        \\  .col { display: flex; flex-direction: column; align-items: stretch; }
        \\  .wrap { display: flex; flex-wrap: wrap; padding: 20px; }
        \\  .a { flex: 0 0 60%; height: 30px; }
        \\  .pct { flex: 0 0 100%; height: 30px; }
        \\  .px { flex: 0 0 360px; height: 30px; }
        \\}
        \\wm geometry . 400x300
        \\ztk::class [frame .c] add col
        \\pack .c -fill x
        \\foreach k {pct px} {
        \\  ztk::class [frame .c.$k] add wrap
        \\  ztk::class [frame .c.$k.a] add a
        \\  ztk::class [frame .c.$k.b] add $k
        \\}
    );
    try t.expectEqualStrings("0 0 400 100", try geo(&h, ".c.pct"));
    try t.expectEqualStrings("20 50 360 30", try geo(&h, ".c.pct.b"));
    try t.expectEqualStrings("0 100 400 100", try geo(&h, ".c.px"));
    _ = try h.eval("wm geometry . 700x300");
    try t.expectEqualStrings("0 0 700 100", try geo(&h, ".c.pct"));
    // Each other length in percent of the width, and a row in a row.
    const cases = [_][3][]const u8{
        .{ "column-gap: 20%", "width: 170px; height: 30px", "0 0 400 60" },
        .{ "gap: 0", "width: 60%; height: 30px", "0 0 400 60" },
        .{ "gap: 0", "min-width: 60%; height: 30px", "0 0 400 60" },
        .{ "gap: 0", "width: 300px; max-width: 40%; height: 30px", "0 0 400 30" },
        .{ "gap: 0", "width: 170px; margin: 0 5%; height: 30px", "0 0 400 60" },
        .{ "gap: 0", "width: 170px; margin: 10% 0; height: 30px", "0 0 400 110" },
        .{ "gap: 0", "display: flex; flex-wrap: wrap; flex: 0 0 60%", "0 0 400 40" },
    };
    for (cases) |c| {
        // A class of its own: the rules of one case stay.
        _ = try h.eval("incr n; destroy .c; wm geometry . 400x300; ztk::class [frame .c] add col; pack .c -fill x; frame .c.r; frame .c.r.a; frame .c.r.b");
        var buf: [256]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "set rowcss {{{s}}}; set itemcss {{{s}}}", .{ c[0], c[1] }));
        _ = try h.eval(
            \\ztk::style add ".r$n { display: flex; flex-wrap: wrap; $rowcss } .i$n { $itemcss } .in { flex: 0 0 100%; height: 10px }"
            \\ztk::class .c.r add r$n; ztk::class .c.r.a add i$n; ztk::class .c.r.b add i$n
            \\if {[string match display* $itemcss]} {
            \\  foreach w {a b} {foreach k {x y} {ztk::class [frame .c.r.$w.$k] add in}}
            \\}
        );
        try t.expectEqualStrings(c[2], try geo(&h, ".c.r"));
    }
    // A column that wraps: the width of its two lines.
    _ = try h.eval(
        \\destroy .c; wm geometry . 400x300
        \\ztk::style add {#o { display: flex } #k { display: flex; flex-flow: column wrap } .i { flex: 0 0 60%; width: 30px }}
        \\pack [frame .o] -fill both -expand 1; frame .o.k
        \\foreach w {a b} {ztk::class [frame .o.k.$w] add i}
    );
    try t.expectEqualStrings("0 0 60 300", try geo(&h, ".o.k"));
}

test "flex: aspect-ratio gives a size from the other one (#835)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #c { display: flex; flex-direction: column; }
        \\  #film { aspect-ratio: 16 / 9; }
        \\  #half { width: 50%; aspect-ratio: 2; align-self: flex-start; }
        \\  #r { display: flex; }
        \\  #dot { aspect-ratio: 1 / 1; }
        \\  #g { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
        \\  #g > Frame { aspect-ratio: 1; }
        \\}
        \\frame .p; place .p -x 0 -y 0 -width 320 -height 700
        \\frame .p.c; pack .p.c -fill x
        \\frame .p.c.film -width 10 -height 10; frame .p.c.half -width 10 -height 10
        \\frame .p.r; pack .p.r -fill x
        \\frame .p.r.dot -width 10 -height 30; frame .p.r.b -width 50 -height 40
        \\frame .p.g; pack .p.g -fill x
        \\foreach i {1 2 3} { frame .p.g.f$i -width 10 -height 10 }
    );
    // A column: the width is the width of the column, and the height
    // follows it. The container asks for that height, so pack gives it.
    try t.expectEqualStrings("0 0 320 180", try geo(&h, ".p.c.film"));
    try t.expectEqualStrings("0 180 160 80", try geo(&h, ".p.c.half"));
    try t.expectEqualStrings("0 0 320 260", try geo(&h, ".p.c"));
    // A row: the stretched height gives the width.
    try t.expectEqualStrings("0 0 40 40", try geo(&h, ".p.r.dot"));
    // Squares in a grid give the height of its rows.
    try t.expectEqualStrings("165 0 155 155", try geo(&h, ".p.g.f2"));
    try t.expectEqualStrings("0 165 155 155", try geo(&h, ".p.g.f3"));
    try t.expectEqualStrings("0 300 320 320", try geo(&h, ".p.g"));
    // A narrower box asks again, and so does a new ratio.
    try t.expectEqualStrings("0 0 160 90", try h.eval("place .p -width 160; update; list [winfo x .p.c.film] [winfo y .p.c.film] [winfo width .p.c.film] [winfo height .p.c.film]"));
    try t.expectEqualStrings("0 0 160 130", try geo(&h, ".p.c"));
    try t.expectEqualStrings("0 0 160 160", try h.eval("ztk::style add {#film { aspect-ratio: 1; }}; update; list [winfo x .p.c.film] [winfo y .p.c.film] [winfo width .p.c.film] [winfo height .p.c.film]"));
    // The layout is settled: one more update makes no solve.
    const before = solves(&h, ".p.c");
    _ = try h.eval("update");
    try t.expectEqual(before, solves(&h, ".p.c"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#z { aspect-ratio: auto 16/9; }}]"));
    try t.expectEqualStrings("{1 {aspect-ratio: must be auto, or a ratio such as 16 / 9}}", try h.eval("ztk::style diagnostics [ztk::style add {#q { aspect-ratio: 16px / 9px; }}]"));
    try t.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {#q { aspect-ratio: var(--r); }}]"));
}

test "flex: @container follows the size of its container (#835)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  #side, #wide { container-type: inline-size; padding: 10px; }
        \\  #tall { container: tall / size; }
        \\  Label { color: #000000; padding: 0; transition: color 1s; }
        \\  @container (min-width: 200px) { Label { color: #0000ff; } }
        \\  @container tall (max-height: 50px) { Label { color: #ff0000; } }
        \\  @container tall (max-height: 50px) { Label { --low: yes; } }
        \\  @container (max-height: 50px) { #q { color: #00ff00; } }
        \\}
        \\frame .side; frame .wide; frame .none; frame .tall
        \\place .side -width 219 -height 40; place .wide -y 50 -width 220 -height 40
        \\place .none -y 100 -width 400 -height 40; place .tall -y 150 -width 100 -height 50
        \\foreach w {.side .wide .none .tall} { frame $w.f; pack $w.f; label $w.f.l -text x; pack $w.f.l }
        \\label .side.q -text q
        \\update
    );
    var buf: [256]u8 = undefined;
    // The content box of `.side` is 199 wide, and that of `.wide` is 200.
    // `.none` is no container. A height asks only a container of `size`.
    try t.expectEqualStrings("#000000 #0000ff #000000 #ff0000", try colors(&h, &buf, &.{ ".side.f.l", ".wide.f.l", ".none.f.l", ".tall.f.l" }));
    try t.expectEqualStrings("#000000", try colors(&h, &buf, &.{".side.q"}));
    // A size that crosses the limit, one frame, and back.
    _ = try h.eval("place .side -width 220; place .wide -width 219; update");
    try t.expectEqualStrings("#0000ff #000000", try colors(&h, &buf, &.{ ".side.f.l", ".wide.f.l" }));
    _ = try h.eval("place .tall -height 51; update");
    try t.expectEqualStrings("#000000", try colors(&h, &buf, &.{".tall.f.l"}));
    // A change of the type, and of the name.
    _ = try h.eval("ztk::style add {#side { container-type: normal; }}; update");
    try t.expectEqualStrings("#000000", try colors(&h, &buf, &.{".side.f.l"}));
    _ = try h.eval("place .tall -height 20; ztk::style add {#tall { container-name: other; }}; update");
    try t.expectEqualStrings("#000000", try colors(&h, &buf, &.{".tall.f.l"}));
    _ = try h.eval("ztk::style add {#tall { container-name: x tall; }}; update");
    try t.expectEqualStrings("#ff0000", try colors(&h, &buf, &.{".tall.f.l"}));
    {
        const tall = h.app.find(".tall").?;
        h.app.ensureStyle(tall);
        try t.expectEqualStrings("x tall", tall.style.flex.container_name);
        try t.expectEqual(css_value.ContainerType.size, tall.style.flex.container);
        const wide = h.app.find(".wide").?;
        h.app.ensureStyle(wide);
        try t.expectEqualStrings("", wide.style.flex.container_name);
    }
    // A container that goes away.
    _ = try h.eval("destroy .wide .tall; update");
    try t.expectEqual(@as(u32, 0), h.app.styles.queries.count());
    try t.expectEqualStrings("{1 {container-type: the type must be normal, size, or inline-size}} {1 {container-name: and is not the name of a container}}", try h.eval("ztk::style diagnostics [ztk::style add {#z { container-type: block; container-name: a and; }}]"));
}

test "flex: a container query ends, and the content does not size its container (#835)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // With no containment, the wide child makes the container wide, the
    // rule makes the child narrow, and so on.
    _ = try h.eval(
        \\ztk::style add {
        \\  #p { display: flex; align-items: flex-start; }
        \\  #k { container-type: inline-size; display: flex; }
        \\  #x { flex: none; width: 300px; height: 20px; }
        \\  @container (min-width: 200px) { #x { width: 100px; } }
        \\}
        \\frame .p; place .p -width 500 -height 100
        \\frame .p.k; frame .p.k.x -width 10 -height 10
        \\update
    );
    // The container has no width of its content: 1 pixel, as an empty frame.
    try t.expectEqualStrings("1 300", try h.eval("list [winfo width .p.k] [winfo width .p.k.x]"));
    var n = h.app.container_checks;
    _ = try h.eval("ztk::style add {#k { flex: 1; }}; update");
    try t.expectEqualStrings("500 100", try h.eval("list [winfo width .p.k] [winfo width .p.k.x]"));
    try t.expect(h.app.container_checks - n <= 8);
    // A frame of `-width` keeps it, and the height still follows.
    try t.expectEqualStrings("70 20", try h.eval("ztk::style add {#k { flex: none; }}; .p.k configure -width 70; update; list [winfo reqwidth .p.k] [winfo reqheight .p.k]"));
    // Containers in containers settle in one `update`.
    try t.expectEqualStrings("240 120 60", try h.eval(
        \\ztk::style add {
        \\  .n { container-type: inline-size; display: flex; }
        \\  .n > Frame { flex: 1; }
        \\  @container (max-width: 400px) { #n2 { flex: none; width: 240px; } }
        \\  @container (max-width: 300px) { #n3 { flex: none; width: 120px; } }
        \\  @container (max-width: 200px) { #n4 { flex: none; width: 60px; } }
        \\}
        \\frame .n1; frame .n1.n2; frame .n1.n2.n3; frame .n1.n2.n3.n4 -height 5
        \\foreach w {.n1 .n1.n2 .n1.n2.n3} { ztk::class $w add n }
        \\place .n1 -y 200 -width 400 -height 50; update
        \\list [winfo width .n1.n2] [winfo width .n1.n2.n3] [winfo width .n1.n2.n3.n4]
    ));
    // Containment cannot stop this loop: the height of the content of the
    // container wraps the column around it, and that changes its width.
    n = h.app.container_checks;
    const frames = h.app.arrange_count;
    _ = try h.eval(
        \\ztk::style add {
        \\  #w { display: flex; flex-flow: column wrap; }
        \\  #v { container-type: inline-size; }
        \\  #s { width: 10px; height: 60px; }
        \\  #u { height: 90px; }
        \\  @container (min-width: 300px) { #t { padding: 40px 0; } }
        \\}
        \\frame .w; place .w -y 300 -width 400 -height 100
        \\frame .w.v; frame .w.v.t; pack .w.v.t; label .w.v.t.l -text x; pack .w.v.t.l; frame .w.s
        \\update
    );
    try t.expect(h.app.container_checks - n <= 200);
    try t.expect(h.app.arrange_count - frames <= 1000);
}

test "flex: a window with no @container rule does no work for containers (#835)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const Work = struct {
        fn of(x: *Harness) [5]u64 {
            const s = &x.app.styles;
            return .{ x.app.container_checks, s.container_tests, s.compute_calls, x.app.arrange_count, solves(x, ".c") };
        }
        fn since(x: *Harness, a: [5]u64) [5]u64 {
            var b = of(x);
            for (&b, a) |*v, o| v.* -= o;
            return b;
        }
    };
    _ = try h.eval(
        \\ztk::style add {#c { display: flex; } #c > Frame { flex: 1; }}
        \\frame .c; pack .c -fill both -expand 1
        \\foreach i {1 2 3 4 5 6 7 8} { frame .c.f$i; label .c.f$i.l -text x; pack .c.f$i.l }
        \\wm geometry . 400x100; update
    );
    var at = Work.of(&h);
    _ = try h.eval("wm geometry . 600x100; update");
    const plain = Work.since(&h, at);
    try t.expectEqual(@as(u64, 0), plain[0]);
    try t.expectEqual(@as(u64, 0), plain[1]);
    // A container with no rule adds no work to a resize.
    _ = try h.eval("ztk::style add {#c { container-type: inline-size; }}; update; wm geometry . 400x100; update");
    at = Work.of(&h);
    _ = try h.eval("wm geometry . 600x100; update");
    try t.expectEqual(plain, Work.since(&h, at));
    // A rule whose limit the resize does not cross: one look at the one
    // container, and no style and no layout more than before.
    _ = try h.eval("ztk::style add {@container (min-width: 900px) { Label { color: red; } }}; update; wm geometry . 400x100; update");
    at = Work.of(&h);
    _ = try h.eval("wm geometry . 600x100; update");
    var one = plain;
    one[0] = Work.since(&h, at)[0];
    try t.expect(one[0] >= 1 and one[0] <= 2);
    try t.expectEqual(one, Work.since(&h, at));
}
