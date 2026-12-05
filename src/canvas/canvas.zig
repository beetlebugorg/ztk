//! The canvas class. It holds a list of items in stacking order, each
//! with an id, tags, coordinates, and the options of its type
//! (`items.zig`). The widget subcommands of `wish` 8.6.16 work on a
//! `tagOrId` (`tags.zig`). The canvas has the scroll protocol of
//! `scroll.zig` on each axis, with `-scrollregion`, `-confine`, and the
//! increments. The paint draws only the items whose bounding box meets
//! the window. A rectangle and a circle are one box quad each. The other
//! shapes go through the coverage rows of `path.zig`. A text item uses
//! the shaping and the glyph atlas of the text engine. An image or a
//! bitmap is one box quad for each run of equal pixels in a row.
//!
//! Pointer events pick the current item: the top item under the pointer
//! that is not hidden or disabled. A change of the current item sends
//! Leave to the old item and Enter to the new one. The item bindings run
//! before the bindings of the widget, as in Tk, with the tags `all`, the
//! tags of the item, and the id of the item. A window item puts a child
//! of the canvas at its coordinates: the canvas is the geometry manager
//! of that child.
//!
//! `ztk::animate {.c tagOrId} -coords {...} -fill red` moves the items
//! on the UI thread at each frame, and the paint gives the render thread
//! the quads at the time of the frame and at the end, so the render
//! thread moves them while the UI thread is busy.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const path = @import("../path.zig");
const bind = @import("../bind.zig");
const layout = @import("../layout.zig");
const scroll = @import("../scroll.zig");
const gesture = @import("../gesture.zig");
const easing = @import("../base/easing.zig");
const shape = @import("../text/shape.zig");
const atlas_mod = @import("../text/atlas.zig");
const raster = @import("../text/raster.zig");
const font_mod = @import("../text/font.zig");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const tags_mod = @import("tags.zig");
const bitmaps = @import("bitmaps.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const Item = ItemT;

const state_words = [_][]const u8{ "normal", "disabled" };

pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width },
    .{ .name = "-closeenough", .db_name = "closeEnough", .db_class = "CloseEnough", .type = .double, .default = "1" },
    .{ .name = "-confine", .db_name = "confine", .db_class = "Confine", .type = .boolean, .default = "1" },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "7c" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "1" },
    .{ .name = "-insertbackground", .db_name = "insertBackground", .db_class = "Foreground", .type = .color, .default = "#000000" },
    .{ .name = "-insertborderwidth", .db_name = "insertBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-insertofftime", .db_name = "insertOffTime", .db_class = "OffTime", .type = .int, .default = "300" },
    .{ .name = "-insertontime", .db_name = "insertOnTime", .db_class = "OnTime", .type = .int, .default = "600" },
    .{ .name = "-insertwidth", .db_name = "insertWidth", .db_class = "InsertWidth", .type = .pixels, .default = "2" },
    .{ .name = "-offset", .db_name = "offset", .db_class = "Offset", .type = .string, .default = "0,0", .check = options.checkOffset },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat" },
    .{ .name = "-scrollregion", .db_name = "scrollRegion", .db_class = "ScrollRegion", .type = .string, .allow_empty = true },
    .{ .name = "-selectbackground", .db_name = "selectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3" },
    .{ .name = "-selectborderwidth", .db_name = "selectBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1" },
    .{ .name = "-selectforeground", .db_name = "selectForeground", .db_class = "Background", .type = .color, .default = "#000000" },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .word, .default = "normal", .words = &state_words, .word_name = "state value" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "10c" },
    .{ .name = "-xscrollcommand", .db_name = "xScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
    .{ .name = "-xscrollincrement", .db_name = "xScrollIncrement", .db_class = "ScrollIncrement", .type = .pixels, .default = "0" },
    .{ .name = "-yscrollcommand", .db_name = "yScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
    .{ .name = "-yscrollincrement", .db_name = "yScrollIncrement", .db_class = "ScrollIncrement", .type = .pixels, .default = "0" },
};

const subcommand_list = "addtag, bbox, bind, canvasx, canvasy, cget, configure, coords, create, dchars, delete, dtag, find, focus, gettags, icursor, image, imove, index, insert, itemcget, itemconfigure, lower, move, moveto, postscript, raise, rchars, rotate, scale, scan, select, type, xview, or yview";

/// The default color of the items (`items.zig`), as Tk on X11 gives it:
/// `black` in Tk 8.6 and `#000000` in Tk 9. An item with this default
/// gets the color of the theme.
fn isItemColor(text: []const u8) bool {
    return std.mem.eql(u8, text, "black") or std.mem.eql(u8, text, "#000000");
}

pub const class: widget.Class = .{
    .drag_items = @import("../dragimage.zig").canvas,
    .command = "canvas",
    .tk_class = "Canvas",
    .clips_children = true,
    .synonym_db_name = true,
    .role = "canvas",
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .configured = configured,
    .measure = measure,
    .paint = paintCanvas,
    .pan = pan,
    .subcommand = subcommand,
    .bad_option_list = subcommand_list,
    .event = itemEvent,
};

/// The cache of the shaped lines of a text item.
const TextCache = struct {
    scale: f32 = 0,
    runs: []shape.Run = &.{},
    lines: []const []const u8 = &.{},
    /// The byte offset of each line in the text.
    starts: []usize = &.{},
    width: f64 = 0,
    ascent: i32 = 0,
    line_h: i32 = 0,

    fn free(c: *TextCache, gpa: std.mem.Allocator) void {
        for (c.runs) |*r| r.deinit(gpa);
        gpa.free(c.runs);
        gpa.free(c.lines);
        gpa.free(c.starts);
        c.* = .{};
    }
};

/// The quads of the last paint of a rectangle, oval, polygon, line, or
/// arc, and the key of that paint. A paint with the same key appends the
/// same quads with no new spans of `path.fill` (issue 689): a filled
/// shape costs in proportion to its area, and most items of a canvas
/// rest from one frame to the next.
const ShapeCache = struct {
    key: u64 = 0,
    quads: []scene.Quad = &.{},

    fn free(c: *ShapeCache, gpa: std.mem.Allocator) void {
        gpa.free(c.quads);
        c.* = .{};
    }
};

pub const ItemT = struct {
    id: u32,
    type: items.Type,
    coords: std.ArrayListUnmanaged(f64) = .empty,
    tags: std.ArrayListUnmanaged([]u8) = .empty,
    /// The text of each option of the type that the script set, or null. Owned.
    vals: []?[]u8,
    /// True only while `raise` or `lower` moves the item.
    moving: bool = false,
    attr: items.Attr = .{},
    /// The default black of Tk for the fill or the outline: the paint uses the color of the theme.
    fill_theme: bool = false,
    outline_theme: bool = false,
    /// The bounding box of `bbox`, or null for no area. Valid when `box_ok`.
    box: ?items.Box = null,
    box_ok: bool = false,
    /// The extent of a text, image, bitmap, or window item: x1, y1, x2, y2.
    extent: [4]f64 = .{ 0, 0, 0, 0 },
    text_cache: TextCache = .{},
    shape_cache: ShapeCache = .{},
    /// The insert cursor of a text item, as a character index.
    insert: usize = 0,
    /// The window of a window item.
    win: ?*Widget = null,
    deleted: bool = false,

    fn free(it: *ItemT, gpa: std.mem.Allocator) void {
        it.coords.deinit(gpa);
        for (it.tags.items) |t| gpa.free(t);
        it.tags.deinit(gpa);
        for (it.vals) |v| if (v) |s| gpa.free(s);
        gpa.free(it.vals);
        it.text_cache.free(gpa);
        it.shape_cache.free(gpa);
        gpa.destroy(it);
    }

    fn hasTag(it: *const ItemT, t: []const u8) bool {
        for (it.tags.items) |x| if (std.mem.eql(u8, x, t)) return true;
        return false;
    }

    fn optIndex(it: *const ItemT, field: items.Field) ?usize {
        for (items.optsOf(it.type), 0..) |o, i| if (o.field == field) return i;
        return null;
    }
};

const Data = struct {
    /// Bottom first.
    list: std.ArrayListUnmanaged(*ItemT) = .empty,
    ids: std.AutoHashMapUnmanaged(u32, *ItemT) = .empty,
    next_id: u32 = 1,
    bindings: bind.Table,
    /// The current item (`current`), and whether a button holds it.
    current: ?*ItemT = null,
    pointer_in: bool = false,
    last_x: i32 = 0,
    last_y: i32 = 0,
    /// The focus item, for keys and the insert cursor.
    focus_item: ?*ItemT = null,
    sel_item: ?*ItemT = null,
    sel_first: usize = 0,
    sel_last: usize = 0,
    sel_anchor: usize = 0,
    /// The view of each axis when a scroll region is set.
    vx: scroll.View = .{ .fit_inside = true },
    vy: scroll.View = .{ .fit_inside = true, .elastic = true },
    /// The origin with no scroll region: the canvas point at the top-left corner of the window.
    free_x: f64 = 0,
    free_y: f64 = 0,
    /// The views that the scroll commands got last when the canvas has
    /// no scroll region: always 0 1 (`reportViews`).
    free_vx: scroll.View = .{},
    free_vy: scroll.View = .{},
    /// The size of the canvas at the last report of the views.
    reported_size: geom.Size = .{ .w = -1, .h = -1 },
    region: ?[4]f64 = null,
    /// The last good text of `-scrollregion`, for a bad value. Owned.
    region_text: []u8 = &.{},
    scan_x: i32 = 0,
    scan_y: i32 = 0,
    scan_ox: f64 = 0,
    scan_oy: f64 = 0,
    /// The count of window items.
    windows: u32 = 0,
    /// The quads of each image and bitmap at a scale, by name and version.
    pix_cache: std.ArrayListUnmanaged(PixCache) = .empty,
};

const PixCache = struct {
    key: u64,
    scale: f32,
    quads: []scene.Quad,
};

fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

pub fn isCanvas(w: *const Widget) bool {
    return w.class == &class;
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{ .bindings = bind.Table.init(w.app.gpa) };
    w.data = d;
}

fn freePix(gpa: std.mem.Allocator, d: *Data) void {
    for (d.pix_cache.items) |p| gpa.free(p.quads);
    d.pix_cache.clearRetainingCapacity();
}

fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = dataOf(w);
    for (d.list.items) |it| it.free(gpa);
    d.list.deinit(gpa);
    d.ids.deinit(gpa);
    d.bindings.deinit();
    gpa.free(d.region_text);
    freePix(gpa, d);
    d.pix_cache.deinit(gpa);
    gpa.destroy(d);
    w.data = null;
}

fn teardown(w: *Widget) void {
    dropAnims(w.app, w);
}

fn changed(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = false, .layout = d_layout(w), .paint = true });
}

fn d_layout(w: *Widget) bool {
    return dataOf(w).windows > 0;
}

// ---- Options of the widget ----

fn optInt(w: *const Widget, comptime name: []const u8) i32 {
    const v = options.get(w, name).value;
    return switch (v) {
        .pixels => |p| p,
        .int => |i| @intCast(std.math.clamp(i, -1 << 30, 1 << 30)),
        else => 0,
    };
}

fn canvasDisabled(w: *const Widget) bool {
    const v = options.get(w, "-state").value;
    return v == .word and v.word == 1;
}

fn parseRegion(text: []const u8, scaling: f64) ?[4]f64 {
    var it = std.mem.tokenizeAny(u8, text, " \t\n");
    var r: [4]f64 = undefined;
    var n: usize = 0;
    while (it.next()) |t| {
        if (n == 4) return null;
        r[n] = @round(items.parseDist(t, scaling) orelse return null);
        n += 1;
    }
    if (n != 4) return null;
    return r;
}

fn configured(w: *Widget, list: []const usize) ztcl.Error!void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    // Tk calls the scroll commands after each configure of the canvas.
    defer if (w.life != .dead) reportViews(w, true);
    for (list) |i| {
        if (w.life == .dead) return;
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-scrollregion")) {
            // The canvas point at the top-left corner before the change.
            const before = origin(w);
            const text = w.opts[i].text;
            if (text.len == 0) {
                d.region = null;
            } else if (parseRegion(text, w.app.scaling)) |r| {
                d.region = r;
            } else {
                // Put the last good value back.
                const msg = try std.fmt.allocPrint(w.app.it.alloc(), "bad scrollRegion \"{s}\"", .{text});
                const slot = &w.opts[i];
                if (slot.set) gpa.free(slot.text);
                slot.* = .{ .set = d.region_text.len > 0, .text = if (d.region_text.len > 0) try gpa.dupe(u8, d.region_text) else "", .value = .{ .text = "" } };
                if (slot.set) slot.value = .{ .text = slot.text };
                return w.app.it.fail("{s}", .{msg});
            }
            gpa.free(d.region_text);
            d.region_text = try gpa.dupe(u8, text);
            // The view keeps its origin and then stays inside the new
            // region, as in wish: a canvas with the region -250 -200 250
            // 200 and a window of 400 by 300 shows x -150 at its left.
            d.vx = .{ .fit_inside = true };
            d.vy = .{ .fit_inside = true };
            syncViews(w);
            if (d.region) |r| {
                const in: f64 = @floatFromInt(inset(w));
                d.vx.jump(before[0] - (r[0] - in));
                d.vy.jump(before[1] - (r[1] - in));
            }
        } else if (std.mem.eql(u8, name, "-state")) {
            w.state.disabled = canvasDisabled(w);
        }
    }
    // As in Tk, a new region or increment puts the left and the top edge
    // of the window on a multiple of the increment again.
    for (list) |i| {
        const name = w.class.specs[i].name;
        if (!std.mem.eql(u8, name, "-scrollregion") and !std.mem.eql(u8, name, "-xscrollincrement") and !std.mem.eql(u8, name, "-yscrollincrement")) continue;
        if (d.region == null) break;
        syncViews(w);
        for ([_]bool{ false, true }) |y| {
            const v = if (y) &d.vy else &d.vx;
            const p = v.clampPos(snap(w, y, v.pos));
            if (p != v.pos) v.jump(p);
        }
        break;
    }
}

// ---- Size and view ----

fn inset(w: *Widget) i32 {
    w.app.ensureStyle(w);
    const bd: i32 = @intFromFloat(@ceil(w.style.border_width[0]));
    return bd + @max(optInt(w, "-highlightthickness"), 0);
}

fn measure(w: *Widget) geom.Size {
    const i = inset(w);
    return .{ .w = @max(optInt(w, "-width"), 0) + 2 * i, .h = @max(optInt(w, "-height"), 0) + 2 * i };
}

/// The size of the window: the geometry after the first layout, else the requested size.
fn winSize(w: *Widget) [2]f64 {
    if (w.mapped or w.geom.w > 1) return .{ @floatFromInt(w.geom.w), @floatFromInt(w.geom.h) };
    const m = measure(w);
    return .{ @floatFromInt(m.w), @floatFromInt(m.h) };
}

/// Gives the views the sizes of the region and of the window.
fn syncViews(w: *Widget) void {
    const d = dataOf(w);
    const r = d.region orelse return;
    const s = winSize(w);
    const i: f64 = @floatFromInt(inset(w));
    d.vx.setSize(r[2] - r[0], s[0] - 2 * i);
    d.vy.setSize(r[3] - r[1], s[1] - 2 * i);
}

/// The canvas point at the top-left corner of the window: the target of the view.
fn origin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = d.region orelse return .{ d.free_x, d.free_y };
    syncViews(w);
    const i: f64 = @floatFromInt(inset(w));
    return .{ r[0] - i + d.vx.pos, r[1] - i + d.vy.pos };
}

/// The origin that the paint shows, during a smooth scroll.
fn shownOrigin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = d.region orelse return .{ d.free_x, d.free_y };
    const i: f64 = @floatFromInt(inset(w));
    return .{ r[0] - i + d.vx.shown(w), r[1] - i + d.vy.shown(w) };
}

// ---- Items ----

/// A built-in bitmap, or the bitmap of an `@file` name that an item read.
fn findBitmap(app: *const App, name: []const u8) ?*const bitmaps.Bitmap {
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
        return .{ .ctx = c, .image = image, .bitmap = bitmap, .window = window, .tk9 = tk9(c.w.app.it) };
    }
};

/// Parses each option of an item again from its texts and the defaults.
fn reparse(w: *Widget, item: *ItemT) void {
    var nc: NameCheck = .{ .w = w };
    var buf: [256]u8 = undefined;
    var a: items.Attr = .{};
    const opts = items.optsOf(item.type);
    for (opts, item.vals) |o, v| {
        const text = v orelse items.defaultOf(item.type, o, nc.names().tk9);
        // A name that went away (a deleted image) keeps its text, and the item draws no quad.
        _ = items.parse(&a, o.field, text, w.app.scaling, nc.names(), &buf);
    }
    item.attr = a;
    item.fill_theme = false;
    item.outline_theme = false;
    const t9 = nc.names().tk9;
    for (opts, item.vals) |o, v| if (v == null and isItemColor(items.defaultOf(item.type, o, t9))) {
        if (o.field == .fill or o.field == .foreground) item.fill_theme = true;
        if (o.field == .outline) item.outline_theme = true;
    };
    item.box_ok = false;
    item.text_cache.free(w.app.gpa);
}

/// Sets the options of an item from name and value pairs. On an error no option changes.
fn configureItem(w: *Widget, it: *ztcl.Interp, item: *ItemT, pairs: []const Value) ztcl.Error!void {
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
    if (item.type == .arc) try applyArcHeight(w, it, item);
    reparse(w, item);
    if (item.type == .text) item.insert = @min(item.insert, charLen(item.attr.text));
}

/// The `-height` of an arc (Tk 9): a value that is not 0 turns the
/// coordinates, as the two ends of a chord, into the box of the circle,
/// and sets `-start` and `-extent`. The option then reads 0 again.
fn applyArcHeight(w: *Widget, it: *ztcl.Interp, item: *ItemT) ztcl.Error!void {
    const gpa = w.app.gpa;
    const opts = items.optsOf(.arc);
    const hi = optIndex(opts, .arc_height) orelse return;
    const text = item.vals[hi] orelse return;
    var a: items.Attr = .{};
    var buf: [64]u8 = undefined;
    var nc: NameCheck = .{ .w = w };
    _ = items.parse(&a, .arc_height, text, w.app.scaling, nc.names(), &buf);
    gpa.free(text);
    item.vals[hi] = null;
    const c = item.coords.items;
    if (c.len < 4) return;
    const r = items.arcFromHeight(.{ c[0], c[1], c[2], c[3] }, a.arc_height) orelse return;
    @memcpy(c[0..4], &r.box);
    inline for (.{ .{ items.Field.start, r.start }, .{ items.Field.extent, r.extent } }) |fv| {
        const i = optIndex(opts, fv[0]).?;
        const s = try options.formatDouble(gpa, fv[1]);
        if (item.vals[i]) |old| gpa.free(old);
        item.vals[i] = @constCast(s);
    }
    _ = it;
}

fn optIndex(opts: []const items.Opt, f: items.Field) ?usize {
    for (opts, 0..) |o, i| if (o.field == f) return i;
    return null;
}

