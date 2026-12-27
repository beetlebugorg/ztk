//! Writes a picture of the drawing API (`draw.Picture`) as the operators
//! of a PostScript page of level 3, with no prolog of its own.
//!
//! The writer walks the commands of the picture in order:
//!
//! - A fill is a path of `moveto`, `lineto`, `curveto`, and `closepath`,
//!   then `fill` or `eofill` by its rule. A quadratic curve is raised to
//!   a cubic one, and an arc is one cubic curve for each quarter turn.
//! - A stroke sets the width, the cap, the join, the miter limit, and the
//!   dash. With `page_strokes` the width counts in the space at the start,
//!   as in the renderers of a picture: the path goes in under the
//!   transforms, and the stroke is under the matrix of the start.
//! - A linear or a radial gradient is a `shfill` in the clip of the path.
//!   Its function joins one exponential function for each pair of stops.
//!   With the spread `repeat` or `reflect`, the stops repeat over each
//!   period that the box of the path has. The line of a linear gradient
//!   goes to the space of the path: its start, and the point where the
//!   gradient is 1 on the normal of its lines of one color.
//! - A push is `gsave`, a `rectclip` for its clip, and `concat`.
//!
//! PostScript has no opacity and no conic gradient, and its fonts have
//! other glyphs. `vector` tells whether the operators can draw a picture;
//! the caller draws an image of any other one.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const Writer = std.Io.Writer;
const P = pathdata.P;

pub const Mode = enum { color, gray, mono };

/// The PostScript that sets a color, in place of `setrgbcolor`.
pub const Named = struct { color: [4]f32, ps: []const u8 };

pub const Options = struct {
    gpa: std.mem.Allocator,
    ctx: *anyopaque,
    /// The picture of a name, or null.
    picture: *const fn (ctx: *anyopaque, name: []const u8) ?*draw.Picture,
    mode: Mode = .color,
    named: []const Named = &.{},
    /// The width of a stroke ignores the transforms of the picture.
    page_strokes: bool = false,
};

/// `NeedsImage`: the picture has a part with no operators, and `vector`
/// was not asked about this same picture.
pub const Error = Writer.Error || std.mem.Allocator.Error || error{NeedsImage};

/// The most periods of a gradient with the spread `repeat` or `reflect`.
const max_periods = 64;

/// An opacity from here on is opaque: more than half a step of 8 bits.
const opaque_from = 0.998;
/// An opacity up to here draws nothing.
const clear_to = 0.002;

/// The color in the mode of the page: the luminance of the YIQ model for
/// gray, and black or white for mono.
pub fn tone(mode: Mode, c: [3]f64) [3]f64 {
    if (mode == .color) return c;
    const l = 0.30 * c[0] + 0.59 * c[1] + 0.11 * c[2];
    return @splat(if (mode == .gray) l else if (l < 0.5) 0 else 1);
}

/// A number with at most `places` places and no zeros at the end.
fn numAt(w: *Writer, v: f64, comptime places: u8) Writer.Error!void {
    var buf: [400]u8 = undefined;
    if (!std.math.isFinite(v)) return w.writeByte('0');
    const t = std.fmt.bufPrint(&buf, std.fmt.comptimePrint("{{d:.{d}}}", .{places}), .{v}) catch return w.writeByte('0');
    const s = std.mem.trimEnd(u8, std.mem.trimEnd(u8, t, "0"), ".");
    try w.writeAll(if (s.len == 0 or std.mem.eql(u8, s, "-0") or std.mem.eql(u8, s, "-")) "0" else s);
}

fn num(w: *Writer, v: f64) Writer.Error!void {
    try numAt(w, v, 4);
    try w.writeByte(' ');
}

/// A matrix and `concat`. Its numbers have 9 places: a point at 1000 with
/// 3 places in a turn is off by half a unit.
pub fn concat(w: *Writer, m: [6]f64) Writer.Error!void {
    try w.writeByte('[');
    for (m, 0..) |v, i| {
        if (i > 0) try w.writeByte(' ');
        try numAt(w, v, 9);
    }
    try w.writeAll("] concat\n");
}

