//! The export of a canvas as vectors: `CANVAS svg` (ztk#1280) and
//! `CANVAS pdf` (ztk#1228).
//!
//! `picture` puts the items of the canvas into a picture of the drawing
//! API (`draw.Picture`), from the bottom to the top. The writers of the
//! draw API (`draw/svg.zig`, `draw/pdf.zig`) then write that picture, so
//! the canvas holds no code of a file format.
//!
//! - A shape (a line, a polygon, a rectangle, an oval, an arc, or a path)
//!   is its path data (`pathitem.segsOf`): a fill with the fill color and
//!   a stroke with the outline, the width, the dashes, the caps, and the
//!   joins, after the state (`painter.colorsOf`). A line is a stroke in
//!   its fill color, with its arrows as fills.
//! - A text is one text command for each line, on the base line of the
//!   line, with the shift of `-justify`. `-angle` turns it about its point.
//!   A text with `-spans` is one text command for each span of each line.
//!   A text along a path is a text path for each line in SVG, and a text
//!   for each cluster in PDF (`alongexport.zig`).
//! - An image is the photo, stretched to the box of the item.
//! - A picture item is its picture at its point.
//! - A window item and a bitmap item are left out.
//! - The `-transform` of an item is a push around its commands.
//! - An item with `-clip` is in a push with the path of its clip, and the
//!   clip is left out. The outline of the clip is no part of the path.
//! - `-fills` and `-strokes` give a fill or a stroke for each layer. A
//!   gradient of `CANVAS paint` is a gradient of the picture
//!   (`Picture.addGradient`) in the space of its paint. A pattern is the
//!   color of the item. A path keeps its `-fillrule`.
//!
//! A hidden item is left out. The colors of the theme are not used: an
//! item with the default color is black, as `itemcget` gives it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const Value = ztcl.Value;
const geom = @import("../base/geom.zig");
const numbers = @import("../base/num.zig");
const draw = @import("../draw/draw.zig");
const canvas = @import("canvas.zig");
const items = @import("items.zig");
const ItemT = canvas.ItemT;
const dataOf = canvas.dataOf;
const effState = @import("search.zig").effState;
const colorsOf = @import("painter.zig").colorsOf;
const Colors = @import("painter.zig").Colors;
const spans = @import("spans.zig");
const extent = @import("extent.zig");
const pathitem = @import("pathitem.zig");
const clipOf = @import("painter.zig").clipOf;
const xform = @import("xform.zig");
const paintlist = @import("paintlist.zig");

/// The writer of the picture: only SVG has text on a path.
pub const Form = enum { svg, pdf, ps };

pub fn rgba(c: geom.Color) [4]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
}

/// Puts each shown item of the canvas into `pic`, in canvas units.
/// `form` tells the file format, for a text along a path.
pub fn picture(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, form: Form) !void {
    const d = dataOf(w);
    // The artboards first, under the items.
    for (d.artboards.map.values()) |ab| {
        if (!ab.visible or !ab.hasBox()) continue;
        const c = ab.fill orelse continue;
        try pic.rect(gpa, .{ ab.box[0], ab.box[1], ab.box[2] - ab.box[0], ab.box[3] - ab.box[1] }, .{ .color = rgba(c) });
    }
    var iter = d.order.iterator();
    while (iter.next()) |item| {
        if (effState(w, item) == .hidden) continue;
        var cuts: u8 = 0;
        switch (try clipOf(w, item)) {
            .none => {},
            .clip => continue,
            .by => |c| cuts = try pushClip(w, gpa, pic, item, c) orelse continue,
        }
        const t = item.style.attr.transform;
        if (t) |m| try pic.push(gpa, .{ .transform = mat(m) });
        try one(w, gpa, pic, item, form, .{});
        if (t != null) try pic.pop(gpa);
        for (0..cuts) |_| try pic.pop(gpa);
    }
}

