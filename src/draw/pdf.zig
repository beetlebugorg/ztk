//! Writes a picture of the drawing API (`draw.Picture`) as a PDF page of
//! vectors, with the PDF writer of ztcl (`ztcl.pdf_writer`).
//!
//! The page is WIDTH by HEIGHT units at 72 units for each 96: a unit is
//! a pixel at the scale 1, and 0.75 point, as the PostScript of a canvas.
//! The base matrix turns the y axis down, so each command keeps the
//! coordinates of the picture.
//!
//! - A fill is a path with its rule. A fill with a linear or a radial
//!   gradient is a shading of type 2 or 3 under the path as a clip; a
//!   conic gradient and a stroke with a gradient use the color of the
//!   paint. A stop with alpha gives the fill a soft mask: the same shading
//!   with the gray of the alpha of each stop (ztk#2404). A stroke is a path with its
//!   width, caps, joins, miter limit, and dashes. The width of a stroke is
//!   in pixels at each zoom, so the writer divides it by the scale of the
//!   transforms of the pushes and the nested pictures. An arc becomes
//!   cubics (`pathdata.arcCubics`), and a quadratic a cubic.
//! - A rect is a path with its radii, and its border a stroke inside it.
//! - A text is a run of the embedded subset of its TrueType font. The text
//!   turns the y axis up again around its point, so the glyphs stand up.
//!   A text is opaque: its alpha and opacity are not used yet. A variable
//!   font, such as the built-in Inter, embeds its default instance.
//! - An image is the PNG of the photo, turned to stand up too.
//! - A push is a saved state with its transform and its clip. Its opacity
//!   multiplies the opacity of each command inside it, as the renderers
//!   blend each command alone.
//! - A picture inside the picture is a saved state with its transform, to
//!   a depth of 8.
//!
//! The caller gives the look-ups that need the app (`Resolve`).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const pw = ztcl.pdf_writer;

/// A font for a text: the bytes of its TrueType file and its size in units.
pub const FontFile = struct {
    bytes: []const u8,
    size: f64,
    /// The value of the axis `wght` of a variable file, or null for a file
    /// with no such axis.
    weight: ?u16 = null,
    /// The shear of an italic whose file is upright, or 0.
    slant: f32 = 0,
};

pub const Resolve = struct {
    ctx: *anyopaque,
    picture: *const fn (ctx: *anyopaque, name: []const u8) ?*draw.Picture,
    /// The PNG of a photo, from `gpa`, or null.
    png: *const fn (ctx: *anyopaque, gpa: std.mem.Allocator, name: []const u8) ?[]u8,
    /// The font of a description of Tk, or null to leave the text out.
    font: *const fn (ctx: *anyopaque, desc: []const u8) ?FontFile,
};

pub const Error = pw.Error;

const max_depth = 8;
/// Points for each unit.
const pt: f64 = 0.75;

/// The bytes of a PDF file of one page with `pic` on it.
pub fn write(gpa: std.mem.Allocator, pic: *const draw.Picture, width: f64, height: f64, res: Resolve) Error![]u8 {
    var doc = pw.Doc.init(gpa);
    defer doc.deinit();
    const pg = try doc.addPage(@floatCast(width * pt), @floatCast(height * pt));
    var s: State = .{ .gpa = gpa, .doc = &doc, .pg = pg, .res = res };
    defer s.fonts.deinit(gpa);
    try doc.save(pg);
    try doc.transform(pg, .{ @floatCast(pt), 0, 0, @floatCast(-pt), 0, @floatCast(height * pt) });
    try s.picture(pic, 0);
    try doc.restore(pg);
    return doc.write();
}