fn array(m: draw.Mat) [6]f64 {
    return .{ m.a, m.b, m.c, m.d, m.e, m.f };
}

/// The operators of a path, with `newpath` before them.
pub fn path(w: *Writer, segs: []const pathdata.Seg) Writer.Error!void {
    try w.writeAll("newpath\n");
    var at: P = .{ 0, 0 };
    var start: P = .{ 0, 0 };
    for (segs, 0..) |sg, i| {
        if (i == 0 and sg != .move) {
            if (sg == .close) continue;
            try w.writeAll("0 0 moveto\n");
        }
        switch (sg) {
            .move => |p| {
                try pt(w, p);
                try w.writeAll("moveto\n");
                start = p;
            },
            .line => |p| try line(w, p),
            .cubic => |c| try curve(w, c),
            .quad => |q| {
                const k = 2.0 / 3.0;
                try curve(w, .{
                    .{ at[0] + (q[0][0] - at[0]) * k, at[1] + (q[0][1] - at[1]) * k },
                    .{ q[1][0] + (q[0][0] - q[1][0]) * k, q[1][1] + (q[0][1] - q[1][1]) * k },
                    q[1],
                });
            },
            .arc => |a| {
                var cs: [4][3]P = undefined;
                const n = pathdata.arcCubics(at, a, &cs);
                if (n == 0) try line(w, a.to);
                for (cs[0..n]) |c| try curve(w, c);
            },
            .close => {
                try w.writeAll("closepath\n");
                at = start;
            },
        }
        if (sg.end()) |e| at = e;
    }
}

fn pt(w: *Writer, p: P) Writer.Error!void {
    try num(w, p[0]);
    try num(w, p[1]);
}

fn line(w: *Writer, p: P) Writer.Error!void {
    try pt(w, p);
    try w.writeAll("lineto\n");
}

fn curve(w: *Writer, c: [3]P) Writer.Error!void {
    for (c) |p| try pt(w, p);
    try w.writeAll("curveto\n");
}

/// Adds the box x0 y0 x1 y1 to the path.
pub fn boxPath(w: *Writer, b: [4]f64) Writer.Error!void {
    try pt(w, .{ b[0], b[1] });
    try w.writeAll("moveto ");
    try pt(w, .{ b[2], b[1] });
    try w.writeAll("lineto ");
    try pt(w, .{ b[2], b[3] });
    try w.writeAll("lineto ");
    try pt(w, .{ b[0], b[3] });
    try w.writeAll("lineto closepath\n");
}

/// `W H` pixels of `rgba` in the box of the space at `x` and `y` with y
/// down. The data follows the operators as hexadecimal digits, so no
/// string of the page has more than the 65535 bytes of a string.
pub fn image(w: *Writer, mode: Mode, rgba: []const u8, wd: u32, ht: u32, box: [4]f64) Writer.Error!void {
    try w.writeAll("gsave ");
    try pt(w, .{ box[0], box[1] });
    try w.writeAll("translate ");
    try pt(w, .{ box[2], box[3] });
    try w.writeAll("scale\n");
    // The flush reads the end of the data, which `colorimage` leaves.
    try w.print("{{ currentfile /ASCIIHexDecode filter dup {d} {d} 8 [{d} 0 0 {d} 0 0] 5 -1 roll false 3 colorimage flushfile }} exec\n", .{ wd, ht, wd, ht });
    for (0..@as(usize, wd) * ht) |i| {
        const q = rgba[i * 4 ..][0..4];
        var c: [3]f64 = undefined;
        for (q[0..3], &c) |b, *o| o.* = @as(f64, @floatFromInt(b)) / 255;
        c = tone(mode, c);
        for (c) |v| try w.print("{x:0>2}", .{@as(u8, @intFromFloat(@round(v * 255)))});
        if (i % 16 == 15) try w.writeByte('\n');
    }
    try w.writeAll(">\ngrestore\n");
}

/// The opacity of a color of a command.
const Cover = enum { clear, solid, part };

fn cover(a: f64) Cover {
    return if (a <= clear_to) .clear else if (a >= opaque_from) .solid else .part;
}

