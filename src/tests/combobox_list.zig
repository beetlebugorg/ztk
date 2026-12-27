//! Tests of the box of the open list of a `ttk::combobox` (ztk#2526).
//! They read the quads of the last scene: the box of the list is the
//! widest box below the field, and the letters of the rows are the glyph
//! quads below the field, each cut to its clip.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const scene = @import("../scene.zig");
const paint = @import("../paint.zig");
const entry = @import("../widgets/entry.zig");
const listwidth = @import("../ttk/listwidth.zig");
const popover = @import("../popover.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The left edge, the right edge, the top, and the bottom of some quads,
/// in logical pixels, and how many they are.
const Span = struct {
    x0: f32 = std.math.floatMax(f32),
    x1: f32 = -std.math.floatMax(f32),
    y0: f32 = std.math.floatMax(f32),
    y1: f32 = -std.math.floatMax(f32),
    n: usize = 0,

    fn add(s: *Span, q: scene.Quad, scale: f32) void {
        const x0 = @max(q.rect[0], q.clip[0]);
        const x1 = @min(q.rect[0] + q.rect[2], q.clip[0] + q.clip[2]);
        const y0 = @max(q.rect[1], q.clip[1]);
        const y1 = @min(q.rect[1] + q.rect[3], q.clip[1] + q.clip[3]);
        if (x1 <= x0 or y1 <= y0) return;
        s.x0 = @min(s.x0, x0 / scale);
        s.x1 = @max(s.x1, x1 / scale);
        s.y0 = @min(s.y0, y0 / scale);
        s.y1 = @max(s.y1, y1 / scale);
        s.n += 1;
    }

    fn w(s: Span) f32 {
        return s.x1 - s.x0;
    }
};

const List = struct { box: Span = .{}, text: Span = .{}, field_text: Span = .{} };

/// The open list of the combobox `path`, below its field.
fn listOf(h: *Harness, path: []const u8) List {
    const cb = h.app.find(path).?;
    const f = entry.frameRect(cb);
    const scale = h.win.scale;
    const bottom: f32 = @floatFromInt(cb.geom.y + f.y + f.h);
    var out: List = .{};
    for (h.app.lastScene().quads.items) |q| {
        const kind: scene.Kind = @fromBackingInt(@intCast(q.kind));
        const below = q.rect[1] / scale >= bottom;
        switch (kind) {
            .glyph => if (below) out.text.add(q, scale) else out.field_text.add(q, scale),
            // The active row is a box too. A list past the edge of the
            // window is cut, so the cut widths count.
            .box => if (below) {
                var one: Span = .{};
                one.add(q, scale);
                if (one.n > 0 and (out.box.n == 0 or one.w() > out.box.w())) out.box = one;
            },
            else => {},
        }
    }
    return out;
}

fn openList(h: *Harness, path: []const u8) !List {
    var buf: [256]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, "focus {0s}; update; event generate {0s} <Key-Down>; update", .{path}));
    try t.expect(h.app.popdown.widget != null);
    return listOf(h, path);
}

fn fieldWidth(h: *Harness, path: []const u8) f32 {
    return @floatFromInt(entry.frameRect(h.app.find(path).?).w);
}

fn expectInside(l: List) !void {
    try t.expect(l.text.n > 0);
    try t.expect(l.text.x0 >= l.box.x0);
    try t.expect(l.text.x1 <= l.box.x1);
    try t.expect(l.text.y0 >= l.box.y0);
    try t.expect(l.text.y1 <= l.box.y1);
}

const long_row = "3 preferred channel to starboard lateral mark";

/// The letters of `text` without its spaces: one glyph quad each.
fn letters(text: []const u8) usize {
    return text.len - std.mem.count(u8, text, " ");
}

