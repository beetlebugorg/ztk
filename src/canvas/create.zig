//! The items of a canvas (`canvas.zig`): `create`, `itemconfigure`,
//! `delete`, and the coordinates of an item. A create reads the type, the
//! coordinates, and the options of `items.zig`, gives the item the next id,
//! and puts it on top of the stacking order. A configure parses each option
//! again over the item; the built-in bitmaps and the `@file` bitmaps of
//! `bitmaps.zig` are checked by name.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const groups = @import("groups.zig");
const options = @import("../options.zig");
const pathdata = @import("../draw/pathdata.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const spans = @import("spans.zig");
const bitmaps = @import("bitmaps.zig");
const App = @import("../app.zig").App;
const Widget = widget.Widget;
const Value = ztcl.Value;
const canvas = @import("canvas.zig");
const along = @import("along.zig");
const ItemT = @import("canvas.zig").ItemT;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const coords_mod = @import("coords.zig");
const styles_mod = @import("styles.zig");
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
    /// Takes each name as good: the parse of a style keeps each name, so
    /// it does not depend on the images, bitmaps, and windows of the
    /// moment. `configureItem` checked them first.
    any: bool = false,

    fn image(ctx: *anyopaque, name: []const u8) bool {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        if (c.any) return true;
        @import("../tkicons.zig").ensure(c.w.app, name);
        const p = c.w.app.images.find(name) orelse return false;
        // The item makes an instance of the image, as in Tk.
        @import("../image.zig").instance(c.w.app, p);
        return true;
    }

    /// A built-in name is good. An `@file` name is good when the store has
    /// it: `BitmapFiles` read the file before, so the check runs no script.
    /// The messages are those of wish.
    fn bitmap(ctx: *anyopaque, name: []const u8) ?[]const u8 {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        const app = c.w.app;
        if (c.any or findBitmap(app, name) != null) return null;
        const a = app.it.alloc();
        if (isFile(name)) return std.fmt.allocPrint(a, "error reading bitmap file \"{s}\"", .{name[1..]}) catch "error reading bitmap file";
        return std.fmt.allocPrint(a, "bitmap \"{s}\" not defined", .{name}) catch "bitmap not defined";
    }

    fn window(ctx: *anyopaque, name: []const u8) ?[]const u8 {
        const c: *NameCheck = @ptrCast(@alignCast(ctx));
        if (c.any) return null;
        const a = c.w.app.it.alloc();
        const child = c.w.app.find(name) orelse return std.fmt.allocPrint(a, "bad window path name \"{s}\"", .{name}) catch "bad window";
        // As in Tk, the window is a child of the canvas or of one of its
        // ancestors.
        var ok = false;
        if (child != c.w and !child.isToplevel()) {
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
        return .{ .ctx = c, .image = image, .bitmap = bitmap, .window = window, .tcl9 = c.w.app.it.tcl9() };
    }
};

fn isFile(name: []const u8) bool {
    return name.len > 1 and name[0] == '@';
}

/// The `@file` bitmaps that an option names for the first time. A read of
/// a file runs `open`, and a trace or another `open` of the script can
/// delete items or destroy the canvas. So a command collects the names,
/// reads the files, and then looks up its items again, before it changes
/// one.
pub const BitmapFiles = struct {
    names: std.ArrayListUnmanaged([]const u8) = .empty,

    /// Adds the files that `pairs` name for an item of type `t`.
    pub fn add(f: *BitmapFiles, w: *Widget, it: *ztcl.Interp, t: items.Type, pairs: []const Value) ztcl.Error!void {
        const opts = items.optsOf(t);
        var k: usize = 0;
        while (k + 1 < pairs.len) : (k += 2) {
            const name = try it.str(pairs[k + 1]);
            if (!isFile(name) or findBitmap(w.app, name) != null) continue;
            const i = optIndex(opts, try it.str(pairs[k])) orelse continue;
            if (!isBitmap(opts[i].field)) continue;
            for (f.names.items) |n| {
                if (std.mem.eql(u8, n, name)) break;
            } else try f.names.append(it.alloc(), name);
        }
    }

    /// Reads the files. A file that does not read gives its error at the
    /// parse of the option. True when a script could run, so each pointer
    /// to an item is stale.
    pub fn read(f: *const BitmapFiles, w: *Widget, it: *ztcl.Interp) bool {
        const app = w.app;
        for (f.names.items) |name| {
            const text = image_mod.bitmapText(it, "", name[1..]) catch continue;
            const x = image_mod.parseXbm(it.alloc(), text) orelse continue;
            // The script can read the same file.
            if (findBitmap(app, name) != null) continue;
            app.file_bitmaps.add(app.gpa, name, x.w, x.h, x.bits) catch {};
        }
        return f.names.items.len > 0;
    }
};

fn isBitmap(f: items.Field) bool {
    return switch (f) {
        .stipple, .active_stipple, .disabled_stipple, .outline_stipple, .active_outline_stipple, .disabled_outline_stipple, .bitmap, .active_bitmap, .disabled_bitmap => true,
        else => false,
    };
}

/// Parses the options of an item again after a change of its texts, and
/// gives it the shared style with those texts. A shared style already has
/// the parse of its texts.
pub fn reparse(w: *Widget, item: *ItemT) void {
    @import("extent.zig").markStale(w, item);
    if (item.ex().text_cache) |c| c.free(w.app.gpa);
    const s = item.style;
    // A style that items share has no change of its texts.
    if (s.interned or s.refs > 1) return;
    parseStyle(w, s);
    item.style = dataOf(w).styles.intern(w.app.gpa, s);
}

/// `reparse` for a private style whose changed options `configureItem`
/// parsed one by one: it skips the parse of the other options, which
/// costs most of a change of one option, such as the -fill of an item at
/// each frame. A Debug build checks that the result equals a full parse.
/// With SHAPED, no changed option is one of the shapes of the text, so a
/// text item keeps its shaped lines: a turn of a text at each frame shapes
/// nothing (#2385).
fn restyle(w: *Widget, item: *ItemT, shaped: bool) void {
    @import("extent.zig").markStale(w, item);
    if (!shaped) if (item.ex().text_cache) |c| c.free(w.app.gpa);
    const s = item.style;
    std.debug.assert(!s.interned and s.refs == 1);
    if (std.debug.runtime_safety) {
        const got = s.attr;
        parseStyle(w, s);
        std.debug.assert(std.meta.eql(got, s.attr));
    }
    themeFlags(s, w.app.it.tcl9());
    item.style = dataOf(w).styles.intern(w.app.gpa, s);
    // The lines are parts of the text of the style, which has moved.
    if (shaped) if (item.ex().text_cache) |c| c.retext(item.style.attr.text);
}

/// True when a change of the option F keeps the shaped lines of a text.
fn keepsShape(f: items.Field) bool {
    return switch (f) {
        .angle, .fill, .anchor => true,
        else => false,
    };
}

/// Sets the flags of the options that take the color of the theme: an
/// option with no text and the default item color.
fn themeFlags(s: *styles_mod.Style, tcl9: bool) void {
    s.fill_theme = false;
    s.outline_theme = false;
    for (items.optsOf(s.type), s.vals) |o, v| {
        if (v != null) continue;
        switch (o.field) {
            .fill, .foreground, .outline => {},
            else => continue,
        }
        if (!std.mem.eql(u8, items.defaultOf(s.type, o, tcl9), item_color)) continue;
        if (o.field == .outline) s.outline_theme = true else s.fill_theme = true;
    }
}

/// Parses each option of a style from its texts and the defaults.
fn parseStyle(w: *Widget, s: *styles_mod.Style) void {
    var nc: NameCheck = .{ .w = w, .any = true };
    var buf: [256]u8 = undefined;
    var a: items.Attr = .{};
    const opts = items.optsOf(s.type);
    for (opts, s.vals) |o, v| {
        const text = v orelse items.defaultOf(s.type, o, w.app.it.tcl9());
        // A name that goes away (a deleted image) keeps its text, and the item draws no quad.
        _ = items.parse(&a, o.field, text, s.scaling, nc.names(), &buf);
    }
    s.attr = a;
    themeFlags(s, w.app.it.tcl9());
}

/// The option texts of `item` to change, in a private copy of its style
/// when it shares one. `reparse` then shares the style again.
pub fn ownVals(w: *Widget, item: *ItemT) ![]?[]u8 {
    const s = item.style;
    if (!s.interned and s.refs == 1) return s.vals;
    const gpa = w.app.gpa;
    const n = try styles_mod.Table.draft(gpa, item.type, w.app.scaling, s);
    // The copy has the parse of `s`, with its texts in the copy: a full
    // parse costs most of a change of one option. Another scaling gives
    // other distances, so the copy then parses again.
    if (n.scaling == s.scaling) {
        n.attr = rebase(s.attr, s.vals, n.vals);
        n.fill_theme = s.fill_theme;
        n.outline_theme = s.outline_theme;
    } else parseStyle(w, n);
    dataOf(w).styles.release(gpa, s);
    item.style = n;
    return n.vals;
}

/// `attr`, parsed from the texts `from`, with each text that points into
/// a text of `from` moved to the same place in the copy `to`. A field can
/// also point at a default text outside `from`, so the search goes over
/// the few texts that are set, not over each option of the item.
fn rebase(attr: items.Attr, from: []const ?[]u8, to: []const ?[]u8) items.Attr {
    var set: [64]u16 = undefined;
    var k: usize = 0;
    for (from, 0..) |v, i| {
        if (v == null) continue;
        if (k == set.len) return rebaseAll(attr, from, to);
        set[k] = @intCast(i);
        k += 1;
    }
    var a = attr;
    inline for (@typeInfo(items.Attr).@"struct".field_names) |name| {
        if (@FieldType(items.Attr, name) == []const u8) {
            const v = @field(a, name);
            const p = @intFromPtr(v.ptr);
            if (v.len > 0) for (set[0..k]) |i| {
                const o = from[i].?;
                const start = @intFromPtr(o.ptr);
                if (p >= start and p + v.len <= start + o.len) {
                    @field(a, name) = to[i].?[p - start ..][0..v.len];
                    break;
                }
            };
        }
    }
    return a;
}

/// `rebase` over each option, for an item with more texts set than its
/// list holds.
fn rebaseAll(attr: items.Attr, from: []const ?[]u8, to: []const ?[]u8) items.Attr {
    var a = attr;
    inline for (@typeInfo(items.Attr).@"struct".field_names) |name| {
        if (@FieldType(items.Attr, name) == []const u8) {
            const v = @field(a, name);
            const p = @intFromPtr(v.ptr);
            if (v.len > 0) for (from, to) |old, new| {
                const o = old orelse continue;
                const start = @intFromPtr(o.ptr);
                if (p >= start and p + v.len <= start + o.len) {
                    @field(a, name) = new.?[p - start ..][0..v.len];
                    break;
                }
            };
        }
    }
    return a;
}

/// True when each pair gives a color, a number, or a state that the item
/// already has, as the same text. An animation sets the same color at
/// most frames, and then there is nothing to copy, to hash, or to draw.
pub fn unchanged(w: *const Widget, it: *ztcl.Interp, item: *const ItemT, pairs: []const Value) ztcl.Error!bool {
    if (pairs.len % 2 != 0 or item.style.scaling != w.app.scaling) return false;
    const opts = items.optsOf(item.type);
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const i = optIndex(opts, try it.str(pairs[k])) orelse return false;
        switch (opts[i].field) {
            .fill, .outline, .foreground, .background, .width, .start, .extent, .angle, .state, .opacity, .fill_opacity, .stroke_opacity => {},
            else => return false,
        }
        const old = item.style.vals[i] orelse return false;
        if (!std.mem.eql(u8, old, try it.str(pairs[k + 1]))) return false;
    }
    return true;
}

