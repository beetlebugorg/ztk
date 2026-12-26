//! The math of the CSS grid layout of ztk (`display: grid`), a subset of
//! CSS Grid: the tracks of `grid-template-columns` and
//! `grid-template-rows` in pixels, in percent, in `fr`, and `auto`, the
//! gaps, and the place of each item by `grid-column` and `grid-row`.
//!
//! The place of an item on an axis has a start and an end edge. An edge
//! is a line number (from 1, or from -1 at the end of the template), a
//! `span N`, or auto. `resolve` turns the two edges into a start track
//! and a count of tracks, or into an automatic place with a span. The
//! placement follows the CSS steps in the sparse mode of
//! `grid-auto-flow: row`: first the items with a line on both axes,
//! then the items with a line on the rows, each at the first free
//! columns of its rows, with more columns when they are full, then the other items in the order of `order`
//! and of the list. A cursor goes along the rows from the place of the
//! last item, and an item goes into the first cells that are free. An
//! item with a line on the columns moves the cursor to that column, and
//! to the next row when the column is before the cursor. A grid of
//! booleans keeps the cells that items have. `grid-auto-flow: column`
//! runs the same steps with the axes traded, and `dense` starts the
//! cursor at the first cell for each item. The columns are the
//! columns of the template, or more when an item has a line or a span
//! past them. The rows grow as the items need. A line before the first
//! line goes to the first line.
//!
//! The solver sizes the tracks of each axis on their own. A track in
//! pixels has its size. A track in percent takes its part of the
//! available size. With no available size (the measure) it is `auto`.
//! An `auto` track has the largest contribution of its items of one
//! track: the size of the item (or its content size) with its margins.
//! The `fr` tracks share the space that is left after the other tracks
//! and the gaps. An `fr` track never gets less than the contribution of
//! its items: the loop removes such a track from the share at its
//! contribution, and shares the rest again. With no available size, one
//! `fr` gets the largest contribution of an item for each `fr` of its
//! track. When the axis has no `fr` track and space is left, the `auto`
//! tracks grow by equal parts, as `align-content: normal` stretches them
//! in CSS. The tracks after the tracks of the template are `auto`. An
//! item of more than one track adds the rest of its contribution to the
//! `auto` tracks of its span, in equal parts, after the other items.
//!
//! An item fills its cells less its margins (`justify-items` and
//! `align-items` of `stretch`), unless it has a size. On the y axis,
//! `align-items` or `align-self` of `start`, `center`, and `end` place
//! an item at its content height.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const flex = @import("flex_solve.zig");

pub const Item = flex.Item;
pub const Rect = flex.Rect;
pub const Edge = flex.Edge;
pub const Place = flex.Place;

/// One track of a template.
pub const Track = struct {
    kind: Kind = .auto,
    /// Pixels, a fraction of the available size (0.5 for 50%), or the
    /// count of `fr`.
    v: f64 = 0,
    /// The first part of `minmax(MIN, MAX)`, with `kind` and `v` as MAX.
    /// Null for a track of one size.
    min: ?Min = null,
    /// `fit-content(MAX)`: the track grows with its items up to MAX,
    /// with `min` as `auto`, and takes no share of the free space.
    fit: bool = false,

    pub const Kind = enum { px, pct, fr, auto };

    /// The size of a minimum: pixels, a fraction, or `auto`.
    pub const Min = struct {
        kind: Kind = .auto,
        v: f64 = 0,
    };
};

/// The most tracks of a template.
pub const max_tracks = 16;

/// The tracks of one axis of a template.
pub const Tracks = struct {
    len: u8 = 0,
    t: [max_tracks]Track = @splat(.{}),

    pub fn slice(ts: *const Tracks) []const Track {
        return ts.t[0..ts.len];
    }
};

pub const Container = struct {
    columns: Tracks = .{},
    rows: Tracks = .{},
    /// `grid-auto-columns` and `grid-auto-rows`: the tracks past the
    /// template, in turn. None is `auto`.
    auto_columns: Tracks = .{},
    auto_rows: Tracks = .{},
    row_gap: f64 = 0,
    column_gap: f64 = 0,
    align_items: flex.Align = .stretch,
    /// `justify-items`: the place of the items across their cells on
    /// the row.
    justify_items: flex.Align = .stretch,
    /// `grid-auto-flow`: `column` fills the columns, and `dense` puts
    /// each automatic item in the first free cells from the start.
    flow_column: bool = false,
    dense: bool = false,
};

/// The most tracks on one axis, with the tracks past the template.
pub const max_lines = 1000;

/// The place of an item on one axis after `resolve`: a start track, or
/// null for an automatic place, and the count of tracks.
pub const Span = struct {
    start: ?usize = null,
    n: usize = 1,
};

/// The start track and the span of an item on an axis with `count`
/// tracks in its template.
/// An item that ends past `max_lines` is cut there.
pub fn resolve(p: Place, count: usize) Span {
    const r = resolveLines(p, count);
    const start = @min(r.start orelse return .{ .n = @min(r.n, max_lines) }, max_lines - 1);
    return .{ .start = start, .n = @min(r.n, max_lines - start) };
}