test "combobox list: as wide as its widest row, and at least as wide as the field (ztk#2526)" {
    for ([_]f32{ 1, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval("wm geometry . 500x300; ttk::combobox .s -state readonly -width 14 -values {One Two}; ttk::combobox .l -state readonly -width 14 -values {One {" ++ long_row ++ "}}; place .s -x 20 -y 10; update");
        const short = try openList(&h, ".s");
        try expectInside(short);
        try t.expectApproxEqAbs(fieldWidth(&h, ".s"), short.box.w(), 0.6);
        _ = try h.eval("event generate .s <Key-Escape>; destroy .s; place .l -x 20 -y 10; update");
        const long = try openList(&h, ".l");
        try expectInside(long);
        try t.expect(long.box.w() > fieldWidth(&h, ".l") + 50);
        // Each letter shows, with the padding of the row after the last one.
        try t.expectEqual(letters("One" ++ long_row), long.text.n);
        try t.expect(long.box.x1 - long.text.x1 >= 8);
        try t.expect(long.box.x1 - long.text.x1 <= 20);
    }
}

test "combobox list: a row wider than the window ends with an ellipsis in the box" {
    for ([_]f32{ 1, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval("wm geometry . 200x300; ttk::combobox .c -state readonly -width 14 -values {One {" ++ long_row ++ "}}; place .c -x 20 -y 10; update");
        const l = try openList(&h, ".c");
        try expectInside(l);
        try t.expect(l.box.x0 >= 0 and l.box.x1 <= 200);
        try t.expect(l.text.n < letters("One" ++ long_row));
        // The box has the whole width of the window less a gap.
        try t.expectApproxEqAbs(@as(f32, 192), l.box.w(), 1.1);
        // A window that is too small for the field too keeps the box of the field.
        _ = try h.eval("event generate .c <Key-Escape>; wm geometry . 80x300; update");
        const s = try openList(&h, ".c");
        try expectInside(s);
        try t.expectApproxEqAbs(fieldWidth(&h, ".c"), @as(f32, @floatFromInt(h.app.find(".c").?.geom.w - 2 * entry.frameRect(h.app.find(".c").?).x)), 0.1);
    }
}

test "combobox list: near the right edge of the window it moves to the left, and a click past the field picks a row" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 440x300; ttk::combobox .c -state readonly -width 14 -values {One {" ++ long_row ++ "}}; place .c -x 440 -y 10 -anchor ne; update");
    const l = try openList(&h, ".c");
    try expectInside(l);
    const cb = h.app.find(".c").?;
    try t.expect(l.box.x1 <= 440);
    try t.expect(l.box.x0 < @as(f32, @floatFromInt(cb.geom.x)) - 20);
    try t.expectEqual(letters("One" ++ long_row), l.text.n);
    // The hit test has the box of the paint: its left end is left of the field.
    h.head.click(h.win, l.box.x0 + 8, l.box.y1 - 12);
    try h.update();
    try t.expectEqualStrings(long_row, try h.eval(".c get"));
}

test "combobox list: new values, a new font, and a new style of the open list measure the rows again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 700x300; ttk::combobox .c -state readonly -width 14 -values {One Two}; place .c -x 20 -y 10; update");
    const a = try openList(&h, ".c");
    _ = try h.eval(".c configure -values {One {" ++ long_row ++ "}}; update");
    const b = listOf(&h, ".c");
    try expectInside(b);
    try t.expect(b.box.w() > a.box.w() + 50);
    // The pointer uses the kept width, and changes nothing.
    const fit = h.app.popdown.fit.?;
    h.head.pointerMove(h.win, 40, b.box.y0 + 10);
    try h.update();
    try t.expectEqual(fit, h.app.popdown.fit.?);
    _ = try h.eval("ztk::style add {TCombobox::item, TCombobox::item-active { font-size: 18px; }}; update");
    const c = listOf(&h, ".c");
    try expectInside(c);
    try t.expect(c.box.w() > b.box.w() + 50);
    _ = try h.eval("ztk::style add {TCombobox::item, TCombobox::item-active { padding: 4px 30px; }}; update");
    const d = listOf(&h, ".c");
    try expectInside(d);
    try t.expect(d.box.w() > c.box.w() + 25);
}