/// Sets the options of an item from name and value pairs. On an error no
/// option changes. The caller reads new `@file` bitmaps first (`BitmapFiles`).
pub fn configureItem(w: *Widget, it: *ztcl.Interp, item: *ItemT, pairs: []const Value) ztcl.Error!void {
    if (item.type == .arc and it.tcl9()) return configureArc9(w, it, item, pairs);
    return configureOpts(w, it, item, pairs);
}

/// True when `name` names the `-height` of an arc of Tk 9.1: the full
/// name, or a start of it that no other option of an arc has.
pub fn isArcHeight(name: []const u8) bool {
    if (name.len < 2 or !std.mem.startsWith(u8, "-height", name)) return false;
    if (name.len == "-height".len) return true;
    for (items.optsOf(.arc)) |op| if (std.mem.startsWith(u8, op.name, name)) return false;
    return true;
}

/// `-height DISTANCE` of an arc of Tk 9.1: the two points become the ends
/// of a chord, and the arc is the part of a circle at DISTANCE from the
/// middle of the chord, clockwise when DISTANCE is positive. The points
/// become the box of the circle and the arc gets its -start and -extent;
/// the option itself keeps no value, as in Tk. Tk 9.1 takes the two
/// points as the chord at create and at each later configure.
fn configureArc9(w: *Widget, it: *ztcl.Interp, item: *ItemT, pairs: []const Value) ztcl.Error!void {
    var rest: std.ArrayListUnmanaged(Value) = .empty;
    var height: ?f64 = null;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try it.str(pairs[k]);
        if (!isArcHeight(name)) {
            try rest.append(it.alloc(), pairs[k]);
            if (k + 1 < pairs.len) try rest.append(it.alloc(), pairs[k + 1]);
            continue;
        }
        if (k + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const text = try it.str(pairs[k + 1]);
        height = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch
            return it.fail("expected floating-point number but got \"{s}\"", .{text});
    }
    try configureOpts(w, it, item, rest.items);
    const h = height orelse return;
    if (h == 0 or item.coords().len < 4) return;
    const cs = dataOf(w).arc_chords.get(item.id) orelse item.coords()[0..4].*;
    const x1 = cs[0];
    const y1 = cs[1];
    const x2 = cs[2];
    const y2 = cs[3];
    const dx = x2 - x1;
    const dy = y2 - y1;
    const len = @sqrt(dx * dx + dy * dy);
    var start: f64 = 0;
    var extent: f64 = 0;
    if (len > 0) {
        // The normal on the side of a positive height, in screen units.
        const nx = dy / len;
        const ny = -dx / len;
        const r = (len * len / 4 + h * h) / (2 * @abs(h));
        const off = h - std.math.sign(h) * r;
        const cx = (x1 + x2) / 2 + off * nx;
        const cy = (y1 + y2) / 2 + off * ny;
        try setCoords(w, item, &.{ cx - r, cy - r, cx + r, cy + r });
        const deg: f64 = 180.0 / std.math.pi;
        const a1 = @mod(std.math.atan2(-(y1 - cy), x1 - cx) * deg, 360);
        const a2 = @mod(std.math.atan2(-(y2 - cy), x2 - cx) * deg, 360);
        start = a1;
        extent = if (h > 0) -@mod(a1 - a2, 360) else @mod(a2 - a1, 360);
    }
    var sb: [64]u8 = undefined;
    var eb: [64]u8 = undefined;
    try configureOpts(w, it, item, &.{
        .{ .str = "-start" },  .{ .str = std.fmt.bufPrint(&sb, "{d}", .{start}) catch "0" },
        .{ .str = "-extent" }, .{ .str = std.fmt.bufPrint(&eb, "{d}", .{extent}) catch "0" },
    });
}

