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
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const bind = @import("../bind.zig");
const scroll = @import("../scroll.zig");
const gesture = @import("../gesture.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const bitmaps = @import("bitmaps.zig");
const store_mod = @import("store.zig");
const coords_mod = @import("coords.zig");
const styles_mod = @import("styles.zig");
const order_mod = @import("order.zig");
const tagsets_mod = @import("tagsets.zig");
const spans_mod = @import("spans.zig");
const tagindex_mod = @import("tagindex.zig");
const pathdata = @import("../draw/pathdata.zig");
const spatial_mod = @import("spatial.zig");
const along_mod = @import("along.zig");
const paints_mod = @import("paints.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;

pub const Colors = @import("painter.zig").Colors;
pub const ItemAnim = @import("anims.zig").ItemAnim;
const Painter = @import("painter.zig").Painter;
pub const animateItems = @import("anims.zig").animateItems;
const bitmapName = @import("extent.zig").bitmapName;
const colorsOf = @import("painter.zig").colorsOf;
const dropAnims = @import("anims.zig").dropAnims;
pub const effState = @import("search.zig").effState;
const guide = @import("guide.zig");
const layers_mod = @import("layers.zig");
const findBitmap = @import("create.zig").findBitmap;
const findItemAnim = @import("anims.zig").findItemAnim;
const imageName = @import("extent.zig").imageName;
const inset = @import("view.zig").inset;
pub const itemBox = @import("extent.zig").itemBox;
const itemEvent = @import("events.zig").itemEvent;
const itemFont = @import("extent.zig").itemFont;
const lineShift = @import("textedit.zig").lineShift;
pub const manager = @import("windows.zig").manager;
const measure = @import("view.zig").measure;
const origin = @import("view.zig").origin;
const paintAnimated = @import("anims.zig").paintAnimated;
const pick = @import("events.zig").pick;
const reportViews = @import("view.zig").reportViews;
const shownOrigin = @import("view.zig").shownOrigin;
const changes_mod = @import("changes.zig");
/// The subcommands, with `CANVAS changes` recording what they change. The
/// work for the texts along a path counts against the compute limit.
fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const ztcl.Value) ztcl.Error!?ztcl.Value {
    // A subcommand can change which item a -clip names (ztk#1257).
    if (w.alive() and w.data != null) dataOf(w).clip_dirty = true;
    const r = try changes_mod.around(w, it, argv, @import("subcommands.zig").subcommand);
    if (w.alive() and w.data != null) try along_mod.charge(w, it);
    return r;
}
const syncViews = @import("view.zig").syncViews;
const textLayout = @import("extent.zig").textLayout;
pub const tickAnims = @import("anims.zig").tickAnims;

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
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat", .bad_relief_only = true },
    .{ .name = "-scrollregion", .db_name = "scrollRegion", .db_class = "ScrollRegion", .type = .string, .allow_empty = true },
    .{ .name = "-selectbackground", .db_name = "selectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3" },
    .{ .name = "-selectborderwidth", .db_name = "selectBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1" },
    .{ .name = "-selectforeground", .db_name = "selectForeground", .db_class = "Background", .type = .color, .default = "#000000", .allow_empty = true },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .word, .default = "normal", .words = &state_words, .word_name = "state value" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "10c" },
    .{ .name = "-xscrollcommand", .db_name = "xScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
    .{ .name = "-xscrollincrement", .db_name = "xScrollIncrement", .db_class = "ScrollIncrement", .type = .pixels, .default = "0" },
    .{ .name = "-yscrollcommand", .db_name = "yScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
    .{ .name = "-yscrollincrement", .db_name = "yScrollIncrement", .db_class = "ScrollIncrement", .type = .pixels, .default = "0" },
    // ztk: the scale from canvas units to logical pixels (ztk#1265).
    .{ .name = "-zoom", .db_name = "zoom", .db_class = "Zoom", .type = .double, .default = "1", .extra = true },
    // ztk: the grid of `snap`, DX ?DY? ?X0 Y0? in canvas units (ztk#2342).
    .{ .name = "-grid", .db_name = "grid", .db_class = "Grid", .type = .string, .allow_empty = true, .extra = true },
};

const subcommand_list = "addtag, bbox, bind, canvasx, canvasy, cget, configure, coords, create, dchars, delete, dtag, find, focus, gettags, icursor, imove, index, insert, itemcget, itemconfigure, lower, move, moveto, postscript, raise, rchars, scale, scan, select, type, xview, or yview";

/// The default color of the items (`items.zig`). `itemcget` gives it as
/// `#000000`, as Tk does (`defaultText` of `create.zig`).
/// An item with this default gets the color of the theme.
pub const item_color = "black";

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
    .idle_wheel = idleWheel,
    .subcommand = subcommand,
    .bad_option_list = subcommand_list,
    .event = itemEvent,
};

/// The cache of the shaped lines of a text item.
pub const TextCache = struct {
    scale: f32 = 0,
    runs: []shape.Run = &.{},
    lines: [][]const u8 = &.{},
    /// The byte offset of each line in the text.
    starts: []usize = &.{},
    width: f64 = 0,
    /// The ascent and the height of each line. In a text with spans they
    /// are those of the first line, and `boxes` has each line.
    ascent: i32 = 0,
    line_h: i32 = 0,
    /// The lines of the font of the item, from the baseline. A span has
    /// its own in `looks`.
    underline: font_mod.Metrics.Line = .{ .y = 1 },
    strikeout: font_mod.Metrics.Line = .{ .y = 0 },
    /// The layout at the scale of the paint, when that is not 1. The box
    /// of an item needs the layout at 1, so a text in a zoomed view or on
    /// a dense screen has both, and a change of one does not drop the
    /// other (#2385).
    device: ?*TextCache = null,
    /// For a text with spans (`spans.zig`): the place of each line, and
    /// the color and the underline of each span.
    boxes: []spans_mod.LineBox = &.{},
    looks: []spans_mod.Look = &.{},

    /// The top of the line `li`, from the top of the item.
    pub fn top(c: *const TextCache, li: usize) f64 {
        if (c.boxes.len > 0) return @floatFromInt(c.boxes[li].top);
        return @as(f64, @floatFromInt(c.line_h)) * @as(f64, @floatFromInt(li));
    }

    /// The height of the line `li`.
    pub fn height(c: *const TextCache, li: usize) f64 {
        return @floatFromInt(if (c.boxes.len > 0) c.boxes[li].height else c.line_h);
    }

    /// The base line of the line `li`, from the top of the line.
    pub fn rise(c: *const TextCache, li: usize) f64 {
        return @floatFromInt(if (c.boxes.len > 0) c.boxes[li].ascent else c.ascent);
    }

    /// The base line that the glyphs of `runs[li]` count from: with
    /// spans, their `y` has the way from it to the base line of the line.
    pub fn runBase(c: *const TextCache, li: usize) f64 {
        return @as(f64, @floatFromInt(c.line_h)) * @as(f64, @floatFromInt(li)) + @as(f64, @floatFromInt(c.ascent));
    }

    /// The height of all lines.
    pub fn total(c: *const TextCache) f64 {
        return if (c.lines.len == 0) 0 else c.top(c.lines.len - 1) + c.height(c.lines.len - 1);
    }

    pub fn free(c: *TextCache, gpa: std.mem.Allocator) void {
        if (c.device) |n| {
            n.free(gpa);
            gpa.destroy(n);
        }
        for (c.runs) |*r| r.deinit(gpa);
        gpa.free(c.runs);
        gpa.free(c.lines);
        gpa.free(c.starts);
        gpa.free(c.boxes);
        gpa.free(c.looks);
        c.* = .{};
    }

    /// Points the lines at TEXT, a copy of the text that they were made
    /// from.
    pub fn retext(c: *TextCache, text: []const u8) void {
        // A layout that failed can have starts and no lines.
        for (c.lines, 0..) |*l, i| l.* = text[c.starts[i]..][0..l.len];
        if (c.device) |n| n.retext(text);
    }
};

