//! `CANVAS snap X Y ?option value ...?` (ztk#1272, ticket F2 of
//! docs/dev/canvas-scene.md): the best snap of a canvas point to the
//! items near it.
//!
//! The items in the box of the radius come from the spatial index
//! (`search.near`), or from the display list with no index. Each one
//! becomes a shape of `draw/snap.zig` in canvas space, through its
//! `-transform`: the outline of a shape item (`pathitem.segsOf`,
//! flattened), the end points and the middles of its commands, and its
//! box; the box of a text, an image, a bitmap, a window, or a picture;
//! and the base line of each line of a text, turned by `-angle`. The
//! geometry of the candidates and the rule of the best one are in the
//! draw API.
//!
//! Options: `-radius PX` (window pixels, default 8), `-targets LIST`,
//! `-exclude TAGORID`, `-tags TAGEXPR`, `-visible BOOL` and `-unlocked
//! BOOL` (default 1: hidden and disabled items are no target), `-box
//! {X0 Y0 X1 Y1}` (each corner, edge center, and the center of a moving
//! box try the targets; the result has `dx` and `dy`), and `-all`. The
//! handles and the marquee of `ztk::canvas` are never a target. With the
//! canvas option `-grid`, the target `grid` is the nearest point of the
//! grid at any distance: it ranks after the targets of the items and the
//! smart guides, and before `nearest`, so a drawing on a grid snaps to
//! the shapes first. A smart guide on one axis takes the grid on the
//! other.
//!
//! The guides of `CANVAS guide` and the visible artboards are targets too
//! (ztk#1274, ticket F4). The corners, the middles of the edges, and the
//! center of an artboard count as the points of an item. A guide and an
//! edge of an artboard are lines (`draw/lineguide.zig`): they rank after
//! the points and before the smart guides, and a line along one axis
//! leaves the other axis to the nearest line on that axis, then to a smart
//! guide, then to the grid, each within the end of an edge. For an edge,
//! `guides` has its line, as a smart guide gives it; a guide is a line of
//! its own and gives none. `-smart edge` and `-smart center` line up with
//! the artboards as well. The result has an empty `item`, and the name in
//! `name`. `-exclude`, `-tags`, and `-unlocked` count only for items.
//!
//! `-smart LIST` (ztk#1273) turns on the smart guides of
//! `draw/smartguide.zig`: `edge`, `center`, `gap`, `size`, and `angle`,
//! with `-from {X Y}` for `size` and `angle` and `-angles LIST`. Their
//! targets are the boxes of the items in the window and near the point,
//! with the same filters. A target of an item that is not `nearest` wins
//! over a smart guide, and a smart guide wins over `nearest`. The result
//! of a smart guide has the guides to draw, each as x0 y0 x1 y1 in canvas
//! units, and an empty `item` for an angle.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const search = @import("search.zig");
const extent = @import("extent.zig");
const pathitem = @import("pathitem.zig");
const xform = @import("xform.zig");
const view = @import("view.zig");
const options = @import("../options.zig");
const pathdata = @import("../draw/pathdata.zig");
const snap = @import("../draw/snap.zig");
const smartguide = @import("../draw/smartguide.zig");
const lineguide = @import("../draw/lineguide.zig");
const guide = @import("guide.zig");
const Value = ztcl.Value;
const ItemT = canvas.ItemT;
const P = pathdata.P;

const kind_names = "point, midpoint, nearest, crossing, center, corner, edgecenter, baseline, grid, guide, or artboard";
const smart_names = "edge, center, gap, size, or angle";