/// Opens the clip of `item` by the path of `clip`, and gives the count of
/// the pushes. Null when the clip has no inside, so the item shows
/// nothing. The path is in the units of the clip item: a push has its
/// `-transform`, and the next one has the path and the inverse matrix.
fn pushClip(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *const ItemT, clip: *ItemT) !?u8 {
    switch (item.type) {
        .text, .image, .bitmap, .picture => {
            // As on the screen: the box of the clip cuts these.
            const b = extent.itemBox(w, clip) orelse return null;
            try pic.push(gpa, .{ .clip = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2] - b[0]), @floatFromInt(b[3] - b[1]) } });
            return 1;
        },
        else => {},
    }
    const segs = (try pathitem.segsOf(gpa, clip)) orelse return null;
    defer gpa.free(segs);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.segs.appendSlice(gpa, segs);
    const a = &clip.style.attr;
    const k = try pic.addClip(gpa, 0, &p, if (clip.type == .path and a.fill_rule == .nonzero) .nonzero else .evenodd);
    const m = a.transform orelse {
        try pic.push(gpa, .{ .clip_path = k });
        return 1;
    };
    const back = xform.invert(m) orelse return null;
    try pic.push(gpa, .{ .transform = mat(m) });
    try pic.push(gpa, .{ .clip_path = k, .transform = mat(back) });
    return 2;
}

fn mat(m: [6]f64) draw.Mat {
    return .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] };
}

/// The parts of the look of an item that its options do not give.
pub const Look = struct {
    /// The color of an item with the default color.
    foreground: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 },
    /// The join of an item with no `-joinstyle`: a rectangle, an oval,
    /// and an arc.
    join: items.Join = .round,
};

/// Puts one item into `pic`, with no `-transform`.
pub fn one(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, form: Form, look: Look) !void {
    const a = &item.style.attr;
    const col = colorsOf(w, item, look.foreground);
    switch (item.type) {
        .line, .polygon, .rectangle, .oval, .arc, .path => {
            const segs = (try pathitem.segsOf(gpa, item)) orelse return;
            defer gpa.free(segs);
            var p: draw.Path = .{};
            defer p.deinit(gpa);
            try p.segs.appendSlice(gpa, segs);
            const join = switch (item.type) {
                .rectangle, .oval, .arc => look.join,
                else => a.join,
            };
            const is_line = item.type == .line or (item.type == .arc and a.arc_style == .arc);
            const rule: draw.Rule = if (item.type == .path and a.fill_rule == .nonzero) .nonzero else .evenodd;
            // The box of the item for a paint with `-units item`.
            var box: [4]f64 = .{ 0, 0, 1, 1 };
            if (a.fills.len > 0 or a.strokes.len > 0) {
                var f = @import("../draw/pathdata.zig").flatten(gpa, segs, pathitem.tolerance) catch return error.OutOfMemory;
                defer f.deinit(gpa);
                box = pathitem.bounds(f) orelse box;
            }
            var arena = std.heap.ArenaAllocator.init(gpa);
            defer arena.deinit();
            var msg: []const u8 = "";
            var buf: [256]u8 = undefined;
            const scaling = w.app.scaling;
            const base_fill: ?geom.Color = if (item.type == .line) null else col.fill;
            if (!is_line) {
                if (a.fills.len > 0) {
                    const fo: f32 = @floatCast(a.opacity * a.fill_opacity);
                    const layers = paintlist.parse(arena.allocator(), a.fills, false, scaling, &msg, &buf) catch &.{};
                    for (layers) |l| if (try layerPaint(w, gpa, pic, l.paint, base_fill, @as(f32, @floatCast(l.opacity)) * fo, box)) |pt| try pic.fillRule(gpa, &p, pt, rule);
                } else if (col.fill) |c| try pic.fillRule(gpa, &p, .{ .color = rgba(c) }, rule);
            }
            const stroke_color = if (item.type == .line) col.fill else col.outline;
            if (a.strokes.len > 0) {
                const so: f32 = @floatCast(a.opacity * a.stroke_opacity);
                const layers = paintlist.parse(arena.allocator(), a.strokes, true, scaling, &msg, &buf) catch &.{};
                for (layers) |l| {
                    const wd = l.width orelse col.width;
                    if (!(wd > 0)) continue;
                    const pt = (try layerPaint(w, gpa, pic, l.paint, stroke_color, @as(f32, @floatCast(l.opacity)) * so, box)) orelse continue;
                    try strokeWith(gpa, pic, &p, wd, l.dash orelse col.dash, l.cap orelse a.cap, l.join orelse join, l.miterlimit orelse a.miter_limit, pt);
                }
            } else if (stroke_color) |c| if (col.width > 0) {
                try strokeWith(gpa, pic, &p, col.width, col.dash, a.cap, join, a.miter_limit, .{ .color = rgba(c) });
            };
            if (item.type == .line and a.arrow != .none) if (col.fill) |c| try arrows(gpa, pic, item.coords(), a, col.width, c);
        },
        .text => if (a.along.len > 0)
            try @import("alongexport.zig").text(w, gpa, pic, item, col, form)
        else
            try text(w, gpa, pic, item, col),
        .image => {
            const name = if (effState(w, item) == .disabled and a.disabled_image.len > 0) a.disabled_image else a.image;
            if (name.len == 0) return;
            const b = extent.itemBox(w, item) orelse return;
            const r: [4]f64 = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2] - b[0]), @floatFromInt(b[3] - b[1]) };
            try pic.image(gpa, name, r, .{});
        },
        .picture => {
            const c = item.coords();
            if (c.len < 2 or a.picture.len == 0) return;
            try pic.picture(gpa, .{ .name = a.picture }, draw.Mat.translate(c[0], c[1]));
        },
        .window, .bitmap, .group => {},
    }
}

