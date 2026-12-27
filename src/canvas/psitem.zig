//! The items of `CANVAS postscript` that Tk does not have (ztk#1282), for
//! both forms of the page (`postscript.zig`, `tkps.zig`): a path, a
//! picture, and an item with `-fills`, `-strokes`, or an opacity.
//!
//! The item goes into a picture of the drawing API (`export.one`), as for
//! `CANVAS svg`, and `draw/ps.zig` writes the operators of that picture.
//!
//! PostScript has no opacity. An item with a part that shows what is
//! below it, a pattern, a conic gradient, or a picture with a text or an
//! image, becomes an image from the CPU renderer: the box of the item on
//! white paper with each item up to it, at two pixels for each unit of
//! the canvas. The image replaces what the page has below it, so the
//! colors in it are those of the screen, also with a `-colormap`. The
//! image shows only where the item changes a pixel: the items around it
//! stay vectors with their own colors. An item with only a fill clips the
//! image to its path, and another one to the boxes of its pixels
//! (`changedBoxes`).
//!
//! An item with `-clip` draws inside the shape of its clip, and a clip
//! does not draw (`Cut`). A clip that has only a fill is a clip path of
//! the page. A clip with an outline or with layers has no such path, so
//! its item becomes an image, which the painter cuts. A text, an image,
//! and a bitmap are cut by the box of the clip, as on the screen.
//!
//! The page of the Tk form has y up. Its items here get a matrix that
//! turns y down first, so both forms have the same operators.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const draw = @import("../draw/draw.zig");
const dps = @import("../draw/ps.zig");
const scene = @import("../scene.zig");
const widget = @import("../widget.zig");
const App = @import("../app.zig").App;
const items = @import("items.zig");
const canvas = @import("canvas.zig");
const export_mod = @import("export.zig");
const painter = @import("painter.zig");
const paintlist = @import("paintlist.zig");
const pathitem = @import("pathitem.zig");
const xform = @import("xform.zig");
const Opts = @import("postscript.zig").Opts;

const Widget = widget.Widget;
const ItemT = canvas.ItemT;

/// The pixels of an image for each unit of the canvas.
const image_scale = 2;
/// The most pixels of an image; a larger one gets a smaller scale.
const max_pixels = 4 << 20;

/// Whether the `-transform` of an item puts it on a line or a point. It
/// shows nothing, and a font under such a matrix is an error that ends
/// the page.
pub fn flat(item: *const ItemT) bool {
    const m = item.style.attr.transform orelse return false;
    return !(@abs(xform.det(m)) > 1e-12);
}

/// What `-clip` does to an item of the page.
pub const Cut = union(enum) {
    none,
    /// The item is a clip of another one: it does not draw.
    clip,
    /// The fill of this item is the clip path.
    path: *ItemT,
    /// Only an image has the cut.
    image,
};

pub fn cutOf(w: *Widget, item: *const ItemT) !Cut {
    const target = switch (try painter.clipOf(w, item)) {
        .none => return .none,
        .clip => return .clip,
        .by => |t| t,
    };
    const a = &target.style.attr;
    const col = colorsOf(w, target);
    return if (fillOnly(target, col) and a.fills.len == 0 and col.fill != null) .{ .path = target } else .image;
}

/// Whether the item draws only the inside of its path.
fn fillOnly(item: *const ItemT, col: painter.Colors) bool {
    const a = &item.style.attr;
    return switch (item.type) {
        .rectangle, .oval, .polygon, .path => true,
        .arc => a.arc_style != .arc,
        else => false,
    } and a.strokes.len == 0 and (col.outline == null or !(col.width > 0));
}

