//! The math of the CSS grid layout of ztk (`display: grid`), a subset of
//! CSS Grid: the tracks of `grid-template-columns` and
//! `grid-template-rows` in pixels, in percent, in `fr`, and `auto`, the
//! gaps, and the automatic placement of the items in rows, by `order`
//! and then by the order of the list. Each item takes one cell.
//!
//! The solver sizes the tracks of each axis on their own. A track in
//! pixels has its size. A track in percent takes its part of the
//! available size; with no available size (the measure) it is `auto`.
//! An `auto` track has the largest contribution of its items: the size
//! of the item (or its content size) with its margins. The `fr` tracks
//! share the space that is left after the other tracks and the gaps.
//! An `fr` track never gets less than the contribution of its items: the
//! loop takes such a track out of the share at its contribution, and
//! shares the rest again. With no available size, one `fr` gets the
//! largest contribution of an item for each `fr` of its track. When the
//! axis has no `fr` track and space is left, the `auto` tracks grow by
//! equal parts, as `align-content: normal` stretches them in CSS. The
//! rows after the rows of the template are `auto`.
//!
//! An item fills its cell less its margins (`justify-items` and
//! `align-items` of `stretch`), unless it has a size. On the y axis,
//! `align-items` or `align-self` of `start`, `center`, and `end` place
//! an item at its content height.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const flex = @import("flex_solve.zig");

pub const Item = flex.Item;
pub const Rect = flex.Rect;

/// One track of a template.
pub const Track = struct {
    kind: Kind = .auto,
    /// Pixels, a fraction of the available size (0.5 for 50%), or the
    /// count of `fr`.
    v: f64 = 0,

    pub const Kind = enum { px, pct, fr, auto };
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
    row_gap: f64 = 0,
    column_gap: f64 = 0,
    align_items: flex.Align = .stretch,
};

/// The count of columns: the columns of the template, or one.
fn columnCount(c: *const Container) usize {
    return @max(c.columns.len, 1);
}

fn rowCount(c: *const Container, n: usize) usize {
    const cols = columnCount(c);
    return @max(c.rows.len, (n + cols - 1) / cols);
}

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