fn resolveLines(p: Place, count: usize) Span {
    const ln = struct {
        fn f(l: i16, c: usize) usize {
            const lines: i32 = @intCast(c + 1);
            const i: i32 = if (l > 0) l - 1 else lines + l;
            return @intCast(std.math.clamp(i, 0, max_lines));
        }
    }.f;
    const s = p.start;
    const e = p.end;
    if (s.line != 0 and e.line != 0) {
        const a = ln(s.line, count);
        const b = ln(e.line, count);
        if (a == b) return .{ .start = a, .n = 1 };
        return .{ .start = @min(a, b), .n = @max(a, b) - @min(a, b) };
    }
    if (s.line != 0) return .{ .start = ln(s.line, count), .n = @max(e.span, 1) };
    if (e.line != 0) {
        const b = ln(e.line, count);
        const n: usize = @max(s.span, 1);
        return .{ .start = b -| n, .n = @min(n, @max(b, 1)) };
    }
    return .{ .n = @max(s.span, e.span, 1) };
}

/// The cells that items have: `cols` booleans for each row.
const Cells = struct {
    used: *std.ArrayListUnmanaged(bool),
    cols: usize,

    fn rows(g: Cells) usize {
        return g.used.items.len / g.cols;
    }

    fn free(g: Cells, r: usize, c: usize, h: usize, w: usize) bool {
        return c + w <= g.cols and g.clear(r, c, h, w);
    }

    /// True when no item has one of the cells. The cells past the last
    /// column are clear.
    fn clear(g: Cells, r: usize, c: usize, h: usize, w: usize) bool {
        for (r..r + h) |y| {
            if (y >= g.rows()) break;
            for (c..@max(@min(c + w, g.cols), c)) |x| if (g.used.items[y * g.cols + x]) return false;
        }
        return true;
    }

    /// Adds columns at the end, up to `cols`.
    fn widen(g: *Cells, gpa: std.mem.Allocator, cols: usize) !void {
        const old = g.cols;
        const n = g.rows();
        try g.used.resize(gpa, n * cols);
        var y = n;
        while (y > 0) {
            y -= 1;
            const to = g.used.items[y * cols ..][0..cols];
            @memmove(to[0..old], g.used.items[y * old ..][0..old]);
            @memset(to[old..], false);
        }
        g.cols = cols;
    }

    fn take(g: Cells, gpa: std.mem.Allocator, r: usize, c: usize, h: usize, w: usize) !void {
        const need = (r + h) * g.cols;
        if (g.used.items.len < need) {
            const old = g.used.items.len;
            try g.used.resize(gpa, need);
            @memset(g.used.items[old..], false);
        }
        for (r..r + h) |y| for (c..c + w) |x| {
            g.used.items[y * g.cols + x] = true;
        };
    }
};

/// The items in the order of placement: by `order`, then by the list.
fn placeItems(items: []const Item, slot: []usize) void {
    for (slot, 0..) |*s, i| s.* = i;
    std.sort.insertion(usize, slot, items, struct {
        fn lt(it: []const Item, a: usize, b: usize) bool {
            if (it[a].order != it[b].order) return it[a].order < it[b].order;
            return a < b;
        }
    }.lt);
}

/// The contribution of an item to a track of the axis: its size, or its
/// content size, inside its min and max, with its margins.
fn contribution(it: Item, a: usize) f64 {
    var s = it.size[a] orelse it.content[a];
    if (it.max[a]) |m| s = @min(s, m);
    s = @max(s, it.min[a]);
    const m = if (a == 0) it.margin[1] + it.margin[3] else it.margin[0] + it.margin[2];
    return @max(s + m, 0);
}

/// The track `k` of an axis: the track of the template, or a track of
/// `grid-auto-*` in turn, or `auto`.
fn trackOf(tracks: []const Track, autos: []const Track, k: usize) Track {
    if (k < tracks.len) return tracks[k];
    if (autos.len == 0) return .{};
    return autos[(k - tracks.len) % autos.len];
}

/// A size of `kind` and `v` in pixels: null for `auto`, or for a percent
/// with no available size.
fn fixedSize(kind: Track.Kind, v: f64, avail: ?f64) ?f64 {
    return switch (kind) {
        .px => v,
        .pct => if (avail) |av| v * av else null,
        else => null,
    };
}

/// True when the track grows with its items: `auto`, a percent with no
/// available size, or a `minmax()` with a maximum other than `fr`.
fn grows(t: Track, avail: ?f64) bool {
    if (t.kind == .fr) return false;
    return t.min != null or fixedSize(t.kind, t.v, avail) == null;
}

/// True when the track takes a share of the free space: a track that
/// grows, but not `fit-content()`.
fn stretches(t: Track, avail: ?f64) bool {
    return !t.fit and grows(t, avail);
}

/// The largest size of a track: the maximum of a `minmax()`, or no limit.
fn limit(t: Track, avail: ?f64) f64 {
    if (t.min == null) return std.math.inf(f64);
    return fixedSize(t.kind, t.v, avail) orelse std.math.inf(f64);
}

