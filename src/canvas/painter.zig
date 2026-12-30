//! The paint of a canvas (`canvas.zig`). Only the items whose bounding box
//! meets the window paint, in stacking order. A rectangle and a circle are
//! one box quad each; the other shapes go through the coverage rows of
//! `path.zig`, with the dash pieces and the stipple masks of the item. A
//! text uses the shaping and the glyph atlas of the text engine, also at an
//! angle. An image or a bitmap is one image quad of the image page of the
//! atlas, with the nearest texel; one that the page cannot hold is one box
//! quad for each run of equal pixels in a row.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const scene = @import("../scene.zig");
const path = @import("../path.zig");
const atlas_mod = @import("../text/atlas.zig");
const raster = @import("../text/raster.zig");
const Line = @import("../text/font.zig").Metrics.Line;
const raster_lib = @import("raster");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const xform = @import("xform.zig");
const pathdata = @import("../draw/pathdata.zig");
const draw = @import("../draw/draw.zig");
const pathitem = @import("pathitem.zig");
const lod = @import("lod.zig");
const paintlist = @import("paintlist.zig");
const paints_mod = @import("paints.zig");
const spans_mod = @import("spans.zig");
const shape_mod = @import("../text/shape.zig");
const bitmaps = @import("bitmaps.zig");
const Widget = widget.Widget;
const ItemT = @import("canvas.zig").ItemT;
const TextCache = @import("canvas.zig").TextCache;
const clipcut = @import("clipcut.zig");

/// Finds again the items that a -clip names (ztk#1257).
fn findClipTargets(w: *Widget) !void {
    const d = @import("canvas.zig").dataOf(w);
    d.clip_targets.clearRetainingCapacity();
    d.clip_dirty = false;
    d.clip_named = false;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    var oi = d.order.iterator();
    while (oi.next()) |item| {
        if (item.style.attr.clip.len == 0) continue;
        d.clip_named = true;
        const t = try @import("search.zig").firstIn(w, arena.allocator(), item.style.attr.clip) orelse continue;
        if (t != item) try d.clip_targets.put(w.app.gpa, t, {});
    }
}

/// What `-clip` does to an item.
pub const Clipped = union(enum) {
    none,
    /// Another item names this one as its clip: it does not draw.
    clip,
    /// This item clips it.
    by: *ItemT,
};

pub fn clipOf(w: *Widget, it: *const ItemT) !Clipped {
    const d = @import("canvas.zig").dataOf(w);
    if (d.clip_dirty) try findClipTargets(w);
    if (d.clip_targets.count() == 0) return .none;
    if (d.clip_targets.contains(@constCast(it))) return .clip;
    const name = it.style.attr.clip;
    if (name.len == 0) return .none;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const target = try @import("search.zig").firstIn(w, arena.allocator(), name) orelse return .none;
    return if (target == it) .none else .{ .by = target };
}

const canvas = @import("canvas.zig");
const bitmapName = @import("extent.zig").bitmapName;
const byteOf = @import("create.zig").byteOf;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const findBitmap = @import("create.zig").findBitmap;
const freePix = @import("canvas.zig").freePix;
const imageName = @import("extent.zig").imageName;
const itemBox = @import("extent.zig").itemBox;
const lineShift = @import("textedit.zig").lineShift;
const optInt = @import("canvas.zig").optInt;
const shownWidth = @import("search.zig").shownWidth;
const textLayout = @import("extent.zig").textLayout;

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

/// The color of the pixels of SRC (W by H) at (x, y), bilinear, with the
/// color premultiplied by alpha, then straight again. Outside is clear.
fn samplePix(src: Painter.PixSrc, w: u32, h: u32, x: f64, y: f64) [4]u8 {
    if (!(x > -1 and y > -1 and x < @as(f64, @floatFromInt(w)) and y < @as(f64, @floatFromInt(h)))) return .{ 0, 0, 0, 0 };
    const fx = @floor(x);
    const fy = @floor(y);
    const tx = x - fx;
    const ty = y - fy;
    const ix: i64 = @intFromFloat(fx);
    const iy: i64 = @intFromFloat(fy);
    var acc: [4]f64 = .{ 0, 0, 0, 0 };
    const taps = [_]struct { i: i64, j: i64, wt: f64 }{
        .{ .i = ix, .j = iy, .wt = (1 - tx) * (1 - ty) },
        .{ .i = ix + 1, .j = iy, .wt = tx * (1 - ty) },
        .{ .i = ix, .j = iy + 1, .wt = (1 - tx) * ty },
        .{ .i = ix + 1, .j = iy + 1, .wt = tx * ty },
    };
    for (taps) |k| {
        if (k.i < 0 or k.j < 0 or k.i >= w or k.j >= h or k.wt == 0) continue;
        const c = src.at(@intCast(k.i), @intCast(k.j));
        const a = @as(f64, @floatFromInt(c[3])) * k.wt;
        acc[0] += @as(f64, @floatFromInt(c[0])) * a;
        acc[1] += @as(f64, @floatFromInt(c[1])) * a;
        acc[2] += @as(f64, @floatFromInt(c[2])) * a;
        acc[3] += a;
    }
    if (acc[3] <= 0) return .{ 0, 0, 0, 0 };
    var out: [4]u8 = undefined;
    for (0..3) |i| out[i] = @intFromFloat(std.math.clamp(@round(acc[i] / acc[3]), 0, 255));
    out[3] = @intFromFloat(std.math.clamp(@round(acc[3]), 0, 255));
    return out;
}

pub fn colorF(c: geom.Color) [4]f32 {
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
    /// `-dashoffset`: the start in the pattern, in canvas units.
    dash_offset: f32 = 0,
    /// The stipples of the fill and of the outline, after the state.
    fill_mask: ?path.Mask = null,
    outline_mask: ?path.Mask = null,
    /// `-miterlimit`: the longest miter of the stroke, in line widths.
    miter_limit: f64 = items.miter_limit_default,
};

fn alphaTimes(a: u8, k: f64) u8 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(a)) * std.math.clamp(k, 0, 1)));
}

pub fn colorsOf(w: *Widget, item: *const ItemT, fg: geom.Color) Colors {
    const a = &item.style.attr;
    const st = effState(w, item);
    const active = st == .normal and dataOf(w).current == item;
    var fill = a.fill;
    var outline = a.outline;
    if (item.style.fill_theme and fill != null) fill = fg;
    if (item.style.outline_theme and outline != null) outline = fg;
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
    // The opacities of ztk (ztk#1255): `-opacity` times `-fillopacity`
    // or `-strokeopacity`. The fill of a line is its stroke.
    const fo = a.opacity * (if (item.type == .line) a.stroke_opacity else a.fill_opacity);
    const so = a.opacity * a.stroke_opacity;
    if (fo < 1) if (fill) |*c| {
        c.a = alphaTimes(c.a, fo);
    };
    if (so < 1) if (outline) |*c| {
        c.a = alphaTimes(c.a, so);
    };
    return .{
        .fill = fill,
        .outline = outline,
        .width = shownWidth(w, item),
        .dash = dash,
        .dash_offset = a.dash_offset,
        .fill_mask = stippleMask(w, item, stipple, a.offset),
        .outline_mask = stippleMask(w, item, outline_stipple, a.outline_offset),
        .miter_limit = a.miter_limit,
    };
}

/// The color of a span of a text item: the `fill` of the span, with the
/// opacity of the item, else the color of the item `col`. An `-activefill`
/// or a `-disabledfill` that shows has the place of each fill.
pub fn spanColor(w: *Widget, item: *const ItemT, col: Colors, look: spans_mod.Look) ?geom.Color {
    if (!ownFill(w, item, look)) return col.fill;
    const a = &item.style.attr;
    var c = look.fill orelse return null;
    const fo = a.opacity * a.fill_opacity;
    if (fo < 1) c.a = alphaTimes(c.a, fo);
    return c;
}

/// True when the `fill` of a span shows: the span has one, and no
/// `-activefill` or `-disabledfill` has its place.
pub fn ownFill(w: *Widget, item: *const ItemT, look: spans_mod.Look) bool {
    if (!look.has_fill) return false;
    const a = &item.style.attr;
    const st = effState(w, item);
    if (st == .disabled) return a.disabled_fill == null;
    return !(st == .normal and dataOf(w).current == item and a.active_fill != null);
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
        const b = item.ex().extent;
        const s = off.side;
        ox = @floatCast(if (std.mem.indexOfScalar(u8, s, 'w') != null) b[0] else if (std.mem.indexOfScalar(u8, s, 'e') != null) b[2] else (b[0] + b[2]) / 2);
        oy = @floatCast(if (s[0] == 'n') b[1] else if (s[0] == 's') b[3] else (b[1] + b[3]) / 2);
    }
    return .{ .bits = bm.bits, .w = bm.w, .h = bm.h, .ox = ox, .oy = oy, .window = off.rel and off.side.len == 0 };
}

/// Splits a polyline into the pieces of a dash pattern. The line starts
/// `offset` canvas units into the pattern, which repeats on both sides.
fn dashPieces(gpa: std.mem.Allocator, pts: []const path.Pt, d: items.Dash, scale: f32, width: f32, offset: f32, out: *std.ArrayListUnmanaged([]path.Pt)) !void {
    var lens: [d.v.len]f32 = undefined;
    for (lens[0..d.n], 0..) |*l, i| l.* = @as(f32, @floatCast(d.len(i, width / scale))) * scale;
    var idx: usize = 0;
    var left = lens[0];
    // The offset moves the start of the pattern.
    var total: f32 = 0;
    for (lens[0..d.n]) |v| total += v;
    if (total > 0) {
        var off = @mod(offset * scale, total);
        while (off >= left) {
            off -= left;
            idx = (idx + 1) % d.n;
            left = lens[idx];
        }
        left -= off;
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
                left = lens[idx];
                if (out.items.len > 20000) return;
            }
        }
    }
    if (idx % 2 == 0 and cur.items.len > 1) try out.append(gpa, try gpa.dupe(path.Pt, cur.items));
}

/// Adds a stroke of a polyline to a shape: the segments, the joints, and the caps.
/// A miter longer than `limit` times the width is a bevel.
pub fn strokeInto(gpa: std.mem.Allocator, s: *path.Shape, pts: []const path.Pt, wd: f32, cap: items.Cap, join: items.Join, limit: f64, closed: bool) !void {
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
                if (join == .miter) try miterPiece(gpa, s, a, p[i], b, h, limit);
            }
        } else if (cap == .round) try s.ellipse(gpa, p[i].x, p[i].y, h, h);
    }
}

/// Adds the tip of the miter at the joint `p` of the segments from `a` and
/// to `b`, over its bevel, when the limit allows it.
fn miterPiece(gpa: std.mem.Allocator, s: *path.Shape, a: path.Pt, p: path.Pt, b: path.Pt, h: f32, limit: f64) !void {
    const la = @sqrt((a.x - p.x) * (a.x - p.x) + (a.y - p.y) * (a.y - p.y));
    const lb = @sqrt((b.x - p.x) * (b.x - p.x) + (b.y - p.y) * (b.y - p.y));
    if (la == 0 or lb == 0) return;
    const u: [2]f64 = .{ (a.x - p.x) / la, (a.y - p.y) / la };
    const v: [2]f64 = .{ (b.x - p.x) / lb, (b.y - p.y) / lb };
    const tip = items.miterTip(.{ p.x, p.y }, u, v, h, limit) orelse return;
    // The outer side of the turn.
    const k: f32 = if (u[0] * v[1] - u[1] * v[0] > 0) 1 else -1;
    const n1 = normal(a, p, h);
    const n2 = normal(p, b, h);
    try s.contour(gpa, &.{
        p,
        .{ .x = p.x + k * n1.x, .y = p.y + k * n1.y },
        .{ .x = @floatCast(tip[0]), .y = @floatCast(tip[1]) },
        .{ .x = p.x + k * n2.x, .y = p.y + k * n2.y },
    });
}