fn strokeWith(gpa: std.mem.Allocator, pic: *draw.Picture, p: *const draw.Path, width: f64, dash_in: items.Dash, cap: items.Cap, join: items.Join, miter: f64, pt: draw.Paint) !void {
    var dash: [dash_in.v.len]f32 = undefined;
    const n = dash_in.n;
    for (dash[0..n], 0..) |*o, i| o.* = @floatCast(dash_in.len(i, width));
    const st: draw.Stroke = .{
        .width_px = @floatCast(width),
        .dash_width_px = 1,
        .cap = switch (cap) {
            .butt => .butt,
            .round => .round,
            .projecting => .square,
        },
        .join = switch (join) {
            .miter => .miter,
            .round => .round,
            .bevel => .bevel,
        },
        .miter_limit = @floatCast(miter),
        .dasharray = dash[0..n],
    };
    try pic.stroke(gpa, p, st, pt);
}

/// The paint of one layer of `-fills` or `-strokes`: a gradient of
/// `CANVAS paint`, a color, or with no paint the color of the item. A
/// gradient keeps its own space: the box of the item with `-units item`,
/// then the `-transform` of the paint. A pattern is the color of the
/// item. Null for no paint.
fn layerPaint(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, name: []const u8, item_color: ?geom.Color, opacity: f32, box: [4]f64) !?draw.Paint {
    if (name.len > 0) if (dataOf(w).paints.get(name)) |pt| if (pt.kind != .pattern and pt.stops.len > 0) {
        var m: draw.Mat = .{};
        if (pt.units == .item) m = .{ .a = @max(box[2] - box[0], 1e-9), .d = @max(box[3] - box[1], 1e-9), .e = box[0], .f = box[1] };
        if (pt.transform) |t| m = m.mul(.{ .a = t[0], .b = t[1], .c = t[2], .d = t[3], .e = t[4], .f = t[5] });
        const stops = try gpa.alloc(draw.Stop, pt.stops.len);
        defer gpa.free(stops);
        for (pt.stops, stops) |a, *b| b.* = .{ .offset = a.offset, .color = a.color };
        const g = try pic.addGradient(gpa, .{
            .kind = switch (pt.kind) {
                .linear => .linear,
                .radial => .radial,
                else => .conic,
            },
            .from = pt.from,
            .to = pt.to,
            .center = pt.center,
            .radius = pt.radius,
            .focus = pt.focus,
            .angle = pt.angle,
            .stops = stops,
            .spread = switch (pt.spread) {
                .pad => .pad,
                .repeat => .repeat,
                .reflect => .reflect,
            },
            .m = m,
        });
        return .{ .color = pt.stops[0].color, .opacity = opacity, .gradient = g };
    };
    const c = (if (name.len > 0) geom.Color.parseTkAlpha(name) else null) orelse item_color orelse return null;
    return .{ .color = rgba(c), .opacity = opacity };
}

fn arrows(gpa: std.mem.Allocator, pic: *draw.Picture, c: []const f64, a: *const items.Attr, width: f64, color: geom.Color) !void {
    const n = c.len;
    if (n < 4) return;
    const ends = [_]struct { on: bool, p: [4]f64 }{
        .{ .on = a.arrow == .first or a.arrow == .both, .p = .{ c[0], c[1], c[2], c[3] } },
        .{ .on = a.arrow == .last or a.arrow == .both, .p = .{ c[n - 2], c[n - 1], c[n - 4], c[n - 3] } },
    };
    for (ends) |e| if (e.on) {
        const poly = items.arrowPoly(e.p[0], e.p[1], e.p[2], e.p[3], a.arrow_shape, width).poly;
        var p: draw.Path = .{};
        defer p.deinit(gpa);
        for (poly, 0..) |q, i| {
            if (i == 0) try p.moveTo(gpa, q.x, q.y) else try p.lineTo(gpa, q.x, q.y);
        }
        try p.close(gpa);
        try pic.fill(gpa, &p, .{ .color = rgba(color) });
    };
}