fn configureOpts(w: *Widget, it: *ztcl.Interp, item: *ItemT, pairs: []const Value) ztcl.Error!void {
    const gpa = w.app.gpa;
    // The image before the change, for the events of a test image.
    const old_image = if (item.type == .image) try it.alloc().dupe(u8, item.style.attr.image) else "";
    defer if (item.type == .image and !std.mem.eql(u8, old_image, item.style.attr.image)) {
        image_mod.testUse(w.app, old_image, "free");
        image_mod.testUse(w.app, item.style.attr.image, "get");
    };
    defer {
        if (!item.style.attr.stroke_scale) dataOf(w).fixed_strokes = true;
    }
    const opts = items.optsOf(item.type);
    var nc: NameCheck = .{ .w = w };
    var buf: [256]u8 = undefined;
    // Check each value first.
    var probe = item.style.attr;
    var styled = false;
    var shaped = true;
    var along_changed = false;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try it.str(pairs[k]);
        const i = try findOpt(it, opts, name);
        if (k + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const text = try it.str(pairs[k + 1]);
        if (items.parse(&probe, opts[i].field, text, w.app.scaling, nc.names(), &buf)) |m| return failAttr(it, opts[i].field, text, m);
        // A tag expression with an error fails here, as in `find withtag`.
        if (opts[i].field == .along and probe.along.len > 0) _ = try @import("search.zig").search(w, it, .{ .str = probe.along });
    }
    k = 0;
    while (k < pairs.len) : (k += 2) {
        const i = try findOpt(it, opts, try it.str(pairs[k]));
        const text = try it.str(pairs[k + 1]);
        if (opts[i].field == .tags) {
            // The list as given, with a name twice when the script gives
            // it twice: `gettags` shows it so, as in Tk. The tag index is
            // a set, so a second copy changes no search.
            var list: std.ArrayListUnmanaged([]const u8) = .empty;
            for (try it.list(pairs[k + 1])) |tv| try list.append(it.alloc(), try it.str(tv));
            try setTags(w, item, list.items);
            continue;
        }
        if (opts[i].field == .window) try setWindow(w, item, text);
        if (opts[i].field == .d) {
            // The segments of the item hold the data, not the style.
            const new = try parsePath(gpa, it, text);
            errdefer gpa.free(new);
            // Only the history gives a path with no point: `dchars` can
            // leave one, and an undo brings it back (ztk#1249).
            if (new.len == 0 and !dataOf(w).history.busy) return it.fail("bad path data \"{s}\": no point", .{text});
            const pts = try it.alloc().alloc(f64, 2 * pathdata.pointCount(new));
            pathdata.points(new, pts);
            try setCoords(w, item, pts);
            gpa.free(item.exm().segs);
            item.exm().segs = new;
            continue;
        }
        if (opts[i].field == .spans) {
            // An empty list changes nothing in an item with no spans, whose
            // style other items can share.
            const had = item.style.attr.spans.len > 0;
            try setSpans(w, it, item, text);
            if (had or item.style.attr.spans.len > 0) {
                styled = true;
                shaped = false;
            }
            continue;
        }
        // A new text has no spans.
        if (opts[i].field == .text) try dropSpans(w, item);
        var one = item.style.attr;
        _ = items.parse(&one, opts[i].field, text, w.app.scaling, nc.names(), &buf);
        const vals = try ownVals(w, item);
        // Tk 9.1 gives back the text of a -dashoffset, and 8.6 the pixels.
        const as_given = opts[i].field == .dash_offset and it.tcl9();
        const index: ?[]const u8 = if (opts[i].field == .underline and it.tcl9()) try options.Index9.parse(text).?.text(gpa) else null;
        const keep = index orelse (if (as_given) null else try items.canonical(gpa, opts[i].field, &one)) orelse try gpa.dupe(u8, text);
        if (vals[i]) |old| gpa.free(old);
        vals[i] = @constCast(keep);
        // The private style has the parse of its other options: only this
        // one changes, from the text that the style now owns.
        _ = items.parse(&item.style.attr, opts[i].field, keep, w.app.scaling, nc.names(), &buf);
        if (opts[i].field == .along) along_changed = true;
        styled = true;
        if (!keepsShape(opts[i].field)) shaped = false;
    }
    if (along_changed) along.refChanged(w, item);
    if (styled) restyle(w, item, shaped) else reparse(w, item);
    if (item.type == .text) item.exm().insert = @min(item.ex().insert, charLen(item.style.attr.text));
}