test "combobox list: the text of a row starts at the x of the text of the field" {
    for ([_][]const u8{ "", "ztk::style theme ember", "ztk::style theme pixel", "ztk::style theme mono", "ztk::style theme deck", "ztk::style add {TCombobox { padding-left: 24px; }}" }) |look| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(look);
        _ = try h.eval("wm geometry . 500x300; ttk::combobox .c -state readonly -width 14 -values {{" ++ long_row ++ "} {3 b}}; .c set {" ++ long_row ++ "}; place .c -x 20 -y 10; update");
        const l = try openList(&h, ".c");
        try expectInside(l);
        t.expectEqual(l.field_text.x0, l.text.x0) catch |e| {
            std.debug.print("{s}\n", .{look});
            return e;
        };
    }
}

test "combobox: a value too long for a readonly field ends with an ellipsis" {
    for ([_]f32{ 1, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval("wm geometry . 500x300; ttk::combobox .c -state readonly -width 14 -values {One {" ++ long_row ++ "}}; .c set {" ++ long_row ++ "}; place .c -x 20 -y 10; update");
        const cb = h.app.find(".c").?;
        const area = entry.areas(cb, &cb.style).content;
        const right: f32 = @floatFromInt(cb.geom.x + area.x + area.w);
        const l = listOf(&h, ".c");
        // The clip cuts no letter: the last glyph ends before it.
        for (h.app.lastScene().quads.items) |q| {
            if (@as(scene.Kind, @fromBackingInt(@intCast(q.kind))) != .glyph) continue;
            try t.expect((q.rect[0] + q.rect[2]) / scale <= right + 0.5);
        }
        try t.expect(l.field_text.n > 5);
        try t.expectEqualStrings(long_row, try h.eval(".c get"));
        // A choice from the list shows the start of the text, selected.
        _ = try h.eval(".c set One; focus .c; event generate .c <Key-Down>; event generate .c <Key-Down>; event generate .c <Key-Return>; update");
        try t.expectEqualStrings(long_row ++ " 0.0", try h.eval("list {*}[.c get] [lindex [.c xview] 0]"));
        try t.expectEqual(l.field_text.n, listOf(&h, ".c").field_text.n);
        // The view that a script sets shows the rest of the text.
        _ = try h.eval(".c xview moveto 1; update");
        try t.expect(try std.fmt.parseFloat(f64, try h.eval("lindex [.c xview] 0")) > 0);
        // An editable field shows its text up to the edge.
        _ = try h.eval(".c xview moveto 0; .c configure -state normal; .c selection clear; update");
        try t.expect(listOf(&h, ".c").field_text.n > l.field_text.n);
    }
}

test "combobox list: a text from right to left stays in the box" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 160x300; ttk::combobox .c -state readonly -width 12 -values [list \u{5e9}\u{5dc}\u{5d5}\u{5dd} [string repeat {\u{5e9}\u{5dc}\u{5d5}\u{5dd} } 20]]; place .c -x 10 -y 10; update");
    const l = try openList(&h, ".c");
    try expectInside(l);
    try t.expect(l.box.x1 <= 160);
}

