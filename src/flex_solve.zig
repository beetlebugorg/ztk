//! The solver of the flex layout, from section 9 of CSS Flexible Box
//! Layout Module Level 1. It has no widget and no Tcl: the sizes of the
//! items and of the container go in, and one rectangle for each item
//! comes out, in the coordinates of the content box of the container.
//!
//! The steps follow the specification. The items are sorted by `order`,
//! stable. The flex base size is the basis, or the `width` or `height` of
//! the main axis, or the requested size. The hypothetical main size is
//! the base size clamped by the min and max sizes. The items go into
//! lines: one line with `nowrap`, and with `wrap` a new line when the
//! next item and the gap do not fit. In each line the flexible lengths
//! resolve in a loop: the loop freezes the inflexible items, divides the
//! free space by the grow factors or by the shrink factors scaled by the
//! base size, clamps each item, and freezes the items of the min or the
//! max violations from the sign of the total violation. The cross size
//! of a line is its largest outer cross size, or the full cross size for
//! one line with `nowrap`. `align-content: stretch` divides the free
//! cross space between the lines. A stretched item gets the cross size of
//! its line. `justify-content`, `align-self`, and `align-content` then
//! place the items and the lines. The reverse directions and
//! `wrap-reverse` mirror an axis at the end, with the margins of the
//! mirrored axis swapped first, so that each margin stays on its side.
//! The math is in `f64`, and each edge rounds to a whole logical pixel,
//! so two neighbor items have no gap and no overlap.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Direction = enum { row, row_reverse, column, column_reverse };
pub const Wrap = enum { nowrap, wrap, wrap_reverse };
pub const Justify = enum { start, end, center, space_between, space_around, space_evenly };
/// `align-items` and `align-self`. `auto` is for `align-self` only: the
/// item uses `align-items` of its container.
pub const Align = enum { auto, start, end, center, stretch };
/// `align-content`.
pub const Content = enum { stretch, start, end, center, space_between, space_around, space_evenly };

pub const Container = struct {
    direction: Direction = .row,
    wrap: Wrap = .nowrap,
    justify: Justify = .start,
    align_items: Align = .stretch,
    align_content: Content = .stretch,
    /// The space between two lines of a row container, or between two
    /// items of a column container.
    row_gap: f64 = 0,
    /// The space between two items of a row container, or between two
    /// lines of a column container.
    column_gap: f64 = 0,
};

pub const Item = struct {
    /// The requested size of the widget: the width and the height.
    content: [2]f64,
    /// `width` and `height`. Null is `auto`.
    size: [2]?f64 = .{ null, null },
    min: [2]f64 = .{ 0, 0 },
    /// Null is `none`.
    max: [2]?f64 = .{ null, null },
    /// `flex-basis`. Null is `auto`.
    basis: ?f64 = null,
    grow: f64 = 0,
    shrink: f64 = 1,
    /// Top, right, bottom, left.
    margin: [4]f64 = .{ 0, 0, 0, 0 },
    align_self: Align = .auto,
    /// `justify-self` of a grid item: its place across its cell on the
    /// row. `auto` is the `justify-items` of the grid.
    justify_self: Align = .auto,
    order: i32 = 0,
    /// The place of a grid item on the columns and on the rows
    /// (`grid-column`, `grid-row`). The flex layout does not read it.
    place: [2]Place = .{ .{}, .{} },
};

/// One edge of the place of a grid item: a line, a span, or auto.
pub const Edge = struct {
    /// The number of a grid line from 1, or from -1 at the end of the
    /// template. 0 is no line.
    line: i16 = 0,
    /// The count of tracks of `span N`. 0 is no span.
    span: u16 = 0,
};

/// The start and the end edge of a grid item on one axis.
pub const Place = struct {
    start: Edge = .{},
    end: Edge = .{},
};

pub const Rect = struct { x: i32, y: i32, w: i32, h: i32 };