fn findOpt(it: *ztcl.Interp, opts: []const items.Opt, name: []const u8) ztcl.Error!usize {
    var found: ?usize = null;
    var hits: usize = 0;
    if (name.len > 1 and name[0] == '-') for (opts, 0..) |o, i| {
        if (std.mem.eql(u8, o.name, name)) return i;
        if (std.mem.startsWith(u8, o.name, name)) {
            found = i;
            hits += 1;
        }
    };
    if (hits == 1) return found.?;
    return it.fail("unknown option \"{s}\"", .{name});
}

fn itemOptText(item: *const ItemT, it: *ztcl.Interp, i: usize) ztcl.Error![]const u8 {
    const o = items.optsOf(item.type)[i];
    if (o.field == .tags) return try listText(it, item);
    // As in Tk 9, `-height` of an arc always reads 0.
    if (o.field == .arc_height) return "0.0";
    return item.vals[i] orelse items.defaultOf(item.type, o, tk9(it));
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

fn charLen(s: []const u8) usize {
    var n: usize = 0;
    for (s) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    return n;
}

fn byteOf(s: []const u8, chars: usize) usize {
    var n: usize = 0;
    for (s, 0..) |c, i| {
        if (c & 0xC0 != 0x80) {
            if (n == chars) return i;
            n += 1;
        }
    }
    return s.len;
}

/// Puts the corners of a rectangle, an oval, or an arc in order, as Tk
/// does: the first corner is the top left one.
fn orderCorners(t: items.Type, c: []f64) void {
    switch (t) {
        .rectangle, .oval, .arc => if (c.len == 4) {
            if (c[0] > c[2]) std.mem.swap(f64, &c[0], &c[2]);
            if (c[1] > c[3]) std.mem.swap(f64, &c[1], &c[3]);
        },
        else => {},
    }
}

fn expectCoords(it: *ztcl.Interp, t: items.Type, n: usize) ztcl.Error!void {
    switch (t) {
        .rectangle, .oval, .arc => if (n != 4) return it.fail("wrong # coordinates: expected {s}4, got {d}", .{ if (n == 0) "" else "0 or ", n }),
        .line => {
            if (n % 2 == 1) return it.fail("wrong # coordinates: expected an even number, got {d}", .{n});
            if (n < 4) return it.fail("wrong # coordinates: expected at least 4, got {d}", .{n});
        },
        .polygon => {
            if (n % 2 == 1) return it.fail("wrong # coordinates: expected an even number, got {d}", .{n});
            // Tk takes a polygon of one or two points.
            if (n < 2) return it.fail("wrong # coordinates: expected at least 2, got {d}", .{n});
        },
        else => if (n != 2) return it.fail("wrong # coordinates: expected 2, got {d}", .{n}),
    }
}

/// Reads coordinates: separate words, or one list.
fn readCoords(w: *Widget, it: *ztcl.Interp, args: []const Value, out: *std.ArrayListUnmanaged(f64)) ztcl.Error!void {
    var vals = args;
    if (args.len == 1) vals = try it.list(args[0]);
    for (vals) |v| {
        const t = try it.str(v);
        const f = items.parseDist(t, w.app.scaling) orelse return distFail(it, t);
        try out.append(it.alloc(), f);
    }
}

fn createItem(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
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
    if (argv.len == 3) return it.fail("wrong # args: should be \"{s} create {s} coords ?arg ...?\"", .{ w.path, items.type_names[@backingInt(t)] });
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
    orderCorners(t, cs.items);
    const item = try gpa.create(ItemT);
    const nopts = items.optsOf(t).len;
    item.* = .{ .id = id, .type = t, .vals = try gpa.alloc(?[]u8, nopts) };
    @memset(item.vals, null);
    try item.coords.appendSlice(gpa, cs.items);
    reparse(w, item);
    configureItem(w, it, item, argv[end..]) catch |e| {
        item.free(gpa);
        return e;
    };
    try d.list.append(gpa, item);
    try d.ids.put(gpa, item.id, item);
    if (item.type == .window) d.windows += 1;
    changed(w);
    return .{ .int = item.id };
}

fn deleteItem(w: *Widget, item: *ItemT) void {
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
    _ = d.ids.remove(item.id);
    for (d.list.items, 0..) |x, i| if (x == item) {
        _ = d.list.orderedRemove(i);
        break;
    };
    item.free(gpa);
}

// ---- Search ----

const Search = struct {
    q: tags_mod.Query,
    d: *Data,

    fn has(s: *const Search, item: *const ItemT, t: []const u8) bool {
        if (std.mem.eql(u8, t, "current")) return s.d.current == item;
        if (std.mem.eql(u8, t, "all")) return true;
        return item.hasTag(t);
    }

    fn matches(s: *const Search, item: *const ItemT) bool {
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

fn search(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!Search {
    const text = try it.str(v);
    const q = tags_mod.parse(it.alloc(), text) catch |e| return it.fail("{s}", .{tags_mod.message(e)});
    return .{ .q = q, .d = dataOf(w) };
}

/// The items that match, bottom first.
fn matching(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]*ItemT {
    const s = try search(w, it, v);
    const d = dataOf(w);
    if (s.q == .id) {
        const one = d.ids.get(s.q.id) orelse return &.{};
        const out = try it.alloc().alloc(*ItemT, 1);
        out[0] = one;
        return out;
    }
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (d.list.items) |item| if (s.matches(item)) try out.append(it.alloc(), item);
    return out.items;
}

/// The first item that matches, bottom first.
fn first(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!?*ItemT {
    const m = try matching(w, it, v);
    return if (m.len > 0) m[0] else null;
}

fn idsValue(it: *ztcl.Interp, list: []const *ItemT) ztcl.Error!Value {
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
    if (item.attr.state != .inherit) return item.attr.state;
    return if (canvasDisabled(w)) .disabled else .normal;
}

/// The items for a search command: `above`, `all`, `below`, `closest`, `enclosed`, `overlapping`, `withtag`.
fn findItems(w: *Widget, it: *ztcl.Interp, argv: []const Value, cmd: []const u8) ztcl.Error![]*ItemT {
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
                    // Tk finds a polygon of one point in no area.
                    if (item.type == .polygon and item.coords.items.len < 4) continue;
                    // Tk tests the shape, so a line of width 1 from 1,2 is inside 0 0 9 9.
                    const sb = shapeBounds(w, item) orelse fb;
                    if (sb[0] >= r[0] and sb[1] >= r[1] and sb[2] <= r[2] and sb[3] <= r[3]) try out.append(a, item);
                } else if (overlaps(w, item, r)) try out.append(a, item);
            }
        },
        else => unreachable,
    }
    return out.items;
}

fn dist(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const t = try it.str(v);
    return items.parseDist(t, w.app.scaling) orelse distFail(it, t);
}

/// True in an interp of Tcl 9.1: the canvas gives the values and the
/// messages of Tk 9.1 there, and those of Tk 8.6.16 in Tcl 8.6.
pub fn tk9(it: *const ztcl.Interp) bool {
    return it.tcl == .v9_1;
}

/// The error of a bad screen distance, in the form of the Tk release.
pub fn distFail(it: *ztcl.Interp, text: []const u8) ztcl.Error {
    var buf: [256]u8 = undefined;
    return it.fail("{s}", .{items.distMsg(tk9(it), &buf, text)});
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

/// The outline of a line, a polygon, an arc, or an oval as points of
/// the canvas, with the half width of its stroke, and whether it is
/// closed and filled. Null for the other types.
const Outline = struct {
    pts: []const [2]f64,
    half: f64,
    closed: bool,
    filled: bool,
};

fn outlineOf(w: *Widget, item: *ItemT, gpa: std.mem.Allocator) !?Outline {
    const c = item.coords.items;
    const a = &item.attr;
    const wd = shownWidth(w, item);
    var pts: std.ArrayListUnmanaged([2]f64) = .empty;
    switch (item.type) {
        .line, .polygon => {
            var i: usize = 0;
            while (i + 1 < c.len) : (i += 2) try pts.append(gpa, .{ c[i], c[i + 1] });
            if (item.type == .line) return .{ .pts = pts.items, .half = @max(wd, 1) / 2, .closed = false, .filled = false };
            return .{ .pts = pts.items, .half = if (a.outline != null) wd / 2 else 0, .closed = true, .filled = a.fill != null };
        },
        .arc, .oval => {
            if (c.len < 4) return null;
            const k = items.corners(c);
            var tmp: std.ArrayListUnmanaged(path.Pt) = .empty;
            const pie = item.type == .arc and a.arc_style == .pieslice;
            if (item.type == .oval) try items.arcPoints(gpa, &tmp, k, 0, 360, 1, 1, 0, 0) else try items.arcPoints(gpa, &tmp, k, a.start, a.extent, 1, 1, 0, 0);
            for (tmp.items) |q| try pts.append(gpa, .{ q.x, q.y });
            if (pie) try pts.append(gpa, .{ (k[0] + k[2]) / 2, (k[1] + k[3]) / 2 });
            const closed = item.type == .oval or a.arc_style != .arc;
            return .{ .pts = pts.items, .half = if (a.outline != null) wd / 2 else 0, .closed = closed, .filled = closed and a.fill != null };
        },
        else => return null,
    }
}

/// The bounds of the shape of an item in canvas units, for `enclosed`:
/// the points with the half width of the stroke, and the arrowheads of
/// a line. Null for an item with no shape.
fn shapeBounds(w: *Widget, item: *ItemT) ?[4]f64 {
    const c = item.coords.items;
    const a = &item.attr;
    if (item.type == .rectangle) {
        if (c.len < 4) return null;
        const k = items.corners(c);
        const h = if (a.outline != null) shownWidth(w, item) / 2 else 0;
        return .{ k[0] - h, k[1] - h, k[2] + h, k[3] + h };
    }
    var buf: [65536]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const o = (outlineOf(w, item, fba.allocator()) catch return null) orelse return null;
    if (o.pts.len == 0) return null;
    // An arrowhead ends the stroke at its neck.
    const pts: [][2]f64 = @constCast(o.pts);
    var heads: [2]?items.ArrowPoly = .{ null, null };
    if (item.type == .line and a.arrow != .none and c.len >= 4) {
        const n = c.len;
        if (a.arrow == .first or a.arrow == .both) heads[0] = items.arrowPoly(c[0], c[1], c[2], c[3], a.arrow_shape, shownWidth(w, item));
        if (a.arrow == .last or a.arrow == .both) heads[1] = items.arrowPoly(c[n - 2], c[n - 1], c[n - 4], c[n - 3], a.arrow_shape, shownWidth(w, item));
        if (heads[0]) |h| pts[0] = .{ h.neck.x, h.neck.y };
        if (heads[1]) |h| pts[pts.len - 1] = .{ h.neck.x, h.neck.y };
    }
    var b: [4]f64 = .{ o.pts[0][0], o.pts[0][1], o.pts[0][0], o.pts[0][1] };
    for (o.pts) |q| b = .{ @min(b[0], q[0]), @min(b[1], q[1]), @max(b[2], q[0]), @max(b[3], q[1]) };
    b = .{ b[0] - o.half, b[1] - o.half, b[2] + o.half, b[3] + o.half };
    for (heads) |hd| if (hd) |h| for (h.poly) |q| {
        b = .{ @min(b[0], q.x), @min(b[1], q.y), @max(b[2], q.x), @max(b[3], q.y) };
    };
    return b;
}

/// The distance from the segment (x0, y0)-(x1, y1) to the box r: 0 when
/// they meet.
fn segBoxDist(x0: f64, y0: f64, x1: f64, y1: f64, r: [4]f64) f64 {
    // Clip the segment to the box (Liang and Barsky): a part inside is a meet.
    var t0: f64 = 0;
    var t1: f64 = 1;
    const dx = x1 - x0;
    const dy = y1 - y0;
    const ps = [4]f64{ -dx, dx, -dy, dy };
    const qs = [4]f64{ x0 - r[0], r[2] - x0, y0 - r[1], r[3] - y0 };
    var meet = true;
    for (ps, qs) |pp, qq| {
        if (pp == 0) {
            if (qq < 0) meet = false;
            continue;
        }
        const t = qq / pp;
        if (pp < 0) t0 = @max(t0, t) else t1 = @min(t1, t);
    }
    if (meet and t0 <= t1) return 0;
    var best = @min(items.boxDist(r, x0, y0), items.boxDist(r, x1, y1));
    for ([_][2]f64{ .{ r[0], r[1] }, .{ r[2], r[1] }, .{ r[2], r[3] }, .{ r[0], r[3] } }) |q| best = @min(best, items.segDist(q[0], q[1], x0, y0, x1, y1));
    return best;
}

fn overlaps(w: *Widget, item: *ItemT, r: [4]f64) bool {
    const b = itemBox(w, item) orelse return false;
    if (@as(f64, @floatFromInt(b[2])) < r[0] or @as(f64, @floatFromInt(b[0])) > r[2] or @as(f64, @floatFromInt(b[3])) < r[1] or @as(f64, @floatFromInt(b[1])) > r[3]) return false;
    const a = &item.attr;
    switch (item.type) {
        .rectangle => {
            const c = item.coords.items;
            if (c.len < 4) return false;
            const k = items.corners(c);
            const h = if (a.outline != null) shownWidth(w, item) / 2 else 0;
            if (r[2] < k[0] - h or r[0] > k[2] + h or r[3] < k[1] - h or r[1] > k[3] + h) return false;
            // An empty rectangle: an area inside the hole meets nothing.
            if (a.fill == null and r[0] > k[0] + h and r[2] < k[2] - h and r[1] > k[1] + h and r[3] < k[3] - h) return false;
            return true;
        },
        .line, .polygon, .arc, .oval => {
            var buf: [65536]u8 = undefined;
            var fba = std.heap.FixedBufferAllocator.init(&buf);
            const o = (outlineOf(w, item, fba.allocator()) catch return true) orelse return true;
            const n = o.pts.len;
            if (n == 0 or (item.type == .polygon and n < 2)) return false;
            if (n == 1) return segBoxDist(o.pts[0][0], o.pts[0][1], o.pts[0][0], o.pts[0][1], r) <= o.half;
            var i: usize = 0;
            while (i < n) : (i += 1) {
                if (i + 1 == n and !o.closed) break;
                const p0 = o.pts[i];
                const p1 = o.pts[(i + 1) % n];
                if (segBoxDist(p0[0], p0[1], p1[0], p1[1], r) <= o.half) return true;
            }
            if (o.filled and items.inPolygon(o.pts, r[0], r[1])) return true;
            if (item.type == .line and a.arrow != .none) {
                const c = item.coords.items;
                const m = c.len;
                var heads: [2]?items.ArrowPoly = .{ null, null };
                if (a.arrow == .first or a.arrow == .both) heads[0] = items.arrowPoly(c[0], c[1], c[2], c[3], a.arrow_shape, shownWidth(w, item));
                if (a.arrow == .last or a.arrow == .both) heads[1] = items.arrowPoly(c[m - 2], c[m - 1], c[m - 4], c[m - 3], a.arrow_shape, shownWidth(w, item));
                for (heads) |hd| if (hd) |h| {
                    var poly: [6][2]f64 = undefined;
                    for (h.poly, 0..) |q, k| poly[k] = .{ q.x, q.y };
                    for (0..6) |k| if (segBoxDist(poly[k][0], poly[k][1], poly[(k + 1) % 6][0], poly[(k + 1) % 6][1], r) == 0) return true;
                    if (items.inPolygon(&poly, r[0], r[1])) return true;
                };
            }
            return false;
        },
        else => return true,
    }
}

/// The width of the outline that an item shows now.
fn shownWidth(w: *const Widget, item: *const ItemT) f64 {
    const a = &item.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_width > 0) return a.disabled_width;
    if (st == .normal and dataOf(w).current == item and a.active_width > 0) return a.active_width;
    return a.width;
}

/// The distance from a point to an item, 0 inside.
fn itemDist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    const c = item.coords.items;
    const a = &item.attr;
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
        .text => {
            // As Tk: the distance to the box of the text of each line,
            // after the justification, in the frame of the turned text.
            _ = itemBox(w, item) orelse return std.math.inf(f64);
            const q = textFrame(item, x, y);
            const tc = textLayout(w, item, 1) catch return items.boxDist(item.extent, q[0], q[1]);
            const e = item.extent;
            const lh: f64 = @floatFromInt(@max(tc.line_h, 1));
            var best: f64 = std.math.inf(f64);
            for (0..tc.lines.len) |li| {
                const lw = @as(f64, @floatFromInt(tc.runs[li].width)) / tc.scale;
                const x0 = e[0] + lineShift(item, tc, li);
                const y0 = e[1] + lh * @as(f64, @floatFromInt(li));
                best = @min(best, items.boxDist(.{ x0, y0, x0 + @max(lw, 1), y0 + lh }, q[0], q[1]));
            }
            if (tc.lines.len == 0) best = items.boxDist(item.extent, q[0], q[1]);
            return best;
        },
        else => {
            const b = itemBox(w, item) orelse return std.math.inf(f64);
            return items.boxDist(.{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) }, x, y);
        },
    }
}

// ---- The extent of text, images, bitmaps, and windows ----

fn itemFont(w: *Widget, item: *const ItemT) font_mod.FontDesc {
    w.app.ensureStyle(w);
    return @import("../fontcmd.zig").parse(w.app, item.attr.font, w.style.font) orelse w.style.font;
}

/// Shapes the lines of a text item for a scale, when the cache has another scale.
fn textLayout(w: *Widget, item: *ItemT, scale: f32) !*TextCache {
    const c = &item.text_cache;
    if (c.scale == scale and c.runs.len > 0) return c;
    const gpa = w.app.gpa;
    c.free(gpa);
    const desc = itemFont(w, item);
    const text = item.attr.text;
    var lines: std.ArrayListUnmanaged([]const u8) = .empty;
    defer lines.deinit(gpa);
    if (item.attr.text_width > 0) {
        var arena = std.heap.ArenaAllocator.init(gpa);
        defer arena.deinit();
        const wrapped = try paint.wrapLines(w.app, arena.allocator(), text, desc, @intFromFloat(item.attr.text_width));
        // The lines of `wrapLines` are slices of the text.
        for (wrapped) |l| try lines.append(gpa, l);
    } else {
        var it = std.mem.splitScalar(u8, text, '\n');
        while (it.next()) |l| try lines.append(gpa, l);
    }
    const font = try w.app.fonts.get(desc, scale);
    const m = font_mod.Fonts.metrics(font);
    const mfont = try w.app.fonts.get(desc, 1);
    const mm = font_mod.Fonts.metrics(mfont);
    c.runs = try gpa.alloc(shape.Run, lines.items.len);
    var n: usize = 0;
    errdefer {
        for (c.runs[0..n]) |*r| r.deinit(gpa);
        gpa.free(c.runs);
        c.runs = &.{};
    }
    c.starts = try gpa.alloc(usize, lines.items.len);
    var width: f64 = 0;
    for (lines.items, 0..) |l, i| {
        c.runs[i] = try shape.shape(gpa, font, l);
        n += 1;
        c.starts[i] = @intFromPtr(l.ptr) - @intFromPtr(text.ptr);
        width = @max(width, @as(f64, @floatFromInt(c.runs[i].width)) / scale);
    }
    c.lines = try lines.toOwnedSlice(gpa);
    c.width = width;
    c.ascent = mm.ascent;
    c.line_h = mm.line_height;
    _ = m;
    c.scale = scale;
    return c;
}

