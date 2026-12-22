//! The guides of a canvas (ztk#1274, ticket F4 of
//! docs/dev/canvas-scene.md): `CANVAS guide`.
//!
//! A guide is a line with no end in canvas units: at an x, at a y, or at
//! an angle through a point. It is no item: it has no id and no tags, and
//! `find` never gives it. `CANVAS snap` takes the guides as targets
//! (`snapcmd.zig`, with the geometry of `draw/lineguide.zig`).
//!
//! `create` gives the name of the new guide, `guide1`, `guide2`, and so
//! on. A guide keeps its number, and the name comes from the number, so
//! the set owns no text. A canvas has at most `max` guides, which bounds
//! the time of a snap and of a paint.
//!
//! A guide draws only after `guide layer NAME` names a layer with `-space
//! screen`: under the items of that layer and over the items of the
//! canvas, one logical pixel wide at each zoom, in the text color of the
//! widget at about a third of its alpha. `paintScreen` of canvas.zig
//! calls `draw` in the place of that layer. While the layer is hidden, the
//! guides are no target. A change of a guide paints again but keeps the
//! paint of the items, as a scroll does.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const options = @import("../options.zig");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const layers = @import("layers.zig");
const view = @import("view.zig");
const lineguide = @import("../draw/lineguide.zig");
const Painter = @import("painter.zig").Painter;
const dbl = @import("subcommands.zig").dbl;
const Value = ztcl.Value;

/// The most guides of a canvas.
pub const max = 1000;

/// The share of the alpha of the text color that a guide draws with, of
/// 256.
const quiet_alpha = 90;

pub const Angled = struct { deg: f64, through: [2]f64 };

pub const Place = union(enum) {
    x: f64,
    y: f64,
    angle: Angled,

    pub fn line(p: Place) lineguide.Line {
        return switch (p) {
            .x => |v| lineguide.vertical(v),
            .y => |v| lineguide.horizontal(v),
            .angle => |g| lineguide.angled(g.deg, g.through),
        };
    }
};

pub const Guide = struct { number: u64, place: Place };

/// The guides of a canvas in the order of their creation.
pub const Set = struct {
    list: std.ArrayListUnmanaged(Guide) = .empty,
    next: u64 = 1,
    /// The id of the layer that the guides draw in, or null.
    layer: ?u8 = null,

    pub fn deinit(s: *Set, gpa: std.mem.Allocator) void {
        s.list.deinit(gpa);
    }

    fn find(s: *const Set, name: []const u8) ?usize {
        const number = numberOf(name) orelse return null;
        for (s.list.items, 0..) |g, i| if (g.number == number) return i;
        return null;
    }
};

/// The number in the name of a guide, or null for a text that `nameOf`
/// does not give, such as `guide01` or `guide+1`.
fn numberOf(name: []const u8) ?u64 {
    if (!std.mem.startsWith(u8, name, "guide")) return null;
    const digits = name["guide".len..];
    if (digits.len == 0 or digits[0] == '0') return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseInt(u64, digits, 10) catch null;
}

/// The name of a guide, in the arena `a`.
pub fn nameOf(a: std.mem.Allocator, g: Guide) ![]const u8 {
    return std.fmt.allocPrint(a, "guide{d}", .{g.number});
}

/// The layer that the guides draw in, or null.
fn layerOf(w: *Widget) ?*layers.Layer {
    const d = canvas.dataOf(w);
    const id = d.guides.layer orelse return null;
    const s = d.layers orelse return null;
    for (s.list.items) |*l| if (l.id == id) return l;
    return null;
}

/// True when the layer that shows the guides is hidden. A layer that is
/// back at `-space canvas` never shows them, so it hides none.
pub fn hidden(w: *Widget) bool {
    const l = layerOf(w) orelse return false;
    return !l.visible and l.screen;
}

/// The id of the layer to draw the guides in now, or null for no paint.
pub fn paintLayer(w: *Widget) ?u8 {
    if (canvas.dataOf(w).guides.list.items.len == 0) return null;
    const l = layerOf(w) orelse return null;
    return if (l.visible and l.screen) l.id else null;
}

