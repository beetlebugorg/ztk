//! The search of the items of a canvas (`canvas.zig`): a `tagOrId`, a tag
//! expression of `tags.zig`, and the search specs of `find` and `addtag`
//! (`above`, `below`, `closest`, `enclosed`, `overlapping`, `withtag`, `all`).
//! `closest` takes the top item with the least distance to the point within
//! the halo; the distance of each item type is that of Tk: 0 inside a filled
//! shape, else the distance to its outline.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const path = @import("../path.zig");
const items = @import("items.zig");
const xform = @import("xform.zig");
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
    const q = tags_mod.parse(it.alloc(), text) catch |e| return switch (e) {
        error.MissingTag => it.failCode("TK CANVAS SEARCH NO_TAG", "{s}", .{tags_mod.message(e)}),
        error.Unexpected => it.failCode("TK CANVAS SEARCH UNEXPECTED", "{s}", .{tags_mod.message(e)}),
        else => it.fail("{s}", .{tags_mod.message(e)}),
    };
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
    if (try fromIndex(&s, it.alloc())) |list| return list;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    var oi5 = d.order.iterator();
    while (oi5.next()) |item| if (s.matches(item)) try out.append(it.alloc(), item);
    return out.items;
}

/// The matches of `s` from the tag index (`tagindex.zig`), bottom first,
/// or null when the index does not help: no tag that each match must
/// have, or a tag of more than one item in 8. The order iterator is
/// faster than a sort for a large set.
fn fromIndex(s: *const Search, a: std.mem.Allocator) !?[]*ItemT {
    const d = s.d;
    const t: []const u8 = switch (s.q) {
        .tag => |t| t,
        .expr => |e| d.tag_index.required(e) orelse return null,
        else => return null,
    };
    if (std.mem.eql(u8, t, "all") or std.mem.eql(u8, t, "current")) return null;
    const set = d.tag_index.get(t) orelse return &.{};
    if (set.count() * 8 > d.order.count) return null;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (set.keys()) |item| {
        if (s.q == .expr and !s.matches(item)) continue;
        try out.append(a, item);
    }
    try sortByOrder(d, a, out.items);
    return out.items;
}

/// Sorts `list` by the display order, bottom first.
pub fn sortByOrder(d: *Data, a: std.mem.Allocator, list: []*ItemT) !void {
    const Keyed = struct { k: u64, item: *ItemT };
    const keyed = try a.alloc(Keyed, list.len);
    defer a.free(keyed);
    for (list, keyed) |item, *k| k.* = .{ .k = d.order.key(item), .item = item };
    std.mem.sortUnstable(Keyed, keyed, {}, struct {
        fn lt(_: void, x: Keyed, y: Keyed) bool {
            return x.k < y.k;
        }
    }.lt);
    for (keyed, list) |k, *o| o.* = k.item;
}

// ---- The spatial index ----

/// The count of items from which the canvas uses the spatial index. A
/// canvas with fewer items allocates no tree.
pub const spatial_min = 512;

/// True only in a test: each search visits each item, and the index keeps
/// its state.
pub var force_scan = false;

/// Turns the spatial index on, builds it again after a failed add, and
/// puts the items with a changed box in their places. False when the
/// canvas has too few items or memory runs out: the caller then visits
/// each item. A paint builds the index only after a paint with no index
/// that showed few items (`Kind.paint`); `pick` and `find` build it at
/// once.
fn spatialReady(w: *Widget, kind: Kind) bool {
    const d = dataOf(w);
    const sp = &d.spatial;
    const gpa = w.app.gpa;
    if (force_scan) return false;
    if (d.order.count < spatial_min) {
        if (sp.active and d.order.count < spatial_min / 2) sp.off(gpa);
        if (!sp.active) return false;
    }
    if (!sp.active and kind == .paint and !sp.want) return false;
    if (!sp.active or sp.broken) {
        buildSpatial(w) catch {
            sp.off(gpa);
            return false;
        };
    }
    while (sp.dirty.count() > 0) {
        const item = sp.dirty.keys()[sp.dirty.count() - 1];
        placeItem(w, item) catch {
            sp.off(gpa);
            return false;
        };
        _ = sp.dirty.pop();
    }
    // Too many items outside the root square: a new square.
    const out = sp.tree.rootCount();
    if (out > 64 and out * 4 > sp.tree.count()) {
        buildSpatial(w) catch {
            sp.off(gpa);
            return false;
        };
    }
    return true;
}