/// The quads of the last paint of a rectangle, oval, polygon, line, or
/// arc, and the key of that paint. A paint with the same key appends the
/// same quads with no new spans of `path.fill` (issue 689): a filled
/// shape costs in proportion to its area, and most items of a canvas
/// rest from one frame to the next.
/// The cached paint of a shape: this head, then its quads, in one
/// allocation, so an item has one pointer for it and a shape with no paint
/// yet (off the view) has none.
/// The head of the cached paint of a shape. After it come `len` quads,
/// then `npts` mesh points and `nidx` mesh indices. The points and the
/// indices are relative to the first of the item: a quad of a mesh has its
/// first index from 0, and an index counts from the first point.
/// `ax` and `ay`: the device pixel of the first point of the item when the
/// paint was kept, so a replay can move the paint with the item.
/// `colors`: the fill and the outline of the paint, as `Painter.colorWord`
/// gives them, so a change of color only can keep the shape.
pub const ShapeHead = struct { key: u64, len: u32, npts: u32 = 0, nidx: u32 = 0, ax: f64 = 0, ay: f64 = 0, colors: [2]u64 = .{ 0, 0 } };
const shape_align = std.mem.Alignment.max(.of(ShapeHead), .of(scene.Quad));
const shape_head = std.mem.alignForward(usize, @sizeOf(ShapeHead), @alignOf(scene.Quad));

/// The state of the box of an item: not known, known, or no area.
pub const BoxState = enum(u8) { stale, some, none };

/// The fields of the items that have a place and a size of their own: a
/// text, an image, a bitmap, or a window.
pub const Extra = struct {
    /// The extent: x1, y1, x2, y2.
    extent: [4]f64 = .{ 0, 0, 0, 0 },
    /// The shaped lines of a text item, made at its first layout.
    text_cache: ?*TextCache = null,
    /// The insert cursor of a text item, as a character index.
    insert: usize = 0,
    /// The window of a window item.
    win: ?*Widget = null,
    /// The size of the last image that a script deleted while the item
    /// showed it.
    gone_size: [2]f64 = .{ 0, 0 },
    /// The segments of a path item (`pathdata.zig`). Their points are
    /// the coordinates of the item: `pathSegs` gives them in step.
    segs: []pathdata.Seg = &.{},
    /// The allocator of the canvas. It owns the fields above, so that
    /// `pathSegs` needs none from its caller, which often has an arena.
    gpa: std.mem.Allocator,
    /// The group of a text with `-along` (`along.zig`), from its first
    /// layout.
    along: ?*along_mod.Cache = null,
};

const no_extra: Extra = .{ .gpa = std.mem.Allocator.failing };

pub fn hasExtra(t: items.Type) bool {
    return switch (t) {
        .text, .image, .bitmap, .window, .path, .picture => true,
        else => false,
    };
}

/// The place of an item: its chunk in the order and its layer.
pub const Pos = packed struct(u32) { chunk: u24 = 0, layer: u8 = 0 };