/// A gradient that `shfill` can draw.
const Shade = struct {
    radial: bool,
    /// The two ends of a linear gradient in the space of the path, or the
    /// focus and the center of a radial one in its own space.
    p: [2]P,
    radius: f64 = 0,
    /// The periods from `n0` to `n1`: 0 to 1 for the spread `pad`.
    n0: i32 = 0,
    n1: i32 = 1,
};

const Fill = union(enum) { none, solid: [4]f32, shade: Shade, image };

/// The fill of a paint: `image` for a paint with no operators. `box` holds
/// each point that the command can reach.
fn fillOf(pic: *const draw.Picture, paint: draw.Paint, opacity: f64, box: [4]f64, mode: Mode) Fill {
    const g = (if (paint.gradient) |i| (if (i < pic.gradients.items.len) pic.gradients.items[i] else null) else null) orelse
        return switch (cover(opacity * paint.opacity * paint.color[3])) {
            .clear => .none,
            .solid => .{ .solid = paint.color },
            .part => .image,
        };
    if (g.stops.len == 0 or cover(opacity * paint.opacity) == .clear) return .none;
    for (g.stops) |s| if (cover(opacity * paint.opacity * s.color[3]) != .solid) return .image;
    // The threshold of mono is on each pixel.
    if (g.kind == .conic or mode == .mono) return .image;
    const m = g.m;
    const det = m.a * m.d - m.b * m.c;
    if (!(@abs(det) > 1e-12)) return .image;
    var s: Shade = .{ .radial = g.kind == .radial, .p = undefined };
    if (s.radial) {
        if (!(g.radius > 0) or @abs(det) < 1e-6) return .image;
        const f = g.focus orelse g.center;
        // A focus out of the circle makes a cone.
        if (std.math.hypot(f[0] - g.center[0], f[1] - g.center[1]) > g.radius * 0.999) return .image;
        s.p = .{ f, g.center };
        s.radius = g.radius;
    } else {
        const dx = g.to[0] - g.from[0];
        const dy = g.to[1] - g.from[1];
        const l2 = dx * dx + dy * dy;
        if (l2 == 0) return .{ .solid = g.stops[0].color };
        // The slope of the gradient in the space of the path.
        const gx = (m.d * dx - m.b * dy) / det / l2;
        const gy = (m.a * dy - m.c * dx) / det / l2;
        const g2 = gx * gx + gy * gy;
        // Shorter than a part of a pixel: no line for a shading.
        if (!(g2 < 1e8 and g2 > 1e-14)) return .image;
        const q = m.apply(g.from[0], g.from[1]);
        s.p = .{ q, .{ q[0] + gx / g2, q[1] + gy / g2 } };
    }
    if (g.spread == .pad) return .{ .shade = s };
    // The periods in the box. The value at a corner bounds the value in
    // the box: it is linear, or it grows on each ray from the focus.
    var lo: f64 = if (s.radial) 0 else std.math.inf(f64);
    var hi: f64 = -std.math.inf(f64);
    for ([_]P{ .{ box[0], box[1] }, .{ box[2], box[1] }, .{ box[2], box[3] }, .{ box[0], box[3] } }) |c| {
        const t = if (s.radial) radialAt(s, .{
            (m.d * (c[0] - m.e) - m.c * (c[1] - m.f)) / det,
            (m.a * (c[1] - m.f) - m.b * (c[0] - m.e)) / det,
        }) else linearAt(s, c);
        lo = @min(lo, t);
        hi = @max(hi, t);
    }
    if (!(hi - lo < max_periods and @abs(lo) < 1e6 and @abs(hi) < 1e6)) return .image;
    s.n0 = @intFromFloat(@floor(lo));
    s.n1 = @max(s.n0 + 1, @as(i32, @intFromFloat(@ceil(hi))));
    return .{ .shade = s };
}

fn linearAt(s: Shade, q: P) f64 {
    const dx = s.p[1][0] - s.p[0][0];
    const dy = s.p[1][1] - s.p[0][1];
    return ((q[0] - s.p[0][0]) * dx + (q[1] - s.p[0][1]) * dy) / (dx * dx + dy * dy);
}