fn pixSize(w: *Widget, item: *const ItemT) [2]f64 {
    const a = &item.attr;
    switch (item.type) {
        .image => {
            const p = w.app.images.find(imageName(w, item)) orelse return .{ 0, 0 };
            return .{ @floatFromInt(p.logicalWidth()), @floatFromInt(p.logicalHeight()) };
        },
        .bitmap => {
            const bm = findBitmap(w.app, bitmapName(w, item)) orelse return .{ 0, 0 };
            return .{ @floatFromInt(bm.w), @floatFromInt(bm.h) };
        },
        .window => {
            const c = item.win orelse return .{ 0, 0 };
            // A window that has no size yet gets its requested size, as
            // in Tk, where the window asks for it at once.
            if (c.dirty.measure and (a.win_width <= 0 or a.win_height <= 0)) {
                w.app.ensureStyle(c);
                @import("../layout.zig").measureNow(c);
            }
            return .{ if (a.win_width > 0) a.win_width else @floatFromInt(c.req.w), if (a.win_height > 0) a.win_height else @floatFromInt(c.req.h) };
        },
        else => return .{ 0, 0 },
    }
}

fn imageName(w: *const Widget, item: *const ItemT) []const u8 {
    const a = &item.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_image.len > 0) return a.disabled_image;
    if (st == .normal and dataOf(w).current == item and a.active_image.len > 0) return a.active_image;
    return a.image;
}

fn bitmapName(w: *const Widget, item: *const ItemT) []const u8 {
    const a = &item.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_bitmap.len > 0) return a.disabled_bitmap;
    if (st == .normal and dataOf(w).current == item and a.active_bitmap.len > 0) return a.active_bitmap;
    return a.bitmap;
}

/// The bounding box of an item, from the cache.
pub fn itemBox(w: *Widget, item: *ItemT) ?items.Box {
    if (item.box_ok) return item.box;
    var extra: [4]f64 = .{ 0, 0, 0, 0 };
    const c = item.coords.items;
    switch (item.type) {
        .text => if (c.len >= 2) {
            const tc = textLayout(w, item, 1) catch null;
            if (tc) |t| {
                const h: f64 = @floatFromInt(t.line_h * @as(i32, @intCast(t.lines.len)));
                const wd = @max(t.width, 1);
                const o = items.anchorOrigin(item.attr.anchor, c[0], c[1], wd, h);
                extra = .{ o[0], o[1], o[0] + wd, o[1] + h };
            }
        },
        .image, .bitmap, .window => if (c.len >= 2) {
            const s = pixSize(w, item);
            const o = items.anchorPixel(item.attr.anchor, c[0], c[1], s[0], s[1]);
            extra = .{ o[0], o[1], o[0] + s[0], o[1] + s[1] };
        },
        else => {},
    }
    item.extent = extra;
    // A text at an angle: the box holds the four turned corners.
    const outer = if (item.type == .text and item.attr.angle != 0 and c.len >= 2) turnedBounds(extra, c[0], c[1], item.attr.angle) else extra;
    item.box = items.bbox(item.type, &item.attr, c, shownWidth(w, item), outer);
    // The extent of an image or a window can change with no change of the item.
    item.box_ok = item.type != .image and item.type != .window;
    return item.box;
}

/// Turns the point (x, y) by `deg` degrees anticlockwise on the screen
/// around (px, py), as Tk turns a text item around its anchor. A negative
/// `deg` turns it back.
fn turn(x: f64, y: f64, px: f64, py: f64, deg: f64) [2]f64 {
    const r = std.math.degreesToRadians(deg);
    const cs = @cos(r);
    const sn = @sin(r);
    const dx = x - px;
    const dy = y - py;
    return .{ px + dx * cs + dy * sn, py - dx * sn + dy * cs };
}

/// The bounds of the box `e` (x1, y1, x2, y2) turned around (px, py).
fn turnedBounds(e: [4]f64, px: f64, py: f64, deg: f64) [4]f64 {
    var out: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
    for ([_][2]f64{ .{ e[0], e[1] }, .{ e[2], e[1] }, .{ e[2], e[3] }, .{ e[0], e[3] } }) |k| {
        const q = turn(k[0], k[1], px, py, deg);
        out = .{ @min(out[0], q[0]), @min(out[1], q[1]), @max(out[2], q[0]), @max(out[3], q[1]) };
    }
    return out;
}

/// A point of the canvas in the frame of a text item at an angle: the
/// point turned back around the anchor.
fn textFrame(item: *const ItemT, x: f64, y: f64) [2]f64 {
    const c = item.coords.items;
    if (item.attr.angle == 0 or c.len < 2) return .{ x, y };
    return turn(x, y, c[0], c[1], -item.attr.angle);
}

/// A turn of `rotate`: the manual page of Tk 9 gives the angle in degrees,
/// anticlockwise on the screen, where y grows down.
const Spin = struct {
    cos: f64,
    sin: f64,

    fn degrees(deg: f64) Spin {
        const rad = std.math.degreesToRadians(deg);
        return .{ .cos = @cos(rad), .sin = @sin(rad) };
    }

    /// The point `p` turned around `center`.
    fn point(s: Spin, p: [2]f64, center: [2]f64) [2]f64 {
        const rel: [2]f64 = .{ p[0] - center[0], p[1] - center[1] };
        // Anticlockwise on a screen whose y axis points down: the sign of
        // the sine flips from the textbook turn.
        return .{ center[0] + s.cos * rel[0] + s.sin * rel[1], center[1] - s.sin * rel[0] + s.cos * rel[1] };
    }

    /// Turns the coordinates of one item. A rectangle, an oval, or an arc
    /// keeps its shape and moves with its middle point, as wish 9.1 does
    /// (the canvas-22 tests of Tk). Each other item turns each point.
    fn item(s: Spin, it: *ItemT, center: [2]f64) void {
        const c = it.coords.items;
        if ((it.type == .rectangle or it.type == .oval or it.type == .arc) and c.len >= 4) {
            const mid: [2]f64 = .{ (c[0] + c[2]) / 2, (c[1] + c[3]) / 2 };
            const to = s.point(mid, center);
            const shift: [2]f64 = .{ to[0] - mid[0], to[1] - mid[1] };
            for (c, 0..) |*v, k| v.* += shift[k & 1];
            return;
        }
        var k: usize = 0;
        while (k + 1 < c.len) : (k += 2) {
            const to = s.point(.{ c[k], c[k + 1] }, center);
            c[k] = to[0];
            c[k + 1] = to[1];
        }
    }
};

fn touch(w: *Widget, item: *ItemT) void {
    item.box_ok = false;
    changed(w);
}

// ---- The subcommands ----

const unsupported = [_][]const u8{};

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = dataOf(w);
    const a = it.alloc();
    const gpa = w.app.gpa;
    const args = argv[2..];
    for (unsupported) |u| if (std.mem.eql(u8, sub, u)) return it.fail("{s} is not supported in this stage", .{u});
    if (std.mem.eql(u8, sub, "create")) return try createItem(w, it, argv);
    if (std.mem.eql(u8, sub, "postscript")) return try @import("postscript.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "xview") or std.mem.eql(u8, sub, "yview")) return try view(w, it, argv, sub[0] == 'y');
    if (std.mem.eql(u8, sub, "coords")) {
        if (args.len < 1) return it.fail("wrong # args: should be \"{s} coords tagOrId ?x y x y ...?\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        if (args.len == 1) {
            const vals = try a.alloc(Value, item.coords.items.len);
            for (item.coords.items, vals) |c, *s| s.* = .{ .str = try options.formatDouble(a, c) };
            return try ztcl.value.wrapList(a, vals);
        }
        var cs: std.ArrayListUnmanaged(f64) = .empty;
        try readCoords(w, it, args[1..], &cs);
        try expectCoords(it, item.type, cs.items.len);
        orderCorners(item.type, cs.items);
        item.coords.clearRetainingCapacity();
        try item.coords.appendSlice(gpa, cs.items);
        touch(w, item);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "itemconfigure")) {
        if (args.len < 1) return it.fail("wrong # args: should be \"{s} itemconfigure tagOrId ?-option value ...?\"", .{w.path});
        const list = try matching(w, it, args[0]);
        if (args.len <= 2) {
            if (list.len == 0) return Value.empty;
            const item = list[0];
            const opts = items.optsOf(item.type);
            if (args.len == 2) {
                const i = try findOpt(it, opts, try it.str(args[1]));
                return try optEntry(it, item, i);
            }
            const vals = try a.alloc(Value, opts.len);
            for (vals, 0..) |*s, i| s.* = try optEntry(it, item, i);
            return try ztcl.value.wrapList(a, vals);
        }
        for (list) |item| {
            try configureItem(w, it, item, args[1..]);
            touch(w, item);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "itemcget")) {
        if (args.len != 2) return it.fail("wrong # args: should be \"{s} itemcget tagOrId option\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        const i = try findOpt(it, items.optsOf(item.type), try it.str(args[1]));
        return .{ .str = try a.dupe(u8, try itemOptText(item, it, i)) };
    }
    if (std.mem.eql(u8, sub, "delete")) {
        for (args) |v| {
            const list = try matching(w, it, v);
            for (list) |item| if (!item.deleted) {
                item.deleted = true;
                deleteItem(w, item);
            };
        }
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "move") or std.mem.eql(u8, sub, "moveto")) {
        const to = sub.len == 6;
        if (args.len != 3) return it.fail("wrong # args: should be \"{s} {s} tagOrId {s}\"", .{ w.path, sub, if (to) "x y" else "xAmount yAmount" });
        const list = try matching(w, it, args[0]);
        var dx: f64 = 0;
        var dy: f64 = 0;
        if (to) {
            if (list.len == 0) return Value.empty;
            const tx = try it.str(args[1]);
            const ty = try it.str(args[2]);
            // An empty value keeps the axis. The first coordinates of the first item go to the point.
            const c = list[0].coords.items;
            if (c.len < 2) return Value.empty;
            dx = if (tx.len == 0) 0 else (try dist(w, it, args[1])) - c[0];
            dy = if (ty.len == 0) 0 else (try dist(w, it, args[2])) - c[1];
            // Tk moves by the bounding box corner of the whole set for `moveto`.
            var bx: ?f64 = null;
            var by: ?f64 = null;
            for (list) |item| if (itemBox(w, item)) |b| {
                bx = @min(bx orelse @as(f64, @floatFromInt(b[0])), @as(f64, @floatFromInt(b[0])));
                by = @min(by orelse @as(f64, @floatFromInt(b[1])), @as(f64, @floatFromInt(b[1])));
            };
            if (tx.len > 0 and bx != null) dx = (try dist(w, it, args[1])) - bx.?;
            if (ty.len > 0 and by != null) dy = (try dist(w, it, args[2])) - by.?;
        } else {
            dx = try dist(w, it, args[1]);
            dy = try dist(w, it, args[2]);
        }
        for (list) |item| {
            moveItem(item, dx, dy);
            touch(w, item);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "scale")) {
        if (args.len != 5) return it.fail("wrong # args: should be \"{s} scale tagOrId xOrigin yOrigin xScale yScale\"", .{w.path});
        const ox = try dist(w, it, args[1]);
        const oy = try dist(w, it, args[2]);
        const sx = try dbl(it, args[3]);
        const sy = try dbl(it, args[4]);
        if (sx == 0 or sy == 0) return it.fail("scale factor cannot be zero", .{});
        for (try matching(w, it, args[0])) |item| {
            const c = item.coords.items;
            var i: usize = 0;
            // A text, image, bitmap, or window item moves its point only.
            while (i + 1 < c.len) : (i += 2) {
                c[i] = ox + (c[i] - ox) * sx;
                c[i + 1] = oy + (c[i + 1] - oy) * sy;
            }
            touch(w, item);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rotate")) {
        if (args.len != 4) return it.fail("wrong # args: should be \"{s} rotate tagOrId x y angle\"", .{w.path});
        const center: [2]f64 = .{ try dist(w, it, args[1]), try dist(w, it, args[2]) };
        const spin = Spin.degrees(try dbl(it, args[3]));
        for (try matching(w, it, args[0])) |item| {
            spin.item(item, center);
            touch(w, item);
        }
        return Value.empty;
    }

    if (std.mem.eql(u8, sub, "image")) return try toPhoto(w, it, args);
    if (std.mem.eql(u8, sub, "addtag")) {
        if (args.len < 2) return it.fail("wrong # args: should be \"{s} addtag tag searchCommand ?arg ...?\"", .{w.path});
        const tag = try it.str(args[0]);
        const list = try findItems(w, it, args[1..], "addtag");
        for (list) |item| if (!item.hasTag(tag)) try item.tags.append(gpa, try gpa.dupe(u8, tag));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "dtag")) {
        if (args.len < 1 or args.len > 2) return it.fail("wrong # args: should be \"{s} dtag tagOrId ?tagToDelete?\"", .{w.path});
        const tag = try it.str(args[if (args.len == 2) 1 else 0]);
        for (try matching(w, it, args[0])) |item| {
            var i: usize = 0;
            while (i < item.tags.items.len) {
                if (std.mem.eql(u8, item.tags.items[i], tag)) {
                    gpa.free(item.tags.orderedRemove(i));
                } else i += 1;
            }
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "gettags")) {
        if (args.len != 1) return it.fail("wrong # args: should be \"{s} gettags tagOrId\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        var out: std.ArrayList(u8) = .empty;
        for (item.tags.items, 0..) |t, k| {
            if (k > 0) try out.append(a, ' ');
            try ztcl.value.appendElement(a, &out, t, k == 0);
        }
        if (d.current == item) {
            if (item.tags.items.len > 0) try out.append(a, ' ');
            try out.appendSlice(a, "current");
        }
        return .{ .str = out.items };
    }
    if (std.mem.eql(u8, sub, "find")) return try idsValue(it, try findItems(w, it, args, "find"));
    if (std.mem.eql(u8, sub, "type")) {
        if (args.len != 1) return it.fail("wrong # args: should be \"{s} type tag\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        return .{ .str = items.type_names[@backingInt(item.type)] };
    }
    if (std.mem.eql(u8, sub, "bbox")) {
        if (args.len < 1) return it.fail("wrong # args: should be \"{s} bbox tagOrId ?tagOrId ...?\"", .{w.path});
        var r: ?items.Box = null;
        for (args) |v| for (try matching(w, it, v)) |item| {
            if (effState(w, item) == .hidden) continue;
            const b = itemBox(w, item) orelse continue;
            r = if (r) |o| .{ @min(o[0], b[0]), @min(o[1], b[1]), @max(o[2], b[2]), @max(o[3], b[3]) } else b;
        };
        const b = r orelse return Value.empty;
        return try ztcl.value.newList(a, &.{ .{ .int = b[0] }, .{ .int = b[1] }, .{ .int = b[2] }, .{ .int = b[3] } });
    }
    if (std.mem.eql(u8, sub, "raise") or std.mem.eql(u8, sub, "lower")) {
        const up = sub[0] == 'r';
        if (args.len < 1 or args.len > 2) return it.fail("wrong # args: should be \"{s} {s} tagOrId ?{s}?\"", .{ w.path, sub, if (up) "aboveThis" else "belowThis" });
        var ref: ?*ItemT = null;
        if (args.len == 2) {
            const r = try matching(w, it, args[1]);
            // Tk 9 moves nothing when the second tag has no item; Tk 8.6
            // gives an error.
            if (r.len == 0) {
                if (tk9(it)) return Value.empty;
                return it.fail("tagOrId \"{s}\" doesn't match any items", .{try it.str(args[1])});
            }
            ref = if (up) r[r.len - 1] else r[0];
        }
        // One item by its ID moves with no pass over the other items.
        const one = try search(w, it, args[0]);
        if (one.q == .id) {
            const item = dataOf(w).ids.get(one.q.id) orelse return Value.empty;
            restackOne(w, item, ref, up);
            changed(w);
            return Value.empty;
        }
        if (try markMoving(w, it, args[0]) == 0) return Value.empty;
        try restack(w, ref, up);
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "bind")) return try bindItem(w, it, args);
    if (std.mem.eql(u8, sub, "canvasx") or std.mem.eql(u8, sub, "canvasy")) {
        if (args.len < 1 or args.len > 2) return it.fail("wrong # args: should be \"{s} {s} screen{c} ?gridspacing?\"", .{ w.path, sub, sub[6] });
        // As Tk: the screen coordinate in whole pixels, rounded away
        // from zero, and the grid the same on each side of zero.
        const s = try dist(w, it, args[0]);
        const o = origin(w)[if (sub[6] == 'y') 1 else 0];
        var v = @round(s) + o;
        if (args.len == 2) {
            const g = try dist(w, it, args[1]);
            if (g > 0) v = std.math.sign(v) * g * @trunc(@abs(v) / g + 0.5);
        }
        return .{ .str = try options.formatDouble(a, v) };
    }
    if (std.mem.eql(u8, sub, "scan")) {
        if (args.len < 3 or args.len > 4) return it.fail("wrong # args: should be \"{s} scan mark|dragto x y ?dragGain?\"", .{w.path});
        const op = try it.str(args[0]);
        const x: i32 = @intCast(std.math.clamp(try it.int(args[1]), -1 << 30, 1 << 30));
        const y: i32 = @intCast(std.math.clamp(try it.int(args[2]), -1 << 30, 1 << 30));
        if (std.mem.eql(u8, op, "mark")) {
            if (args.len != 3) return it.fail("wrong # args: should be \"{s} scan mark x y\"", .{w.path});
            d.scan_x = x;
            d.scan_y = y;
            const o = origin(w);
            d.scan_ox = o[0];
            d.scan_oy = o[1];
            return Value.empty;
        }
        if (std.mem.eql(u8, op, "dragto")) {
            const gain: f64 = if (args.len == 4) try dbl(it, args[3]) else 10;
            setOrigin(w, d.scan_ox - gain * @as(f64, @floatFromInt(x - d.scan_x)), d.scan_oy - gain * @as(f64, @floatFromInt(y - d.scan_y)), true);
            return Value.empty;
        }
        return it.fail("bad scan option \"{s}\": must be mark or dragto", .{op});
    }
    if (std.mem.eql(u8, sub, "focus")) {
        if (args.len > 1) return it.fail("wrong # args: should be \"{s} focus ?tagOrId?\"", .{w.path});
        if (args.len == 0) return if (d.focus_item) |f| .{ .int = f.id } else Value.empty;
        if ((try it.str(args[0])).len == 0) {
            d.focus_item = null;
        } else {
            for (try matching(w, it, args[0])) |item| if (editable(item)) {
                d.focus_item = item;
                break;
            };
        }
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "select")) return try selectCmd(w, it, args);
    if (std.mem.eql(u8, sub, "icursor")) {
        if (args.len != 2) return it.fail("wrong # args: should be \"{s} icursor tagOrId index\"", .{w.path});
        for (try matching(w, it, args[0])) |item| if (item.type == .text) {
            item.insert = try textIndex(w, it, item, args[1]);
        };
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "index")) {
        if (args.len != 2) return it.fail("wrong # args: should be \"{s} index tagOrId string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| if (editable(item)) {
            return .{ .int = @intCast(try textIndex(w, it, item, args[1])) };
        };
        return it.fail("can't find an indexable item \"{s}\"", .{try it.str(args[0])});
    }
    if (std.mem.eql(u8, sub, "insert")) {
        if (args.len != 3) return it.fail("wrong # args: should be \"{s} insert tagOrId beforeThis string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| try insertInto(w, it, item, args[1], args[2]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "dchars")) {
        if (args.len < 2 or args.len > 3) return it.fail("wrong # args: should be \"{s} dchars tagOrId first ?last?\"", .{w.path});
        for (try matching(w, it, args[0])) |item| try deleteChars(w, it, item, args[1], if (args.len == 3) args[2] else args[1]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rchars")) {
        if (args.len != 4) return it.fail("wrong # args: should be \"{s} rchars tagOrId first last string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| {
            if (!editable(item)) continue;
            const f = try textIndex(w, it, item, args[1]);
            try deleteChars(w, it, item, args[1], args[2]);
            try insertInto(w, it, item, .{ .int = @intCast(f) }, args[3]);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "imove")) {
        if (args.len != 4) return it.fail("wrong # args: should be \"{s} imove tagOrId index x y\"", .{w.path});
        const x = try dist(w, it, args[2]);
        const y = try dist(w, it, args[3]);
        for (try matching(w, it, args[0])) |item| {
            if (item.type != .line and item.type != .polygon) continue;
            const i = try coordIndex(w, it, item, args[1]);
            if (i + 1 < item.coords.items.len) {
                item.coords.items[i] = x;
                item.coords.items[i + 1] = y;
            }
            touch(w, item);
        }
        return Value.empty;
    }
    return null;
}

fn dbl(it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const t = try it.str(v);
    const f = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.fail("expected floating-point number but got \"{s}\"", .{t});
    if (!std.math.isFinite(f)) return it.fail("expected floating-point number but got \"{s}\"", .{t});
    return f;
}

fn optEntry(it: *ztcl.Interp, item: *const ItemT, i: usize) ztcl.Error!Value {
    const a = it.alloc();
    const o = items.optsOf(item.type)[i];
    return try ztcl.value.newList(a, &.{ .{ .str = o.name }, Value.empty, Value.empty, .{ .str = items.defaultOf(item.type, o, tk9(it)) }, .{ .str = try a.dupe(u8, try itemOptText(item, it, i)) } });
}

fn moveItem(item: *ItemT, dx: f64, dy: f64) void {
    const c = item.coords.items;
    var i: usize = 0;
    while (i + 1 < c.len) : (i += 2) {
        c[i] += dx;
        c[i + 1] += dy;
    }
}

/// Moves the items with the `moving` flag above or below `ref`, or to
/// the top or the bottom, in their order, and clears the flags. The work
/// is linear in the count of items and uses one list of the allocator of
/// the application: a plot lowers a tag of thousands of items for each
/// point.
fn restack(w: *Widget, ref: ?*ItemT, up: bool) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const all = d.list.items;
    defer for (all) |x| {
        x.moving = false;
    };
    // The place is after the items that stay and that are below `ref`,
    // and after `ref` for a raise when it stays. A reference item that
    // also moves goes with the others, as in Tk.
    var keep: usize = 0;
    var at: usize = if (up or ref != null) all.len else 0;
    for (all) |x| {
        if (x == ref) at = keep + @intFromBool(up and !x.moving);
        if (!x.moving) keep += 1;
    }
    if (keep == all.len) return;
    at = @min(at, keep);
    const out = try gpa.alloc(*ItemT, all.len);
    defer gpa.free(out);
    const moved = all.len - keep;
    var ki: usize = 0;
    var mi: usize = 0;
    for (all) |x| {
        if (x.moving) {
            out[at + mi] = x;
            mi += 1;
        } else {
            out[if (ki < at) ki else ki + moved] = x;
            ki += 1;
        }
    }
    @memcpy(all, out);
}