pub const ItemT = struct {
    id: u32,
    type: items.Type,
    /// The coordinates, a slice of the pool `Data.coords`: `coords()`.
    coord_ptr: [*]f64 = undefined,
    coord_len: u32 = 0,
    /// The tags, shared by the items with the same list (`tagsets.zig`).
    tags: ?*tagsets_mod.TagSet = null,
    /// The option texts and their parse, shared by the items with equal
    /// options (`styles.zig`).
    style: *styles_mod.Style,
    /// The chunk of the item in `Data.order`, and the id of its layer
    /// (`layers.zig`, 0 is `default`), in one word: the record stays at 72
    /// bytes. So a canvas has at most 256 layers.
    pos: Pos = .{},
    /// True only while `raise` or `lower` moves the item.
    moving: bool = false,
    /// The bounding box of `bbox` when `box_state` is `some`.
    box: items.Box = .{ 0, 0, 0, 0 },
    box_state: BoxState = .stale,
    /// The fields of a text, image, bitmap, or window item (`Extra`).
    /// The shapes have none, so they do not carry its bytes.
    extra: ?*Extra = null,
    /// The quads of the last paint of a shape, and the key of that
    /// paint (`painter.zig`).
    shape: ?*ShapeHead = null,
    deleted: bool = false,

    /// The fields of `Extra` to read. A shape gives the defaults.
    pub fn ex(it: *const ItemT) *const Extra {
        return it.extra orelse &no_extra;
    }

    /// The fields of `Extra` to change. Only an item of `hasExtra` has them.
    pub fn exm(it: *ItemT) *Extra {
        return it.extra.?;
    }

    pub fn free(it: *ItemT, gpa: std.mem.Allocator) void {
        if (it.extra) |e| {
            if (e.text_cache) |c| {
                c.free(gpa);
                gpa.destroy(c);
            }
            if (e.along) |c| gpa.destroy(c);
            gpa.free(e.segs);
            gpa.destroy(e);
        }
        it.freeShape(gpa);
    }

    /// The segments of a path item with the points of its coordinates.
    /// After a change of the count of the coordinates (`insert`,
    /// `dchars`, `coords`), the path becomes the lines through them. The item
    /// keeps the slice, so the caller does not free it.
    pub fn pathSegs(it: *ItemT) []pathdata.Seg {
        const e = it.extra orelse return &.{};
        const c = it.coords();
        if (pathdata.pointCount(e.segs) * 2 != c.len) {
            const n = c.len / 2;
            const segs = e.gpa.alloc(pathdata.Seg, n) catch return &.{};
            for (segs, 0..) |*s, i| {
                const p: pathdata.P = .{ c[2 * i], c[2 * i + 1] };
                s.* = if (i == 0) .{ .move = p } else .{ .line = p };
            }
            e.gpa.free(e.segs);
            e.segs = segs;
        }
        pathdata.setPoints(e.segs, c);
        return e.segs;
    }

    pub fn coords(it: *const ItemT) []f64 {
        return it.coord_ptr[0..it.coord_len];
    }

    /// The count fits: the pool of coordinates gives no slice of more
    /// than 4 G numbers.
    pub fn setCoordSlice(it: *ItemT, s: []f64) void {
        it.coord_ptr = s.ptr;
        it.coord_len = @intCast(s.len);
    }

    /// The key of the cached paint, or 0 for none.
    pub fn shapeKey(it: *const ItemT) u64 {
        return if (it.shape) |h| h.key else 0;
    }

    /// The fill and the outline of the kept paint.
    pub fn shapeColors(it: *const ItemT) [2]u64 {
        return if (it.shape) |h| h.colors else .{ 0, 0 };
    }

    pub fn setShapeColors(it: *ItemT, c: [2]u64) void {
        if (it.shape) |h| h.colors = c;
    }

    /// The device pixel of the first point when the paint was kept.
    pub fn shapeAnchor(it: *const ItemT) [2]f64 {
        return if (it.shape) |h| .{ h.ax, h.ay } else .{ 0, 0 };
    }

    pub fn shapeQuads(it: *const ItemT) []scene.Quad {
        const h = it.shape orelse return &.{};
        const base: [*]u8 = @ptrCast(h);
        const q: [*]scene.Quad = @ptrCast(@alignCast(base + shape_head));
        return q[0..h.len];
    }

    /// The mesh points of the cached paint, relative to the item.
    pub fn shapePts(it: *const ItemT) [][6]f32 {
        const h = it.shape orelse return &.{};
        const base: [*]u8 = @ptrCast(h);
        const p: [*][6]f32 = @ptrCast(@alignCast(base + shape_head + h.len * @sizeOf(scene.Quad)));
        return p[0..h.npts];
    }

    /// The mesh indices of the cached paint, relative to the item.
    pub fn shapeIdx(it: *const ItemT) []u32 {
        const h = it.shape orelse return &.{};
        const base: [*]u8 = @ptrCast(h);
        const p: [*]u32 = @ptrCast(@alignCast(base + shape_head + h.len * @sizeOf(scene.Quad) + h.npts * @sizeOf([6]f32)));
        return p[0..h.nidx];
    }

    fn shapeBytes(len: usize, npts: usize, nidx: usize) usize {
        return shape_head + len * @sizeOf(scene.Quad) + npts * @sizeOf([6]f32) + nidx * @sizeOf(u32);
    }

    pub fn freeShape(it: *ItemT, gpa: std.mem.Allocator) void {
        const h = it.shape orelse return;
        const base: [*]u8 = @ptrCast(h);
        gpa.rawFree(base[0..shapeBytes(h.len, h.npts, h.nidx)], shape_align, @returnAddress());
        it.shape = null;
    }

    /// Keeps a copy of `quads`, the paint of the key `key`, with the mesh
    /// points and indices that the quads of a mesh use, relative to the
    /// item. With no memory, the item has no cache and paints again the
    /// next time.
    pub fn setShape(it: *ItemT, gpa: std.mem.Allocator, key: u64, anchor: [2]f64, colors: [2]u64, quads: []const scene.Quad, pts: []const [6]f32, idx: []const u32) void {
        it.freeShape(gpa);
        if (quads.len == 0 or quads.len > std.math.maxInt(u32) or pts.len > std.math.maxInt(u32) or idx.len > std.math.maxInt(u32)) return;
        const base = gpa.rawAlloc(shapeBytes(quads.len, pts.len, idx.len), shape_align, @returnAddress()) orelse return;
        const h: *ShapeHead = @ptrCast(@alignCast(base));
        h.* = .{ .key = key, .len = @intCast(quads.len), .npts = @intCast(pts.len), .nidx = @intCast(idx.len), .ax = anchor[0], .ay = anchor[1], .colors = colors };
        it.shape = h;
        @memcpy(it.shapeQuads(), quads);
        @memcpy(it.shapePts(), pts);
        @memcpy(it.shapeIdx(), idx);
    }

    pub fn tagNames(it: *const ItemT) []const []const u8 {
        return tagsets_mod.namesOf(it.tags);
    }

    pub fn hasTag(it: *const ItemT, t: []const u8) bool {
        for (it.tagNames()) |x| if (std.mem.eql(u8, x, t)) return true;
        return false;
    }

    pub fn optIndex(it: *const ItemT, field: items.Field) ?usize {
        for (items.optsOf(it.type), 0..) |o, i| if (o.field == field) return i;
        return null;
    }
};