/// Sizes the tracks of one axis into `out`. `ts[k]` is the track k.
/// `cell[i]` is the first track of item i on the axis, and `span[i]` its
/// count of tracks. `avail` is null in the measure. `frozen` is memory
/// of the length of `out`.
fn sizeTracks(ts: []const Track, out: []f64, frozen: []bool, items: []const Item, cell: []const usize, span: []const usize, a: usize, avail: ?f64, gap: f64) void {
    sizeOne(ts, out, frozen, items, cell, span, a, avail, gap);
    // An item of more than one track adds the rest of its contribution
    // to the tracks of its span that grow.
    for (items, cell, span) |it, k, n| {
        if (n < 2) continue;
        const got = total(out[k .. k + n], gap);
        const rest = contribution(it, a) - got;
        if (rest <= 0) continue;
        var count: usize = 0;
        for (ts[k .. k + n]) |t| {
            if (grows(t, avail)) count += 1;
        }
        if (count == 0) continue;
        const add = rest / @as(f64, @floatFromInt(count));
        for (ts[k .. k + n], out[k .. k + n]) |t, *o| {
            if (grows(t, avail)) o.* = @min(o.* + add, @max(limit(t, avail), o.*));
        }
    }
}

fn sizeOne(ts: []const Track, out: []f64, frozen: []bool, items: []const Item, cell: []const usize, span: []const usize, a: usize, avail: ?f64, gap: f64) void {
    // The contribution of the items of one track.
    for (out) |*o| o.* = 0;
    for (items, cell, span) |it, k, w| {
        if (w == 1) out[k] = @max(out[k], contribution(it, a));
    }
    // The base size of each track, and the floor of each fr track.
    var fixed: f64 = gap * @as(f64, @floatFromInt(if (out.len > 0) out.len - 1 else 0));
    var fr_sum: f64 = 0;
    for (ts, out, frozen) |t, *o, *fz| {
        const lo: f64 = if (t.min) |m| fixedSize(m.kind, m.v, avail) orelse o.* else o.*;
        fz.* = false;
        if (t.kind == .fr) {
            // The floor waits in `o` until the share.
            o.* = lo;
            fr_sum += t.v;
            continue;
        }
        if (t.min == null) {
            if (fixedSize(t.kind, t.v, avail)) |x| o.* = x;
        } else {
            o.* = @max(lo, @min(o.*, limit(t, avail)));
        }
        fixed += o.*;
    }
    if (fr_sum > 0) {
        const av = avail orelse {
            // The measure: one fr is the largest floor for each fr.
            var unit: f64 = 0;
            for (ts, out) |t, o| if (t.kind == .fr and t.v > 0) {
                unit = @max(unit, o / t.v);
            };
            for (ts, out) |t, *o| if (t.kind == .fr) {
                o.* = @max(o.*, unit * t.v);
            };
            return;
        };
        // Share the free space. A track whose share is below its floor
        // keeps the floor and leaves the share.
        var left = av - fixed;
        var sum = fr_sum;
        var round: usize = 0;
        while (round <= ts.len) : (round += 1) {
            const unit = if (sum > 0) @max(left, 0) / sum else 0;
            var changed = false;
            for (ts, out, frozen) |t, o, *fz| {
                if (t.kind != .fr or fz.*) continue;
                if (unit * t.v < o) {
                    fz.* = true;
                    left -= o;
                    sum -= t.v;
                    changed = true;
                }
            }
            if (!changed) {
                for (ts, out, frozen) |t, *o, fz| if (t.kind == .fr and !fz) {
                    o.* = unit * t.v;
                };
                break;
            }
        }
        return;
    }
    // No fr: the tracks that grow share the space that is left, each up
    // to its limit.
    const av = avail orelse return;
    var left = av - fixed;
    var round: usize = 0;
    while (left > 0.0001 and round <= ts.len) : (round += 1) {
        var count: usize = 0;
        for (ts, out, frozen) |t, o, fz| {
            if (!fz and stretches(t, avail) and o < limit(t, avail)) count += 1;
        }
        if (count == 0) return;
        const extra = left / @as(f64, @floatFromInt(count));
        var capped = false;
        for (ts, out, frozen) |t, o, *fz| {
            if (fz.* or !stretches(t, avail) or o >= limit(t, avail)) continue;
            if (o + extra > limit(t, avail)) {
                left -= limit(t, avail) - o;
                fz.* = true;
                capped = true;
            }
        }
        for (ts, out, frozen) |t, *o, *fz| {
            if (!stretches(t, avail)) continue;
            if (fz.*) {
                if (o.* < limit(t, avail)) o.* = limit(t, avail);
                continue;
            }
            if (!capped) o.* += extra;
        }
        if (!capped) return;
    }
}

fn total(sizes: []const f64, gap: f64) f64 {
    var s: f64 = 0;
    for (sizes) |x| s += x;
    if (sizes.len > 1) s += gap * @as(f64, @floatFromInt(sizes.len - 1));
    return s;
}