/// Draws the guides with the painter of the screen layers.
pub fn draw(w: *Widget, pt: *Painter) !void {
    const d = canvas.dataOf(w);
    const scale: f64 = pt.b.scale;
    const s = scale * d.zoom;
    const o = view.shownOrigin(w);
    // The same whole device pixels as the origin of the items.
    const ox = @round((-o[0] * d.zoom + @as(f64, @floatFromInt(pt.b.off.x))) * scale);
    const oy = @round((-o[1] * d.zoom + @as(f64, @floatFromInt(pt.b.off.y))) * scale);
    const wd = @max(@round(scale), 1);
    const box: [4]f64 = .{ pt.xf.clip[0], pt.xf.clip[1], pt.xf.clip[0] + pt.xf.clip[2], pt.xf.clip[1] + pt.xf.clip[3] };
    var c = pt.fg;
    c.a = @intCast(@as(u32, c.a) * quiet_alpha / 256);
    for (d.guides.list.items) |g| {
        const l = g.place.line();
        if (l.free) |free| {
            const ax: usize = 1 - @as(usize, free);
            const at = @round(l.p[ax] * s + (if (ax == 0) ox else oy));
            // Only a place in the window goes to the smaller type.
            if (!(at > box[ax] - wd and at < box[ax + 2])) continue;
            const r: [4]f64 = if (ax == 0) .{ at, box[1], wd, box[3] - box[1] } else .{ box[0], at, box[2] - box[0], wd };
            try pt.deviceBox(.{ @floatCast(r[0]), @floatCast(r[1]), @floatCast(r[2]), @floatCast(r[3]) }, c);
        } else {
            // The middle of the stroke is half a width in, as for a line item.
            var m = l;
            m.p = .{ l.p[0] * s + ox + wd / 2, l.p[1] * s + oy + wd / 2 };
            const part = lineguide.clip(m, .{ box[0] - 2 * wd, box[1] - 2 * wd, box[2] + 2 * wd, box[3] + 2 * wd }) orelse continue;
            try pt.deviceLine(.{ @floatCast(part[0][0]), @floatCast(part[0][1]) }, .{ @floatCast(part[1][0]), @floatCast(part[1][1]) }, @floatCast(wd), c);
        }
    }
}

const option_names = [_][]const u8{ "-angle", "-through", "-x", "-y" };
const one_place = "a guide needs one of -x, -y, or -angle with -through";

fn badOption(it: *ztcl.Interp, name: []const u8) ztcl.Error {
    return options.failCode(it, "TCL LOOKUP INDEX option", name, "bad option \"{s}\": must be -angle, -through, -x, or -y", .{name});
}

/// The place that the option pairs give. `was` is the place before, for a
/// part of an angled guide. An error changes nothing.
fn readPlace(it: *ztcl.Interp, was: ?Place, pairs: []const Value) ztcl.Error!Place {
    var x: ?f64 = null;
    var y: ?f64 = null;
    var deg: ?f64 = null;
    var through: ?[2]f64 = null;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try it.str(pairs[k]);
        const which = for (option_names, 0..) |n, i| {
            if (std.mem.eql(u8, n, name)) break i;
        } else return badOption(it, name);
        if (k + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = pairs[k + 1];
        switch (which) {
            0 => deg = try dbl(it, v),
            1 => {
                const l = try it.list(v);
                if (l.len != 2) return it.fail("bad point \"{s}\": must be x y", .{try it.str(v)});
                through = .{ try dbl(it, l[0]), try dbl(it, l[1]) };
            },
            2 => x = try dbl(it, v),
            else => y = try dbl(it, v),
        }
    }
    const slanted = deg != null or through != null;
    const n = @as(u8, @intFromBool(x != null)) + @intFromBool(y != null) + @intFromBool(slanted);
    if (n == 0) return was orelse it.fail(one_place, .{});
    if (n > 1) return it.fail(one_place, .{});
    if (x) |v| return .{ .x = v };
    if (y) |v| return .{ .y = v };
    const old: ?Angled = if (was) |p| (if (p == .angle) p.angle else null) else null;
    return .{ .angle = .{
        .deg = deg orelse if (old) |g| g.deg else return it.fail(one_place, .{}),
        .through = through orelse if (old) |g| g.through else return it.fail(one_place, .{}),
    } };
}