/// `restack` for one item: the same place, with a search of the item and
/// of `ref` by their addresses and a move of only the items between the
/// old and the new place. `restack` reads each item two times and writes
/// a new list, and a raise of each of 24,000 items by its ID paid that
/// for each one.
fn restackOne(w: *Widget, item: *ItemT, ref: ?*ItemT, up: bool) void {
    const all = dataOf(w).list.items;
    const i = std.mem.indexOfScalar(*ItemT, all, item) orelse return;
    // The place in the list with no `item`, as `at` of `restack`.
    var at: usize = if (up) all.len - 1 else 0;
    if (ref) |r| {
        // A reference item that also moves stays where it is.
        if (r == item) return;
        const ri = std.mem.indexOfScalar(*ItemT, all, r) orelse return;
        at = ri - @intFromBool(i < ri) + @intFromBool(up);
    }
    if (at > i) {
        std.mem.copyForwards(*ItemT, all[i..at], all[i + 1 .. at + 1]);
    } else if (at < i) {
        std.mem.copyBackwards(*ItemT, all[at + 1 .. i + 1], all[at..i]);
    }
    all[at] = item;
}

/// Sets the `moving` flag of each item that matches. Gives the count.
fn markMoving(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const s = try search(w, it, v);
    const d = dataOf(w);
    if (s.q == .id) {
        const one = d.ids.get(s.q.id) orelse return 0;
        one.moving = true;
        return 1;
    }
    var n: usize = 0;
    for (d.list.items) |item| if (s.matches(item)) {
        item.moving = true;
        n += 1;
    };
    return n;
}

fn bindItem(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    const a = it.alloc();
    if (args.len < 1 or args.len > 3) return it.fail("wrong # args: should be \"{s} bind tagOrId ?sequence? ?command?\"", .{w.path});
    const tag = try it.str(args[0]);
    if (args.len == 1) {
        const pats = try d.bindings.list(tag, a);
        const vals = try a.alloc(Value, pats.len);
        for (pats, vals) |p, *s| {
            var buf: [128]u8 = undefined;
            s.* = .{ .str = try a.dupe(u8, bind.formatPattern(p, &buf)) };
        }
        return try ztcl.value.wrapList(a, vals);
    }
    const p = try bind.parsePattern(it, try it.str(args[1]));
    switch (p.type) {
        .key_press, .key_release, .button_press, .button_release, .motion, .enter, .leave, .virtual, .mouse_wheel => {},
        else => return it.fail("requested illegal events; only key, button, motion, enter, leave, and virtual events may be used", .{}),
    }
    if (args.len == 2) return .{ .str = try a.dupe(u8, d.bindings.get(tag, p) orelse "") };
    d.bindings.set(tag, p, try it.str(args[2])) catch return error.OutOfMemory;
    return Value.empty;
}

// ---- Text editing ----

fn editable(item: *const ItemT) bool {
    return item.type == .text or item.type == .line or item.type == .polygon;
}

/// A character index of a text item, or a coordinate index of a line or polygon.
fn textIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!usize {
    if (item.type != .text) return coordIndex(w, it, item, v);
    const d = dataOf(w);
    const t = try it.str(v);
    const n = charLen(item.attr.text);
    if (std.mem.eql(u8, t, "end")) return n;
    if (std.mem.eql(u8, t, "insert")) return item.insert;
    if (std.mem.eql(u8, t, "sel.first") or std.mem.eql(u8, t, "sel.last")) {
        if (d.sel_item != item) return it.fail("selection isn't in item", .{});
        return if (t[4] == 'f') d.sel_first else d.sel_last;
    }
    if (t.len > 1 and t[0] == '@') {
        var parts = std.mem.splitScalar(u8, t[1..], ',');
        const xs = parts.next() orelse "";
        const ys = parts.next() orelse return it.fail("bad index \"{s}\"", .{t});
        const x = items.parseDist(xs, w.app.scaling) orelse return it.fail("bad index \"{s}\"", .{t});
        const y = items.parseDist(ys, w.app.scaling) orelse return it.fail("bad index \"{s}\"", .{t});
        return charAt(w, item, x, y);
    }
    const i = std.fmt.parseInt(i64, t, 10) catch return it.fail("bad index \"{s}\"", .{t});
    return @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
}

fn coordIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!usize {
    _ = w;
    const t = try it.str(v);
    const n = item.coords.items.len;
    if (std.mem.eql(u8, t, "end")) return n;
    if (t.len > 1 and t[0] == '@') return nearestPoint(item, t) orelse it.fail("bad index \"{s}\"", .{t});
    const i = std.fmt.parseInt(i64, t, 10) catch return it.fail("bad index \"{s}\"", .{t});
    const c: usize = @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
    return c & ~@as(usize, 1);
}

/// The index `@x,y` of a line or a polygon: the even index of the point
/// nearest to x,y, the earlier point on a tie, as runs of wish 8.6 give
/// it. x and y are numbers of Tcl with no unit of screen distance.
fn nearestPoint(item: *const ItemT, t: []const u8) ?usize {
    var parts = std.mem.splitScalar(u8, t[1..], ',');
    const x = plainNumber(parts.next() orelse return null) orelse return null;
    const y = plainNumber(parts.next() orelse return null) orelse return null;
    if (parts.next() != null) return null;
    const c = item.coords.items;
    var found: ?struct { index: usize, d2: f64 } = null;
    var k: usize = 0;
    while (k + 1 < c.len) : (k += 2) {
        const d2 = (c[k] - x) * (c[k] - x) + (c[k + 1] - y) * (c[k + 1] - y);
        if (found == null or d2 < found.?.d2) found = .{ .index = k, .d2 = d2 };
    }
    return if (found) |f| f.index else 0;
}

/// A real number, or an integer in a form of Tcl such as `0x10`.
fn plainNumber(text: []const u8) ?f64 {
    const s = std.mem.trim(u8, text, " \t");
    if (s.len == 0) return null;
    if (std.fmt.parseFloat(f64, s)) |v| return v else |_| {}
    const n = std.fmt.parseInt(i64, s, 0) catch return null;
    return @floatFromInt(n);
}

/// The character of a text item nearest to a canvas point.
fn charAt(w: *Widget, item: *ItemT, x_in: f64, y_in: f64) usize {
    const q = textFrame(item, x_in, y_in);
    const x = q[0];
    const y = q[1];
    const tc = textLayout(w, item, 1) catch return 0;
    _ = itemBox(w, item);
    const e = item.extent;
    if (tc.lines.len == 0) return 0;
    const li: usize = @intFromFloat(std.math.clamp(@floor((y - e[1]) / @as(f64, @floatFromInt(@max(tc.line_h, 1)))), 0, @as(f64, @floatFromInt(tc.lines.len - 1))));
    const lx = x - e[0] - lineShift(item, tc, li);
    const at = tc.runs[li].indexAt(tc.lines[li], @intFromFloat(std.math.clamp(lx, -1e6, 1e6)));
    return charLen(item.attr.text[0 .. tc.starts[li] + at]);
}

fn lineShift(item: *const ItemT, tc: *const TextCache, li: usize) f64 {
    const lw = @as(f64, @floatFromInt(tc.runs[li].width)) / tc.scale;
    return switch (item.attr.justify) {
        .left => 0,
        .center => (tc.width - lw) / 2,
        .right => tc.width - lw,
    };
}

fn setText(w: *Widget, item: *ItemT, text: []const u8) !void {
    const gpa = w.app.gpa;
    const i = item.optIndex(.text).?;
    const copy = try gpa.dupe(u8, text);
    if (item.vals[i]) |old| gpa.free(old);
    item.vals[i] = copy;
    reparse(w, item);
    touch(w, item);
}

fn insertInto(w: *Widget, it: *ztcl.Interp, item: *ItemT, at: Value, sv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon) {
        const i = try coordIndex(w, it, item, at);
        var cs: std.ArrayListUnmanaged(f64) = .empty;
        try readCoords(w, it, &.{sv}, &cs);
        if (cs.items.len % 2 == 1) return it.fail("odd number of coordinates specified", .{});
        try item.coords.insertSlice(w.app.gpa, i, cs.items);
        touch(w, item);
        return;
    }
    if (item.type != .text) return;
    const s = try it.str(sv);
    const i = try textIndex(w, it, item, at);
    const old = item.attr.text;
    const b = byteOf(old, i);
    const text = try std.mem.concat(it.alloc(), u8, &.{ old[0..b], s, old[b..] });
    const n = charLen(s);
    if (item.insert >= i) item.insert += n;
    if (d.sel_item == item) {
        if (d.sel_first >= i) d.sel_first += n;
        if (d.sel_last >= i) d.sel_last += n;
    }
    try setText(w, item, text);
}

fn deleteChars(w: *Widget, it: *ztcl.Interp, item: *ItemT, fv: Value, lv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon) {
        const f = try coordIndex(w, it, item, fv);
        const l = @min(try coordIndex(w, it, item, lv) + 2, item.coords.items.len);
        if (l <= f) return;
        const c = &item.coords;
        std.mem.copyForwards(f64, c.items[f..], c.items[l..]);
        c.shrinkRetainingCapacity(c.items.len - (l - f));
        touch(w, item);
        return;
    }
    if (item.type != .text) return;
    const old = item.attr.text;
    const n = charLen(old);
    const f = try textIndex(w, it, item, fv);
    const l = @min(try textIndex(w, it, item, lv) + 1, n);
    if (l <= f) return;
    const bf = byteOf(old, f);
    const bl = byteOf(old, l);
    const text = try std.mem.concat(it.alloc(), u8, &.{ old[0..bf], old[bl..] });
    const cnt = l - f;
    const fix = struct {
        fn f2(x: usize, a: usize, b: usize, k: usize) usize {
            if (x >= b) return x - k;
            if (x > a) return a;
            return x;
        }
    }.f2;
    item.insert = fix(item.insert, f, l, cnt);
    if (d.sel_item == item) {
        d.sel_first = fix(d.sel_first, f, l, cnt);
        d.sel_last = fix(d.sel_last, f, l, cnt);
        if (d.sel_last <= d.sel_first) d.sel_item = null;
    }
    try setText(w, item, text);
}

fn selectCmd(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    if (args.len < 1) return it.fail("wrong # args: should be \"{s} select option ?tagOrId? ?arg?\"", .{w.path});
    const op = try it.str(args[0]);
    const words = [_][]const u8{ "adjust", "clear", "from", "item", "to" };
    var k: ?usize = null;
    for (words, 0..) |x, i| if (op.len > 0 and std.mem.startsWith(u8, x, op)) {
        k = i;
    };
    const which = k orelse return it.fail("bad select option \"{s}\": must be adjust, clear, from, item, or to", .{op});
    switch (which) {
        1 => {
            if (args.len != 1) return it.fail("wrong # args: should be \"{s} select clear\"", .{w.path});
            d.sel_item = null;
        },
        3 => {
            if (args.len != 1) return it.fail("wrong # args: should be \"{s} select item\"", .{w.path});
            return if (d.sel_item) |s| .{ .int = s.id } else Value.empty;
        },
        else => {
            if (args.len != 3) return it.fail("wrong # args: should be \"{s} select {s} tagOrId index\"", .{ w.path, words[which] });
            var target: ?*ItemT = null;
            for (try matching(w, it, args[1])) |item| if (item.type == .text) {
                target = item;
                break;
            };
            const item = target orelse return Value.empty;
            const i = try textIndex(w, it, item, args[2]);
            switch (which) {
                2 => {
                    d.sel_anchor = i;
                    if (d.sel_item != item) d.sel_item = null;
                },
                0, 4 => {
                    if (which == 0 and d.sel_item == item) {
                        // `adjust`: the anchor goes to the far end from the index.
                        d.sel_anchor = if (i < (d.sel_first + d.sel_last) / 2) d.sel_last else d.sel_first;
                    }
                    d.sel_item = item;
                    d.sel_first = @min(d.sel_anchor, i);
                    d.sel_last = @max(d.sel_anchor, i);
                },
                else => unreachable,
            }
        },
    }
    changed(w);
    return Value.empty;
}

// ---- Scrolling ----

fn steps(w: *Widget, y: bool) scroll.Steps {
    const s = winSize(w);
    const i: f64 = @floatFromInt(inset(w));
    const vis = s[if (y) 1 else 0] - 2 * i;
    const inc: f64 = @floatFromInt(if (y) optInt(w, "-yscrollincrement") else optInt(w, "-xscrollincrement"));
    const unit = if (inc > 0) inc else @max(vis / 10, 1);
    return .{ .unit = unit, .page = @max(vis * 0.9, 1) };
}

/// Rounds an offset of a view so that the left edge of the window is on a multiple of the increment.
fn snap(w: *Widget, y: bool, pos: f64) f64 {
    const inc: f64 = @floatFromInt(if (y) optInt(w, "-yscrollincrement") else optInt(w, "-xscrollincrement"));
    if (inc <= 0) return pos;
    const d = dataOf(w);
    const r = d.region orelse return pos;
    const lo = r[if (y) 1 else 0];
    return inc * @round((lo + pos) / inc) - lo;
}

fn view(w: *Widget, it: *ztcl.Interp, argv: []const Value, y: bool) ztcl.Error!Value {
    const d = dataOf(w);
    const st = steps(w, y);
    if (d.region == null) {
        // No scroll region: the fractions are 0 and 1, and a scroll moves the origin with no limit.
        if (argv.len == 2) return scroll.fractionsValue(it.alloc(), .{ 0, 1 });
        var tmp: scroll.View = .{};
        const op = try it.str(argv[2]);
        const o = if (y) &d.free_y else &d.free_x;
        if (std.mem.eql(u8, op, "scroll") and argv.len == 5) {
            const t = try it.str(argv[3]);
            const n = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.fail("expected integer but got \"{s}\"", .{t});
            const what = try it.str(argv[4]);
            o.* += n * try scroll.scrollUnit(it, what, st);
        } else if (std.mem.eql(u8, op, "moveto") and argv.len == 4) {
            _ = try dbl(it, argv[3]);
            o.* = -@as(f64, @floatFromInt(inset(w))) * 0;
        } else {
            _ = try scroll.command(w, it, argv, &tmp, st, false);
        }
        reportViews(w, true);
        changed(w);
        return Value.empty;
    }
    syncViews(w);
    const v = if (y) &d.vy else &d.vx;
    const r = try scroll.command(w, it, argv, v, st, false);
    if (argv.len > 2) {
        const p = v.clampPos(snap(w, y, v.pos));
        if (p != v.pos) {
            if (v.moving) v.pos = p else v.jump(p);
        }
        reportViews(w, true);
        changed(w);
    }
    return r orelse Value.empty;
}

/// Calls the scroll commands with the views, as Tk does: after a change
/// of the view (`force`) or of the size of the canvas, even with the same
/// fractions, and else only when the fractions change. A change of an
/// item does not call them when the fractions stay, so a command that
/// redraws an item does not run again for its own redraw.
fn reportViews(w: *Widget, force: bool) void {
    const d = dataOf(w);
    const size: geom.Size = .{ .w = w.geom.w, .h = w.geom.h };
    const again = force or size.w != d.reported_size.w or size.h != d.reported_size.h;
    d.reported_size = size;
    const vx = if (d.region == null) &d.free_vx else &d.vx;
    const vy = if (d.region == null) &d.free_vy else &d.vy;
    if (again) {
        vx.reported = .{ -1, -1 };
        vy.reported = .{ -1, -1 };
    }
    scroll.report(w, vx, "-xscrollcommand");
    scroll.report(w, vy, "-yscrollcommand");
}