/// The memory of a solve, kept by the container.
pub const Scratch = struct {
    order: std.ArrayListUnmanaged(usize) = .empty,
    col: std.ArrayListUnmanaged(usize) = .empty,
    row: std.ArrayListUnmanaged(usize) = .empty,
    col_span: std.ArrayListUnmanaged(usize) = .empty,
    row_span: std.ArrayListUnmanaged(usize) = .empty,
    used: std.ArrayListUnmanaged(bool) = .empty,
    sizes: std.ArrayListUnmanaged(f64) = .empty,
    /// The tracks of the columns, then of the rows, with the auto tracks.
    tracks: std.ArrayListUnmanaged(Track) = .empty,
    frozen: std.ArrayListUnmanaged(bool) = .empty,
    /// The items with the sizes of their ratios, for a grid with
    /// `aspect-ratio` on an item.
    own: std.ArrayListUnmanaged(Item) = .empty,
    /// The count of columns of the last solve.
    ncol: usize = 0,

    /// The sizes of the tracks of item `i` on axis `a` after `arrange`:
    /// the columns for 0, the rows for 1.
    pub fn itemTracks(s: *const Scratch, i: usize, a: u1) []const f64 {
        if (a == 0) {
            const k = s.col.items[i];
            return s.sizes.items[k .. k + s.col_span.items[i]];
        }
        const k = s.ncol + s.row.items[i];
        return s.sizes.items[k .. k + s.row_span.items[i]];
    }

    pub fn deinit(s: *Scratch, gpa: std.mem.Allocator) void {
        s.order.deinit(gpa);
        s.col.deinit(gpa);
        s.row.deinit(gpa);
        s.col_span.deinit(gpa);
        s.row_span.deinit(gpa);
        s.used.deinit(gpa);
        s.sizes.deinit(gpa);
        s.tracks.deinit(gpa);
        s.frozen.deinit(gpa);
        s.own.deinit(gpa);
    }
};

/// Places the items: `s.col`, `s.row`, `s.col_span`, and `s.row_span`.
/// Gives the count of columns and of rows.
fn place(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item) ![2]usize {
    const n = items.len;
    try s.order.resize(gpa, n);
    try s.col.resize(gpa, n);
    try s.row.resize(gpa, n);
    try s.col_span.resize(gpa, n);
    try s.row_span.resize(gpa, n);
    placeItems(items, s.order.items);
    // In the column flow the axes trade places: the cells fill the rows
    // of a column, and the columns grow as the items need.
    const ax: u1 = if (c.flow_column) 1 else 0;
    const across = if (c.flow_column) c.rows.len else c.columns.len;
    const along = if (c.flow_column) c.columns.len else c.rows.len;
    var cs: [2]Span = undefined;
    // The tracks across: the template, or the lines and spans of the items.
    var ncol: usize = @max(across, 1);
    var nrow: usize = along;
    for (items) |it| {
        cs[0] = resolve(it.place[ax], across);
        cs[1] = resolve(it.place[1 - ax], along);
        ncol = @max(ncol, (cs[0].start orelse 0) + cs[0].n);
        if (cs[1].start) |r| nrow = @max(nrow, r + cs[1].n);
    }
    s.used.clearRetainingCapacity();
    var g: Cells = .{ .used = &s.used, .cols = ncol };
    // Each item goes in one of the three steps.
    for (0..3) |step| {
        var cur: [2]usize = .{ 0, 0 };
        for (s.order.items) |i| {
            const it = items[i];
            const col = resolve(it.place[ax], across);
            const row = resolve(it.place[1 - ax], along);
            const w = col.n;
            const h = row.n;
            const fixed_col = col.start != null;
            const fixed_row = row.start != null;
            const want: usize = if (fixed_col and fixed_row) 0 else if (fixed_row) 1 else 2;
            if (want != step) continue;
            // The dense mode looks for cells from the start each time.
            if (c.dense) cur = .{ 0, 0 };
            var x: usize = 0;
            var y: usize = 0;
            if (fixed_col and fixed_row) {
                x = col.start.?;
                y = row.start.?;
            } else if (fixed_row) {
                y = row.start.?;
                // The grid gets more columns when its rows are full, up
                // to the limit, where the items lie on each other.
                while (x + w < max_lines and !g.clear(y, x, h, w)) x += 1;
                if (x + w > g.cols) try g.widen(gpa, x + w);
            } else if (fixed_col) {
                x = col.start.?;
                y = cur[0];
                if (x < cur[1]) y += 1;
                while (!g.free(y, x, h, w)) y += 1;
            } else {
                y = cur[0];
                x = cur[1];
                while (!g.free(y, x, h, w)) {
                    x += 1;
                    if (x + w > g.cols) {
                        x = 0;
                        y += 1;
                    }
                }
            }
            try g.take(gpa, y, x, h, w);
            if (c.flow_column) {
                s.col.items[i] = y;
                s.row.items[i] = x;
                s.col_span.items[i] = h;
                s.row_span.items[i] = w;
            } else {
                s.col.items[i] = x;
                s.row.items[i] = y;
                s.col_span.items[i] = w;
                s.row_span.items[i] = h;
            }
            cur = .{ y, x + w };
            nrow = @max(nrow, y + h);
        }
    }
    return if (c.flow_column) .{ nrow, g.cols } else .{ g.cols, nrow };
}

/// Sizes the columns and the rows. The sizes are in `s.sizes`: the
/// columns, then the rows.
fn solve(gpa: std.mem.Allocator, s: *Scratch, c: Container, given: []const Item, avail: [2]?f64) !struct { cols: []f64, rows: []f64 } {
    const counts = try place(gpa, s, c, given);
    const ncol = counts[0];
    const nrow = counts[1];
    s.ncol = ncol;
    try s.sizes.resize(gpa, ncol + nrow);
    try s.tracks.resize(gpa, ncol + nrow);
    try s.frozen.resize(gpa, ncol + nrow);
    for (s.tracks.items[0..ncol], 0..) |*t, k| t.* = trackOf(c.columns.slice(), c.auto_columns.slice(), k);
    for (s.tracks.items[ncol..], 0..) |*t, k| t.* = trackOf(c.rows.slice(), c.auto_rows.slice(), k);
    const items = try widths(gpa, s, given);
    const cols = s.sizes.items[0..ncol];
    const rows = s.sizes.items[ncol..];
    sizeTracks(s.tracks.items[0..ncol], cols, s.frozen.items[0..ncol], items, s.col.items, s.col_span.items, 0, avail[0], c.column_gap);
    if (items.ptr != given.ptr) heights(s, c, cols);
    sizeTracks(s.tracks.items[ncol..], rows, s.frozen.items[ncol..], items, s.row.items, s.row_span.items, 1, avail[1], c.row_gap);
    return .{ .cols = cols, .rows = rows };
}