/// Makes the path of `item` the clip of the page, in canvas units.
fn clipTo(tw: *std.Io.Writer, item: *const ItemT, segs: anytype) !void {
    const a = &item.style.attr;
    if (a.transform) |m| {
        try tw.writeAll("matrix currentmatrix\n");
        try dps.concat(tw, m);
    }
    try dps.path(tw, segs);
    try tw.writeAll(if (item.type == .path and a.fill_rule == .nonzero) "clip newpath\n" else "eoclip newpath\n");
    if (a.transform != null) try tw.writeAll("setmatrix\n");
}

/// Begins the clip of `item` by the fill of `target`, for the operators
/// up to the next `grestore`. `top` is as for `write`.
pub fn beginCut(w: *Widget, item: *const ItemT, target: *ItemT, top: ?f64, out: *std.ArrayListUnmanaged(u8)) !void {
    const gpa = w.app.gpa;
    var text: std.Io.Writer.Allocating = .init(gpa);
    defer text.deinit();
    const tw = &text.writer;
    try tw.writeAll("matrix currentmatrix\n");
    if (top) |y| try dps.concat(tw, .{ 1, 0, 0, -1, 0, y });
    // The item before can leave its path.
    try tw.writeAll("newpath\n");
    switch (item.type) {
        .text, .image, .bitmap => if (canvas.itemBox(w, target)) |b| {
            try dps.boxPath(tw, .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) });
            try tw.writeAll("clip newpath\n");
        },
        else => if (try pathitem.segsOf(gpa, target)) |segs| {
            defer gpa.free(segs);
            try clipTo(tw, target, segs);
        },
    }
    try tw.writeAll("setmatrix\n");
    try out.appendSlice(gpa, text.written());
}

/// Whether an item is not one of Tk, so `write` draws it.
pub fn needed(w: *Widget, item: *const ItemT, cut: Cut) bool {
    if (cut == .image) return true;
    const a = &item.style.attr;
    switch (item.type) {
        .picture => return true,
        .image, .bitmap, .window => return false,
        .text => {},
        else => if (a.fills.len > 0 or a.strokes.len > 0) return true,
    }
    const col = colorsOf(w, item);
    return partial(col.fill) or partial(col.outline);
}

fn partial(c: ?geom.Color) bool {
    return if (c) |x| x.a < 255 else false;
}

/// The colors of the item, with an opaque color of the theme.
fn colorsOf(w: *Widget, item: *const ItemT) painter.Colors {
    var fg = canvas.foreground(w);
    fg.a = 255;
    return painter.colorsOf(w, item, fg);
}

/// Writes `item` into `out`, in its own `gsave`. `area` is the part of
/// the canvas on the page, and `top` the canvas y of its bottom when the
/// page has y up. Gives whether the operators need the level 3.
pub fn write(w: *Widget, it: *ztcl.Interp, o: Opts, item: *ItemT, cut: Cut, area: [4]f64, top: ?f64, out: *std.ArrayListUnmanaged(u8)) !bool {
    const gpa = w.app.gpa;
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    const col = colorsOf(w, item);
    // A rectangle, an oval, and an arc have no join of their own: the
    // corners of their strokes are miters, as on the screen.
    try export_mod.one(w, gpa, &pic, item, .ps, .{ .foreground = canvas.foreground(w), .join = .miter });
    const layers = try layersOf(w, arena, item);
    const opts: dps.Options = .{
        .gpa = gpa,
        .ctx = w.app,
        .picture = pictureOf,
        .mode = o.mode,
        .named = try named(it, o, arena, item, col, layers.colors),
        .page_strokes = item.type == .picture,
    };
    var text: std.Io.Writer.Allocating = .init(gpa);
    defer text.deinit();
    const tw = &text.writer;
    try tw.writeAll("gsave\n");
    if (top) |y| try dps.concat(tw, .{ 1, 0, 0, -1, 0, y });
    const t = item.style.attr.transform;
    // The strokes of a picture count from the page, also under the
    // transform of the item: it is a part of the picture.
    var outer: draw.Picture = .{};
    defer outer.deinit(gpa);
    if (t) |m| try outer.picture(gpa, .{ .ptr = &pic }, .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] });
    // `vector` must see the picture that is written: the scale counts.
    const page = if (t != null) &outer else &pic;
    if (cut != .image and !layers.pattern and item.type != .text and try dps.vector(opts, page)) {
        try dps.write(opts, tw, page);
    } else try image(w, item, col, o.mode, area, layers.width, tw);
    try tw.writeAll("grestore\n");
    try out.appendSlice(gpa, text.written());
    return std.mem.indexOf(u8, text.written(), "shfill") != null;
}