/// Sets `-spans` of a text item, and `-text` to the joined text. An empty
/// list drops the spans and keeps the text.
fn setSpans(w: *Widget, it: *ztcl.Interp, item: *ItemT, text: []const u8) ztcl.Error!void {
    const gpa = w.app.gpa;
    var msg: []const u8 = "bad spans";
    var buf: [256]u8 = undefined;
    // `configureItem` checked the list.
    const list = spans.compact(spans.parse(it.alloc(), text, w.app.scaling, &msg, &buf) catch return it.fail("{s}", .{msg}));
    if (list.len == 0) return dropSpans(w, item);
    const form = try gpa.dupe(u8, try spans.format(it.alloc(), list));
    errdefer gpa.free(form);
    const all = try spans.join(gpa, list);
    errdefer gpa.free(all);
    const vals = try ownVals(w, item);
    inline for (.{ .text, .spans }, .{ all, form }) |field, new| {
        const i = item.optIndex(field).?;
        if (vals[i]) |old| gpa.free(old);
        vals[i] = new;
    }
    item.style.attr.text = all;
    item.style.attr.spans = form;
}

/// Drops the spans of a text item: the option is then not set.
fn dropSpans(w: *Widget, item: *ItemT) !void {
    if (item.style.attr.spans.len == 0) return;
    const vals = try ownVals(w, item);
    const i = item.optIndex(.spans).?;
    if (vals[i]) |old| w.app.gpa.free(old);
    vals[i] = null;
    item.style.attr.spans = "";
}