/// The items for the sizes of the tracks. With no ratio they are the
/// given ones. An item with a ratio and a height gets the width of them.
fn widths(gpa: std.mem.Allocator, s: *Scratch, items: []const Item) ![]const Item {
    for (items) |it| {
        if (it.ratio > 0) break;
    } else return items;
    try s.own.resize(gpa, items.len);
    @memcpy(s.own.items, items);
    for (s.own.items) |*it| if (it.ratio > 0) if (it.size[1]) |h| {
        it.content[0] = flex.transfer(it.*, 0, h);
    };
    return s.own.items;
}

/// The content height of each item with a ratio, from the width that it
/// gets in the sized columns.
fn heights(s: *Scratch, c: Container, cols: []const f64) void {
    for (s.own.items, s.col.items, s.col_span.items) |*it, k, n| {
        if (it.ratio > 0) it.content[1] = flex.transfer(it.*, 1, widthOf(c, it.*, total(cols[k .. k + n], c.column_gap)));
    }
}

/// The width of an item in a cell of the width `cell`: its own, that of
/// its height and its ratio, the cell for `stretch`, or its content.
fn widthOf(c: Container, it: Item, cell: f64) f64 {
    const jl = if (it.justify_self == .auto) c.justify_items else it.justify_self;
    var w = it.size[0] orelse
        if (it.ratio > 0 and it.size[1] != null) flex.transfer(it, 0, it.size[1].?) else if (jl == .stretch) cell - it.margin[1] - it.margin[3] else it.content[0];
    if (it.max[0]) |m| w = @min(w, m);
    return @max(w, it.min[0]);
}

/// The height of the content at the width `width`, for a grid with items
/// that have a ratio.
pub fn heightAt(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item, width: f64) !f64 {
    if (items.len == 0 and c.rows.len == 0) return 0;
    const r = try solve(gpa, s, c, items, .{ width, null });
    return total(r.rows, c.row_gap);
}

/// The content size of the grid: the tracks and the gaps.
pub fn measure(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item) ![2]f64 {
    if (items.len == 0 and c.columns.len == 0 and c.rows.len == 0) return .{ 0, 0 };
    const r = try solve(gpa, s, c, items, .{ null, null });
    return .{ total(r.cols, c.column_gap), total(r.rows, c.row_gap) };
}

fn px(v: f64) i32 {
    if (!(v > -1e9)) return -1_000_000_000;
    if (v > 1e9) return 1_000_000_000;
    return @intFromFloat(@round(v));
}

/// The rectangle of each item, in the content box.
pub fn arrange(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item, avail: [2]f64, out: []Rect) !void {
    if (items.len == 0) return;
    const r = try solve(gpa, s, c, items, .{ avail[0], avail[1] });
    // The start of each track.
    for (items, out, 0..) |it, *o, i| {
        const ci = s.col.items[i];
        const ri = s.row.items[i];
        var x: f64 = 0;
        for (r.cols[0..ci]) |w| x += w + c.column_gap;
        var y: f64 = 0;
        for (r.rows[0..ri]) |h| y += h + c.row_gap;
        const cw = total(r.cols[ci .. ci + s.col_span.items[i]], c.column_gap);
        const ch = total(r.rows[ri .. ri + s.row_span.items[i]], c.row_gap);
        const jl = if (it.justify_self == .auto) c.justify_items else it.justify_self;
        const wide = cw - it.margin[1] - it.margin[3];
        const w = widthOf(c, it, cw);
        const dx: f64 = switch (jl) {
            .center => (wide - w) / 2,
            .end => wide - w,
            else => 0,
        };
        const al = if (it.align_self == .auto) c.align_items else it.align_self;
        const full = ch - it.margin[0] - it.margin[2];
        // An item with a ratio does not stretch to the height of its cell
        // (CSS Grid Level 1, section 6.2, `normal`): the width gives it.
        var h = it.size[1] orelse if (it.ratio > 0) flex.transfer(it, 1, w) else if (al == .stretch) full else it.content[1];
        if (it.max[1]) |m| h = @min(h, m);
        h = @max(h, it.min[1]);
        const dy: f64 = switch (al) {
            .center => (full - h) / 2,
            .end => full - h,
            else => 0,
        };
        o.* = .{ .x = px(x + it.margin[3] + dx), .y = px(y + it.margin[0] + dy), .w = @max(px(w), 0), .h = @max(px(h), 0) };
    }
}

const tt = std.testing;

fn trackList(spec: []const Track) Tracks {
    var ts: Tracks = .{};
    for (spec, 0..) |x, k| ts.t[k] = x;
    ts.len = @intCast(spec.len);
    return ts;
}