/// The t of the circle through `q`: |f + (q - f) / t - c| = r.
fn radialAt(s: Shade, q: P) f64 {
    const qx = q[0] - s.p[0][0];
    const qy = q[1] - s.p[0][1];
    const fx = s.p[0][0] - s.p[1][0];
    const fy = s.p[0][1] - s.p[1][1];
    const a = qx * qx + qy * qy;
    if (a == 0) return 0;
    const b = 2 * (fx * qx + fy * qy);
    const c = fx * fx + fy * fy - s.radius * s.radius;
    return 2 * a / (-b + @sqrt(@max(0, b * b - 4 * a * c)));
}

/// The box of the points of a command, with room for its stroke at
/// `unit` pixels of the width for each unit of the path: 1 when the
/// stroke is under the same matrix as the path.
fn boxOf(gpa: std.mem.Allocator, c: *const draw.Picture.Cmd, unit: f64) std.mem.Allocator.Error![4]f64 {
    var f = pathdata.flatten(gpa, c.path.segs.items, 0.1) catch return error.OutOfMemory;
    defer f.deinit(gpa);
    if (f.all.len == 0) return .{ 0, 0, 0, 0 };
    var b: [4]f64 = .{ f.all[0][0], f.all[0][1], f.all[0][0], f.all[0][1] };
    for (f.all) |p| b = .{ @min(b[0], p[0]), @min(b[1], p[1]), @max(b[2], p[0]), @max(b[3], p[1]) };
    // 1 unit for the distance of the flattened points from a curve.
    const r: f64 = 1 + (if (c.op == .stroke) @as(f64, c.stroke.width_px) * @max(1.5, c.stroke.miter_limit) / 2 / unit else 0);
    return .{ b[0] - r, b[1] - r, b[2] + r, b[3] + r };
}

/// The state of a walk of a picture: the opacity, and a scale that no
/// direction of the transforms from the start goes below. With it, the
/// room for a stroke is never too small.
const At = struct {
    opacity: f64 = 1,
    least: f64 = 1,

    fn in(at: At, opacity: f64, m: draw.Mat) At {
        return .{ .opacity = at.opacity * opacity, .least = at.least * leastOf(m) };
    }
};

/// The smallest scale of a matrix in any direction.
fn leastOf(m: draw.Mat) f64 {
    const det = @abs(m.a * m.d - m.b * m.c);
    const sum = m.a * m.a + m.b * m.b + m.c * m.c + m.d * m.d;
    const most = @sqrt((sum + @sqrt(@max(0, sum * sum - 4 * det * det))) / 2);
    return if (most > 0) det / most else 0;
}

/// Whether the operators of PostScript can draw `pic`: no opacity but 0
/// and 1, no text, no image, no conic gradient, and no squircle.
pub fn vector(o: Options, pic: *const draw.Picture) std.mem.Allocator.Error!bool {
    return vectorIn(o, pic, .{}, 0);
}

fn vectorIn(o: Options, pic: *const draw.Picture, start: At, depth: u32) std.mem.Allocator.Error!bool {
    var stack: std.ArrayListUnmanaged(At) = .empty;
    defer stack.deinit(o.gpa);
    var at = start;
    for (pic.ops.items) |op| {
        // Under an opacity of 0 nothing shows.
        const shown = cover(at.opacity) != .clear;
        switch (op) {
            .shape => |i| if (shown) {
                const c = &pic.cmds.items[i];
                if (fillOf(pic, c.paint, at.opacity, try boxOf(o.gpa, c, if (o.page_strokes) at.least else 1), o.mode) == .image) return false;
            },
            .glyph => |g| if (shown and cover(at.opacity * g.paint.opacity * g.paint.color[3]) == .part) return false,
            .rect => |r| if (shown) {
                const s = r.style;
                if (s.smooth) return false;
                if (cover(at.opacity * s.opacity * s.color[3]) == .part) return false;
                if (s.border_width > 0 and cover(at.opacity * s.opacity * s.border_color[3]) == .part) return false;
            },
            .text, .image => if (shown) return false,
            .text_path => {},
            .push => |st| {
                try stack.append(o.gpa, at);
                if (!(st.transform.unit() > 1e-6)) return false;
                at = at.in(st.opacity, st.transform);
            },
            .pop => if (stack.pop()) |x| {
                at = x;
            },
            .picture => |p| if (depth < draw.Picture.max_depth) {
                const other = refOf(o, p.ref) orelse continue;
                if (!(p.m.unit() > 1e-6)) return false;
                if (!try vectorIn(o, other, at.in(1, p.m), depth + 1)) return false;
            },
        }
    }
    return true;
}