/// Gives `item` the tags of `names`. A name can be in the list twice.
pub fn setTags(w: *Widget, item: *ItemT, names: []const []const u8) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const new = try d.tagsets.intern(gpa, names);
    errdefer d.tagsets.release(gpa, new);
    try d.tag_index.change(gpa, item, item.tagNames(), names);
    d.tagsets.release(gpa, item.tags);
    item.tags = new;
    if (d.clip_named) @import("canvas.zig").changed(w);
    along.retagged(w, item);
}

pub fn findOpt(it: *ztcl.Interp, opts: []const items.Opt, name: []const u8) ztcl.Error!usize {
    return optIndex(opts, name) orelse options.failCode(it, "TK LOOKUP OPTION", name, "{s} option \"{s}\"", .{ if (isPrefix(opts, name)) "ambiguous" else "unknown", name });
}

/// True when `name` starts the name of an option.
fn isPrefix(opts: []const items.Opt, name: []const u8) bool {
    if (name.len < 2) return false;
    for (opts) |o| if (std.mem.startsWith(u8, o.name, name)) return true;
    return false;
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
    if (o.field == .d) {
        const segs = @constCast(item).pathSegs();
        return pathdata.format(it.alloc(), segs) catch return error.OutOfMemory;
    }
    if (item.style.vals[i]) |v| return v;
    // An angle of an arc reads as a double, as in Tk: 0.0, not 0. Its
    // style reads as pieslice.
    if (o.field == .start or o.field == .extent or o.field == .arc_style) {
        if (try items.canonical(it.alloc(), o.field, &item.style.attr)) |t| return t;
    }
    return defaultText(item.type, o, it.tcl9());
}

/// The default of an option as `itemcget` and `itemconfigure` give it. The
/// default color of an item reads `#000000`, as in Tk.
pub fn defaultText(t: items.Type, o: items.Opt, tcl9: bool) []const u8 {
    const text = items.defaultOf(t, o, tcl9);
    return if (std.mem.eql(u8, text, item_color)) "#000000" else text;
}

