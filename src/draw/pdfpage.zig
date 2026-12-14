//! The picture of a PDF page: the display list of the PDF reader of ztcl
//! (`ztcl.pdf.display`) as the commands of a picture of the drawing API
//! (`draw.Picture`), so the canvas draws a page with its own meshes and
//! renderers (ztk#1756).
//!
//! The points of the list are in the default user space of the page,
//! with the y axis up. Each point goes to the picture as
//! ((x - x0) s, (y1 - y) s), where (x0, y0, x1, y1) is the box of the
//! page and s the scale: one unit of the picture is one pixel at the
//! scale. A picture is made for one scale, since a stroke of the drawing
//! API keeps its width in pixels.
//!
//! - A clip of the list is a clip path of the picture, with its parent,
//!   and each command names the clip that holds its item.
//! - A fill keeps its rule, by `Picture.fillIn`.
//! - A stroke keeps its width times the scale, its caps, joins, miter
//!   limit, and dashes. The phase of the dashes is not used.
//! - A glyph fills its outline by the nonzero rule in the render modes
//!   that fill (0, 2, 4, 6), and strokes it with a width of one pixel in
//!   the modes that stroke (1, 2, 5, 6). Modes 3 and 7 draw nothing.
//!   A glyph of mode 0 or 4 whose text matrix keeps the axes with the
//!   same scale on both, in no clip or in rects, is a glyph op of the
//!   picture (`draw.Picture.glyph`): its outline at size 1, kept once
//!   by the hash of its points, which a drawer puts in the glyph atlas
//!   at each size and quarter pixel. A page of text is then one quad for
//!   each glyph, and a few images in the atlas.
//! - The opacity of an item is its alpha times the alpha of each
//!   transparency group around it. An item inside a soft mask or the
//!   cell of a tiling pattern does not show by itself, and is skipped.
//! - An image is a photo of the app, from the sink of the caller
//!   (`Images`), at the unit square of the image matrix of the list: a
//!   push with that matrix in the space of the picture, and the photo in
//!   the rect 0 0 1 1, its first row at the top. A clip path around an
//!   image clips it to its box only, as a push of the drawing API.
//! - A shading is fills of flat colors in the clip of its item, so the
//!   clip paths cut it: an axial shading is 128 bands across its axis,
//!   over the box of its clip, a radial shading 128 discs from the large
//!   end to the small one, a function shading the 16 by 16 cells of its
//!   grid, a triangle 16 smaller triangles, and a patch 8 by 8 cells of
//!   its surface. A band or a cell takes the color at its middle.
//!   `/Extend` paints the color of an end on the far side of it.
//! - A tiling pattern draws the fills, strokes, and glyphs of its cell
//!   once for each step over the box of its clip, at most 4096 times;
//!   more steps skip the item.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const display = @import("ztcl").pdf.display;

const Allocator = std.mem.Allocator;

/// Where the page goes: its box in the space of the page, and the pixels
/// of one point.
pub const Place = struct {
    box: [4]f64,
    scale: f64 = 1,

    fn at(p: Place, x: f64, y: f64) pathdata.P {
        return .{ (x - p.box[0]) * p.scale, (p.box[3] - y) * p.scale };
    }
};

/// The counts of the items of the list that the picture drew and skipped.
pub const Counts = struct { drawn: usize = 0, skipped: usize = 0 };

/// The photos of the images of a page: `photo` gives the name of a photo
/// with the pixels of an image item, or null to skip it. `fill` is the
/// fill color of an image mask.
pub const Images = struct {
    ctx: *anyopaque,
    photo: *const fn (ctx: *anyopaque, im: display.Image, fill: [3]f32) anyerror!?[]const u8,
};

/// The matrix of the drawing API from the unit square of an image, with
/// its first row at y = 0, to the picture.
pub fn imageMat(m: display.M, place: Place) draw.Mat {
    const s = place.scale;
    // A point (u, y) of the square is the point (u, 1 - y) of the image
    // space of PDF, then the page by m, then the picture.
    return .{
        .a = s * m[0],
        .b = -s * m[1],
        .c = -s * m[2],
        .d = s * m[3],
        .e = s * (m[2] + m[4] - place.box[0]),
        .f = s * (place.box[3] - m[3] - m[5]),
    };
}