/// Appends the triangles of the stroke of `pts` (device pixels) to `mesh`.
/// A projecting cap is a square cap. A miter longer than `limit` times the
/// width is a bevel.
pub fn strokeMesh(gpa: std.mem.Allocator, pts: []const path.Pt, wd: f32, cap: items.Cap, join: items.Join, limit: f64, closed: bool, mesh: *draw.Mesh) !void {
    var line: std.ArrayListUnmanaged(draw.strokes.Point) = .empty;
    defer line.deinit(gpa);
    try line.ensureTotalCapacity(gpa, pts.len);
    for (pts) |q| line.appendAssumeCapacity(.{ .x = q.x, .y = q.y });
    const parts = [_][]const draw.strokes.Point{line.items};
    try draw.strokes.stroke(gpa, &parts, 1, .{
        .width_px = wd,
        .cap = switch (cap) {
            .butt => .butt,
            .projecting => .square,
            .round => .round,
        },
        .join = switch (join) {
            .bevel => .bevel,
            .miter => .miter,
            .round => .round,
        },
        .miter_limit = @floatCast(limit),
        .closed = closed,
    }, &mesh.verts, &mesh.indices);
}

fn normal(a: path.Pt, b: path.Pt, h: f32) path.Pt {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const len = @sqrt(dx * dx + dy * dy);
    if (len == 0) return .{ .x = 0, .y = 0 };
    return .{ .x = -dy / len * h, .y = dx / len * h };
}

/// The matrix from a device point to the space of a paint: the inverse of
/// the painter, of the item, of the box of the item for `-units item`,
/// and of the transform of the paint. Null for a matrix with no inverse.
fn deviceToPaint(p: *const Painter, pt: *const paints_mod.Paint, sp: anytype) ?xform.Mat {
    const s = p.xf.s;
    // Device to canvas: v = x / s - ox.
    const dev: xform.Mat = .{ 1 / s, 0, 0, 1 / s, -p.xf.ox, -p.xf.oy };
    var m = xform.mul(xform.invert(sp.m) orelse return null, dev);
    if (pt.units == .item) {
        const bw = @max(sp.box[2] - sp.box[0], 1e-9);
        const bh = @max(sp.box[3] - sp.box[1], 1e-9);
        m = xform.mul(.{ 1 / bw, 0, 0, 1 / bh, -sp.box[0] / bw, -sp.box[1] / bh }, m);
    }
    if (pt.transform) |t| m = xform.mul(xform.invert(t) orelse return null, m);
    return m;
}

const GradCtx = struct {
    pt: *const paints_mod.Paint,
    inv: xform.Mat,

    fn at(ctx: *const anyopaque, x: f32, y: f32) [4]f32 {
        const g: *const GradCtx = @ptrCast(@alignCast(ctx));
        const q = xform.apply(g.inv, x, y);
        return g.pt.colorAt(g.pt.tAt(q[0], q[1]));
    }
};

const PatternCtx = struct {
    ph: *const image_mod.Photo,
    inv: xform.Mat,
    size: ?[2]f64,

    fn at(ctx: *const anyopaque, x: f32, y: f32) [4]f32 {
        const g: *const PatternCtx = @ptrCast(@alignCast(ctx));
        const q = xform.apply(g.inv, x + 0.5, y);
        const pw: f64 = @floatFromInt(g.ph.width);
        const phh: f64 = @floatFromInt(g.ph.height);
        // A tile is -size in the space of the paint, or the photo in pixels.
        const sz = g.size orelse .{ pw, phh };
        const u = @mod(q[0] / @max(sz[0], 1e-9), 1) * pw;
        const v = @mod(q[1] / @max(sz[1], 1e-9), 1) * phh;
        const ix: usize = @intFromFloat(std.math.clamp(@floor(u), 0, pw - 1));
        const iy: usize = @intFromFloat(std.math.clamp(@floor(v), 0, phh - 1));
        const o = (iy * g.ph.width + ix) * 4;
        if (o + 3 >= g.ph.pixels.len) return .{ 0, 0, 0, 0 };
        const px = g.ph.pixels[o .. o + 4];
        return .{ @as(f32, @floatFromInt(px[0])) / 255, @as(f32, @floatFromInt(px[1])) / 255, @as(f32, @floatFromInt(px[2])) / 255, @as(f32, @floatFromInt(px[3])) / 255 };
    }
};