fn listText(it: *ztcl.Interp, item: *const ItemT) ztcl.Error![]const u8 {
    const a = it.alloc();
    var out: std.ArrayList(u8) = .empty;
    for (item.tagNames(), 0..) |t, k| {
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

/// Fails with a wrong count of coordinates, with the code of Tk:
/// TK CANVAS COORDS and the item type in capitals.
fn failCoords(it: *ztcl.Interp, t: items.Type, comptime fmt: []const u8, args: anytype) ztcl.Error {
    var buf: [32]u8 = undefined;
    const up = std.ascii.upperString(&buf, @tagName(t)[0..@min(@tagName(t).len, buf.len)]);
    return it.failWords(&.{ "TK", "CANVAS", "COORDS", up }, fmt, args);
}

pub fn expectCoords(it: *ztcl.Interp, t: items.Type, n: usize) ztcl.Error!void {
    switch (t) {
        .rectangle, .oval, .arc => if (n != 4) return failCoords(it, t, "wrong # coordinates: expected {s}4, got {d}", .{ if (n == 0) "" else "0 or ", n }),
        .line => {
            if (n % 2 == 1) return failCoords(it, t, "wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 4) return failCoords(it, t, "wrong # coordinates: expected at least 4, got {d}", .{n});
        },
        .polygon => if (n % 2 == 1) return failCoords(it, t, "wrong # coordinates: expected an even number, got {d}", .{n}),
        .group => if (n != 0) return failCoords(it, t, "wrong # coordinates: expected 0, got {d}", .{n}),
        .path => {
            if (n % 2 == 1) return failCoords(it, t, "wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 2) return failCoords(it, t, "wrong # coordinates: expected at least 2, got {d}", .{n});
        },
        else => if (n != 2) return failCoords(it, t, "wrong # coordinates: expected 2, got {d}", .{n}),
    }
}

/// Checks the count of the coordinates of an item of type `t` before a
/// parse of their values, with the messages of Tk. `words` are the words
/// of the coordinates: one word is a list. The words of a type of one
/// point (text, bitmap, image, window) are at most two, and a rectangle,
/// an oval, or an arc has four. Tk checks the count of the words first,
/// so `.c create rect x 1 2` gives a wrong count, not a bad distance.
/// From the procs `ArcCoords`, `RectOvalCoords`, `TextCoords`,
/// `LineCoords`, and `PolygonCoords` of tkCanvArc.c, tkRectOval.c,
/// tkCanvText.c, tkCanvLine.c, and tkCanvPoly.c of Tk 8.6.16.
pub fn checkCoordWords(it: *ztcl.Interp, t: items.Type, words: []const Value) ztcl.Error!void {
    const listed = words.len == 1;
    const n = if (listed) (try it.list(words[0])).len else words.len;
    switch (t) {
        .arc => if (n != 4) return if (listed)
            failCoords(it, t, "wrong # coordinates: expected 4, got {d}", .{n})
        else
            failCoords(it, t, "wrong # coordinates: expected 0 or 4, got {d}", .{n}),
        .rectangle, .oval => if (n != 4) return failCoords(it, t, "wrong # coordinates: expected 0 or 4, got {d}", .{n}),
        .line => {
            if (n % 2 == 1) return failCoords(it, t, "wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 4) return failCoords(it, t, "wrong # coordinates: expected at least 4, got {d}", .{n});
        },
        .polygon => if (n % 2 == 1) return failCoords(it, t, "wrong # coordinates: expected an even number, got {d}", .{n}),
        .path => {},
        .group => if (n != 0) return failCoords(it, t, "wrong # coordinates: expected 0, got {d}", .{n}),
        else => if (listed) {
            if (n != 2) return failCoords(it, t, "wrong # coordinates: expected 2, got {d}", .{n});
        } else if (n != 2) return failCoords(it, t, "wrong # coordinates: expected 0 or 2, got {d}", .{n}),
    }
}

/// True for a line with one point in an undo: `dchars` leaves such a line,
/// and a script gets an error for it. A trace can run a script in an undo,
/// so all other counts are checked there too.
pub fn onePoint(w: *Widget, it: *ztcl.Interp, t: items.Type, words: []const Value) ztcl.Error!bool {
    if (t != .line or !dataOf(w).history.busy) return false;
    return (if (words.len == 1) (try it.list(words[0])).len else words.len) == 2;
}

/// Reads coordinates: separate words, or one list.
pub fn readCoords(w: *Widget, it: *ztcl.Interp, args: []const Value, out: *std.ArrayListUnmanaged(f64)) ztcl.Error!void {
    var vals = args;
    if (args.len == 1) vals = try it.list(args[0]);
    for (vals) |v| {
        const t = try it.str(v);
        const f = items.parseDist(t, w.app.scaling) orelse return options.failPixels(it, "TK VALUE PIXELS", t, false);
        try out.append(it.alloc(), f);
    }
}

/// The segments of path data, owned by the allocator of the app.
pub fn parsePath(gpa: std.mem.Allocator, it: *ztcl.Interp, text: []const u8) ztcl.Error![]pathdata.Seg {
    return pathdata.parse(gpa, text) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.BadPath => return it.fail("bad path data \"{s}\"", .{text}),
    };
}

/// The item type that `v` names: a type of Tk, or a prefix of one;
/// then a type of ztk.
pub fn typeArg(it: *ztcl.Interp, v: Value) ztcl.Error!items.Type {
    const tname = try it.str(v);
    var ty: ?items.Type = null;
    var hits: usize = 0;
    // The types of Tk first: a type of ztk (`path`) takes only a prefix
    // that no type of Tk has, so an abbreviation keeps its meaning.
    for ([_][2]usize{ .{ 0, items.tk_types }, .{ items.tk_types, items.type_names.len } }) |range| {
        for (items.type_names[range[0]..range[1]], range[0]..) |n, i| if (tname.len > 0 and std.mem.startsWith(u8, n, tname)) {
            if (std.mem.eql(u8, n, tname)) {
                ty = @fromBackingInt(@intCast(i));
                hits = 1;
                break;
            }
            ty = @fromBackingInt(@intCast(i));
            hits += 1;
        };
        if (hits > 0) break;
    }
    if (hits != 1) return it.failWords(&.{ "TK", "LOOKUP", "CANVAS_ITEM_TYPE", tname }, "unknown or ambiguous item type \"{s}\"", .{tname});
    return ty.?;
}

/// The options of a `create` with `-parent GROUP` taken out, and the id
/// of that group, or 0 for none. An empty GROUP is the top.
fn takeParent(w: *Widget, it: *ztcl.Interp, pairs: []const Value) ztcl.Error!struct { rest: []const Value, parent: u32 } {
    const at = for (0..(pairs.len + 1) / 2) |k| {
        if (std.mem.eql(u8, try it.str(pairs[2 * k]), "-parent")) break 2 * k;
    } else return .{ .rest = pairs, .parent = 0 };
    var rest: std.ArrayListUnmanaged(Value) = .empty;
    try rest.appendSlice(it.alloc(), pairs[0..at]);
    var parent: u32 = 0;
    var k = at;
    while (k < pairs.len) : (k += 2) {
        if (!std.mem.eql(u8, try it.str(pairs[k]), "-parent")) {
            try rest.appendSlice(it.alloc(), pairs[k..@min(k + 2, pairs.len)]);
            continue;
        }
        if (k + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"-parent\" missing", .{});
        parent = if ((try it.str(pairs[k + 1])).len == 0) 0 else (try groups.groupArg(w, it, pairs[k + 1])).id;
    }
    return .{ .rest = rest.items, .parent = parent };
}

pub fn createItem(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} create type coords ?arg ...?\"", .{w.path});
    const tname = try it.str(argv[2]);
    const t = try typeArg(it, argv[2]);
    // Tk asks for the coordinates with the type as the script wrote it
    // (tkCanvas.c, CanvasWidgetCmd).
    if (argv.len < 4 and t != .group) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} create {s} coords ?arg ...?\"", .{ w.path, tname });
    // The id goes to the item before its coordinates and options: a
    // create that fails on them uses an id, as in Tk.
    const id = if (d.reuse_id) |r| r else blk: {
        d.next_id += 1;
        break :blk d.next_id - 1;
    };
    d.reuse_id = null;
    // The coordinates go up to the first word that starts with "-" and a letter.
    var end: usize = 3;
    while (end < argv.len) : (end += 1) {
        const s = try it.str(argv[end]);
        if (s.len >= 2 and s[0] == '-' and std.ascii.isAlphabetic(s[1])) break;
    }
    // A type of one point takes one or two words of coordinates: the
    // words after them are options (CreateText, CreateImage of Tk).
    switch (t) {
        .text, .bitmap, .image, .window => end = @min(end, 5),
        else => {},
    }
    var cs: std.ArrayListUnmanaged(f64) = .empty;
    // A path: one word of path data in place of the coordinates.
    var segs: []pathdata.Seg = &.{};
    defer gpa.free(segs);
    if (t == .path) {
        if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} create path pathData ?arg ...?\"", .{w.path});
        segs = try parsePath(gpa, it, try it.str(argv[3]));
        if (segs.len == 0 and !dataOf(w).history.busy) return it.fail("bad path data \"\": no point", .{});
        end = 4;
        try cs.resize(it.alloc(), 2 * pathdata.pointCount(segs));
        pathdata.points(segs, cs.items);
    } else {
        if (!try onePoint(w, it, t, argv[3..end])) try checkCoordWords(it, t, argv[3..end]);
        try readCoords(w, it, argv[3..end], &cs);
    }
    if ((t != .path or segs.len > 0) and !(t == .line and cs.items.len == 2)) try expectCoords(it, t, cs.items.len);
    const opts = try takeParent(w, it, argv[end..]);
    if (t == .group and opts.parent != 0) try groups.checkLevels(d, it, null, d.store.get(opts.parent).?);
    // Before the item has coordinates in the pool: a script can delete
    // other items, and the pool then moves.
    var files: BitmapFiles = .{};
    try files.add(w, it, t, opts.rest);
    if (files.read(w, it) and !w.alive()) return .{ .int = id };
    const st = try styles_mod.Table.draft(gpa, t, w.app.scaling, null);
    const item = d.store.add(gpa, .{ .id = id, .type = t, .style = st }) catch |e| {
        d.styles.release(gpa, st);
        return e;
    };
    errdefer {
        // The canvas lets go of the window that `-window` gave it.
        if (item.ex().win) |c| unmanage(c);
        along.gone(w, item);
        dropCoords(w, item);
        d.styles.release(gpa, item.style);
        d.tag_index.removeItem(gpa, item, item.tagNames());
        d.spatial.forget(item);
        d.tagsets.release(gpa, item.tags);
        item.free(gpa);
        d.store.remove(gpa, item);
    }
    if (@import("canvas.zig").hasExtra(t)) {
        const e = try gpa.create(@import("canvas.zig").Extra);
        e.* = .{ .gpa = gpa };
        item.extra = e;
        if (t == .path) {
            e.segs = segs;
            segs = &.{};
        }
    }
    item.setCoordSlice(try d.coords.alloc(gpa, cs.items.len));
    @memcpy(item.coords(), cs.items);
    try keepChord(w, it, item);
    orderCorners(item);
    errdefer _ = d.arc_chords.remove(item.id);
    // The style stays private until `configureItem` sets the options, and
    // its `reparse` then shares it.
    parseStyle(w, item.style);
    try configureItem(w, it, item, opts.rest);
    // A script that the options ran can delete the group.
    if (opts.parent != 0 and d.store.get(opts.parent) == null) return it.fail("group {d} doesn't exist", .{opts.parent});
    try d.order.append(gpa, item);
    errdefer d.order.remove(gpa, item);
    errdefer _ = d.parents.remove(item.id);
    if (opts.parent != 0) try groups.placeNew(w, item, opts.parent) else try @import("layers.zig").placeNew(w, item);
    try d.store.bind(gpa, item);
    if (item.type == .window) d.windows += 1;
    along.placed(w, item);
    canvas.testDamage(w, item);
    changed(w);
    return .{ .int = item.id };
}