/// The state of one item during a solve.
const Work = struct {
    idx: usize,
    base: f64 = 0,
    hyp: f64 = 0,
    target: f64 = 0,
    frozen: bool = false,
    violation: f64 = 0,
    /// The margins of the main axis and of the cross axis: start, end.
    mm: [2]f64 = .{ 0, 0 },
    mc: [2]f64 = .{ 0, 0 },
    cross: f64 = 0,
    main_pos: f64 = 0,
    cross_pos: f64 = 0,
    /// 0 when the main axis is the width, 1 when it is the height.
    axis_main: usize = 0,
};

const Line = struct { start: usize, end: usize, cross: f64 = 0, pos: f64 = 0 };

fn mainAxis(d: Direction) usize {
    return if (d == .row or d == .row_reverse) 0 else 1;
}

fn clampSize(v: f64, min: f64, max: ?f64) f64 {
    var x = v;
    if (max) |m| x = @min(x, m);
    return @max(x, @max(min, 0));
}

fn gaps(c: Container) [2]f64 {
    // The gap between items on the main axis, and between lines.
    return if (mainAxis(c.direction) == 0) .{ c.column_gap, c.row_gap } else .{ c.row_gap, c.column_gap };
}

fn setup(c: Container, it: Item, idx: usize) Work {
    const m = mainAxis(c.direction);
    const x = 1 - m;
    var w: Work = .{ .idx = idx, .axis_main = m };
    // Top, right, bottom, left: the start and the end of each axis.
    const row_m = [2]f64{ it.margin[3], it.margin[1] };
    const col_m = [2]f64{ it.margin[0], it.margin[2] };
    w.mm = if (m == 0) row_m else col_m;
    w.mc = if (m == 0) col_m else row_m;
    if (c.direction == .row_reverse or c.direction == .column_reverse) std.mem.swap(f64, &w.mm[0], &w.mm[1]);
    if (c.wrap == .wrap_reverse) std.mem.swap(f64, &w.mc[0], &w.mc[1]);
    w.base = @max(it.basis orelse (it.size[m] orelse it.content[m]), 0);
    w.hyp = clampSize(w.base, it.min[m], it.max[m]);
    w.cross = clampSize(it.size[x] orelse it.content[x], it.min[x], it.max[x]);
    return w;
}

fn outerMain(w: *const Work, size: f64) f64 {
    return size + w.mm[0] + w.mm[1];
}

/// The size of the content box that puts each item on one line at its
/// hypothetical size: the width and the height.
pub fn measure(c: Container, items: []const Item) [2]f64 {
    const m = mainAxis(c.direction);
    var main: f64 = 0;
    var cross: f64 = 0;
    for (items, 0..) |it, i| {
        const w = setup(c, it, i);
        main += outerMain(&w, w.hyp);
        cross = @max(cross, w.cross + w.mc[0] + w.mc[1]);
    }
    if (items.len > 1) main += gaps(c)[0] * @as(f64, @floatFromInt(items.len - 1));
    var out: [2]f64 = undefined;
    out[m] = main;
    out[1 - m] = cross;
    return out;
}

fn orderLess(items: []const Item, a: Work, b: Work) bool {
    return items[a.idx].order < items[b.idx].order;
}

