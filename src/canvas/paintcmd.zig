//! The subcommand `CANVAS paint` (ticket C8 of docs/dev/canvas-scene.md,
//! ztk#1255): `create`, `configure`, `cget`, `names`, and `delete` of the
//! named paints of `paints.zig`. Each change counts up the paint epoch of
//! the canvas, so the shapes with paint layers paint again.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const paints = @import("paints.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const dataOf = @import("canvas.zig").dataOf;
const changed = @import("canvas.zig").changed;

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paint create|configure|cget|names|delete ?arg ...?\"", .{w.path});
    const sub = try it.str(args[0]);
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "names")) {
        if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paint names\"", .{w.path});
        const out = try a.alloc(Value, d.paints.count());
        for (d.paints.keys(), out) |k, *o| o.* = .{ .str = k };
        return try ztcl.value.wrapList(a, out);
    }
    if (std.mem.eql(u8, sub, "create")) {
        if (args.len < 2 or args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paint create name ?option value ...?\"", .{w.path});
        const name = try it.str(args[1]);
        if (d.paints.contains(name)) return it.fail("paint \"{s}\" already exists", .{name});
        const p = try gpa.create(paints.Paint);
        p.* = .{};
        errdefer {
            p.deinit(gpa);
            gpa.destroy(p);
        }
        try configure(w, it, p, args[2..]);
        const key = try gpa.dupe(u8, name);
        errdefer gpa.free(key);
        try d.paints.put(gpa, key, p);
        touched(w);
        return .{ .str = name };
    }
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paint {s} name ?arg ...?\"", .{ w.path, sub });
    const name = try it.str(args[1]);
    if (std.mem.eql(u8, sub, "delete")) {
        for (args[1..]) |v| {
            const n = try it.str(v);
            const kv = d.paints.fetchOrderedRemove(n) orelse continue;
            kv.value.deinit(gpa);
            gpa.destroy(kv.value);
            gpa.free(kv.key);
        }
        touched(w);
        return Value.empty;
    }
    const p = d.paints.get(name) orelse return it.fail("paint \"{s}\" does not exist", .{name});
    if (std.mem.eql(u8, sub, "cget")) {
        if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paint cget name option\"", .{w.path});
        const i = try option(it, try it.str(args[2]));
        return .{ .str = try a.dupe(u8, paints.optionText(p, i)) };
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (args.len == 2) {
            const out = try a.alloc(Value, paints.option_names.len);
            for (paints.option_names, out, 0..) |n, *o, i| o.* = try ztcl.value.newList(a, &.{ .{ .str = n }, .{ .str = try a.dupe(u8, paints.optionText(p, i)) } });
            return try ztcl.value.wrapList(a, out);
        }
        if (args.len == 3) {
            const i = try option(it, try it.str(args[2]));
            return try ztcl.value.newList(a, &.{ .{ .str = paints.option_names[i] }, .{ .str = try a.dupe(u8, paints.optionText(p, i)) } });
        }
        if (args.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(args[args.len - 1])});
        try configure(w, it, p, args[2..]);
        touched(w);
        return Value.empty;
    }
    return it.fail("bad paint command \"{s}\": must be cget, configure, create, delete, or names", .{sub});
}

fn option(it: *ztcl.Interp, name: []const u8) ztcl.Error!usize {
    return paints.optionIndex(name) orelse it.fail("unknown option \"{s}\"", .{name});
}

/// Sets the options of the pairs on a copy first, so an error changes
/// nothing.
fn configure(w: *Widget, it: *ztcl.Interp, p: *paints.Paint, pairs: []const Value) ztcl.Error!void {
    const gpa = w.app.gpa;
    var buf: [256]u8 = undefined;
    var k: usize = 0;
    // A check on a scratch paint in the arena.
    var probe: paints.Paint = .{};
    while (k < pairs.len) : (k += 2) {
        const i = try option(it, try it.str(pairs[k]));
        const text = try it.str(pairs[k + 1]);
        const words = try listWords(it, pairs[k + 1], i);
        if (try paints.setOption(it.alloc(), &probe, i, text, words, &buf)) |m| return it.fail("{s}", .{m});
    }
    k = 0;
    while (k < pairs.len) : (k += 2) {
        const i = try option(it, try it.str(pairs[k]));
        const text = try it.str(pairs[k + 1]);
        const words = try listWords(it, pairs[k + 1], i);
        _ = try paints.setOption(gpa, p, i, text, words, &buf);
    }
}

/// The words of the value of `-stops`, the one option that is a list.
fn listWords(it: *ztcl.Interp, v: Value, i: usize) ztcl.Error![]const []const u8 {
    if (!std.mem.eql(u8, paints.option_names[i], "-stops")) return &.{};
    const vals = try it.list(v);
    const out = try it.alloc().alloc([]const u8, vals.len);
    for (vals, out) |x, *o| o.* = try it.str(x);
    return out;
}

fn touched(w: *Widget) void {
    dataOf(w).paint_epoch +%= 1;
    changed(w);
}