/// Appends the commands of the list to `pic`.
pub fn build(gpa: Allocator, pic: *draw.Picture, list: display.List, place: Place, images: ?Images) !Counts {
    // The clip of the picture of each clip of the list. A clip names a
    // parent that comes before it.
    const clips = try gpa.alloc(u32, list.clips.len);
    defer gpa.free(clips);
    var path: draw.Path = .{};
    defer path.deinit(gpa);
    for (list.clips, 0..) |c, i| {
        try pathOf(gpa, &path, c.path, place);
        const parent: u32 = if (c.parent == 0 or c.parent > i) 0 else clips[c.parent - 1];
        clips[i] = try pic.addClip(gpa, parent, &path, if (c.evenodd) .evenodd else .nonzero);
    }
    var counts: Counts = .{};
    for (list.items) |item| {
        const alpha = groupAlpha(list.groups, item.group) orelse {
            counts.skipped += 1;
            continue;
        };
        const clip: u32 = if (item.clip == 0 or item.clip > clips.len) 0 else clips[item.clip - 1];
        const paint: draw.Paint = .{ .color = .{ item.paint.rgb[0], item.paint.rgb[1], item.paint.rgb[2], 1 }, .opacity = item.paint.alpha * alpha };
        switch (item.kind) {
            .fill => |f| {
                try pathOf(gpa, &path, f.path, place);
                try pic.fillIn(gpa, &path, paint, if (f.evenodd) .evenodd else .nonzero, clip);
            },
            .stroke => |s| {
                try pathOf(gpa, &path, s.path, place);
                const dash = try gpa.alloc(f32, s.style.dash.len);
                defer gpa.free(dash);
                for (dash, s.style.dash) |*d, x| d.* = @floatCast(x * place.scale);
                // A width of 0 is the thinnest line of the device.
                const w: f32 = @floatCast(@max(s.style.width * place.scale, 1));
                try pic.strokeIn(gpa, &path, .{
                    .width_px = w,
                    .cap = switch (s.style.cap) {
                        .butt => .butt,
                        .round => .round,
                        .square => .square,
                    },
                    .join = switch (s.style.join) {
                        .miter => .miter,
                        .round => .round,
                        .bevel => .bevel,
                    },
                    .miter_limit = @floatCast(s.style.miter),
                    .dasharray = dash,
                }, paint, clip);
            },
            .glyph => |g| {
                if (g.path.len == 0 or g.mode == 3 or g.mode == 7) {
                    counts.skipped += 1;
                    continue;
                }
                if (g.mode == 0 or g.mode == 4) if (try atlasGlyph(gpa, pic, &path, g, place, paint, list, item.clip, &counts)) continue;
                try pathOf(gpa, &path, g.path, place);
                const fills = g.mode == 0 or g.mode == 2 or g.mode == 4 or g.mode == 6;
                const strokes = g.mode == 1 or g.mode == 2 or g.mode == 5 or g.mode == 6;
                if (fills) try pic.fillIn(gpa, &path, paint, .nonzero, clip);
                if (strokes) try pic.strokeIn(gpa, &path, .{ .width_px = 1 }, paint, clip);
            },
            .image => |im| {
                const sink = images orelse {
                    counts.skipped += 1;
                    continue;
                };
                const name = (try sink.photo(sink.ctx, im, item.paint.rgb)) orelse {
                    counts.skipped += 1;
                    continue;
                };
                try pic.push(gpa, .{ .transform = imageMat(im.matrix, place), .opacity = item.paint.alpha * alpha });
                // An image at 2 or more pixels for each texel has hard
                // texel edges, as a viewer draws an image with no
                // `/Interpolate`.
                const im_w = @sqrt(im.matrix[0] * im.matrix[0] + im.matrix[1] * im.matrix[1]) * place.scale;
                const im_h = @sqrt(im.matrix[2] * im.matrix[2] + im.matrix[3] * im.matrix[3]) * place.scale;
                const up = im.width > 0 and im.height > 0 and im_w >= 2 * @as(f64, @floatFromInt(im.width)) and im_h >= 2 * @as(f64, @floatFromInt(im.height));
                try pic.image(gpa, name, .{ 0, 0, 1, 1 }, .{ .nearest = up });
                try pic.pop(gpa);
            },
            .shading => |sh| {
                const cover = clipBox(list, item.clip) orelse place.box;
                try shade(gpa, pic, &path, sh, cover, place, paint.opacity, clip);
            },
            .pattern => |cell| {
                const cover = clipBox(list, item.clip) orelse place.box;
                tiles(gpa, pic, &path, list, cell, cover, place, paint.opacity, clip) catch |e| switch (e) {
                    error.TooManyTiles => {
                        counts.skipped += 1;
                        continue;
                    },
                    else => return e,
                };
            },
        }
        counts.drawn += 1;
    }
    return counts;
}

const shading = display.shading;

/// The box of a clip in the picture when each clip of its chain is a
/// rect with the axes of the page, or null.
fn rectClip(list: display.List, first: u32, place: Place) ?[4]f64 {
    var box: [4]f64 = .{ -std.math.inf(f64), -std.math.inf(f64), std.math.inf(f64), std.math.inf(f64) };
    var c = first;
    var depth: usize = 0;
    while (c != 0) : (depth += 1) {
        if (c > list.clips.len or depth > list.clips.len) return null;
        const cl = list.clips[c - 1];
        const r = rectOf(cl.path) orelse return null;
        const a = place.at(r[0], r[3]);
        const b = place.at(r[2], r[1]);
        box = .{ @max(box[0], a[0]), @max(box[1], a[1]), @min(box[2], b[0]), @min(box[3], b[1]) };
        c = cl.parent;
    }
    return box;
}

