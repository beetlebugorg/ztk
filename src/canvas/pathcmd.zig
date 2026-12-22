//! The subcommand `CANVAS path` (tickets C1 and C5 of
//! docs/dev/canvas-scene.md, ztk#1252): `data`, `flatten`, `reverse`,
//! `point`, and `outline`.
//!
//! `data` gives the path data of a path, a polygon, a line, a rectangle,
//! an oval, or an arc (`pathitem.segsOf`). `flatten` gives it with lines
//! only. `reverse` turns each path, line, and polygon the other way.
//! `point` walks the flattened outline to a fraction of its length.
//! `outline` makes a new path item of the stroke of each item: the
//! pieces of `strokeInto` of the painter, each one turned the same way,
//! so the nonzero rule fills their union. `fromtext` makes a new path
//! item of the glyph outlines of each text item (`draw/glyphs.zig`), at
//! the places of the paint, turned by `-angle`. `unite`, `subtract`,
//! `intersect`, and `exclude` make one path item of the regions of their
//! items with `draw/boolean.zig` (ztk#1251), in the space of the bottom
//! item, so its options and its `-transform` stay.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const path = @import("../path.zig");
const items = @import("items.zig");
const pathdata = @import("../draw/pathdata.zig");
const boolean = @import("../draw/boolean.zig");
const crossings = @import("../draw/crossings.zig");
const pathitem = @import("pathitem.zig");
const xform = @import("xform.zig");
const along = @import("along.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const createItem = @import("create.zig").createItem;
const first = @import("search.zig").first;
const matching = @import("search.zig").matching;
const shownWidth = @import("search.zig").shownWidth;
const setCoords = @import("create.zig").setCoords;
const touch = @import("extent.zig").touch;
const dbl = @import("subcommands.zig").dbl;
const strokeInto = @import("painter.zig").strokeInto;

/// The tolerance of `flatten` and `outline` with no other value: a
/// quarter of a point.
const default_tolerance = 0.25;

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path data|exclude|flatten|fromtext|intersect|outline|point|reverse|subtract|unite tagOrId ?arg ...?\"", .{w.path});
    const sub = try it.str(args[0]);
    const rest = args[2..];
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "data")) {
        if (rest.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path data tagOrId ?-canvas?\"", .{w.path});
        const on_canvas = try canvasFlag(it, rest);
        const item = (try first(w, it, args[1])) orelse return Value.empty;
        const segs = (try segsOf(it, item)) orelse return Value.empty;
        if (on_canvas) if (item.style.attr.transform) |m| return try flatText(it, segs, default_tolerance, m);
        return .{ .str = pathdata.format(a, segs) catch return error.OutOfMemory };
    }
    if (std.mem.eql(u8, sub, "flatten")) {
        if (rest.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path flatten tagOrId ?tolerance?\"", .{w.path});
        const tol = if (rest.len == 1) try dbl(it, rest[0]) else default_tolerance;
        if (!(tol > 0)) return it.fail("bad tolerance \"{s}\": must be a number above 0", .{try it.str(rest[0])});
        const item = (try first(w, it, args[1])) orelse return Value.empty;
        const segs = (try segsOf(it, item)) orelse return Value.empty;
        return try flatText(it, segs, tol, null);
    }
    if (std.mem.eql(u8, sub, "reverse")) {
        if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path reverse tagOrId\"", .{w.path});
        for (try matching(w, it, args[1])) |item| try reverse(w, it, item);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "point")) {
        if (rest.len < 1 or rest.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path point tagOrId fraction ?-canvas?\"", .{w.path});
        const t = try dbl(it, rest[0]);
        const on_canvas = try canvasFlag(it, rest[1..]);
        const item = (try first(w, it, args[1])) orelse return Value.empty;
        const segs = (try segsOf(it, item)) orelse return Value.empty;
        const f = pathdata.flatten(a, segs, pathitem.tolerance) catch return error.OutOfMemory;
        if (on_canvas) if (item.style.attr.transform) |m| for (f.all) |*q| {
            q.* = xform.apply(m, q[0], q[1]);
        };
        const r = pathdata.pointAt(f, t) orelse return Value.empty;
        return try ztcl.value.newList(a, &.{
            .{ .str = try options.formatDouble(a, r.p[0]) },
            .{ .str = try options.formatDouble(a, r.p[1]) },
            .{ .str = try options.formatDouble(a, r.angle) },
        });
    }
    if (std.mem.eql(u8, sub, "fromtext")) {
        if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path fromtext tagOrId\"", .{w.path});
        var ids: std.ArrayListUnmanaged(Value) = .empty;
        for (try matching(w, it, args[1])) |item| if (try fromText(w, it, item)) |id| try ids.append(a, id);
        return try ztcl.value.wrapList(a, ids.items);
    }
    if (std.mem.eql(u8, sub, "outline")) {
        if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path outline tagOrId\"", .{w.path});
        var ids: std.ArrayListUnmanaged(Value) = .empty;
        for (try matching(w, it, args[1])) |item| if (try outline(w, it, item)) |id| try ids.append(a, id);
        return try ztcl.value.wrapList(a, ids.items);
    }
    if (std.meta.stringToEnum(boolean.Op, sub)) |op| return try combine(w, it, op, args);
    return it.fail("bad path command \"{s}\": must be data, exclude, flatten, fromtext, intersect, outline, point, reverse, subtract, or unite", .{sub});
}

