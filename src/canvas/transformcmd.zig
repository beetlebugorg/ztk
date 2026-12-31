//! The subcommand `CANVAS transform` (ticket B1 of
//! docs/dev/canvas-scene.md, ztk#1241), and the change of the transform
//! of an item by `move`, `scale`, and `rotate` (`subcommands.zig`).
//!
//! The transform of an item is its option `-transform`, so `itemcget`,
//! `itemconfigure`, and the shared styles see it. Each change writes the
//! new matrix as the text of the option. `translate`, `rotate`, `scale`,
//! and `skew` multiply the new matrix before the old one: they work in
//! the space of the parent, which is canvas space until groups come.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const xform = @import("xform.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const configureItem = @import("create.zig").configureItem;
const dist = @import("search.zig").dist;
const matching = @import("search.zig").matching;
const touch = @import("extent.zig").touch;
const dbl = @import("subcommands.zig").dbl;

/// The matrix of an item: its `-transform`, or the identity.
pub fn of(item: *const ItemT) xform.Mat {
    return item.style.attr.transform orelse xform.identity;
}

/// Gives `item` the matrix `m`. A window item has no transform.
pub fn set(w: *Widget, it: *ztcl.Interp, item: *ItemT, m: xform.Mat) ztcl.Error!void {
    if (item.type == .window) return;
    var buf: [200]u8 = undefined;
    const text = try it.alloc().dupe(u8, xform.format(&buf, m));
    try configureItem(w, it, item, &.{ .{ .str = "-transform" }, .{ .str = text } });
    touch(w, item);
}

/// Multiplies `m` before the matrix of `item`.
pub fn pre(w: *Widget, it: *ztcl.Interp, item: *ItemT, m: xform.Mat) ztcl.Error!void {
    try set(w, it, item, xform.mul(m, of(item)));
}

fn matValue(it: *ztcl.Interp, m: xform.Mat) ztcl.Error!Value {
    var buf: [200]u8 = undefined;
    return .{ .str = try it.alloc().dupe(u8, xform.format(&buf, m)) };
}

const usage = "transform tagOrId ?matrix?|translate dx dy|rotate angle ?x y?|scale sx ?sy? ?x y?|skew ax ay ?x y?|canvas|map x y ?x y ...?|unmap x y ?x y ...?";

/// Fails when `list` has a group, before an item changes: the transform
/// of a group is ticket B4 of docs/dev/canvas-scene.md.
fn noGroup(it: *ztcl.Interp, list: []const *ItemT) ztcl.Error!void {
    for (list) |item| if (item.type == .group) return it.fail("item {d} is a group: a group has no transform", .{item.id});
}

/// `CANVAS transform TAGORID ...`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s}\"", .{ w.path, usage });
    const list = try matching(w, it, args[0]);
    if (args.len == 1) {
        if (list.len == 0) return Value.empty;
        return matValue(it, of(list[0]));
    }
    const sub = try it.str(args[1]);
    const rest = args[2..];
    const sets = for ([_][]const u8{ "translate", "rotate", "scale", "skew" }) |s| {
        if (std.mem.eql(u8, sub, s)) break true;
    } else args.len == 2 and for ([_][]const u8{ "canvas", "map", "unmap" }) |s| {
        if (std.mem.eql(u8, sub, s)) break false;
    } else true;
    if (sets) try noGroup(it, list);
    if (std.mem.eql(u8, sub, "translate")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId translate dx dy\"", .{w.path});
        const m = xform.translate(try dist(w, it, rest[0]), try dist(w, it, rest[1]));
        for (list) |item| try pre(w, it, item, m);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rotate")) {
        if (rest.len != 1 and rest.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId rotate angle ?x y?\"", .{w.path});
        const c = try center(w, it, rest[1..]);
        const m = xform.about(xform.rotate(try dbl(it, rest[0])), c[0], c[1]);
        for (list) |item| try pre(w, it, item, m);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "scale")) {
        if (rest.len != 1 and rest.len != 2 and rest.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId scale sx ?sy? ?x y?\"", .{w.path});
        const sx = try dbl(it, rest[0]);
        const sy = if (rest.len >= 2) try dbl(it, rest[1]) else sx;
        const c = try center(w, it, if (rest.len == 4) rest[2..] else &.{});
        const m = xform.about(xform.scale(sx, sy), c[0], c[1]);
        for (list) |item| try pre(w, it, item, m);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "skew")) {
        if (rest.len != 2 and rest.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId skew ax ay ?x y?\"", .{w.path});
        const c = try center(w, it, rest[2..]);
        const m = xform.about(xform.skew(try dbl(it, rest[0]), try dbl(it, rest[1])), c[0], c[1]);
        for (list) |item| try pre(w, it, item, m);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "canvas")) {
        if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId canvas\"", .{w.path});
        if (list.len == 0) return Value.empty;
        return matValue(it, of(list[0]));
    }
    if (std.mem.eql(u8, sub, "map") or std.mem.eql(u8, sub, "unmap")) {
        if (rest.len == 0 or rest.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transform tagOrId {s} x y ?x y ...?\"", .{ w.path, sub });
        if (list.len == 0) return Value.empty;
        var m = of(list[0]);
        if (sub[0] == 'u') m = xform.invert(m) orelse return it.fail("the transform of item {d} has no inverse", .{list[0].id});
        const a = it.alloc();
        const out = try a.alloc(Value, rest.len);
        var i: usize = 0;
        while (i < rest.len) : (i += 2) {
            const p = xform.apply(m, try dbl(it, rest[i]), try dbl(it, rest[i + 1]));
            out[i] = .{ .str = try options.formatDouble(a, p[0]) };
            out[i + 1] = .{ .str = try options.formatDouble(a, p[1]) };
        }
        return try ztcl.value.wrapList(a, out);
    }
    if (args.len == 2) {
        // A matrix, or an empty text for none.
        const text = sub;
        _ = xform.parse(text) catch return it.fail("bad transform \"{s}\": must be a list of 6 numbers", .{text});
        for (list) |item| if (item.type != .window) {
            try configureItem(w, it, item, &.{ .{ .str = "-transform" }, args[1] });
            touch(w, item);
        };
        return Value.empty;
    }
    return it.fail("bad transform command \"{s}\": must be translate, rotate, scale, skew, canvas, map, or unmap", .{sub});
}

/// The point of a turn, a scale, or a skew: X Y, or 0 0.
fn center(w: *Widget, it: *ztcl.Interp, xy: []const Value) ztcl.Error![2]f64 {
    if (xy.len < 2) return .{ 0, 0 };
    return .{ try dist(w, it, xy[0]), try dist(w, it, xy[1]) };
}