/// The box x0 y0 x1 y1 of a path that is one rect with the axes, or null.
fn rectOf(segs: []const display.Seg) ?[4]f64 {
    var pts: [5][2]f64 = undefined;
    var n: usize = 0;
    for (segs, 0..) |s, i| switch (s) {
        .move => |p| {
            if (i != 0) return null;
            pts[0] = p;
            n = 1;
        },
        .line => |p| {
            if (n == 5) return null;
            pts[n] = p;
            n += 1;
        },
        .close => if (i != segs.len - 1) return null,
        .curve => return null,
    };
    if (n == 5 and pts[4][0] == pts[0][0] and pts[4][1] == pts[0][1]) n = 4;
    if (n != 4) return null;
    var lo = pts[0];
    var hi = pts[0];
    for (pts[0..4], 0..) |p, i| {
        const q = pts[(i + 1) % 4];
        if (p[0] != q[0] and p[1] != q[1]) return null;
        lo = .{ @min(lo[0], p[0]), @min(lo[1], p[1]) };
        hi = .{ @max(hi[0], p[0]), @max(hi[1], p[1]) };
    }
    return .{ lo[0], lo[1], hi[0], hi[1] };
}

fn qz(v: f64) i32 {
    return @intFromFloat(std.math.clamp(@round(v * 4096), -1e9, 1e9));
}

/// A filled glyph as one glyph of the atlas (`draw.Picture.glyph`): its
/// text matrix keeps the axes with the same scale on both, and its clip
/// is none or rects. False when it is not such a glyph.
fn atlasGlyph(gpa: Allocator, pic: *draw.Picture, path: *draw.Path, g: display.Glyph, place: Place, paint: draw.Paint, list: display.List, item_clip: u32, counts: *Counts) !bool {
    const m = g.matrix;
    if (!(m[1] == 0 and m[2] == 0 and m[0] > 0 and @abs(m[3] - m[0]) <= m[0] * 1e-6)) return false;
    const box: ?[4]f64 = if (item_clip == 0) null else rectClip(list, item_clip, place) orelse return false;
    // The outline in the space of a glyph of size 1, y down. Its hash
    // is its id: the pictures of each document share the atlas.
    const inv = 1 / m[0];
    path.segs.clearRetainingCapacity();
    const at = struct {
        fn f(mm: display.M, sc: f64, x: f64, y: f64) pathdata.P {
            return .{ (x - mm[4]) * sc, -(y - mm[5]) * sc };
        }
    }.f;
    for (g.path) |s| try path.segs.append(gpa, switch (s) {
        .move => |p| .{ .move = at(m, inv, p[0], p[1]) },
        .line => |p| .{ .line = at(m, inv, p[0], p[1]) },
        .curve => |c| .{ .cubic = .{ at(m, inv, c[0], c[1]), at(m, inv, c[2], c[3]), at(m, inv, c[4], c[5]) } },
        .close => .close,
    });
    var h = std.hash.Wyhash.init(0x6c79);
    for (path.segs.items) |s| {
        // Rounded to 1/4096 of the size, so the same glyph at another
        // place gets the same id.
        var q: [7]i32 = .{ @backingInt(s), 0, 0, 0, 0, 0, 0 };
        switch (s) {
            .move, .line => |p| q[1..3].* = .{ qz(p[0]), qz(p[1]) },
            .cubic => |c| q[1..7].* = .{ qz(c[0][0]), qz(c[0][1]), qz(c[1][0]), qz(c[1][1]), qz(c[2][0]), qz(c[2][1]) },
            else => {},
        }
        h.update(std.mem.asBytes(&q));
    }
    const id = h.final();
    const k = pic.addGlyph(gpa, id, path) catch |e| switch (e) {
        error.GlyphTooLarge, error.BadGlyph => return false,
        else => return e,
    };
    const o = place.at(m[4], m[5]);
    if (box) |b| try pic.push(gpa, .{ .clip = .{ b[0], b[1], b[2] - b[0], b[3] - b[1] } });
    try pic.glyph(gpa, k, o[0], o[1], m[0] * place.scale, paint);
    if (box != null) try pic.pop(gpa);
    counts.drawn += 1;
    return true;
}

/// The box in the space of the page of the innermost clip of an item, or
/// null for none.
fn clipBox(list: display.List, k: u32) ?[4]f64 {
    if (k == 0 or k > list.clips.len) return null;
    var b: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
    for (list.clips[k - 1].path) |sg| {
        const pts: []const f64 = switch (sg) {
            .move, .line => |p| &p,
            .curve => |c| &c,
            .close => &.{},
        };
        var i: usize = 0;
        while (i + 1 < pts.len) : (i += 2) b = .{ @min(b[0], pts[i]), @min(b[1], pts[i + 1]), @max(b[2], pts[i]), @max(b[3], pts[i + 1]) };
    }
    return if (b[0] <= b[2]) b else null;
}