fn refOf(o: Options, ref: draw.Picture.Ref) ?*const draw.Picture {
    return switch (ref) {
        .ptr => |p| p,
        .name => |n| o.picture(o.ctx, n),
    };
}

/// Writes the operators of `pic`, for which `vector` is true, in the
/// space of the page with y down. The caller saves the graphics state.
pub fn write(o: Options, w: *Writer, pic: *const draw.Picture) Error!void {
    if (o.page_strokes) try w.writeAll("/ztkBase matrix currentmatrix def\n");
    try writeIn(o, w, pic, .{}, 0);
}

fn writeIn(o: Options, w: *Writer, pic: *const draw.Picture, start: At, depth: u32) Error!void {
    var stack: std.ArrayListUnmanaged(At) = .empty;
    defer stack.deinit(o.gpa);
    var at = start;
    for (pic.ops.items) |op| switch (op) {
        .shape => |i| try shape(o, w, pic, &pic.cmds.items[i], at),
        .glyph => |g| {
            var c = try pic.glyphCmd(o.gpa, g);
            defer c.path.deinit(o.gpa);
            try shape(o, w, pic, &c, at);
        },
        .rect => |r| try rect(o, w, r.r, r.style, at),
        .text, .image, .text_path => {},
        .push => |st| {
            try stack.append(o.gpa, at);
            try w.writeAll("gsave\n");
            if (st.clip) |c| {
                for (c) |v| try num(w, v);
                try w.writeAll("rectclip\n");
            }
            if (!std.meta.eql(st.transform, draw.Mat.identity)) try concat(w, array(st.transform));
            at = at.in(st.opacity, st.transform);
        },
        .pop => if (stack.pop()) |x| {
            at = x;
            try w.writeAll("grestore\n");
        },
        .picture => |p| if (depth < draw.Picture.max_depth) {
            const other = refOf(o, p.ref) orelse continue;
            try w.writeAll("gsave\n");
            try concat(w, array(p.m));
            try writeIn(o, w, other, at.in(1, p.m), depth + 1);
            try w.writeAll("grestore\n");
        },
    };
    for (stack.items) |_| try w.writeAll("grestore\n");
}

fn setColor(o: Options, w: *Writer, c: [4]f32) Writer.Error!void {
    for (o.named) |n| if (std.meta.eql(n.color, c)) {
        try w.writeAll(n.ps);
        return w.writeByte('\n');
    };
    const v = tone(o.mode, .{ c[0], c[1], c[2] });
    if (o.mode != .color) {
        try num(w, v[0]);
        return w.writeAll("setgray\n");
    }
    for (v) |x| try num(w, x);
    try w.writeAll("setrgbcolor\n");
}

fn rect(o: Options, w: *Writer, r: [4]f64, st: draw.RectStyle, at: At) Error!void {
    var p: draw.Path = .{};
    defer p.deinit(o.gpa);
    if (cover(at.opacity * st.opacity * st.color[3]) == .solid) {
        try p.roundRect(o.gpa, r[0], r[1], r[2], r[3], .{ st.radii[0], st.radii[1], st.radii[2], st.radii[3] });
        try path(w, p.segs.items);
        try setColor(o, w, st.color);
        try w.writeAll("fill\n");
    }
    if (!(st.border_width > 0) or cover(at.opacity * st.opacity * st.border_color[3]) != .solid) return;
    // The border is inside the rect: a stroke along the middle of it.
    const b: f64 = st.border_width;
    var radii: [4]f64 = undefined;
    for (st.radii, &radii) |x, *q| q.* = @max(0, x - b / 2);
    p.segs.clearRetainingCapacity();
    try p.roundRect(o.gpa, r[0] + b / 2, r[1] + b / 2, @max(0, r[2] - b), @max(0, r[3] - b), radii);
    try path(w, p.segs.items);
    try setColor(o, w, st.border_color);
    try num(w, b);
    try w.writeAll("setlinewidth 0 setlinecap 0 setlinejoin 10 setmiterlimit [] 0 setdash stroke\n");
}