/// One option of a guide as text: empty for an option that the kind of
/// the guide does not have.
fn optionText(a: std.mem.Allocator, p: Place, name: []const u8) !?[]const u8 {
    const eql = std.mem.eql;
    if (eql(u8, name, "-x")) return if (p == .x) try options.formatDouble(a, p.x) else "";
    if (eql(u8, name, "-y")) return if (p == .y) try options.formatDouble(a, p.y) else "";
    if (eql(u8, name, "-angle")) return if (p == .angle) try options.formatDouble(a, p.angle.deg) else "";
    if (!eql(u8, name, "-through")) return null;
    if (p != .angle) return "";
    return try std.fmt.allocPrint(a, "{s} {s}", .{ try options.formatDouble(a, p.angle.through[0]), try options.formatDouble(a, p.angle.through[1]) });
}

const Sub = enum { cget, configure, create, delete, layer, names };

/// `CANVAS guide create|configure|cget|names|delete|layer ?arg ...?`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} guide create|configure|cget|names|delete|layer ?arg ...?\"", .{w.path});
    const word = try it.str(args[0]);
    const sub = std.meta.stringToEnum(Sub, word) orelse
        return options.failCode(it, "TCL LOOKUP INDEX option", word, "bad guide command \"{s}\": must be cget, configure, create, delete, layer, or names", .{word});
    const rest = args[1..];
    const d = canvas.dataOf(w);
    const set = &d.guides;
    const gpa = w.app.gpa;
    const a = it.alloc();
    switch (sub) {
        .names => {
            if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} guide names\"", .{w.path});
            const out = try a.alloc(Value, set.list.items.len);
            for (set.list.items, out) |g, *o| o.* = .{ .str = try nameOf(a, g) };
            return ztcl.value.wrapList(a, out);
        },
        .create => {
            const place = try readPlace(it, null, rest);
            if (set.list.items.len >= max) return it.fail("too many guides: a canvas has at most {d}", .{max});
            const g: Guide = .{ .number = set.next, .place = place };
            const name = try nameOf(a, g);
            try set.list.append(gpa, g);
            set.next += 1;
            canvas.scrolled(w);
            return .{ .str = name };
        },
        .delete => {
            for (rest) |v| if (set.find(try it.str(v))) |i| {
                _ = set.list.orderedRemove(i);
            };
            canvas.scrolled(w);
            return Value.empty;
        },
        .layer => {
            if (rest.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} guide layer ?name?\"", .{w.path});
            if (rest.len == 0) return if (layerOf(w)) |l| .{ .str = try a.dupe(u8, l.name) } else Value.empty;
            const name = try it.str(rest[0]);
            if (name.len == 0) {
                set.layer = null;
            } else {
                // A canvas with no layer command yet has the layer
                // `default`, which is no screen layer.
                const l = layers.named(w, name);
                if (l == null and !(d.layers == null and std.mem.eql(u8, name, "default"))) return it.fail("layer \"{s}\" doesn't exist", .{name});
                if (l == null or !l.?.screen) return it.fail("the layer \"{s}\" of the guides needs -space screen", .{name});
                set.layer = l.?.id;
            }
            canvas.scrolled(w);
            return Value.empty;
        },
        .cget, .configure => {},
    }
    if (rest.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} guide {s} name ?arg ...?\"", .{ w.path, word });
    const name = try it.str(rest[0]);
    const i = set.find(name) orelse return it.failWords(&.{ "TK", "LOOKUP", "GUIDE", name }, "guide \"{s}\" does not exist", .{name});
    const g = &set.list.items[i];
    if (sub == .cget) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} guide cget name option\"", .{w.path});
        const opt = try it.str(rest[1]);
        return .{ .str = (try optionText(a, g.place, opt)) orelse return badOption(it, opt) };
    }
    if (rest.len == 1) {
        const out = try a.alloc(Value, option_names.len);
        for (option_names, out) |n, *o| o.* = try ztcl.value.newList(a, &.{ .{ .str = n }, .{ .str = (try optionText(a, g.place, n)).? } });
        return ztcl.value.wrapList(a, out);
    }
    if (rest.len == 2) {
        const opt = try it.str(rest[1]);
        const text = (try optionText(a, g.place, opt)) orelse return badOption(it, opt);
        return ztcl.value.newList(a, &.{ .{ .str = opt }, .{ .str = text } });
    }
    g.place = try readPlace(it, g.place, rest[1..]);
    canvas.scrolled(w);
    return Value.empty;
}