/// The dictionary of a snap: the point, the item (empty for none), the
/// kind, the distance, the guides, with `d` the move of a box, and with
/// `name` the name of a guide or of an artboard.
fn dictOf(it: *ztcl.Interp, p: P, item: Value, kind: []const u8, dist: f64, guides: Value, d: ?P, name: ?[]const u8) ztcl.Error!Value {
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{
        .{ .str = "x" },        .{ .str = try options.formatDouble(a, p[0]) },
        .{ .str = "y" },        .{ .str = try options.formatDouble(a, p[1]) },
        .{ .str = "item" },     item,
        .{ .str = "kind" },     .{ .str = kind },
        .{ .str = "distance" }, .{ .str = try options.formatDouble(a, dist) },
        .{ .str = "guides" },   guides,
    });
    if (d) |dd| try words.appendSlice(a, &.{ .{ .str = "dx" }, .{ .str = try options.formatDouble(a, dd[0]) }, .{ .str = "dy" }, .{ .str = try options.formatDouble(a, dd[1]) } });
    if (name) |n| try words.appendSlice(a, &.{ .{ .str = "name" }, .{ .str = n } });
    return ztcl.value.wrapList(a, words.items);
}

/// The lines of the feedback as a list of lists of x0 y0 x1 y1.
fn guideLines(it: *ztcl.Interp, guides: []const smartguide.Guide) ztcl.Error!Value {
    const a = it.alloc();
    const lines = try a.alloc(Value, guides.len);
    for (guides, lines) |g, *o| {
        var four: [4]Value = undefined;
        for (g, &four) |x, *f| f.* = .{ .str = try options.formatDouble(a, x) };
        o.* = try ztcl.value.wrapList(a, try a.dupe(Value, &four));
    }
    return ztcl.value.wrapList(a, lines);
}

/// The dictionary of a smart guide.
fn smartDict(it: *ztcl.Interp, q: P, r: smartguide.Result, who: Owners, with_d: bool) ztcl.Error!Value {
    var item: Value = .{ .str = "" };
    var name: ?[]const u8 = null;
    if (r.target) |ti| {
        const items = who.ids.len - who.pages;
        if (ti < items) item = .{ .int = who.ids[ti] } else name = try boardName(it, who.w, who.ids[ti]);
    }
    return dictOf(it, .{ q[0] + r.d[0], q[1] + r.d[1] }, item, @tagName(r.kind), r.dist, try guideLines(it, r.guides), if (with_d) r.d else null, name);
}

/// The owners of the boxes of the smart guides: the ids of the items, and
/// at the end the indexes of the artboards.
const Owners = struct { w: *Widget, ids: []const u32, pages: usize };

/// A copy of the name of an artboard, as a script can keep the result.
fn boardName(it: *ztcl.Interp, w: *Widget, index: u32) ztcl.Error![]const u8 {
    return try it.alloc().dupe(u8, canvas.dataOf(w).artboards.names()[index]);
}

fn mapPt(m: ?xform.Mat, p: P) P {
    return if (m) |t| xform.apply(t, p[0], p[1]) else p;
}