fn pictureOf(ctx: *anyopaque, name: []const u8) ?*draw.Picture {
    const app: *App = @ptrCast(@alignCast(ctx));
    return app.picture(name);
}

const Layers = struct {
    /// A layer with a pattern of a photo.
    pattern: bool = false,
    /// The widest stroke of the layers.
    width: f64 = 0,
    /// The paints of the layers that name a color.
    colors: []const []const u8 = &.{},
};

fn layersOf(w: *Widget, arena: std.mem.Allocator, item: *const ItemT) !Layers {
    const a = &item.style.attr;
    var out: Layers = .{};
    if (item.type == .text or item.type == .picture) return out;
    var colors: std.ArrayListUnmanaged([]const u8) = .empty;
    var msg: []const u8 = "";
    var buf: [256]u8 = undefined;
    for ([_][]const u8{ a.fills, a.strokes }, [_]bool{ false, true }) |list, stroke| {
        if (list.len == 0 or (!stroke and item.type == .line)) continue;
        const layers = paintlist.parse(arena, list, stroke, w.app.scaling, &msg, &buf) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadList => continue,
        };
        for (layers) |l| {
            out.width = @max(out.width, l.width orelse 0);
            if (l.paint.len == 0) continue;
            if (canvas.dataOf(w).paints.get(l.paint)) |p| {
                if (p.kind == .pattern) out.pattern = true;
            } else try colors.append(arena, l.paint);
        }
    }
    out.colors = colors.items;
    return out;
}

/// The PostScript of the colors of the item from the array of
/// `-colormap`, by the names that the options give.
fn named(it: *ztcl.Interp, o: Opts, arena: std.mem.Allocator, item: *const ItemT, col: painter.Colors, layers: []const []const u8) ![]const dps.Named {
    const array = o.colormap orelse return &.{};
    var out: std.ArrayListUnmanaged(dps.Named) = .empty;
    const own = [_]?geom.Color{ col.fill, col.outline };
    for (own, [_][]const u8{ "-fill", "-outline" }) |c, opt| {
        if (c) |x| if (canvas.optionText(item, opt)) |name| try addNamed(it, arena, &out, array, name, x);
    }
    for (layers) |name| if (geom.Color.parseTkAlpha(name)) |c| try addNamed(it, arena, &out, array, name, c);
    return out.items;
}

fn addNamed(it: *ztcl.Interp, arena: std.mem.Allocator, out: *std.ArrayListUnmanaged(dps.Named), array: []const u8, name: []const u8, c: geom.Color) !void {
    const key = try std.fmt.allocPrint(it.alloc(), "{s}({s})", .{ array, name });
    const v = (it.getVarQuiet(key) catch null) orelse return;
    try out.append(arena, .{ .color = export_mod.rgba(c), .ps = try it.str(v) });
}

