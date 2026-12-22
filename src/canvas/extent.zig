//! The extent of the items of a canvas (`canvas.zig`) that have no box in
//! their coordinates: the layout of a text item with its font, width,
//! justify, and angle; the size of an image or a bitmap; and the place of a
//! window item. `itemBox` gives the bounding box of each item in canvas
//! points, with the turn of a text at an angle.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const widget = @import("../widget.zig");
const paint = @import("../paint.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const items = @import("items.zig");
const xform = @import("xform.zig");
const along = @import("along.zig");
const Widget = widget.Widget;
const ItemT = @import("canvas.zig").ItemT;
const TextCache = @import("canvas.zig").TextCache;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const findBitmap = @import("create.zig").findBitmap;
const shownWidth = @import("search.zig").shownWidth;

// ---- The extent of text, images, bitmaps, and windows ----

pub fn itemFont(w: *Widget, item: *const ItemT) font_mod.FontDesc {
    w.app.ensureStyle(w);
    return @import("../fontcmd.zig").parse(w.app, item.style.attr.font, w.style.font) orelse w.style.font;
}

/// Shapes the lines of a text item for a scale, when the cache has another scale.
pub fn textLayout(w: *Widget, item: *ItemT, scale: f32) !*TextCache {
    const gpa = w.app.gpa;
    const c = item.ex().text_cache orelse blk: {
        const n = try gpa.create(TextCache);
        n.* = .{};
        item.exm().text_cache = n;
        break :blk n;
    };
    if (c.scale == scale and c.runs.len > 0) return c;
    c.free(gpa);
    if (item.style.attr.spans.len > 0) {
        try @import("spans.zig").layout(w, item, c, scale);
        return c;
    }
    const desc = itemFont(w, item);
    const text = item.style.attr.text;
    var lines: std.ArrayListUnmanaged([]const u8) = .empty;
    defer lines.deinit(gpa);
    if (item.style.attr.text_width > 0) {
        var arena = std.heap.ArenaAllocator.init(gpa);
        defer arena.deinit();
        const wrapped = try paint.wrapLines(w.app, arena.allocator(), text, desc, @intFromFloat(item.style.attr.text_width));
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
        c.runs[i] = try shape.shapeTabbed(gpa, font, l);
        n += 1;
        c.starts[i] = @intFromPtr(l.ptr) - @intFromPtr(text.ptr);
        width = @max(width, @as(f64, @floatFromInt(c.runs[i].width)));
    }
    c.lines = try lines.toOwnedSlice(gpa);
    c.width = width;
    c.ascent = mm.ascent;
    c.line_h = mm.line_height;
    _ = m;
    c.scale = scale;
    return c;
}

/// The distance from a point (in the frame of the item) to the shown
/// characters of a text item, as the chunks of a layout in Tk: each line
/// has a box from its left edge to the end of its last character that is
/// not a space. A line with no such character has no box. The box holds
/// pixels, so a point on its right or bottom edge is one pixel away.
pub fn textDist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    if (along.on(item)) return along.dist(w, item, x, y);
    _ = itemBox(w, item) orelse return std.math.inf(f64);
    const tc = textLayout(w, item, 1) catch return std.math.inf(f64);
    const e = item.ex().extent;
    var best: f64 = std.math.inf(f64);
    for (tc.lines, 0..) |line, li| {
        const lh = tc.height(li);
        const shown = std.mem.trimEnd(u8, line, " ");
        if (shown.len == 0) continue;
        const left = e[0] + @import("textedit.zig").lineShift(item, tc, li);
        const right = left + @as(f64, @floatFromInt(tc.runs[li].caretX(line, shown.len)));
        const top = e[1] + tc.top(li);
        // The box holds pixels: its right and bottom edges are outside it.
        const dx = if (x < left) left - x else if (x >= right) x - right + 1 else 0;
        const dy = if (y < top) top - y else if (y >= top + lh) y - (top + lh) + 1 else 0;
        best = @min(best, std.math.hypot(dx, dy));
    }
    return best;
}

