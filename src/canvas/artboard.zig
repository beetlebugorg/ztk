//! The artboards of a canvas (ticket E3 of docs/dev/canvas-scene.md,
//! ztk#1267): named boxes in canvas units, such as the pages of a
//! document, that draw under the items. An artboard has no item id, so
//! `find` never gives it.
//!
//! The Zig API is `Set`: `create`, `configure`, `get`, `remove`, `names`,
//! and `at`. The box of an artboard is `-box {X0 Y0 X1 Y1}`, or a paper
//! size of `-size` at `-origin` and in `-orientation`. A paper size is in
//! canvas units, 96 to the inch: A3, A4, and A5 from their millimeters,
//! Letter 816 by 1056, Legal 816 by 1344, or a list {W H}.
//! Portrait puts the short side across, and landscape the long side.
//! With no orientation, a paper stands upright and a list {W H} stays as given.
//! `command` is the subcommand `CANVAS artboard` on top of it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const widget = @import("../widget.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

/// A paper size in canvas units, portrait.
pub const Paper = struct { name: []const u8, w: f64, h: f64 };

/// A canvas unit is a pixel of 96 to the inch, 0.75 point on a page of
/// `pdf` and `postscript`, so the export of an artboard of a paper size
/// is a page of that size.
const mm: f64 = 96.0 / 25.4;
pub const papers = [_]Paper{
    .{ .name = "A3", .w = 297 * mm, .h = 420 * mm },
    .{ .name = "A4", .w = 210 * mm, .h = 297 * mm },
    .{ .name = "A5", .w = 148 * mm, .h = 210 * mm },
    .{ .name = "Letter", .w = 8.5 * 96, .h = 11 * 96 },
    .{ .name = "Legal", .w = 8.5 * 96, .h = 14 * 96 },
};

pub const Orientation = enum { portrait, landscape };

pub const Artboard = struct {
    /// The box in canvas units: x0, y0, x1, y1 with x0 < x1 and y0 < y1,
    /// or 0 0 0 0 for an artboard that has no box yet (`hasBox`).
    box: [4]f64 = .{ 0, 0, 0, 0 },
    /// The size as given (a paper name or "W H"), or empty with -box.
    size: []const u8 = "",
    origin: [2]f64 = .{ 0, 0 },
    /// Null for none: a size then keeps its width and its height.
    orientation: ?Orientation = null,
    /// The fill, or null for none; `fill_text` is the text as given.
    fill: ?geom.Color = geom.Color.parseTkAlpha("white"),
    fill_text: []const u8 = "white",
    visible: bool = true,

    /// False until `-box` or `-size` gives the artboard a box.
    pub fn hasBox(a: *const Artboard) bool {
        return validBox(a.box);
    }

    fn free(a: *Artboard, gpa: std.mem.Allocator) void {
        if (a.size.len > 0) gpa.free(a.size);
        if (!std.mem.eql(u8, a.fill_text, "white")) gpa.free(a.fill_text);
    }
};

pub const option_names = [_][]const u8{ "-box", "-fill", "-orientation", "-origin", "-size", "-visible" };

/// The size of a paper name or of a list {W H}, portrait or as given.
pub fn paperSize(text: []const u8) ?[2]f64 {
    for (papers) |p| if (std.ascii.eqlIgnoreCase(p.name, text)) return .{ p.w, p.h };
    var t = std.mem.tokenizeAny(u8, text, " \t");
    const a = t.next() orelse return null;
    const b = t.next() orelse return null;
    if (t.next() != null) return null;
    const w = std.fmt.parseFloat(f64, a) catch return null;
    const h = std.fmt.parseFloat(f64, b) catch return null;
    if (!(w > 0 and h > 0 and std.math.isFinite(w) and std.math.isFinite(h))) return null;
    return .{ w, h };
}