pub const Data = struct {
    /// The box of the items that the next paint draws again for a new or
    /// a deleted item, in canvas units: the test images of the Tk suite
    /// log their part of it (`image.zig`). Null when the test image types
    /// are off.
    test_damage: ?[4]f64 = null,
    /// Bottom first.
    /// The display order of the items (`order.zig`).
    order: order_mod.Order(ItemT) = .{},
    /// The layers, from the first change of a layer (`layers.zig`).
    layers: ?*@import("layers.zig").Set = null,
    /// An item had `-strokescale 0`: a zoom marks the boxes of those items
    /// stale, as their width in canvas units follows the zoom.
    fixed_strokes: bool = false,
    /// The id of the group of each item that is in one (`groups.zig`).
    /// Empty for a canvas with no item in a group.
    parents: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    /// The items in their slots, and the map of ids (`store.zig`).
    store: store_mod.Store(ItemT) = .{},
    /// The coordinates of the items (`coords.zig`).
    coords: coords_mod.Pool = .{},
    /// The points of an arc of Tk 9.1 at create or at its last `coords`,
    /// by item id: `-height` takes them as the chord. A move or a scale
    /// does not change them, as in Tk 9.1.
    arc_chords: std.AutoHashMapUnmanaged(u32, [4]f64) = .empty,
    /// The shared styles of the items (`styles.zig`).
    styles: styles_mod.Table = .{},
    /// The shared tag lists of the items (`tagsets.zig`).
    tagsets: tagsets_mod.Table = .{},
    /// The items of each tag (`tagindex.zig`).
    tag_index: tagindex_mod.TagIndex(ItemT) = .{},
    /// The boxes of the items, for the paint, `pick`, and `find`
    /// (`spatial.zig`).
    spatial: spatial_mod.State(ItemT) = .{},
    /// The texts along a path, and their base items (`along.zig`).
    along: along_mod.State = .{},
    /// The named paints of `CANVAS paint` (`paints.zig`), by name. The
    /// map owns each name and each paint.
    paints: std.StringArrayHashMapUnmanaged(*paints_mod.Paint) = .empty,
    /// The artboards, which draw under the items (`artboard.zig`).
    artboards: @import("artboard.zig").Set = .{},
    /// The guides, which are targets of `snap` (`guide.zig`).
    guides: guide.Set = .{},
    /// Counts up at each change of a paint, so the cached paint of a shape
    /// with paint layers is made again.
    paint_epoch: u32 = 0,
    /// The items that a -clip of another item names (ztk#1257): they do
    /// not draw. `clip_dirty` asks the next paint to find them again.
    clip_targets: std.AutoHashMapUnmanaged(*ItemT, void) = .empty,
    clip_dirty: bool = true,
    /// True when an item had a -clip at the last paint: then a change of
    /// tags can change the picture.
    clip_named: bool = false,
    /// The cut of each item with a -clip, from the last paint, and the
    /// clock of the paints, which tells the cut used longest ago.
    kept_cuts: std.AutoHashMapUnmanaged(*ItemT, @import("clipcut.zig").Kept) = .empty,
    cut_clock: u64 = 0,
    next_id: u32 = 1,
    bindings: bind.Table,
    /// The tag expressions that `bind` has a binding for, in the order of
    /// their first binding.
    bind_exprs: std.ArrayListUnmanaged(@import("events.zig").BindExpr) = .empty,
    /// The current item (`current`), and whether a button holds it.
    current: ?*ItemT = null,
    /// The pointer left the current item with a button down, and the item
    /// had its Leave.
    left: bool = false,
    pointer_in: bool = false,
    last_x: i32 = 0,
    last_y: i32 = 0,
    /// The focus item, for keys and the insert cursor.
    focus_item: ?*ItemT = null,
    sel_item: ?*ItemT = null,
    /// The selected characters, `sel_first` to `sel_last` with both
    /// ends in it, as in Tk: `sel_last` is `sel_first - 1` for none.
    sel_first: isize = 0,
    sel_last: isize = 0,
    /// The end that stays when `select to` moves the other one, in the
    /// text of `anchor_item`.
    sel_anchor: isize = 0,
    anchor_item: ?*ItemT = null,
    /// The view of each axis when a scroll region is set.
    vx: scroll.View = .{ .fit_inside = true },
    vy: scroll.View = .{ .fit_inside = true, .elastic = true },
    /// `-zoom`: window pixels for each canvas unit (`view.zig`).
    zoom: f64 = 1,
    /// The time of the last change of the zoom, and the timer of the
    /// paint at rest after it (`zoomMoved`).
    zoom_us: i64 = 0,
    rest_timer: ?@import("../loop.zig").TimerId = null,
    /// The size, the border, and the options that the origin follows
    /// (`view.settle`).
    settled: @import("view.zig").Settled = .{},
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
    /// `-grid`: the steps on x and y and the origin, or null for no grid.
    grid: ?[4]f64 = null,
    scan_x: i32 = 0,
    scan_y: i32 = 0,
    scan_ox: f64 = 0,
    scan_oy: f64 = 0,
    /// The count of window items.
    windows: u32 = 0,
    /// The quads of each image and bitmap at a scale, by name and version.
    pix_cache: std.ArrayListUnmanaged(PixCache) = .empty,
    /// The paint of the items for the view and a margin (`paintCanvas`).
    retained: Retained = .{},
    /// `CANVAS changes` (changes.zig).
    changes: changes_mod.Changes = .{},
    /// `CANVAS history` (history.zig).
    history: @import("history.zig").History = .{},
    /// The id that the next `create` takes in place of `next_id`: an item
    /// that an undo or a redo brings back keeps its id.
    reuse_id: ?u32 = null,
    /// The tools of an editor (`ztk::canvas`, editor.zig), or null.
    editor: ?*@import("editor.zig").Editor = null,
    /// The rulers (`rulers.zig`) and the drag with snap (`dragsnap.zig`)
    /// of `ztk::canvas`, or null.
    rulers: ?*@import("rulers.zig").Rulers = null,
    dragger: ?*@import("dragsnap.zig").Dragger = null,
    /// True while the editor changes its own items (handles, marquee):
    /// the history and the record of changes do not see them.
    quiet: bool = false,
};

/// The quads of the items of a canvas, painted for the view with a margin
/// of half a view on each side, in the coordinates of a node (see
/// `scene.Node`): a scroll inside the margin moves the node and paints
/// nothing. `region` is the painted part of the canvas, and `origin` the
/// origin of the paint in device pixels.
const Retained = struct {
    quads: std.ArrayListUnmanaged(scene.Quad) = .empty,
    /// The mesh points and indices of the meshes of `quads`. An index
    /// counts from the first point of `pts`, and the `mesh` range of a
    /// mesh quad from the first index of `idx`.
    pts: std.ArrayListUnmanaged([6]f32) = .empty,
    idx: std.ArrayListUnmanaged(u32) = .empty,
    valid: bool = false,
    /// The key below is of the last paint.
    seen: bool = false,
    serial: u32 = 0,
    scale: f32 = 0,
    zoom: f64 = 0,
    epoch: u32 = 0,
    fg: [4]u8 = .{ 0, 0, 0, 0 },
    region: [4]f64 = .{ 0, 0, 0, 0 },
    origin: [2]f64 = .{ 0, 0 },
    /// The ranges of `quads` of the items that keep their size
    /// (`keepsSize`): a scaled node draws the rest, and these items paint
    /// at the zoom.
    loose: std.ArrayListUnmanaged([2]u32) = .empty,
    /// The photos of the last paint: a change of one of them paints again.
    photos: @import("photouse.zig").PhotoUse = .{},
    /// The paints that moved the node, the paints of them with a scale,
    /// and the paints that made new quads.
    hits: u32 = 0,
    scaled: u32 = 0,
    paints: u32 = 0,
};

/// The time after the last change of the zoom when the items paint at
/// the zoom again (docs/dev/canvas-scene.md, "Zoom levels").
const rest_us: i64 = 150_000;

/// The largest scale of the retained paint for a zoom between paints.
const max_level_scale: f64 = std.math.sqrt2;

/// A text, an image, or a bitmap: its pixels do not scale in a node.
/// A shape with `-strokescale 0` does not scale either: its width stays.
fn isLoose(item: *const ItemT) bool {
    return item.type == .text or item.type == .image or item.type == .bitmap or !item.style.attr.stroke_scale;
}

/// A loose item whose pixels keep their size while the zoom moves: an
/// image, a bitmap, or a shape with `-strokescale 0`. A level text grows
/// with the zoom, so while the zoom moves its glyph images scale in the
/// node, and it paints with new glyphs at rest: a pinch rasterizes no
/// glyph at each frame (ztk#2385).
fn keepsSize(item: *const ItemT) bool {
    return isLoose(item) and !(item.type == .text and (item.style.attr.angle == 0 or along_mod.on(item)));
}

/// Notes a change of the zoom: the retained paint draws scaled until the
/// zoom rests for `rest_us`, and then the items paint at the zoom.
pub fn zoomMoved(w: *Widget) void {
    const d = dataOf(w);
    d.zoom_us = w.app.platform.nowUs();
    if (d.rest_timer) |id| _ = w.app.loop.cancel(id);
    d.rest_timer = w.app.loop.addNativeWeak(rest_us, restFire, w) catch null;
}

fn restFire(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    if (!w.alive()) return;
    dataOf(w).rest_timer = null;
    scrolled(w);
}