fn canvasFlag(it: *ztcl.Interp, rest: []const Value) ztcl.Error!bool {
    if (rest.len == 0) return false;
    const s = try it.str(rest[0]);
    if (std.mem.eql(u8, s, "-canvas")) return true;
    return options.failCode(it, "TCL LOOKUP INDEX option", s, "bad option \"{s}\": must be -canvas", .{s});
}

/// The segments of an item in the arena of the interpreter, or null for
/// a type with no path.
fn segsOf(it: *ztcl.Interp, item: *ItemT) ztcl.Error!?[]pathdata.Seg {
    return pathitem.segsOf(it.alloc(), item) catch return error.OutOfMemory;
}

/// Path data with lines only, after the matrix `m`.
fn flatText(it: *ztcl.Interp, segs: []const pathdata.Seg, tol: f64, m: ?xform.Mat) ztcl.Error!Value {
    const a = it.alloc();
    const f = pathdata.flatten(a, segs, tol) catch return error.OutOfMemory;
    var out: std.ArrayListUnmanaged(pathdata.Seg) = .empty;
    for (f.subs) |s| {
        for (s.pts, 0..) |q0, i| {
            const q = if (m) |mm| xform.apply(mm, q0[0], q0[1]) else q0;
            try out.append(a, if (i == 0) .{ .move = q } else .{ .line = q });
        }
        if (s.closed) try out.append(a, .close);
    }
    return .{ .str = pathdata.format(a, out.items) catch return error.OutOfMemory };
}

/// The items of a boolean operation in display order: the matches of a
/// tag or an ID, or of each word of a list when no item has the whole
/// word as a tag. An item with no path data is not in it.
pub fn operandsOf(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]*ItemT {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    const whole = try matching(w, it, v);
    for (whole) |item| if (pathitem.hasSegs(item)) try out.append(a, item);
    if (whole.len > 0 or std.mem.indexOfAny(u8, try it.str(v), " \t\n") == null) return out.items;
    var set: std.AutoHashMapUnmanaged(*ItemT, void) = .empty;
    for (try it.list(v)) |word| for (try matching(w, it, word)) |item| if (pathitem.hasSegs(item)) try set.put(a, item, {});
    var order = @import("canvas.zig").dataOf(w).order.iterator();
    while (order.next()) |item| if (set.contains(item)) try out.append(a, item);
    return out.items;
}