fn mix(a: [3]f32, b: [3]f32, t: f64) [3]f32 {
    const u: f32 = @floatCast(std.math.clamp(t, 0, 1));
    return .{ a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u };
}

/// The color of the stops at t from 0 to 1.
fn stopColor(stops: []const shading.Stop, t: f64) [3]f32 {
    if (stops.len == 0) return .{ 0, 0, 0 };
    if (t <= stops[0].t) return stops[0].rgb;
    for (stops[1..], 1..) |st, i| if (t <= st.t) {
        const a = stops[i - 1];
        return mix(a.rgb, st.rgb, if (st.t > a.t) (t - a.t) / (st.t - a.t) else 0);
    };
    return stops[stops.len - 1].rgb;
}

fn applyM(m: display.M, x: f64, y: f64) [2]f64 {
    return .{ x * m[0] + y * m[2] + m[4], x * m[1] + y * m[3] + m[5] };
}

/// Fills one polygon of the page in a flat color.
fn flat(gpa: Allocator, pic: *draw.Picture, path: *draw.Path, pts: []const [2]f64, rgb: [3]f32, opacity: f32, place: Place, clip: u32) !void {
    path.segs.clearRetainingCapacity();
    for (pts, 0..) |p, i| try path.segs.append(gpa, if (i == 0) .{ .move = place.at(p[0], p[1]) } else .{ .line = place.at(p[0], p[1]) });
    try path.segs.append(gpa, .close);
    try pic.fillIn(gpa, path, .{ .color = .{ rgb[0], rgb[1], rgb[2], 1 }, .opacity = opacity }, .nonzero, clip);
}

const bands = 128;