const PixCache = struct {
    key: u64,
    scale: f32,
    quads: []scene.Quad,
    /// The serial and the version of the photo, or 0 for a bitmap.
    serial: u32,
    version: u32,
};

pub fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

/// True when `w` is a canvas. In a build with `-Ddrop=canvas` it is
/// false at comptime, so the caller leaves out its canvas branch, and
/// `class` with each of its methods stays out of the program (ztk#2565).
pub inline fn isCanvas(w: *const Widget) bool {
    if (comptime !@import("../features.zig").on("canvas")) return false;
    return w.class == &class;
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{ .bindings = bind.Table.init(w.app.gpa) };
    w.data = d;
}

pub fn freePix(gpa: std.mem.Allocator, d: *Data) void {
    for (d.pix_cache.items) |p| gpa.free(p.quads);
    d.pix_cache.clearRetainingCapacity();
}

pub fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = dataOf(w);
    @import("layers.zig").deinit(w);
    var oi1 = d.order.iterator();
    while (oi1.next()) |it| {
        d.styles.release(gpa, it.style);
        d.tagsets.release(gpa, it.tags);
        it.free(gpa);
    }
    d.order.deinit(gpa);
    d.clip_targets.deinit(gpa);
    var kc = d.kept_cuts.valueIterator();
    while (kc.next()) |k| k.deinit(gpa);
    d.kept_cuts.deinit(gpa);
    d.store.deinit(gpa);
    d.coords.deinit(gpa);
    d.artboards.deinit(gpa);
    d.guides.deinit(gpa);
    d.arc_chords.deinit(gpa);
    d.parents.deinit(gpa);
    d.styles.deinit(gpa);
    d.tagsets.deinit(gpa);
    d.tag_index.deinit(gpa);
    d.spatial.deinit(gpa);
    d.along.deinit(gpa);
    for (d.paints.keys(), d.paints.values()) |k, v| {
        v.deinit(gpa);
        gpa.destroy(v);
        gpa.free(k);
    }
    d.paints.deinit(gpa);
    d.bindings.deinit();
    for (d.bind_exprs.items) |*e| e.arena.deinit();
    d.bind_exprs.deinit(gpa);
    gpa.free(d.region_text);
    freePix(gpa, d);
    d.pix_cache.deinit(gpa);
    d.retained.quads.deinit(gpa);
    d.changes.deinit(gpa);
    d.history.deinit(gpa);
    if (d.editor) |e| e.destroy(gpa);
    if (d.rulers) |r| gpa.destroy(r);
    if (d.dragger) |g| g.destroy(gpa);
    d.retained.pts.deinit(gpa);
    d.retained.idx.deinit(gpa);
    d.retained.loose.deinit(gpa);
    d.retained.photos.deinit(gpa);
    if (d.rest_timer) |id| _ = w.app.loop.cancel(id);
    gpa.destroy(d);
    w.data = null;
}

fn teardown(w: *Widget) void {
    dropAnims(w.app, w);
}

pub fn changed(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = false, .layout = d_layout(w), .paint = true });
}

/// A change of the view only: the paint of the items stays valid for a
/// view inside its margin (`Retained`).
pub fn scrolled(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = false, .layout = d_layout(w), .paint = true, .scroll = true });
}

fn d_layout(w: *Widget) bool {
    return dataOf(w).windows > 0;
}

// ---- Options of the widget ----

pub fn optInt(w: *const Widget, comptime name: []const u8) i32 {
    const v = options.get(w, name).value;
    return switch (v) {
        .pixels => |p| p,
        .int => |i| @intCast(std.math.clamp(i, -1 << 30, 1 << 30)),
        else => 0,
    };
}

pub fn canvasDisabled(w: *const Widget) bool {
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
    const view = @import("view.zig");
    const d = dataOf(w);
    const gpa = w.app.gpa;
    // Tk calls the scroll commands after each configure of the canvas.
    defer if (w.life != .dead) reportViews(w, true);
    for (list) |i| {
        if (w.life == .dead) return;
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-scrollregion")) {
            // The canvas point at the top-left corner before the change.
            const before = view.keptOrigin(w);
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
                return w.app.it.failCode("TK CANVAS SCROLL_REGION", "{s}", .{msg});
            }
            gpa.free(d.region_text);
            d.region_text = try gpa.dupe(u8, text);
            // The view keeps its origin and then stays inside the new
            // region (`settle`), as in wish: a canvas with the region
            // -250 -200 250 200 and a window of 400 by 300 shows x -150
            // at its left.
            d.vx = .{ .fit_inside = true };
            d.vy = .{ .fit_inside = true };
            view.keepOrigin(w, before);
        } else if (std.mem.eql(u8, name, "-grid")) {
            const text = w.opts[i].text;
            // A bad value fails, and the configure puts the last good value back.
            d.grid = parseGrid(w.app.it, text) catch
                return w.app.it.fail("bad grid \"{s}\": must be dx ?dy? ?x0 y0? with steps above 0", .{text});
        } else if (std.mem.eql(u8, name, "-zoom")) {
            const v = w.opts[i].value;
            const z: f64 = if (v == .double) v.double else 1;
            if (!(z >= min_zoom and z <= max_zoom)) {
                const msg = try std.fmt.allocPrint(w.app.it.alloc(), "bad zoom \"{s}\": must be from {d} to {d}", .{ w.opts[i].text, min_zoom, max_zoom });
                try setZoomText(w, i, d.zoom);
                return w.app.it.fail("{s}", .{msg});
            }
            try view.setZoom(w, z, null);
        } else if (std.mem.eql(u8, name, "-state")) {
            w.state.disabled = canvasDisabled(w);
        }
    }
    view.settle(w);
}

/// `-grid DX ?DY? ?X0 Y0?`: the steps and the origin, or null for "".
fn parseGrid(it: *ztcl.Interp, text: []const u8) !?[4]f64 {
    const l = try it.list(.{ .str = text });
    if (l.len == 0) return null;
    if (l.len != 1 and l.len != 2 and l.len != 4) return error.Bad;
    var n: [4]f64 = undefined;
    for (l, 0..) |v, k| n[k] = it.real(v) catch return error.Bad;
    const dx = n[0];
    const dy = if (l.len >= 2) n[1] else dx;
    if (!(dx > 0 and dy > 0 and std.math.isFinite(dx) and std.math.isFinite(dy))) return error.Bad;
    return .{ dx, dy, if (l.len == 4) n[2] else 0, if (l.len == 4) n[3] else 0 };
}

/// The limits of `-zoom` and of `view zoom`.
pub const min_zoom: f64 = 1.0 / 64.0;
pub const max_zoom: f64 = 64;

/// Writes the zoom Z into the slot I of `-zoom`, as `cget` gives it.
pub fn setZoomText(w: *Widget, i: usize, z: f64) !void {
    var buf: [32]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d}", .{z}) catch "1";
    try options.store(w, i, text, .{ .double = z });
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
pub fn itemIter(w: *Widget) order_mod.Order(ItemT).Iterator {
    return dataOf(w).order.iterator();
}