fn buildSpatial(w: *Widget) !void {
    const d = dataOf(w);
    const sp = &d.spatial;
    const gpa = w.app.gpa;
    sp.off(gpa);
    var bounds: ?[4]f64 = null;
    var oi = d.order.iterator();
    while (oi.next()) |item| {
        const b = itemBox(w, item) orelse continue;
        const f = [4]f64{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
        bounds = if (bounds) |o| .{ @min(o[0], f[0]), @min(o[1], f[1]), @max(o[2], f[2]), @max(o[3], f[3]) } else f;
    }
    try sp.tree.init(gpa, bounds orelse .{ 0, 0, 0, 0 });
    sp.active = true;
    oi = d.order.iterator();
    while (oi.next()) |item| try placeItem(w, item);
}

/// Puts `item` in the tree with its box, grown by the half of its widest
/// outline: the box of `itemBox` follows the width of the state of now.
fn placeItem(w: *Widget, item: *ItemT) !void {
    const sp = &dataOf(w).spatial;
    const gpa = w.app.gpa;
    if (item.type == .image or item.type == .window) {
        sp.tree.remove(item);
        try sp.always.put(gpa, item, {});
        return;
    }
    const b = itemBox(w, item) orelse {
        sp.tree.remove(item);
        return;
    };
    const at = &item.style.attr;
    const wmax = @max(at.width, at.active_width, at.disabled_width);
    // An outside stroke has all of its width out of the shape (ztk#1256).
    const pad: i32 = @intFromFloat(@min(@ceil(items.strokeSpan(item.type, at, wmax).reach(item.type == .path)), 1 << 20) + 1);
    try sp.tree.put(gpa, item, .{ b[0] -| pad, b[1] -| pad, b[2] +| pad, b[3] +| pad });
}

/// The items whose box can meet `r` (x0 y0 x1 y1 in canvas points),
/// bottom first, or null for no index: the caller then visits each item.
/// The caller tests each item as with no index. A query with more than
/// one item in 8 of the canvas also gives null, as a scan is faster.
pub const Kind = enum { paint, point };

pub fn near(w: *Widget, a: std.mem.Allocator, r: [4]f64, kind: Kind) ?[]*ItemT {
    if (!spatialReady(w, kind)) return null;
    const d = dataOf(w);
    const sp = &d.spatial;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    sp.tree.query(a, r, &out, d.order.count / 8) catch {
        out.deinit(a);
        return null;
    };
    out.appendSlice(a, sp.always.keys()) catch {
        out.deinit(a);
        return null;
    };
    sortByOrder(d, a, out.items) catch {
        out.deinit(a);
        return null;
    };
    return out.toOwnedSlice(a) catch {
        out.deinit(a);
        return null;
    };
}

/// True when `item` matches the parsed search `q`.
pub fn matchesQuery(d: *Data, q: tags_mod.Query, item: *const ItemT) bool {
    const s: Search = .{ .q = q, .d = d };
    return s.matches(item);
}

/// The first match of the search TEXT, bottom first, or null for none and
/// for a text with an error. It needs no interpreter: the layout of a
/// text along a path (`along.zig`) looks up its base item. `a` is an arena.
pub fn firstIn(w: *Widget, a: std.mem.Allocator, text: []const u8) !?*ItemT {
    const d = dataOf(w);
    const q = tags_mod.parse(a, text) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    const s: Search = .{ .q = q, .d = d };
    if (q == .id) return d.store.get(q.id);
    if (try fromIndex(&s, a)) |list| return if (list.len > 0) list[0] else null;
    var oi = d.order.iterator();
    while (oi.next()) |item| if (s.matches(item)) return item;
    return null;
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

pub fn effState(w: *const Widget, item: *const ItemT) items.State {
    // An item of a hidden layer is hidden for each command (ztk#1245).
    if (@import("layers.zig").hidden(w, item)) return .hidden;
    if (item.style.attr.state != .inherit) return item.style.attr.state;
    return if (canvasDisabled(w)) .disabled else .normal;
}

/// The items for a search command: `above`, `all`, `below`, `closest`, `enclosed`, `overlapping`, `withtag`.
pub fn findItems(w: *Widget, it: *ztcl.Interp, argv: []const Value, cmd: []const u8) ztcl.Error![]*ItemT {
    const d = dataOf(w);
    const a = it.alloc();
    if (argv.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} find searchCommand ?arg ...?\"", .{w.path});
    const sc = try it.str(argv[0]);
    const words = [_][]const u8{ "above", "all", "below", "closest", "enclosed", "overlapping", "withtag" };
    var which: ?usize = null;
    for (words, 0..) |x, i| if (sc.len > 0 and std.mem.startsWith(u8, x, sc)) {
        which = i;
    };
    const k = which orelse return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "search command", sc }, "{s} search command \"{s}\": must be above, all, below, closest, enclosed, overlapping, or withtag", .{ if (sc.len == 0) "ambiguous" else "bad", sc });
    const usage = [_][]const u8{ "above tagOrId", "all", "below tagOrId", "closest x y ?halo? ?start?", "enclosed x1 y1 x2 y2", "overlapping x1 y1 x2 y2", "withtag tagOrId" };
    const counts = [_][2]usize{ .{ 2, 2 }, .{ 1, 1 }, .{ 2, 2 }, .{ 3, 5 }, .{ 5, 5 }, .{ 5, 5 }, .{ 2, 2 } };
    if (argv.len < counts[k][0] or argv.len > counts[k][1]) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} {s}\"", .{ w.path, cmd, usage[k] });
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    switch (k) {
        0, 2 => {
            const m = try matching(w, it, argv[1]);
            if (m.len == 0) return &.{};
            const base = if (k == 0) m[m.len - 1] else m[0];
            const next = if (k == 0) d.order.above(base) else d.order.below(base);
            if (next) |x| try out.append(a, x);
        },
        1 => return try d.order.toSlice(a),
        6 => return matching(w, it, argv[1]),
        3 => {
            const x = try dist(w, it, argv[1]);
            const y = try dist(w, it, argv[2]);
            const halo: f64 = if (argv.len > 3) @max(try dist(w, it, argv[3]), 0) else 0;
            const start: ?*ItemT = if (argv.len > 4) try first(w, it, argv[4]) else null;
            if (near(w, a, .{ x - halo, y - halo, x + halo, y + halo }, .point)) |cands| {
                if (closestNear(w, cands, x, y, halo, start)) |c| {
                    try out.append(a, c);
                    return out.items;
                }
            }
            const all = try d.order.toSlice(a);
            var start_i: usize = all.len;
            if (start) |s| start_i = std.mem.indexOfScalar(*ItemT, all, s) orelse 0;
            if (closest(w, all, x, y, halo, start_i)) |c| try out.append(a, c);
        },
        4, 5 => {
            var r: [4]f64 = undefined;
            for (0..4) |i| r[i] = try dist(w, it, argv[1 + i]);
            // The corners in either order, as FindArea of generic/tkCanvas.c.
            if (r[0] > r[2]) std.mem.swap(f64, &r[0], &r[2]);
            if (r[1] > r[3]) std.mem.swap(f64, &r[1], &r[3]);
            const cands = near(w, a, r, .point);
            var oi6 = d.order.iterator();
            var ci: usize = 0;
            while (true) {
                const item = if (cands) |cs| blk: {
                    if (ci == cs.len) break;
                    ci += 1;
                    break :blk cs[ci - 1];
                } else oi6.next() orelse break;
                if (effState(w, item) == .hidden) continue;
                const b = itemBox(w, item) orelse continue;
                const fb = [4]f64{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
                if (k == 4) {
                    // A polygon with no outline is its points alone, as
                    // PolygonToArea of Tk tests the shape.
                    if (item.type == .polygon and item.style.attr.transform == null) {
                        const pad = items.drawnSpan(.polygon, &item.style.attr, shownWidth(w, item)).out;
                        const rr = [4]f64{ r[0] + pad, r[1] + pad, r[2] - pad, r[3] - pad };
                        const at = item.style.attr;
                        if (at.smooth != .none and item.coords().len >= 6) {
                            var sm: std.ArrayListUnmanaged([2]f64) = .empty;
                            defer sm.deinit(w.app.gpa);
                            try items.smoothPoints(w.app.gpa, &sm, item.coords(), at.spline_steps, at.smooth == .raw, true);
                            if (std.mem.sliceAsBytes(sm.items).len > 0 and pointsIn(@as([*]const f64, @ptrCast(sm.items.ptr))[0 .. sm.items.len * 2], rr)) try out.append(a, item);
                        } else if (pointsIn(item.coords(), rr)) try out.append(a, item);
                        continue;
                    }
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
    if (items.parseDist(t, w.app.scaling)) |d| return d;
    // wish 8.6 and 9.1 read an integer past 64 bits as the least int of
    // 32 bits, as the cast of Tk_GetPixels gives it.
    if (t.len > 0) {
        var digits = true;
        for (t) |c| digits = digits and std.ascii.isDigit(c);
        if (digits) return -2147483648.0;
    }
    return @import("../options.zig").failPixels(it, "TK VALUE PIXELS", t, false);
}

/// The top item nearest to a point within the halo. With `before`, the
/// search goes down from the item below that index, and wraps.
fn closest(w: *Widget, all: []const *ItemT, x: f64, y: f64, halo: f64, before: usize) ?*ItemT {
    var best: ?*ItemT = null;
    var best_d: f64 = std.math.inf(f64);
    const n = all.len;
    if (n == 0) return null;
    var k: usize = 0;
    while (k < n) : (k += 1) {
        // From the top down, starting below `before`.
        const i = (before + 2 * n - 1 - k) % n;
        const item = all[i];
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

/// `closest` over the candidates of the spatial index, bottom first: the
/// first item within the halo in the order of `closest`, from the item
/// below `start` down, then from the top down to `start`. Null when no
/// candidate is within the halo: then only a scan of each item gives the
/// nearest one.
fn closestNear(w: *Widget, cands: []const *ItemT, x: f64, y: f64, halo: f64, start: ?*ItemT) ?*ItemT {
    const d = dataOf(w);
    const ks: u64 = if (start) |s| d.order.key(s) else std.math.maxInt(u64);
    // The candidates below `start`, then the others, each from the top.
    for (0..2) |pass| {
        var i = cands.len;
        while (i > 0) {
            i -= 1;
            const item = cands[i];
            const below = d.order.key(item) < ks;
            if (below != (pass == 0)) continue;
            if (effState(w, item) == .hidden) continue;
            if (itemDist(w, @constCast(item), x, y) <= halo) return item;
        }
    }
    return null;
}

/// True when each point of `c` is in the area `r`.
fn pointsIn(c: []const f64, r: [4]f64) bool {
    var i: usize = 0;
    while (i + 1 < c.len) : (i += 2) {
        if (c[i] < r[0] or c[i] > r[2] or c[i + 1] < r[1] or c[i + 1] > r[3]) return false;
    }
    return c.len >= 2;
}

fn overlaps(w: *Widget, item: *ItemT, r: [4]f64) bool {
    if ((item.type == .rectangle or item.type == .oval) and item.style.attr.transform == null) return rectOvalArea(w, item, r) >= 0;
    const b = itemBox(w, item) orelse return false;
    // An image covers its box up to its right and bottom edges alone: an
    // area that only touches an edge misses it (canvImg-8.29, 8.33, 8.37).
    if (item.type == .image) {
        const f = [4]f64{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
        return r[2] > f[0] and r[0] < f[2] and r[3] > f[1] and r[1] < f[3];
    }
    if (@as(f64, @floatFromInt(b[2])) < r[0] or @as(f64, @floatFromInt(b[0])) > r[2] or @as(f64, @floatFromInt(b[3])) < r[1] or @as(f64, @floatFromInt(b[1])) > r[3]) return false;
    // An area in a polygon overlaps it with no fill too: the polygon is a
    // shape, and its fill is only its paint.
    if (item.type == .polygon and item.style.attr.transform == null) {
        const c = item.coords();
        var buf: [512][2]f64 = undefined;
        const m = @min(c.len / 2, buf.len);
        for (0..m) |k| buf[k] = .{ c[2 * k], c[2 * k + 1] };
        if (m >= 3 and items.inPolygon(buf[0..m], (r[0] + r[2]) / 2, (r[1] + r[3]) / 2)) return true;
    }
    // A line or a polygon: a sample grid of the area must be near the shape.
    switch (item.type) {
        .line, .polygon, .arc, .oval, .path, .text => {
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

/// The area test of a rectangle or an oval with no transform, as
/// RectToArea and OvalToArea of generic/tkRectOval.c: 1 when the area
/// holds the whole item, 0 when it overlaps it, and -1 when it misses it.
/// The outline adds half its width on each side, and the hole of an item
/// with an outline and no fill is outside it.
fn rectOvalArea(w: *const Widget, item: *const ItemT, r: [4]f64) i32 {
    const a = &item.style.attr;
    const k = items.corners(item.coords());
    const sp = items.drawnSpan(item.type, a, shownWidth(w, item));
    const h = sp.out;
    const hollow = items.hollow(a, sp);
    if (item.type == .rectangle) {
        if (r[2] <= k[0] - h or r[0] >= k[2] + h or r[3] <= k[1] - h or r[1] >= k[3] + h) return -1;
        if (hollow and r[0] >= k[0] + sp.in and r[1] >= k[1] + sp.in and r[2] <= k[2] - sp.in and r[3] <= k[3] - sp.in) return -1;
        if (r[0] <= k[0] - h and r[1] <= k[1] - h and r[2] >= k[2] + h and r[3] >= k[3] + h) return 1;
        return 0;
    }
    const res = ovalToArea(.{ k[0] - h, k[1] - h, k[2] + h, k[3] + h }, r);
    if (res == 0 and hollow) {
        const cx = (k[0] + k[2]) / 2;
        const cy = (k[1] + k[3]) / 2;
        const rw = (k[2] - k[0]) / 2 - sp.in;
        const rh = (k[3] - k[1]) / 2 - sp.in;
        const sq = struct {
            fn f(v: f64) f64 {
                return v * v;
            }
        }.f;
        const x1 = sq((r[0] - cx) / rw);
        const x2 = sq((r[2] - cx) / rw);
        const y1 = sq((r[1] - cy) / rh);
        const y2 = sq((r[3] - cy) / rh);
        if (x1 + y1 < 1 and x1 + y2 < 1 and x2 + y1 < 1 and x2 + y2 < 1) return -1;
    }
    return res;
}

/// TkOvalToArea of generic/tkTrig.c: the oval in the box `o` against the
/// area `r`, with the result of `rectOvalArea`.
fn ovalToArea(o: [4]f64, r: [4]f64) i32 {
    if (r[0] <= o[0] and r[2] >= o[2] and r[1] <= o[1] and r[3] >= o[3]) return 1;
    if (r[2] < o[0] or r[0] > o[2] or r[3] < o[1] or r[1] > o[3]) return -1;
    const cx = (o[0] + o[2]) / 2;
    const cy = (o[1] + o[3]) / 2;
    const rx = (o[2] - o[0]) / 2;
    const ry = (o[3] - o[1]) / 2;
    // The top and the bottom edges of the area, at the row nearest the center.
    var dy = r[1] - cy;
    if (dy < 0) dy = @max(cy - r[3], 0);
    dy /= ry;
    dy *= dy;
    for ([_]f64{ r[0], r[2] }) |x| {
        const dx = (x - cx) / rx;
        if (dx * dx + dy <= 1) return 0;
    }
    // The left and the right edges, at the column nearest the center.
    var dx = r[0] - cx;
    if (dx < 0) dx = @max(cx - r[2], 0);
    dx /= rx;
    dx *= dx;
    for ([_]f64{ r[1], r[3] }) |y| {
        const d2 = (y - cy) / ry;
        if (dx + d2 * d2 < 1) return 0;
    }
    return -1;
}

/// The width of the outline that an item shows now.
pub fn shownWidth(w: *const Widget, item: *const ItemT) f64 {
    const a = &item.style.attr;
    const st = effState(w, item);
    const v = if (st == .disabled and a.disabled_width > 0) a.disabled_width else if (st == .normal and dataOf(w).current == item and a.active_width > 0) a.active_width else a.width;
    // `-strokescale 0`: the width is in logical pixels at each zoom, so
    // in canvas units it divides by the zoom (ztk#1266). An item of a
    // screen layer has no zoom.
    if (a.stroke_scale or @import("layers.zig").onScreen(w, item)) return v;
    return v / dataOf(w).zoom;
}

/// The distance from a point to an item, 0 inside. With a transform, the
/// point goes to item space through the inverse, and the distance comes
/// back by the scale of the transform; a transform with no inverse gives
/// no hit (ztk#1241).
pub fn itemDist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    const m = item.style.attr.transform orelse return localDist(w, item, x, y);
    const inv = xform.invert(m) orelse return std.math.inf(f64);
    const p = xform.apply(inv, x, y);
    return localDist(w, item, p[0], p[1]) * xform.scaleOf(m);
}

fn localDist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    const c = item.coords();
    const a = &item.style.attr;
    const wd = shownWidth(w, item);
    // How far the stroke goes into the shape and out of it (ztk#1256).
    const sp = items.drawnSpan(item.type, a, wd);
    switch (item.type) {
        .rectangle, .oval => {
            const k = items.corners(c);
            const h = sp.out;
            if (item.type == .rectangle) {
                const outer = items.boxDist(.{ k[0] - h, k[1] - h, k[2] + h, k[3] + h }, x, y);
                if (outer > 0 or a.fill != null) return outer;
                // An empty rectangle: the distance to the outline.
                const inner = @min(x - (k[0] + sp.in), (k[2] - sp.in) - x, y - (k[1] + sp.in), (k[3] - sp.in) - y);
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
                if (a.fill != null or edge >= -sp.in) return 0;
                return -edge - sp.in;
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
                const h = if (sp.in != sp.out and items.inPolygon(buf[0..m], x, y)) sp.in else sp.out;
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
            var h = sp.out;
            if (closed and (a.fill != null or sp.in != sp.out)) {
                var poly: [1024][2]f64 = undefined;
                const m = @min(n, poly.len);
                for (0..m) |i| poly[i] = .{ pts.items[i].x, pts.items[i].y };
                if (items.inPolygon(poly[0..m], x, y)) {
                    if (a.fill != null) return 0;
                    h = sp.in;
                }
            }
            return @max(best - h, 0);
        },
        .path => return @import("pathitem.zig").dist(w.app.gpa, item, wd, x, y),
        .text => {
            const q = textFrame(w, item, x, y);
            return @import("extent.zig").textDist(w, item, q[0], q[1]);
        },
        else => {
            const b = itemBox(w, item) orelse return std.math.inf(f64);
            return items.boxDist(.{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) }, x, y);
        },
    }
}
