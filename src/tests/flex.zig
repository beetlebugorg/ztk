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

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("ztk::style add {Frame { border-width: 0; padding: 0 }}");
}

fn geo(h: *Harness, path: []const u8) ![]const u8 {
    var buf: [256]u8 = undefined;
    return h.eval(try std.fmt.bufPrint(&buf, "update; list [winfo x {s}] [winfo y {s}] [winfo width {s}] [winfo height {s}]", .{ path, path, path, path }));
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
        .{ "flex bogus .a", "bad option \"bogus\": must be configure, container, content, forget, info, propagate, or slaves" },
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
        while (k < st.counts[li]) : (k += 1) frame = @max(frame, st.samples[li][@intCast(k % 4096)]);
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
