//! The search of the items of a canvas (`canvas.zig`): a `tagOrId`, a tag
//! expression of `tags.zig`, and the search specs of `find` and `addtag`
//! (`above`, `below`, `closest`, `enclosed`, `overlapping`, `withtag`, `all`).
//! `closest` takes the top item with the least distance to the point within
//! the halo; the distance of each item type is that of Tk: 0 inside a filled
//! shape, else the distance to its outline.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const path = @import("../path.zig");
const items = @import("items.zig");
const tags_mod = @import("tags.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Data = @import("canvas.zig").Data;
const ItemT = @import("canvas.zig").ItemT;
const canvasDisabled = @import("canvas.zig").canvasDisabled;
const dataOf = @import("canvas.zig").dataOf;
const itemBox = @import("extent.zig").itemBox;
const textFrame = @import("extent.zig").textFrame;

// ---- Search ----

const Search = struct {
    q: tags_mod.Query,
    d: *Data,

    fn has(s: *const Search, item: *const ItemT, t: []const u8) bool {
        if (std.mem.eql(u8, t, "current")) return s.d.current == item;
        if (std.mem.eql(u8, t, "all")) return true;
        return item.hasTag(t);
    }

    pub fn matches(s: *const Search, item: *const ItemT) bool {
        return switch (s.q) {
            .all => true,
            .id => |id| item.id == id,
            .tag => |t| s.has(item, t),
            .expr => |e| tags_mod.eval(e, Ctx{ .s = s, .item = item }, Ctx.hasTag),
        };
    }

    const Ctx = struct {
        s: *const Search,
        item: *const ItemT,
        fn hasTag(c: Ctx, t: []const u8) bool {
            return c.s.has(c.item, t);
        }
    };
};

pub fn search(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!Search {
    const text = try it.str(v);
    const q = tags_mod.parse(it.alloc(), text) catch |e| return it.fail("{s}", .{tags_mod.message(e)});
    return .{ .q = q, .d = dataOf(w) };
}

/// The items that match, bottom first.
pub fn matching(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]*ItemT {
    const s = try search(w, it, v);
    const d = dataOf(w);
    if (s.q == .id) {
        const one = d.store.get(s.q.id) orelse return &.{};
        const out = try it.alloc().alloc(*ItemT, 1);
        out[0] = one;
        return out;
    }
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (d.list.items) |item| if (s.matches(item)) try out.append(it.alloc(), item);
    return out.items;
}

/// The first item that matches, bottom first.
pub fn first(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!?*ItemT {
    const m = try matching(w, it, v);
    return if (m.len > 0) m[0] else null;
}

pub fn idsValue(it: *ztcl.Interp, list: []const *ItemT) ztcl.Error!Value {
    const a = it.alloc();
    const vals = try a.alloc(Value, list.len);
    for (list, vals) |item, *s| s.* = .{ .int = item.id };
    return try ztcl.value.wrapList(a, vals);
}

fn indexOf(d: *Data, item: *const ItemT) usize {
    for (d.list.items, 0..) |x, i| if (x == item) return i;
    return 0;
}

pub fn effState(w: *const Widget, item: *const ItemT) items.State {
    if (item.style.attr.state != .inherit) return item.style.attr.state;
    return if (canvasDisabled(w)) .disabled else .normal;
}

/// The items for a search command: `above`, `all`, `below`, `closest`, `enclosed`, `overlapping`, `withtag`.
pub fn findItems(w: *Widget, it: *ztcl.Interp, argv: []const Value, cmd: []const u8) ztcl.Error![]*ItemT {
    const d = dataOf(w);
    const a = it.alloc();
    if (argv.len < 1) return it.fail("wrong # args: should be \"{s} find searchCommand ?arg ...?\"", .{w.path});
    const sc = try it.str(argv[0]);
    const words = [_][]const u8{ "above", "all", "below", "closest", "enclosed", "overlapping", "withtag" };
    var which: ?usize = null;
    for (words, 0..) |x, i| if (sc.len > 0 and std.mem.startsWith(u8, x, sc)) {
        which = i;
    };
    const k = which orelse return it.fail("bad search command \"{s}\": must be above, all, below, closest, enclosed, overlapping, or withtag", .{sc});
    const usage = [_][]const u8{ "above tagOrId", "all", "below tagOrId", "closest x y ?halo? ?start?", "enclosed x1 y1 x2 y2", "overlapping x1 y1 x2 y2", "withtag tagOrId" };
    const counts = [_][2]usize{ .{ 2, 2 }, .{ 1, 1 }, .{ 2, 2 }, .{ 3, 5 }, .{ 5, 5 }, .{ 5, 5 }, .{ 2, 2 } };
    if (argv.len < counts[k][0] or argv.len > counts[k][1]) return it.fail("wrong # args: should be \"{s} {s} {s}\"", .{ w.path, cmd, usage[k] });
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    switch (k) {
        0, 2 => {
            const m = try matching(w, it, argv[1]);
            if (m.len == 0) return &.{};
            const base = if (k == 0) m[m.len - 1] else m[0];
            const i = indexOf(d, base);
            if (k == 0 and i + 1 < d.list.items.len) try out.append(a, d.list.items[i + 1]);
            if (k == 2 and i > 0) try out.append(a, d.list.items[i - 1]);
        },
        1 => try out.appendSlice(a, d.list.items),
        6 => return matching(w, it, argv[1]),
        3 => {
            const x = try dist(w, it, argv[1]);
            const y = try dist(w, it, argv[2]);
            const halo: f64 = if (argv.len > 3) @max(try dist(w, it, argv[3]), 0) else 0;
            var start_i: usize = d.list.items.len;
            if (argv.len > 4) if (try first(w, it, argv[4])) |s| {
                start_i = indexOf(d, s);
            };
            if (closest(w, x, y, halo, start_i)) |c| try out.append(a, c);
        },
        4, 5 => {
            var r: [4]f64 = undefined;
            for (0..4) |i| r[i] = try dist(w, it, argv[1 + i]);
            if (r[0] > r[2] or r[1] > r[3]) return it.fail("area specified is invalid", .{});
            for (d.list.items) |item| {
                if (effState(w, item) == .hidden) continue;
                const b = itemBox(w, item) orelse continue;
                const fb = [4]f64{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
                if (k == 4) {
                    if (fb[0] >= r[0] and fb[1] >= r[1] and fb[2] <= r[2] and fb[3] <= r[3]) try out.append(a, item);
                } else if (overlaps(w, item, r)) try out.append(a, item);
            }
        },
        else => unreachable,
    }
    return out.items;
}

pub fn dist(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const t = try it.str(v);
    return items.parseDist(t, w.app.scaling) orelse it.fail("bad screen distance \"{s}\"", .{t});
}

/// The top item nearest to a point within the halo. With `before`, the
/// search goes down from the item below that index, and wraps.
fn closest(w: *Widget, x: f64, y: f64, halo: f64, before: usize) ?*ItemT {
    const d = dataOf(w);
    var best: ?*ItemT = null;
    var best_d: f64 = std.math.inf(f64);
    const n = d.list.items.len;
    if (n == 0) return null;
    var k: usize = 0;
    while (k < n) : (k += 1) {
        // From the top down, starting below `before`.
        const i = (before + 2 * n - 1 - k) % n;
        const item = d.list.items[i];
        if (effState(w, item) == .hidden) continue;
        const dd = itemDist(w, item, x, y);
        if (dd <= halo and best_d > halo) return item;
        if (dd < best_d) {
            best_d = dd;
            best = item;
        }
    }
    return best;
}

fn overlaps(w: *Widget, item: *ItemT, r: [4]f64) bool {
    const b = itemBox(w, item) orelse return false;
    if (@as(f64, @floatFromInt(b[2])) < r[0] or @as(f64, @floatFromInt(b[0])) > r[2] or @as(f64, @floatFromInt(b[3])) < r[1] or @as(f64, @floatFromInt(b[1])) > r[3]) return false;
    // A line or a polygon: a sample grid of the area must be near the shape.
    switch (item.type) {
        .line, .polygon, .arc, .oval => {
            const cx = std.math.clamp((r[0] + r[2]) / 2, r[0], r[2]);
            const cy = std.math.clamp((r[1] + r[3]) / 2, r[1], r[3]);
            const half = @max(r[2] - r[0], r[3] - r[1]) / 2;
            const dd = itemDist(w, item, cx, cy);
            if (dd <= half * std.math.sqrt2) return true;
            return false;
        },
        else => return true,
    }
}

/// The width of the outline that an item shows now.
pub fn shownWidth(w: *const Widget, item: *const ItemT) f64 {
    const a = &item.style.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_width > 0) return a.disabled_width;
    if (st == .normal and dataOf(w).current == item and a.active_width > 0) return a.active_width;
    return a.width;
}

/// The distance from a point to an item, 0 inside.
pub fn itemDist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    const c = item.coords();
    const a = &item.style.attr;
    const wd = shownWidth(w, item);
    switch (item.type) {
        .rectangle, .oval => {
            const k = items.corners(c);
            const h = if (a.outline != null) wd / 2 else 0;
            if (item.type == .rectangle) {
                const outer = items.boxDist(.{ k[0] - h, k[1] - h, k[2] + h, k[3] + h }, x, y);
                if (outer > 0 or a.fill != null) return outer;
                // An empty rectangle: the distance to the outline.
                const inner = @min(x - (k[0] + h), (k[2] - h) - x, y - (k[1] + h), (k[3] - h) - y);
                return @max(inner, 0);
            }
            const cx = (k[0] + k[2]) / 2;
            const cy = (k[1] + k[3]) / 2;
            const rx = @max((k[2] - k[0]) / 2, 0.5);
            const ry = @max((k[3] - k[1]) / 2, 0.5);
            const nx = (x - cx) / rx;
            const ny = (y - cy) / ry;
            const r = @sqrt(nx * nx + ny * ny);
            const scale_r = @min(rx, ry);
            const edge = (r - 1) * scale_r;
            if (edge <= h) {
                if (a.fill != null or edge >= -h) return 0;
                return -edge - h;
            }
            return edge - h;
        },
        .line, .polygon => {
            var best: f64 = std.math.inf(f64);
            const n = c.len / 2;
            if (n == 0) return best;
            var i: usize = 0;
            while (i + 1 < n) : (i += 1) best = @min(best, items.segDist(x, y, c[2 * i], c[2 * i + 1], c[2 * i + 2], c[2 * i + 3]));
            if (item.type == .polygon) {
                best = @min(best, items.segDist(x, y, c[2 * n - 2], c[2 * n - 1], c[0], c[1]));
                var buf: [512][2]f64 = undefined;
                const m = @min(n, buf.len);
                for (0..m) |k| buf[k] = .{ c[2 * k], c[2 * k + 1] };
                if (a.fill != null and items.inPolygon(buf[0..m], x, y)) return 0;
                const h = if (a.outline != null) wd / 2 else 0;
                return @max(best - h, 0);
            }
            return @max(best - @max(wd, 1) / 2, 0);
        },
        .arc => {
            if (c.len < 4) return std.math.inf(f64);
            const k = items.corners(c);
            var buf: [16384]u8 = undefined;
            var fba = std.heap.FixedBufferAllocator.init(&buf);
            var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
            items.arcPoints(fba.allocator(), &pts, k, a.start, a.extent, 1, 1, 0, 0) catch return std.math.inf(f64);
            if (a.arc_style == .pieslice) pts.append(fba.allocator(), .{ .x = @floatCast((k[0] + k[2]) / 2), .y = @floatCast((k[1] + k[3]) / 2) }) catch {};
            const n = pts.items.len;
            var best: f64 = std.math.inf(f64);
            const closed = a.arc_style != .arc;
            for (0..n) |i| {
                if (i + 1 == n and !closed) break;
                const p0 = pts.items[i];
                const p1 = pts.items[(i + 1) % n];
                best = @min(best, items.segDist(x, y, p0.x, p0.y, p1.x, p1.y));
            }
            if (closed and a.fill != null) {
                var poly: [1024][2]f64 = undefined;
                const m = @min(n, poly.len);
                for (0..m) |i| poly[i] = .{ pts.items[i].x, pts.items[i].y };
                if (items.inPolygon(poly[0..m], x, y)) return 0;
            }
            return @max(best - (if (a.outline != null) wd / 2 else 0), 0);
        },
        .text => if (a.angle != 0) {
            _ = itemBox(w, item) orelse return std.math.inf(f64);
            const q = textFrame(item, x, y);
            return items.boxDist(item.ex().extent, q[0], q[1]);
        } else {
            const b = itemBox(w, item) orelse return std.math.inf(f64);
            return items.boxDist(.{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) }, x, y);
        },
        else => {
            const b = itemBox(w, item) orelse return std.math.inf(f64);
            return items.boxDist(.{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) }, x, y);
        },
    }
}