const State = struct {
    gpa: std.mem.Allocator,
    doc: *pw.Doc,
    pg: u32,
    res: Resolve,
    /// The scale of the transforms inside the base matrix.
    scale: f64 = 1,
    opacity: f32 = 1,
    /// The font id of each font file, by the address of its bytes and the
    /// weight.
    fonts: std.AutoHashMapUnmanaged(struct { usize, ?u16 }, ?u32) = .empty,

    const Saved = struct { scale: f64, opacity: f32 };

    fn picture(s: *State, pic: *const draw.Picture, depth: u32) Error!void {
        var stack: std.ArrayListUnmanaged(Saved) = .empty;
        defer stack.deinit(s.gpa);
        for (pic.ops.items) |op| switch (op) {
            .shape => |i| try s.shape(pic, &pic.cmds.items[i]),
            .glyph => |g| {
                var c = try pic.glyphCmd(s.gpa, g);
                defer c.path.deinit(s.gpa);
                try s.shape(pic, &c);
            },
            .rect => |r| try s.rect(r.r, r.style),
            .text => |t| try s.text(t.x, t.y, t.str, t.style),
            .text_path => {},
            .image => |im| try s.image(im.name, im.r, im.style),
            .push => |st| {
                try stack.append(s.gpa, .{ .scale = s.scale, .opacity = s.opacity });
                try s.doc.save(s.pg);
                // The clip is in the units at the push, before its transform.
                if (st.clip) |c| {
                    var ops: std.ArrayListUnmanaged(u8) = .empty;
                    defer ops.deinit(s.gpa);
                    try ops.print(s.gpa, "{d:.3} {d:.3} {d:.3} {d:.3} re\n", .{ c[0], c[1], c[2], c[3] });
                    try s.doc.clip(s.pg, ops.items, false);
                }
                try s.clipPath(pic, st.clip_path);
                try s.matrix(st.transform);
                s.opacity *= st.opacity;
            },
            .pop => if (stack.pop()) |sv| {
                try s.doc.restore(s.pg);
                s.scale = sv.scale;
                s.opacity = sv.opacity;
            },
            .picture => |p| {
                if (depth + 1 >= max_depth) continue;
                const other: *const draw.Picture = switch (p.ref) {
                    .ptr => |ptr| ptr,
                    .name => |n| s.res.picture(s.res.ctx, n) orelse continue,
                };
                if (other == pic) continue;
                const scale = s.scale;
                try s.doc.save(s.pg);
                try s.matrix(p.m);
                try s.picture(other, depth + 1);
                try s.doc.restore(s.pg);
                s.scale = scale;
            },
        };
        while (stack.pop()) |sv| {
            try s.doc.restore(s.pg);
            s.scale = sv.scale;
            s.opacity = sv.opacity;
        }
    }

    fn matrix(s: *State, m: draw.Mat) Error!void {
        if (m.a == 1 and m.b == 0 and m.c == 0 and m.d == 1 and m.e == 0 and m.f == 0) return;
        try s.doc.transform(s.pg, .{ @floatCast(m.a), @floatCast(m.b), @floatCast(m.c), @floatCast(m.d), @floatCast(m.e), @floatCast(m.f) });
        s.scale *= m.unit();
    }

    /// The shading of a linear or radial gradient, in the units of the
    /// picture: the points of the gradient go through its matrix, and the
    /// radius by the scale of the matrix. A spread other than pad pads.
    /// With `alpha`, the color of each stop is the gray of its alpha, for
    /// the soft mask of the gradient (ztk#2404).
    fn shading(s: *State, g: draw.Gradient, alpha: bool) Error!?u32 {
        if (g.kind == .conic or g.stops.len == 0) return null;
        var stops: [64]pw.Stop = undefined;
        const n = @min(g.stops.len, stops.len);
        for (g.stops[0..n], stops[0..n]) |a, *b| b.* = .{ .offset = @floatCast(std.math.clamp(a.offset, 0, 1)), .color = if (alpha) rgb(.{ a.color[3], a.color[3], a.color[3], 1 }) else rgb(a.color) };
        const f = struct {
            fn p(m: draw.Mat, q: [2]f64) [2]f32 {
                const r = m.apply(q[0], q[1]);
                return .{ @floatCast(r[0]), @floatCast(r[1]) };
            }
        }.p;
        if (g.kind == .linear) {
            const a = f(g.m, g.from);
            const b = f(g.m, g.to);
            return try s.doc.addShading(false, .{ a[0], a[1], b[0], b[1], 0, 0 }, stops[0..n], .{ true, true });
        }
        const c = f(g.m, g.center);
        const o = f(g.m, g.focus orelse g.center);
        const r: f32 = @floatCast(g.radius * g.m.unit());
        return try s.doc.addShading(true, .{ o[0], o[1], 0, c[0], c[1], r }, stops[0..n], .{ true, true });
    }

    fn hasAlpha(g: draw.Gradient) bool {
        for (g.stops) |st| if (st.color[3] < 1) return true;
        return false;
    }

    /// Clips the page to the clip `k` of a picture (`Cmd.clip`) and to the
    /// clips around it, until the next restore.
    fn clipPath(s: *State, pic: *const draw.Picture, k: u32) Error!void {
        var i = k;
        while (i > 0 and i <= pic.clips.items.len) {
            const c = pic.clips.items[i - 1];
            var ops: std.ArrayListUnmanaged(u8) = .empty;
            defer ops.deinit(s.gpa);
            try pathOps(s.gpa, &ops, c.path.segs.items);
            try s.doc.clip(s.pg, ops.items, c.rule == .evenodd);
            i = c.parent;
        }
    }

    fn shape(s: *State, pic: *const draw.Picture, c: *const draw.Picture.Cmd) Error!void {
        if (c.clip != 0) {
            try s.doc.save(s.pg);
            try s.clipPath(pic, c.clip);
        }
        try s.inked(pic, c);
        if (c.clip != 0) try s.doc.restore(s.pg);
    }

    fn inked(s: *State, pic: *const draw.Picture, c: *const draw.Picture.Cmd) Error!void {
        var ops: std.ArrayListUnmanaged(u8) = .empty;
        defer ops.deinit(s.gpa);
        try pathOps(s.gpa, &ops, c.path.segs.items);
        const a = c.paint.color[3] * c.paint.opacity * s.opacity;
        const gr: ?draw.Gradient = if (c.op == .fill) if (c.paint.gradient) |gi| (if (gi < pic.gradients.items.len) pic.gradients.items[gi] else null) else null else null;
        const grad: ?u32 = if (gr) |g| try s.shading(g, false) else null;
        switch (c.op) {
            .fill => if (grad) |sh| {
                const ga = c.paint.opacity * s.opacity;
                // A stop with alpha: the gray of the alphas is the soft
                // mask of the fill, in a saved state.
                const mask: ?u32 = if (hasAlpha(gr.?)) try s.shading(gr.?, true) else null;
                if (mask) |m| {
                    try s.doc.save(s.pg);
                    try s.doc.begin(s.pg, true, null, null, false);
                    try s.doc.path(s.pg, ops.items, .{ .paint = m, .evenodd = c.rule == .evenodd });
                    try s.doc.end(s.pg, true);
                }
                try s.doc.path(s.pg, ops.items, .{ .paint = sh, .evenodd = c.rule == .evenodd, .fill_opacity = if (ga < 1) ga else null });
                if (mask != null) try s.doc.restore(s.pg);
            } else try s.doc.path(s.pg, ops.items, .{ .fill = rgb(c.paint.color), .evenodd = c.rule == .evenodd, .fill_opacity = if (a < 1) a else null }),
            .stroke => {
                const st = c.stroke;
                const unit: f32 = if (st.dash_width_px > 0) st.dash_width_px else st.width_px;
                var dash: [64]f32 = undefined;
                const n = @min(st.dasharray.len, dash.len);
                for (st.dasharray[0..n], dash[0..n]) |d, *o| o.* = @floatCast(d * unit / s.scale);
                try s.doc.path(s.pg, ops.items, .{
                    .stroke = rgb(c.paint.color),
                    .width = @floatCast(st.width_px / s.scale),
                    .cap = switch (st.cap) {
                        .butt => .butt,
                        .round => .round,
                        .square => .square,
                    },
                    .join = switch (st.join) {
                        .miter => .miter,
                        .round => .round,
                        .bevel => .bevel,
                    },
                    .miter = st.miter_limit,
                    .dash = if (n > 0) dash[0..n] else null,
                    .stroke_opacity = if (a < 1) a else null,
                });
            },
        }
    }

    fn rect(s: *State, r: [4]f64, st: draw.RectStyle) Error!void {
        var ops: std.ArrayListUnmanaged(u8) = .empty;
        defer ops.deinit(s.gpa);
        try boxOps(s.gpa, &ops, r, st.radii);
        const a = st.color[3] * st.opacity * s.opacity;
        try s.doc.path(s.pg, ops.items, .{ .fill = rgb(st.color), .fill_opacity = if (a < 1) a else null });
        if (st.border_width > 0) {
            const h: f64 = st.border_width / 2;
            var radii = st.radii;
            for (&radii) |*x| x.* = @max(0, x.* - st.border_width / 2);
            ops.clearRetainingCapacity();
            try boxOps(s.gpa, &ops, .{ r[0] + h, r[1] + h, r[2] - 2 * h, r[3] - 2 * h }, radii);
            const b = st.border_color[3] * st.opacity * s.opacity;
            try s.doc.path(s.pg, ops.items, .{ .stroke = rgb(st.border_color), .width = st.border_width, .stroke_opacity = if (b < 1) b else null });
        }
    }

    fn fontId(s: *State, f: FontFile) Error!?u32 {
        const key = .{ @intFromPtr(f.bytes.ptr), f.weight };
        if (s.fonts.get(key)) |id| return id;
        // A file that the writer can not read leaves its texts out.
        const added = if (f.weight) |w| s.doc.addFontInstance(f.bytes, &.{.{ .tag = "wght".*, .value = @floatFromInt(w) }}) else s.doc.addFont(f.bytes);
        const id: ?u32 = added catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => null,
        };
        try s.fonts.put(s.gpa, key, id);
        return id;
    }

    fn text(s: *State, x: f64, y: f64, str: []const u8, st: draw.TextStyle) Error!void {
        const f = s.res.font(s.res.ctx, st.font) orelse return;
        const id = (try s.fontId(f)) orelse return;
        try s.doc.save(s.pg);
        // The y axis up again at the base line, so the glyphs stand up.
        try s.doc.transform(s.pg, .{ 1, 0, f.slant, -1, @floatCast(x), @floatCast(y) });
        _ = try s.doc.text(s.pg, id, @floatCast(f.size), 0, 0, str, rgb(st.color), false);
        try s.doc.restore(s.pg);
    }

    fn image(s: *State, name: []const u8, r: [4]f64, st: draw.ImageStyle) Error!void {
        _ = st;
        const bytes = s.res.png(s.res.ctx, s.gpa, name) orelse return;
        defer s.gpa.free(bytes);
        const id = s.doc.addImage(bytes) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => return,
        };
        // The image stands up: its first row goes at the top of the rect.
        try s.doc.image(s.pg, id, @floatCast(r[0]), @floatCast(r[1] + r[3]), @floatCast(r[2]), @floatCast(-r[3]));
    }
};