/// The shape of an item in canvas space, in the arena `a`.
fn shapeOf(w: *Widget, a: std.mem.Allocator, item: *ItemT) !?snap.Shape {
    const m = item.style.attr.transform;
    switch (item.type) {
        .line, .polygon, .rectangle, .oval, .arc, .path => {
            const segs = (try pathitem.segsOf(a, item)) orelse return null;
            var points: std.ArrayListUnmanaged(P) = .empty;
            var mids: std.ArrayListUnmanaged(P) = .empty;
            var cur: P = .{ 0, 0 };
            var start: P = .{ 0, 0 };
            for (segs) |sg| {
                switch (sg) {
                    .line => |p| try mids.append(a, mapPt(m, .{ (cur[0] + p[0]) / 2, (cur[1] + p[1]) / 2 })),
                    .cubic => |c| try mids.append(a, mapPt(m, pathdata.cubicAt(cur, c[0], c[1], c[2], 0.5))),
                    .quad => |q| try mids.append(a, mapPt(m, pathdata.quadAt(cur, q[0], q[1], 0.5))),
                    .close => if (cur[0] != start[0] or cur[1] != start[1]) try mids.append(a, mapPt(m, .{ (cur[0] + start[0]) / 2, (cur[1] + start[1]) / 2 })),
                    else => {},
                }
                if (sg == .move) start = sg.move;
                if (sg.end()) |p| {
                    // An oval and a rectangle have corners, not points.
                    if (item.type != .oval and item.type != .rectangle) try points.append(a, mapPt(m, p));
                    cur = p;
                } else cur = start;
            }
            const f = try pathdata.flatten(a, segs, pathitem.tolerance);
            var lines: std.ArrayListUnmanaged(snap.Line) = .empty;
            var box: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
            for (f.subs) |s| {
                const pts = try a.alloc(P, s.pts.len);
                for (s.pts, pts) |q, *o| {
                    o.* = mapPt(m, q);
                    box = .{ @min(box[0], o[0]), @min(box[1], o[1]), @max(box[2], o[0]), @max(box[3], o[1]) };
                }
                try lines.append(a, .{ .pts = pts, .closed = s.closed });
            }
            // A rectangle and an oval without a turn: the box of the coords.
            if ((item.type == .rectangle or item.type == .oval) and m == null) {
                const c = item.coords();
                box = .{ @min(c[0], c[2]), @min(c[1], c[3]), @max(c[0], c[2]), @max(c[1], c[3]) };
            }
            const has_box = box[0] <= box[2];
            return .{ .lines = lines.items, .points = points.items, .mids = mids.items, .box = if (has_box) box else null };
        },
        .text => {
            const b = extent.itemBox(w, item) orelse return null;
            // A text along a path has no straight base line.
            if (@import("along.zig").on(item)) return .{ .lines = &.{}, .box = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) } };
            const tc = extent.textLayout(w, item, 1) catch return null;
            const e = item.ex().extent;
            const c = item.coords();
            const r = std.math.degreesToRadians(item.style.attr.angle);
            const cs = @cos(r);
            const sn = @sin(r);
            const turn = struct {
                fn f(px: f64, py: f64, k: f64, s: f64, q: P) P {
                    const dx = q[0] - px;
                    const dy = q[1] - py;
                    return .{ px + dx * k + dy * s, py - dx * s + dy * k };
                }
            }.f;
            var bls: std.ArrayListUnmanaged([2]P) = .empty;
            for (tc.runs, 0..) |*run, li| {
                const x0 = e[0] + @import("textedit.zig").lineShift(item, tc, li);
                const y = e[1] + tc.top(li) + tc.rise(li);
                const x1 = x0 + @as(f64, @floatFromInt(run.width));
                try bls.append(a, .{ mapPt(m, turn(c[0], c[1], cs, sn, .{ x0, y })), mapPt(m, turn(c[0], c[1], cs, sn, .{ x1, y })) });
            }
            return .{ .lines = &.{}, .box = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) }, .baselines = bls.items };
        },
        .group => return null,
        .image, .bitmap, .window, .picture => {
            const b = extent.itemBox(w, item) orelse return null;
            return .{ .lines = &.{}, .box = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) } };
        },
    }
}