/// Moves the origin at once, for `scan dragto`.
fn setOrigin(w: *Widget, x: f64, y: f64, clamp: bool) void {
    _ = clamp;
    const d = dataOf(w);
    if (d.region) |r| {
        syncViews(w);
        const i: f64 = @floatFromInt(inset(w));
        d.vx.jump(snap(w, false, x - r[0] + i));
        d.vy.jump(snap(w, true, y - r[1] + i));
    } else {
        d.free_x = x;
        d.free_y = y;
    }
    reportViews(w, true);
    changed(w);
}

// ---- Events ----

fn itemTags(item: *const ItemT, current: bool, a: std.mem.Allocator) ![]const []const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    try out.append(a, "all");
    for (item.tags.items) |t| try out.append(a, try a.dupe(u8, t));
    if (current) try out.append(a, "current");
    try out.append(a, try std.fmt.allocPrint(a, "{d}", .{item.id}));
    return out.items;
}

fn runItem(w: *Widget, item: *ItemT, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const a = w.app.it.alloc();
    const t = itemTags(item, d.current == item, a) catch return;
    bind.runTags(w.app, &d.bindings, t, ev);
}

/// The item under a point of the window that gets events.
fn pick(w: *Widget, x: i32, y: i32) ?*ItemT {
    const d = dataOf(w);
    const o = origin(w);
    const cx = o[0] + @as(f64, @floatFromInt(x));
    const cy = o[1] + @as(f64, @floatFromInt(y));
    const halo_v = options.get(w, "-closeenough").value;
    const halo: f64 = if (halo_v == .double) @max(halo_v.double, 0) else 1;
    var i = d.list.items.len;
    while (i > 0) {
        i -= 1;
        const item = d.list.items[i];
        const st = effState(w, item);
        if (st == .hidden or st == .disabled) continue;
        if (item.type == .window) continue;
        const b = itemBox(w, item) orelse continue;
        if (cx < @as(f64, @floatFromInt(b[0])) - halo or cx > @as(f64, @floatFromInt(b[2])) + halo or cy < @as(f64, @floatFromInt(b[1])) - halo or cy > @as(f64, @floatFromInt(b[3])) + halo) continue;
        if (itemDist(w, item, cx, cy) <= halo) return item;
    }
    return null;
}

/// Picks the current item again, and sends Leave and Enter for a change.
fn repick(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const new = if (d.pointer_in) pick(w, d.last_x, d.last_y) else null;
    if (new == d.current) return;
    if (d.current) |old| {
        var lv = ev.*;
        lv.type = .leave;
        runItem(w, old, &lv);
        if (!w.alive()) return;
        // The Leave binding can delete the item.
        if (d.current == old) d.current = null;
    }
    d.current = new;
    if (new) |n| {
        var en = ev.*;
        en.type = .enter;
        runItem(w, n, &en);
    }
    if (w.alive()) changed(w);
}

fn buttonsDown(m: anytype) bool {
    return m.button1 or m.button2 or m.button3 or m.button4 or m.button5;
}

/// The event hook of the class: it runs the item bindings before the bindings of the widget.
fn itemEvent(w: *Widget, ev: *const bind.WidgetEvent) void {
    if (!w.alive()) return;
    const d = dataOf(w);
    switch (ev.type) {
        .enter, .motion => {
            d.pointer_in = true;
            d.last_x = ev.x;
            d.last_y = ev.y;
            if (!buttonsDown(ev.mods)) repick(w, ev);
            if (ev.type == .motion) if (d.current) |c| runItem(w, c, ev);
        },
        .leave => {
            d.pointer_in = false;
            if (!buttonsDown(ev.mods)) repick(w, ev);
        },
        .button_press => {
            d.last_x = ev.x;
            d.last_y = ev.y;
            if (d.current) |c| runItem(w, c, ev);
        },
        .button_release, .mouse_wheel => {
            if (d.current) |c| runItem(w, c, ev);
            if (!w.alive()) return;
            if (ev.type == .button_release) {
                d.last_x = ev.x;
                d.last_y = ev.y;
                var m = ev.*;
                m.mods = .{};
                repick(w, &m);
            }
        },
        .key_press, .key_release => if (d.focus_item) |f| runItem(w, f, ev),
        .virtual => if (d.current) |c| runItem(w, c, ev),
        else => {},
    }
}

// ---- Window items: the canvas as a geometry manager ----

pub const manager: layout.Manager = .{
    .name = "canvas",
    .measure = managerMeasure,
    .arrange = arrange,
    .forget = forget,
    .release = release,
    .has_content = hasContent,
    .propagates = noPropagate,
};

fn managerMeasure(_: *Widget) void {}

fn noPropagate(_: *const Widget) bool {
    return false;
}

fn hasContent(c: *const Widget) bool {
    return dataOf(c).windows > 0;
}

fn setWindow(w: *Widget, item: *ItemT, name: []const u8) ztcl.Error!void {
    if (item.win) |old| unmanage(old);
    item.win = null;
    if (name.len == 0) return;
    const child = w.app.find(name).?;
    try layout.claim(w, &manager);
    w.container_manager = &manager;
    if (child.manager) |m| if (m != &manager) m.forget(child);
    // A window in another item leaves it.
    for (dataOf(w).list.items) |x| if (x.win == child) {
        x.win = null;
    };
    child.manager = &manager;
    child.manager_data = w;
    item.win = child;
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
}

fn unmanage(c: *Widget) void {
    if (c.manager == &manager) {
        c.manager = null;
        c.manager_data = null;
        if (c.alive()) layout.setMapped(c, false);
    }
}

fn arrange(container: *Widget) void {
    const d = dataOf(container);
    const o = shownOrigin(container);
    const i = inset(container);
    for (d.list.items) |item| {
        const c = item.win orelse continue;
        if (!c.alive()) continue;
        const s = pixSize(container, item);
        const p = item.coords.items;
        if (p.len < 2) continue;
        const at = items.anchorPixel(item.attr.anchor, p[0] - o[0], p[1] - o[1], s[0], s[1]);
        var r: geom.Rect = .{ .x = num.pxRound(at[0]), .y = num.pxRound(at[1]), .w = num.pxRound(s[0]), .h = num.pxRound(s[1]) };
        const visible = effState(container, item) != .hidden and r.x + r.w > i and r.y + r.h > i and r.x < container.geom.w - i and r.y < container.geom.h - i;
        // A window that is a child of an ancestor of the canvas gets the
        // offset of the canvas in that ancestor.
        var up: ?*Widget = container;
        while (up) |x| : (up = x.parent) {
            if (x == c.parent) break;
            r.x +|= x.geom.x;
            r.y +|= x.geom.y;
        }
        _ = layout.setGeom(c, r, visible and container.mapped);
        item.box_ok = false;
    }
}

fn forget(c: *Widget) void {
    const w: *Widget = @ptrCast(@alignCast(c.manager_data orelse return));
    if (w.data == null) return;
    for (dataOf(w).list.items) |item| if (item.win == c) {
        item.win = null;
        const k = item.optIndex(.window).?;
        if (item.vals[k]) |s| w.app.gpa.free(s);
        item.vals[k] = null;
        reparse(w, item);
    };
    c.manager = null;
    c.manager_data = null;
}

fn release(container: *Widget) void {
    const d = dataOf(container);
    for (d.list.items) |item| if (item.win) |c| {
        unmanage(c);
        item.win = null;
    };
    container.container_manager = null;
}

// ---- Paint ----

/// Maps canvas points to device pixels for one paint.
const Xf = struct {
    ox: f64,
    oy: f64,
    s: f64,
    clip: [4]f32,

    fn x(t: Xf, v: f64) f32 {
        return @floatCast((v + t.ox) * t.s);
    }

    fn y(t: Xf, v: f64) f32 {
        return @floatCast((v + t.oy) * t.s);
    }
};

/// The coverage of a glyph image at a point of its pixel centers, with
/// the four nearest pixels weighed (0 outside).
fn sample(bm: raster.Bitmap, x: f64, y: f64) u8 {
    if (!(x > -1 and y > -1 and x < @as(f64, @floatFromInt(bm.width)) and y < @as(f64, @floatFromInt(bm.height)))) return 0;
    const fx = @floor(x);
    const fy = @floor(y);
    const tx = x - fx;
    const ty = y - fy;
    const ix: i64 = @intFromFloat(fx);
    const iy: i64 = @intFromFloat(fy);
    const at = struct {
        fn f(b: raster.Bitmap, i: i64, j: i64) f64 {
            if (i < 0 or j < 0 or i >= b.width or j >= b.height) return 0;
            return @floatFromInt(b.pixels[@as(usize, @intCast(j)) * b.width + @as(usize, @intCast(i))]);
        }
    }.f;
    const v = (at(bm, ix, iy) * (1 - tx) + at(bm, ix + 1, iy) * tx) * (1 - ty) + (at(bm, ix, iy + 1) * (1 - tx) + at(bm, ix + 1, iy + 1) * tx) * ty;
    return @intFromFloat(std.math.clamp(@round(v), 0, 255));
}

fn colorF(c: geom.Color) [4]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
}

fn quad(rect: [4]f32, clip: [4]f32, fill: [4]f32) scene.Quad {
    return .{
        .rect = rect,
        .clip = clip,
        .radii = .{ 0, 0, 0, 0 },
        .border = .{ 0, 0, 0, 0 },
        .fill = fill,
        .fill2 = fill,
        .border_color = .{ 0, 0, 0, 0 },
        .uv = .{ 0, 0, 0, 0 },
        .params = .{ 0, 0, 0, 1 },
        .kind = @backingInt(scene.Kind.box),
    };
}

fn visibleClip(r: [4]f32, clip: [4]f32) bool {
    return r[0] < clip[0] + clip[2] and r[1] < clip[1] + clip[3] and r[0] + r[2] > clip[0] and r[1] + r[3] > clip[1];
}

pub const Colors = struct {
    fill: ?geom.Color,
    outline: ?geom.Color,
    width: f64,
    dash: items.Dash,
    /// The stipples of the fill and of the outline, after the state.
    fill_mask: ?path.Mask = null,
    outline_mask: ?path.Mask = null,
};

fn colorsOf(w: *Widget, item: *const ItemT, fg: geom.Color) Colors {
    const a = &item.attr;
    const st = effState(w, item);
    const active = st == .normal and dataOf(w).current == item;
    var fill = a.fill;
    var outline = a.outline;
    if (item.fill_theme and fill != null) fill = fg;
    if (item.outline_theme and outline != null) outline = fg;
    var dash = a.dash;
    var stipple = a.stipple;
    var outline_stipple = a.outline_stipple;
    if (st == .disabled) {
        if (a.disabled_fill) |c| fill = c;
        if (a.disabled_outline) |c| outline = c;
        if (a.disabled_dash.n > 0) dash = a.disabled_dash;
        if (a.disabled_stipple.len > 0) stipple = a.disabled_stipple;
        if (a.disabled_outline_stipple.len > 0) outline_stipple = a.disabled_outline_stipple;
    } else if (active) {
        if (a.active_fill) |c| fill = c;
        if (a.active_outline) |c| outline = c;
        if (a.active_dash.n > 0) dash = a.active_dash;
        if (a.active_stipple.len > 0) stipple = a.active_stipple;
        if (a.active_outline_stipple.len > 0) outline_stipple = a.active_outline_stipple;
    }
    return .{
        .fill = fill,
        .outline = outline,
        .width = shownWidth(w, item),
        .dash = dash,
        .fill_mask = stippleMask(w, item, stipple, a.offset),
        .outline_mask = stippleMask(w, item, outline_stipple, a.outline_offset),
    };
}

/// The mask of the stipple `name` of an item, with its origin in canvas
/// units: the origin of the canvas, moved by the offset, or a side of the
/// box of the item. The painter moves it to device pixels.
fn stippleMask(w: *Widget, item: *const ItemT, name: []const u8, off: items.Offset) ?path.Mask {
    if (name.len == 0) return null;
    const bm = findBitmap(w.app, name) orelse return null;
    var ox: f32 = @floatFromInt(off.x);
    var oy: f32 = @floatFromInt(off.y);
    if (off.side.len > 0 and !std.mem.eql(u8, off.side, "end")) {
        const b = item.extent;
        const s = off.side;
        ox = @floatCast(if (std.mem.indexOfScalar(u8, s, 'w') != null) b[0] else if (std.mem.indexOfScalar(u8, s, 'e') != null) b[2] else (b[0] + b[2]) / 2);
        oy = @floatCast(if (s[0] == 'n') b[1] else if (s[0] == 's') b[3] else (b[1] + b[3]) / 2);
    }
    return .{ .bits = bm.bits, .w = bm.w, .h = bm.h, .ox = ox, .oy = oy, .window = off.rel and off.side.len == 0 };
}

/// Splits a polyline into the pieces of a dash pattern.
fn dashPieces(gpa: std.mem.Allocator, pts: []const path.Pt, d: items.Dash, scale: f32, width: f32, offset: f32, out: *std.ArrayListUnmanaged([]path.Pt)) !void {
    var mul = scale;
    if (d.chars) mul *= @max(width / scale, 1);
    var idx: usize = 0;
    var left = d.v[0] * mul;
    // The offset moves the start of the pattern.
    var off = offset * scale;
    while (off > 0) {
        if (off < left) {
            left -= off;
            break;
        }
        off -= left;
        idx = (idx + 1) % d.n;
        left = d.v[idx] * mul;
    }
    var cur: std.ArrayListUnmanaged(path.Pt) = .empty;
    defer cur.deinit(gpa);
    if (idx % 2 == 0 and pts.len > 0) try cur.append(gpa, pts[0]);
    var i: usize = 1;
    while (i < pts.len) : (i += 1) {
        var a = pts[i - 1];
        const b = pts[i];
        var seg = @sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y));
        while (seg > 0) {
            if (seg <= left) {
                left -= seg;
                if (idx % 2 == 0) try cur.append(gpa, b);
                seg = 0;
            } else {
                const t = left / seg;
                const p: path.Pt = .{ .x = a.x + (b.x - a.x) * t, .y = a.y + (b.y - a.y) * t };
                if (idx % 2 == 0) {
                    try cur.append(gpa, p);
                    try out.append(gpa, try gpa.dupe(path.Pt, cur.items));
                    cur.clearRetainingCapacity();
                } else {
                    cur.clearRetainingCapacity();
                    try cur.append(gpa, p);
                }
                seg -= left;
                a = p;
                idx = (idx + 1) % d.n;
                left = d.v[idx] * mul;
                if (out.items.len > 20000) return;
            }
        }
    }
    if (idx % 2 == 0 and cur.items.len > 1) try out.append(gpa, try gpa.dupe(path.Pt, cur.items));
}

/// Adds a stroke of a polyline to a shape: the segments, the joints, and the caps.
fn strokeInto(gpa: std.mem.Allocator, s: *path.Shape, pts: []const path.Pt, wd: f32, cap: items.Cap, join: items.Join, closed: bool) !void {
    if (pts.len == 0) return;
    var p = pts;
    var ext: std.ArrayListUnmanaged(path.Pt) = .empty;
    defer ext.deinit(gpa);
    const h = wd / 2;
    if (cap == .projecting and !closed and pts.len >= 2) {
        try ext.appendSlice(gpa, pts);
        const ends = [_][2]usize{ .{ 0, 1 }, .{ pts.len - 1, pts.len - 2 } };
        for (ends) |e| {
            const a = pts[e[0]];
            const b = pts[e[1]];
            const len = @sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
            if (len > 0) ext.items[e[0]] = .{ .x = a.x + (a.x - b.x) / len * h, .y = a.y + (a.y - b.y) / len * h };
        }
        p = ext.items;
    }
    try s.stroke(gpa, p, wd, false);
    if (closed and p.len >= 2) try s.stroke(gpa, &.{ p[p.len - 1], p[0] }, wd, false);
    // The joints.
    const n = p.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const interior = closed or (i > 0 and i + 1 < n);
        if (interior) {
            if (join == .round) {
                try s.ellipse(gpa, p[i].x, p[i].y, h, h);
            } else {
                const a = p[(i + n - 1) % n];
                const b = p[(i + 1) % n];
                const n1 = normal(a, p[i], h);
                const n2 = normal(p[i], b, h);
                try s.contour(gpa, &.{ p[i], .{ .x = p[i].x + n1.x, .y = p[i].y + n1.y }, .{ .x = p[i].x + n2.x, .y = p[i].y + n2.y } });
                try s.contour(gpa, &.{ p[i], .{ .x = p[i].x - n2.x, .y = p[i].y - n2.y }, .{ .x = p[i].x - n1.x, .y = p[i].y - n1.y } });
            }
        } else if (cap == .round) try s.ellipse(gpa, p[i].x, p[i].y, h, h);
    }
}

fn normal(a: path.Pt, b: path.Pt, h: f32) path.Pt {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const len = @sqrt(dx * dx + dy * dy);
    if (len == 0) return .{ .x = 0, .y = 0 };
    return .{ .x = -dy / len * h, .y = dx / len * h };
}