fn text(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, col: Colors) !void {
    const a = &item.style.attr;
    const c = item.coords();
    if (c.len < 2 or a.text.len == 0 or (col.fill == null and a.spans.len == 0)) return;
    const tc = try extent.textLayout(w, item, 1);
    _ = extent.itemBox(w, item);
    const e = item.ex().extent;
    const turned = a.angle != 0;
    if (turned) {
        // Tk turns anticlockwise about the point of the item.
        const r = std.math.degreesToRadians(-a.angle);
        const m = draw.Mat.translate(c[0], c[1]).mul(draw.Mat.rotate(r)).mul(draw.Mat.translate(-c[0], -c[1]));
        try pic.push(gpa, .{ .transform = m });
    }
    if (tc.looks.len > 0) {
        // A text for each span of each line, and the lines under them.
        for (try spans.pieces(w, item)) |s| {
            const c1 = @import("painter.zig").spanColor(w, item, col, s.look) orelse continue;
            try pic.text(gpa, s.x, s.baseline, s.text, .{ .font = s.font, .color = rgba(c1) });
            if (s.look.underline) try pic.rect(gpa, .{ s.x, s.baseline + 1, s.width, 1 }, .{ .color = rgba(c1) });
        }
    } else for (tc.lines, 0..) |line, li| {
        const x = e[0] + @import("textedit.zig").lineShift(item, tc, li);
        const y = e[1] + tc.top(li) + tc.rise(li);
        for (try @import("../text/shape.zig").tabPieces(w.app.it.alloc(), &tc.runs[li], line, 0)) |p| {
            try pic.text(gpa, x + p.x, y, p.text, .{ .font = a.font, .color = rgba(col.fill.?) });
        }
    }
    if (turned) try pic.pop(gpa);
}

/// The area and the file of `CANVAS svg` and `CANVAS pdf`.
const Area = struct { x: f64, y: f64, w: f64, h: f64, file: ?Value = null };

/// The largest number of an area, as of a screen distance.
const max_area = 1e9;

fn readArea(w: *Widget, it: *ztcl.Interp, args: []const Value, with_file: bool) ztcl.Error!Area {
    var area: [4]?f64 = .{ null, null, null, null };
    var file: ?Value = null;
    var board: ?[4]f64 = null;
    const names = [_][]const u8{ "-x", "-y", "-width", "-height" };
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{opt});
        if (with_file and std.mem.eql(u8, opt, "-file")) {
            file = args[k + 1];
            continue;
        }
        if (std.mem.eql(u8, opt, "-artboard")) {
            const n = try it.str(args[k + 1]);
            const ab = dataOf(w).artboards.get(n) orelse return it.failWords(&.{ "TK", "LOOKUP", "ARTBOARD", n }, "artboard \"{s}\" does not exist", .{n});
            board = ab.box;
            continue;
        }
        const i = for (names, 0..) |n, i| {
            if (std.mem.eql(u8, n, opt)) break i;
        } else return if (with_file)
            options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -artboard, -file, -height, -width, -x, or -y", .{opt})
        else
            options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -artboard, -height, -width, -x, or -y", .{opt});
        const v = try it.real(args[k + 1]);
        if (!(@abs(v) <= max_area)) return it.fail("bad area: {s} \"{s}\" must be from -1000000000 to 1000000000", .{ opt, try it.str(args[k + 1]) });
        area[i] = v;
    }
    const d = dataOf(w);
    var base: [4]f64 = .{ 0, 0, 0, 0 };
    if (board) |b| {
        base = .{ b[0], b[1], b[2] - b[0], b[3] - b[1] };
    } else if (d.region) |r| {
        base = .{ r[0], r[1], r[2] - r[0], r[3] - r[1] };
    } else {
        var b: ?items.Box = null;
        var iter = d.order.iterator();
        while (iter.next()) |item| if (extent.itemBox(w, item)) |x| {
            b = if (b) |o| .{ @min(o[0], x[0]), @min(o[1], x[1]), @max(o[2], x[2]), @max(o[3], x[3]) } else x;
        };
        if (b) |x| base = .{ @floatFromInt(x[0]), @floatFromInt(x[1]), @floatFromInt(x[2] - x[0]), @floatFromInt(x[3] - x[1]) };
    }
    const out: Area = .{ .x = area[0] orelse base[0], .y = area[1] orelse base[1], .w = area[2] orelse base[2], .h = area[3] orelse base[3], .file = file };
    if (!(out.w > 0 and out.h > 0)) return it.fail("the area is empty", .{});
    return out;
}