/// The colors and the width of an item, after its state.
pub fn itemColors(w: *Widget, item: *const ItemT, fg: geom.Color) Colors {
    return colorsOf(w, item, fg);
}

/// The text that the script gave an option of an item, or null.
pub fn optionText(item: *const ItemT, name: []const u8) ?[]const u8 {
    for (items.optsOf(item.type), 0..) |o, i| if (std.mem.eql(u8, o.name, name)) return item.style.vals[i];
    return null;
}

/// A new or a deleted item: the next paint draws its box again, and the
/// test images under it log the part they draw (canvImg-7.1).
pub fn testDamage(w: *Widget, item: *ItemT) void {
    if (!@import("../image.zig").testTypesOn()) return;
    const b = @import("extent.zig").itemBox(w, item) orelse return;
    const f = [4]f64{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
    const d = dataOf(w);
    d.test_damage = if (d.test_damage) |v| .{ @min(v[0], f[0]), @min(v[1], f[1]), @max(v[2], f[2]), @max(v[3], f[3]) } else f;
}

/// The count of the image items of each canvas whose `-image` is `name`.
pub fn imageUsers(app: *App, name: []const u8) usize {
    var n: usize = 0;
    var wi = app.widgets.valueIterator();
    while (wi.next()) |wp| {
        const w = wp.*;
        if (w.class != &class or !w.alive() or w.data == null) continue;
        var oi = dataOf(w).order.iterator();
        while (oi.next()) |item| {
            if (item.type == .image and std.mem.eql(u8, item.style.attr.image, name)) n += 1;
        }
    }
    return n;
}

/// Before the delete of the image `p`: each item that shows it keeps its
/// size for `bbox`, as in Tk.
pub fn imageGoes(app: *App, p: *const @import("../image.zig").Photo) void {
    var wi = app.widgets.valueIterator();
    while (wi.next()) |wp| {
        const w = wp.*;
        if (w.class != &class or !w.alive() or w.data == null) continue;
        var oi = dataOf(w).order.iterator();
        while (oi.next()) |item| {
            if (item.type != .image or item.extra == null) continue;
            if (app.images.find(imageName(w, item)) != p) continue;
            item.exm().gone_size = @import("extent.zig").pixSize(w, item);
        }
    }
}

/// The image `name` has a new size, or it is new: the items that show it
/// have a new box.
pub fn imageSized(app: *App, name: []const u8) void {
    const key = @import("../image.zig").key;
    var wi = app.widgets.valueIterator();
    while (wi.next()) |wp| {
        const w = wp.*;
        if (w.class != &class or !w.alive() or w.data == null) continue;
        var any = false;
        var oi = dataOf(w).order.iterator();
        while (oi.next()) |item| {
            if (item.type != .image or !std.mem.eql(u8, key(imageName(w, item)), key(name))) continue;
            @import("extent.zig").markStale(w, item);
            any = true;
        }
        if (any) changed(w);
    }
}

/// True when an image item of the canvas `w` has the image `name` for one
/// of its states.
pub fn usesImage(w: *Widget, name: []const u8) bool {
    if (w.class != &class or w.data == null) return false;
    var oi = dataOf(w).order.iterator();
    while (oi.next()) |item| {
        if (item.type != .image) continue;
        const a = &item.style.attr;
        for ([_][]const u8{ a.image, a.active_image, a.disabled_image }) |n| if (std.mem.eql(u8, n, name)) return true;
    }
    return false;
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
pub const TextLine = struct { text: []const u8, x: f64, width: f64, baseline: f64, run: *const shape.Run };

/// The lines of a text item at scale 1, in the arena of the interpreter.
pub fn textLines(w: *Widget, item: *ItemT) !struct { lines: []TextLine } {
    const tc = try textLayout(w, item, 1);
    _ = itemBox(w, item);
    const e = item.ex().extent;
    const out = try w.app.it.alloc().alloc(TextLine, tc.runs.len);
    for (tc.runs, 0..) |*run, li| {
        out[li] = .{
            .run = run,
            .text = tc.lines[li],
            .x = e[0] + lineShift(item, tc, li),
            .width = @as(f64, @floatFromInt(run.width)),
            .baseline = e[1] + tc.top(li) + tc.rise(li),
        };
    }
    return .{ .lines = out };
}

/// The text, image, and bitmap items in the view VIEW (canvas units), at
/// the zoom of XF, in their order: over a retained paint that draws
/// scaled while the zoom moves.
fn paintLoose(w: *Widget, b: *scene.Builder, fg: geom.Color, xf: anytype, view: [4]f64) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    var pt: Painter = .{ .w = w, .b = b, .xf = .{ .ox = xf.ox, .oy = xf.oy, .s = xf.s, .clip = xf.clip }, .fg = fg, .gpa = gpa };
    const cands = @import("search.zig").near(w, gpa, view, .paint);
    defer if (cands) |cs| gpa.free(cs);
    var oi = d.order.iterator();
    var ci: usize = 0;
    while (true) {
        const item = if (cands) |cs| blk: {
            if (ci == cs.len) break;
            ci += 1;
            break :blk cs[ci - 1];
        } else oi.next() orelse break;
        if (!keepsSize(item) or effState(w, item) == .hidden or layers_mod.onScreen(w, item)) continue;
        const bx = itemBox(w, item) orelse continue;
        if (@as(f64, @floatFromInt(bx[2])) < view[0] or @as(f64, @floatFromInt(bx[0])) > view[2] or @as(f64, @floatFromInt(bx[3])) < view[1] or @as(f64, @floatFromInt(bx[1])) > view[3]) continue;
        try pt.item(item);
    }
}

/// The items of the layers with `-space screen` (ztk#1266): their
/// coordinates are window pixels, so they paint each frame over the
/// items of the canvas, with no zoom and no scroll, in their order.
fn paintScreen(w: *Widget, b: *scene.Builder, fg: geom.Color, clip: [4]f32) !void {
    if (!layers_mod.anyScreen(w)) return;
    const d = dataOf(w);
    var pt: Painter = .{ .w = w, .b = b, .xf = .{ .ox = @floatFromInt(b.off.x), .oy = @floatFromInt(b.off.y), .s = b.scale, .clip = clip }, .fg = fg, .gpa = w.app.gpa };
    // The guides draw at the bottom of their layer.
    var guides = guide.paintLayer(w);
    var oi = d.order.iterator();
    while (oi.next()) |item| {
        if (!layers_mod.onScreen(w, item) or effState(w, item) == .hidden) continue;
        if (guides) |id| if (layers_mod.rankOf(w, item.pos.layer) >= layers_mod.rankOf(w, id)) {
            try guide.draw(w, &pt);
            guides = null;
        };
        try pt.item(item);
    }
    if (guides != null) try guide.draw(w, &pt);
}

fn paintCanvas(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const d = dataOf(w);
    defer d.test_damage = null;
    syncViews(w);
    reportViews(w, false);
    const i = inset(w);
    const content: geom.Rect = .{ .x = i, .y = i, .w = w.geom.w - 2 * i, .h = w.geom.h - 2 * i };
    if (content.w <= 0 or content.h <= 0) return;
    const o = shownOrigin(w);
    const first_quad = b.scene.quads.items.len;
    b.pushClip(content);
    defer b.popClip();
    // The device pixels of a canvas unit: the scale of the screen times
    // the zoom of the view.
    const z = d.zoom;
    const s: f64 = b.scale * z;
    // The origin rounds to a whole device pixel, so a scroll does not blur the items.
    const ox_dev = @round((-o[0] * z + @as(f64, @floatFromInt(b.off.x))) * b.scale);
    const oy_dev = @round((-o[1] * z + @as(f64, @floatFromInt(b.off.y))) * b.scale);
    const ox = ox_dev / s;
    const oy = oy_dev / s;
    // The visible part of the canvas, in canvas points.
    const vx0 = o[0] + @as(f64, @floatFromInt(i)) / z;
    const vy0 = o[1] + @as(f64, @floatFromInt(i)) / z;
    const vx1 = vx0 + @as(f64, @floatFromInt(content.w)) / z;
    const vy1 = vy0 + @as(f64, @floatFromInt(content.h)) / z;
    // The items paint into a node when a scroll by whole device pixels
    // keeps their pixels: a whole scale, no window item (the widget moves
    // in a layout), and no animation of an item or of the paint.
    const ret = &d.retained;
    const world_clip = b.clip;
    const retain = d.windows == 0 and b.scale == @round(b.scale) and app.paint_override == null and !app.part_end and !hasItemAnim(app, w);
    var region: [4]f64 = .{ vx0, vy0, vx1, vy1 };
    var again = false;
    var item_clip = b.clip;
    if (retain) {
        // The scale from the zoom of the paint to the zoom now: 1 for a
        // pan, and near 1 while the zoom moves (a pinch, the wheel).
        const k = z / ret.zoom;
        const moving = app.platform.nowUs() - d.zoom_us < rest_us;
        const photos_same = ret.photos.same(&app.images);
        if (ret.valid and photos_same and ret.serial == w.content_serial and ret.scale == b.scale and ret.epoch == app.atlas.epoch() and
            (k == 1 or (moving and k <= max_level_scale and k >= 1 / max_level_scale)) and
            std.mem.eql(u8, &ret.fg, &colorBytes(st.color)) and
            vx0 >= ret.region[0] and vy0 >= ret.region[1] and vx1 <= ret.region[2] and vy1 <= ret.region[3])
        {
            // The paint still covers the view: move and scale the node.
            // A device point of the paint p goes to p k + t.
            const node = try b.pushNode(@floatCast(ox_dev - k * ret.origin[0]), @floatCast(oy_dev - k * ret.origin[1]), world_clip);
            b.scene.nodes.items[node].s = @floatCast(k);
            const at_q = b.scene.quads.items.len;
            const at_pt: u32 = @intCast(b.scene.mesh_pts.items.len);
            const at_idx: u32 = @intCast(b.scene.mesh_idx.items.len);
            if (k == 1) {
                try b.scene.quads.appendSlice(b.gpa, ret.quads.items);
            } else {
                // The items that keep their size paint below, at the zoom.
                var from: u32 = 0;
                for (ret.loose.items) |r| {
                    try b.scene.quads.appendSlice(b.gpa, ret.quads.items[from..r[0]]);
                    from = r[1];
                }
                try b.scene.quads.appendSlice(b.gpa, ret.quads.items[from..]);
            }
            try b.scene.mesh_pts.appendSlice(b.gpa, ret.pts.items);
            try b.scene.mesh_idx.ensureUnusedCapacity(b.gpa, ret.idx.items.len);
            for (b.scene.mesh_idx.addManyAsSliceAssumeCapacity(ret.idx.items.len), ret.idx.items) |*slot, x| slot.* = at_pt + x;
            for (b.scene.quads.items[at_q..]) |*q| {
                if (q.kind == @backingInt(scene.Kind.mesh)) q.mesh[0] += at_idx;
            }
            b.popNode();
            ret.hits +%= 1;
            if (k != 1) {
                ret.scaled +%= 1;
                try paintLoose(w, b, st.color, .{ .ox = ox, .oy = oy, .s = s, .clip = world_clip }, .{ vx0, vy0, vx1, vy1 });
            }
            try paintScreen(w, b, st.color, world_clip);
            if (app.part_move != .blocked) app.part_move = .mixed;
            try scroll.paintDrag(w, b, &d.vx, first_quad, 0);
            try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
            return;
        }
        // The first paint of a content is for the view alone and keeps
        // no copy: a canvas that is painted again with the same content
        // is scrolling, and paints for the view and half a view on
        // each side, and keeps the quads of that paint.
        // A new zoom is a paint again too: the zoom moves.
        again = ret.seen and photos_same and ret.serial == w.content_serial and ret.scale == b.scale and ret.epoch == app.atlas.epoch() and std.mem.eql(u8, &ret.fg, &colorBytes(st.color));
        const mw: f64 = if (again) @as(f64, @floatFromInt(content.w)) / 2 / z else 0;
        const mh: f64 = if (again) @as(f64, @floatFromInt(content.h)) / 2 / z else 0;
        region = .{ vx0 - mw, vy0 - mh, vx1 + mw, vy1 + mh };
        const dx0 = @floor(region[0] * s + ox_dev);
        const dy0 = @floor(region[1] * s + oy_dev);
        item_clip = .{ @floatCast(dx0), @floatCast(dy0), @floatCast(@ceil(region[2] * s + ox_dev) - dx0), @floatCast(@ceil(region[3] * s + oy_dev) - dy0) };
        ret.valid = false;
    }
    // The glyph page as the paint starts. A page that starts again in
    // the paint moves the glyphs that the paint drew before: the copy
    // then keeps the epoch of the start, so no later frame reuses it.
    const epoch0 = app.atlas.epoch();
    const node_first = b.scene.quads.items.len;
    const pt_first = b.scene.mesh_pts.items.len;
    const idx_first = b.scene.mesh_idx.items.len;
    if (retain) _ = try b.pushNode(0, 0, world_clip);
    ret.loose.clearRetainingCapacity();
    ret.photos.start(&app.images);
    const old_clips = b.setClip(item_clip);
    var pt: Painter = .{ .w = w, .b = b, .xf = .{ .ox = ox, .oy = oy, .s = s, .clip = item_clip }, .fg = st.color, .gpa = app.gpa, .photos = if (retain) &ret.photos else null };
    for (d.artboards.map.values()) |ab| {
        if (ab.visible and ab.hasBox()) if (ab.fill) |c| try pt.solidBox(ab.box, c);
    }
    const fr = app.anim_frame;
    const now = if (fr) |f| f.time_us else 0;
    const can_anim = fr != null and app.paint_override == null and !app.part_end and app.part_move != .blocked and !anim.reduced(app);
    const cands = @import("search.zig").near(w, app.gpa, region, .paint);
    // With no index: the count of the items in view tells the next
    // paint to build the index.
    var in_view: usize = 0;
    defer if (cands) |cs| app.gpa.free(cs);
    var oi2 = d.order.iterator();
    var ci: usize = 0;
    while (true) {
        const item = if (cands) |cs| blk: {
            if (ci == cs.len) break;
            ci += 1;
            break :blk cs[ci - 1];
        } else oi2.next() orelse break;
        if (effState(w, item) == .hidden or layers_mod.onScreen(w, item)) continue;
        const bx = itemBox(w, item) orelse continue;
        // The box rounds to pixels, so the paint can reach past it by less than one.
        if (@as(f64, @floatFromInt(bx[2])) + 1 < region[0] or @as(f64, @floatFromInt(bx[0])) - 1 > region[2] or @as(f64, @floatFromInt(bx[3])) + 1 < region[1] or @as(f64, @floatFromInt(bx[1])) - 1 > region[3]) continue;
        in_view += 1;
        if (can_anim) if (findItemAnim(app, w, item.id)) |ia| {
            if (try paintAnimated(&pt, item, ia, now)) continue;
        };
        const q0: u32 = @intCast(b.scene.quads.items.len - node_first);
        try pt.item(item);
        const q1: u32 = @intCast(b.scene.quads.items.len - node_first);
        if (retain and again and q1 > q0 and keepsSize(item)) {
            const lo = &ret.loose;
            if (lo.items.len > 0 and lo.items[lo.items.len - 1][1] == q0) {
                lo.items[lo.items.len - 1][1] = q1;
            } else try lo.append(app.gpa, .{ q0, q1 });
        }
    }
    if (cands == null) d.spatial.want = in_view * 8 < d.order.count;
    b.restoreClips(old_clips);
    if (retain) {
        b.popNode();
        ret.paints +%= 1;
        const fg = colorBytes(st.color);
        ret.seen = true;
        ret.serial = w.content_serial;
        ret.scale = b.scale;
        ret.zoom = z;
        ret.epoch = epoch0;
        ret.fg = fg;
        if (again) {
            const mine = b.scene.quads.items[node_first..];
            try ret.quads.resize(app.gpa, mine.len);
            @memcpy(ret.quads.items, mine);
            // The cache holds the quads of the node as the paint made them,
            // with node 0, and their meshes counted from the node's first.
            for (ret.quads.items) |*q| {
                q.node = 0;
                if (q.kind == @backingInt(scene.Kind.mesh)) q.mesh[0] -= @intCast(idx_first);
            }
            try ret.pts.resize(app.gpa, b.scene.mesh_pts.items.len - pt_first);
            @memcpy(ret.pts.items, b.scene.mesh_pts.items[pt_first..]);
            try ret.idx.resize(app.gpa, b.scene.mesh_idx.items.len - idx_first);
            for (ret.idx.items, b.scene.mesh_idx.items[idx_first..]) |*dst, k| dst.* = k - @as(u32, @intCast(pt_first));
            ret.valid = true;
            ret.region = region;
            ret.origin = .{ ox_dev, oy_dev };
        } else {
            ret.quads.clearAndFree(app.gpa);
            ret.pts.clearAndFree(app.gpa);
            ret.idx.clearAndFree(app.gpa);
        }
    }
    try paintScreen(w, b, st.color, world_clip);
    if (d.windows > 0 and (d.vx.moving or d.vy.moving)) w.dirty.layout = true;
    // The items in the window differ at the start and at the end of a smooth
    // scroll, so the canvas paints once and the UI thread moves the view.
    if (app.part_move != .blocked) app.part_move = .mixed;
    try scroll.paintDrag(w, b, &d.vx, first_quad, 0);
    try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
}

fn colorBytes(c: anytype) [4]u8 {
    return .{ c.r, c.g, c.b, c.a };
}

/// True when an animation of an item of the canvas exists.
fn hasItemAnim(app: *App, w: *Widget) bool {
    for (app.opt_anims.items.items) |a| if (a.canvas == w) return true;
    return false;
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
    _ = try it.eval("bind Canvas <MouseWheel> {" ++ wheel_scripts[0] ++ "}; bind Canvas <Shift-MouseWheel> {" ++ wheel_scripts[1] ++ "}; bind Canvas <TouchpadScroll> {" ++ wheel_scripts[2] ++ "}");
    _ = try it.eval(@import("viewcmd.zig").bindings);
}

/// The class bindings of the wheel, of Shift with the wheel, and of the touchpad.
const wheel_scripts = [_][]const u8{
    "if {[%W cget -scrollregion] ne \"\"} {%W yview scroll [expr {-%D / 60.0}] units}",
    "if {[%W cget -scrollregion] ne \"\"} {%W xview scroll [expr {-%D / 60.0}] units}",
    "if {[%W cget -scrollregion] ne \"\"} {lassign [tk::PreciseScrollDeltas %D] dx dy; if {$dx != 0} {%W xview scroll [expr {-$dx}] pixels}; if {$dy != 0} {%W yview scroll [expr {-$dy}] pixels}}",
};

/// With no `-scrollregion` these bindings do nothing, so a page around the
/// canvas scrolls.
fn idleWheel(w: *Widget, script: []const u8) bool {
    if (dataOf(w).region != null) return false;
    for (wheel_scripts) |own| if (std.mem.eql(u8, script, own)) return true;
    return false;
}

/// The views that a finger drags (`gesture.zig`): none with no
/// `-scrollregion`. An item with a binding for a press or a drag of
/// button 1, or for a finger, keeps the finger.
fn pan(w: *Widget, x: i32, y: i32) ?scroll.Pan {
    const d = dataOf(w);
    if (d.region == null) return null;
    syncViews(w);
    // The widgets of window items move only in a layout.
    var p: scroll.Pan = .{ .x = &d.vx, .y = &d.vy, .layout = d_layout(w), .unit = 1 / d.zoom };
    const item = pick(w, x, y) orelse return p;
    var buf: [32]u8 = undefined;
    const id = std.fmt.bufPrint(&buf, "{d}", .{item.id}) catch return p;
    const press: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .button = 1 };
    const tags = [_][]const u8{ "all", id, "current" };
    for (tags) |t| {
        if (d.bindings.match(t, &press) != null or gesture.bindsDrag(&d.bindings, t, w)) p.own = true;
    }
    for (item.tagNames()) |t| {
        if (d.bindings.match(t, &press) != null or gesture.bindsDrag(&d.bindings, t, w)) p.own = true;
    }
    for (d.bind_exprs.items) |*e| if (e.matches(item, true)) {
        if (d.bindings.match(e.text, &press) != null or gesture.bindsDrag(&d.bindings, e.text, w)) p.own = true;
    };
    return p;
}