/// The fills of a shading over `cover`, a box of the page, in the clip.
fn shade(gpa: Allocator, pic: *draw.Picture, path: *draw.Path, sh: shading.Shading, cover: [4]f64, place: Place, opacity: f32, clip: u32) !void {
    switch (sh.kind) {
        .axial => {
            // The axis in the space of the page, and the box seen along it.
            const p0 = applyM(sh.matrix, sh.coords[0], sh.coords[1]);
            const p1 = applyM(sh.matrix, sh.coords[2], sh.coords[3]);
            const dx = p1[0] - p0[0];
            const dy = p1[1] - p0[1];
            const len2 = dx * dx + dy * dy;
            if (!(len2 > 0)) return;
            const corners = [4][2]f64{ .{ cover[0], cover[1] }, .{ cover[2], cover[1] }, .{ cover[2], cover[3] }, .{ cover[0], cover[3] } };
            var tlo: f64 = 0;
            var thi: f64 = 1;
            var slo: f64 = std.math.inf(f64);
            var shi: f64 = -std.math.inf(f64);
            for (corners) |c| {
                const t = ((c[0] - p0[0]) * dx + (c[1] - p0[1]) * dy) / len2;
                const sv = ((c[0] - p0[0]) * -dy + (c[1] - p0[1]) * dx) / len2;
                if (sh.extend[0]) tlo = @min(tlo, t);
                if (sh.extend[1]) thi = @max(thi, t);
                slo = @min(slo, sv);
                shi = @max(shi, sv);
            }
            const at = struct {
                fn f(q0: [2]f64, ddx: f64, ddy: f64, t: f64, sv: f64) [2]f64 {
                    return .{ q0[0] + t * ddx - sv * ddy, q0[1] + t * ddy + sv * ddx };
                }
            }.f;
            // The ends beyond 0 and 1, then the bands between.
            if (tlo < 0) try flat(gpa, pic, path, &.{ at(p0, dx, dy, tlo, slo), at(p0, dx, dy, 0, slo), at(p0, dx, dy, 0, shi), at(p0, dx, dy, tlo, shi) }, stopColor(sh.stops, 0), opacity, place, clip);
            if (thi > 1) try flat(gpa, pic, path, &.{ at(p0, dx, dy, 1, slo), at(p0, dx, dy, thi, slo), at(p0, dx, dy, thi, shi), at(p0, dx, dy, 1, shi) }, stopColor(sh.stops, 1), opacity, place, clip);
            for (0..bands) |i| {
                const t0 = @as(f64, @floatFromInt(i)) / bands;
                const t1 = @as(f64, @floatFromInt(i + 1)) / bands;
                // An opaque band reaches into the next one, which covers
                // it: two edges that meet leave no light seam.
                const te = if (opacity >= 1 and i + 1 < bands) t1 + 1.0 / @as(f64, bands) else t1;
                try flat(gpa, pic, path, &.{ at(p0, dx, dy, t0, slo), at(p0, dx, dy, te, slo), at(p0, dx, dy, te, shi), at(p0, dx, dy, t0, shi) }, stopColor(sh.stops, (t0 + t1) / 2), opacity, place, clip);
            }
        },
        .radial => {
            const c = sh.coords;
            const r0 = c[2];
            const r1 = c[5];
            const k = @sqrt(@abs(sh.matrix[0] * sh.matrix[3] - sh.matrix[1] * sh.matrix[2]));
            // The far end first, so each disc goes on top of a larger one.
            const up = r1 >= r0;
            if ((up and sh.extend[1]) or (!up and sh.extend[0])) {
                const corners = [4][2]f64{ .{ cover[0], cover[1] }, .{ cover[2], cover[1] }, .{ cover[2], cover[3] }, .{ cover[0], cover[3] } };
                try flat(gpa, pic, path, &corners, stopColor(sh.stops, if (up) 1 else 0), opacity, place, clip);
            }
            for (0..bands + 1) |j| {
                const i = if (up) bands - j else j;
                const t = @as(f64, @floatFromInt(i)) / bands;
                const cx = c[0] + (c[3] - c[0]) * t;
                const cy = c[1] + (c[4] - c[1]) * t;
                const r = (r0 + (r1 - r0) * t) * k;
                if (!(r > 0)) continue;
                const ctr = applyM(sh.matrix, cx, cy);
                var pts: [48][2]f64 = undefined;
                for (&pts, 0..) |*p, n| {
                    const a = @as(f64, @floatFromInt(n)) * std.math.tau / pts.len;
                    p.* = .{ ctr[0] + r * @cos(a), ctr[1] + r * @sin(a) };
                }
                try flat(gpa, pic, path, &pts, stopColor(sh.stops, t), opacity, place, clip);
            }
        },
        .function => {
            const n = 16;
            if (sh.grid.len < n * n) return;
            const d = sh.domain;
            for (0..n) |iy| for (0..n) |ix| {
                const x0 = d[0] + (d[1] - d[0]) * @as(f64, @floatFromInt(ix)) / n;
                const x1 = d[0] + (d[1] - d[0]) * @as(f64, @floatFromInt(ix + 1)) / n;
                const y0 = d[2] + (d[3] - d[2]) * @as(f64, @floatFromInt(iy)) / n;
                const y1 = d[2] + (d[3] - d[2]) * @as(f64, @floatFromInt(iy + 1)) / n;
                try flat(gpa, pic, path, &.{ applyM(sh.matrix, x0, y0), applyM(sh.matrix, x1, y0), applyM(sh.matrix, x1, y1), applyM(sh.matrix, x0, y1) }, sh.grid[iy * n + ix], opacity, place, clip);
            };
        },
        .triangles => for (sh.triangles) |tri| {
            // 16 triangles: a grid of 4 on each side.
            const n = 4;
            const pt = struct {
                fn f(tr: shading.Tri, u: f64, v: f64) [2]f64 {
                    const w = 1 - u - v;
                    return .{ w * tr.p[0][0] + u * tr.p[1][0] + v * tr.p[2][0], w * tr.p[0][1] + u * tr.p[1][1] + v * tr.p[2][1] };
                }
                fn col(tr: shading.Tri, u: f64, v: f64) [3]f32 {
                    const w: f32 = @floatCast(1 - u - v);
                    const uf: f32 = @floatCast(u);
                    const vf: f32 = @floatCast(v);
                    return .{ w * tr.c[0][0] + uf * tr.c[1][0] + vf * tr.c[2][0], w * tr.c[0][1] + uf * tr.c[1][1] + vf * tr.c[2][1], w * tr.c[0][2] + uf * tr.c[1][2] + vf * tr.c[2][2] };
                }
            };
            for (0..n) |i| for (0..n - i) |j| {
                const ua = @as(f64, @floatFromInt(i)) / n;
                const v0 = @as(f64, @floatFromInt(j)) / n;
                const e = 1.0 / @as(f64, n);
                try flat(gpa, pic, path, &.{ pt.f(tri, ua, v0), pt.f(tri, ua + e, v0), pt.f(tri, ua, v0 + e) }, pt.col(tri, ua + e / 3, v0 + e / 3), opacity, place, clip);
                if (i + j + 1 < n) try flat(gpa, pic, path, &.{ pt.f(tri, ua + e, v0), pt.f(tri, ua + e, v0 + e), pt.f(tri, ua, v0 + e) }, pt.col(tri, ua + 2 * e / 3, v0 + 2 * e / 3), opacity, place, clip);
            };
        },
        .patches => for (sh.patches) |pa| {
            const n = 8;
            for (0..n) |iy| for (0..n) |ix| {
                const ua = @as(f64, @floatFromInt(ix)) / n;
                const ub = @as(f64, @floatFromInt(ix + 1)) / n;
                const v0 = @as(f64, @floatFromInt(iy)) / n;
                const v1 = @as(f64, @floatFromInt(iy + 1)) / n;
                try flat(gpa, pic, path, &.{ bezier(pa, ua, v0), bezier(pa, ub, v0), bezier(pa, ub, v1), bezier(pa, ua, v1) }, patchColor(pa, (ua + ub) / 2, (v0 + v1) / 2), opacity, place, clip);
            };
        },
    }
}