/// Section 9.7: the used main sizes of the items of one line.
fn resolve(items: []const Item, ws: []Work, avail: f64, grow_dir: ?bool) void {
    var sum_hyp: f64 = 0;
    for (ws) |*w| sum_hyp += outerMain(w, w.hyp);
    const grow = grow_dir orelse (sum_hyp < avail);
    for (ws) |*w| {
        const it = items[w.idx];
        const factor = if (grow) it.grow else it.shrink;
        w.target = w.base;
        w.frozen = factor == 0 or (grow and w.base > w.hyp) or (!grow and w.base < w.hyp);
        if (w.frozen) w.target = w.hyp;
    }
    var initial = avail;
    for (ws) |*w| initial -= outerMain(w, if (w.frozen) w.target else w.base);
    // Each pass freezes one item or more, so the loop ends.
    var pass: usize = 0;
    while (pass <= ws.len) : (pass += 1) {
        var all = true;
        for (ws) |*w| all = all and w.frozen;
        if (all) break;
        var remaining = avail;
        var sum_f: f64 = 0;
        var sum_scaled: f64 = 0;
        for (ws) |*w| {
            const it = items[w.idx];
            if (w.frozen) {
                remaining -= outerMain(w, w.target);
            } else {
                remaining -= outerMain(w, w.base);
                sum_f += if (grow) it.grow else it.shrink;
                sum_scaled += it.shrink * w.base;
            }
        }
        if (sum_f < 1) {
            const part = initial * sum_f;
            if (@abs(part) < @abs(remaining)) remaining = part;
        }
        var total: f64 = 0;
        for (ws) |*w| {
            if (w.frozen) continue;
            const it = items[w.idx];
            if (remaining != 0) {
                if (grow) {
                    w.target = w.base + remaining * it.grow / sum_f;
                } else if (sum_scaled > 0) {
                    w.target = w.base + remaining * (it.shrink * w.base) / sum_scaled;
                } else w.target = w.base;
            } else w.target = w.base;
            const clamped = clampSize(w.target, it.min[w.axis_main], it.max[w.axis_main]);
            w.violation = clamped - w.target;
            total += w.violation;
            w.target = clamped;
        }
        for (ws) |*w| {
            if (w.frozen) continue;
            if (total == 0 or (total > 0 and w.violation > 0) or (total < 0 and w.violation < 0)) w.frozen = true;
        }
    }
}

/// The offset of the first box and the space between two boxes for a
/// distribution of `free` over `n` boxes.
fn distribute(j: Justify, free: f64, n: usize) [2]f64 {
    const k: f64 = @floatFromInt(n);
    return switch (j) {
        .start => .{ 0, 0 },
        .end => .{ free, 0 },
        .center => .{ free / 2, 0 },
        .space_between => if (free > 0 and n > 1) .{ 0, free / (k - 1) } else .{ 0, 0 },
        .space_around => if (free > 0) .{ free / k / 2, free / k } else .{ free / 2, 0 },
        .space_evenly => if (free > 0) .{ free / (k + 1), free / (k + 1) } else .{ free / 2, 0 },
    };
}

fn edge(v: f64) i32 {
    const v_r = @round(v);
    if (!(v_r > -1e9)) return -1_000_000_000;
    if (v_r > 1e9) return 1_000_000_000;
    return @intFromFloat(v_r);
}

/// The memory of a solve. A container keeps one and reuses it, so a
/// solve of the same items allocates nothing.
pub const Scratch = struct {
    works: std.ArrayListUnmanaged(Work) = .empty,
    lines: std.ArrayListUnmanaged(Line) = .empty,

    pub fn deinit(s: *Scratch, gpa: std.mem.Allocator) void {
        s.works.deinit(gpa);
        s.lines.deinit(gpa);
    }
};

/// Sets up the work of each item in the order of `order`, and puts the
/// items into lines at the main size `avail_main` (section 9.3).
fn collect(gpa: std.mem.Allocator, scratch: *Scratch, c: Container, items: []const Item, avail_main: f64) std.mem.Allocator.Error!void {
    const g = gaps(c);
    try scratch.works.resize(gpa, items.len);
    const ws = scratch.works.items;
    for (ws, items, 0..) |*w, it, i| {
        w.* = setup(c, it, i);
    }
    std.sort.insertion(Work, ws, items, orderLess);
    const lines = &scratch.lines;
    lines.clearRetainingCapacity();
    var start: usize = 0;
    var used: f64 = 0;
    for (ws, 0..) |*w, i| {
        const outer = outerMain(w, w.hyp);
        if (c.wrap != .nowrap and i > start and used + g[0] + outer > avail_main) {
            try lines.append(gpa, .{ .start = start, .end = i });
            start = i;
            used = 0;
        }
        used += (if (i > start) g[0] else 0) + outer;
    }
    try lines.append(gpa, .{ .start = start, .end = ws.len });
}