fn shape(o: Options, w: *Writer, pic: *const draw.Picture, c: *const draw.Picture.Cmd, at: At) Error!void {
    if (cover(at.opacity) == .clear or c.path.segs.items.len == 0) return;
    if (c.op == .stroke and !(c.stroke.width_px > 0)) return;
    const f = fillOf(pic, c.paint, at.opacity, try boxOf(o.gpa, c, if (o.page_strokes) at.least else 1), o.mode);
    if (f == .none) return;
    if (f == .image) return error.NeedsImage;
    const base = o.page_strokes and c.op == .stroke;
    // A clip, or a stroke under another matrix, ends with the shape.
    const saved = c.clip != 0 or base or f == .shade;
    if (saved) try w.writeAll("gsave\n");
    var k = c.clip;
    while (k != 0) {
        const cl = pic.clips.items[k - 1];
        try path(w, cl.path.segs.items);
        try w.writeAll(if (cl.rule == .evenodd) "eoclip\n" else "clip\n");
        k = cl.parent;
    }
    try path(w, c.path.segs.items);
    if (f == .solid) try setColor(o, w, f.solid);
    if (c.op == .stroke) {
        // The matrix of the shape waits on the stack for the shading.
        if (base) try w.writeAll(if (f == .shade) "matrix currentmatrix ztkBase setmatrix\n" else "ztkBase setmatrix\n");
        try strokeState(w, c.stroke);
    }
    switch (f) {
        .solid => try w.writeAll(if (c.op == .stroke) "stroke\n" else if (c.rule == .evenodd) "eofill\n" else "fill\n"),
        .shade => |s| {
            try w.writeAll(if (c.op == .stroke) "strokepath clip newpath\n" else if (c.rule == .evenodd) "eoclip newpath\n" else "clip newpath\n");
            if (c.op == .stroke and base) try w.writeAll("setmatrix\n");
            try shading(o, w, pic.gradients.items[c.paint.gradient.?], s);
        },
        .none, .image => unreachable,
    }
    if (saved) try w.writeAll("grestore\n");
}

fn strokeState(w: *Writer, st: draw.Stroke) Writer.Error!void {
    try num(w, st.width_px);
    const bevel = st.join == .bevel or (st.join == .miter and st.miter_limit < 1);
    try w.print("setlinewidth {d} setlinecap {d} setlinejoin ", .{
        @as(u8, switch (st.cap) {
            .butt => 0,
            .round => 1,
            .square => 2,
        }),
        @as(u8, if (bevel) 2 else if (st.join == .round) 1 else 0),
    });
    try num(w, @max(1, st.miter_limit));
    try w.writeAll("setmiterlimit [");
    const unit: f64 = if (st.dash_width_px > 0) st.dash_width_px else st.width_px;
    // An array of zeros is an error of `setdash`.
    var sum: f64 = 0;
    for (st.dasharray) |d| sum += @max(0, d * unit);
    if (sum > 1e-3) for (st.dasharray, 0..) |d, i| {
        if (i > 0) try w.writeByte(' ');
        try numAt(w, @max(0, d * unit), 4);
    };
    try w.writeAll("] 0 setdash\n");
}

/// A place along the gradient and its color.
const Knot = struct { t: f64, c: [4]f32 };