/// The box of a size at an origin. An orientation turns the size; null
/// keeps it as given, and each paper of `papers` is upright.
pub fn boxOf(size: [2]f64, origin: [2]f64, orientation: ?Orientation) [4]f64 {
    const o = orientation orelse return .{ origin[0], origin[1], origin[0] + size[0], origin[1] + size[1] };
    const short = @min(size[0], size[1]);
    const long = @max(size[0], size[1]);
    const w = if (o == .portrait) short else long;
    const h = if (o == .portrait) long else short;
    return .{ origin[0], origin[1], origin[0] + w, origin[1] + h };
}

/// True for a box with a finite width and height above 0.
pub fn validBox(b: [4]f64) bool {
    const w = b[2] - b[0];
    const h = b[3] - b[1];
    return w > 0 and h > 0 and std.math.isFinite(w) and std.math.isFinite(h);
}

pub const Error = error{ BadOption, BadValue, OutOfMemory };

/// The artboards of a canvas in the order of their creation, which is
/// the order of their paint.
pub const Set = struct {
    map: std.StringArrayHashMapUnmanaged(Artboard) = .empty,

    pub fn deinit(s: *Set, gpa: std.mem.Allocator) void {
        for (s.map.keys(), s.map.values()) |k, *v| {
            v.free(gpa);
            gpa.free(k);
        }
        s.map.deinit(gpa);
    }

    pub fn get(s: *const Set, name: []const u8) ?*Artboard {
        return s.map.getPtr(name);
    }

    pub fn names(s: *const Set) []const []const u8 {
        return s.map.keys();
    }

    /// Makes an artboard with the defaults: no box until an option sets one.
    pub fn create(s: *Set, gpa: std.mem.Allocator, name: []const u8) !*Artboard {
        const key = try gpa.dupe(u8, name);
        errdefer gpa.free(key);
        const r = try s.map.getOrPut(gpa, key);
        std.debug.assert(!r.found_existing);
        r.value_ptr.* = .{};
        return r.value_ptr;
    }

    pub fn remove(s: *Set, gpa: std.mem.Allocator, name: []const u8) void {
        var kv = s.map.fetchOrderedRemove(name) orelse return;
        kv.value.free(gpa);
        gpa.free(kv.key);
    }

    /// The top artboard whose box holds the point, or null: the last one
    /// made that is visible and has a box.
    pub fn at(s: *const Set, x: f64, y: f64) ?[]const u8 {
        var i = s.map.count();
        while (i > 0) {
            i -= 1;
            const a = s.map.values()[i];
            if (!a.visible or !a.hasBox()) continue;
            if (x >= a.box[0] and x <= a.box[2] and y >= a.box[1] and y <= a.box[3]) return s.map.keys()[i];
        }
        return null;
    }
};

/// One option of an artboard as text, in the arena `a`.
pub fn optionText(a: std.mem.Allocator, ab: *const Artboard, name: []const u8) ![]const u8 {
    if (std.mem.eql(u8, name, "-box")) return std.fmt.allocPrint(a, "{d} {d} {d} {d}", .{ ab.box[0], ab.box[1], ab.box[2], ab.box[3] });
    if (std.mem.eql(u8, name, "-fill")) return ab.fill_text;
    if (std.mem.eql(u8, name, "-orientation")) return if (ab.orientation) |o| @tagName(o) else "";
    if (std.mem.eql(u8, name, "-origin")) return std.fmt.allocPrint(a, "{d} {d}", .{ ab.origin[0], ab.origin[1] });
    if (std.mem.eql(u8, name, "-size")) return ab.size;
    return if (ab.visible) "1" else "0";
}

fn optionName(it: *ztcl.Interp, name: []const u8) ztcl.Error![]const u8 {
    var hit: ?[]const u8 = null;
    for (option_names) |n| {
        if (std.mem.eql(u8, n, name)) return n;
        if (name.len > 1 and std.mem.startsWith(u8, n, name)) {
            if (hit != null) hit = "";
            if (hit == null) hit = n;
        }
    }
    if (hit) |h| if (h.len > 0) return h;
    return options.failCode(it, "TK LOOKUP OPTION", name, "unknown option \"{s}\"", .{name});
}