/// Puts the corners of a rectangle, an oval, or an arc in order, as Tk
/// keeps them: `coords` gives the left, top, right, and bottom.
pub fn orderCorners(item: *ItemT) void {
    switch (item.type) {
        .rectangle, .oval, .arc => {},
        else => return,
    }
    const c = item.coords();
    if (c.len == 4) c[0..4].* = items.corners(c);
}

/// Keeps the points of an arc of Tk 9.1 as the chord of a later -height.
pub fn keepChord(w: *Widget, it: *ztcl.Interp, item: *ItemT) !void {
    if (item.type != .arc or !it.tcl9() or item.coords().len < 4) return;
    try dataOf(w).arc_chords.put(w.app.gpa, item.id, item.coords()[0..4].*);
}

pub fn deleteItem(w: *Widget, item: *ItemT) void {
    const d = dataOf(w);
    _ = d.arc_chords.remove(item.id);
    if (d.kept_cuts.fetchRemove(item)) |kv| {
        var k = kv.value;
        k.deinit(w.app.gpa);
    }
    if (d.parents.count() > 0) _ = d.parents.remove(item.id);
    if (item.type == .image) image_mod.testUse(w.app, item.style.attr.image, "free");
    canvas.testDamage(w, item);
    const gpa = w.app.gpa;
    along.gone(w, item);
    if (d.current == item) d.current = null;
    if (d.focus_item == item) d.focus_item = null;
    if (d.sel_item == item) d.sel_item = null;
    if (d.anchor_item == item) d.anchor_item = null;
    if (item.type == .window) {
        if (item.ex().win) |c| unmanage(c);
        d.windows -|= 1;
    }
    var buf: [16]u8 = undefined;
    d.bindings.removeTag(std.fmt.bufPrint(&buf, "{d}", .{item.id}) catch "");
    d.order.remove(gpa, item);
    dropCoords(w, item);
    d.styles.release(gpa, item.style);
    d.tag_index.removeItem(gpa, item, item.tagNames());
    d.spatial.forget(item);
    d.tagsets.release(gpa, item.tags);
    item.free(gpa);
    d.store.remove(gpa, item);
    compactCoords(w);
}