fn shading(o: Options, w: *Writer, g: draw.Gradient, s: Shade) Error!void {
    // The stops of each period, back to front in an odd one of `reflect`.
    var ks: std.ArrayListUnmanaged(Knot) = .empty;
    defer ks.deinit(o.gpa);
    const last = g.stops.len - 1;
    var n = s.n0;
    while (n < s.n1) : (n += 1) {
        const back = g.spread == .reflect and @mod(n, 2) == 1;
        const from: f64 = @floatFromInt(n);
        try ks.append(o.gpa, .{ .t = from, .c = g.stops[if (back) last else 0].color });
        for (0..g.stops.len) |i| {
            const st = g.stops[if (back) last - i else i];
            const off = std.math.clamp(st.offset, 0, 1);
            try ks.append(o.gpa, .{ .t = from + if (back) 1 - off else off, .c = st.color });
        }
        try ks.append(o.gpa, .{ .t = from + 1, .c = g.stops[if (back) 0 else last].color });
    }
    // The parts with a length: two stops at one place are a sharp edge.
    var parts: std.ArrayListUnmanaged([2]Knot) = .empty;
    defer parts.deinit(o.gpa);
    for (ks.items[0 .. ks.items.len - 1], ks.items[1..]) |a, b| {
        if (b.t - a.t > 1e-6) try parts.append(o.gpa, .{ a, b });
    }
    const n0: f64 = @floatFromInt(s.n0);
    const n1: f64 = @floatFromInt(s.n1);
    if (s.radial) try concat(w, array(g.m));
    try w.print("<< /ShadingType {d} /ColorSpace /Device{s}\n/Coords [", .{ @as(u8, if (s.radial) 3 else 2), if (o.mode == .color) "RGB" else "Gray" });
    for ([_]f64{ n0, n1 }, 0..) |t, i| {
        if (i > 0) try w.writeByte(' ');
        for (s.p[0], s.p[1], 0..) |a, b, j| {
            if (j > 0) try w.writeByte(' ');
            try numAt(w, a + (b - a) * t, 6);
        }
        if (s.radial) {
            try w.writeByte(' ');
            try numAt(w, s.radius * t, 6);
        }
    }
    try w.print("] /Domain [{d} {d}] /Extend [true true]\n/Function ", .{ s.n0, s.n1 });
    const one = parts.items.len == 1 and s.n0 == 0 and s.n1 == 1;
    if (!one) try w.print("<< /FunctionType 3 /Domain [{d} {d}] /Functions [\n", .{ s.n0, s.n1 });
    for (parts.items) |p| {
        try w.writeAll("<< /FunctionType 2 /Domain [0 1] /N 1 /C0 [");
        try components(o, w, p[0].c);
        try w.writeAll("] /C1 [");
        try components(o, w, p[1].c);
        try w.writeAll("] >>\n");
    }
    if (!one) {
        try w.writeAll("] /Bounds [");
        for (parts.items[1..], 0..) |p, i| {
            if (i > 0) try w.writeByte(' ');
            try numAt(w, p[0].t, 6);
        }
        try w.writeAll("] /Encode [");
        for (parts.items, 0..) |_, i| try w.writeAll(if (i > 0) " 0 1" else "0 1");
        try w.writeAll("] >>\n");
    }
    try w.writeAll(">> shfill\n");
}

fn components(o: Options, w: *Writer, c: [4]f32) Writer.Error!void {
    const v = tone(o.mode, .{ c[0], c[1], c[2] });
    const n: usize = if (o.mode == .color) 3 else 1;
    for (v[0..n], 0..) |x, i| {
        if (i > 0) try w.writeByte(' ');
        try numAt(w, x, 4);
    }
}

const testing = std.testing;

fn noPicture(_: *anyopaque, _: []const u8) ?*draw.Picture {
    return null;
}

fn testText(pic: *const draw.Picture, o_in: Options) ![]u8 {
    var o = o_in;
    o.gpa = testing.allocator;
    try testing.expect(try vector(o, pic));
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try write(o, &out.writer, pic);
    return out.toOwnedSlice();
}

var no_ctx: u8 = 0;
const test_opts: Options = .{ .gpa = testing.allocator, .ctx = &no_ctx, .picture = noPicture };