const Painter = struct {
    w: *Widget,
    b: *scene.Builder,
    xf: Xf,
    fg: geom.Color,
    gpa: std.mem.Allocator,

    fn add(p: *Painter, q: scene.Quad) !void {
        if (!visibleClip(q.rect, p.xf.clip)) return;
        try p.b.scene.quads.append(p.gpa, q);
    }

    /// A mask with its origin moved from canvas units, or from the
    /// logical pixels of the window for `#x,y`, to device pixels; a cell
    /// of the pattern is one pixel of the canvas.
    fn deviceMask(p: *Painter, mask: path.Mask) path.Mask {
        var m = mask;
        const s: f32 = @floatCast(p.xf.s);
        m.ox = if (m.window) m.ox * s else p.xf.x(m.ox);
        m.oy = if (m.window) m.oy * s else p.xf.y(m.oy);
        m.window = false;
        m.cell = @floatCast(@max(p.xf.s, 1e-3));
        return m;
    }

    fn fillShape(p: *Painter, s: *const path.Shape, c: geom.Color, mask: ?path.Mask) !void {
        const m = if (mask) |x| p.deviceMask(x) else null;
        try path.fillMasked(p.gpa, &p.b.scene.quads, s, p.xf.clip, colorF(c), 1, m);
    }

    /// Keeps the pixels of the glyph quads from `at` on where the stipple
    /// `m` has a set bit: each run of such pixels in a row of a glyph is
    /// a quad with its part of the glyph in the atlas.
    fn stippleGlyphs(p: *Painter, at: usize, m: path.Mask) !void {
        const quads = &p.b.scene.quads;
        const glyphs = try p.gpa.dupe(scene.Quad, quads.items[at..]);
        defer p.gpa.free(glyphs);
        quads.shrinkRetainingCapacity(at);
        for (glyphs) |q| {
            if (q.kind != @backingInt(scene.Kind.glyph) or q.rect[2] <= 0 or q.rect[3] <= 0) {
                try quads.append(p.gpa, q);
                continue;
            }
            const cols: usize = @intFromFloat(@ceil(q.rect[2]));
            const rows: usize = @intFromFloat(@ceil(q.rect[3]));
            const sx = q.uv[2] / q.rect[2];
            const sy = q.uv[3] / q.rect[3];
            for (0..rows) |r| {
                const fy = @as(f32, @floatFromInt(r));
                const h = @min(1, q.rect[3] - fy);
                const py: i32 = @intFromFloat(@floor(q.rect[1] + fy));
                var c: usize = 0;
                while (c < cols) {
                    if (!m.on(@intFromFloat(@floor(q.rect[0] + @as(f32, @floatFromInt(c)))), py)) {
                        c += 1;
                        continue;
                    }
                    const c0 = c;
                    while (c < cols and m.on(@intFromFloat(@floor(q.rect[0] + @as(f32, @floatFromInt(c)))), py)) c += 1;
                    const x0: f32 = @floatFromInt(c0);
                    const w = @min(@as(f32, @floatFromInt(c)), q.rect[2]) - x0;
                    var s = q;
                    s.rect = .{ q.rect[0] + x0, q.rect[1] + fy, w, h };
                    s.uv = .{ q.uv[0] + x0 * sx, q.uv[1] + fy * sy, w * sx, h * sy };
                    try quads.append(p.gpa, s);
                }
            }
        }
    }

    fn stroke(p: *Painter, pts: []const path.Pt, col: Colors, cap: items.Cap, join: items.Join, closed: bool) !void {
        const c = col.outline orelse return;
        if (pts.len < 2) return;
        const wd: f32 = @floatCast(@max(col.width, 1) * p.xf.s);
        var s: path.Shape = .{};
        defer s.deinit(p.gpa);
        if (col.dash.n >= 2) {
            var pieces: std.ArrayListUnmanaged([]path.Pt) = .empty;
            defer {
                for (pieces.items) |x| p.gpa.free(x);
                pieces.deinit(p.gpa);
            }
            var all: std.ArrayListUnmanaged(path.Pt) = .empty;
            defer all.deinit(p.gpa);
            try all.appendSlice(p.gpa, pts);
            if (closed) try all.append(p.gpa, pts[0]);
            try dashPieces(p.gpa, all.items, col.dash, @floatCast(p.xf.s), wd, 0, &pieces);
            for (pieces.items) |x| try strokeInto(p.gpa, &s, x, wd, cap, join, false);
        } else try strokeInto(p.gpa, &s, pts, wd, cap, join, closed);
        try p.fillShape(&s, c, col.outline_mask);
    }

    /// The corners of a rectangle, an oval, or an arc, each on a whole
    /// pixel of the canvas as Tk draws them (half away from zero).
    fn pixelCorners(c: []const f64) [4]f64 {
        var k = items.corners(c);
        for (&k) |*v| v.* = if (v.* >= 0) @floor(v.* + 0.5) else @ceil(v.* - 0.5);
        return k;
    }

    /// Takes back the part of the half-pixel shift (h, h) of the end
    /// point `e` that lies along the segment from `o` to `e`.
    fn unshiftEnd(e: *path.Pt, o: path.Pt, h: f32) void {
        const dx = e.x - o.x;
        const dy = e.y - o.y;
        const len = @sqrt(dx * dx + dy * dy);
        if (len == 0) return;
        const along = (h * dx + h * dy) / len;
        e.x -= along * dx / len;
        e.y -= along * dy / len;
    }

    /// The points of an arc in device pixels: its curve, and the center of
    /// a pieslice. `half` moves them by half a pixel, for a stroke.
    fn arcPath(p: *Painter, pts: *std.ArrayListUnmanaged(path.Pt), k: [4]f64, it: *const ItemT, half: bool) !void {
        const s = p.xf.s;
        const kk = halfCorners(k, half);
        pts.clearRetainingCapacity();
        try items.arcPoints(p.gpa, pts, kk, it.attr.start, it.attr.extent, s, s, p.xf.ox * s, p.xf.oy * s);
        if (it.attr.arc_style == .pieslice) try pts.append(p.gpa, .{ .x = p.xf.x((kk[0] + kk[2]) / 2), .y = p.xf.y((kk[1] + kk[3]) / 2) });
    }

    /// The corners moved by half a pixel for the stroke of an odd width.
    fn halfCorners(k: [4]f64, half: bool) [4]f64 {
        if (!half) return k;
        return .{ k[0] + 0.5, k[1] + 0.5, k[2] + 0.5, k[3] + 0.5 };
    }

    /// The device points of the coordinates. A stroke of an odd width moves by half a pixel, so it covers whole pixels as in Tk.
    fn points(p: *Painter, c: []const f64, half: bool, out: *std.ArrayListUnmanaged(path.Pt)) !void {
        const off: f64 = if (half) 0.5 else 0;
        var i: usize = 0;
        while (i + 1 < c.len) : (i += 2) try out.append(p.gpa, .{ .x = p.xf.x(c[i] + off), .y = p.xf.y(c[i + 1] + off) });
    }

    fn item(p: *Painter, it: *ItemT) !void {
        switch (it.type) {
            .rectangle, .oval, .polygon, .line, .arc => {},
            else => return p.itemPaint(it),
        }
        const quads = &p.b.scene.quads;
        const key = shapeKey(p, it);
        const c = &it.shape_cache;
        if (key == c.key and c.key != 0) {
            try quads.appendSlice(p.gpa, c.quads);
            return;
        }
        const at = quads.items.len;
        try p.itemPaint(it);
        const gpa = p.w.app.gpa;
        c.free(gpa);
        c.quads = try gpa.dupe(scene.Quad, quads.items[at..]);
        c.key = key;
    }

    /// The key of the paint of a shape: each input of `itemPaint` for the
    /// type, the colors after the state and the theme, and the transform.
    fn shapeKey(p: *Painter, it: *const ItemT) u64 {
        var h = std.hash.Wyhash.init(0x689);
        h.update(std.mem.asBytes(&it.type));
        h.update(std.mem.sliceAsBytes(it.coords.items));
        for (it.vals) |v| {
            if (v) |s| h.update(s);
            h.update(&.{0xff});
        }
        // Each field apart: the bytes of a struct can have padding.
        const col = colorsOf(p.w, it, p.fg);
        for ([_]?geom.Color{ col.fill, col.outline }) |c| {
            if (c) |x| h.update(&.{ 1, x.r, x.g, x.b, x.a }) else h.update(&.{0});
        }
        h.update(std.mem.asBytes(&col.width));
        h.update(&.{ col.dash.n, @intFromBool(col.dash.chars) });
        h.update(std.mem.sliceAsBytes(col.dash.v[0..col.dash.n]));
        // The stipples after the state, and their origins.
        for ([_]?path.Mask{ col.fill_mask, col.outline_mask }) |m| {
            if (m) |x| {
                h.update(&.{1});
                h.update(std.mem.asBytes(&x.bits.ptr));
                for ([_]f32{ x.ox, x.oy }) |v| h.update(std.mem.asBytes(&v));
            } else h.update(&.{0});
        }
        for ([_]f64{ p.xf.ox, p.xf.oy, p.xf.s }) |v| h.update(std.mem.asBytes(&v));
        h.update(std.mem.sliceAsBytes(&p.xf.clip));
        const k = h.final();
        return if (k == 0) 1 else k;
    }

    fn itemPaint(p: *Painter, it: *ItemT) !void {
        const w = p.w;
        const c = it.coords.items;
        const col = colorsOf(w, it, p.fg);
        const s = p.xf.s;
        const odd = @mod(@round(@max(col.width, 1)), 2) == 1;
        switch (it.type) {
            .rectangle, .oval => {
                if (c.len < 4) return;
                const k = pixelCorners(c);
                const has_out = col.outline != null and col.width > 0;
                const circle = it.type == .oval and @abs((k[2] - k[0]) - (k[3] - k[1])) < 0.5;
                const stippled = col.fill_mask != null or col.outline_mask != null;
                if (it.type == .rectangle or circle) {
                    if ((col.dash.n >= 2 and has_out) or stippled) {
                        // A dashed or stippled outline: the fill and the dashes of a stroke.
                        const fr: [4]f32 = .{ p.xf.x(k[0]), p.xf.y(k[1]), @floatCast((k[2] - k[0]) * s), @floatCast((k[3] - k[1]) * s) };
                        if (col.fill) |f| if (col.fill_mask != null) {
                            var sh: path.Shape = .{};
                            defer sh.deinit(p.gpa);
                            if (circle) try sh.ellipse(p.gpa, fr[0] + fr[2] / 2, fr[1] + fr[3] / 2, fr[2] / 2, fr[3] / 2) else try sh.contour(p.gpa, &.{ .{ .x = fr[0], .y = fr[1] }, .{ .x = fr[0] + fr[2], .y = fr[1] }, .{ .x = fr[0] + fr[2], .y = fr[1] + fr[3] }, .{ .x = fr[0], .y = fr[1] + fr[3] } });
                            try p.fillShape(&sh, f, col.fill_mask);
                        } else try p.add(quad(fr, p.xf.clip, colorF(f)));
                        if (!has_out) return;
                        var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                        defer pts.deinit(p.gpa);
                        if (circle) {
                            var tmp: std.ArrayListUnmanaged(path.Pt) = .empty;
                            defer tmp.deinit(p.gpa);
                            try items.arcPoints(p.gpa, &tmp, halfCorners(k, odd), 0, 360, s, s, p.xf.ox * s, p.xf.oy * s);
                            try pts.appendSlice(p.gpa, tmp.items);
                        } else try p.points(&.{ k[0], k[1], k[2], k[1], k[2], k[3], k[0], k[3] }, odd, &pts);
                        try p.stroke(pts.items, col, .butt, .miter, true);
                        return;
                    }
                    const lo: f64 = if (has_out) @floor(col.width / 2) else 0;
                    const hi: f64 = if (has_out) @ceil(col.width / 2) else 0;
                    const x0 = p.xf.x(k[0] - lo);
                    const y0 = p.xf.y(k[1] - lo);
                    const r: [4]f32 = .{ x0, y0, p.xf.x(k[2] + hi) - x0, p.xf.y(k[3] + hi) - y0 };
                    if (r[2] <= 0 or r[3] <= 0) return;
                    var q = quad(r, p.xf.clip, if (col.fill) |f| colorF(f) else .{ 0, 0, 0, 0 });
                    if (has_out) {
                        const bw: f32 = @max(1, @round(@as(f32, @floatCast(col.width * s))));
                        q.border = .{ bw, bw, bw, bw };
                        q.border_color = colorF(col.outline.?);
                    }
                    if (circle) {
                        const rad = @min(r[2], r[3]) / 2;
                        q.radii = .{ rad, rad, rad, rad };
                    }
                    if (col.fill == null and !has_out) return;
                    try p.add(q);
                    return;
                }
                // An ellipse.
                var sh: path.Shape = .{};
                defer sh.deinit(p.gpa);
                const cx = p.xf.x((k[0] + k[2]) / 2);
                const cy = p.xf.y((k[1] + k[3]) / 2);
                const rx: f32 = @floatCast((k[2] - k[0]) / 2 * s);
                const ry: f32 = @floatCast((k[3] - k[1]) / 2 * s);
                if (col.fill) |f| {
                    try sh.ellipse(p.gpa, cx, cy, rx, ry);
                    try p.fillShape(&sh, f, col.fill_mask);
                }
                if (has_out) {
                    var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                    defer pts.deinit(p.gpa);
                    try items.arcPoints(p.gpa, &pts, halfCorners(k, odd), 0, 360, s, s, p.xf.ox * s, p.xf.oy * s);
                    _ = pts.pop();
                    try p.stroke(pts.items, col, .butt, .round, true);
                }
            },
            .arc => {
                if (c.len < 4) return;
                const k = pixelCorners(c);
                var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                defer pts.deinit(p.gpa);
                // The fill covers the box, and a stroke of an odd width
                // lies half a pixel in, on the pixels of the box edge, as
                // in Tk: the fill and the outline share the same pixels.
                try p.arcPath(&pts, k, it, false);
                if (it.attr.arc_style != .arc) if (col.fill) |f| {
                    var sh: path.Shape = .{};
                    defer sh.deinit(p.gpa);
                    try sh.contour(p.gpa, pts.items);
                    try p.fillShape(&sh, f, col.fill_mask);
                };
                if (odd) try p.arcPath(&pts, k, it, true);
                try p.stroke(pts.items, col, .butt, .miter, it.attr.arc_style != .arc);
            },
            .line, .polygon => {
                if (c.len < 4) return;
                var cs = c;
                var tmp: std.ArrayListUnmanaged(f64) = .empty;
                defer tmp.deinit(p.gpa);
                var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                defer pts.deinit(p.gpa);
                const lcol: Colors = if (it.type == .line) .{ .fill = null, .outline = col.fill, .width = col.width, .dash = col.dash, .outline_mask = col.fill_mask } else col;
                // The arrowheads shorten the line.
                var heads: [2]?items.ArrowPoly = .{ null, null };
                if (it.type == .line and it.attr.arrow != .none) {
                    try tmp.appendSlice(p.gpa, c);
                    const n = c.len;
                    const sh = it.attr.arrow_shape;
                    if (it.attr.arrow == .first or it.attr.arrow == .both) {
                        heads[0] = items.arrowPoly(c[0], c[1], c[2], c[3], sh, col.width);
                        tmp.items[0] = heads[0].?.neck.x;
                        tmp.items[1] = heads[0].?.neck.y;
                    }
                    if (it.attr.arrow == .last or it.attr.arrow == .both) {
                        heads[1] = items.arrowPoly(c[n - 2], c[n - 1], c[n - 4], c[n - 3], sh, col.width);
                        tmp.items[n - 2] = heads[1].?.neck.x;
                        tmp.items[n - 1] = heads[1].?.neck.y;
                    }
                    cs = tmp.items;
                }
                if (it.attr.smooth != .none and cs.len >= 6) {
                    var sm: std.ArrayListUnmanaged([2]f64) = .empty;
                    defer sm.deinit(p.gpa);
                    try items.smoothPoints(p.gpa, &sm, cs, it.attr.spline_steps, it.attr.smooth == .raw, it.type == .polygon);
                    const half: f64 = if (it.type == .line and odd) 0.5 else 0;
                    for (sm.items) |q| try pts.append(p.gpa, .{ .x = p.xf.x(q[0] + half), .y = p.xf.y(q[1] + half) });
                } else {
                    try p.points(cs, it.type == .line and odd, &pts);
                    // A butt end of an odd stroke keeps the half pixel only
                    // across the line, so that the end is on a pixel edge,
                    // as Tk ends a line from 20 to 100 at pixel 99.
                    if (it.type == .line and odd and it.attr.cap == .butt and pts.items.len >= 2) {
                        const h: f32 = @floatCast(0.5 * p.xf.s);
                        const q = pts.items;
                        if (heads[0] == null) unshiftEnd(&q[0], q[1], h);
                        if (heads[1] == null) unshiftEnd(&q[q.len - 1], q[q.len - 2], h);
                    }
                }
                if (it.type == .polygon) {
                    if (col.fill) |f| {
                        var sh: path.Shape = .{};
                        defer sh.deinit(p.gpa);
                        try sh.contour(p.gpa, pts.items);
                        try p.fillShape(&sh, f, col.fill_mask);
                    }
                    if (col.outline != null and col.width > 0) {
                        var opts: std.ArrayListUnmanaged(path.Pt) = .empty;
                        defer opts.deinit(p.gpa);
                        if (it.attr.smooth != .none) try opts.appendSlice(p.gpa, pts.items) else try p.points(cs, odd, &opts);
                        try p.stroke(opts.items, col, .butt, it.attr.join, true);
                    }
                    return;
                }
                try p.stroke(pts.items, lcol, it.attr.cap, it.attr.join, false);
                if (lcol.outline) |f| for (heads) |hd| if (hd) |h| {
                    var sh: path.Shape = .{};
                    defer sh.deinit(p.gpa);
                    var hp: [5]path.Pt = undefined;
                    // The head lies on the pixels of the line, as the line does.
                    const hh: f64 = if (odd) 0.5 else 0;
                    for (0..5) |i| hp[i] = .{ .x = p.xf.x(h.poly[i].x + hh), .y = p.xf.y(h.poly[i].y + hh) };
                    try sh.contour(p.gpa, &hp);
                    try p.fillShape(&sh, f, lcol.outline_mask);
                };
            },
            .text => try p.text(it, col),
            .image => {
                const name = imageName(w, it);
                const ph = w.app.images.find(name) orelse return;
                if (c.len < 2) return;
                // The item has the logical size of the photo. A photo of
                // a density above 1 draws each pixel as a part of a
                // logical pixel, so it reaches a screen of that scale 1:1.
                const o = items.anchorPixel(it.attr.anchor, c[0], c[1], @floatFromInt(ph.logicalWidth()), @floatFromInt(ph.logicalHeight()));
                const key = std.hash.Wyhash.hash(ph.version, ph.name) ^ (@as(u64, @intFromPtr(ph)) << 1) ^ (@as(u64, ph.density) << 56);
                const qs = try p.pixQuads(key, ph.width, ph.height, ph.density, PixSrc{ .photo = ph });
                try p.blit(qs, o);
            },
            .bitmap => {
                const name = bitmapName(w, it);
                const bm = findBitmap(w.app, name) orelse return;
                if (c.len < 2) return;
                const a = &it.attr;
                const st = effState(w, it);
                const active = st == .normal and dataOf(w).current == it;
                var fgc = if (it.fill_theme) p.fg else a.foreground orelse p.fg;
                var bgc = a.background;
                if (st == .disabled) {
                    if (a.disabled_foreground) |x| fgc = x;
                    if (a.disabled_background) |x| bgc = x;
                } else if (active) {
                    if (a.active_foreground) |x| fgc = x;
                    if (a.active_background) |x| bgc = x;
                }
                const o = items.anchorPixel(a.anchor, c[0], c[1], @floatFromInt(bm.w), @floatFromInt(bm.h));
                const bgk: geom.Color = bgc orelse .{ .r = 0, .g = 0, .b = 0, .a = 0 };
                const seed = @as(u64, fgc.r) | @as(u64, fgc.g) << 8 | @as(u64, fgc.b) << 16 | @as(u64, fgc.a) << 24 | @as(u64, bgk.r) << 32 | @as(u64, bgk.g) << 40 | @as(u64, bgk.b) << 48 | @as(u64, bgk.a) << 56;
                const key = std.hash.Wyhash.hash(seed, bm.name);
                const qs = try p.pixQuads(key, bm.w, bm.h, 1, PixSrc{ .bits = .{ .bm = bm, .fg = fgc, .bg = bgc } });
                try p.blit(qs, o);
            },
            .window => {},
        }
    }

    const PixSrc = union(enum) {
        photo: *const image_mod.Photo,
        bits: struct { bm: *const bitmaps.Bitmap, fg: geom.Color, bg: ?geom.Color },

        fn at(src: PixSrc, x: u32, y: u32) [4]u8 {
            switch (src) {
                .photo => |ph| {
                    const o = (@as(usize, y) * ph.width + x) * 4;
                    return ph.pixels[o..][0..4].*;
                },
                .bits => |b| {
                    const stride = (b.bm.w + 7) / 8;
                    const bits = b.bm.bits[y * stride + x / 8];
                    const on = (bits >> @intCast(x % 8)) & 1 == 1;
                    if (on) return .{ b.fg.r, b.fg.g, b.fg.b, b.fg.a };
                    const bg = b.bg orelse return .{ 0, 0, 0, 0 };
                    return .{ bg.r, bg.g, bg.b, bg.a };
                },
            }
        }
    };

    /// The quads of an image at the origin, from the cache: one for each run of equal pixels in a row.
    /// `density` is the count of source pixels in one logical pixel along
    /// each side.
    fn pixQuads(p: *Painter, key: u64, wd: u32, ht: u32, density: u8, src: PixSrc) ![]const scene.Quad {
        const d = dataOf(p.w);
        const scale: f32 = @floatCast(p.xf.s);
        const s: f32 = scale / @as(f32, @floatFromInt(density));
        for (d.pix_cache.items) |pc| if (pc.key == key and pc.scale == scale) return pc.quads;
        if (d.pix_cache.items.len > 64) freePix(p.gpa, d);
        var out: std.ArrayListUnmanaged(scene.Quad) = .empty;
        errdefer out.deinit(p.gpa);
        var y: u32 = 0;
        while (y < ht) : (y += 1) {
            var x: u32 = 0;
            while (x < wd) {
                const px = src.at(x, y);
                var e = x + 1;
                while (e < wd and std.mem.eql(u8, &src.at(e, y), &px)) e += 1;
                if (px[3] > 0) {
                    const f: [4]f32 = .{ @as(f32, @floatFromInt(px[0])) / 255, @as(f32, @floatFromInt(px[1])) / 255, @as(f32, @floatFromInt(px[2])) / 255, @as(f32, @floatFromInt(px[3])) / 255 };
                    try out.append(p.gpa, quad(.{ @as(f32, @floatFromInt(x)) * s, @as(f32, @floatFromInt(y)) * s, @as(f32, @floatFromInt(e - x)) * s, s }, .{ 0, 0, 0, 0 }, f));
                }
                x = e;
            }
        }
        const qs = try out.toOwnedSlice(p.gpa);
        try d.pix_cache.append(p.gpa, .{ .key = key, .scale = scale, .quads = qs });
        return qs;
    }

    fn blit(p: *Painter, qs: []const scene.Quad, o: [2]f64) !void {
        const dx = @round(p.xf.x(o[0]));
        const dy = @round(p.xf.y(o[1]));
        for (qs) |q0| {
            var q = q0;
            q.rect[0] += dx;
            q.rect[1] += dy;
            q.clip = p.xf.clip;
            try p.add(q);
        }
    }

    /// A text item at an angle (`-angle`). The glyph quads of the atlas
    /// cannot turn, so each glyph image is read back under the turn: each
    /// device pixel of the turned box of the glyph samples the level image,
    /// and the pixels of one coverage in a row make one quad. The selection,
    /// the underline, and the insert cursor are turned boxes.
    fn turnedText(p: *Painter, it: *ItemT, col: Colors) !void {
        const w = p.w;
        const app = w.app;
        const scale: f32 = @floatCast(p.xf.s);
        const tc = try textLayout(w, it, scale);
        _ = itemBox(w, it);
        const e = it.extent;
        const color = col.fill orelse return;
        const d = dataOf(w);
        const t = Turn.of(p, it);
        const lh: f64 = @floatFromInt(tc.line_h);
        const mask = if (col.fill_mask) |m| p.deviceMask(m) else null;
        for (tc.runs, 0..) |*run, li| {
            const lx = e[0] + lineShift(it, tc, li);
            const top = e[1] + lh * @as(f64, @floatFromInt(li));
            const base = top + @as(f64, @floatFromInt(tc.ascent));
            const line = tc.lines[li];
            const start = tc.starts[li];
            if (d.sel_item == it) {
                const a0 = byteOf(it.attr.text, d.sel_first);
                const a1 = byteOf(it.attr.text, d.sel_last);
                const s0 = std.math.clamp(@as(isize, @intCast(a0)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                const s1 = std.math.clamp(@as(isize, @intCast(a1)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                if (s1 > s0) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, @intCast(s0)))) / scale;
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @intCast(s1)))) / scale;
                    const sb = options.get(w, "-selectbackground");
                    const sel_bg = if (sb.set and sb.value == .color) sb.value.color else app.styles.compute(w, "selection", &w.style, app.env).background;
                    try p.turnedBox(t, lx + x0, top, x1 - x0, lh, sel_bg, null);
                }
            }
            const ox: f64 = p.xf.x(lx);
            const oy: f64 = p.xf.y(base);
            for (run.glyphs) |g| {
                var font = run.font;
                var k = g.face;
                while (k > 0) : (k -= 1) font = font.fallback orelse break;
                const gx = ox + g.x;
                const whole = @floor(gx);
                const bm = atlas_mod.Atlas.glyphBitmap(p.gpa, font, g.id, @floatCast(gx - whole)) catch continue;
                defer bm.deinit(p.gpa);
                if (bm.width == 0 or bm.height == 0) continue;
                // The level image: its top-left device point and its size.
                const ix = whole + @as(f64, @floatFromInt(bm.left));
                const iy = @round(oy) + g.y + @as(f64, @floatFromInt(bm.top));
                try p.turnedImage(t, bm, ix, iy, color, mask);
            }
            if (items.underlineChar(&it.attr)) |uc| {
                const ub = byteOf(it.attr.text, uc);
                if (ub >= start and ub < start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ub - start))) / scale;
                    const nb = byteOf(it.attr.text, uc + 1);
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @min(nb - start, line.len)))) / scale;
                    try p.turnedBox(t, lx + x0, base + 1, @max(x1 - x0, 1), @max(1, 1 / p.xf.s), color, col.fill_mask);
                }
            }
            if (d.focus_item == it and w.state.focus) {
                const ib = byteOf(it.attr.text, it.insert);
                if (ib >= start and ib <= start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ib - start))) / scale;
                    const iw: f64 = @floatFromInt(@max(optInt(w, "-insertwidth"), 1));
                    const ib_c = options.get(w, "-insertbackground");
                    const icol = if (ib_c.set and ib_c.value == .color) ib_c.value.color else p.fg;
                    try p.turnedBox(t, lx + x0 - iw / 2, top, iw, lh, icol, null);
                }
            }
        }
    }

    /// A box of the level text, in canvas points, turned.
    fn turnedBox(p: *Painter, t: Turn, x: f64, y: f64, wd: f64, ht: f64, c: geom.Color, mask: ?path.Mask) !void {
        const x0: f64 = p.xf.x(x);
        const y0: f64 = p.xf.y(y);
        const x1 = x0 + wd * p.xf.s;
        const y1 = y0 + ht * p.xf.s;
        var sh: path.Shape = .{};
        defer sh.deinit(p.gpa);
        try sh.contour(p.gpa, &.{ t.to(x0, y0), t.to(x1, y0), t.to(x1, y1), t.to(x0, y1) });
        try p.fillShape(&sh, c, mask);
    }

    /// The coverage image `bm` at the device point (ix, iy) of the level
    /// text, turned: each device pixel of the turned box samples the image
    /// at its center (bilinear), and a run of pixels of one coverage in a
    /// row is one quad.
    fn turnedImage(p: *Painter, t: Turn, bm: raster.Bitmap, ix: f64, iy: f64, c: geom.Color, mask: ?path.Mask) !void {
        const bw: f64 = @floatFromInt(bm.width);
        const bh: f64 = @floatFromInt(bm.height);
        var x0: f64 = std.math.inf(f64);
        var y0: f64 = std.math.inf(f64);
        var x1: f64 = -std.math.inf(f64);
        var y1: f64 = -std.math.inf(f64);
        for ([_][2]f64{ .{ ix, iy }, .{ ix + bw, iy }, .{ ix + bw, iy + bh }, .{ ix, iy + bh } }) |k| {
            const q = t.to(k[0], k[1]);
            x0 = @min(x0, q.x);
            y0 = @min(y0, q.y);
            x1 = @max(x1, q.x);
            y1 = @max(y1, q.y);
        }
        const clip = p.xf.clip;
        const cx0 = @max(@floor(x0), clip[0]);
        const cy0 = @max(@floor(y0), clip[1]);
        const cx1 = @min(@ceil(x1), clip[0] + clip[2]);
        const cy1 = @min(@ceil(y1), clip[1] + clip[3]);
        if (!(cx1 > cx0 and cy1 > cy0)) return;
        const base = colorF(c);
        var py = cy0;
        while (py < cy1) : (py += 1) {
            var run_x: f64 = cx0;
            var run_a: u8 = 0;
            var px = cx0;
            while (px <= cx1) : (px += 1) {
                var a: u8 = 0;
                if (px < cx1) {
                    const q = t.back(px + 0.5, py + 0.5);
                    a = sample(bm, q[0] - ix - 0.5, q[1] - iy - 0.5);
                    // 32 steps of coverage, so a run can be long.
                    a = a & 0xf8;
                    if (mask) |m| if (!m.on(@intFromFloat(px), @intFromFloat(py))) {
                        a = 0;
                    };
                }
                if (a != run_a or px >= cx1) {
                    if (run_a != 0 and px > run_x) {
                        var f = base;
                        f[3] *= @as(f32, @floatFromInt(run_a)) / 248;
                        try p.add(quad(.{ @floatCast(run_x), @floatCast(py), @floatCast(px - run_x), 1 }, clip, f));
                    }
                    run_x = px;
                    run_a = a;
                }
            }
        }
    }

    fn text(p: *Painter, it: *ItemT, col: Colors) !void {
        const w = p.w;
        const app = w.app;
        const c = it.coords.items;
        if (c.len < 2) return;
        if (it.attr.angle != 0) return p.turnedText(it, col);
        const scale: f32 = @floatCast(p.xf.s);
        const tc = try textLayout(w, it, scale);
        _ = itemBox(w, it);
        const e = it.extent;
        const color = col.fill orelse return;
        const d = dataOf(w);
        const lh: f64 = @floatFromInt(tc.line_h);
        for (tc.runs, 0..) |*run, li| {
            const lx = e[0] + lineShift(it, tc, li);
            const top = e[1] + lh * @as(f64, @floatFromInt(li));
            const base = top + @as(f64, @floatFromInt(tc.ascent));
            // The builder adds its offset, so the position is in logical pixels of the widget.
            const bx = num.pxRound(lx + p.xf.ox - @as(f64, @floatFromInt(p.b.off.x)));
            const by = num.pxRound(base + p.xf.oy - @as(f64, @floatFromInt(p.b.off.y)));
            const line = tc.lines[li];
            const start = tc.starts[li];
            // The selection, behind the text.
            if (d.sel_item == it) {
                const a0 = byteOf(it.attr.text, d.sel_first);
                const a1 = byteOf(it.attr.text, d.sel_last);
                const s0 = std.math.clamp(@as(isize, @intCast(a0)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                const s1 = std.math.clamp(@as(isize, @intCast(a1)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                if (s1 > s0) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, @intCast(s0)))) / scale;
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @intCast(s1)))) / scale;
                    const sb = options.get(w, "-selectbackground");
                    const sel_bg = if (sb.set and sb.value == .color) sb.value.color else app.styles.compute(w, "selection", &w.style, app.env).background;
                    try p.add(quad(.{ p.xf.x(lx + x0), p.xf.y(top), @floatCast((x1 - x0) * p.xf.s), @floatCast(lh * p.xf.s) }, p.xf.clip, colorF(sel_bg)));
                }
            }
            p.b.pushClip(.{ .x = -100000, .y = -100000, .w = 200000, .h = 200000 });
            p.b.clip = p.xf.clip;
            const glyphs_at = p.b.scene.quads.items.len;
            try p.b.text(&app.atlas, run, bx, by, color);
            if (col.fill_mask) |m| try p.stippleGlyphs(glyphs_at, p.deviceMask(m));
            p.b.popClip();
            if (items.underlineChar(&it.attr)) |uc| {
                const ub = byteOf(it.attr.text, uc);
                if (ub >= start and ub < start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ub - start))) / scale;
                    const nb = byteOf(it.attr.text, uc + 1);
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @min(nb - start, line.len)))) / scale;
                    const ur: [4]f32 = .{ p.xf.x(lx + x0), p.xf.y(base + 1), @floatCast(@max(x1 - x0, 1) * p.xf.s), @floatCast(@max(p.xf.s, 1)) };
                    if (col.fill_mask != null) {
                        // The underline keeps the stipple of the text, as in Tk.
                        var sh: path.Shape = .{};
                        defer sh.deinit(p.gpa);
                        try sh.contour(p.gpa, &.{ .{ .x = ur[0], .y = ur[1] }, .{ .x = ur[0] + ur[2], .y = ur[1] }, .{ .x = ur[0] + ur[2], .y = ur[1] + ur[3] }, .{ .x = ur[0], .y = ur[1] + ur[3] } });
                        try p.fillShape(&sh, color, col.fill_mask);
                    } else try p.add(quad(ur, p.xf.clip, colorF(color)));
                }
            }
            // The insert cursor of the focus item, while the canvas has the focus.
            if (d.focus_item == it and w.state.focus) {
                const ib = byteOf(it.attr.text, it.insert);
                if (ib >= start and ib <= start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ib - start))) / scale;
                    const iw: f64 = @floatFromInt(@max(optInt(w, "-insertwidth"), 1));
                    const ib_c = options.get(w, "-insertbackground");
                    const icol = if (ib_c.set and ib_c.value == .color) ib_c.value.color else p.fg;
                    try p.add(quad(.{ p.xf.x(lx + x0 - iw / 2), p.xf.y(top), @floatCast(iw * p.xf.s), @floatCast(lh * p.xf.s) }, p.xf.clip, colorF(icol)));
                }
            }
        }
    }
};