/// The point of a patch at u along a row and v across the rows.
fn bezier(pa: shading.Patch, u: f64, v: f64) [2]f64 {
    const b = struct {
        fn f(t: f64) [4]f64 {
            const s = 1 - t;
            return .{ s * s * s, 3 * t * s * s, 3 * t * t * s, t * t * t };
        }
    }.f;
    const bu = b(u);
    const bv = b(v);
    var p: [2]f64 = .{ 0, 0 };
    for (0..4) |i| for (0..4) |j| {
        const w = bv[i] * bu[j];
        p[0] += w * pa.p[4 * i + j][0];
        p[1] += w * pa.p[4 * i + j][1];
    };
    return p;
}

/// The color of a patch: the corners p00, p03, p33, and p30 mixed.
fn patchColor(pa: shading.Patch, u: f64, v: f64) [3]f32 {
    return mix(mix(pa.c[0], pa.c[1], u), mix(pa.c[3], pa.c[2], u), v);
}

/// The alpha of the transparency groups around an item, or null when a
/// group around it is a soft mask or the cell of a tiling pattern.
fn groupAlpha(groups: []const display.Group, first: u32) ?f32 {
    var alpha: f32 = 1;
    var g = first;
    var depth: usize = 0;
    while (g != 0 and g <= groups.len and depth < groups.len) : (depth += 1) {
        const grp = groups[g - 1];
        if (grp.kind != .transparency) return null;
        alpha *= grp.alpha;
        g = grp.parent;
    }
    return alpha;
}

/// Sets `path` to the segments of the list at the place of the page.
fn pathOf(gpa: Allocator, path: *draw.Path, segs: []const display.Seg, place: Place) !void {
    return pathIn(gpa, path, segs, place, display.identity);
}

/// As `pathOf`, with the points through `pre` first.
fn pathIn(gpa: Allocator, path: *draw.Path, segs: []const display.Seg, place: Place, pre: display.M) !void {
    path.segs.clearRetainingCapacity();
    const at = struct {
        fn f(pl: Place, m: display.M, x: f64, y: f64) pathdata.P {
            const q = applyM(m, x, y);
            return pl.at(q[0], q[1]);
        }
    }.f;
    for (segs) |s| try path.segs.append(gpa, switch (s) {
        .move => |p| .{ .move = at(place, pre, p[0], p[1]) },
        .line => |p| .{ .line = at(place, pre, p[0], p[1]) },
        .curve => |c| .{ .cubic = .{ at(place, pre, c[0], c[1]), at(place, pre, c[2], c[3]), at(place, pre, c[4], c[5]) } },
        .close => .close,
    });
}

/// The most tiles of one tiling pattern.
const max_tiles = 4096;

/// True when the group `g` is `cell` or inside it.
fn inGroup(groups: []const display.Group, g0: u32, cell: u32) bool {
    var g = g0;
    var depth: usize = 0;
    while (g != 0 and g <= groups.len and depth <= groups.len) : (depth += 1) {
        if (g == cell) return true;
        g = groups[g - 1].parent;
    }
    return false;
}

/// The fills, strokes, and glyphs of the cell of a tiling pattern, once
/// for each step of the pattern over `cover`, in the clip.
fn tiles(gpa: Allocator, pic: *draw.Picture, path: *draw.Path, list: display.List, cell: u32, cover: [4]f64, place: Place, opacity: f32, clip: u32) !void {
    if (cell == 0 or cell > list.groups.len) return;
    const g = list.groups[cell - 1];
    if (g.xstep == 0 or g.ystep == 0) return;
    // The box of the cover in the space of the pattern, by the inverse of
    // its matrix.
    const m = g.matrix;
    const det = m[0] * m[3] - m[1] * m[2];
    if (det == 0) return;
    const inv: display.M = .{ m[3] / det, -m[1] / det, -m[2] / det, m[0] / det, (m[2] * m[5] - m[3] * m[4]) / det, (m[1] * m[4] - m[0] * m[5]) / det };
    var lo: [2]f64 = .{ std.math.inf(f64), std.math.inf(f64) };
    var hi: [2]f64 = .{ -std.math.inf(f64), -std.math.inf(f64) };
    for ([4][2]f64{ .{ cover[0], cover[1] }, .{ cover[2], cover[1] }, .{ cover[2], cover[3] }, .{ cover[0], cover[3] } }) |c| {
        const q = applyM(inv, c[0], c[1]);
        lo = .{ @min(lo[0], q[0]), @min(lo[1], q[1]) };
        hi = .{ @max(hi[0], q[0]), @max(hi[1], q[1]) };
    }
    const xs = @abs(g.xstep);
    const ys = @abs(g.ystep);
    const ia = @floor((lo[0] - g.bbox[2]) / xs);
    const ib = @ceil((hi[0] - g.bbox[0]) / xs);
    const ja = @floor((lo[1] - g.bbox[3]) / ys);
    const jb = @ceil((hi[1] - g.bbox[1]) / ys);
    if (!((ib - ia + 1) * (jb - ja + 1) <= max_tiles)) return error.TooManyTiles;
    var j = ja;
    while (j <= jb) : (j += 1) {
        var i = ia;
        while (i <= ib) : (i += 1) {
            const pre = display.mul(.{ 1, 0, 0, 1, i * xs, j * ys }, m);
            for (list.items) |item| {
                if (!inGroup(list.groups, item.group, cell)) continue;
                const paint: draw.Paint = .{ .color = .{ item.paint.rgb[0], item.paint.rgb[1], item.paint.rgb[2], 1 }, .opacity = item.paint.alpha * opacity };
                switch (item.kind) {
                    .fill => |f| {
                        try pathIn(gpa, path, f.path, place, pre);
                        try pic.fillIn(gpa, path, paint, if (f.evenodd) .evenodd else .nonzero, clip);
                    },
                    .glyph => |gl| if (gl.path.len > 0 and gl.mode != 3 and gl.mode != 7) {
                        try pathIn(gpa, path, gl.path, place, pre);
                        try pic.fillIn(gpa, path, paint, .nonzero, clip);
                    },
                    .stroke => |st| {
                        try pathIn(gpa, path, st.path, place, pre);
                        const k = @sqrt(@abs(pre[0] * pre[3] - pre[1] * pre[2]));
                        try pic.strokeIn(gpa, path, .{ .width_px = @floatCast(@max(st.style.width * k * place.scale, 1)) }, paint, clip);
                    },
                    else => {},
                }
            }
        }
    }
}