fn rgb(c: [4]f32) pw.Rgb {
    return .{ c[0], c[1], c[2] };
}

fn boxOps(gpa: std.mem.Allocator, ops: *std.ArrayListUnmanaged(u8), r: [4]f64, radii: [4]f32) !void {
    if (std.mem.allEqual(f32, &radii, 0)) {
        try ops.print(gpa, "{d:.3} {d:.3} {d:.3} {d:.3} re\n", .{ r[0], r[1], @max(0, r[2]), @max(0, r[3]) });
        return;
    }
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.roundRect(gpa, r[0], r[1], r[2], r[3], .{ radii[0], radii[1], radii[2], radii[3] });
    try pathOps(gpa, ops, p.segs.items);
}

/// The path operators of PDF for the segments: `m`, `l`, `c`, and `h`.
pub fn pathOps(gpa: std.mem.Allocator, ops: *std.ArrayListUnmanaged(u8), segs: []const pathdata.Seg) !void {
    var cur: pathdata.P = .{ 0, 0 };
    var start: pathdata.P = .{ 0, 0 };
    for (segs) |sg| switch (sg) {
        .move => |p| {
            try ops.print(gpa, "{d:.3} {d:.3} m\n", .{ p[0], p[1] });
            cur = p;
            start = p;
        },
        .line => |p| {
            try ops.print(gpa, "{d:.3} {d:.3} l\n", .{ p[0], p[1] });
            cur = p;
        },
        .cubic => |c| {
            try ops.print(gpa, "{d:.3} {d:.3} {d:.3} {d:.3} {d:.3} {d:.3} c\n", .{ c[0][0], c[0][1], c[1][0], c[1][1], c[2][0], c[2][1] });
            cur = c[2];
        },
        .quad => |q| {
            // The cubic of the quadratic: the controls at 2/3 of the way
            // to the control point.
            const c1: pathdata.P = .{ cur[0] + 2.0 / 3.0 * (q[0][0] - cur[0]), cur[1] + 2.0 / 3.0 * (q[0][1] - cur[1]) };
            const c2: pathdata.P = .{ q[1][0] + 2.0 / 3.0 * (q[0][0] - q[1][0]), q[1][1] + 2.0 / 3.0 * (q[0][1] - q[1][1]) };
            try ops.print(gpa, "{d:.3} {d:.3} {d:.3} {d:.3} {d:.3} {d:.3} c\n", .{ c1[0], c1[1], c2[0], c2[1], q[1][0], q[1][1] });
            cur = q[1];
        },
        .arc => |a| {
            var cs: [4][3]pathdata.P = undefined;
            const n = pathdata.arcCubics(cur, a, &cs);
            if (n == 0) try ops.print(gpa, "{d:.3} {d:.3} l\n", .{ a.to[0], a.to[1] });
            for (cs[0..n]) |c| try ops.print(gpa, "{d:.3} {d:.3} {d:.3} {d:.3} {d:.3} {d:.3} c\n", .{ c[0][0], c[0][1], c[1][0], c[1][1], c[2][0], c[2][1] });
            cur = a.to;
        },
        .close => {
            try ops.appendSlice(gpa, "h\n");
            cur = start;
        },
    };
}

test "pdf: the operators of a path with an arc and a quadratic" {
    const gpa = std.testing.allocator;
    var ops: std.ArrayListUnmanaged(u8) = .empty;
    defer ops.deinit(gpa);
    const segs = [_]pathdata.Seg{ .{ .move = .{ 0, 0 } }, .{ .quad = .{ .{ 3, 3 }, .{ 6, 0 } } }, .{ .arc = .{ .rx = 3, .ry = 3, .rot = 0, .large = false, .sweep = true, .to = .{ 0, 0 } } }, .close };
    try pathOps(gpa, &ops, &segs);
    try std.testing.expect(std.mem.startsWith(u8, ops.items, "0.000 0.000 m\n2.000 2.000 4.000 2.000 6.000 0.000 c\n"));
    try std.testing.expect(std.mem.endsWith(u8, ops.items, "0.000 0.000 c\nh\n"));
}