/// The cross size of the content box at the main size `avail_main`: the
/// cross sizes of the lines and the gaps between them. With `nowrap` it is
/// the cross size of `measure`. A container that wraps asks for it when it
/// knows its main size, so that its height follows its lines.
pub fn crossAt(gpa: std.mem.Allocator, scratch: *Scratch, c: Container, items: []const Item, avail_main: f64) std.mem.Allocator.Error!f64 {
    if (items.len == 0) return 0;
    try collect(gpa, scratch, c, items, avail_main);
    const ws = scratch.works.items;
    const lines = scratch.lines.items;
    var sum = gaps(c)[1] * @as(f64, @floatFromInt(lines.len - 1));
    for (lines) |ln| {
        var cross: f64 = 0;
        for (ws[ln.start..ln.end]) |*w| cross = @max(cross, w.cross + w.mc[0] + w.mc[1]);
        sum += cross;
    }
    return sum;
}

/// Lays out the items in a content box of `avail` (the width and the
/// height). `out` has one rectangle for each item, in the order of
/// `items`.
pub fn arrange(gpa: std.mem.Allocator, scratch: *Scratch, c: Container, items: []const Item, avail: [2]f64, out: []Rect) std.mem.Allocator.Error!void {
    std.debug.assert(out.len == items.len);
    if (items.len == 0) return;
    const m = mainAxis(c.direction);
    const x = 1 - m;
    const g = gaps(c);
    try collect(gpa, scratch, c, items, avail[m]);
    const ws = scratch.works.items;
    const lines = &scratch.lines;

    for (lines.items) |*ln| {
        const row = ws[ln.start..ln.end];
        const gap_sum = g[0] * @as(f64, @floatFromInt(row.len - 1));
        resolve(items, row, avail[m] - gap_sum, null);
        for (row) |*w| ln.cross = @max(ln.cross, w.cross + w.mc[0] + w.mc[1]);
    }

    // Section 9.4: the cross size of each line.
    const n_lines = lines.items.len;
    const line_gaps = g[1] * @as(f64, @floatFromInt(n_lines - 1));
    if (c.wrap == .nowrap) {
        lines.items[0].cross = avail[x];
    } else if (c.align_content == .stretch) {
        var sum: f64 = line_gaps;
        for (lines.items) |ln| sum += ln.cross;
        const free = avail[x] - sum;
        if (free > 0) for (lines.items) |*ln| {
            ln.cross += free / @as(f64, @floatFromInt(n_lines));
        };
    }

    // Section 9.6: the lines in the cross axis.
    var sum_cross: f64 = line_gaps;
    for (lines.items) |ln| sum_cross += ln.cross;
    const content_j: Justify = switch (c.align_content) {
        .stretch, .start => .start,
        .end => .end,
        .center => .center,
        .space_between => .space_between,
        .space_around => .space_around,
        .space_evenly => .space_evenly,
    };
    const lc = distribute(content_j, avail[x] - sum_cross, n_lines);
    var cpos = lc[0];
    for (lines.items) |*ln| {
        ln.pos = cpos;
        cpos += ln.cross + g[1] + lc[1];
    }

    for (lines.items) |ln| {
        const row = ws[ln.start..ln.end];
        // Section 9.5: the main axis.
        var free = avail[m] - g[0] * @as(f64, @floatFromInt(row.len - 1));
        for (row) |*w| free -= outerMain(w, w.target);
        const d = distribute(c.justify, free, row.len);
        var pos = d[0];
        for (row) |*w| {
            pos += w.mm[0];
            w.main_pos = pos;
            pos += w.target + w.mm[1] + g[0] + d[1];
            // Section 9.4, step 11, and section 9.6: the cross axis.
            const it = items[w.idx];
            const al = if (it.align_self == .auto) c.align_items else it.align_self;
            const room = ln.cross - w.mc[0] - w.mc[1];
            if (al == .stretch and it.size[x] == null) w.cross = clampSize(room, it.min[x], it.max[x]);
            w.cross_pos = ln.pos + w.mc[0] + switch (al) {
                .start, .stretch, .auto => 0,
                .end => room - w.cross,
                .center => (room - w.cross) / 2,
            };
        }
    }

    const rev_main = c.direction == .row_reverse or c.direction == .column_reverse;
    for (ws) |*w| {
        var mp = w.main_pos;
        var cp = w.cross_pos;
        if (rev_main) mp = avail[m] - mp - w.target;
        if (c.wrap == .wrap_reverse) cp = avail[x] - cp - w.cross;
        var lo: [2]f64 = undefined;
        var hi: [2]f64 = undefined;
        lo[m] = mp;
        hi[m] = mp + w.target;
        lo[x] = cp;
        hi[x] = cp + w.cross;
        const x0 = edge(lo[0]);
        const y0 = edge(lo[1]);
        out[w.idx] = .{ .x = x0, .y = y0, .w = edge(hi[0]) - x0, .h = edge(hi[1]) - y0 };
    }
}