// ---- Text at an angle ----

/// The state of a text item at an angle while it paints: the anchor in
/// device pixels and the turn.
const Turn = struct {
    px: f64,
    py: f64,
    cs: f64,
    sn: f64,

    fn of(p: *const Painter, it: *const ItemT) Turn {
        const c = it.coords.items;
        const r = std.math.degreesToRadians(it.attr.angle);
        return .{ .px = p.xf.x(c[0]), .py = p.xf.y(c[1]), .cs = @cos(r), .sn = @sin(r) };
    }

    /// A device point of the level text, turned.
    fn to(t: Turn, x: f64, y: f64) path.Pt {
        const dx = x - t.px;
        const dy = y - t.py;
        return .{ .x = @floatCast(t.px + dx * t.cs + dy * t.sn), .y = @floatCast(t.py - dx * t.sn + dy * t.cs) };
    }

    /// A device point of the screen, turned back to the level text.
    fn back(t: Turn, x: f64, y: f64) [2]f64 {
        const dx = x - t.px;
        const dy = y - t.py;
        return .{ t.px + dx * t.cs - dy * t.sn, t.py + dx * t.sn + dy * t.cs };
    }
};

// ---- The canvas into a photo ----

/// `PATHNAME image IMAGENAME ?SUBSAMPLE? ?ZOOM?` of Tk 9: draws the items
/// into a photo. The region is the scroll region, both ends counted, as
/// the canvas-23 tests of Tk 9.1 record (`0 0 9 9` gives 10 by 10), or
/// else the size of the widget from 0,0. The background is the color of
/// the canvas. A subsample keeps each Nth pixel, and a zoom repeats each
/// pixel N times. The CPU renderer draws at one pixel for each point.
fn toPhoto(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1 or args.len > 3) return it.fail("wrong # args: should be \"{s} image imagename ?subsample? ?zoom?\"", .{w.path});
    const app = w.app;
    const name = try it.str(args[0]);
    const photo = app.images.find(name) orelse return it.fail("image \"{s}\" doesn't exist", .{name});
    const sub_n: i64 = if (args.len >= 2) try factor(it, args[1], false) else 1;
    const zoom_n: i64 = if (args.len >= 3) try factor(it, args[2], true) else 1;
    if (sub_n == 0) return it.fail("subsample cannot be zero", .{});
    // As in Tk, a negative subsample and a zoom below 1 give an empty photo.
    const sub: u32 = @intCast(@max(sub_n, 1));
    const zoom: u32 = @intCast(@max(zoom_n, 1));
    const empty = sub_n < 0 or zoom_n < 1;
    const d = dataOf(w);
    var x0: f64 = 0;
    var y0: f64 = 0;
    // A canvas with no place yet in its parent has the size it asks for.
    const placed = w.geom.w > 1 or w.geom.h > 1;
    if (!placed) {
        app.ensureStyle(w);
        @import("../layout.zig").measureNow(w);
    }
    var wd: u32 = @intCast(std.math.clamp(if (placed) w.geom.w else w.req.w, 1, 8192));
    var ht: u32 = @intCast(std.math.clamp(if (placed) w.geom.h else w.req.h, 1, 8192));
    if (d.region) |r| {
        x0 = r[0];
        y0 = r[1];
        wd = @intFromFloat(std.math.clamp(@floor(r[2] - r[0]) + 1, 1, 8192));
        ht = @intFromFloat(std.math.clamp(@floor(r[3] - r[1]) + 1, 1, 8192));
    }
    const gpa = app.gpa;
    var sc: scene.Scene = .{};
    defer sc.deinit(gpa);
    sc.reset(wd, ht);
    const st = anim.shown(app, w);
    sc.clear = colorF(st.background);
    var b = scene.Builder.init(gpa, &sc, 1);
    var pt: Painter = .{ .w = w, .b = &b, .xf = .{ .ox = -x0, .oy = -y0, .s = 1, .clip = b.clip }, .fg = st.color, .gpa = gpa };
    for (d.list.items) |item| {
        if (effState(w, item) == .hidden) continue;
        _ = itemBox(w, item) orelse continue;
        pt.item(item) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return it.fail("cannot draw the canvas: {s}", .{@errorName(e)});
        };
    }
    var full: @import("../render/renderer.zig").Image = .{ .width = wd, .height = ht, .pixels = try gpa.alloc(u8, @as(usize, wd) * ht * 4) };
    defer gpa.free(full.pixels);
    @import("../render/cpu.zig").render(&sc, &app.atlas, &full);
    // The subsample and the zoom: each Nth pixel, so a part of N
    // pixels at the end drops, as in Tk.
    const ow = if (empty) 0 else wd / sub * zoom;
    const oh = if (empty) 0 else ht / sub * zoom;
    const out = try gpa.alloc(u8, @as(usize, ow) * oh * 4);
    defer gpa.free(out);
    for (0..oh) |oy| {
        const sy = oy / zoom * sub;
        for (0..ow) |ox| {
            const sx = ox / zoom * sub;
            @memcpy(out[(oy * ow + ox) * 4 ..][0..4], full.pixels[(sy * wd + sx) * 4 ..][0..4]);
        }
    }
    const image = @import("../image.zig");
    try image.setSize(app, photo, ow, oh);
    if (ow == 0 or oh == 0) return Value.empty;
    try image.putBlock(app, photo, .{ .pixels = out.ptr, .width = @intCast(ow), .height = @intCast(oh), .pitch = @intCast(ow * 4), .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } }, 0, 0, @intCast(ow), @intCast(oh), false);
    return Value.empty;
}

/// A subsample or a zoom: an integer. A zoom above 64 is an error, so
/// that a script cannot ask for a photo of gigabytes; Tk has no limit.
fn factor(it: *ztcl.Interp, v: Value, zoom: bool) ztcl.Error!i64 {
    const text = try it.str(v);
    const n = std.fmt.parseInt(i32, std.mem.trim(u8, text, " \t"), 10) catch return it.fail("expected integer but got \"{s}\"", .{text});
    if (zoom and n > 64) return it.fail("bad zoom \"{s}\": must be at most 64", .{text});
    return n;
}