/// The union of the boxes of the shapes of the items that match `v`, as
/// the snap sees its targets: with no width of an outline. Null with no
/// item. A moving box of `-box` from it snaps edge to edge.
pub fn shapeBox(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!?[4]f64 {
    const a = it.alloc();
    var out: ?[4]f64 = null;
    for (try search.matching(w, it, v)) |item| {
        if (item.deleted) continue;
        const sh = (shapeOf(w, a, item) catch return error.OutOfMemory) orelse continue;
        const b = sh.box orelse continue;
        out = if (out) |o| .{ @min(o[0], b[0]), @min(o[1], b[1]), @max(o[2], b[2]), @max(o[3], b[3]) } else b;
    }
    return out;
}

fn overlaps(b: [4]i32, area: [4]f64) bool {
    return !(@as(f64, @floatFromInt(b[2])) < area[0] - 1 or @as(f64, @floatFromInt(b[0])) > area[2] + 1 or @as(f64, @floatFromInt(b[3])) < area[1] - 1 or @as(f64, @floatFromInt(b[1])) > area[3] + 1);
}

fn hasTagStr(item: *const ItemT, t: []const u8) bool {
    return item.hasTag(t);
}

fn contains(list: []const *ItemT, item: *ItemT) bool {
    return std.mem.indexOfScalar(*ItemT, list, item) != null;
}

/// The dictionary of a point of an item or of an artboard.
fn candDict(it: *ztcl.Interp, w: *Widget, h: Hit, ids: []const u32, with_d: bool) ztcl.Error!Value {
    const d: ?P = if (with_d) h.d else null;
    if (h.c.kind == .artboard) return dictOf(it, h.c.p, .{ .str = "" }, "artboard", h.c.dist, .{ .str = "" }, d, try boardName(it, w, h.c.shape));
    return dictOf(it, h.c.p, .{ .int = ids[h.c.shape] }, @tagName(h.c.kind), h.c.dist, .{ .str = "" }, d, null);
}

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} snap x y ?option value ...?\"", .{w.path});
    const a = it.alloc();
    const q: P = .{ try it.real(args[0]), try it.real(args[1]) };
    var radius_px: f64 = 8;
    var targets = snap.Targets.full;
    var exclude: []*ItemT = &.{};
    var only: ?[]*ItemT = null;
    var visible = true;
    var unlocked = true;
    var box: ?[4]f64 = null;
    var all = false;
    var smart = smartguide.Kinds.empty;
    var from: ?P = null;
    var angles: []const f64 = &.{ 0, 45, 90 };
    var k: usize = 2;
    while (k < args.len) : (k += 1) {
        const opt = try it.str(args[k]);
        if (std.mem.eql(u8, opt, "-all")) {
            all = true;
            continue;
        }
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{opt});
        k += 1;
        const v = args[k];
        if (std.mem.eql(u8, opt, "-radius")) {
            radius_px = try it.real(v);
            if (!(radius_px >= 0 and radius_px <= 10000)) return it.fail("the radius must be from 0 to 10000 pixels", .{});
        } else if (std.mem.eql(u8, opt, "-targets")) {
            targets = snap.Targets.empty;
            for (try it.list(v)) |tv| {
                const t = try it.str(tv);
                targets.insert(std.meta.stringToEnum(snap.Kind, t) orelse return it.fail("bad target \"{s}\": must be " ++ kind_names, .{t}));
            }
        } else if (std.mem.eql(u8, opt, "-exclude")) {
            exclude = try search.matching(w, it, v);
        } else if (std.mem.eql(u8, opt, "-tags")) {
            only = try search.matching(w, it, v);
        } else if (std.mem.eql(u8, opt, "-visible")) {
            const t = try it.str(v);
            visible = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        } else if (std.mem.eql(u8, opt, "-unlocked")) {
            const t = try it.str(v);
            unlocked = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        } else if (std.mem.eql(u8, opt, "-box")) {
            const l = try it.list(v);
            if (l.len != 4) return it.fail("bad box \"{s}\": must be x0 y0 x1 y1", .{try it.str(v)});
            var b: [4]f64 = undefined;
            for (l, &b) |x, *o| o.* = try it.real(x);
            box = b;
        } else if (std.mem.eql(u8, opt, "-smart")) {
            smart = smartguide.Kinds.empty;
            for (try it.list(v)) |tv| {
                const t = try it.str(tv);
                smart.insert(std.meta.stringToEnum(smartguide.Kind, t) orelse return it.fail("bad smart guide \"{s}\": must be " ++ smart_names, .{t}));
            }
        } else if (std.mem.eql(u8, opt, "-from")) {
            const l = try it.list(v);
            if (l.len != 2) return it.fail("bad point \"{s}\": must be x y", .{try it.str(v)});
            from = .{ try it.real(l[0]), try it.real(l[1]) };
        } else if (std.mem.eql(u8, opt, "-angles")) {
            const l = try it.list(v);
            const out = try a.alloc(f64, l.len);
            for (l, out) |x, *o| o.* = try it.real(x);
            angles = out;
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -all, -angles, -box, -exclude, -from, -radius, -smart, -tags, -targets, -unlocked, or -visible", .{opt});
    }
    const r = radius_px / view.zoom(w);
    // The points that look for a target: q, or the nine points of a box.
    var sources: std.ArrayListUnmanaged(P) = .empty;
    if (box) |b| {
        try sources.appendSlice(a, &boxPoints(b));
    } else try sources.append(a, q);
    var area: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
    for (sources.items) |p| area = .{ @min(area[0], p[0] - r), @min(area[1], p[1] - r), @max(area[2], p[0] + r), @max(area[3], p[1] + r) };
    // The smart guides look at the items in the window too.
    const use_smart = smart.count() > 0;
    var smart_area = area;
    if (use_smart) {
        const o = view.origin(w);
        const ws = view.winSize(w);
        const z = view.zoom(w);
        smart_area = .{ @min(area[0], o[0]), @min(area[1], o[1]), @max(area[2], o[0] + ws[0] / z), @max(area[3], o[1] + ws[1] / z) };
    }
    // The items near: from the index, or each item.
    const d = canvas.dataOf(w);
    var near: std.ArrayListUnmanaged(*ItemT) = .empty;
    if (search.near(w, a, smart_area, .point)) |cs| {
        try near.appendSlice(a, cs);
    } else {
        var iter = d.order.iterator();
        while (iter.next()) |item| try near.append(a, item);
    }
    var shapes: std.ArrayListUnmanaged(snap.Shape) = .empty;
    var ids: std.ArrayListUnmanaged(u32) = .empty;
    var boxes: std.ArrayListUnmanaged([4]f64) = .empty;
    var box_ids: std.ArrayListUnmanaged(u32) = .empty;
    for (near.items) |item| {
        if (item.deleted) continue;
        const st = search.effState(w, item);
        if (visible and st == .hidden) continue;
        if (unlocked and (st == .disabled or @import("layers.zig").locked(w, item))) continue;
        // The marks of a screen layer are no target.
        if (@import("layers.zig").onScreen(w, item)) continue;
        if (hasTagStr(item, "ztk::handle") or hasTagStr(item, "ztk::marquee")) continue;
        if (contains(exclude, item)) continue;
        if (only) |o| if (!contains(o, item)) continue;
        const b = extent.itemBox(w, item) orelse continue;
        const in_area = overlaps(b, area);
        const in_smart = use_smart and overlaps(b, smart_area);
        if (!in_area and !in_smart) continue;
        const sh = (shapeOf(w, a, item) catch return error.OutOfMemory) orelse continue;
        if (in_area) {
            try shapes.append(a, sh);
            try ids.append(a, item.id);
        }
        if (in_smart) if (sh.box) |sb| {
            try boxes.append(a, sb);
            try box_ids.append(a, item.id);
        };
    }
    // The artboards near: their points and their edges, and at the end of
    // the boxes their boxes for the smart guides.
    var pages: usize = 0;
    var boards: std.ArrayListUnmanaged(u32) = .empty;
    if (targets.contains(.artboard)) for (d.artboards.map.values(), 0..) |*ab, i| {
        if ((visible and !ab.visible) or !ab.hasBox()) continue;
        if (touches(ab.box, area)) try boards.append(a, @intCast(i));
        if (use_smart and touches(ab.box, smart_area)) {
            try boxes.append(a, ab.box);
            try box_ids.append(a, @intCast(i));
            pages += 1;
        }
    };
    // The candidates of each source point, with the move from the source.
    var hits: std.ArrayListUnmanaged(Hit) = .empty;
    var cands: std.ArrayListUnmanaged(snap.Cand) = .empty;
    for (sources.items) |src| {
        cands.clearRetainingCapacity();
        snap.candidates(a, shapes.items, src, r, targets, &cands) catch return error.OutOfMemory;
        for (cands.items) |c| try hits.append(a, .{ .c = c, .d = .{ c.p[0] - src[0], c.p[1] - src[1] } });
        for (boards.items) |bi| for (boxPoints(d.artboards.map.values()[bi].box)) |p| {
            const dd: P = .{ p[0] - src[0], p[1] - src[1] };
            const dist = std.math.hypot(dd[0], dd[1]);
            if (dist <= r) try hits.append(a, .{ .c = .{ .p = p, .kind = .artboard, .shape = bi, .dist = dist }, .d = dd });
        };
    }
    const S = struct {
        fn less(_: void, x: Hit, y: Hit) bool {
            return snap.better({}, x.c, y.c);
        }
    };
    sort.stable(Hit, hits.items, {}, S.less);
    const with_d = box != null;
    const query: smartguide.Query = .{
        .q = q,
        .box = box,
        .from = from,
        .r = r,
        .kinds = smart,
        .angles = angles,
        .pages = pages,
    };
    const who: Owners = .{ .w = w, .ids = box_ids.items, .pages = pages };
    var sg: ?smartguide.Result = if (use_smart) (smartguide.solve(a, boxes.items, query) catch return error.OutOfMemory) else null;
    const grid: ?Hit = if (targets.contains(.grid)) if (d.grid) |g| gridHit(g, sources.items) else null else null;
    // The guides, and the edges of the artboards.
    var lines: std.ArrayListUnmanaged(lineguide.Line) = .empty;
    if (targets.contains(.guide) and !(visible and guide.hidden(w))) for (d.guides.list.items, 0..) |g, i| {
        var l = g.place.line();
        l.owner = @intCast(i);
        try lines.append(a, l);
    };
    for (boards.items) |bi| try lines.appendSlice(a, &lineguide.edges(d.artboards.map.values()[bi].box, bi));
    const line: ?Value = if (lineguide.solve(lines.items, sources.items, r)) |h| try lineDict(it, w, lines.items, sources.items, h, boxes.items, query, grid) else null;
    // A guide on one axis leaves the other axis to the grid.
    if (sg) |*s| if (grid) |gh| for (0..2) |ax| if (!s.axes[ax]) {
        s.d[ax] = gh.d[ax];
    };
    // The candidates of items other than `nearest` come before a line and
    // a smart guide, then the grid, and `nearest` last.
    var firm: usize = 0;
    while (firm < hits.items.len and hits.items[firm].c.kind != .nearest) firm += 1;
    if (!all) {
        if (firm > 0) {
            const h = hits.items[0];
            return candDict(it, w, h, ids.items, with_d);
        }
        if (line) |v| return v;
        if (sg) |s| return smartDict(it, q, s, who, with_d);
        if (grid) |h| return gridDict(it, h, with_d);
        if (hits.items.len > 0) {
            const h = hits.items[0];
            return candDict(it, w, h, ids.items, with_d);
        }
        return Value.empty;
    }
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (hits.items, 0..) |h, i| {
        if (i == firm) try softer(it, &out, q, line, sg, grid, who, with_d);
        try out.append(a, try candDict(it, w, h, ids.items, with_d));
    }
    if (firm == hits.items.len) try softer(it, &out, q, line, sg, grid, who, with_d);
    return ztcl.value.wrapList(a, out.items);
}