fn numbers(it: *ztcl.Interp, v: Value, comptime n: usize, what: []const u8) ztcl.Error![n]f64 {
    const words = try it.list(v);
    if (words.len != n) return it.fail("bad {s} \"{s}\": must be a list of {d} numbers", .{ what, try it.str(v), n });
    var out: [n]f64 = undefined;
    for (words, &out) |x, *o| {
        const t = try it.str(x);
        o.* = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.fail("bad {s} \"{s}\": must be a list of {d} numbers", .{ what, try it.str(v), n });
        if (!std.math.isFinite(o.*)) return it.fail("bad {s} \"{s}\": must be a list of {d} numbers", .{ what, try it.str(v), n });
    }
    return out;
}

/// Sets the option pairs on `ab`. Each value and the new box are checked
/// first, so an error changes nothing. `-box` sets the box and clears `-size`; a
/// `-size`, `-origin`, or `-orientation` with a size makes the box again.
pub fn configure(gpa: std.mem.Allocator, it: *ztcl.Interp, ab: *Artboard, pairs: []const Value) ztcl.Error!void {
    var next = ab.*;
    var box: ?[4]f64 = null;
    var size: ?[]const u8 = null;
    var fill_text: ?[]const u8 = null;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try optionName(it, try it.str(pairs[k]));
        if (k + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = pairs[k + 1];
        const t = try it.str(v);
        if (std.mem.eql(u8, name, "-box")) {
            const b = try numbers(it, v, 4, "box");
            box = .{ @min(b[0], b[2]), @min(b[1], b[3]), @max(b[0], b[2]), @max(b[1], b[3]) };
            size = null;
        } else if (std.mem.eql(u8, name, "-size")) {
            _ = paperSize(t) orelse return it.fail("bad size \"{s}\": must be A3, A4, A5, Letter, Legal, or a list of a width and a height", .{t});
            size = t;
            box = null;
        } else if (std.mem.eql(u8, name, "-origin")) {
            next.origin = try numbers(it, v, 2, "origin");
        } else if (std.mem.eql(u8, name, "-orientation")) {
            next.orientation = if (t.len == 0) null else std.meta.stringToEnum(Orientation, t) orelse
                return options.failCode(it, "TCL LOOKUP INDEX orientation", t, "bad orientation \"{s}\": must be portrait or landscape", .{t});
        } else if (std.mem.eql(u8, name, "-fill")) {
            if (t.len > 0 and geom.Color.parseTkAlpha(t) == null) return options.failCode(it, "TK LOOKUP COLOR", t, "unknown color name \"{s}\"", .{t});
            next.fill = if (t.len == 0) null else geom.Color.parseTkAlpha(t);
            fill_text = t;
        } else {
            const b = options.parseBool(t) orelse return it.failCode("TCL VALUE BOOLEAN", "expected boolean value but got \"{s}\"", .{t});
            next.visible = b;
        }
    }
    // The new box, from -box or from the size at the origin.
    const size_text: []const u8 = size orelse if (box != null) "" else ab.size;
    if (box) |b| next.box = b;
    if (size_text.len > 0) next.box = boxOf(paperSize(size_text).?, next.origin, next.orientation);
    if ((box != null or size_text.len > 0) and !validBox(next.box))
        return it.fail("the box of an artboard needs a finite width and height above 0", .{});
    // The texts that the artboard keeps, after each check.
    if (size) |s| {
        next.size = try gpa.dupe(u8, s);
    } else if (box != null) next.size = "";
    errdefer if (size != null) gpa.free(next.size);
    if (fill_text) |f| next.fill_text = if (std.mem.eql(u8, f, "white")) "white" else try gpa.dupe(u8, f);
    if (size != null or box != null) {
        if (ab.size.len > 0) gpa.free(ab.size);
    }
    if (fill_text != null and !std.mem.eql(u8, ab.fill_text, "white")) gpa.free(ab.fill_text);
    ab.* = next;
}