const testing = std.testing;

test "pdfpage: a fill, a stroke, and a glyph in a clip, and a mask skipped" {
    const gpa = testing.allocator;
    const sq = [_]display.Seg{ .{ .move = .{ 0, 0 } }, .{ .line = .{ 10, 0 } }, .{ .line = .{ 10, 10 } }, .{ .line = .{ 0, 10 } }, .close };
    const half = [_]display.Seg{ .{ .move = .{ 0, 0 } }, .{ .line = .{ 5, 0 } }, .{ .line = .{ 5, 10 } }, .{ .line = .{ 0, 10 } }, .close };
    const red: display.Paint = .{ .rgb = .{ 1, 0, 0 }, .alpha = 1, .blend = 0 };
    var items = [_]display.Item{
        .{ .kind = .{ .fill = .{ .path = &sq, .evenodd = false } }, .paint = red, .clip = 1 },
        .{ .kind = .{ .stroke = .{ .path = &sq, .style = .{ .width = 2, .cap = .round, .join = .bevel, .miter = 4, .dash = &.{}, .phase = 0 } } }, .paint = red, .clip = 0, .group = 1 },
        .{ .kind = .{ .fill = .{ .path = &sq, .evenodd = true } }, .paint = red, .clip = 0, .group = 2 },
    };
    var clips = [_]display.Clip{.{ .parent = 0, .path = &half, .evenodd = false }};
    var groups = [_]display.Group{ .{ .kind = .transparency, .parent = 0, .alpha = 0.5 }, .{ .kind = .luminosity, .parent = 0 } };
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    const n = try build(gpa, &pic, .{ .items = &items, .clips = &clips, .groups = &groups }, .{ .box = .{ 0, 0, 10, 10 }, .scale = 2 }, null);
    try testing.expectEqual(Counts{ .drawn = 2, .skipped = 1 }, n);
    try testing.expectEqual(@as(usize, 2), pic.cmds.items.len);
    // The y axis turns down and the scale is 2: the point (0, 0) of the
    // page is at (0, 20), and the fill keeps to the left half.
    try testing.expectEqual(pathdata.P{ 0, 20 }, pic.cmds.items[0].path.segs.items[0].move);
    try testing.expectEqual(@as(u32, 1), pic.cmds.items[0].clip);
    const m = try pic.meshOf(gpa, 0, 1);
    var area: f64 = 0;
    var i: usize = 0;
    while (i + 2 < m.indices.items.len) : (i += 3) {
        const a = m.verts.items[m.indices.items[i]];
        const b = m.verts.items[m.indices.items[i + 1]];
        const c = m.verts.items[m.indices.items[i + 2]];
        area += @abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2;
    }
    try testing.expectApproxEqAbs(@as(f64, 200), area, 1e-3);
    // The stroke: width 4 at the scale 2, and half the opacity of its group.
    try testing.expectEqual(@as(f32, 4), pic.cmds.items[1].stroke.width_px);
    try testing.expectEqual(@as(f32, 0.5), pic.cmds.items[1].paint.opacity);
    try testing.expectEqual(draw.Cap.round, pic.cmds.items[1].stroke.cap);
}