/// The items in a picture `outer` that draws them with the area at 0 0.
/// `inner` holds the items; both belong to the caller.
fn areaPicture(w: *Widget, it: *ztcl.Interp, a: Area, inner: *draw.Picture, outer: *draw.Picture, form: Form) ztcl.Error!void {
    const gpa = w.app.gpa;
    picture(w, gpa, inner, form) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("the canvas could not be drawn: {s}", .{@errorName(e)});
    try outer.picture(gpa, .{ .ptr = inner }, draw.Mat.translate(-a.x, -a.y));
}

/// `CANVAS svg ?-x X? ?-y Y? ?-width W? ?-height H?`: the SVG document of
/// the items in the area, which is the scroll region by default, or the
/// box of all items when the canvas has no scroll region.
pub fn svgCommand(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len >= 1 and std.mem.eql(u8, try it.str(args[0]), "import")) return importCommand(w, it, args[1..]);
    const a = try readArea(w, it, args, false);
    const gpa = w.app.gpa;
    var inner: draw.Picture = .{};
    defer inner.deinit(gpa);
    var outer: draw.Picture = .{};
    defer outer.deinit(gpa);
    try areaPicture(w, it, a, &inner, &outer, .svg);
    const out = try @import("../drawcmd.zig").svgText(w.app, it.alloc(), &outer, a.w, a.h);
    return .{ .str = out };
}

/// `CANVAS pdf ?-file F? ?-x X? ?-y Y? ?-width W? ?-height H?`: a PDF file
/// of one page with the items of the area as vectors, text as text with
/// its embedded font. With `-file`, the file F gets it, through `open` of
/// the interpreter, so the capabilities of files apply.
pub fn pdfCommand(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const a = try readArea(w, it, args, true);
    const gpa = w.app.gpa;
    var inner: draw.Picture = .{};
    defer inner.deinit(gpa);
    var outer: draw.Picture = .{};
    defer outer.deinit(gpa);
    try areaPicture(w, it, a, &inner, &outer, .pdf);
    const bytes = try @import("../drawcmd.zig").pdfBytes(w.app, it, &outer, a.w, a.h);
    const data = try ztcl.value.newBytes(it.alloc(), bytes);
    if (a.file) |f| {
        _ = try it.evalWords(&.{ .{ .str = "::ztk::priv::writebinary" }, f, data });
        return Value.empty;
    }
    return data;
}

fn hexColor(a: std.mem.Allocator, c: [4]f32) ![]u8 {
    const b = struct {
        fn f(x: f32) u8 {
            return @intFromFloat(@round(std.math.clamp(x, 0, 1) * 255));
        }
    }.f;
    return std.fmt.allocPrint(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ b(c[0]), b(c[1]), b(c[2]) });
}

const Mat = @import("../draw/draw.zig").Mat;
const svgread = @import("../draw/svgread.zig");

/// `-transform M` for a matrix that is not the identity.
fn addTransform(a: std.mem.Allocator, words: *std.ArrayListUnmanaged(Value), m: Mat) !void {
    if (m.a == 1 and m.b == 0 and m.c == 0 and m.d == 1 and m.e == 0 and m.f == 0) return;
    var mv: [6]Value = undefined;
    for ([_]f64{ m.a, m.b, m.c, m.d, m.e, m.f }, &mv) |x, *o| o.* = .{ .str = try options.formatDouble(a, x) };
    try words.appendSlice(a, &.{ .{ .str = "-transform" }, try ztcl.value.newList(a, &mv) });
}

/// The matrix `m` after a scale by `sx` and `sy` and a move to `x` and `y`.
fn placed(m: Mat, sx: f64, sy: f64, x: f64, y: f64) Mat {
    return .{ .a = m.a * sx, .b = m.b * sx, .c = m.c * sy, .d = m.d * sy, .e = m.a * x + m.c * y + m.e, .f = m.b * x + m.d * y + m.f };
}