const Hit = struct { c: snap.Cand, d: P };

/// The nine points of a box that snap: the corners, the middles of the
/// edges, and the center.
fn boxPoints(b: [4]f64) [9]P {
    const mx = (b[0] + b[2]) / 2;
    const my = (b[1] + b[3]) / 2;
    return .{ .{ b[0], b[1] }, .{ mx, b[1] }, .{ b[2], b[1] }, .{ b[0], my }, .{ mx, my }, .{ b[2], my }, .{ b[0], b[3] }, .{ mx, b[3] }, .{ b[2], b[3] } };
}

fn touches(b: [4]f64, area: [4]f64) bool {
    return b[0] <= area[2] and b[2] >= area[0] and b[1] <= area[3] and b[3] >= area[1];
}

/// The line of an edge of an artboard for the feedback, in the form of a
/// smart guide: through the edge and the moved point or box `now`. Null
/// for a guide, which is a line of its own.
fn edgeLine(l: lineguide.Line, now: [4]f64) ?smartguide.Guide {
    const s = l.seg orelse return null;
    const free: usize = l.free orelse return null;
    return smartguide.across(1 - free, l.p[1 - free], @min(s[0], now[free]), @max(s[1], now[free + 2]));
}

/// The dictionary of a snap to a guide or to an edge of an artboard. A line
/// along one axis leaves the other axis to the nearest line on that axis,
/// then to the smart guides of `query`, then to the grid. No move goes past
/// the end of an edge.
fn lineDict(it: *ztcl.Interp, w: *Widget, lines: []const lineguide.Line, sources: []const P, h: lineguide.Hit, boxes: []const [4]f64, query: smartguide.Query, grid: ?Hit) ztcl.Error!Value {
    const a = it.alloc();
    const l = lines[h.line];
    var p = h.p;
    var d = h.d;
    var other = h.other;
    var smart: []const smartguide.Guide = &.{};
    if (other == null) if (l.free) |free| {
        const ax: usize = free;
        if (lineguide.second(lines, sources, h, query.r)) |s| {
            other = s.line;
            p[ax] = s.to;
            d[ax] += s.move;
        } else {
            var more: ?f64 = null;
            // The query after the move to the line, on the free axis only.
            var qr = query;
            qr.q = .{ query.q[0] + d[0], query.q[1] + d[1] };
            if (query.box) |b| qr.box = .{ b[0] + d[0], b[1] + d[1], b[2] + d[0], b[3] + d[1] };
            qr.axes = .{ ax == 0, ax == 1 };
            if (smartguide.solve(a, boxes, qr) catch return error.OutOfMemory) |s| if (l.holds(moved(p, ax, s.d[ax]))) {
                more = s.d[ax];
                smart = s.guides;
            };
            if (more == null) if (grid) |g| if (l.holds(moved(p, ax, g.d[ax]))) {
                more = g.d[ax];
            };
            p = moved(p, ax, more orelse 0);
            d = moved(d, ax, more orelse 0);
        }
    };
    const now: [4]f64 = if (query.box) |b| .{ b[0] + d[0], b[1] + d[1], b[2] + d[0], b[3] + d[1] } else .{ p[0], p[1], p[0], p[1] };
    var guides: std.ArrayListUnmanaged(smartguide.Guide) = .empty;
    if (edgeLine(l, now)) |g| try guides.append(a, g);
    if (other) |i| if (edgeLine(lines[i], now)) |g| try guides.append(a, g);
    try guides.appendSlice(a, smart);
    const name = if (l.board) try boardName(it, w, l.owner) else try guide.nameOf(a, canvas.dataOf(w).guides.list.items[l.owner]);
    return dictOf(it, p, .{ .str = "" }, if (l.board) "artboard" else "guide", std.math.hypot(d[0], d[1]), try guideLines(it, guides.items), if (query.box != null) d else null, name);
}