test "pdfpage: the matrix of an image puts its first row at the top" {
    // An image of 20 by 10 points at 5 5 on a page of 100 by 100, at the
    // scale 2: the top left of the photo is at (10, 170) and its bottom
    // right at (50, 190).
    const m = imageMat(.{ 20, 0, 0, 10, 5, 5 }, .{ .box = .{ 0, 0, 100, 100 }, .scale = 2 });
    try testing.expectEqual([2]f64{ 10, 170 }, m.apply(0, 0));
    try testing.expectEqual([2]f64{ 50, 190 }, m.apply(1, 1));
}

test "pdfpage: a tiling pattern repeats its cell over its clip" {
    const gpa = testing.allocator;
    // A cell of 10 by 10 points with a square of 5 by 5 in it, and a
    // fill of the pattern over a page of 20 by 20: four squares.
    const sq = [_]display.Seg{ .{ .move = .{ 0, 0 } }, .{ .line = .{ 5, 0 } }, .{ .line = .{ 5, 5 } }, .{ .line = .{ 0, 5 } }, .close };
    const page = [_]display.Seg{ .{ .move = .{ 0, 0 } }, .{ .line = .{ 20, 0 } }, .{ .line = .{ 20, 20 } }, .{ .line = .{ 0, 20 } }, .close };
    const red: display.Paint = .{ .rgb = .{ 1, 0, 0 }, .alpha = 1, .blend = 0 };
    var items = [_]display.Item{
        .{ .kind = .{ .fill = .{ .path = &sq, .evenodd = false } }, .paint = red, .clip = 0, .group = 1 },
        .{ .kind = .{ .pattern = 1 }, .paint = red, .clip = 1 },
    };
    var clips = [_]display.Clip{.{ .parent = 0, .path = &page, .evenodd = false }};
    var groups = [_]display.Group{.{ .kind = .tiling, .parent = 0, .bbox = .{ 0, 0, 10, 10 }, .xstep = 10, .ystep = 10 }};
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    const n = try build(gpa, &pic, .{ .items = &items, .clips = &clips, .groups = &groups }, .{ .box = .{ 0, 0, 20, 20 }, .scale = 1 }, null);
    try testing.expectEqual(Counts{ .drawn = 1, .skipped = 1 }, n);
    var area: f64 = 0;
    for (0..pic.cmds.items.len) |k| {
        const m = try pic.meshOf(gpa, k, 1);
        var i: usize = 0;
        while (i + 2 < m.indices.items.len) : (i += 3) {
            const a = m.verts.items[m.indices.items[i]];
            const b = m.verts.items[m.indices.items[i + 1]];
            const c = m.verts.items[m.indices.items[i + 2]];
            area += @abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2;
        }
    }
    try testing.expectApproxEqAbs(@as(f64, 100), area, 1e-3);
}

test "pdfpage: a level glyph is a glyph of the atlas, and a turned one a path" {
    const gpa = testing.allocator;
    // The same outline at 10 10 and at 30 10 with a size of 10, then
    // turned a quarter at 50 10.
    const at = struct {
        fn f(comptime ox: f64) [5]display.Seg {
            return .{ .{ .move = .{ ox, 10 } }, .{ .line = .{ ox + 5, 10 } }, .{ .line = .{ ox + 5, 17 } }, .{ .line = .{ ox, 17 } }, .close };
        }
    }.f;
    const a = at(10);
    const b = at(30);
    const c = at(50);
    const red: display.Paint = .{ .rgb = .{ 1, 0, 0 }, .alpha = 1, .blend = 0 };
    const glyph = struct {
        fn f(path: []const display.Seg, m: display.M) display.Kind {
            return .{ .glyph = .{ .code = 65, .text = "A", .font = "F", .font_ref = null, .matrix = m, .mode = 0, .path = path } };
        }
    }.f;
    var items = [_]display.Item{
        .{ .kind = glyph(&a, .{ 10, 0, 0, 10, 10, 10 }), .paint = red, .clip = 0 },
        .{ .kind = glyph(&b, .{ 10, 0, 0, 10, 30, 10 }), .paint = red, .clip = 0 },
        .{ .kind = glyph(&c, .{ 0, 10, -10, 0, 50, 10 }), .paint = red, .clip = 0 },
    };
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    const n = try build(gpa, &pic, .{ .items = &items, .clips = &.{} }, .{ .box = .{ 0, 0, 100, 100 }, .scale = 2 }, null);
    try testing.expectEqual(Counts{ .drawn = 3, .skipped = 0 }, n);
    // One outline for the two level glyphs, and one path for the turned.
    try testing.expectEqual(@as(usize, 1), pic.glyphs.items.len);
    try testing.expectEqual(@as(usize, 1), pic.cmds.items.len);
    const g0 = pic.ops.items[0].glyph;
    try testing.expectEqual(@as(f64, 20), g0.size);
    try testing.expectEqual(@as(f64, 20), g0.x);
    try testing.expectEqual(@as(f64, 180), g0.y);
    try testing.expectEqual(@as(f64, 60), pic.ops.items[1].glyph.x);
}