/// Gives `item` the coordinates `new`: in place for the same count, or
/// else in new room of the pool. The item is in the list of the canvas.
pub fn setCoords(w: *Widget, item: *ItemT, new: []const f64) !void {
    const d = dataOf(w);
    if (new.len == item.coords().len) {
        std.mem.copyForwards(f64, item.coords(), new);
        return;
    }
    const s = try d.coords.alloc(w.app.gpa, new.len);
    @memcpy(s, new);
    d.coords.release(item.coords());
    item.setCoordSlice(s);
    compactCoords(w);
}

/// Gives the coordinates of `item` back to the pool.
fn dropCoords(w: *Widget, item: *ItemT) void {
    dataOf(w).coords.release(item.coords());
    item.setCoordSlice(&.{});
}

/// Copies the coordinates of each item of the list into one new page
/// when the pool has more waste than use. With no memory for the page,
/// the pool stays as it is.
fn compactCoords(w: *Widget) void {
    const d = dataOf(w);
    if (!d.coords.wasteful()) return;
    const gpa = w.app.gpa;
    var q = coords_mod.Pool.initCapacity(gpa, d.coords.live) catch return;
    var oi3 = d.order.iterator();
    while (oi3.next()) |x| {
        const s = q.take(x.coords().len);
        @memcpy(s, x.coords());
        x.setCoordSlice(s);
    }
    d.coords.deinit(gpa);
    d.coords = q;
}

/// Fails with the message of a bad item option, and the error code that
/// Tk 8.6 or Tk 9.1 gives for the option `field`. A bad screen distance
/// and a missing image or font get the message of the Tcl release
/// (options.failPixels, options.notExist).
fn failAttr(it: *ztcl.Interp, field: items.Field, text: []const u8, m: []const u8) ztcl.Error {
    const t9 = it.tcl9();
    switch (field) {
        // Each bad word of the shape gives the message for the whole list.
        .arrow_shape => return it.failCode("TK CANVAS ARROW_SHAPE", "bad arrow shape \"{s}\": must be list with three numbers", .{text}),
        // A text that starts as a pattern of dots and dashes is no list
        // of integers.
        .dash, .active_dash, .disabled_dash => if (text.len > 0 and std.mem.indexOfScalar(u8, "-.,_", text[0]) != null)
            return it.failCode("TK VALUE DASH", "bad dash list \"{s}\": must be a list of integers or a format like \"-..\"", .{text}),
        else => {},
    }
    const head = "bad screen distance \"";
    if (std.mem.startsWith(u8, m, head) and m.len > head.len and m[m.len - 1] == '"') {
        const bad = m[head.len .. m.len - 1];
        const code8: ?[]const u8 = switch (field) {
            .width, .active_width, .disabled_width => if (items.parseDist(text, 1) != null) "TK VALUE PIXELS" else "TK VALUE FRACTIONAL_PIXELS",
            .along_offset, .along_normal => "TK VALUE PIXELS",
            else => null,
        };
        return options.failPixels(it, code8, bad, false);
    }
    const msg = if (t9 and std.mem.endsWith(u8, m, "doesn't exist"))
        try std.fmt.allocPrint(it.alloc(), "{s}does not exist", .{m[0 .. m.len - "doesn't exist".len]})
    else
        m;
    if (std.mem.startsWith(u8, m, "invalid color name")) return it.failCode("TK VALUE COLOR", "{s}", .{msg});
    const Code = struct { []const u8, ?[]const u8 };
    const c: ?Code = switch (field) {
        .fill, .active_fill, .disabled_fill, .outline, .active_outline, .disabled_outline, .foreground, .active_foreground, .disabled_foreground, .background, .active_background, .disabled_background => .{ "TK LOOKUP COLOR", text },
        .arc_style => .{ "TK CANVAS ARC_STYLE", null },
        .arrow => .{ "TK CANVAS ARROW", null },
        .cap => .{ "TK VALUE CAP", null },
        .join => .{ "TK VALUE JOIN", null },
        .anchor => if (t9) .{ "TCL LOOKUP INDEX anchor", text } else .{ "TK VALUE ANCHOR", null },
        .justify => if (t9) .{ "TCL LOOKUP INDEX justification", text } else .{ "TK VALUE JUSTIFY", null },
        .state => .{ "TK VALUE STATE", null },
        .dash, .active_dash, .disabled_dash => .{ "TK VALUE DASH", null },
        .offset, .outline_offset => .{ "TK VALUE OFFSET", null },
        .stipple, .active_stipple, .disabled_stipple, .outline_stipple, .active_outline_stipple, .disabled_outline_stipple, .bitmap, .active_bitmap, .disabled_bitmap => .{ "TK LOOKUP BITMAP", text },
        .image, .active_image, .disabled_image => .{ "TK LOOKUP IMAGE", text },
        .font => .{ "TK LOOKUP FONT", text },
        .window => if (std.mem.startsWith(u8, m, "can't use ")) .{ "TK GEOMETRY HIERARCHY", null } else .{ "TK LOOKUP WINDOW", text },
        .start, .extent, .angle, .opacity, .fill_opacity, .stroke_opacity, .miter_limit => .{ "TCL VALUE NUMBER", null },
        .smooth, .stroke_scale => .{ "TCL VALUE BOOLEAN", null },
        .spline_steps => .{ if (t9) "TCL VALUE NUMBER" else "TCL VALUE INTEGER", null },
        .underline => if (t9) null else .{ "TCL VALUE INTEGER", null },
        else => null,
    };
    const code = c orelse return it.fail("{s}", .{msg});
    return options.failCode(it, code[0], code[1], "{s}", .{msg});
}