/// The box of the item with each item up to it, as an image. `width` is
/// the widest stroke of its layers.
fn image(w: *Widget, item: *ItemT, col: painter.Colors, mode: dps.Mode, area: [4]f64, width: f64, tw: *std.Io.Writer) !void {
    const app = w.app;
    const gpa = app.gpa;
    const a = &item.style.attr;
    const b = canvas.itemBox(w, item) orelse return;
    // The box of the item has room for `-width`, not for the layers.
    const pad = @ceil(width * (if (a.transform) |m| xform.scaleOf(m) else 1));
    const x0 = @max(@as(f64, @floatFromInt(b[0])) - pad, @floor(area[0]));
    const y0 = @max(@as(f64, @floatFromInt(b[1])) - pad, @floor(area[1]));
    const x1 = @min(@as(f64, @floatFromInt(b[2])) + pad, @ceil(area[2]));
    const y1 = @min(@as(f64, @floatFromInt(b[3])) + pad, @ceil(area[3]));
    if (!(x1 > x0 and y1 > y0)) return;
    const s = @min(@min(image_scale, @sqrt(max_pixels / ((x1 - x0) * (y1 - y0)))), 8192 / @max(x1 - x0, y1 - y0));
    const wd: u32 = @intFromFloat(std.math.clamp(@ceil((x1 - x0) * s), 1, 8192));
    const ht: u32 = @intFromFloat(std.math.clamp(@ceil((y1 - y0) * s), 1, 8192));

    var sc: scene.Scene = .{};
    defer sc.deinit(gpa);
    sc.reset(wd, ht);
    sc.clear = .{ 1, 1, 1, 1 };
    var sb = scene.Builder.init(gpa, &sc, 1);
    var pt: painter.Painter = .{ .w = w, .b = &sb, .xf = .{ .ox = -x0, .oy = -y0, .s = s, .clip = sb.clip }, .fg = canvas.foreground(w), .gpa = gpa };
    var iter = canvas.itemIter(w);
    while (iter.next()) |k| {
        if (k == item) break;
        if (canvas.effState(w, k) != .hidden) if (canvas.itemBox(w, k)) |kb| {
            const out = @as(f64, @floatFromInt(kb[0])) > x1 or @as(f64, @floatFromInt(kb[1])) > y1 or
                @as(f64, @floatFromInt(kb[2])) < x0 or @as(f64, @floatFromInt(kb[3])) < y0;
            // A stroke of a layer can go out of the box.
            if (!out or k.style.attr.strokes.len > 0) try pt.item(k);
        };
    }
    const pixels = try gpa.alloc(u8, @as(usize, wd) * ht * 4);
    defer gpa.free(pixels);
    const below = try gpa.alloc(u8, pixels.len);
    defer gpa.free(below);
    const cpu = @import("../render/cpu.zig");
    var img: @import("../render/renderer.zig").Image = .{ .width = wd, .height = ht, .pixels = below };
    cpu.render(&sc, app.atlas, &img);
    try pt.item(item);
    img.pixels = pixels;
    cpu.render(&sc, app.atlas, &img);

    if (fillOnly(item, col)) if (try pathitem.segsOf(gpa, item)) |segs| {
        defer gpa.free(segs);
        try clipTo(tw, item, segs);
        return dps.image(tw, mode, pixels, wd, ht, .{ x0, y0, @as(f64, @floatFromInt(wd)) / s, @as(f64, @floatFromInt(ht)) / s });
    };
    var boxes: std.ArrayListUnmanaged([4]u32) = .empty;
    defer boxes.deinit(gpa);
    try changedBoxes(gpa, below, pixels, wd, ht, &boxes);
    if (boxes.items.len == 0) return;
    // The item before can leave its path.
    try tw.writeAll("newpath\n");
    for (boxes.items) |q| {
        const at: [4]f64 = .{ @floatFromInt(q[0]), @floatFromInt(q[1]), @floatFromInt(q[2]), @floatFromInt(q[3]) };
        try dps.boxPath(tw, .{ x0 + at[0] / s, y0 + at[1] / s, x0 + at[2] / s, y0 + at[3] / s });
    }
    try tw.writeAll("clip newpath\n");
    try dps.image(tw, mode, pixels, wd, ht, .{ x0, y0, @as(f64, @floatFromInt(wd)) / s, @as(f64, @floatFromInt(ht)) / s });
}

/// The most boxes of a clip. More of them take blocks of more rows.
const max_boxes = 8192;