/// Moves item `id` to the top of the layer `layer` of the canvas, made
/// at the top when there is none of that name. An empty name keeps the
/// item in the current layer.
fn toLayer(w: *Widget, it: *ztcl.Interp, id: Value, layer: []const u8) ztcl.Error!Value {
    if (layer.len == 0) return id;
    const names = try it.list(try it.evalWords(&.{ .{ .str = w.path }, .{ .str = "layer" }, .{ .str = "names" } }));
    const have = for (names) |n| {
        if (std.mem.eql(u8, try it.str(n), layer)) break true;
    } else false;
    if (!have) _ = try it.evalWords(&.{ .{ .str = w.path }, .{ .str = "layer" }, .{ .str = "create" }, .{ .str = layer } });
    _ = try it.evalWords(&.{ .{ .str = w.path }, .{ .str = "layer" }, .{ .str = "set" }, id, .{ .str = layer } });
    return id;
}

/// The name of the paint of gradient `g`, made with `CANVAS paint create`
/// at its first use with the first free name `svgN`.
fn paintOf(w: *Widget, it: *ztcl.Interp, grads: []const svgread.Gradient, names: []?Value, g: usize) ztcl.Error!Value {
    if (names[g]) |n| return n;
    const a = it.alloc();
    const gr = grads[g];
    var k: usize = 1;
    const name: Value = while (true) : (k += 1) {
        const n: Value = .{ .str = try std.fmt.allocPrint(a, "svg{d}", .{k}) };
        if (it.evalWords(&.{ .{ .str = w.path }, .{ .str = "paint" }, .{ .str = "cget" }, n, .{ .str = "-type" } })) |_| continue else |_| break n;
    };
    const num = struct {
        fn f(al: std.mem.Allocator, x: f64) !Value {
            return .{ .str = try options.formatDouble(al, x) };
        }
    }.f;
    var stops: std.ArrayListUnmanaged(Value) = .empty;
    for (gr.stops) |st| try stops.appendSlice(a, &.{ try num(a, st.offset), .{ .str = try hexColor(a, st.color) } });
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ .{ .str = w.path }, .{ .str = "paint" }, .{ .str = "create" }, name });
    if (gr.radial) {
        try words.appendSlice(a, &.{ .{ .str = "-type" }, .{ .str = "radial" }, .{ .str = "-center" }, try ztcl.value.newList(a, &.{ try num(a, gr.v[0]), try num(a, gr.v[1]) }), .{ .str = "-radius" }, try num(a, gr.v[2]), .{ .str = "-focus" }, try ztcl.value.newList(a, &.{ try num(a, gr.v[3]), try num(a, gr.v[4]) }) });
    } else {
        try words.appendSlice(a, &.{ .{ .str = "-type" }, .{ .str = "linear" }, .{ .str = "-from" }, try ztcl.value.newList(a, &.{ try num(a, gr.v[0]), try num(a, gr.v[1]) }), .{ .str = "-to" }, try ztcl.value.newList(a, &.{ try num(a, gr.v[2]), try num(a, gr.v[3]) }) });
    }
    try words.appendSlice(a, &.{ .{ .str = "-stops" }, try ztcl.value.newList(a, stops.items), .{ .str = "-units" }, .{ .str = if (gr.box_units) "item" else "canvas" }, .{ .str = "-spread" }, .{ .str = @tagName(gr.spread) } });
    try addTransform(a, &words, gr.m);
    _ = try it.evalWords(words.items);
    names[g] = name;
    return name;
}

/// A text item at the baseline of an SVG `text`: the anchor is the
/// bottom of the font, so the item moves down by the descent.
fn importText(w: *Widget, it: *ztcl.Interp, t: svgread.Text, tags: ?Value) ztcl.Error!Value {
    const a = it.alloc();
    var fw: std.ArrayListUnmanaged(Value) = .empty;
    try fw.appendSlice(a, &.{ .{ .str = if (t.family.len > 0) t.family else "TkDefaultFont" }, .{ .int = -@as(i64, @intFromFloat(std.math.clamp(@round(t.size), 1, numbers.max_font_size))) } });
    if (t.bold) try fw.append(a, .{ .str = "bold" });
    if (t.italic) try fw.append(a, .{ .str = "italic" });
    const font = try ztcl.value.newList(a, fw.items);
    const descent = try it.int(try it.evalWords(&.{ .{ .str = "font" }, .{ .str = "metrics" }, font, .{ .str = "-descent" } }));
    var words: std.ArrayListUnmanaged(Value) = .empty;
    const anchor: []const u8 = switch (t.anchor) {
        .start => "sw",
        .middle => "s",
        .end => "se",
    };
    try words.appendSlice(a, &.{ .{ .str = w.path }, .{ .str = "create" }, .{ .str = "text" }, .{ .int = 0 }, .{ .int = 0 }, .{ .str = "-text" }, .{ .str = t.text }, .{ .str = "-anchor" }, .{ .str = anchor }, .{ .str = "-font" }, font });
    try words.appendSlice(a, &.{ .{ .str = "-fill" }, .{ .str = if (t.fill) |c| try hexColor(a, c) else "" } });
    try addTransform(a, &words, placed(t.m, 1, 1, t.x, t.y + @as(f64, @floatFromInt(descent))));
    if (tags) |tg| try words.appendSlice(a, &.{ .{ .str = "-tags" }, tg });
    return @import("create.zig").createItem(w, it, words.items);
}