// ---- For postscript.zig ----

/// The canvas point at the top-left corner of the window.
pub fn viewOrigin(w: *Widget) [2]f64 {
    return origin(w);
}

/// The color of the theme for the default black of Tk.
pub fn foreground(w: *Widget) geom.Color {
    return anim.shown(w.app, w).color;
}

/// The items, bottom first.
pub fn itemList(w: *Widget) []const *ItemT {
    return dataOf(w).list.items;
}

/// The colors and the width of an item, after its state.
pub fn itemColors(w: *Widget, item: *const ItemT, fg: geom.Color) Colors {
    return colorsOf(w, item, fg);
}

/// The text that the script gave an option of an item, or null.
pub fn optionText(item: *const ItemT, name: []const u8) ?[]const u8 {
    for (items.optsOf(item.type), 0..) |o, i| if (std.mem.eql(u8, o.name, name)) return item.vals[i];
    return null;
}

pub fn imageNameOf(w: *const Widget, item: *const ItemT) []const u8 {
    return imageName(w, item);
}

pub fn bitmapOf(w: *const Widget, item: *const ItemT) ?*const bitmaps.Bitmap {
    return findBitmap(w.app, bitmapName(w, item));
}

pub fn itemFontDesc(w: *Widget, item: *const ItemT) font_mod.FontDesc {
    return itemFont(w, item);
}

/// A line of a text item, in canvas units: its text, its left edge, its
/// width in the layout of ztk, and its base line.
pub const TextLine = struct { text: []const u8, x: f64, width: f64, baseline: f64 };

/// The lines of a text item at scale 1, in the arena of the interpreter.
pub fn textLines(w: *Widget, item: *ItemT) !struct { lines: []TextLine } {
    const tc = try textLayout(w, item, 1);
    _ = itemBox(w, item);
    const e = item.extent;
    const lh: f64 = @floatFromInt(tc.line_h);
    const out = try w.app.it.alloc().alloc(TextLine, tc.runs.len);
    for (tc.runs, 0..) |run, li| {
        out[li] = .{
            .text = tc.lines[li],
            .x = e[0] + lineShift(item, tc, li),
            .width = @as(f64, @floatFromInt(run.width)) / tc.scale,
            .baseline = e[1] + lh * @as(f64, @floatFromInt(li)) + @as(f64, @floatFromInt(tc.ascent)),
        };
    }
    return .{ .lines = out };
}

fn paintCanvas(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const d = dataOf(w);
    syncViews(w);
    reportViews(w, false);
    const i = inset(w);
    const content: geom.Rect = .{ .x = i, .y = i, .w = w.geom.w - 2 * i, .h = w.geom.h - 2 * i };
    if (content.w <= 0 or content.h <= 0) return;
    const o = shownOrigin(w);
    const first_quad = b.scene.quads.items.len;
    b.pushClip(content);
    defer b.popClip();
    const s: f64 = b.scale;
    // The origin rounds to a whole device pixel, so a scroll does not blur the items.
    const ox = @round((-o[0] + @as(f64, @floatFromInt(b.off.x))) * s) / s;
    const oy = @round((-o[1] + @as(f64, @floatFromInt(b.off.y))) * s) / s;
    var pt: Painter = .{ .w = w, .b = b, .xf = .{ .ox = ox, .oy = oy, .s = s, .clip = b.clip }, .fg = st.color, .gpa = app.gpa };
    // The visible part of the canvas, in canvas points.
    const vx0 = o[0] + @as(f64, @floatFromInt(i));
    const vy0 = o[1] + @as(f64, @floatFromInt(i));
    const vx1 = vx0 + @as(f64, @floatFromInt(content.w));
    const vy1 = vy0 + @as(f64, @floatFromInt(content.h));
    const fr = app.anim_frame;
    const now = if (fr) |f| f.time_us else 0;
    const can_anim = fr != null and app.paint_override == null and !app.part_end and app.part_move != .blocked and !anim.reduced(app);
    for (d.list.items) |item| {
        if (effState(w, item) == .hidden) continue;
        const bx = itemBox(w, item) orelse continue;
        if (@as(f64, @floatFromInt(bx[2])) < vx0 or @as(f64, @floatFromInt(bx[0])) > vx1 or @as(f64, @floatFromInt(bx[3])) < vy0 or @as(f64, @floatFromInt(bx[1])) > vy1) continue;
        if (can_anim) if (findItemAnim(app, w, item.id)) |ia| {
            if (try paintAnimated(&pt, item, ia, now)) continue;
        };
        try pt.item(item);
    }
    if (d.windows > 0 and (d.vx.moving or d.vy.moving)) w.dirty.layout = true;
    // The items in the window differ at the start and at the end of a smooth
    // scroll, so the canvas paints once and the UI thread moves the view.
    if (app.part_move != .blocked) app.part_move = .mixed;
    try scroll.paintDrag(w, b, &d.vx, first_quad, 0);
    try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
}

// ---- Item animations ----

const Track = struct {
    /// The option index, or null for the coordinates.
    opt: ?usize,
    color: bool,
    from: []f64,
    to: []f64,
};

pub const ItemAnim = struct {
    id: u32,
    canvas: *Widget,
    item: u32,
    tracks: []Track,
    start_us: i64,
    duration_ms: u32,
    delay_ms: u32,
    timing: easing.Timing,
    repeat: u32,
    paused_at: ?i64 = null,
    command: []u8 = &.{},

    pub fn deinit(a: *ItemAnim, gpa: std.mem.Allocator) void {
        for (a.tracks) |t| {
            gpa.free(t.from);
            gpa.free(t.to);
        }
        gpa.free(a.tracks);
        gpa.free(a.command);
    }

    pub fn lenUs(a: *const ItemAnim) i64 {
        const d: i64 = switch (a.timing) {
            .spring => |p| @intFromFloat(easing.springDuration(p) * 1_000_000),
            else => @as(i64, a.duration_ms) * 1000,
        };
        return @max(d, 1);
    }

    /// The eased progress at a time, and whether the animation ended.
    pub fn progress(a: *const ItemAnim, app: *App, now_us: i64) struct { p: f32, done: bool, started: bool } {
        if (anim.reduced(app)) return .{ .p = 1, .done = true, .started = true };
        const since = now_us - a.start_us - @as(i64, a.delay_ms) * 1000;
        if (since < 0) return .{ .p = 0, .done = false, .started = false };
        const len = a.lenUs();
        const runs = @divFloor(since, len);
        if (a.repeat != 0 and runs >= a.repeat) return .{ .p = 1, .done = true, .started = true };
        return .{ .p = a.timing.eval(@as(f32, @floatFromInt(since - runs * len)) / @as(f32, @floatFromInt(len))), .done = false, .started = true };
    }
};

fn findItemAnim(app: *App, w: *Widget, id: u32) ?*ItemAnim {
    for (app.opt_anims.items.items) |*a| if (a.canvas == w and a.item == id and a.paused_at == null) return a;
    return null;
}

fn dropAnims(app: *App, w: *Widget) void {
    var i: usize = 0;
    const l = &app.opt_anims.items;
    while (i < l.items.len) {
        if (l.items[i].canvas == w) {
            l.items[i].deinit(app.gpa);
            _ = l.orderedRemove(i);
        } else i += 1;
    }
}

fn colorVals(c: geom.Color) [4]f64 {
    return .{ @floatFromInt(c.r), @floatFromInt(c.g), @floatFromInt(c.b), @floatFromInt(c.a) };
}

fn byte(v: f64) u8 {
    return @intFromFloat(std.math.clamp(@round(v), 0, 255));
}

/// Writes the values of the tracks at a progress into the item. Returns
/// true when a value changed, so the same time gives no new frame.
fn applyTracks(w: *Widget, item: *ItemT, tracks: []const Track, p: f32) bool {
    const gpa = w.app.gpa;
    var moved = false;
    for (tracks) |tr| {
        if (tr.opt == null) {
            if (item.coords.items.len != tr.to.len) continue;
            for (item.coords.items, tr.from, tr.to) |*c, f, t| {
                const v = f + (t - f) * p;
                if (c.* != v) moved = true;
                c.* = v;
            }
            continue;
        }
        const k = tr.opt.?;
        var buf: [64]u8 = undefined;
        const text = if (tr.color) blk: {
            var v: [4]f64 = undefined;
            for (&v, tr.from, tr.to) |*x, f, t| x.* = f + (t - f) * p;
            const col: geom.Color = .{ .r = byte(v[0]), .g = byte(v[1]), .b = byte(v[2]), .a = byte(v[3]) };
            var cb: [9]u8 = undefined;
            break :blk std.fmt.bufPrint(&buf, "{s}", .{col.formatTkAlpha(&cb)}) catch continue;
        } else std.fmt.bufPrint(&buf, "{d}", .{tr.from[0] + (tr.to[0] - tr.from[0]) * p}) catch continue;
        if (item.vals[k]) |s| if (std.mem.eql(u8, s, text)) continue;
        const copy = gpa.dupe(u8, text) catch continue;
        if (item.vals[k]) |s| gpa.free(s);
        item.vals[k] = copy;
        moved = true;
    }
    if (moved) reparse(w, item);
    return moved;
}

/// Moves each item animation to a time. Returns true when one still runs.
pub fn tickAnims(app: *App, now_us: i64) bool {
    var running = false;
    var i: usize = 0;
    const l = &app.opt_anims.items;
    while (i < l.items.len) {
        const a = &l.items[i];
        const w = a.canvas;
        const item = if (w.alive()) dataOf(w).ids.get(a.item) else null;
        if (item == null) {
            a.deinit(app.gpa);
            _ = l.orderedRemove(i);
            continue;
        }
        if (a.paused_at != null) {
            i += 1;
            continue;
        }
        const pr = a.progress(app, now_us);
        if (pr.started or pr.done) {
            if (applyTracks(w, item.?, a.tracks, pr.p)) touch(w, item.?);
        }
        if (pr.done) {
            if (a.command.len > 0) _ = app.loop.addIdle(a.command) catch {};
            a.deinit(app.gpa);
            _ = l.orderedRemove(i);
            continue;
        }
        running = true;
        i += 1;
    }
    return running;
}

/// Paints an item now and at the end of its animation, and gives the
/// render thread both sets. Returns false, with no quad added, when the
/// two paints differ in their count of quads.
fn paintAnimated(p: *Painter, item: *ItemT, a: *ItemAnim, now_us: i64) !bool {
    const app = p.w.app;
    const fr = app.anim_frame orelse return false;
    const pr = a.progress(app, now_us);
    if (pr.done or !pr.started or @abs(1 - pr.p) < 1e-3) return false;
    const quads = &p.b.scene.quads;
    const at = quads.items.len;
    try p.item(item);
    const n = quads.items.len - at;
    if (n == 0) return true;
    // The paint at the end: the item with the end values, then its own values again.
    const gpa = app.gpa;
    const saved_coords = try gpa.dupe(f64, item.coords.items);
    defer gpa.free(saved_coords);
    const saved_vals = try gpa.alloc(?[]u8, item.vals.len);
    defer gpa.free(saved_vals);
    for (item.vals, saved_vals) |v, *s| s.* = if (v) |x| try gpa.dupe(u8, x) else null;
    defer for (saved_vals) |v| if (v) |x| gpa.free(x);
    _ = applyTracks(p.w, item, a.tracks, 1);
    item.box_ok = false;
    try p.item(item);
    // Put the values of now back.
    @memcpy(item.coords.items, saved_coords);
    for (item.vals, saved_vals) |*v, s| {
        if (v.*) |x| gpa.free(x);
        v.* = if (s) |x| try gpa.dupe(u8, x) else null;
    }
    reparse(p.w, item);
    const m = quads.items.len - at - n;
    if (m != n) {
        quads.shrinkRetainingCapacity(at + n);
        return true;
    }
    const mark = fr.anim_quads.items.len;
    try fr.anim_quads.appendSlice(gpa, quads.items[at .. at + 2 * n]);
    quads.shrinkRetainingCapacity(at + n);
    const off_at = fr.anim_offsets.items.len;
    try fr.anim_offsets.appendSlice(gpa, &.{ pr.p, 1 });
    try fr.anims.append(gpa, .{
        .first = @intCast(at),
        .count = @intCast(n),
        .from = @intCast(mark),
        .stops = 2,
        .offsets = @intCast(off_at),
        .start_us = a.start_us,
        .delay_us = @as(i64, a.delay_ms) * 1000,
        .len_us = a.lenUs(),
        .timing = a.timing,
        .iterations = @floatFromInt(a.repeat),
    });
    return true;
}

/// `ztk::animate {.c tagOrId} ?-option value ...?`: one animation for
/// each item that matches. `-coords` needs a list of the same length as
/// the coordinates of the item. Returns the id of the last animation.
pub fn animateItems(w: *Widget, it: *ztcl.Interp, target: Value, args: []const Value, timing: easing.Timing, duration_ms: u32, delay_ms: u32, repeat: u32, command: []const u8) ztcl.Error!Value {
    const app = w.app;
    const gpa = app.gpa;
    const list = try matching(w, it, target);
    if (list.len == 0) return it.fail("no item matches \"{s}\"", .{try it.str(target)});
    var last: u32 = 0;
    const now = app.platform.nowUs();
    for (list) |item| {
        var tracks: std.ArrayListUnmanaged(Track) = .empty;
        errdefer {
            for (tracks.items) |t| {
                gpa.free(t.from);
                gpa.free(t.to);
            }
            tracks.deinit(gpa);
        }
        var k: usize = 0;
        while (k + 1 < args.len) : (k += 2) {
            const name = try it.str(args[k]);
            if (std.mem.eql(u8, name, "-coords")) {
                var cs: std.ArrayListUnmanaged(f64) = .empty;
                try readCoords(w, it, &.{args[k + 1]}, &cs);
                if (cs.items.len != item.coords.items.len) return it.fail("-coords needs {d} numbers for item {d}", .{ item.coords.items.len, item.id });
                try tracks.append(gpa, .{ .opt = null, .color = false, .from = try gpa.dupe(f64, item.coords.items), .to = try gpa.dupe(f64, cs.items) });
                continue;
            }
            const opts = items.optsOf(item.type);
            const i = try findOpt(it, opts, name);
            const text = try it.str(args[k + 1]);
            const f = opts[i].field;
            const is_color = switch (f) {
                .fill, .active_fill, .disabled_fill, .outline, .active_outline, .disabled_outline, .foreground, .background => true,
                else => false,
            };
            if (is_color) {
                const to = geom.Color.parseTkAlpha(text) orelse return it.fail("can't animate {s} to \"{s}\"", .{ opts[i].name, text });
                var cur = geom.Color.parseTkAlpha(try itemOptText(item, it, i)) orelse to;
                if (item.vals[i] == null and isItemColor(items.defaultOf(item.type, opts[i], tk9(it)))) {
                    app.ensureStyle(w);
                    cur = w.style.color;
                }
                if ((try itemOptText(item, it, i)).len == 0) cur = .{ .r = to.r, .g = to.g, .b = to.b, .a = 0 };
                try tracks.append(gpa, .{ .opt = i, .color = true, .from = try gpa.dupe(f64, &colorVals(cur)), .to = try gpa.dupe(f64, &colorVals(to)) });
            } else {
                const to = items.parseDist(text, app.scaling) orelse return it.fail("can't animate {s} to \"{s}\"", .{ opts[i].name, text });
                const cur = items.parseDist(try itemOptText(item, it, i), app.scaling) orelse 0;
                try tracks.append(gpa, .{ .opt = i, .color = false, .from = try gpa.dupe(f64, &.{cur}), .to = try gpa.dupe(f64, &.{to}) });
            }
        }
        if (tracks.items.len == 0) return it.fail("no option to animate", .{});
        // A new animation of an option of the item removes it from the old one.
        var i: usize = 0;
        const l = &app.opt_anims.items;
        while (i < l.items.len) {
            const o = &l.items[i];
            if (o.canvas == w and o.item == item.id) {
                var keep: usize = 0;
                for (o.tracks) |tr| {
                    var hit = false;
                    for (tracks.items) |t| if (std.meta.eql(t.opt, tr.opt)) {
                        hit = true;
                    };
                    if (hit) {
                        gpa.free(tr.from);
                        gpa.free(tr.to);
                    } else {
                        o.tracks[keep] = tr;
                        keep += 1;
                    }
                }
                o.tracks = gpa.realloc(o.tracks, keep) catch o.tracks[0..keep];
                if (keep == 0) {
                    o.deinit(gpa);
                    _ = l.orderedRemove(i);
                    continue;
                }
            }
            i += 1;
        }
        const id = app.opt_anims.next_id;
        app.opt_anims.next_id += 1;
        var a: ItemAnim = .{ .id = id, .canvas = w, .item = item.id, .tracks = &.{}, .start_us = now, .duration_ms = duration_ms, .delay_ms = delay_ms, .timing = timing, .repeat = repeat };
        a.command = try gpa.dupe(u8, command);
        a.tracks = try tracks.toOwnedSlice(gpa);
        l.append(gpa, a) catch |e| {
            a.deinit(gpa);
            return e;
        };
        last = id;
    }
    changed(w);
    app.requestFrame();
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "anim#{d}", .{last}) };
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("canvas", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::canvas`.
    try it.register("tk::canvas", widget.classCommand(&class));
    try app.classes.put(app.gpa, "canvas", &class);
    try it.register("image", image_mod.cmdImage);
    // Tk has no wheel binding for a canvas. ztk scrolls a canvas with a
    // `-scrollregion` by the wheel and the touchpad. A canvas with no
    // region has no range, so a wheel or a flick leaves it as it is
    // (ztk#950).
    _ = try it.eval(
        \\bind Canvas <MouseWheel> {if {[%W cget -scrollregion] ne ""} {%W yview scroll [expr {-%D / 60.0}] units}}
        \\bind Canvas <Shift-MouseWheel> {if {[%W cget -scrollregion] ne ""} {%W xview scroll [expr {-%D / 60.0}] units}}
        \\bind Canvas <TouchpadScroll> {if {[%W cget -scrollregion] ne ""} {lassign [tk::PreciseScrollDeltas %D] dx dy; if {$dx != 0} {%W xview scroll [expr {-$dx}] pixels}; if {$dy != 0} {%W yview scroll [expr {-$dy}] pixels}}}
    );
}

/// The views that a finger drags (`gesture.zig`): none with no
/// `-scrollregion`. An item with a binding for a press or a drag of
/// button 1, or for a finger, keeps the finger.
fn pan(w: *Widget, x: i32, y: i32) ?scroll.Pan {
    const d = dataOf(w);
    if (d.region == null) return null;
    syncViews(w);
    var p: scroll.Pan = .{ .x = &d.vx, .y = &d.vy };
    const item = pick(w, x, y) orelse return p;
    var buf: [32]u8 = undefined;
    const id = std.fmt.bufPrint(&buf, "{d}", .{item.id}) catch return p;
    const press: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .button = 1 };
    const tags = [_][]const u8{ "all", id, "current" };
    for (tags) |t| {
        if (d.bindings.match(t, &press) != null or gesture.bindsDrag(&d.bindings, t, w)) p.own = true;
    }
    for (item.tags.items) |t| {
        if (d.bindings.match(t, &press) != null or gesture.bindsDrag(&d.bindings, t, w)) p.own = true;
    }
    return p;
}