test "combobox list: in a popup it is as wide as its rows, and it stays on the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    h.head.screen = .{ .x = -100, .y = -100, .w = 700, .h = 700 };
    _ = try h.eval("wm geometry . 200x60; ttk::combobox .c -state readonly -width 14 -values {One {" ++ long_row ++ "}}; place .c -x 10 -y 10; update");
    _ = try openList(&h, ".c");
    const box = popover.boxOf(h.app, .list).?;
    const cb = h.app.find(".c").?;
    // Past the window, at the left edge of the field.
    try t.expect(box.x + box.w > 200);
    try t.expectEqual(cb.geom.x + entry.frameRect(cb).x, box.x);
    // A click on a row past the edge of the window picks it.
    const p = h.app.popovers.items[@backingInt(popover.Kind.list)].?;
    h.head.click(p.win, @floatFromInt(box.x - p.win.pos.x + box.w - 10), @floatFromInt(box.y - p.win.pos.y + box.h - 10));
    try h.update();
    try t.expectEqualStrings(long_row, try h.eval(".c get"));
    // Near the right edge of the screen the popup moves to the left.
    h.head.screen = .{ .x = -100, .y = -100, .w = 320, .h = 700 };
    _ = try h.eval("place .c -x 60; update");
    _ = try openList(&h, ".c");
    const edge = popover.boxOf(h.app, .list).?;
    try t.expectEqual(box.w, edge.w);
    try t.expect(edge.x + edge.w <= 220 and edge.x < cb.geom.x);
    // A row wider than the screen: the popup is as wide as the screen.
    _ = try h.eval("event generate .c <Key-Escape>; .c configure -values [list [string repeat {wide } 100]]; update");
    _ = try openList(&h, ".c");
    const wide = popover.boxOf(h.app, .list).?;
    try t.expectEqual(@as(i32, 320), wide.w);
    try t.expectEqual(@as(i32, -100), wide.x);
}

test "combobox list: the popup of a second list that opens during the close of the first has its own place" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.app.platform.popovers = true;
    h.head.screen = .{ .x = 0, .y = -100, .w = 500, .h = 700 };
    _ = try h.eval("wm geometry . 500x200; foreach {w x y} {.a 330 10 .c 5 50} {place [ttk::combobox $w -state readonly -width 14 -values {One {" ++ long_row ++ "}}] -x $x -y $y}; focus .a; update; event generate .a <Key-Down>; update");
    const a = popover.boxOf(h.app, .list).?;
    try t.expect(a.x + a.w <= 500);
    _ = try h.eval("event generate .a <Key-Escape>; focus .c; event generate .c <Key-Down>; update");
    const c = popover.boxOf(h.app, .list).?;
    try t.expectEqual(a.w, c.w);
    try t.expectEqual(entry.frameRect(h.app.find(".c").?).x + 5, c.x);
}

test "combobox list: wider values of an open popup stay on the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    h.head.screen = .{ .x = 0, .y = -100, .w = 300, .h = 700 };
    _ = try h.eval("wm geometry . 300x60; ttk::combobox .c -state readonly -width 14 -values {One Two}; place .c -x 100 -y 10; update");
    _ = try openList(&h, ".c");
    _ = try h.eval(".c configure -values {One {" ++ long_row ++ "}}; update");
    const box = popover.boxOf(h.app, .list).?;
    try t.expect(box.w > entry.frameRect(h.app.find(".c").?).w);
    try t.expectEqual(@as(i32, 300), box.x + box.w);
}