/// An image item of a new photo of the bytes or of the file of an SVG
/// `image`, scaled to the box of the element, or null for a file with no
/// file capability.
fn importImage(w: *Widget, it: *ztcl.Interp, im: svgread.Image, tags: ?Value) ztcl.Error!?Value {
    const a = it.alloc();
    // With no file capability, an image of a file is left out.
    if (im.file.len > 0 and it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0) return null;
    const photo = if (im.file.len > 0)
        // A file goes through `image create photo -file`, with the file
        // capability and the paths of the interpreter.
        try it.evalWords(&.{ .{ .str = "image" }, .{ .str = "create" }, .{ .str = "photo" }, .{ .str = "-file" }, .{ .str = im.file } })
    else blk: {
        const enc = std.base64.standard.Encoder;
        const b64 = try a.alloc(u8, enc.calcSize(im.data.len));
        _ = enc.encode(b64, im.data);
        break :blk it.evalWords(&.{ .{ .str = "image" }, .{ .str = "create" }, .{ .str = "photo" }, .{ .str = "-data" }, .{ .str = b64 } }) catch return it.fail("the data of an image of the SVG document is not a picture", .{});
    };
    const pw = try it.int(try it.evalWords(&.{ .{ .str = "image" }, .{ .str = "width" }, photo }));
    const ph = try it.int(try it.evalWords(&.{ .{ .str = "image" }, .{ .str = "height" }, photo }));
    const sx = if (im.width > 0 and pw > 0) im.width / @as(f64, @floatFromInt(pw)) else 1;
    const sy = if (im.height > 0 and ph > 0) im.height / @as(f64, @floatFromInt(ph)) else 1;
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ .{ .str = w.path }, .{ .str = "create" }, .{ .str = "image" }, .{ .int = 0 }, .{ .int = 0 }, .{ .str = "-image" }, photo, .{ .str = "-anchor" }, .{ .str = "nw" } });
    try addTransform(a, &words, placed(im.m, sx, sy, im.x, im.y));
    if (tags) |tg| try words.appendSlice(a, &.{ .{ .str = "-tags" }, tg });
    return try @import("create.zig").createItem(w, it, words.items);
}