/// The point after a move along one axis.
fn moved(p: P, ax: usize, by: f64) P {
    var out = p;
    out[ax] += by;
    return out;
}

/// The line, the smart guide, and the grid, in that order, for `-all`.
fn softer(it: *ztcl.Interp, out: *std.ArrayListUnmanaged(Value), q: P, line: ?Value, sg: ?smartguide.Result, grid: ?Hit, who: Owners, with_d: bool) ztcl.Error!void {
    if (line) |v| try out.append(it.alloc(), v);
    if (sg) |s| try out.append(it.alloc(), try smartDict(it, q, s, who, with_d));
    if (grid) |h| try out.append(it.alloc(), try gridDict(it, h, with_d));
}

/// The nearest point of the grid G (dx dy x0 y0) to a source point: of
/// the nine points of a box, the one with the smallest move.
fn gridHit(g: [4]f64, sources: []const P) ?Hit {
    var best: ?Hit = null;
    for (sources) |src| {
        const p: P = .{ g[2] + @round((src[0] - g[2]) / g[0]) * g[0], g[3] + @round((src[1] - g[3]) / g[1]) * g[1] };
        const dd: P = .{ p[0] - src[0], p[1] - src[1] };
        const dist = @sqrt(dd[0] * dd[0] + dd[1] * dd[1]);
        if (best == null or dist < best.?.c.dist) best = .{ .c = .{ .p = p, .kind = .grid, .shape = 0, .dist = dist }, .d = dd };
    }
    return best;
}

fn gridDict(it: *ztcl.Interp, h: Hit, with_d: bool) ztcl.Error!Value {
    return dictOf(it, h.c.p, .{ .str = "" }, "grid", h.c.dist, .{ .str = "" }, if (with_d) h.d else null, null);
}
