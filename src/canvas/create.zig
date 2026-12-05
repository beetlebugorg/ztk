//! The items of a canvas (`canvas.zig`): `create`, `itemconfigure`,
//! `delete`, and the coordinates of an item. A create reads the type, the
//! coordinates, and the options of `items.zig`, gives the item the next id,
//! and puts it on top of the stacking order. A configure parses each option
//! again over the item; the built-in bitmaps and the `@file` bitmaps of
//! `bitmaps.zig` are checked by name.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const bitmaps = @import("bitmaps.zig");
const App = @import("../app.zig").App;
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const coords_mod = @import("coords.zig");
const item_color = @import("canvas.zig").item_color;
const setWindow = @import("windows.zig").setWindow;
const unmanage = @import("windows.zig").unmanage;

// ---- Items ----

/// A built-in bitmap, or the bitmap of an `@file` name that an item read.
pub fn findBitmap(app: *const App, name: []const u8) ?*const bitmaps.Bitmap {
    return bitmaps.find(name) orelse app.file_bitmaps.find(name);
}

const NameCheck = struct {
    w: *Widget,
    /// Reads the file of a new `@file` bitmap name. Off for a parse that
    /// must run no script.
    load: bool = false,

    fn image(ctx: *anyopaque, name: []const u8) bool {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        return c.w.app.images.find(name) != null;
    }

    /// A built-in name is good. An `@file` name is good when the store
    /// has it, or when `load` is on and the XBM file reads. The messages
    /// are those of wish.
    fn bitmap(ctx: *anyopaque, name: []const u8) ?[]const u8 {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        const app = c.w.app;
        if (findBitmap(app, name) != null) return null;
        const a = app.it.alloc();
        if (c.load and name.len > 1 and name[0] == '@') {
            const file = name[1..];
            const bad = std.fmt.allocPrint(a, "error reading bitmap file \"{s}\"", .{file}) catch "error reading bitmap file";
            const text = image_mod.bitmapText(app.it, "", file) catch return bad;
            const x = image_mod.parseXbm(a, text) orelse return bad;
            app.file_bitmaps.add(app.gpa, name, x.w, x.h, x.bits) catch return bad;
            return null;
        }
        return std.fmt.allocPrint(a, "bitmap \"{s}\" not defined", .{name}) catch "bitmap not defined";
    }

    fn window(ctx: *anyopaque, name: []const u8) ?[]const u8 {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        const a = c.w.app.it.alloc();
        const child = c.w.app.find(name) orelse return std.fmt.allocPrint(a, "bad window path name \"{s}\"", .{name}) catch "bad window";
        // As in Tk, the window is a child of the canvas or of one of its
        // ancestors.
        var ok = false;
        if (!child.isToplevel()) {
            var x: ?*Widget = c.w;
            while (x) |p| : (x = p.parent) {
                if (child.parent == p) ok = true;
                if (p.isToplevel()) break;
            }
        }
        if (!ok) return std.fmt.allocPrint(a, "can't use {s} in a window item of this canvas", .{name}) catch "bad window";
        return null;
    }

    fn names(c: *NameCheck) items.Names {
        return .{ .ctx = c, .image = image, .bitmap = bitmap, .window = window };
    }
};

/// Parses each option of an item again from its texts and the defaults.
pub fn reparse(w: *Widget, item: *ItemT) void {
    var nc: NameCheck = .{ .w = w };
    var buf: [256]u8 = undefined;
    var a: items.Attr = .{};
    const opts = items.optsOf(item.type);
    for (opts, item.vals) |o, v| {
        const text = v orelse o.default;
        // A name that went away (a deleted image) keeps its text, and the item draws no quad.
        _ = items.parse(&a, o.field, text, w.app.scaling, nc.names(), &buf);
    }
    item.attr = a;
    item.fill_theme = false;
    item.outline_theme = false;
    for (opts, item.vals) |o, v| if (v == null and std.mem.eql(u8, o.default, item_color)) {
        if (o.field == .fill or o.field == .foreground) item.fill_theme = true;
        if (o.field == .outline) item.outline_theme = true;
    };
    item.box_ok = false;
    if (item.text_cache) |c| c.free(w.app.gpa);
}

