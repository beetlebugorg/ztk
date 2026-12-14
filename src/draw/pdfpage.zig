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
//! - The opacity of an item is its alpha times the alpha of each
//!   transparency group around it. An item inside a soft mask or the
//!   cell of a tiling pattern does not show by itself, and is skipped.
//! - An image is a photo of the app, from the sink of the caller
//!   (`Images`), at the unit square of the image matrix of the list: a
//!   push with that matrix in the space of the picture, and the photo in
//!   the rect 0 0 1 1, its first row at the top. A clip path around an
//!   image clips it to its box only, as a push of the drawing API.
//! - Shadings and tiling patterns are not drawn here yet.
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
                try pic.image(gpa, name, .{ 0, 0, 1, 1 }, .{});
                try pic.pop(gpa);
            },
            .shading, .pattern => {
                counts.skipped += 1;
                continue;
            },
        }
        counts.drawn += 1;
    }
    return counts;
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
    path.segs.clearRetainingCapacity();
    for (segs) |s| try path.segs.append(gpa, switch (s) {
        .move => |p| .{ .move = place.at(p[0], p[1]) },
        .line => |p| .{ .line = place.at(p[0], p[1]) },
        .curve => |c| .{ .cubic = .{ place.at(c[0], c[1]), place.at(c[2], c[3]), place.at(c[4], c[5]) } },
        .close => .close,
    });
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