const dataOf = @import("canvas.zig").dataOf;
const changed = @import("canvas.zig").changed;

const Sub = enum { at, cget, configure, create, delete, names };

/// `CANVAS artboard create|configure|cget|names|delete|at ?arg ...?`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const usage = "wrong # args: should be \"{s} artboard create|configure|cget|names|delete|at ?arg ...?\"";
    if (args.len < 1) return it.failCode("TCL WRONGARGS", usage, .{w.path});
    const sub = try it.str(args[0]);
    // The subcommand first, so a bad one never reads as a bad name.
    if (std.meta.stringToEnum(Sub, sub) == null)
        return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad artboard command \"{s}\": must be at, cget, configure, create, delete, or names", .{sub});
    const set = &dataOf(w).artboards;
    const gpa = w.app.gpa;
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "names")) {
        if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} artboard names\"", .{w.path});
        const out = try a.alloc(Value, set.names().len);
        // Copies: a script can keep the list after a delete frees the names.
        for (set.names(), out) |n, *o| o.* = .{ .str = try a.dupe(u8, n) };
        return try ztcl.value.wrapList(a, out);
    }
    if (std.mem.eql(u8, sub, "at")) {
        if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} artboard at x y\"", .{w.path});
        var xy: [2]f64 = undefined;
        for (args[1..3], &xy) |v, *o| {
            const t = try it.str(v);
            o.* = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        }
        return if (set.at(xy[0], xy[1])) |n| .{ .str = try a.dupe(u8, n) } else Value.empty;
    }
    if (std.mem.eql(u8, sub, "delete")) {
        for (args[1..]) |v| set.remove(gpa, try it.str(v));
        changed(w);
        return Value.empty;
    }
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} artboard {s} name ?arg ...?\"", .{ w.path, sub });
    const name = try it.str(args[1]);
    if (std.mem.eql(u8, sub, "create")) {
        if (args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} artboard create name ?option value ...?\"", .{w.path});
        if (name.len == 0) return it.fail("an artboard needs a name", .{});
        if (set.get(name) != null) return it.fail("artboard \"{s}\" already exists", .{name});
        // The options go on a scratch artboard first, so an error makes none.
        var probe: Artboard = .{};
        try configure(gpa, it, &probe, args[2..]);
        errdefer probe.free(gpa);
        const ab = try set.create(gpa, name);
        ab.* = probe;
        changed(w);
        return .{ .str = name };
    }
    const ab = set.get(name) orelse return it.failWords(&.{ "TK", "LOOKUP", "ARTBOARD", name }, "artboard \"{s}\" does not exist", .{name});
    if (std.mem.eql(u8, sub, "cget")) {
        if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} artboard cget name option\"", .{w.path});
        return .{ .str = try a.dupe(u8, try optionText(a, ab, try optionName(it, try it.str(args[2])))) };
    }
    // The last subcommand is configure.
    if (args.len == 2) {
        const out = try a.alloc(Value, option_names.len);
        for (option_names, out) |n, *o| o.* = try ztcl.value.newList(a, &.{ .{ .str = n }, .{ .str = try a.dupe(u8, try optionText(a, ab, n)) } });
        return try ztcl.value.wrapList(a, out);
    }
    if (args.len == 3) {
        const n = try optionName(it, try it.str(args[2]));
        return try ztcl.value.newList(a, &.{ .{ .str = n }, .{ .str = try a.dupe(u8, try optionText(a, ab, n)) } });
    }
    try configure(gpa, it, ab, args[2..]);
    changed(w);
    return Value.empty;
}