pub fn pixSize(w: *Widget, item: *const ItemT) [2]f64 {
    const a = &item.style.attr;
    switch (item.type) {
        .image => {
            const p = w.app.images.find(imageName(w, item)) orelse return .{ 0, 0 };
            const cb = items.cropBox(a.crop, p.width, p.height);
            const den = @max(p.density, 1);
            return .{ @floatFromInt((cb[2] + den - 1) / den), @floatFromInt((cb[3] + den - 1) / den) };
        },
        .bitmap => {
            const bm = findBitmap(w.app, bitmapName(w, item)) orelse return .{ 0, 0 };
            return .{ @floatFromInt(bm.w), @floatFromInt(bm.h) };
        },
        .window => {
            const c = item.ex().win orelse return .{ 0, 0 };
            // The size that the window asks for, also before the first
            // update, as Tk gives in the bbox of a new window item.
            if (a.win_width <= 0 or a.win_height <= 0) {
                w.app.ensureStyle(c);
                @import("../layout.zig").measureNow(c);
            }
            return .{ if (a.win_width > 0) a.win_width else @floatFromInt(c.req.w), if (a.win_height > 0) a.win_height else @floatFromInt(c.req.h) };
        },
        else => return .{ 0, 0 },
    }
}

pub fn imageName(w: *const Widget, item: *const ItemT) []const u8 {
    const a = &item.style.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_image.len > 0) return a.disabled_image;
    if (st == .normal and dataOf(w).current == item and a.active_image.len > 0) return a.active_image;
    return a.image;
}

pub fn bitmapName(w: *const Widget, item: *const ItemT) []const u8 {
    const a = &item.style.attr;
    const st = effState(w, item);
    if (st == .disabled and a.disabled_bitmap.len > 0) return a.disabled_bitmap;
    if (st == .normal and dataOf(w).current == item and a.active_bitmap.len > 0) return a.active_bitmap;
    return a.bitmap;
}

/// True for an item that stays upright in a canvas with `-yorigin
/// bottom`: its content goes to smaller y below its point. The items of a
/// screen layer have window points. A text along a path is none: each of
/// its units turns over by itself (`along.Walk.spaceAt`).
pub fn mirrors(w: *const Widget, item: *const ItemT) bool {
    if (!dataOf(w).flip) return false;
    return switch (item.type) {
        .text, .image, .bitmap, .window, .picture => !along.on(item) and !@import("layers.zig").onScreen(w, item),
        else => false,
    };
}

/// Adds the miter tips of an outside stroke of the width `width` to the
/// box `b`: those of the closed subpaths, with the points of the paint at
/// the zoom 1, as a corner of a coarse curve has a longer tip.
fn sideTips(gpa: std.mem.Allocator, b: *items.Box, item: *ItemT, width: f64) !void {
    const segs = (try @import("pathitem.zig").segsOf(gpa, item)) orelse return;
    defer gpa.free(segs);
    var f = try @import("../draw/pathdata.zig").flatten(gpa, segs, 0.25);
    defer f.deinit(gpa);
    for (f.subs) |s| if (s.closed) items.miterTips(b, s.pts, width);
}