test "postscript writer: a path with a hole, a curve, and an arc" {
    const gpa = testing.allocator;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 20, 10);
    try p.rect(gpa, 5, 2, 4, 4);
    try pic.fillRule(gpa, &p, .{ .color = .{ 1, 0, 0, 1 } }, .evenodd);
    p.segs.clearRetainingCapacity();
    try p.moveTo(gpa, 0, 0);
    try p.quadTo(gpa, 3, 3, 6, 0);
    try pic.fillRule(gpa, &p, .{ .color = .{ 0, 0.5, 0, 1 } }, .nonzero);
    const s = try testText(&pic, test_opts);
    defer gpa.free(s);
    try testing.expectEqualStrings(
        \\newpath
        \\0 0 moveto
        \\20 0 lineto
        \\20 10 lineto
        \\0 10 lineto
        \\closepath
        \\5 2 moveto
        \\9 2 lineto
        \\9 6 lineto
        \\5 6 lineto
        \\closepath
        \\1 0 0 setrgbcolor
        \\eofill
        \\newpath
        \\0 0 moveto
        \\2 2 4 2 6 0 curveto
        \\0 0.5 0 setrgbcolor
        \\fill
        \\
    , s);
}

test "postscript writer: a linear gradient goes to the space of the path, and reflect repeats its stops" {
    const gpa = testing.allocator;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 10, 10, 40, 20);
    const stops = [_]draw.Stop{ .{ .offset = 0, .color = .{ 1, 0, 0, 1 } }, .{ .offset = 1, .color = .{ 0, 0, 1, 1 } } };
    const m: draw.Mat = .{ .a = 40, .d = 20, .e = 10, .f = 10 };
    const g = try pic.addGradient(gpa, .{ .stops = &stops, .m = m });
    try pic.fillRule(gpa, &p, .{ .gradient = g }, .nonzero);
    const s = try testText(&pic, test_opts);
    defer gpa.free(s);
    try testing.expect(std.mem.endsWith(u8, s,
        \\clip newpath
        \\<< /ShadingType 2 /ColorSpace /DeviceRGB
        \\/Coords [10 10 50 10] /Domain [0 1] /Extend [true true]
        \\/Function << /FunctionType 2 /Domain [0 1] /N 1 /C0 [1 0 0] /C1 [0 0 1] >>
        \\>> shfill
        \\grestore
        \\
    ));
    pic.gradients.items[g].spread = .reflect;
    pic.gradients.items[g].to = .{ 0.5, 0 };
    const r = try testText(&pic, test_opts);
    defer gpa.free(r);
    // The box of the path has 1 unit of room on each side.
    try testing.expect(std.mem.indexOf(u8, r, "/Coords [-10 10 70 10] /Domain [-1 3]") != null);
    try testing.expect(std.mem.indexOf(u8, r, "/Bounds [0 1 2] /Encode [0 1 0 1 0 1 0 1]") != null);
    // A conic gradient and an opacity have no operators.
    pic.gradients.items[g].kind = .conic;
    try testing.expect(!try vector(test_opts, &pic));
    pic.cmds.items[0].paint = .{ .opacity = 0.5 };
    try testing.expect(!try vector(test_opts, &pic));
    pic.cmds.items[0].paint = .{ .opacity = 0 };
    try testing.expect(try vector(test_opts, &pic));
}

test "postscript writer: a push is gsave, the clip, and the matrix, and its strokes keep their width" {
    const gpa = testing.allocator;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 5, 0);
    try pic.push(gpa, .{ .transform = .{ .a = 2, .d = 2, .e = 7, .f = 8 }, .clip = .{ 1, 2, 30, 40 } });
    try pic.stroke(gpa, &p, .{ .width_px = 3, .miter_limit = 4 }, .{ .color = .{ 0, 0, 0, 1 } });
    try pic.pop(gpa);
    var o = test_opts;
    o.page_strokes = true;
    o.mode = .gray;
    const s = try testText(&pic, o);
    defer gpa.free(s);
    try testing.expectEqualStrings(
        \\/ztkBase matrix currentmatrix def
        \\gsave
        \\1 2 30 40 rectclip
        \\[2 0 0 2 7 8] concat
        \\gsave
        \\newpath
        \\0 0 moveto
        \\5 0 lineto
        \\0 setgray
        \\ztkBase setmatrix
        \\3 setlinewidth 0 setlinecap 0 setlinejoin 4 setmiterlimit [] 0 setdash
        \\stroke
        \\grestore
        \\grestore
        \\
    , s);
    pic.ops.items[0].push.opacity = 0.5;
    try testing.expect(!try vector(o, &pic));
}