/// Gives the work of a boolean operation to the compute limit.
const Budget = struct {
    it: *ztcl.Interp,
    failed: ?ztcl.Error = null,

    fn spend(ctx: *anyopaque, units: u64) error{Limit}!void {
        const b: *Budget = @ptrCast(@alignCast(ctx));
        b.it.spendUnits(units) catch |e| {
            b.failed = e;
            return error.Limit;
        };
    }
};

/// `unite`, `subtract`, `intersect`, and `exclude`: a new path item at
/// the top of the order with the options of the bottom item, and then
/// the delete of the items. An item with no path data stays out of it.
/// No item comes from a result with no area.
fn combine(w: *Widget, it: *ztcl.Interp, op: boolean.Op, args: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    const create = @import("create.zig");
    var opts = args[2..];
    const keep = opts.len > 0 and std.mem.eql(u8, try it.str(opts[0]), "-keep");
    if (keep) opts = opts[1..];
    for (0..(opts.len + 1) / 2) |i| {
        const name = try it.str(opts[2 * i]);
        const o = items.optsOf(.path)[try create.findOpt(it, items.optsOf(.path), name)];
        if (o.field == .d) return it.fail("option \"-d\" is not allowed: the operation gives the path data", .{});
        if (2 * i + 1 == opts.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
    }

    var used: std.ArrayListUnmanaged(*ItemT) = .empty;
    var operands: std.ArrayListUnmanaged(boolean.Operand) = .empty;
    for (try operandsOf(w, it, args[1])) |item| {
        const segs = (try segsOf(it, item)) orelse continue;
        try used.append(a, item);
        try operands.append(a, .{ .segs = segs, .rule = if (item.style.attr.fill_rule == .evenodd) .evenodd else .nonzero });
    }
    if (used.items.len == 0) return Value.empty;
    const bottom = used.items[0];
    // From the space of each item to the one of the bottom item.
    const home = bottom.style.attr.transform orelse xform.identity;
    const back = xform.invert(home) orelse return it.fail("can't {s} the items: the transform of the bottom item has no inverse", .{@tagName(op)});
    for (operands.items, used.items) |*o, item| {
        const m = item.style.attr.transform orelse xform.identity;
        if (!std.meta.eql(m, home)) o.matrix = xform.mul(back, m);
    }
    var budget: Budget = .{ .it = it };
    var meter: crossings.Meter = .{ .ctx = &budget, .spend = Budget.spend };
    const segs = boolean.combine(a, &meter, op, operands.items) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Limit => return budget.failed.?,
        error.Range => return it.fail("can't {s} the items: the coordinates are out of range", .{@tagName(op)}),
        error.Small => return it.fail("can't {s} the items: an item is too small next to the others", .{@tagName(op)}),
        error.Unstable => return it.fail("can't {s} the items: too many outlines cross too close to each other", .{@tagName(op)}),
    };
    var result = Value.empty;
    if (segs.len > 0) {
        var words: std.ArrayListUnmanaged(Value) = .empty;
        try words.appendSlice(a, &.{ .{ .str = w.path }, .{ .str = "create" }, .{ .str = "path" } });
        try words.append(a, .{ .str = pathdata.format(a, segs) catch return error.OutOfMemory });
        const from = items.optsOf(bottom.type);
        for (items.optsOf(.path)) |o| {
            if (o.field == .d) continue;
            // The stroke of a line and of an open arc is on the center with
            // each `-strokealign`, and the new path is closed.
            if (o.field == .stroke_align and items.openShape(bottom.type, &bottom.style.attr)) continue;
            const i = for (from, 0..) |f, i| {
                if (std.mem.eql(u8, f.name, o.name)) break i;
            } else continue;
            const text = try create.itemOptText(bottom, it, i);
            if (std.mem.eql(u8, text, items.defaultOf(.path, o, it.tcl9()))) continue;
            try words.appendSlice(a, &.{ .{ .str = o.name }, .{ .str = text } });
        }
        // The -fill of a line is its stroke. The new path is filled with
        // it, as the path of `outline`.
        if (bottom.type == .line) try words.appendSlice(a, &.{ .{ .str = "-outline" }, .{ .str = "" } });
        try words.appendSlice(a, opts);
        result = try createItem(w, it, words.items);
    }
    if (!keep) {
        for (used.items) |item| {
            item.deleted = true;
            create.deleteItem(w, item);
        }
        @import("canvas.zig").changed(w);
    }
    return result;
}