pub const Painter = struct {
    w: *Widget,
    b: *scene.Builder,
    xf: Xf,
    fg: geom.Color,
    gpa: std.mem.Allocator,
    /// The photos of a paint that the canvas keeps, or null.
    photos: ?*@import("photouse.zig").PhotoUse = null,
    /// `patternKey` of this paint, at its first use.
    pattern_key: ?u64 = null,

    /// The photo of `name`, noted for the paint that the canvas keeps.
    fn photo(p: *Painter, name: []const u8) !?*image_mod.Photo {
        const ph = p.w.app.images.find(name);
        if (p.photos) |u| try u.note(p.gpa, name, ph);
        return ph;
    }

    /// The photos of the pattern paints of the canvas as one number. It
    /// notes them, because a shape that keeps its quads looks up none.
    fn patternKey(p: *Painter) u64 {
        if (p.pattern_key) |k| return k;
        var h: Key = .{};
        for (dataOf(p.w).paints.values()) |pt| {
            if (pt.kind != .pattern) continue;
            const ph = p.photo(pt.image) catch null;
            h.add(if (ph) |x| @as(u64, x.serial) << 32 | x.version else 0);
        }
        p.pattern_key = h.v;
        return h.v;
    }

    fn add(p: *Painter, q: scene.Quad) !void {
        if (!visibleClip(q.rect, p.xf.clip)) return;
        try p.b.scene.quads.append(p.b.gpa, q);
    }

    /// A mask with its origin moved from canvas units, or from the
    /// logical pixels of the window for `#x,y`, to device pixels; a cell
    /// of the pattern is one pixel of the canvas.
    pub fn deviceMask(p: *Painter, mask: path.Mask) path.Mask {
        var m = mask;
        // A window point is in logical pixels, which the zoom does not scale.
        const s: f32 = p.b.scale;
        m.ox = if (m.window) m.ox * s else p.xf.x(m.ox);
        m.oy = if (m.window) m.oy * s else p.xf.y(m.oy);
        m.window = false;
        m.cell = @floatCast(@max(p.xf.s, 1e-3));
        return m;
    }

    pub fn fillShape(p: *Painter, s: *const path.Shape, c: geom.Color, mask: ?path.Mask) !void {
        const mk = mask orelse return p.meshFill(s, colorF(c));
        const m = p.deviceMask(mk);
        if (try p.stippleMesh(s, colorF(c), m)) return;
        try path.fillMasked(p.gpa, &p.b.scene.quads, s, p.xf.clip, colorF(c), 1, m);
    }

    /// A fill with the color C where the stipple M has a set bit: one
    /// mesh with a tile of the image page, white where a bit is set. False
    /// when the page has no room.
    fn stippleMesh(p: *Painter, s: *const path.Shape, c: [4]f32, m: path.Mask) !bool {
        if (m.w == 0 or m.h == 0) {
            try p.meshFill(s, c);
            return true;
        }
        var h = std.hash.Wyhash.init(0x5717);
        h.update(m.bits);
        h.update(std.mem.asBytes(&m.w));
        h.update(std.mem.asBytes(&m.h));
        const key = h.final();
        const atlas = p.w.app.atlas;
        const place = atlas.imageAt(key) orelse blk: {
            const px = try p.gpa.alloc(u8, @as(usize, m.w) * m.h * 4);
            defer p.gpa.free(px);
            const stride = (m.w + 7) / 8;
            for (0..m.h) |y| for (0..m.w) |x| {
                const on = (m.bits[y * stride + x / 8] >> @intCast(x % 8)) & 1 == 1;
                @memset(px[(y * m.w + x) * 4 ..][0..4], if (on) 255 else 0);
            };
            break :blk (try atlas.image(key, m.w, m.h, px)) orelse return false;
        };
        // A device pixel x is in the cell floor((x - ox) / cell), and the
        // mesh reads its center, x + 0.5.
        const inv = 1 / m.cell;
        return p.paintMesh(s, .{
            .kind = @backingInt(raster_lib.MeshPaint.tile),
            .radii = .{ inv, 0, 0, inv },
            .border = .{ (-0.5 - m.ox) * inv, (-0.5 - m.oy) * inv, 0, 0 },
            .border_color = .{ place[0], place[1], @floatFromInt(m.w), @floatFromInt(m.h) },
            .color = c,
        }, 1);
    }

    /// The mesh of `s` with a paint.
    fn paintMesh(p: *Painter, s: *const path.Shape, paint: scene.Builder.MeshPaintFields, opacity: f32) !bool {
        var mesh: draw.Mesh = .{};
        defer mesh.deinit(p.gpa);
        try path.mesh(p.gpa, s, &mesh);
        try p.b.meshPaint(&mesh, paint, opacity, p.xf.clip);
        return true;
    }

    /// A fill with a gradient PT through the matrix M from a device point
    /// to the paint: one mesh with the ramp row of PT. False when the
    /// image page has no room.
    fn rampMesh(p: *Painter, s: *const path.Shape, pt: *const paints_mod.Paint, m: xform.Mat, opacity: f32) !bool {
        const row = (try p.rampRow(pt)) orelse return false;
        const rshape: raster_lib.RampShape = switch (pt.kind) {
            .linear => .linear,
            .radial => .radial,
            else => .conic,
        };
        const spread: raster_lib.RampSpread = switch (pt.spread) {
            .pad => .pad,
            .repeat => .repeat,
            .reflect => .reflect,
        };
        var paint: scene.Builder.MeshPaintFields = .{
            .kind = @backingInt(raster_lib.MeshPaint.ramp),
            .radii = .{ @floatCast(m[0]), @floatCast(m[1]), @floatCast(m[2]), @floatCast(m[3]) },
            .border = .{ @floatCast(m[4]), @floatCast(m[5]), @floatFromInt(@backingInt(rshape)), @floatFromInt(@backingInt(spread)) },
            .border_color = switch (pt.kind) {
                .linear => .{ @floatCast(pt.from[0]), @floatCast(pt.from[1]), @floatCast(pt.to[0]), @floatCast(pt.to[1]) },
                .radial => .{ @floatCast(pt.center[0]), @floatCast(pt.center[1]), @floatCast(pt.radius), 0 },
                else => .{ @floatCast(pt.center[0]), @floatCast(pt.center[1]), @floatCast(pt.angle), 0 },
            },
            .uv = .{ row[0], row[1], 0 },
        };
        if (pt.kind == .radial) if (pt.focus) |fc| {
            paint.focus = .{ @floatCast(fc[0]), @floatCast(fc[1]) };
            paint.uv[2] = 1;
        };
        return p.paintMesh(s, paint, opacity);
    }

    /// A fill with the pattern PT through the matrix M from a device
    /// point to the paint: one mesh with the photo as a tile of the image
    /// page. False when the page has no room for the photo.
    fn patternMesh(p: *Painter, s: *const path.Shape, pt: *const paints_mod.Paint, ph: *const image_mod.Photo, m: xform.Mat, opacity: f32) !bool {
        if (ph.pixels.len < @as(usize, ph.width) * ph.height * 4) return false;
        var h = std.hash.Wyhash.init(0x9a77);
        h.update(ph.name);
        h.update(std.mem.asBytes(&ph.serial));
        h.update(std.mem.asBytes(&ph.version));
        h.update(std.mem.asBytes(&ph.width));
        h.update(std.mem.asBytes(&ph.height));
        const key = h.final();
        const atlas = p.w.app.atlas;
        const place = atlas.imageAt(key) orelse
            ((try atlas.image(key, ph.width, ph.height, ph.pixels[0 .. @as(usize, ph.width) * ph.height * 4])) orelse return false);
        // A tile is -size in the space of the paint, or the photo in
        // pixels: scale the paint space to the texels of the photo.
        const pw: f64 = @floatFromInt(ph.width);
        const phh: f64 = @floatFromInt(ph.height);
        const sz = pt.size orelse .{ pw, phh };
        const sx = pw / @max(sz[0], 1e-9);
        const sy = phh / @max(sz[1], 1e-9);
        return p.paintMesh(s, .{
            .kind = @backingInt(raster_lib.MeshPaint.tile),
            .radii = .{ @floatCast(m[0] * sx), @floatCast(m[1] * sy), @floatCast(m[2] * sx), @floatCast(m[3] * sy) },
            .border = .{ @floatCast(m[4] * sx), @floatCast(m[5] * sy), 0, 0 },
            .border_color = .{ place[0], place[1], @floatFromInt(ph.width), @floatFromInt(ph.height) },
        }, opacity);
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
        // A stroke with no stipple is one mesh of the drawing API
        // (docs/dev/drawing-api.md, step 6): the triangles of the stroke
        // code, with the dash pieces of the item.
        if (col.outline_mask == null) {
            var mesh: draw.Mesh = .{};
            defer mesh.deinit(p.gpa);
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
                try dashPieces(p.gpa, all.items, col.dash, @floatCast(p.xf.s), wd, col.dash_offset, &pieces);
                for (pieces.items) |x| try strokeMesh(p.gpa, x, wd, cap, join, col.miter_limit, false, &mesh);
            } else try strokeMesh(p.gpa, pts, wd, cap, join, col.miter_limit, closed, &mesh);
            try p.b.meshDevice(&mesh, colorF(c), 1, wd / 2, p.xf.clip);
            return;
        }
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
            try dashPieces(p.gpa, all.items, col.dash, @floatCast(p.xf.s), wd, col.dash_offset, &pieces);
            for (pieces.items) |x| try strokeInto(p.gpa, &s, x, wd, cap, join, col.miter_limit, false);
        } else try strokeInto(p.gpa, &s, pts, wd, cap, join, col.miter_limit, closed);
        try p.fillShape(&s, c, col.outline_mask);
    }

    /// A shape with a transform (ztk#1241), and a path item (ztk#1252):
    /// its subpaths in item space (`pathitem.segsOf`), flattened at a
    /// quarter of a device pixel, each point mapped by the matrix and
    /// then to device pixels, filled by the fill rule and stroked. The
    /// width of the stroke scales by the scale of the matrix. Ticket B2
    /// makes the stroke follow a skew.
    fn vector(p: *Painter, it: *ItemT, col: Colors, m: xform.Mat) !void {
        const a = &it.style.attr;
        const k = xform.scaleOf(m) * p.xf.s;
        const segs = (try pathitem.segsOf(p.gpa, it)) orelse return;
        defer p.gpa.free(segs);
        var f = try pathdata.flatten(p.gpa, segs, 0.25 / @max(k, 1e-6));
        defer f.deinit(p.gpa);
        var dev: std.ArrayListUnmanaged(path.Pt) = .empty;
        defer dev.deinit(p.gpa);
        for (f.all) |q| {
            const g = xform.apply(m, q[0], q[1]);
            try dev.append(p.gpa, .{ .x = p.xf.x(g[0]), .y = p.xf.y(g[1]) });
        }
        // The device points of each subpath.
        const Sub = struct { pts: []const path.Pt, closed: bool };
        var subs: std.ArrayListUnmanaged(Sub) = .empty;
        defer subs.deinit(p.gpa);
        var at: usize = 0;
        for (f.subs) |s| {
            try subs.append(p.gpa, .{ .pts = dev.items[at .. at + s.pts.len], .closed = s.closed });
            at += s.pts.len;
        }
        var sc = col;
        sc.width = col.width * xform.scaleOf(m);
        if (it.type == .line and a.strokes.len == 0) {
            // A line strokes with its fill color.
            sc.outline = col.fill;
            sc.outline_mask = col.fill_mask;
            for (subs.items) |s| try p.stroke(s.pts, sc, a.cap, a.join, false);
            return;
        }
        const fills = switch (it.type) {
            .arc => a.arc_style != .arc,
            .line => false,
            else => true,
        };
        const rule: path.Rule = if (it.type == .path) (if (a.fill_rule == .evenodd) .evenodd else .nonzero) else .@"union";
        const cap: items.Cap = if (it.type == .path) a.cap else .butt;
        const join: items.Join = switch (it.type) {
            .path, .polygon => a.join,
            .arc => .bevel,
            else => .miter,
        };
        var arena = std.heap.ArenaAllocator.init(p.gpa);
        defer arena.deinit();
        const ar = arena.allocator();
        var msg: []const u8 = "";
        var buf: [256]u8 = undefined;
        const space: Space = .{ .p = p, .m = m, .box = pathitem.bounds(f) orelse .{ 0, 0, 1, 1 } };
        if (fills) {
            var sh: path.Shape = .{ .rule = rule };
            defer sh.deinit(p.gpa);
            for (subs.items) |s| try sh.contour(p.gpa, s.pts);
            if (a.fills.len > 0) {
                const layers = paintlist.parse(ar, a.fills, false, p.w.app.scaling, &msg, &buf) catch &.{};
                const fo = a.opacity * a.fill_opacity;
                for (layers) |l| try p.fillLayer(&sh, l.paint, col.fill, l.opacity * fo, space);
            } else if (col.fill) |fc| try p.fillShape(&sh, fc, col.fill_mask);
        }
        if (a.strokes.len > 0) {
            const layers = paintlist.parse(ar, a.strokes, true, p.w.app.scaling, &msg, &buf) catch &.{};
            const so = a.opacity * a.stroke_opacity;
            const base = if (it.type == .line) col.fill else col.outline;
            for (layers) |l| {
                var lc = sc;
                if (l.width) |wd| lc.width = wd * xform.scaleOf(m);
                if (l.dash) |dsh| lc.dash = dsh;
                if (l.miterlimit) |ml| lc.miter_limit = ml;
                if (l.dash != null or l.dashoffset != 0) lc.dash_offset = @floatCast(l.dashoffset);
                if (!(lc.width > 0)) continue;
                var sh: path.Shape = .{};
                defer sh.deinit(p.gpa);
                for (subs.items) |s| try p.strokeShape(&sh, s.pts, lc, l.cap orelse cap, l.join orelse join, s.closed and it.type != .line);
                try p.fillLayer(&sh, l.paint, base, l.opacity * so, space);
            }
        } else if (col.outline != null and col.width > 0) {
            for (subs.items) |s| try p.stroke(s.pts, sc, cap, join, s.closed);
        }
    }

    /// The spaces of a paint: the matrix of the item and the box of the
    /// item in item space, for `-units item`.
    const Space = struct { p: *Painter, m: xform.Mat, box: [4]f64 };

    /// Fills `sh` with one paint layer: a paint of `CANVAS paint`, a
    /// color, or with no paint (or a paint that went away) the color of
    /// the item.
    fn fillLayer(p: *Painter, sh: *const path.Shape, name: []const u8, item_color: ?geom.Color, opacity: f64, sp: Space) !void {
        const op: f32 = @floatCast(std.math.clamp(opacity, 0, 1));
        if (name.len > 0) if (dataOf(p.w).paints.get(name)) |pt| {
            if (pt.kind == .pattern) {
                const ph = try p.photo(pt.image) orelse return;
                if (ph.width == 0 or ph.height == 0) return;
                const inv = deviceToPaint(p, pt, sp) orelse return;
                if (try p.patternMesh(sh, pt, ph, inv, op)) return;
                var ctx: PatternCtx = .{ .ph = ph, .inv = inv, .size = pt.size };
                try path.fillShaded(p.gpa, &p.b.scene.quads, sh, p.xf.clip, .{ .ctx = &ctx, .at = PatternCtx.at, .step = 1 }, op);
                return;
            }
            const inv = deviceToPaint(p, pt, sp) orelse return;
            if (try p.rampMesh(sh, pt, inv, op)) return;
            var ctx: GradCtx = .{ .pt = pt, .inv = inv };
            const step: u32 = if (pt.kind == .linear) 16 else 4;
            try path.fillShaded(p.gpa, &p.b.scene.quads, sh, p.xf.clip, .{ .ctx = &ctx, .at = GradCtx.at, .step = step }, op);
            return;
        };
        const c = (if (name.len > 0) geom.Color.parseTkAlpha(name) else null) orelse item_color orelse return;
        var cf = colorF(c);
        cf[3] *= op;
        try p.meshFill(sh, cf);
    }

    /// A picture item: the meshes of its picture, from the units of the
    /// picture at the point of the item, through the transform of the
    /// item, to device pixels. The picture keeps its meshes, so a move or
    /// a scroll makes no new triangles.
    fn picture(p: *Painter, it: *ItemT) !void {
        const c = it.coords();
        if (c.len < 2) return;
        const pic = p.w.app.pictures.get(it.style.attr.picture) orelse return;
        const t = it.style.attr.transform orelse xform.identity;
        const item_m: draw.Mat = .{ .a = t[0], .b = t[1], .c = t[2], .d = t[3], .e = t[4], .f = t[5] };
        const m = draw.Mat.scale(p.xf.s, p.xf.s).mul(draw.Mat.translate(p.xf.ox, p.xf.oy)).mul(item_m).mul(draw.Mat.translate(c[0], c[1]));
        const b = p.b;
        const off = b.off;
        const scale = b.scale;
        const clip = b.clip;
        defer {
            b.off = off;
            b.scale = scale;
            b.clip = clip;
        }
        b.off = .{};
        b.scale = 1;
        b.clip = p.xf.clip;
        const res = @import("../drawcmd.zig").res(p.w.app);
        try b.pictureWith(pic, m, &res);
    }

    /// A fill with one color as a mesh of the drawing API.
    fn meshFill(p: *Painter, s: *const path.Shape, c: [4]f32) !void {
        var m: draw.Mesh = .{};
        defer m.deinit(p.gpa);
        try path.mesh(p.gpa, s, &m);
        try p.b.meshDevice(&m, c, 1, 0, p.xf.clip);
    }

    /// The stroke of a polyline into `sh`, with the dashes of `col`.
    fn strokeShape(p: *Painter, sh: *path.Shape, pts: []const path.Pt, col: Colors, cap: items.Cap, join: items.Join, closed: bool) !void {
        if (pts.len < 2) return;
        const wd: f32 = @floatCast(@max(col.width, 1) * p.xf.s);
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
            try dashPieces(p.gpa, all.items, col.dash, @floatCast(p.xf.s), wd, col.dash_offset, &pieces);
            for (pieces.items) |x| try strokeInto(p.gpa, sh, x, wd, cap, join, col.miter_limit, false);
        } else try strokeInto(p.gpa, sh, pts, wd, cap, join, col.miter_limit, closed);
    }

    /// The zoom of the view: canvas units to logical pixels.
    fn zoom(p: *const Painter) f64 {
        return p.xf.s / p.b.scale;
    }

    /// The device points of the coordinates. A stroke of an odd width
    /// moves by half a logical pixel, so it covers whole pixels as in Tk.
    fn points(p: *Painter, c: []const f64, half: bool, out: *std.ArrayListUnmanaged(path.Pt)) !void {
        const off: f64 = if (half) 0.5 / p.zoom() else 0;
        var i: usize = 0;
        while (i + 1 < c.len) : (i += 2) try out.append(p.gpa, .{ .x = p.xf.x(c[i] + off), .y = p.xf.y(c[i + 1] + off) });
    }

    /// Paints an item whose box is under one device pixel on both sides as
    /// one box quad (`lod.zig`). False for a larger item, or for one that
    /// has to paint in full. The quad is the whole pixel at the center of
    /// the box, with the alpha times the area that the item covers: a quad
    /// of the size of the item gets more coverage from the renderers than
    /// its area.
    fn speck(p: *Painter, it: *ItemT) !bool {
        // The sides of a box are whole canvas units, so with a unit of one
        // pixel or more no item is under a pixel.
        const s = p.xf.s;
        if (s >= 1) return false;
        const bx = itemBox(p.w, it) orelse return false;
        const wd = (@as(f64, @floatFromInt(bx[2])) - @as(f64, @floatFromInt(bx[0]))) * s;
        const ht = (@as(f64, @floatFromInt(bx[3])) - @as(f64, @floatFromInt(bx[1]))) * s;
        if (wd >= 1 or ht >= 1) return false;
        const ink = (try lod.ink(p.gpa, it, colorsOf(p.w, it, p.fg))) orelse return false;
        const area = @min(ink.area * s * s, wd * ht);
        const c = ink.color orelse return true;
        if (!(area > 0)) return true;
        var cf = colorF(c);
        cf[3] *= @floatCast(area);
        const x = @floor(p.xf.x((@as(f64, @floatFromInt(bx[0])) + @as(f64, @floatFromInt(bx[2]))) / 2));
        const y = @floor(p.xf.y((@as(f64, @floatFromInt(bx[1])) + @as(f64, @floatFromInt(bx[3]))) / 2));
        try p.add(quad(.{ x, y, 1, 1 }, p.xf.clip, cf));
        return true;
    }

    /// Paints an item that no -clip cuts and that cuts no other item. A
    /// clip needs the true shapes, so those items have no box quad.
    fn itemFree(p: *Painter, it: *ItemT) !void {
        if (!try p.speck(it)) try p.itemOwn(it);
    }

    /// A solid box in canvas units, such as an artboard.
    pub fn solidBox(p: *Painter, box: [4]f64, c: geom.Color) !void {
        const x0 = p.xf.x(box[0]);
        const y0 = p.xf.y(box[1]);
        const r: [4]f32 = .{ x0, y0, p.xf.x(box[2]) - x0, p.xf.y(box[3]) - y0 };
        if (!visibleClip(r, p.xf.clip)) return;
        try p.add(quad(r, p.xf.clip, colorF(c)));
    }

    /// A solid box in device pixels, such as a guide.
    pub fn deviceBox(p: *Painter, r: [4]f32, c: geom.Color) !void {
        try p.add(quad(r, p.xf.clip, colorF(c)));
    }

    /// A line between two points in device pixels, `wd` pixels wide.
    pub fn deviceLine(p: *Painter, a: [2]f32, b: [2]f32, wd: f32, c: geom.Color) !void {
        var mesh: draw.Mesh = .{};
        defer mesh.deinit(p.gpa);
        const pts = [2]path.Pt{ .{ .x = a[0], .y = a[1] }, .{ .x = b[0], .y = b[1] } };
        try strokeMesh(p.gpa, &pts, wd, .butt, .miter, items.miter_limit_default, false, &mesh);
        try p.b.meshDevice(&mesh, colorF(c), 1, wd / 2, p.xf.clip);
    }

    /// Paints an item with its -clip (ztk#1257, `clipcut.zig`). An item
    /// that a -clip names does not draw.
    pub fn item(p: *Painter, it: *ItemT) !void {
        const d = @import("canvas.zig").dataOf(p.w);
        const target = switch (try clipOf(p.w, it)) {
            .none => return p.itemFree(it),
            .clip => return,
            .by => |t| t,
        };
        // A widget recording does not see the cut.
        if (p.b.record) |r| r.broken = true;
        const sc = p.b.scene;
        const q0 = sc.quads.items.len;
        const p0 = sc.mesh_pts.items.len;
        const ix0 = sc.mesh_idx.items.len;
        // The paint of both, with no color, is the key of the kept cut: a
        // change of the colors of the item recolors the kept cut, and a
        // change of a shape, a move, or a zoom cuts again.
        try p.itemOwn(target);
        var key: std.ArrayListUnmanaged(u8) = .empty;
        defer key.deinit(p.gpa);
        try clipcut.shapeBytes(p.gpa, sc, q0, p0, ix0, &key);
        const q1 = sc.quads.items.len;
        const p1 = sc.mesh_pts.items.len;
        const ix1 = sc.mesh_idx.items.len;
        try p.itemOwn(it);
        try clipcut.shapeBytes(p.gpa, sc, q1, p1, ix1, &key);
        const now = colorWords(colorsOf(p.w, it, p.fg));
        if (d.kept_cuts.getPtr(it)) |k| {
            if (k.same(key.items) and recolorQuads(k.quads, k.colors, now)) {
                k.colors = now;
                d.cut_clock +%= 1;
                k.used = d.cut_clock;
                const frame = if (sc.quads.items.len > q1) sc.quads.items[q1].clip else [4]f32{ 0, 0, 0, 0 };
                return clipcut.put(p.gpa, sc, q0, p0, ix0, k, frame);
            }
        }
        sc.quads.shrinkRetainingCapacity(q0);
        sc.mesh_pts.shrinkRetainingCapacity(p0);
        sc.mesh_idx.shrinkRetainingCapacity(ix0);
        try p.itemOwn(target);
        var clip = (try clipcut.take(p.gpa, sc, q0, p0, ix0)) orelse return;
        defer clip.deinit(p.gpa);
        const q2 = sc.quads.items.len;
        try p.itemOwn(it);
        try clipcut.cut(p.gpa, sc, q2, &clip);
        d.cut_clock +%= 1;
        try clipcut.keep(p.gpa, &d.kept_cuts, it, key.items, now, d.cut_clock, clip.box, sc, q0, p0, ix0);
    }

    pub fn itemOwn(p: *Painter, it: *ItemT) !void {
        switch (it.type) {
            .rectangle, .oval, .polygon, .line, .arc, .path => {},
            else => return p.itemPaint(it),
        }
        const sc = p.b.scene;
        const key = shapeKey(p, it);
        const mesh_kind = @backingInt(scene.Kind.mesh);
        const anchor = p.anchorOf(it);
        const col_now = colorWords(colorsOf(p.w, it, p.fg));
        if (key == it.shapeKey() and key != 0 and movable(it, anchor) and recolor(it, col_now)) {
            // A widget recording sees only the calls of the Builder, and
            // this copy makes none: the widget keeps no picture of this
            // paint. A canvas that changes paints each frame anyway.
            if (p.b.record) |r| r.broken = true;
            // A replay: the mesh points and indices go to the end of the
            // scene, and each mesh quad moves to them.
            const pt0: u32 = @intCast(sc.mesh_pts.items.len);
            const ix0: u32 = @intCast(sc.mesh_idx.items.len);
            // The item moved since the paint was kept: the paint moves too.
            const was = it.shapeAnchor();
            const dx: f32 = @floatCast(anchor[0] - was[0]);
            const dy: f32 = @floatCast(anchor[1] - was[1]);
            const moved = dx != 0 or dy != 0;
            try sc.mesh_pts.appendSlice(p.gpa, it.shapePts());
            if (moved) for (sc.mesh_pts.items[pt0..]) |*m| {
                m[0] += dx;
                m[1] += dy;
            };
            const idx = it.shapeIdx();
            try sc.mesh_idx.ensureUnusedCapacity(p.gpa, idx.len);
            for (sc.mesh_idx.addManyAsSliceAssumeCapacity(idx.len), idx) |*d, k| d.* = pt0 + k;
            const first = sc.quads.items.len;
            try sc.quads.appendSlice(p.gpa, it.shapeQuads());
            for (sc.quads.items[first..]) |*q| {
                if (q.kind == mesh_kind) q.mesh[0] += ix0;
                if (moved) {
                    q.rect[0] += dx;
                    q.rect[1] += dy;
                    // The hash of the points of a mesh tells the damage
                    // that the mesh is another one.
                    if (q.kind == mesh_kind) q.uv[0] = @bitCast(@as(u32, @bitCast(q.uv[0])) ^ @as(u32, @truncate(std.hash.Wyhash.hash(0, std.mem.asBytes(&[2]f32{ dx, dy })))));
                }
            }
            return;
        }
        const at = sc.quads.items.len;
        const pt_at = sc.mesh_pts.items.len;
        const ix_at = sc.mesh_idx.items.len;
        const nodes_at = sc.nodes.items.len;
        const back_at = sc.backdrops.items.len;
        try p.itemPaint(it);
        const gpa = p.w.app.gpa;
        // A paint that adds a node or a backdrop keeps no cache: the copy
        // has only the quads and the mesh.
        if (sc.nodes.items.len != nodes_at or sc.backdrops.items.len != back_at) {
            it.freeShape(gpa);
            return;
        }
        // The cache keeps the mesh relative to the item, so a replay can
        // put it anywhere in a later scene.
        const n = sc.quads.items.len - at;
        var buf: [16]scene.Quad = undefined;
        const rel: []scene.Quad = if (n <= buf.len) buf[0..n] else gpa.alloc(scene.Quad, n) catch {
            it.freeShape(gpa);
            return;
        };
        defer if (n > buf.len) gpa.free(rel);
        @memcpy(rel, sc.quads.items[at..]);
        for (rel) |*q| if (q.kind == mesh_kind) {
            q.mesh[0] -= @intCast(ix_at);
        };
        const idx_src = sc.mesh_idx.items[ix_at..];
        const idx_rel = gpa.alloc(u32, idx_src.len) catch {
            it.freeShape(gpa);
            return;
        };
        defer gpa.free(idx_rel);
        for (idx_src, idx_rel) |k, *o| o.* = k - @as(u32, @intCast(pt_at));
        it.setShape(gpa, key, anchor, col_now, rel, sc.mesh_pts.items[pt_at..], idx_rel);
    }

    /// The key of the paint of a shape: each input of `itemPaint` for the
    /// type, the colors after the state and the theme, and the transform.
    fn shapeKey(p: *Painter, it: *const ItemT) u64 {
        var h: Key = .{};
        h.add(@backingInt(it.type));
        // The coordinates relative to the first point: an item that moves
        // keeps its key, and the replay moves its paint (`movable`).
        const c = it.coords();
        h.add(c.len);
        for (c, 0..) |v, i| h.add(v - c[i & 1]);
        const style = it.style;
        // A shape with paint layers paints again after a change of a paint.
        // The same holds for the photo of a pattern. A ramp quad has the
        // place of its row in the image page, and a pattern that of its
        // photo, which a restart of the atlas moves.
        if (style.attr.fills.len > 0 or style.attr.strokes.len > 0) {
            h.add(dataOf(p.w).paint_epoch);
            h.add(p.patternKey());
            h.add(p.w.app.atlas.epoch());
        }
        // The commands of a path: equal points can be other curves.
        if (it.type == .path) for (it.ex().segs) |sg| {
            h.add(@backingInt(sg));
            if (sg == .arc) {
                for ([_]f64{ sg.arc.rx, sg.arc.ry, sg.arc.rot }) |v| h.add(v);
                h.add(sg.arc.large);
                h.add(sg.arc.sweep);
            }
        };
        // The hash of a shared style has the text of each option.
        h.add(if (style.interned) style.hash else style.contentHash());
        // Only whether each color is there: a change of a color keeps the
        // shape (`recolor`).
        const col = colorsOf(p.w, it, p.fg);
        h.add(col.fill != null);
        h.add(col.outline != null);
        h.add(col.width);
        h.add(col.dash.n);
        h.add(col.dash.chars);
        h.add(col.dash_offset);
        for (col.dash.v[0..col.dash.n]) |v| h.add(v);
        // The stipples after the state, and their origins.
        for ([_]?path.Mask{ col.fill_mask, col.outline_mask }) |m| {
            h.add(m != null);
            if (m) |x| {
                h.add(@intFromPtr(x.bits.ptr));
                h.add(x.ox);
                h.add(x.oy);
            }
        }
        h.add(p.xf.s);
        for (p.xf.clip) |v| h.add(v);
        return if (h.v == 0) 1 else h.v;
    }

    /// A color as one word: 0 for none, else bit 32 and the bytes.
    fn colorWord(x: ?geom.Color) u64 {
        return if (x) |v| @as(u64, 1) << 32 | @as(u32, @bitCast([4]u8{ v.r, v.g, v.b, v.a })) else 0;
    }

    fn colorWords(col: Colors) [2]u64 {
        return .{ colorWord(col.fill), colorWord(col.outline) };
    }

    /// The color of a quad for a color word, as the scene builder makes it.
    fn quadColor(wd: u64) [4]f32 {
        const b: [4]u8 = @bitCast(@as(u32, @truncate(wd)));
        return .{ @as(f32, @floatFromInt(b[0])) / 255, @as(f32, @floatFromInt(b[1])) / 255, @as(f32, @floatFromInt(b[2])) / 255, @as(f32, @floatFromInt(b[3])) / 255 };
    }

    /// Gives the kept paint the colors NOW when only the colors changed:
    /// each color of a quad that is exactly the old fill or the old outline
    /// takes the new one. A quad of another kind, a color that is neither
    /// (an opacity, a tint, a gradient), or an old fill equal to the old
    /// outline with new colors that differ: the item paints again.
    fn recolor(it: *ItemT, now: [2]u64) bool {
        if (!recolorQuads(it.shapeQuads(), it.shapeColors(), now)) return false;
        it.setShapeColors(now);
        return true;
    }

    /// `recolor` on the quads QS, painted with the color words WAS: false,
    /// with QS kept, when a quad has a color that is neither.
    fn recolorQuads(qs: []scene.Quad, was: [2]u64, now: [2]u64) bool {
        if (was[0] == now[0] and was[1] == now[1]) return true;
        // The key has whether each color is there, so both words are not 0.
        if (was[0] == was[1] and now[0] != now[1]) return false;
        const old = [2][4]f32{ quadColor(was[0]), quadColor(was[1]) };
        const new = [2][4]f32{ quadColor(now[0]), quadColor(now[1]) };
        const Pick = struct {
            fn of(v: [4]f32, o: [2][4]f32) ?usize {
                for (o, 0..) |x, k| if (@reduce(.And, @as(@Vector(4, f32), x) == @as(@Vector(4, f32), v))) return k;
                return null;
            }
        };
        const box_kind = @backingInt(scene.Kind.box);
        const mesh_kind = @backingInt(scene.Kind.mesh);
        for (qs) |q| {
            if (q.kind != box_kind and q.kind != mesh_kind) return false;
            if (Pick.of(q.fill, old) == null) return false;
            if (q.kind == box_kind) {
                if (!@reduce(.And, @as(@Vector(4, f32), q.fill2) == @as(@Vector(4, f32), q.fill))) return false;
                const bordered = q.border[0] != 0 or q.border[1] != 0 or q.border[2] != 0 or q.border[3] != 0;
                if (bordered and Pick.of(q.border_color, old) == null) return false;
            }
        }
        for (qs) |*q| {
            const k = Pick.of(q.fill, old).?;
            q.fill = new[k];
            if (q.kind == box_kind) {
                q.fill2 = new[k];
                if (Pick.of(q.border_color, old)) |b| q.border_color = new[b];
            }
        }
        return true;
    }

    /// A kept paint that the item moved can move only when the position of
    /// each quad is in its rect and its mesh points, and only by whole
    /// pixels: the paint snaps its edges at its own place, so a move by a
    /// part of a pixel paints again. A ramp keeps the place of its gradient
    /// in other fields, so it paints again too.
    fn movable(it: *const ItemT, anchor: [2]f64) bool {
        const was = it.shapeAnchor();
        const dx = anchor[0] - was[0];
        const dy = anchor[1] - was[1];
        if (dx == 0 and dy == 0) return true;
        // The paint snaps edges to the pixels at its own place, so only a
        // move by whole pixels gives the pixels of a new paint.
        if (dx != @round(dx) or dy != @round(dy)) return false;
        for (it.shapeQuads()) |q| switch (q.kind) {
            @backingInt(scene.Kind.box), @backingInt(scene.Kind.shadow), @backingInt(scene.Kind.mesh), @backingInt(scene.Kind.glyph) => {},
            else => return false,
        };
        return true;
    }

    /// The device pixel of the first point of an item: the logical point
    /// of the transform at the scale of the scene. A replay moves the
    /// kept paint by the whole pixels between two anchors.
    fn anchorOf(p: *const Painter, it: *const ItemT) [2]f64 {
        const c = it.coords();
        if (c.len < 2) return .{ 0, 0 };
        const s: f64 = p.b.scale;
        return .{ (c[0] + p.xf.ox) * p.xf.s * s, (c[1] + p.xf.oy) * p.xf.s * s };
    }

    /// A hash of words: each step is one product of 128 bits, as in wyhash.
    /// A hash of bytes copies each small field into its block first.
    const Key = struct {
        v: u64 = 0x689,

        fn add(k: *Key, x: anytype) void {
            const w: u64 = switch (@typeInfo(@TypeOf(x))) {
                .float => |f| if (f.bits == 64) @bitCast(x) else @as(u32, @bitCast(x)),
                .bool => @intFromBool(x),
                .comptime_int => x,
                .int => |t| @as(@Int(.unsigned, t.bits), @bitCast(x)),
                else => @compileError("no words for " ++ @typeName(@TypeOf(x))),
            };
            const m = @as(u128, w ^ 0xa0761d6478bd642f) * (k.v ^ 0xe7037ed1a0b428db);
            k.v = @as(u64, @truncate(m)) ^ @as(u64, @truncate(m >> 64));
        }
    };

    /// The texels of a ramp row: the color of the paint at 256 values of t
    /// from 0 to 1, RGBA bytes.
    const ramp_texels = 256;

    /// The place of the ramp row of the gradient PT in the image page of
    /// the atlas, made on its first use; null when the page cannot hold it.
    fn rampRow(p: *Painter, pt: *const paints_mod.Paint) !?[4]f32 {
        var h = std.hash.Wyhash.init(0x7a3b);
        for (pt.stops) |s| {
            h.update(std.mem.asBytes(&s.offset));
            h.update(std.mem.sliceAsBytes(&s.color));
        }
        const key = h.final();
        const atlas = p.w.app.atlas;
        if (atlas.imageAt(key)) |uv| return uv;
        var px: [ramp_texels * 4]u8 = undefined;
        for (0..ramp_texels) |i| {
            const c = pt.colorAt(@as(f64, @floatFromInt(i)) / (ramp_texels - 1));
            for (0..4) |k| px[i * 4 + k] = @intFromFloat(@round(std.math.clamp(c[k], 0, 1) * 255));
        }
        return try atlas.image(key, ramp_texels, 1, &px);
    }

    /// A rectangle or a circle whose `-fills` are colors and gradients
    /// (not patterns), with no transform, `-strokes`, stipple, dash, or
    /// blend: one box for each color layer, one ramp quad for each
    /// gradient, and the outline as the border of a box, as for a
    /// rectangle with `-fill`. A ramp quad has the matrix from device
    /// pixels to the space of the paint and the geometry of the gradient,
    /// and reads its colors from a row of the image page (`rampRow`), so
    /// the GPU draws a few quads, not a span for each row. False when the
    /// item does not qualify.
    /// SHAPE is a rounded rect of a path (`roundRect`): x0, y0, x1, y1, and
    /// the radius, in canvas units, with no outline; null for the corners
    /// of a rectangle or a circle. A path with no `-fills` is its fill
    /// color, which has the opacities in it.
    fn boxFills(p: *Painter, it: *ItemT, col: Colors, shape: ?[5]f64) !bool {
        const a = &it.style.attr;
        const c = it.coords();
        const has_out = col.outline != null and col.width > 0;
        if (a.strokes.len > 0 or c.len < 4 or col.fill_mask != null or col.outline_mask != null or (has_out and col.dash.n >= 2)) return false;
        if (shape != null and has_out) return false;
        const k: [4]f64 = if (shape) |sh| sh[0..4].* else items.corners(c);
        const circle = shape == null and it.type == .oval and @abs((k[2] - k[0]) - (k[3] - k[1])) < 0.5;
        if (shape == null and it.type != .rectangle and !circle) return false;
        var arena = std.heap.ArenaAllocator.init(p.gpa);
        defer arena.deinit();
        var msg: []const u8 = "";
        var buf: [256]u8 = undefined;
        const one: [1]paintlist.Layer = .{.{}};
        const layers = if (a.fills.len == 0) one[0..] else paintlist.parse(arena.allocator(), a.fills, false, p.w.app.scaling, &msg, &buf) catch return false;
        const paints = &dataOf(p.w).paints;
        for (layers) |l| {
            if (l.blend != .normal) return false;
            if (l.paint.len == 0) continue;
            if (paints.get(l.paint)) |pt| {
                if (pt.kind == .pattern) return false;
            } else if (geom.Color.parseTkAlpha(l.paint) == null) return false;
        }
        const s = p.xf.s;
        const fr: [4]f32 = .{ p.xf.x(k[0]), p.xf.y(k[1]), @floatCast((k[2] - k[0]) * s), @floatCast((k[3] - k[1]) * s) };
        const rad: f32 = if (shape) |sh| @floatCast(sh[4] * s) else if (circle) @min(fr[2], fr[3]) / 2 else 0;
        // The color of an item with no `-fills` has its opacities.
        const fo = if (a.fills.len == 0) 1 else a.opacity * a.fill_opacity;
        const space: Space = .{ .p = p, .m = xform.identity, .box = k };
        if (fr[2] > 0 and fr[3] > 0) for (layers) |l| {
            const op: f32 = @floatCast(std.math.clamp(l.opacity * fo, 0, 1));
            if (l.paint.len > 0) if (paints.get(l.paint)) |pt| {
                const m = deviceToPaint(p, pt, space) orelse continue;
                const uv = (try p.rampRow(pt)) orelse return false;
                var q = quad(fr, p.xf.clip, .{ @floatCast(m[0]), @floatCast(m[1]), @floatCast(m[2]), @floatCast(m[3]) });
                q.kind = @backingInt(scene.Kind.ramp);
                q.radii = @splat(rad);
                const rshape: raster_lib.RampShape = switch (pt.kind) {
                    .linear => .linear,
                    .radial => .radial,
                    else => .conic,
                };
                const spread: raster_lib.RampSpread = switch (pt.spread) {
                    .pad => .pad,
                    .repeat => .repeat,
                    .reflect => .reflect,
                };
                q.fill2 = .{ @floatCast(m[4]), @floatCast(m[5]), @floatFromInt(@backingInt(rshape)), @floatFromInt(@backingInt(spread)) };
                q.border_color = switch (pt.kind) {
                    .linear => .{ @floatCast(pt.from[0]), @floatCast(pt.from[1]), @floatCast(pt.to[0]), @floatCast(pt.to[1]) },
                    .radial => .{ @floatCast(pt.center[0]), @floatCast(pt.center[1]), @floatCast(pt.radius), 0 },
                    else => .{ @floatCast(pt.center[0]), @floatCast(pt.center[1]), @floatCast(pt.angle), 0 },
                };
                q.params = .{ 0, 0, 0, op };
                if (pt.kind == .radial) if (pt.focus) |fc| {
                    q.params = .{ @floatCast(fc[0]), @floatCast(fc[1]), 1, op };
                };
                q.uv = .{ uv[0], uv[1], ramp_texels, 1 };
                try p.add(q);
                continue;
            };
            const cc = (if (l.paint.len > 0) geom.Color.parseTkAlpha(l.paint) else null) orelse col.fill orelse continue;
            var cf = colorF(cc);
            cf[3] *= op;
            var q = quad(fr, p.xf.clip, cf);
            q.radii = @splat(rad);
            try p.add(q);
        };
        if (has_out) {
            const lo: f64 = @floor(col.width / 2);
            const hi: f64 = @ceil(col.width / 2);
            const x0 = p.xf.x(k[0] - lo);
            const y0 = p.xf.y(k[1] - lo);
            const r: [4]f32 = .{ x0, y0, p.xf.x(k[2] + hi) - x0, p.xf.y(k[3] + hi) - y0 };
            if (r[2] > 0 and r[3] > 0) {
                var q = quad(r, p.xf.clip, .{ 0, 0, 0, 0 });
                const bw: f32 = @max(1, @round(@as(f32, @floatCast(col.width * s))));
                q.border = .{ bw, bw, bw, bw };
                q.border_color = colorF(col.outline.?);
                if (circle) q.radii = @splat(@min(r[2], r[3]) / 2);
                try p.add(q);
            }
        }
        return true;
    }

    /// The rounded rect of a path, x0, y0, x1, y1, and the radius, when its
    /// data is one closed loop of straight sides along x and y and corners
    /// of a quarter circle of one radius that bend outward: what a box
    /// with that radius draws. Null for any other path.
    fn roundRectOf(p: *Painter, it: *ItemT) !?[5]f64 {
        const segs = (try pathitem.segsOf(p.gpa, it)) orelse return null;
        defer p.gpa.free(segs);
        if (segs.len < 2 or segs[0] != .move) return null;
        const eps = 1e-9;
        var pts: [16][2]f64 = undefined;
        var n: usize = 0;
        var r: f64 = -1;
        var sweep: ?bool = null;
        var arcs: usize = 0;
        pts[0] = segs[0].move;
        n = 1;
        var closed = false;
        for (segs[1..]) |sg| {
            if (closed) return null;
            switch (sg) {
                .line => |e| {
                    const a = pts[n - 1];
                    if (@abs(e[0] - a[0]) > eps and @abs(e[1] - a[1]) > eps) return null;
                    if (n >= pts.len) return null;
                    pts[n] = e;
                    n += 1;
                },
                .arc => |ar| {
                    const a = pts[n - 1];
                    if (@abs(ar.rx - ar.ry) > eps or ar.large) return null;
                    if (r >= 0 and @abs(ar.rx - r) > eps) return null;
                    r = ar.rx;
                    if (sweep) |sw| if (sw != ar.sweep) return null;
                    sweep = ar.sweep;
                    // A quarter turn: the end is one radius away on each axis.
                    if (@abs(@abs(ar.to[0] - a[0]) - r) > eps or @abs(@abs(ar.to[1] - a[1]) - r) > eps) return null;
                    if (n >= pts.len) return null;
                    pts[n] = ar.to;
                    n += 1;
                    arcs += 1;
                },
                .close => closed = true,
                else => return null,
            }
        }
        if (arcs != 4 or !(r > 0)) return null;
        // The loop ends where it starts.
        if (@abs(pts[n - 1][0] - pts[0][0]) > eps or @abs(pts[n - 1][1] - pts[0][1]) > eps) {
            if (!closed) return null;
            const a = pts[n - 1];
            if (@abs(pts[0][0] - a[0]) > eps and @abs(pts[0][1] - a[1]) > eps) return null;
        }
        var b: [4]f64 = .{ pts[0][0], pts[0][1], pts[0][0], pts[0][1] };
        for (pts[0..n]) |q| {
            b = .{ @min(b[0], q[0]), @min(b[1], q[1]), @max(b[2], q[0]), @max(b[3], q[1]) };
        }
        if (2 * r > b[2] - b[0] + eps or 2 * r > b[3] - b[1] + eps) return null;
        // Each point is on a side of the box, and the arcs bend outward:
        // the loop turns the way the sweep of its arcs turns.
        var area: f64 = 0;
        for (0..n) |i| {
            const q = pts[i];
            const nx = pts[(i + 1) % n];
            area += q[0] * nx[1] - nx[0] * q[1];
            const on = @abs(q[0] - b[0]) < eps or @abs(q[0] - b[2]) < eps or @abs(q[1] - b[1]) < eps or @abs(q[1] - b[3]) < eps;
            if (!on) return null;
            // A straight piece runs along a side, not across the box.
            const dx = @abs(nx[0] - q[0]);
            const dy = @abs(nx[1] - q[1]);
            if (dx < eps and dy > eps and @abs(q[0] - b[0]) > eps and @abs(q[0] - b[2]) > eps) return null;
            if (dy < eps and dx > eps and @abs(q[1] - b[1]) > eps and @abs(q[1] - b[3]) > eps) return null;
        }
        if ((area > 0) != sweep.?) return null;
        return .{ b[0], b[1], b[2], b[3], r };
    }

    fn itemPaint(p: *Painter, it: *ItemT) !void {
        const w = p.w;
        const c = it.coords();
        const col = colorsOf(w, it, p.fg);
        const layered = it.style.attr.fills.len > 0 or it.style.attr.strokes.len > 0;
        // The miter of a corner of 90 degrees is 1.41 times the width. A box
        // has no bevel, so a rectangle with a smaller limit is a stroke.
        const cut = it.type == .rectangle and col.outline != null and col.width > 0 and col.miter_limit <= std.math.sqrt2;
        if (layered and !cut and (it.type == .rectangle or it.type == .oval) and it.style.attr.transform == null and try p.boxFills(it, col, null)) return;
        if (it.type == .path and it.style.attr.transform == null) if (try p.roundRectOf(it)) |sh| {
            if (try p.boxFills(it, col, sh)) return;
        };
        if (it.type == .path or cut or (layered and it.type != .text)) return p.vector(it, col, it.style.attr.transform orelse xform.identity);
        if (it.style.attr.transform) |m| switch (it.type) {
            .rectangle, .oval, .arc, .line, .polygon => return p.vector(it, col, m),
            else => {},
        };
        const s = p.xf.s;
        // Odd in window pixels: the width at the zoom.
        const odd = @mod(@round(@max(col.width, 1) * p.zoom()), 2) == 1;
        switch (it.type) {
            .rectangle, .oval => {
                if (c.len < 4) return;
                const k = items.corners(c);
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
                            try items.arcPoints(p.gpa, &tmp, k, 0, 360, s, s, p.xf.ox * s, p.xf.oy * s);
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
                    try items.arcPoints(p.gpa, &pts, k, 0, 360, s, s, p.xf.ox * s, p.xf.oy * s);
                    _ = pts.pop();
                    try p.stroke(pts.items, col, .butt, .round, true);
                }
            },
            .arc => {
                if (c.len < 4) return;
                const k = items.corners(c);
                var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                defer pts.deinit(p.gpa);
                try items.arcPoints(p.gpa, &pts, k, it.style.attr.start, it.style.attr.extent, s, s, p.xf.ox * s, p.xf.oy * s);
                if (it.style.attr.arc_style == .pieslice) try pts.append(p.gpa, .{ .x = p.xf.x((k[0] + k[2]) / 2), .y = p.xf.y((k[1] + k[3]) / 2) });
                if (it.style.attr.arc_style != .arc) if (col.fill) |f| {
                    var sh: path.Shape = .{};
                    defer sh.deinit(p.gpa);
                    try sh.contour(p.gpa, pts.items);
                    try p.fillShape(&sh, f, col.fill_mask);
                };
                // A bevel at the ends of a chord and of a slice, as in wish: a
                // miter would leave the box of Tk (ztk#2486).
                try p.stroke(pts.items, col, .butt, .bevel, it.style.attr.arc_style != .arc);
            },
            .line, .polygon => {
                if (c.len < 4) return;
                var cs = c;
                var tmp: std.ArrayListUnmanaged(f64) = .empty;
                defer tmp.deinit(p.gpa);
                var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
                defer pts.deinit(p.gpa);
                const lcol: Colors = if (it.type == .line) .{ .fill = null, .outline = col.fill, .width = col.width, .dash = col.dash, .dash_offset = col.dash_offset, .outline_mask = col.fill_mask, .miter_limit = col.miter_limit } else col;
                // The arrowheads shorten the line.
                var heads: [2]?items.ArrowPoly = .{ null, null };
                if (it.type == .line and it.style.attr.arrow != .none) {
                    try tmp.appendSlice(p.gpa, c);
                    const n = c.len;
                    const sh = it.style.attr.arrow_shape;
                    if (it.style.attr.arrow == .first or it.style.attr.arrow == .both) {
                        heads[0] = items.arrowPoly(c[0], c[1], c[2], c[3], sh, col.width);
                        tmp.items[0] = heads[0].?.neck.x;
                        tmp.items[1] = heads[0].?.neck.y;
                    }
                    if (it.style.attr.arrow == .last or it.style.attr.arrow == .both) {
                        heads[1] = items.arrowPoly(c[n - 2], c[n - 1], c[n - 4], c[n - 3], sh, col.width);
                        tmp.items[n - 2] = heads[1].?.neck.x;
                        tmp.items[n - 1] = heads[1].?.neck.y;
                    }
                    cs = tmp.items;
                }
                if (it.style.attr.smooth != .none and cs.len >= 6) {
                    var sm: std.ArrayListUnmanaged([2]f64) = .empty;
                    defer sm.deinit(p.gpa);
                    try items.smoothPoints(p.gpa, &sm, cs, it.style.attr.spline_steps, it.style.attr.smooth == .raw, it.type == .polygon);
                    const half: f64 = if (it.type == .line and odd) 0.5 / p.zoom() else 0;
                    for (sm.items) |q| try pts.append(p.gpa, .{ .x = p.xf.x(q[0] + half), .y = p.xf.y(q[1] + half) });
                } else try p.points(cs, it.type == .line and odd, &pts);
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
                        if (it.style.attr.smooth != .none) try opts.appendSlice(p.gpa, pts.items) else try p.points(cs, odd, &opts);
                        try p.stroke(opts.items, col, .butt, it.style.attr.join, true);
                    }
                    return;
                }
                try p.stroke(pts.items, lcol, it.style.attr.cap, it.style.attr.join, false);
                if (lcol.outline) |f| for (heads) |hd| if (hd) |h| {
                    var sh: path.Shape = .{};
                    defer sh.deinit(p.gpa);
                    var hp: [5]path.Pt = undefined;
                    for (0..5) |i| hp[i] = .{ .x = p.xf.x(h.poly[i].x), .y = p.xf.y(h.poly[i].y) };
                    try sh.contour(p.gpa, &hp);
                    try p.fillShape(&sh, f, lcol.outline_mask);
                };
            },
            .text => try p.text(it, col),
            .picture => try p.picture(it),
            // The items of a group are in the display order: each one paints.
            .group => {},
            .image => {
                const name = imageName(w, it);
                const ph = try p.photo(name) orelse return;
                if (c.len < 2) return;
                if (ph.tst != null) testDisplay(w, it, ph, c);
                // The item has the logical size of the photo, or of the
                // part of it that `-crop` names (ztk#1264). A photo of a
                // density above 1 draws each pixel as a part of a logical
                // pixel, so it reaches a screen of that scale 1:1.
                const cb = items.cropBox(it.style.attr.crop, ph.width, ph.height);
                const den = @max(ph.density, 1);
                const o = items.anchorPixel(it.style.attr.anchor, c[0], c[1], @floatFromInt((cb[2] + den - 1) / den), @floatFromInt((cb[3] + den - 1) / den));
                const src: PixSrc = if (it.style.attr.crop == null) .{ .photo = ph } else .{ .part = .{ .ph = ph, .x = cb[0], .y = cb[1] } };
                if (it.style.attr.transform) |t| return p.mappedPixels(t, src, cb[2], cb[3], ph.density, o);
                // The serial, and not the address: a new photo can get the
                // address, the name, and the version of a deleted one.
                var key = std.hash.Wyhash.hash(@as(u64, ph.serial) << 32 | ph.version, ph.name) ^ (@as(u64, ph.density) << 56);
                if (it.style.attr.crop != null) key = std.hash.Wyhash.hash(key, std.mem.asBytes(&cb));
                if (try p.pixImage(key, cb[2], cb[3], ph.density, src, o)) return;
                const qs = try p.pixQuads(key, cb[2], cb[3], ph.density, src);
                try p.blit(qs, o);
            },
            .bitmap => {
                const name = bitmapName(w, it);
                const bm = findBitmap(w.app, name) orelse return;
                if (c.len < 2) return;
                const a = &it.style.attr;
                const st = effState(w, it);
                const active = st == .normal and dataOf(w).current == it;
                var fgc = if (it.style.fill_theme) p.fg else a.foreground orelse p.fg;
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
                const bsrc = PixSrc{ .bits = .{ .bm = bm, .fg = fgc, .bg = bgc } };
                if (a.transform) |t| return p.mappedPixels(t, bsrc, bm.w, bm.h, 1, o);
                if (try p.pixImage(key, bm.w, bm.h, 1, bsrc, o)) return;
                const qs = try p.pixQuads(key, bm.w, bm.h, 1, bsrc);
                try p.blit(qs, o);
            },
            .window, .path => {},
        }
    }

    const PixSrc = union(enum) {
        photo: *const image_mod.Photo,
        /// The part of a photo from (x, y) of `-crop` (ztk#1264).
        part: struct { ph: *const image_mod.Photo, x: u32, y: u32 },
        bits: struct { bm: *const bitmaps.Bitmap, fg: geom.Color, bg: ?geom.Color },

        fn at(src: PixSrc, x: u32, y: u32) [4]u8 {
            switch (src) {
                .photo => |ph| {
                    const o = (@as(usize, y) * ph.width + x) * 4;
                    return ph.pixels[o..][0..4].*;
                },
                .part => |k| {
                    const o = (@as(usize, y + k.y) * k.ph.width + x + k.x) * 4;
                    return k.ph.pixels[o..][0..4].*;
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

    /// Draws an image or a bitmap as one image quad of the image page of
    /// the atlas, with the nearest texel for each pixel, so a pixel of the
    /// image is a sharp block at each scale, as the runs of boxes were.
    /// The pixels go in the page once for each key. False when the page
    /// cannot hold the image: the caller draws the runs of boxes.
    fn pixImage(p: *Painter, key: u64, wd: u32, ht: u32, density: u8, src: PixSrc, o: [2]f64) !bool {
        const atlas = p.w.app.atlas;
        if (wd == 0 or ht == 0) return true;
        const s: f32 = @as(f32, @floatCast(p.xf.s)) / @as(f32, @floatFromInt(density));
        const rect = [4]f32{ @round(p.xf.x(o[0])), @round(p.xf.y(o[1])), pixSize(wd, s), pixSize(ht, s) };
        if (wd + 2 > atlas_mod.Atlas.page_size or ht + 2 > atlas_mod.Atlas.page_size) {
            // Tiles of the page for a photo larger than it.
            const ph = switch (src) {
                .photo => |ph| ph,
                else => return false,
            };
            const saved = p.b.clip;
            defer p.b.clip = saved;
            p.b.clip = p.xf.clip;
            return p.b.imageTiles(atlas, .{ .key = key, .width = wd, .height = ht, .rgba = ph.pixels }, rect, 1, true);
        }
        const uv = atlas.imageAt(key) orelse blk: {
            const buf = try p.gpa.alloc(u8, @as(usize, wd) * ht * 4);
            defer p.gpa.free(buf);
            var y: u32 = 0;
            while (y < ht) : (y += 1) {
                var x: u32 = 0;
                while (x < wd) : (x += 1) buf[(@as(usize, y) * wd + x) * 4 ..][0..4].* = src.at(x, y);
            }
            break :blk (try atlas.image(key, wd, ht, buf)) orelse return false;
        };
        var q = quad(rect, p.xf.clip, .{ 0, 0, 0, 0 });
        q.kind = @backingInt(scene.Kind.image);
        q.uv = uv;
        q.mesh[1] = @intFromBool(atlas.imageSolid(key));
        q.params = .{ 1, 0, 0, 1 };
        try p.add(q);
        return true;
    }

    /// The quads of an image at the origin, from the cache: one for each run of equal pixels in a row.
    /// `density` is the count of source pixels in one logical pixel along
    /// each side. The edges are at whole device pixels (`pixEdge`), so no
    /// quad has a soft edge that lets the background through (ztk#2573).
    fn pixQuads(p: *Painter, key: u64, wd: u32, ht: u32, density: u8, src: PixSrc) ![]const scene.Quad {
        const d = dataOf(p.w);
        const scale: f32 = @floatCast(p.xf.s);
        const s: f32 = scale / @as(f32, @floatFromInt(density));
        for (d.pix_cache.items) |pc| if (pc.key == key and pc.scale == scale) return pc.quads;
        const ph: ?*const image_mod.Photo = switch (src) {
            .photo => |x| x,
            .part => |k| k.ph,
            .bits => null,
        };
        // No paint asks for the quads of an old version of the photo.
        if (ph) |x| {
            var i = d.pix_cache.items.len;
            while (i > 0) {
                i -= 1;
                const pc = d.pix_cache.items[i];
                if (pc.serial == x.serial and pc.version != x.version) p.gpa.free(d.pix_cache.swapRemove(i).quads);
            }
        }
        if (d.pix_cache.items.len > 64) freePix(p.gpa, d);
        var out: std.ArrayListUnmanaged(scene.Quad) = .empty;
        errdefer out.deinit(p.gpa);
        var y: u32 = 0;
        while (y < ht) : (y += 1) {
            const y0 = pixEdge(y, ht, s);
            const y1 = pixEdge(y + 1, ht, s);
            // At a scale below 1, no device pixel shows some of the rows.
            if (!(y1 > y0)) continue;
            var x: u32 = 0;
            while (x < wd) {
                const px = src.at(x, y);
                var e = x + 1;
                while (e < wd and std.mem.eql(u8, &src.at(e, y), &px)) e += 1;
                const x0 = pixEdge(x, wd, s);
                const x1 = pixEdge(e, wd, s);
                if (px[3] > 0 and x1 > x0) {
                    const f: [4]f32 = .{ @as(f32, @floatFromInt(px[0])) / 255, @as(f32, @floatFromInt(px[1])) / 255, @as(f32, @floatFromInt(px[2])) / 255, @as(f32, @floatFromInt(px[3])) / 255 };
                    try out.append(p.gpa, quad(.{ x0, y0, x1 - x0, y1 - y0 }, .{ 0, 0, 0, 0 }, f));
                }
                x = e;
            }
        }
        const qs = try out.toOwnedSlice(p.gpa);
        try d.pix_cache.append(p.gpa, .{ .key = key, .scale = scale, .quads = qs, .serial = if (ph) |x| x.serial else 0, .version = if (ph) |x| x.version else 0 });
        return qs;
    }

    /// The size of an image of `n` texels at `s` device pixels for each
    /// texel: whole pixels, up to the last one that the image touches, so
    /// no line is open between two images side by side. The boxes and the
    /// image quad have this size, and each renderer draws the same pixels.
    fn pixSize(n: u32, s: f32) f32 {
        // Less than a rounding error of `n * s` touches no pixel.
        return @max(@ceil(@as(f32, @floatFromInt(n)) * s - 1.0 / 1024.0), 1);
    }

    /// The place of the edge before texel `i` of `n` in an image of
    /// `pixSize`: the first device pixel whose center is in the texel or
    /// after it, so a pixel shows the texel that `pixImage` shows.
    fn pixEdge(i: u32, n: u32, s: f32) f32 {
        const size = pixSize(n, s);
        if (i >= n) return size;
        return @min(@ceil(@as(f32, @floatFromInt(i)) * (size / @as(f32, @floatFromInt(n))) - 0.5), size);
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
        const e = it.ex().extent;
        // Each span can have a color of its own.
        const color = col.fill orelse if (tc.looks.len > 0) geom.Color{ .r = 0, .g = 0, .b = 0, .a = 0 } else return;
        const d = dataOf(w);
        const t = Turn.of(p, it) orelse return;
        const mask = if (col.fill_mask) |m| p.deviceMask(m) else null;
        for (tc.runs, 0..) |*run, li| {
            const lh = tc.height(li);
            const lx = e[0] + lineShift(it, tc, li);
            const top = e[1] + tc.top(li);
            const base = top + tc.rise(li);
            // The glyphs count from here.
            const pen = if (run.parts.len > 0) e[1] + tc.runBase(li) else base;
            const line = tc.lines[li];
            const start = tc.starts[li];
            if (d.sel_item == it) {
                const a0 = byteOf(it.style.attr.text, @intCast(@max(d.sel_first, 0)));
                const a1 = byteOf(it.style.attr.text, @intCast(@max(d.sel_last + 1, 0)));
                const s0 = std.math.clamp(@as(isize, @intCast(a0)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                const s1 = std.math.clamp(@as(isize, @intCast(a1)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                if (s1 > s0) {
                    // A box for each piece of the selection on the screen
                    // (shape.Run.rangeSpans, ztk#2390).
                    var spans: [16][2]i32 = undefined;
                    const ns = run.rangeSpans(line, @intCast(s0), @intCast(s1), &spans);
                    const sb = options.get(w, "-selectbackground");
                    const sel_bg = if (sb.set and sb.value == .color) sb.value.color else app.styles.compute(w, "selection", &w.style, app.env).background;
                    for (spans[0..ns]) |sp| {
                        const x0 = @as(f64, @floatFromInt(sp[0]));
                        const x1 = @as(f64, @floatFromInt(sp[1]));
                        try p.turnedBox(t, lx + x0, top, x1 - x0, lh, sel_bg, null);
                    }
                }
            }
            const ox: f64 = p.xf.x(lx);
            const oy: f64 = p.xf.y(pen);
            // Glyph quads of glyphs turned in the atlas, at the turned
            // pens. A stipple, a font of the system, or a color glyph
            // keeps the pixels of the level glyphs, turned one by one.
            if (run.parts.len == 0) try p.turnedRun(t, run, ox, oy, color, mask);
            if (run.parts.len == 0 and run.width > 0) {
                const fl = @import("../fontcmd.zig").linesOf(app, it.style.attr.font);
                const lw: f64 = @floatFromInt(run.width);
                if (fl[0]) try p.turnedLine(t, lx, base, lw, tc.underline, color, col.fill_mask);
                if (fl[1]) try p.turnedLine(t, lx, base, lw, tc.strikeout, color, col.fill_mask);
            }
            for (run.parts) |*part| {
                const look = tc.looks[part.look];
                const c = spanColor(w, it, col, look) orelse continue;
                try p.turnedRun(t, &part.run, ox, oy, c, mask);
                if (look.underline) try p.turnedLine(t, lx + part.x / scale, base - part.up, @max((part.run.end_x - part.x) / scale, 1), look.line, c, col.fill_mask);
            }
            if (it.style.attr.underline >= 0) {
                const ub = byteOf(it.style.attr.text, @intCast(it.style.attr.underline));
                if (ub >= start and ub < start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ub - start)));
                    const nb = byteOf(it.style.attr.text, @as(usize, @intCast(it.style.attr.underline)) + 1);
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @min(nb - start, line.len))));
                    const ink = p.inkAt(it, col, tc, li, ub - start, color);
                    try p.turnedLine(t, lx + x0, base - ink.up, @max(x1 - x0, 1), ink.line, ink.color, col.fill_mask);
                }
            }
            if (d.focus_item == it and w.state.focus) {
                const ib = byteOf(it.style.attr.text, it.ex().insert);
                if (ib >= start and ib <= start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ib - start)));
                    const iw: f64 = @floatFromInt(@max(optInt(w, "-insertwidth"), 1));
                    const ib_c = options.get(w, "-insertbackground");
                    const icol = if (ib_c.set and ib_c.value == .color) ib_c.value.color else p.fg;
                    try p.turnedBox(t, lx + x0 - iw / 2, top, iw, lh, icol, null);
                }
            }
        }
    }

    /// The glyphs of a run of a text at an angle: glyph quads turned in
    /// the atlas, or each level glyph image turned.
    fn turnedRun(p: *Painter, t: Turn, run: *const shape_mod.Run, ox: f64, oy: f64, color: geom.Color, mask: ?path.Mask) !void {
        const turned = mask == null and t.rigid and blk: {
            const o = t.to(ox, oy);
            const saved = p.b.clip;
            defer p.b.clip = saved;
            p.b.clip = p.xf.clip;
            break :blk try p.b.textTurned(p.w.app.atlas, run, o.x, o.y, scene.Builder.turnOf(t.cs, -t.sn), color);
        };
        if (!turned) for (run.glyphs) |g| {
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
        };
    }

    /// The color, the move up of the base line, and the underline of the
    /// character at the byte `at` of a line: those of its span, or
    /// `color`, 0, and the underline of the font of the item.
    fn inkAt(p: *Painter, it: *const ItemT, col: Colors, tc: *const TextCache, li: usize, at: usize, color: geom.Color) struct { color: geom.Color, up: f64, line: Line } {
        for (tc.runs[li].parts) |part| {
            if (at < part.start or at >= part.start + part.len) continue;
            const none: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
            return .{ .color = spanColor(p.w, it, col, tc.looks[part.look]) orelse none, .up = part.up, .line = tc.looks[part.look].line };
        }
        return .{ .color = color, .up = 0, .line = tc.underline };
    }

    /// A line of the font along a turned text, as `underline`.
    fn turnedLine(p: *Painter, t: Turn, x: f64, base: f64, wd: f64, line: Line, color: geom.Color, mask: ?path.Mask) !void {
        try p.turnedBox(t, x, base + @as(f64, @floatFromInt(line.y)), wd, @max(@as(f64, @floatFromInt(line.h)), 1 / p.xf.s), color, mask);
    }

    /// The line under a level text, from x0 to x1 in canvas points, at
    /// the place and with the height of `line` of the font (ztk#1043). It
    /// keeps the stipple of the text, as in Tk.
    fn underline(p: *Painter, x0: f64, x1: f64, base: f64, line: Line, color: geom.Color, mask: ?path.Mask) !void {
        const y = base + @as(f64, @floatFromInt(line.y));
        const ur: [4]f32 = .{ p.xf.x(x0), p.xf.y(y), @floatCast(@max(x1 - x0, 1) * p.xf.s), @floatCast(@max(@as(f64, @floatFromInt(line.h)) * p.xf.s, 1)) };
        if (mask != null) {
            var sh: path.Shape = .{};
            defer sh.deinit(p.gpa);
            try sh.contour(p.gpa, &.{ .{ .x = ur[0], .y = ur[1] }, .{ .x = ur[0] + ur[2], .y = ur[1] }, .{ .x = ur[0] + ur[2], .y = ur[1] + ur[3] }, .{ .x = ur[0], .y = ur[1] + ur[3] } });
            try p.fillShape(&sh, color, mask);
        } else try p.add(quad(ur, p.xf.clip, colorF(color)));
    }

    /// The map of canvas points to device pixels, as a matrix.
    fn toDevice(p: *const Painter) xform.Mat {
        const sc = p.xf.s;
        return .{ sc, 0, 0, sc, p.xf.ox * sc, p.xf.oy * sc };
    }

    /// The transform T of canvas points as a map of device pixels: to the
    /// canvas, then T, then back to the device.
    fn deviceOf(p: *const Painter, t: xform.Mat) xform.Mat {
        const undev: xform.Mat = .{ 1 / p.xf.s, 0, 0, 1 / p.xf.s, -p.xf.ox, -p.xf.oy };
        return xform.mul(p.toDevice(), xform.mul(t, undev));
    }

    /// The pixels of an image or a bitmap under the transform of its item
    /// (ztk#1242): each device pixel of the mapped box samples the pixels
    /// at its center, bilinear with the color premultiplied, and a run of
    /// pixels of one color in a row is one quad. ORIGIN is the top-left
    /// canvas point of the level image, and DENSITY its pixels for each
    /// logical pixel.
    fn mappedPixels(p: *Painter, t: xform.Mat, src: PixSrc, pw: u32, ph: u32, density: u32, origin: [2]f64) !void {
        const den: f64 = @floatFromInt(@max(density, 1));
        const img: xform.Mat = .{ 1 / den, 0, 0, 1 / den, origin[0], origin[1] };
        // IMG gives canvas points, so T comes next and then the device.
        const m = xform.mul(p.toDevice(), xform.mul(t, img));
        const inv = xform.invert(m) orelse return;
        const fw: f64 = @floatFromInt(pw);
        const fh: f64 = @floatFromInt(ph);
        var x0: f64 = std.math.inf(f64);
        var y0: f64 = std.math.inf(f64);
        var x1: f64 = -std.math.inf(f64);
        var y1: f64 = -std.math.inf(f64);
        for ([_][2]f64{ .{ 0, 0 }, .{ fw, 0 }, .{ fw, fh }, .{ 0, fh } }) |k| {
            const q = xform.apply(m, k[0], k[1]);
            x0 = @min(x0, q[0]);
            y0 = @min(y0, q[1]);
            x1 = @max(x1, q[0]);
            y1 = @max(y1, q[1]);
        }
        const clip = p.xf.clip;
        const cx0 = @max(@floor(x0), clip[0]);
        const cy0 = @max(@floor(y0), clip[1]);
        const cx1 = @min(@ceil(x1), clip[0] + clip[2]);
        const cy1 = @min(@ceil(y1), clip[1] + clip[3]);
        if (!(cx1 > cx0 and cy1 > cy0)) return;
        var py = cy0;
        while (py < cy1) : (py += 1) {
            var run_x: f64 = cx0;
            var run_c: [4]u8 = .{ 0, 0, 0, 0 };
            var px = cx0;
            while (px <= cx1) : (px += 1) {
                var c: [4]u8 = .{ 0, 0, 0, 0 };
                if (px < cx1) {
                    const q = xform.apply(inv, px + 0.5, py + 0.5);
                    c = samplePix(src, pw, ph, q[0] - 0.5, q[1] - 0.5);
                }
                if (!std.mem.eql(u8, &c, &run_c) or px >= cx1) {
                    if (run_c[3] != 0 and px > run_x) {
                        const f: [4]f32 = .{ @as(f32, @floatFromInt(run_c[0])) / 255, @as(f32, @floatFromInt(run_c[1])) / 255, @as(f32, @floatFromInt(run_c[2])) / 255, @as(f32, @floatFromInt(run_c[3])) / 255 };
                        try p.add(quad(.{ @floatCast(run_x), @floatCast(py), @floatCast(px - run_x), 1 }, clip, f));
                    }
                    run_x = px;
                    run_c = c;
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
    pub fn turnedImage(p: *Painter, t: Turn, bm: raster.Bitmap, ix: f64, iy: f64, c: geom.Color, mask: ?path.Mask) !void {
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
        if (it.style.attr.along.len > 0) return @import("alongpaint.zig").text(p, it, col);
        const w = p.w;
        const app = w.app;
        const c = it.coords();
        if (c.len < 2) return;
        if (it.style.attr.angle != 0 or it.style.attr.transform != null) return p.turnedText(it, col);
        const scale: f32 = @floatCast(p.xf.s);
        const tc = try textLayout(w, it, scale);
        _ = itemBox(w, it);
        const e = it.ex().extent;
        // Each span can have a color of its own.
        const color = col.fill orelse if (tc.looks.len > 0) geom.Color{ .r = 0, .g = 0, .b = 0, .a = 0 } else return;
        const d = dataOf(w);
        for (tc.runs, 0..) |*run, li| {
            const lh = tc.height(li);
            const lx = e[0] + lineShift(it, tc, li);
            const top = e[1] + tc.top(li);
            const base = top + tc.rise(li);
            // The glyphs count from here.
            const pen = if (run.parts.len > 0) e[1] + tc.runBase(li) else base;
            // The builder adds its offset, so the position is in logical pixels of the widget.
            const bx = num.pxRound(lx + p.xf.ox - @as(f64, @floatFromInt(p.b.off.x)));
            const by = num.pxRound(pen + p.xf.oy - @as(f64, @floatFromInt(p.b.off.y)));
            const line = tc.lines[li];
            const start = tc.starts[li];
            // The selection, behind the text.
            if (d.sel_item == it) {
                const a0 = byteOf(it.style.attr.text, @intCast(@max(d.sel_first, 0)));
                const a1 = byteOf(it.style.attr.text, @intCast(@max(d.sel_last + 1, 0)));
                const s0 = std.math.clamp(@as(isize, @intCast(a0)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                const s1 = std.math.clamp(@as(isize, @intCast(a1)) - @as(isize, @intCast(start)), 0, @as(isize, @intCast(line.len)));
                if (s1 > s0) {
                    var spans: [16][2]i32 = undefined;
                    const ns = run.rangeSpans(line, @intCast(s0), @intCast(s1), &spans);
                    const sb = options.get(w, "-selectbackground");
                    const sel_bg = if (sb.set and sb.value == .color) sb.value.color else app.styles.compute(w, "selection", &w.style, app.env).background;
                    for (spans[0..ns]) |sp| {
                        const x0 = @as(f64, @floatFromInt(sp[0]));
                        const x1 = @as(f64, @floatFromInt(sp[1]));
                        try p.add(quad(.{ p.xf.x(lx + x0), p.xf.y(top), @floatCast((x1 - x0) * p.xf.s), @floatCast(lh * p.xf.s) }, p.xf.clip, colorF(sel_bg)));
                    }
                }
            }
            p.b.pushClip(.{ .x = -100000, .y = -100000, .w = 200000, .h = 200000 });
            p.b.clip = p.xf.clip;
            const glyphs_at = p.b.scene.quads.items.len;
            for (0..@max(run.parts.len, 1)) |k| {
                const one = if (run.parts.len > 0) &run.parts[k].run else run;
                const c1 = if (run.parts.len > 0) spanColor(w, it, col, tc.looks[run.parts[k].look]) orelse continue else color;
                if (scale == p.b.scale) {
                    try p.b.text(app.atlas, one, bx, by, c1);
                } else {
                    // At a zoom the run is laid out at the device size, and
                    // it goes on whole device pixels.
                    try p.b.textDevice(app.atlas, one, @round(p.xf.x(lx)), @round(p.xf.y(pen)), c1);
                }
            }
            if (col.fill_mask) |m| try p.stippleGlyphs(glyphs_at, p.deviceMask(m));
            p.b.popClip();
            for (run.parts) |part| {
                const look = tc.looks[part.look];
                if (!look.underline) continue;
                const c1 = spanColor(w, it, col, look) orelse continue;
                try p.underline(lx + part.x / scale, lx + part.run.end_x / scale, base - part.up, look.line, c1, col.fill_mask);
            }
            // The underline and the overstrike of the font of the item, as a
            // label draws them (ztk#2490). A span has its own `underline`.
            if (run.parts.len == 0 and run.width > 0) {
                const fl = @import("../fontcmd.zig").linesOf(app, it.style.attr.font);
                const x1 = lx + @as(f64, @floatFromInt(run.width));
                if (fl[0]) try p.underline(lx, x1, base, tc.underline, color, col.fill_mask);
                if (fl[1]) try p.underline(lx, x1, base, tc.strikeout, color, col.fill_mask);
            }
            if (it.style.attr.underline >= 0) {
                const ub = byteOf(it.style.attr.text, @intCast(it.style.attr.underline));
                if (ub >= start and ub < start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ub - start)));
                    const nb = byteOf(it.style.attr.text, @as(usize, @intCast(it.style.attr.underline)) + 1);
                    const x1 = @as(f64, @floatFromInt(run.caretX(line, @min(nb - start, line.len))));
                    const ink = p.inkAt(it, col, tc, li, ub - start, color);
                    try p.underline(lx + x0, lx + x1, base - ink.up, ink.line, ink.color, col.fill_mask);
                }
            }
            // The insert cursor of the focus item, while the canvas has the focus.
            if (d.focus_item == it and w.state.focus) {
                const ib = byteOf(it.style.attr.text, it.ex().insert);
                if (ib >= start and ib <= start + line.len) {
                    const x0 = @as(f64, @floatFromInt(run.caretX(line, ib - start)));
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
pub const Turn = struct {
    /// Device points of the level text to device points of the screen,
    /// and back.
    m: xform.Mat,
    inv: xform.Mat,
    /// The turn of `-angle` alone, for the glyphs that the atlas turns.
    cs: f64,
    sn: f64,
    /// True with no `-transform`: a turn of the glyphs is then all of it.
    rigid: bool,

    /// The turn of `-angle` about the point of the item, then the
    /// `-transform` of the item (ztk#1242), in device pixels. Null for a
    /// transform with no inverse: the item then draws nothing.
    fn of(p: *const Painter, it: *const ItemT) ?Turn {
        const c = it.coords();
        const r = std.math.degreesToRadians(it.style.attr.angle);
        const cs = @cos(r);
        const sn = @sin(r);
        const px: f64 = p.xf.x(c[0]);
        const py: f64 = p.xf.y(c[1]);
        var m: xform.Mat = .{ cs, -sn, sn, cs, px - px * cs - py * sn, py + px * sn - py * cs };
        if (it.style.attr.transform) |t| m = xform.mul(p.deviceOf(t), m);
        return .{ .m = m, .inv = xform.invert(m) orelse return null, .cs = cs, .sn = sn, .rigid = it.style.attr.transform == null };
    }

    /// A device point of the level text, turned.
    fn to(t: Turn, x: f64, y: f64) path.Pt {
        const q = xform.apply(t.m, x, y);
        return .{ .x = @floatCast(q[0]), .y = @floatCast(q[1]) };
    }

    /// A device point of the screen, turned back to the level text.
    fn back(t: Turn, x: f64, y: f64) [2]f64 {
        return xform.apply(t.inv, x, y);
    }
};

/// The origin and the size of an image item in the coordinates of the
/// canvas.
fn imageRect(it: *const ItemT, ph: *const image_mod.Photo, c: []const f64) [4]f64 {
    const cb = items.cropBox(it.style.attr.crop, ph.width, ph.height);
    const den = @max(ph.density, 1);
    const wd: f64 = @floatFromInt((cb[2] + den - 1) / den);
    const ht: f64 = @floatFromInt((cb[3] + den - 1) / den);
    const o = items.anchorPixel(it.style.attr.anchor, c[0], c[1], wd, ht);
    return .{ o[0], o[1], wd, ht };
}

/// A test image of the Tk test suite (`image.zig`) logs the part of it
/// that the item draws again. As in Tk, the canvas draws again one box
/// that holds the changed parts of each of its test images, and each
/// image item draws the part of it in that box.
fn testDisplay(w: *Widget, item: *const ItemT, ph: *const image_mod.Photo, c: []const f64) void {
    var u: ?[4]f64 = canvas.dataOf(w).test_damage;
    var oi = canvas.dataOf(w).order.iterator();
    while (oi.next()) |other| {
        if (other.type != .image) continue;
        const oc = other.coords();
        if (oc.len < 2) continue;
        const op = w.app.images.find(imageName(w, other)) orelse continue;
        const ri = image_mod.testPending(w.app, op) orelse continue;
        const r = [4]f64{ @floatFromInt(ri[0]), @floatFromInt(ri[1]), @floatFromInt(ri[2]), @floatFromInt(ri[3]) };
        const b = imageRect(other, op, oc);
        const box = [4]f64{ b[0] + r[0], b[1] + r[1], b[0] + r[0] + r[2], b[1] + r[1] + r[3] };
        u = if (u) |v| .{ @min(v[0], box[0]), @min(v[1], box[1]), @max(v[2], box[2]), @max(v[3], box[3]) } else box;
    }
    const d = u orelse return;
    const b = imageRect(item, ph, c);
    const x0 = @max(d[0], b[0]);
    const y0 = @max(d[1], b[1]);
    const x1 = @min(d[2], b[0] + b[2]);
    const y1 = @min(d[3], b[1] + b[3]);
    if (x1 <= x0 or y1 <= y0) return;
    image_mod.testDisplay(w.app, ph, .{ @intFromFloat(x0 - b[0]), @intFromFloat(y0 - b[1]), @intFromFloat(x1 - x0), @intFromFloat(y1 - y0) });
}