// ---- Tests ----

const t = std.testing;

const Case = struct {
    name: []const u8,
    c: Container = .{},
    avail: [2]f64,
    items: []const Item,
    want: []const Rect,
};

fn r(x0: i32, y0: i32, w: i32, h: i32) Rect {
    return .{ .x = x0, .y = y0, .w = w, .h = h };
}

fn sz(w: f64, h: f64) Item {
    return .{ .content = .{ w, h } };
}

fn with(base: Item, comptime field: []const u8, v: anytype) Item {
    var i = base;
    @field(i, field) = v;
    return i;
}

const cases = [_]Case{
    .{ .name = "row, start, stretch", .avail = .{ 200, 40 }, .items = &.{ sz(50, 20), sz(30, 10) }, .want = &.{ r(0, 0, 50, 40), r(50, 0, 30, 40) } },
    // Section 7.1: `flex: 1` and `flex: 2` share the space 1 to 2.
    .{ .name = "grow by factor", .avail = .{ 400, 10 }, .items = &.{ with(with(sz(0, 10), "grow", 1), "basis", 0), with(with(sz(0, 10), "grow", 2), "basis", 0), with(with(sz(0, 10), "grow", 1), "basis", 0) }, .want = &.{ r(0, 0, 100, 10), r(100, 0, 200, 10), r(300, 0, 100, 10) } },
    // Section 9.7: the shrink factor is scaled by the base size.
    .{ .name = "shrink by scaled factor", .avail = .{ 150, 10 }, .items = &.{ sz(200, 10), sz(100, 10) }, .want = &.{ r(0, 0, 100, 10), r(100, 0, 50, 10) } },
    .{ .name = "shrink with a min violation", .avail = .{ 300, 10 }, .items = &.{ with(sz(200, 10), "min", [2]f64{ 180, 0 }), sz(200, 10) }, .want = &.{ r(0, 0, 180, 10), r(180, 0, 120, 10) } },
    .{ .name = "grow with a max violation", .avail = .{ 300, 10 }, .items = &.{ with(with(sz(0, 10), "grow", 1), "max", [2]?f64{ 50, null }), with(sz(0, 10), "grow", 1) }, .want = &.{ r(0, 0, 50, 10), r(50, 0, 250, 10) } },
    .{ .name = "grow factors under 1", .avail = .{ 400, 10 }, .items = &.{ with(sz(0, 10), "grow", 0.25), with(sz(0, 10), "grow", 0.25) }, .want = &.{ r(0, 0, 100, 10), r(100, 0, 100, 10) } },
    .{ .name = "no shrink overflows", .avail = .{ 150, 10 }, .items = &.{ with(sz(100, 10), "shrink", 0), with(sz(100, 10), "shrink", 0) }, .want = &.{ r(0, 0, 100, 10), r(100, 0, 100, 10) } },
    .{ .name = "gap", .c = .{ .column_gap = 10 }, .avail = .{ 300, 10 }, .items = &.{ sz(50, 10), sz(50, 10), sz(50, 10) }, .want = &.{ r(0, 0, 50, 10), r(60, 0, 50, 10), r(120, 0, 50, 10) } },
    .{ .name = "gap with grow", .c = .{ .column_gap = 20 }, .avail = .{ 220, 10 }, .items = &.{ with(sz(0, 10), "grow", 1), with(sz(0, 10), "grow", 1) }, .want = &.{ r(0, 0, 100, 10), r(120, 0, 100, 10) } },
    .{ .name = "justify end", .c = .{ .justify = .end }, .avail = .{ 200, 10 }, .items = &.{ sz(50, 10), sz(50, 10) }, .want = &.{ r(100, 0, 50, 10), r(150, 0, 50, 10) } },
    .{ .name = "justify center", .c = .{ .justify = .center }, .avail = .{ 200, 10 }, .items = &.{ sz(50, 10), sz(50, 10) }, .want = &.{ r(50, 0, 50, 10), r(100, 0, 50, 10) } },
    .{ .name = "justify space-between", .c = .{ .justify = .space_between }, .avail = .{ 200, 10 }, .items = &.{ sz(50, 10), sz(50, 10) }, .want = &.{ r(0, 0, 50, 10), r(150, 0, 50, 10) } },
    .{ .name = "justify space-around", .c = .{ .justify = .space_around }, .avail = .{ 200, 10 }, .items = &.{ sz(50, 10), sz(50, 10) }, .want = &.{ r(25, 0, 50, 10), r(125, 0, 50, 10) } },
    .{ .name = "justify space-evenly rounds edges", .c = .{ .justify = .space_evenly }, .avail = .{ 200, 10 }, .items = &.{ sz(50, 10), sz(50, 10) }, .want = &.{ r(33, 0, 50, 10), r(117, 0, 50, 10) } },
    .{ .name = "space-between with one item is start", .c = .{ .justify = .space_between }, .avail = .{ 200, 10 }, .items = &.{sz(50, 10)}, .want = &.{r(0, 0, 50, 10)} },
    .{ .name = "space-around with overflow is center", .c = .{ .justify = .space_around }, .avail = .{ 100, 10 }, .items = &.{ with(sz(80, 10), "shrink", 0), with(sz(80, 10), "shrink", 0) }, .want = &.{ r(-30, 0, 80, 10), r(50, 0, 80, 10) } },
    .{ .name = "align-items center", .c = .{ .align_items = .center }, .avail = .{ 100, 40 }, .items = &.{ sz(10, 10), sz(10, 20) }, .want = &.{ r(0, 15, 10, 10), r(10, 10, 10, 20) } },
    .{ .name = "align-items end", .c = .{ .align_items = .end }, .avail = .{ 100, 40 }, .items = &.{ sz(10, 10), sz(10, 20) }, .want = &.{ r(0, 30, 10, 10), r(10, 20, 10, 20) } },
    .{ .name = "align-self over align-items", .c = .{ .align_items = .start }, .avail = .{ 100, 40 }, .items = &.{ sz(10, 10), with(sz(10, 20), "align_self", Align.stretch) }, .want = &.{ r(0, 0, 10, 10), r(10, 0, 10, 40) } },
    .{ .name = "stretch stops at max", .avail = .{ 100, 40 }, .items = &.{with(sz(10, 10), "max", [2]?f64{ null, 25 })}, .want = &.{r(0, 0, 10, 25)} },
    .{ .name = "a cross size stops stretch", .avail = .{ 100, 40 }, .items = &.{with(sz(10, 10), "size", [2]?f64{ null, 12 })}, .want = &.{r(0, 0, 10, 12)} },
    .{ .name = "margins", .c = .{ .align_items = .start }, .avail = .{ 100, 40 }, .items = &.{ with(sz(20, 10), "margin", [4]f64{ 5, 10, 5, 10 }), sz(10, 10) }, .want = &.{ r(10, 5, 20, 10), r(40, 0, 10, 10) } },
    .{ .name = "wrap, align-content stretch", .c = .{ .wrap = .wrap }, .avail = .{ 150, 100 }, .items = &.{ sz(60, 20), sz(60, 20), sz(60, 20) }, .want = &.{ r(0, 0, 60, 50), r(60, 0, 60, 50), r(0, 50, 60, 50) } },
    .{ .name = "wrap, align-content start, gaps", .c = .{ .wrap = .wrap, .align_content = .start, .row_gap = 5, .column_gap = 10 }, .avail = .{ 150, 100 }, .items = &.{ sz(60, 20), sz(60, 20), sz(60, 20) }, .want = &.{ r(0, 0, 60, 20), r(70, 0, 60, 20), r(0, 25, 60, 20) } },
    .{ .name = "wrap, grow in each line", .c = .{ .wrap = .wrap, .align_content = .start }, .avail = .{ 150, 100 }, .items = &.{ with(sz(60, 20), "grow", 1), with(sz(60, 20), "grow", 1), with(sz(60, 20), "grow", 1) }, .want = &.{ r(0, 0, 75, 20), r(75, 0, 75, 20), r(0, 20, 150, 20) } },
    .{ .name = "wrap-reverse", .c = .{ .wrap = .wrap_reverse, .align_content = .start }, .avail = .{ 150, 100 }, .items = &.{ sz(60, 20), sz(60, 20), sz(60, 20) }, .want = &.{ r(0, 80, 60, 20), r(60, 80, 60, 20), r(0, 60, 60, 20) } },
    .{ .name = "align-content center", .c = .{ .wrap = .wrap, .align_content = .center }, .avail = .{ 100, 100 }, .items = &.{ sz(60, 20), sz(60, 20) }, .want = &.{ r(0, 30, 60, 20), r(0, 50, 60, 20) } },
    .{ .name = "order", .avail = .{ 100, 10 }, .items = &.{ with(sz(10, 10), "order", 2), with(sz(20, 10), "order", 1), with(sz(30, 10), "order", 2) }, .want = &.{ r(20, 0, 10, 10), r(0, 0, 20, 10), r(30, 0, 30, 10) } },
    .{ .name = "column", .c = .{ .direction = .column }, .avail = .{ 100, 100 }, .items = &.{ sz(40, 20), sz(50, 30) }, .want = &.{ r(0, 0, 100, 20), r(0, 20, 100, 30) } },
    .{ .name = "column, grow, gap", .c = .{ .direction = .column, .row_gap = 10, .align_items = .center }, .avail = .{ 100, 100 }, .items = &.{ sz(40, 20), with(sz(50, 30), "grow", 1) }, .want = &.{ r(30, 0, 40, 20), r(25, 30, 50, 70) } },
    .{ .name = "row-reverse with a margin", .c = .{ .direction = .row_reverse, .align_items = .start }, .avail = .{ 200, 10 }, .items = &.{ with(sz(50, 10), "margin", [4]f64{ 0, 5, 0, 0 }), sz(50, 10) }, .want = &.{ r(145, 0, 50, 10), r(95, 0, 50, 10) } },
    .{ .name = "column-reverse", .c = .{ .direction = .column_reverse }, .avail = .{ 10, 100 }, .items = &.{ sz(10, 20), sz(10, 30) }, .want = &.{ r(0, 80, 10, 20), r(0, 50, 10, 30) } },
    .{ .name = "basis over content, width over content", .c = .{ .align_items = .start }, .avail = .{ 400, 10 }, .items = &.{ with(sz(10, 10), "basis", 70), with(sz(10, 10), "size", [2]?f64{ 40, null }) }, .want = &.{ r(0, 0, 70, 10), r(70, 0, 40, 10) } },
    .{ .name = "a min over the basis", .avail = .{ 400, 10 }, .items = &.{with(with(sz(10, 10), "basis", 5), "min", [2]f64{ 30, 0 })}, .want = &.{r(0, 0, 30, 10)} },
};