test "grid solve: px, percent, fr, auto columns and implicit rows" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{ .columns = trackList(&.{ .{ .kind = .px, .v = 50 }, .{ .kind = .pct, .v = 0.25 }, .{ .kind = .fr, .v = 1 }, .{ .kind = .fr, .v = 2 } }), .column_gap = 10, .row_gap = 5 };
    var items: [6]Item = undefined;
    for (&items) |*it| it.* = .{ .content = .{ 10, 20 } };
    var out: [6]Rect = undefined;
    try arrange(tt.allocator, &s, c, &items, .{ 400, 100 }, &out);
    // 50 + 100 (25%) + 3 gaps of 10 = 180; 220 left: 1fr = 73.3.
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 50, .h = 48 }, out[0]);
    try tt.expectEqual(Rect{ .x = 60, .y = 0, .w = 100, .h = 48 }, out[1]);
    try tt.expectEqual(Rect{ .x = 170, .y = 0, .w = 73, .h = 48 }, out[2]);
    try tt.expectEqual(Rect{ .x = 253, .y = 0, .w = 147, .h = 48 }, out[3]);
    // Two auto rows share the height: (100 - 5) / 2 = 47.5 each.
    try tt.expectEqual(Rect{ .x = 0, .y = 53, .w = 50, .h = 48 }, out[4]);
    const m = try measure(tt.allocator, &s, c, &items);
    // The measure: percent is auto (10), and 1fr is 10.
    try tt.expectEqual([2]f64{ 50 + 10 + 10 + 20 + 30, 45 }, m);
}

test "grid solve: an fr track keeps the size of its content, and order places first" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{ .columns = trackList(&.{ .{ .kind = .fr, .v = 1 }, .{ .kind = .fr, .v = 1 } }), .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 150, 10 } }, .{ .content = .{ 10, 10 }, .order = -1 } };
    var out: [2]Rect = undefined;
    try arrange(tt.allocator, &s, c, &items, .{ 200, 40 }, &out);
    // The item of order -1 takes the first cell.
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 50, .h = 10 }, out[1]);
    try tt.expectEqual(Rect{ .x = 50, .y = 0, .w = 150, .h = 10 }, out[0]);
}

test "grid solve: resolve lines, negative lines, and spans" {
    try tt.expectEqual(Span{ .start = 0, .n = 2 }, resolve(.{ .start = .{ .line = 1 }, .end = .{ .line = 3 } }, 3));
    try tt.expectEqual(Span{ .start = 0, .n = 3 }, resolve(.{ .start = .{ .line = 1 }, .end = .{ .line = -1 } }, 3));
    try tt.expectEqual(Span{ .start = 1, .n = 2 }, resolve(.{ .start = .{ .line = 2 }, .end = .{ .span = 2 } }, 3));
    try tt.expectEqual(Span{ .start = 1, .n = 2 }, resolve(.{ .start = .{ .span = 2 }, .end = .{ .line = 4 } }, 3));
    try tt.expectEqual(Span{ .start = 1, .n = 1 }, resolve(.{ .start = .{ .line = 3 }, .end = .{ .line = 2 } }, 3));
    try tt.expectEqual(Span{ .n = 2 }, resolve(.{ .start = .{ .span = 2 } }, 3));
    try tt.expectEqual(Span{}, resolve(.{}, 3));
}

test "grid solve: an item of two columns and two rows, and auto items around it" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const px100: Track = .{ .kind = .px, .v = 100 };
    const c: Container = .{ .columns = trackList(&.{ px100, px100, px100 }), .rows = trackList(&.{ .{ .kind = .px, .v = 50 }, .{ .kind = .px, .v = 50 } }), .column_gap = 10, .row_gap = 10 };
    var items = [_]Item{
        .{ .content = .{ 10, 10 } },
        .{ .content = .{ 10, 10 }, .place = .{ .{ .start = .{ .line = 2 }, .end = .{ .span = 2 } }, .{ .start = .{ .line = 1 }, .end = .{ .line = 3 } } } },
        .{ .content = .{ 10, 10 } },
        .{ .content = .{ 10, 10 }, .place = .{ .{ .start = .{ .line = -2 } }, .{} } },
    };
    var out: [4]Rect = undefined;
    try arrange(tt.allocator, &s, c, &items, .{ 320, 110 }, &out);
    // The item with lines has columns 2 and 3 of rows 1 and 2.
    try tt.expectEqual(Rect{ .x = 110, .y = 0, .w = 210, .h = 110 }, out[1]);
    // The auto items fill the first column.
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 100, .h = 50 }, out[0]);
    try tt.expectEqual(Rect{ .x = 0, .y = 60, .w = 100, .h = 50 }, out[2]);
    // Line -2 is the start of the last column: the cursor goes to row 3,
    // an auto row of the height of the item.
    try tt.expectEqual(Rect{ .x = 220, .y = 120, .w = 100, .h = 10 }, out[3]);
}

test "grid solve: a span past the template adds auto columns, and a span grows its auto tracks" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{ .columns = trackList(&.{.{ .kind = .px, .v = 40 }}), .align_items = .start };
    var items = [_]Item{.{ .content = .{ 100, 10 }, .place = .{ .{ .start = .{ .span = 2 } }, .{} } }};
    const m = try measure(tt.allocator, &s, c, &items);
    // 40 for the template column, and 60 for the auto column.
    try tt.expectEqual([2]f64{ 100, 10 }, m);
}