/// Sets the options of an item from name and value pairs. On an error no option changes.
pub fn configureItem(w: *Widget, it: *ztcl.Interp, item: *ItemT, pairs: []const Value) ztcl.Error!void {
    const gpa = w.app.gpa;
    const opts = items.optsOf(item.type);
    var nc: NameCheck = .{ .w = w, .load = true };
    var buf: [256]u8 = undefined;
    // Check each value first.
    var probe = item.attr;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try it.str(pairs[k]);
        const i = try findOpt(it, opts, name);
        if (k + 1 >= pairs.len) return it.fail("value for \"{s}\" missing", .{name});
        const text = try it.str(pairs[k + 1]);
        if (items.parse(&probe, opts[i].field, text, w.app.scaling, nc.names(), &buf)) |m| return it.fail("{s}", .{m});
    }
    k = 0;
    while (k < pairs.len) : (k += 2) {
        const i = try findOpt(it, opts, try it.str(pairs[k]));
        const text = try it.str(pairs[k + 1]);
        if (opts[i].field == .tags) {
            for (item.tags.items) |t| gpa.free(t);
            item.tags.clearRetainingCapacity();
            for (try it.list(pairs[k + 1])) |tv| {
                const t = try it.str(tv);
                if (!item.hasTag(t)) try item.tags.append(gpa, try gpa.dupe(u8, t));
            }
            continue;
        }
        if (opts[i].field == .window) try setWindow(w, item, text);
        var one = item.attr;
        _ = items.parse(&one, opts[i].field, text, w.app.scaling, nc.names(), &buf);
        const keep = try items.canonical(gpa, opts[i].field, &one) orelse try gpa.dupe(u8, text);
        if (item.vals[i]) |old| gpa.free(old);
        item.vals[i] = @constCast(keep);
    }
    reparse(w, item);
    if (item.type == .text) item.insert = @min(item.insert, charLen(item.attr.text));
}

pub fn findOpt(it: *ztcl.Interp, opts: []const items.Opt, name: []const u8) ztcl.Error!usize {
    return optIndex(opts, name) orelse it.fail("unknown option \"{s}\"", .{name});
}

/// The index of the option `name`: its full name, or else a prefix of
/// exactly one Tk option, or else a prefix of exactly one extension
/// option. So an extension option never makes the abbreviation of a Tk
/// option ambiguous.
pub fn optIndex(opts: []const items.Opt, name: []const u8) ?usize {
    if (name.len < 2 or name[0] != '-') return null;
    for (opts, 0..) |o, i| if (std.mem.eql(u8, o.name, name)) return i;
    for ([_]bool{ false, true }) |ext| {
        var found: ?usize = null;
        var hits: usize = 0;
        for (opts, 0..) |o, i| if (o.ext == ext and std.mem.startsWith(u8, o.name, name)) {
            found = i;
            hits += 1;
        };
        if (hits == 1) return found.?;
        if (hits > 1) return null;
    }
    return null;
}

pub fn itemOptText(item: *const ItemT, it: *ztcl.Interp, i: usize) ztcl.Error![]const u8 {
    const o = items.optsOf(item.type)[i];
    if (o.field == .tags) return try listText(it, item);
    return item.vals[i] orelse o.default;
}

fn listText(it: *ztcl.Interp, item: *const ItemT) ztcl.Error![]const u8 {
    const a = it.alloc();
    var out: std.ArrayList(u8) = .empty;
    for (item.tags.items, 0..) |t, k| {
        if (k > 0) try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, t, k == 0);
    }
    return out.items;
}

pub fn charLen(s: []const u8) usize {
    var n: usize = 0;
    for (s) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    return n;
}

pub fn byteOf(s: []const u8, chars: usize) usize {
    var n: usize = 0;
    for (s, 0..) |c, i| {
        if (c & 0xC0 != 0x80) {
            if (n == chars) return i;
            n += 1;
        }
    }
    return s.len;
}