/// The bounding box of an item, from the cache.
pub fn itemBox(w: *Widget, item: *ItemT) ?items.Box {
    switch (item.box_state) {
        .some => return item.box,
        .none => return null,
        .stale => {},
    }
    var extra: [4]f64 = .{ 0, 0, 0, 0 };
    // True for a path with an open subpath.
    var open = false;
    const c = item.coords();
    switch (item.type) {
        .text => if (along.on(item)) {
            extra = along.extent(w, item) orelse extra;
        } else if (c.len >= 2) {
            const tc = textLayout(w, item, 1) catch null;
            if (tc) |t| {
                const h = t.total();
                const wd = @max(t.width, 1);
                const o = items.anchorOrigin(item.style.attr.anchor, c[0], c[1], wd, h);
                extra = .{ o[0], o[1], o[0] + wd, o[1] + h };
            }
        },
        .path => {
            extra = .{ 1, 1, 0, 0 };
            var f = @import("pathitem.zig").flat(w.app.gpa, item, @import("pathitem.zig").tolerance) catch null;
            if (f) |*fl| {
                defer fl.deinit(w.app.gpa);
                if (@import("pathitem.zig").bounds(fl.*)) |bb| extra = bb;
                for (fl.subs) |s| if (!s.closed) {
                    open = true;
                };
            }
        },
        .picture => if (c.len >= 2) {
            // The box of the picture in its units, at the point.
            if (w.app.pictures.get(item.style.attr.picture)) |pic| if (pic.boundsWith(w.app.gpa, @import("../drawcmd.zig").textMeasure(w.app))) |bb| {
                extra = .{ bb[0] + c[0], bb[1] + c[1], bb[2] + c[0], bb[3] + c[1] };
            };
        },
        .image, .bitmap, .window => if (c.len >= 2) {
            const s = pixSize(w, item);
            const o = items.anchorPixel(item.style.attr.anchor, c[0], c[1], s[0], s[1]);
            extra = .{ o[0], o[1], o[0] + s[0], o[1] + s[1] };
        },
        else => {},
    }
    if (item.extra) |e| if (item.type != .path) {
        e.extent = extra;
    };
    // A text at an angle: the box holds the four turned corners.
    const level = if (item.type == .text and item.style.attr.angle != 0 and c.len >= 2 and !along.on(item)) turnedBounds(extra, c[0], c[1], item.style.attr.angle) else extra;
    // An upright item in a canvas whose y goes up: below its point in the
    // window is a smaller y (ztk#1265).
    const outer = if (c.len >= 2 and mirrors(w, item)) [4]f64{ level[0], 2 * c[1] - level[3], level[2], 2 * c[1] - level[1] } else level;
    // A stroke on the outside is a centered one of twice the width for
    // the box, and one on the inside does not change it (ztk#1256).
    const at = &item.style.attr;
    const width = shownWidth(w, item);
    const span = items.strokeSpan(item.type, at, width);
    var a2: items.Attr = undefined;
    const moved = at.strokes.len > 0 and span.moved;
    if (moved) {
        // The layers of `-strokes` draw with no `-outline` too.
        a2 = at.*;
        if (a2.outline == null) a2.outline = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
    }
    var b0 = items.bbox(item.type, if (moved) &a2 else at, c, span.reach(open) * 2, outer, w.app.it.tcl9());
    if (b0) |*v| if (span.moved and span.out > 0 and (moved or at.outline != null)) {
        if (item.type == .arc or (item.type == .path and (at.join == .miter or at.strokes.len > 0))) sideTips(w.app.gpa, v, item, span.out) catch {};
        // The joins of the curve reach a part of a pixel out of the oval.
        if (item.type == .oval) v.* = .{ v[0] - 1, v[1] - 1, v[2] + 1, v[3] + 1 };
    };
    // A transform: the box of the mapped corners (ztk#1241).
    const b = if (b0) |v| (if (item.style.attr.transform) |m| xform.mapBox(m, v) else v) else null;
    if (b) |v| item.box = v;
    // The extent of an image or a window can change with no change of the item.
    item.box_state = if (item.type == .image or item.type == .window or item.type == .picture) .stale else if (b != null) .some else .none;
    return b;
}

/// Turns the point (x, y) by `deg` degrees anticlockwise on the screen
/// around (px, py), as Tk turns a text item around its anchor. A negative
/// `deg` turns it back.
pub fn turn(x: f64, y: f64, px: f64, py: f64, deg: f64) [2]f64 {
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
pub fn textFrame(w: *const Widget, item: *const ItemT, x: f64, y_in: f64) [2]f64 {
    const c = item.coords();
    const y = if (c.len >= 2 and mirrors(w, item)) 2 * c[1] - y_in else y_in;
    if (item.style.attr.angle == 0 or c.len < 2 or along.on(item)) return .{ x, y };
    return turn(x, y, c[0], c[1], -item.style.attr.angle);
}

/// A turn of `rotate`: the manual page of Tk 9 gives the angle in degrees,
/// anticlockwise on the screen, where y grows down.
pub const Spin = struct {
    cos: f64,
    sin: f64,

    pub fn degrees(deg: f64) Spin {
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
    pub fn item(s: Spin, it: *ItemT, center: [2]f64) void {
        const c = it.coords();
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

pub fn touch(w: *Widget, item: *ItemT) void {
    markStale(w, item);
    changed(w);
}

/// Notes that the box of `item` changed, for `itemBox` and for the
/// spatial index (`spatial.zig`).
pub fn markStale(w: *Widget, item: *ItemT) void {
    item.box_state = .stale;
    dataOf(w).spatial.stale(w.app.gpa, item);
    if (dataOf(w).along.any()) along.moved(w, item);
}