test "flex_solve: the table of layouts" {
    for (cases) |cs| {
        var out: [8]Rect = undefined;
        var sc: Scratch = .{};
        defer sc.deinit(t.allocator);
        try arrange(t.allocator, &sc, cs.c, cs.items, cs.avail, out[0..cs.items.len]);
        for (cs.want, out[0..cs.items.len], 0..) |want, got, i| {
            if (!std.meta.eql(want, got)) {
                std.debug.print("case \"{s}\", item {d}: want {any}, got {any}\n", .{ cs.name, i, want, got });
                return error.TestUnexpectedResult;
            }
        }
    }
}

test "flex_solve: measure is one line at the hypothetical sizes" {
    const items = [_]Item{ with(sz(50, 20), "margin", [4]f64{ 5, 5, 5, 5 }), sz(30, 40) };
    try t.expectEqual([2]f64{ 100, 40 }, measure(.{ .column_gap = 10 }, &items));
    try t.expectEqual([2]f64{ 60, 80 }, measure(.{ .direction = .column, .row_gap = 10, .wrap = .wrap }, &items));
    try t.expectEqual([2]f64{ 0, 0 }, measure(.{}, &.{}));
}

test "flex_solve: crossAt is the height of the lines at a width" {
    var s: Scratch = .{};
    defer s.deinit(t.allocator);
    const items = [_]Item{ sz(56, 17), sz(56, 17), sz(56, 20), sz(56, 17) };
    const c: Container = .{ .wrap = .wrap, .row_gap = 2 };
    // Three items fit in 200: lines of 20 and 17, and one gap.
    try t.expectEqual(@as(f64, 39), try crossAt(t.allocator, &s, c, &items, 200));
    try t.expectEqual(@as(f64, 17 + 17 + 20 + 17 + 3 * 2), try crossAt(t.allocator, &s, c, &items, 60));
    try t.expectEqual(@as(f64, 20), try crossAt(t.allocator, &s, .{}, &items, 60));
    // A column container: the main size is the height.
    const col: Container = .{ .direction = .column, .wrap = .wrap };
    try t.expectEqual(@as(f64, 112), try crossAt(t.allocator, &s, col, &items, 40));
}