/// The boxes x0 y0 x1 y1 of the pixels that differ in two images of `wd`
/// by `ht` pixels. Each row gives its runs, and a run that is also in the
/// row below makes one higher box with it. When there are more than
/// `max_boxes`, two rows count as one, then four, and so on: a box then
/// also has pixels beside the item.
fn changedBoxes(gpa: std.mem.Allocator, a: []const u8, b: []const u8, wd: usize, ht: usize, out: *std.ArrayListUnmanaged([4]u32)) !void {
    const row = try gpa.alloc(bool, wd);
    defer gpa.free(row);
    var step: usize = 1;
    tries: while (true) : (step *= 2) {
        out.clearRetainingCapacity();
        // The boxes that end at the row before this one.
        var open: usize = 0;
        var y: usize = 0;
        while (y < ht) : (y += step) {
            const end = @min(y + step, ht);
            @memset(row, false);
            for (y..end) |k| for (row, 0..) |*q, x| {
                const at = (k * wd + x) * 4;
                if (!std.mem.eql(u8, a[at..][0..4], b[at..][0..4])) q.* = true;
            };
            const first = out.items.len;
            var x: usize = 0;
            while (std.mem.indexOfScalarPos(bool, row, x, true)) |from| {
                x = std.mem.indexOfScalarPos(bool, row, from, false) orelse wd;
                try out.append(gpa, .{ @intCast(from), @intCast(y), @intCast(x), @intCast(end) });
            }
            // The same runs as in the row before: its boxes grow.
            const same = first - open == out.items.len - first and for (out.items[open..first], out.items[first..]) |p, q| {
                if (p[0] != q[0] or p[2] != q[2] or p[3] != q[1]) break false;
            } else true;
            if (same) {
                for (out.items[open..first]) |*p| p[3] = @intCast(end);
                out.shrinkRetainingCapacity(first);
            } else open = first;
            if (out.items.len > max_boxes and step < ht) continue :tries;
        }
        return;
    }
}

test "postscript: the boxes of the changed pixels have each of them and no other" {
    const gpa = std.testing.allocator;
    var rnd = std.Random.DefaultPrng.init(1282);
    for (0..200) |_| {
        const wd = rnd.random().intRangeAtMost(usize, 1, 12);
        const ht = rnd.random().intRangeAtMost(usize, 1, 12);
        const a = try gpa.alloc(u8, wd * ht * 4);
        defer gpa.free(a);
        @memset(a, 255);
        const b = try gpa.dupe(u8, a);
        defer gpa.free(b);
        for (0..wd * ht) |i| if (rnd.random().uintLessThan(u8, 3) > 0) {
            b[i * 4 + 1] = 7;
        };
        var boxes: std.ArrayListUnmanaged([4]u32) = .empty;
        defer boxes.deinit(gpa);
        try changedBoxes(gpa, a, b, wd, ht, &boxes);
        for (0..ht) |y| for (0..wd) |x| {
            var n: usize = 0;
            for (boxes.items) |q| if (x >= q[0] and x < q[2] and y >= q[1] and y < q[3]) {
                n += 1;
            };
            try std.testing.expectEqual(@as(usize, @intFromBool(b[(y * wd + x) * 4 + 1] == 7)), n);
        };
    }
    // A board of 256 by 256 pixels has more runs than a clip may have.
    const n = 256;
    const a = try gpa.alloc(u8, n * n * 4);
    defer gpa.free(a);
    @memset(a, 0);
    const b = try gpa.dupe(u8, a);
    defer gpa.free(b);
    for (0..n) |y| for (0..n) |x| if ((x + y) % 2 == 0) {
        b[(y * n + x) * 4] = 1;
    };
    var boxes: std.ArrayListUnmanaged([4]u32) = .empty;
    defer boxes.deinit(gpa);
    try changedBoxes(gpa, a, b, n, n, &boxes);
    try std.testing.expectEqualSlices([4]u32, &.{.{ 0, 0, n, n }}, boxes.items);
}