/// Sizes the tracks of one axis into `out`. `cell[i]` is the track of item i
/// on the axis. `avail` is null in the measure.
fn sizeTracks(tracks: []const Track, out: []f64, items: []const Item, cell: []const usize, a: usize, avail: ?f64, gap: f64) void {
    const n = out.len;
    var want: [max_tracks * 4]f64 = undefined;
    // The tracks past the template are auto; their contributions are
    // in `out` itself.
    for (out) |*o| o.* = 0;
    for (items, cell) |it, k| out[k] = @max(out[k], contribution(it, a));
    for (0..@min(n, want.len)) |k| want[k] = out[k];
    var fixed: f64 = gap * @as(f64, @floatFromInt(if (n > 0) n - 1 else 0));
    var fr_sum: f64 = 0;
    var autos: usize = 0;
    for (out, 0..) |*o, k| {
        const t: Track = if (k < tracks.len) tracks[k] else .{};
        switch (t.kind) {
            .px => o.* = t.v,
            .pct => if (avail) |av| {
                o.* = t.v * av;
            } else {
                autos += 1;
            },
            .auto => autos += 1,
            .fr => {
                fr_sum += t.v;
                continue;
            },
        }
        fixed += o.*;
    }
    if (fr_sum > 0) {
        const av = avail orelse {
            // The measure: one fr is the largest contribution for each fr.
            var unit: f64 = 0;
            for (tracks, 0..) |t, k| if (t.kind == .fr and t.v > 0 and k < n) {
                unit = @max(unit, out[k] / t.v);
            };
            for (tracks, 0..) |t, k| if (t.kind == .fr and k < n) {
                out[k] = unit * t.v;
            };
            return;
        };
        // Share the free space. A track whose share is below its
        // contribution keeps the contribution and leaves the share.
        var frozen: [max_tracks]bool = @splat(false);
        var left = av - fixed;
        var sum = fr_sum;
        var round: usize = 0;
        while (round <= tracks.len) : (round += 1) {
            const unit = if (sum > 0) @max(left, 0) / sum else 0;
            var changed = false;
            for (tracks, 0..) |t, k| {
                if (t.kind != .fr or k >= n or frozen[k]) continue;
                if (unit * t.v < want[k]) {
                    frozen[k] = true;
                    out[k] = want[k];
                    left -= want[k];
                    sum -= t.v;
                    changed = true;
                }
            }
            if (!changed) {
                for (tracks, 0..) |t, k| if (t.kind == .fr and k < n and !frozen[k]) {
                    out[k] = unit * t.v;
                };
                break;
            }
        }
        return;
    }
    // No fr: the auto tracks share the space that is left.
    const av = avail orelse return;
    if (autos == 0 or av <= fixed) return;
    const extra = (av - fixed) / @as(f64, @floatFromInt(autos));
    for (out, 0..) |*o, k| {
        const t: Track = if (k < tracks.len) tracks[k] else .{};
        const is_auto = t.kind == .auto;
        if (is_auto) o.* += extra;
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
    sizes: std.ArrayListUnmanaged(f64) = .empty,

    pub fn deinit(s: *Scratch, gpa: std.mem.Allocator) void {
        s.order.deinit(gpa);
        s.col.deinit(gpa);
        s.row.deinit(gpa);
        s.sizes.deinit(gpa);
    }
};

/// Sizes the columns and the rows. The sizes are in `s.sizes`: the
/// columns, then the rows.
fn solve(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item, avail: ?[2]f64) !struct { cols: []f64, rows: []f64 } {
    const n = items.len;
    const ncol = columnCount(&c);
    const nrow = rowCount(&c, n);
    try s.order.resize(gpa, n);
    try s.col.resize(gpa, n);
    try s.row.resize(gpa, n);
    try s.sizes.resize(gpa, ncol + nrow);
    placeItems(items, s.order.items);
    for (s.order.items, 0..) |idx, k| {
        s.col.items[idx] = k % ncol;
        s.row.items[idx] = k / ncol;
    }
    const cols = s.sizes.items[0..ncol];
    const rows = s.sizes.items[ncol..];
    sizeTracks(c.columns.slice(), cols, items, s.col.items, 0, if (avail) |a| a[0] else null, c.column_gap);
    sizeTracks(c.rows.slice(), rows, items, s.row.items, 1, if (avail) |a| a[1] else null, c.row_gap);
    return .{ .cols = cols, .rows = rows };
}

/// The content size of the grid: the tracks and the gaps.
pub fn measure(gpa: std.mem.Allocator, s: *Scratch, c: Container, items: []const Item) ![2]f64 {
    if (items.len == 0 and c.columns.len == 0 and c.rows.len == 0) return .{ 0, 0 };
    const r = try solve(gpa, s, c, items, null);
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
    const r = try solve(gpa, s, c, items, avail);
    // The start of each track.
    for (items, out, 0..) |it, *o, i| {
        const ci = s.col.items[i];
        const ri = s.row.items[i];
        var x: f64 = 0;
        for (r.cols[0..ci]) |w| x += w + c.column_gap;
        var y: f64 = 0;
        for (r.rows[0..ri]) |h| y += h + c.row_gap;
        const cw = r.cols[ci];
        const ch = r.rows[ri];
        var w = it.size[0] orelse cw - it.margin[1] - it.margin[3];
        if (it.max[0]) |m| w = @min(w, m);
        w = @max(w, it.min[0]);
        const al = if (it.align_self == .auto) c.align_items else it.align_self;
        const full = ch - it.margin[0] - it.margin[2];
        var h = it.size[1] orelse if (al == .stretch) full else it.content[1];
        if (it.max[1]) |m| h = @min(h, m);
        h = @max(h, it.min[1]);
        const dy: f64 = switch (al) {
            .center => (full - h) / 2,
            .end => full - h,
            else => 0,
        };
        o.* = .{ .x = px(x + it.margin[3]), .y = px(y + it.margin[0] + dy), .w = @max(px(w), 0), .h = @max(px(h), 0) };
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