test "grid solve: minmax() with an fr maximum keeps its minimum" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const mm: Track = .{ .kind = .fr, .v = 1, .min = .{ .kind = .px, .v = 150 } };
    const c: Container = .{ .columns = trackList(&.{ mm, .{ .kind = .fr, .v = 1 } }), .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 10, 10 } }, .{ .content = .{ 10, 10 } } };
    var out: [2]Rect = undefined;
    // 200 wide: 1fr is 100, below the minimum of 150 of the first column.
    try arrange(tt.allocator, &s, c, &items, .{ 200, 10 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 150, .h = 10 }, out[0]);
    try tt.expectEqual(Rect{ .x = 150, .y = 0, .w = 50, .h = 10 }, out[1]);
    // 400 wide: each column is 200.
    try arrange(tt.allocator, &s, c, &items, .{ 400, 10 }, &out);
    try tt.expectEqual(Rect{ .x = 200, .y = 0, .w = 200, .h = 10 }, out[1]);
    // The measure: the minimum is the floor of one fr.
    try tt.expectEqual([2]f64{ 300, 10 }, try measure(tt.allocator, &s, c, &items));
}

test "grid solve: minmax() with a length maximum grows up to it" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const mm: Track = .{ .kind = .px, .v = 100, .min = .{ .kind = .px, .v = 50 } };
    const c: Container = .{ .columns = trackList(&.{ mm, .{ .kind = .auto } }), .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 10, 10 } }, .{ .content = .{ 10, 10 } } };
    var out: [2]Rect = undefined;
    // 300 wide: the minmax column stops at 100, and the auto column has the rest.
    try arrange(tt.allocator, &s, c, &items, .{ 300, 10 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 100, .h = 10 }, out[0]);
    try tt.expectEqual(Rect{ .x = 100, .y = 0, .w = 200, .h = 10 }, out[1]);
    // The measure: the minimum, as the item is smaller.
    try tt.expectEqual([2]f64{ 60, 10 }, try measure(tt.allocator, &s, c, &items));
}

test "grid solve: grid-auto-rows and grid-auto-columns size the tracks past the template" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{
        .columns = trackList(&.{.{ .kind = .px, .v = 40 }}),
        .auto_columns = trackList(&.{.{ .kind = .px, .v = 20 }}),
        .auto_rows = trackList(&.{ .{ .kind = .px, .v = 30 }, .{ .kind = .px, .v = 15 } }),
    };
    var items = [_]Item{
        .{ .content = .{ 5, 5 } },
        .{ .content = .{ 5, 5 }, .place = .{ .{ .start = .{ .line = 2 } }, .{} } },
        .{ .content = .{ 5, 5 } },
    };
    // Two columns: 40 and an auto column of 20. Rows of 30 and 15 in turn.
    try tt.expectEqual([2]f64{ 60, 45 }, try measure(tt.allocator, &s, c, &items));
}

test "grid solve: fit-content() fits its items up to its limit and takes no free space" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const fit: Track = .{ .kind = .px, .v = 50, .min = .{ .kind = .auto }, .fit = true };
    const c: Container = .{ .columns = trackList(&.{ fit, .{ .kind = .auto } }), .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 20, 10 } }, .{ .content = .{ 10, 10 } } };
    var out: [2]Rect = undefined;
    // 300 wide: the fit-content column stays at 20, and the auto column
    // has the rest.
    try arrange(tt.allocator, &s, c, &items, .{ 300, 10 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 20, .h = 10 }, out[0]);
    try tt.expectEqual(Rect{ .x = 20, .y = 0, .w = 280, .h = 10 }, out[1]);
}

test "grid solve: grid-auto-flow column fills the rows of each column" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const ten: Track = .{ .kind = .px, .v = 10 };
    const c: Container = .{ .rows = trackList(&.{ ten, ten }), .auto_columns = trackList(&.{ten}), .flow_column = true, .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 10, 10 } }, .{ .content = .{ 10, 10 } }, .{ .content = .{ 10, 10 } } };
    var out: [3]Rect = undefined;
    try arrange(tt.allocator, &s, c, &items, .{ 100, 20 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 10, .h = 10 }, out[0]);
    try tt.expectEqual(Rect{ .x = 0, .y = 10, .w = 10, .h = 10 }, out[1]);
    try tt.expectEqual(Rect{ .x = 10, .y = 0, .w = 10, .h = 10 }, out[2]);
}

test "grid solve: grid-auto-flow dense fills a hole before the cursor" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const ten: Track = .{ .kind = .px, .v = 10 };
    // Three columns: a span of 2 does not fit after the first item, and
    // leaves a hole that the dense mode fills with the third item.
    const cols = trackList(&.{ ten, ten, ten });
    var items = [_]Item{ .{ .content = .{ 10, 10 } }, .{ .content = .{ 10, 10 }, .place = .{ .{ .end = .{ .span = 3 } }, .{} } }, .{ .content = .{ 10, 10 } } };
    var out: [3]Rect = undefined;
    try arrange(tt.allocator, &s, .{ .columns = cols, .align_items = .start }, &items, .{ 30, 30 }, &out);
    try tt.expectEqual(@as(i32, 20), out[2].y);
    try arrange(tt.allocator, &s, .{ .columns = cols, .dense = true, .align_items = .start }, &items, .{ 30, 30 }, &out);
    try tt.expectEqual(Rect{ .x = 10, .y = 0, .w = 10, .h = 10 }, out[2]);
}