test "flex_solve: the edges of a fraction meet" {
    var items: [3]Item = undefined;
    for (&items) |*i| i.* = with(sz(0, 10), "grow", 1);
    var out: [3]Rect = undefined;
    var sc: Scratch = .{};
    defer sc.deinit(t.allocator);
    try arrange(t.allocator, &sc, .{}, &items, .{ 100, 10 }, &out);
    try t.expectEqual(@as(i32, 0), out[0].x);
    try t.expectEqual(out[0].x + out[0].w, out[1].x);
    try t.expectEqual(out[1].x + out[1].w, out[2].x);
    try t.expectEqual(@as(i32, 100), out[2].x + out[2].w);
}

test "flex_solve: a second solve of the same items allocates nothing" {
    var sc: Scratch = .{};
    defer sc.deinit(t.allocator);
    const items = [_]Item{ sz(60, 20), sz(60, 20), sz(60, 20) };
    var out: [3]Rect = undefined;
    try arrange(t.allocator, &sc, .{ .wrap = .wrap }, &items, .{ 150, 100 }, &out);
    var failing = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = 0 });
    try arrange(failing.allocator(), &sc, .{ .wrap = .wrap }, &items, .{ 130, 90 }, &out);
    try t.expectEqual(@as(usize, 0), failing.allocations);
}

test "flex_solve: large and odd numbers stay in range" {
    const items = [_]Item{ with(sz(1e300, 1e300), "grow", 1e300), with(sz(0, 0), "shrink", 0), with(sz(std.math.inf(f64), 5), "margin", [4]f64{ -1e9, 0, 0, 0 }) };
    var out: [3]Rect = undefined;
    var sc: Scratch = .{};
    defer sc.deinit(t.allocator);
    try arrange(t.allocator, &sc, .{ .wrap = .wrap, .justify = .space_evenly }, &items, .{ 100, 100 }, &out);
}