fn reverse(w: *Widget, it: *ztcl.Interp, item: *ItemT) ztcl.Error!void {
    const gpa = w.app.gpa;
    switch (item.type) {
        .path => {
            const r = pathdata.reverse(gpa, item.pathSegs()) catch return error.OutOfMemory;
            errdefer gpa.free(r);
            const pts = try it.alloc().alloc(f64, 2 * pathdata.pointCount(r));
            pathdata.points(r, pts);
            try setCoords(w, item, pts);
            gpa.free(item.exm().segs);
            item.exm().segs = r;
        },
        .line, .polygon => {
            const c = item.coords();
            const n = c.len / 2;
            for (0..n / 2) |i| {
                const j = n - 1 - i;
                std.mem.swap(f64, &c[2 * i], &c[2 * j]);
                std.mem.swap(f64, &c[2 * i + 1], &c[2 * j + 1]);
            }
        },
        else => return,
    }
    touch(w, item);
}

/// A new path item of the outline of the stroke of `item`, filled with
/// the color of the stroke, at the top of the order. Null for an item with no
/// stroke.
fn outline(w: *Widget, it: *ztcl.Interp, item: *ItemT) ztcl.Error!?Value {
    const a = it.alloc();
    const at = &item.style.attr;
    const color_opt: []const u8 = if (item.type == .line) "-fill" else "-outline";
    const color = try @import("create.zig").itemOptText(item, it, try @import("create.zig").findOpt(it, items.optsOf(item.type), color_opt));
    if (color.len == 0) return null;
    const wd = shownWidth(w, item);
    if (!(wd > 0)) return null;
    const segs = (try segsOf(it, item)) orelse return null;
    const f = pathdata.flatten(a, segs, pathitem.tolerance) catch return error.OutOfMemory;
    var sh: path.Shape = .{};
    const m = at.transform orelse xform.identity;
    const k = xform.scaleOf(m);
    const cap: items.Cap = if (item.type == .line or item.type == .path) at.cap else .butt;
    const join: items.Join = switch (item.type) {
        .line, .polygon, .path => at.join,
        else => .miter,
    };
    for (f.subs) |s| {
        const pts = try a.alloc(path.Pt, s.pts.len);
        for (s.pts, pts) |q, *o| {
            const g = xform.apply(m, q[0], q[1]);
            o.* = .{ .x = @floatCast(g[0]), .y = @floatCast(g[1]) };
        }
        strokeInto(a, &sh, pts, @floatCast(wd * k), cap, join, s.closed) catch return error.OutOfMemory;
    }
    // Each piece turned the same way, as path data in canvas space.
    var out: std.ArrayListUnmanaged(pathdata.Seg) = .empty;
    var start: u32 = 0;
    for (sh.ends.items) |end| {
        const c = sh.pts.items[start..end];
        start = end;
        if (c.len < 3) continue;
        var area: f64 = 0;
        for (c, 0..) |p, i| {
            const q = c[(i + 1) % c.len];
            area += @as(f64, p.x) * q.y - @as(f64, q.x) * p.y;
        }
        for (0..c.len) |i| {
            const p = if (area < 0) c[c.len - 1 - i] else c[i];
            const q: pathdata.P = .{ p.x, p.y };
            try out.append(a, if (i == 0) .{ .move = q } else .{ .line = q });
        }
        try out.append(a, .close);
    }
    if (out.items.len == 0) return null;
    const data = pathdata.format(a, out.items) catch return error.OutOfMemory;
    const id = try createItem(w, it, &.{
        .{ .str = w.path },      .{ .str = "create" },
        .{ .str = "path" },      .{ .str = data },
        .{ .str = "-fill" },     .{ .str = color },
        .{ .str = "-outline" },  .{ .str = "" },
        .{ .str = "-fillrule" }, .{ .str = "nonzero" },
    });
    return id;
}