pub fn expectCoords(it: *ztcl.Interp, t: items.Type, n: usize) ztcl.Error!void {
    switch (t) {
        .rectangle, .oval, .arc => if (n != 4) return it.fail("wrong # coordinates: expected {s}4, got {d}", .{ if (n == 0) "" else "0 or ", n }),
        .line => {
            if (n % 2 == 1) return it.fail("wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 4) return it.fail("wrong # coordinates: expected at least 4, got {d}", .{n});
        },
        .polygon => {
            if (n % 2 == 1) return it.fail("wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 6) return it.fail("wrong # coordinates: expected at least 6, got {d}", .{n});
        },
        else => if (n != 2) return it.fail("wrong # coordinates: expected 2, got {d}", .{n}),
    }
}

/// Reads coordinates: separate words, or one list.
pub fn readCoords(w: *Widget, it: *ztcl.Interp, args: []const Value, out: *std.ArrayListUnmanaged(f64)) ztcl.Error!void {
    var vals = args;
    if (args.len == 1) vals = try it.list(args[0]);
    for (vals) |v| {
        const t = try it.str(v);
        const f = items.parseDist(t, w.app.scaling) orelse return it.fail("bad screen distance \"{s}\"", .{t});
        try out.append(it.alloc(), f);
    }
}

pub fn createItem(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    if (argv.len < 3) return it.fail("wrong # args: should be \"{s} create type coords ?arg ...?\"", .{w.path});
    const tname = try it.str(argv[2]);
    var ty: ?items.Type = null;
    var hits: usize = 0;
    for (items.type_names, 0..) |n, i| if (tname.len > 0 and std.mem.startsWith(u8, n, tname)) {
        if (std.mem.eql(u8, n, tname)) {
            ty = @fromBackingInt(@intCast(i));
            hits = 1;
            break;
        }
        ty = @fromBackingInt(@intCast(i));
        hits += 1;
    };
    if (hits != 1) return it.fail("unknown or ambiguous item type \"{s}\"", .{tname});
    const t = ty.?;
    // The id goes to the item before its coordinates and options: a
    // create that fails on them uses an id, as in Tk.
    const id = d.next_id;
    d.next_id += 1;
    // The coordinates go up to the first word that starts with "-" and a letter.
    var end: usize = 3;
    while (end < argv.len) : (end += 1) {
        const s = try it.str(argv[end]);
        if (s.len >= 2 and s[0] == '-' and std.ascii.isAlphabetic(s[1])) break;
    }
    var cs: std.ArrayListUnmanaged(f64) = .empty;
    try readCoords(w, it, argv[3..end], &cs);
    try expectCoords(it, t, cs.items.len);
    const nopts = items.optsOf(t).len;
    const vals = try gpa.alloc(?[]u8, nopts);
    @memset(vals, null);
    const item = d.store.add(gpa, .{ .id = id, .type = t, .vals = vals }) catch |e| {
        gpa.free(vals);
        return e;
    };
    errdefer {
        dropCoords(w, item);
        item.free(gpa);
        d.store.remove(gpa, item);
    }
    item.coords.items = try d.coords.alloc(gpa, cs.items.len);
    @memcpy(item.coords.items, cs.items);
    reparse(w, item);
    try configureItem(w, it, item, argv[end..]);
    try d.list.append(gpa, item);
    errdefer _ = d.list.pop();
    try d.store.bind(gpa, item);
    if (item.type == .window) d.windows += 1;
    changed(w);
    return .{ .int = item.id };
}

pub fn deleteItem(w: *Widget, item: *ItemT) void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    if (d.current == item) d.current = null;
    if (d.focus_item == item) d.focus_item = null;
    if (d.sel_item == item) d.sel_item = null;
    if (item.type == .window) {
        if (item.win) |c| unmanage(c);
        d.windows -|= 1;
    }
    var buf: [16]u8 = undefined;
    d.bindings.removeTag(std.fmt.bufPrint(&buf, "{d}", .{item.id}) catch "");
    for (d.list.items, 0..) |x, i| if (x == item) {
        _ = d.list.orderedRemove(i);
        break;
    };
    dropCoords(w, item);
    item.free(gpa);
    d.store.remove(gpa, item);
    compactCoords(w);
}

/// Gives `item` the coordinates `new`: in place for the same count, or
/// else in new room of the pool. The item is in the list of the canvas.
pub fn setCoords(w: *Widget, item: *ItemT, new: []const f64) !void {
    const d = dataOf(w);
    if (new.len == item.coords.items.len) {
        std.mem.copyForwards(f64, item.coords.items, new);
        return;
    }
    const s = try d.coords.alloc(w.app.gpa, new.len);
    @memcpy(s, new);
    d.coords.release(item.coords.items);
    item.coords.items = s;
    compactCoords(w);
}

/// Gives the coordinates of `item` back to the pool.
fn dropCoords(w: *Widget, item: *ItemT) void {
    dataOf(w).coords.release(item.coords.items);
    item.coords.items = &.{};
}

/// Copies the coordinates of each item of the list into one new page
/// when the pool has more waste than use. With no memory for the page,
/// the pool stays as it is.
fn compactCoords(w: *Widget) void {
    const d = dataOf(w);
    if (!d.coords.wasteful()) return;
    const gpa = w.app.gpa;
    var q = coords_mod.Pool.initCapacity(gpa, d.coords.live) catch return;
    for (d.list.items) |x| {
        const s = q.take(x.coords.items.len);
        @memcpy(s, x.coords.items);
        x.coords.items = s;
    }
    d.coords.deinit(gpa);
    d.coords = q;
}