/// `CANVAS svg import DATA ?-tags TAGS?`: a path item for each shape, a
/// text item for each text, and an image item for each image of a data
/// URI of the SVG document DATA (`draw/svgread.zig`), from the bottom to the top,
/// at the coordinates of the document in canvas units. Gives the new ids.
fn importCommand(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len != 1 and args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} svg import data ?-tags tags?\"", .{w.path});
    var tags: ?Value = null;
    if (args.len == 3) {
        const opt = try it.str(args[1]);
        if (!std.mem.eql(u8, opt, "-tags")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -tags", .{opt});
        tags = args[2];
    }
    const pathdata = @import("../draw/pathdata.zig");
    const gpa = w.app.gpa;
    const doc = svgread.read(gpa, try it.str(args[0])) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("the data is not an SVG document", .{});
    defer doc.deinit(gpa);
    const a = it.alloc();
    const create = @import("create.zig");
    var ids: std.ArrayListUnmanaged(Value) = .empty;
    // A layer of Inkscape becomes the current layer when it is made; the
    // current layer of the canvas comes back after the import.
    const current = try it.evalWords(&.{ .{ .str = w.path }, .{ .str = "layer" }, .{ .str = "current" } });
    defer _ = it.evalWords(&.{ .{ .str = w.path }, .{ .str = "layer" }, .{ .str = "current" }, current }) catch {};
    // The paint name of each gradient, made at its first use.
    const names = try a.alloc(?Value, doc.gradients.len);
    @memset(names, null);
    for (doc.items) |item| {
        const sh = switch (item) {
            .shape => |sh| sh,
            .text => |t| {
                try ids.append(a, try toLayer(w, it, try importText(w, it, t, tags), t.layer));
                continue;
            },
            .image => |im| {
                const id = (try importImage(w, it, im, tags)) orelse continue;
                try ids.append(a, try toLayer(w, it, id, im.layer));
                continue;
            },
        };
        var words: std.ArrayListUnmanaged(Value) = .empty;
        const data = pathdata.format(a, sh.segs) catch return error.OutOfMemory;
        try words.appendSlice(a, &.{ .{ .str = w.path }, .{ .str = "create" }, .{ .str = "path" }, .{ .str = data } });
        const fill: []const u8 = if (sh.fill) |c| try hexColor(a, c) else "";
        const stroke: []const u8 = if (sh.stroke) |c| try hexColor(a, c) else "";
        try words.appendSlice(a, &.{ .{ .str = "-fill" }, .{ .str = fill }, .{ .str = "-outline" }, .{ .str = stroke } });
        if (sh.stroke != null) try words.appendSlice(a, &.{ .{ .str = "-width" }, .{ .str = try options.formatDouble(a, sh.width) } });
        const fa = (if (sh.fill) |c| c[3] else 1) * sh.fill_opacity;
        const sa = (if (sh.stroke) |c| c[3] else 1) * sh.stroke_opacity;
        if (fa < 1) try words.appendSlice(a, &.{ .{ .str = "-fillopacity" }, .{ .str = try options.formatDouble(a, fa) } });
        if (sa < 1) try words.appendSlice(a, &.{ .{ .str = "-strokeopacity" }, .{ .str = try options.formatDouble(a, sa) } });
        if (sh.opacity < 1) try words.appendSlice(a, &.{ .{ .str = "-opacity" }, .{ .str = try options.formatDouble(a, sh.opacity) } });
        if (sh.evenodd) try words.appendSlice(a, &.{ .{ .str = "-fillrule" }, .{ .str = "evenodd" } });
        if (sh.cap != .butt) try words.appendSlice(a, &.{ .{ .str = "-capstyle" }, .{ .str = if (sh.cap == .round) "round" else "projecting" } });
        if (sh.join != .miter) try words.appendSlice(a, &.{ .{ .str = "-joinstyle" }, .{ .str = @tagName(sh.join) } });
        if (sh.join == .miter and sh.miter != items.miter_limit_default and (sh.stroke != null or sh.stroke_grad != null)) try words.appendSlice(a, &.{ .{ .str = "-miterlimit" }, .{ .str = try options.formatDouble(a, sh.miter) } });
        try addTransform(a, &words, sh.m);
        if (sh.fill_grad) |g| {
            const name = try paintOf(w, it, doc.gradients, names, g);
            const layer = try ztcl.value.newList(a, &.{ .{ .str = "paint" }, name, .{ .str = "opacity" }, .{ .str = try options.formatDouble(a, sh.fill_opacity) } });
            try words.appendSlice(a, &.{ .{ .str = "-fills" }, try ztcl.value.newList(a, &.{layer}) });
        }
        if (sh.stroke_grad) |g| {
            const name = try paintOf(w, it, doc.gradients, names, g);
            const cap: []const u8 = switch (sh.cap) {
                .butt => "butt",
                .round => "round",
                .square => "projecting",
            };
            const layer = try ztcl.value.newList(a, &.{ .{ .str = "paint" }, name, .{ .str = "width" }, .{ .str = try options.formatDouble(a, sh.width) }, .{ .str = "opacity" }, .{ .str = try options.formatDouble(a, sh.stroke_opacity) }, .{ .str = "cap" }, .{ .str = cap }, .{ .str = "join" }, .{ .str = @tagName(sh.join) } });
            try words.appendSlice(a, &.{ .{ .str = "-strokes" }, try ztcl.value.newList(a, &.{layer}) });
        }
        if (tags) |t| try words.appendSlice(a, &.{ .{ .str = "-tags" }, t });
        try ids.append(a, try toLayer(w, it, try create.createItem(w, it, words.items), sh.layer));
    }
    return ztcl.value.wrapList(a, ids.items);
}