/// A new path item of the glyph outlines of a text item, in canvas
/// coordinates, with the fill of the text and no outline. Null for an
/// item that is not a text, a text with no fill, or a text with no glyph
/// with an outline (a font of the system).
fn fromText(w: *Widget, it: *ztcl.Interp, item: *ItemT) ztcl.Error!?Value {
    if (item.type != .text) return null;
    const a = it.alloc();
    const create = @import("create.zig");
    const color = try create.itemOptText(item, it, try create.findOpt(it, items.optsOf(item.type), "-fill"));
    if (color.len == 0) return null;
    const extent = @import("extent.zig");
    const draw = @import("../draw/draw.zig");
    const glyphs = @import("../draw/glyphs.zig");
    // The layout at the scale 1: a device pixel is a canvas unit.
    const tc = extent.textLayout(w, item, 1) catch return error.OutOfMemory;
    _ = extent.itemBox(w, item);
    const e = item.ex().extent;
    const c = item.coords();
    // The turn of `-angle` about the anchor point, as the paint turns it,
    // then the transform of the item.
    const r = std.math.degreesToRadians(item.style.attr.angle);
    const turn = draw.Mat.translate(c[0], c[1]).mul(draw.Mat.rotate(-r)).mul(draw.Mat.translate(-c[0], -c[1]));
    // The text stays upright with `-yorigin bottom` (`extent.mirrors`).
    const over: draw.Mat = if (extent.mirrors(w, item)) .{ .a = 1, .b = 0, .c = 0, .d = -1, .e = 0, .f = 2 * c[1] } else .{};
    const t = item.style.attr.transform orelse xform.identity;
    const m = (draw.Mat{ .a = t[0], .b = t[1], .c = t[2], .d = t[3], .e = t[4], .f = t[5] }).mul(over).mul(turn);
    var out: std.ArrayListUnmanaged(pathdata.Seg) = .empty;
    if (along.on(item)) {
        along.outlines(w, item, a, &out) catch return error.OutOfMemory;
        return pathOf(w, it, a, out.items, color);
    }
    const lh: f64 = @floatFromInt(tc.line_h);
    const shift = @import("textedit.zig").lineShift;
    for (tc.runs, 0..) |*run, li| {
        const ox = e[0] + shift(item, tc, li);
        const oy = e[1] + lh * @as(f64, @floatFromInt(li)) + @as(f64, @floatFromInt(tc.ascent));
        glyphs.runSegs(a, &out, run, ox, oy, m) catch return error.OutOfMemory;
    }
    return pathOf(w, it, a, out.items, color);
}

/// A new path item of `segs` with the fill `color`, or null for no segment.
fn pathOf(w: *Widget, it: *ztcl.Interp, a: std.mem.Allocator, segs: []const pathdata.Seg, color: []const u8) ztcl.Error!?Value {
    if (segs.len == 0) return null;
    const data = pathdata.format(a, segs) catch return error.OutOfMemory;
    return try createItem(w, it, &.{
        .{ .str = w.path },      .{ .str = "create" },
        .{ .str = "path" },      .{ .str = data },
        .{ .str = "-fill" },     .{ .str = color },
        .{ .str = "-outline" },  .{ .str = "" },
        .{ .str = "-fillrule" }, .{ .str = "nonzero" },
    });
}