test "grid solve: justify-items and justify-self place an item across its cell" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{ .columns = trackList(&.{.{ .kind = .px, .v = 100 }}), .justify_items = .center, .align_items = .start };
    var items = [_]Item{ .{ .content = .{ 20, 10 } }, .{ .content = .{ 20, 10 }, .justify_self = .end }, .{ .content = .{ 20, 10 }, .justify_self = .stretch } };
    var out: [3]Rect = undefined;
    try arrange(tt.allocator, &s, c, &items, .{ 100, 30 }, &out);
    try tt.expectEqual(Rect{ .x = 40, .y = 0, .w = 20, .h = 10 }, out[0]);
    try tt.expectEqual(Rect{ .x = 80, .y = 10, .w = 20, .h = 10 }, out[1]);
    try tt.expectEqual(Rect{ .x = 0, .y = 20, .w = 100, .h = 10 }, out[2]);
}

test "grid solve: an item past the last line is cut at the limit" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const far: Edge = .{ .line = max_lines };
    try tt.expectEqual(Span{ .start = max_lines - 1, .n = 1 }, resolve(.{ .start = far, .end = .{ .span = 2 } }, 1));
    var items = [_]Item{
        .{ .content = .{ 10, 10 }, .place = .{ .{ .start = far, .end = .{ .span = 2 } }, .{ .start = .{ .line = 1 } } } },
        .{ .content = .{ 10, 10 }, .place = .{ .{ .start = far, .end = .{ .span = 1000 } }, .{} } },
        .{ .content = .{ 10, 10 }, .place = .{ .{}, .{ .start = far, .end = .{ .span = 1000 } } } },
    };
    try tt.expectEqual([2]f64{ 20, 30 }, try measure(tt.allocator, &s, .{}, &items));
    // In the column flow, the third item goes to column 1, and the second
    // one to the free row of its column.
    try tt.expectEqual([2]f64{ 20, 30 }, try measure(tt.allocator, &s, .{ .flow_column = true }, &items));
}

test "grid solve: the items of one row go side by side, in more columns when the template is full" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const ten: Track = .{ .kind = .px, .v = 10 };
    const row1: Place = .{ .start = .{ .line = 1 } };
    const row2: Place = .{ .start = .{ .line = 2 } };
    var items = [_]Item{
        .{ .content = .{ 5, 5 }, .place = .{ .{}, row1 } },
        .{ .content = .{ 5, 5 }, .place = .{ .{}, row2 } },
        .{ .content = .{ 5, 5 }, .place = .{ .{}, row1 } },
        .{ .content = .{ 5, 5 }, .place = .{ .{}, row1 } },
        .{ .content = .{ 5, 5 } },
        .{ .content = .{ 5, 5 } },
    };
    var out: [6]Rect = undefined;
    const c: Container = .{ .columns = trackList(&.{ ten, ten }), .rows = trackList(&.{ ten, ten }), .align_items = .start };
    try arrange(tt.allocator, &s, c, &items, .{ 25, 20 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 10, .h = 5 }, out[0]);
    try tt.expectEqual(Rect{ .x = 0, .y = 10, .w = 10, .h = 5 }, out[1]);
    try tt.expectEqual(Rect{ .x = 10, .y = 0, .w = 10, .h = 5 }, out[2]);
    try tt.expectEqual(Rect{ .x = 20, .y = 0, .w = 5, .h = 5 }, out[3]);
    // The other items use the free cells of the new column too.
    try tt.expectEqual(Rect{ .x = 10, .y = 10, .w = 10, .h = 5 }, out[4]);
    try tt.expectEqual(Rect{ .x = 20, .y = 10, .w = 5, .h = 5 }, out[5]);
}

test "grid solve: aspect-ratio (#835)" {
    var s: Scratch = .{};
    defer s.deinit(tt.allocator);
    const c: Container = .{ .columns = trackList(&.{ .{ .kind = .fr, .v = 1 }, .{ .kind = .fr, .v = 1 } }), .column_gap = 10, .row_gap = 5 };
    var items = [_]Item{
        .{ .content = .{ 10, 10 }, .ratio = 1 },
        .{ .content = .{ 10, 10 } },
        .{ .content = .{ 10, 10 }, .ratio = 2, .size = .{ null, 20 } },
        .{ .content = .{ 10, 10 }, .ratio = 2, .justify_self = .end },
    };
    var out: [4]Rect = undefined;
    // Two columns of 100: the first item is a square, and gives the
    // height of its row. The third has the width of its height.
    try tt.expectEqual(@as(f64, 100 + 5 + 20), try heightAt(tt.allocator, &s, c, &items, 210));
    try arrange(tt.allocator, &s, c, &items, .{ 210, 125 }, &out);
    try tt.expectEqual(Rect{ .x = 0, .y = 0, .w = 100, .h = 100 }, out[0]);
    try tt.expectEqual(Rect{ .x = 110, .y = 0, .w = 100, .h = 100 }, out[1]);
    try tt.expectEqual(Rect{ .x = 0, .y = 105, .w = 40, .h = 20 }, out[2]);
    try tt.expectEqual(Rect{ .x = 200, .y = 105, .w = 10, .h = 5 }, out[3]);
}