test "listwidth: the widest of many rows, as the shaped width of each row gives it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const w = h.app.find(".").?;
    h.app.ensureStyle(w);
    const desc = w.style.font;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var prng = std.Random.DefaultPrng.init(2526);
    const rand = prng.random();
    const parts = [_][]const u8{ "A", "V", "To", "fi", "W.", " ", "l", "m", "\u{e9}", "\u{5e9}\u{5dc}", "\u{6f22}", "\t", "\n", "7", "\u{1f600}", "\u{200d}", "\u{1f3fd}", "\u{fe0f}", "\u{1f468}\u{200d}\u{1f469}", "\xff", "\xc6", "\u{c6}", "\xe6\xbc", "\xf0\x9f\x98", "\u{628}\u{64a}\u{62a}", "e\u{301}", "\u{1112}\u{1161}\u{11ab}" };
    for ([_]usize{ 1, 7, 200, 1000 }) |count| {
        const rows = try a.alloc(ztcl.Value, count);
        var want: i32 = 0;
        for (rows) |*r| {
            var text: std.ArrayList(u8) = .empty;
            for (0..rand.uintLessThan(usize, 12)) |_| try text.appendSlice(a, parts[rand.uintLessThan(usize, parts.len)]);
            r.* = .{ .str = text.items };
            want = @max(want, paint.textSize(h.app, text.items, desc).w);
        }
        const got = try listwidth.widest(h.app, desc, rows, 100_000);
        try t.expectEqual(want, got);
        // The limit is the most that the result can be.
        try t.expectEqual(@min(want, 40), try listwidth.widest(h.app, desc, rows, 40));
    }
    // Many rows of the same width: wide enough, and not much wider.
    const rows = try a.alloc(ztcl.Value, 10_000);
    var want: i32 = 0;
    for (rows, 0..) |*r, i| {
        r.* = .{ .str = try std.fmt.allocPrint(a, "Item {d:0>5}", .{i}) };
        want = @max(want, paint.textSize(h.app, r.str, desc).w);
    }
    const got = try listwidth.widest(h.app, desc, rows, 100_000);
    try t.expect(got >= want and got <= want + @divTrunc(want, 20) + 1);
    // Many rows whose marks take no room of their own.
    want = 0;
    for (rows, 0..) |*r, i| {
        r.* = .{ .str = try std.fmt.allocPrint(a, "e\u{301}e\u{301}e\u{301}\u{1112}\u{1161}\u{11ab} {d:0>5}", .{i}) };
        want = @max(want, paint.textSize(h.app, r.str, desc).w);
    }
    const marks = try listwidth.widest(h.app, desc, rows, 100_000);
    try t.expect(marks >= want and marks <= want + @divTrunc(want, 20) + 1);
    // A plain row is the widest, and more than 256 others have a tab or an
    // emoji of several characters: the sum of their characters is wider.
    for ([_]struct { []const u8, []const u8 }{
        .{ "{d}\tx", "a plain row, longest" },
        .{ "\u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}\u{200d}\u{1f466} {d}", "eleven chars" },
        .{ "\u{1f44d}\u{1f3fd}\u{1f44d}\u{1f3fd} {d}", "eight chars" },
    }) |c| {
        want = 0;
        for (rows[0..300], 0..) |*r, i| {
            const cut = std.mem.indexOf(u8, c[0], "{d}").?;
            const text = try std.fmt.allocPrint(a, "{s}{d}{s}", .{ c[0][0..cut], 100 + i, c[0][cut + 3 ..] });
            r.* = .{ .str = if (i == 2) c[1] else text };
            want = @max(want, paint.textSize(h.app, r.str, desc).w);
        }
        const plain = try listwidth.widest(h.app, desc, rows[0..300], 100_000);
        try t.expect(plain >= want and plain <= want + @divTrunc(want, 20) + 1);
    }
}

test "fitLine: a line of more than 1,024 bytes, and a line with a tab, end with an ellipsis" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const w = h.app.find(".").?;
    h.app.ensureStyle(w);
    const font = paint.measureFont(h.app, w.style.font).?;
    var buf: [paint.ellipsis_max]u8 = undefined;
    var long: [4000]u8 = undefined;
    for (0..2000) |i| long[2 * i ..][0..2].* = "\u{e9}".*;
    const cut = paint.fitLine(h.app, font, &long, 100, &buf);
    try t.expect(std.mem.endsWith(u8, cut, paint.ellipsis) and std.unicode.utf8ValidateSlice(cut));
    try t.expect(paint.textSize(h.app, cut, w.style.font).w <= 100);
    const tabs = paint.fitLine(h.app, font, "a\tb\tc\td\te\tf", 100, &buf);
    try t.expect(std.mem.endsWith(u8, tabs, paint.ellipsis));
    try t.expect(paint.textSize(h.app, tabs, w.style.font).w <= 100);
}
