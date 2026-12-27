//! Writes a picture of the drawing API (`draw.Picture`) as an SVG
//! document of vectors.
//!
//! The writer walks the commands of the picture in order:
//!
//! - A fill is a `<path>` with the even-odd rule, the rule of the
//!   triangles of a fill (`draw.zig`). A stroke is a `<path>` with the
//!   width, the caps, the joins, the miter limit, and the dashes. The
//!   width of a stroke is in pixels at each zoom, so the path has
//!   `vector-effect="non-scaling-stroke"`, and the dashes, which count in
//!   widths, become lengths.
//! - A rect is a `<rect>`, or a `<path>` when its four radii differ. Its
//!   border is a stroke inside the rect: a rect inset by half its width.
//! - A text is a `<text>` with the family, the size, the weight, and the
//!   slant that the caller gives for its font.
//! - A text along a path is a `<textPath>` that refers to a `<path>` in
//!   `<defs>`.
//! - An image is an `<image>` with the PNG of the photo as a data URI.
//! - A paint with a linear or radial gradient refers to a
//!   `linearGradient` or a `radialGradient` before its path, in the units
//!   of the picture with the matrix of the gradient. A conic gradient has
//!   no SVG form and is the color of the paint. A fill keeps its rule.
//! - A push is a `<g>` with its transform, its opacity, and its clip (a
//!   `<clipPath>` in `<defs>`), and its pop ends the `<g>`. A clip path of
//!   the picture (`addClip`) is a `<clipPath>` too, inside the one around
//!   it.
//! - A picture inside the picture is a `<g>` with its transform, written
//!   in place, to a depth of 8, as the renderers draw it.
//!
//! The caller gives the look-ups that need the app (`Resolve`): the
//! pictures by name, the PNG of a photo, and the face of a font. Numbers
//! have at most 3 decimals.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const Writer = std.Io.Writer;

/// The face of a font of Tk.
pub const Font = struct {
    family: []const u8 = "sans-serif",
    /// In units of the picture.
    size: f64 = 13,
    weight: u16 = 400,
    italic: bool = false,
};

/// The look-ups of the caller.
pub const Resolve = struct {
    ctx: *anyopaque,
    /// The picture of a name, or null.
    picture: *const fn (ctx: *anyopaque, name: []const u8) ?*draw.Picture,
    /// The PNG of a photo, from `gpa`, or null for no photo.
    png: *const fn (ctx: *anyopaque, gpa: std.mem.Allocator, name: []const u8) ?[]u8,
    font: *const fn (ctx: *anyopaque, desc: []const u8) Font,
};

pub const Error = Writer.Error || std.mem.Allocator.Error;

/// The most levels of pictures inside pictures, as the renderers.
const max_depth = 8;

/// Writes the SVG document of `pic`, `width` by `height` units, with the
/// point 0 0 of the picture at the top-left corner.
pub fn write(gpa: std.mem.Allocator, w: *Writer, pic: *const draw.Picture, width: f64, height: f64, res: Resolve) Error!void {
    try w.writeAll("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"");
    try num(w, width);
    try w.writeAll("\" height=\"");
    try num(w, height);
    try w.writeAll("\" viewBox=\"0 0 ");
    try num(w, width);
    try w.writeByte(' ');
    try num(w, height);
    try w.writeAll("\">\n");
    var s: State = .{ .gpa = gpa, .w = w, .res = res };
    try s.picture(pic, 0);
    try w.writeAll("</svg>\n");
}

const State = struct {
    gpa: std.mem.Allocator,
    w: *Writer,
    res: Resolve,
    /// The count of clip paths, for their ids.
    clips: u32 = 0,
    /// The count of gradients, for their ids.
    grads: u32 = 0,
    /// The count of paths of texts, for their ids.
    lines: u32 = 0,

    fn picture(s: *State, pic: *const draw.Picture, depth: u32) Error!void {
        // The count of `<g>` of each open push: 2 with a clip.
        var open: std.ArrayListUnmanaged(u8) = .empty;
        defer open.deinit(s.gpa);
        for (pic.ops.items) |op| switch (op) {
            .shape => |i| try s.shape(pic, &pic.cmds.items[i]),
            .glyph => |g| {
                var c = try pic.glyphCmd(s.gpa, g);
                defer c.path.deinit(s.gpa);
                try s.shape(pic, &c);
            },
            .rect => |r| try s.rect(r.r, r.style),
            .text => |t| try s.text(t.x, t.y, t.str, t.style),
            .text_path => |t| try s.textPath(t),
            .image => |im| try s.image(im.name, im.r, im.style),
            .push => |st| {
                const cut = try s.clipPath(pic, st.clip_path);
                if (cut) |id| try s.w.print("<g clip-path=\"url(#c{d})\">\n", .{id});
                const n = try s.group(st.transform, st.opacity, st.clip);
                try open.append(s.gpa, if (cut != null) n + 1 else n);
            },
            .pop => if (open.pop()) |n| try s.close(n),
            .picture => |p| {
                if (depth + 1 >= max_depth) continue;
                const other: *const draw.Picture = switch (p.ref) {
                    .ptr => |ptr| ptr,
                    .name => |n| s.res.picture(s.res.ctx, n) orelse continue,
                };
                if (other == pic) continue;
                const n = try s.group(p.m, 1, null);
                try s.picture(other, depth + 1);
                try s.close(n);
            },
        };
        while (open.pop()) |n| try s.close(n);
    }

    fn close(s: *State, n: u8) Error!void {
        for (0..n) |_| try s.w.writeAll("</g>\n");
    }

    /// Writes the clip `k` of a picture (`Cmd.clip`) with the clips around
    /// it, and gives its id. Null for no clip.
    fn clipPath(s: *State, pic: *const draw.Picture, k: u32) Error!?u32 {
        if (k == 0 or k > pic.clips.items.len) return null;
        const c = pic.clips.items[k - 1];
        const around = try s.clipPath(pic, c.parent);
        const w = s.w;
        s.clips += 1;
        const id = s.clips;
        try w.print("<defs><clipPath id=\"c{d}\"", .{id});
        if (around) |a| try w.print(" clip-path=\"url(#c{d})\"", .{a});
        try w.writeAll("><path d=\"");
        try pathData(w, c.path.segs.items);
        try w.writeByte('"');
        if (c.rule == .evenodd) try w.writeAll(" clip-rule=\"evenodd\"");
        try w.writeAll("/></clipPath></defs>\n");
        return id;
    }

    /// Opens the groups of a state, and gives their count.
    fn group(s: *State, m: draw.Mat, opacity: f32, clip: ?[4]f64) Error!u8 {
        const w = s.w;
        if (clip) |c| {
            s.clips += 1;
            try w.print("<defs><clipPath id=\"c{d}\"><rect x=\"", .{s.clips});
            try num(w, c[0]);
            try w.writeAll("\" y=\"");
            try num(w, c[1]);
            try w.writeAll("\" width=\"");
            try num(w, c[2]);
            try w.writeAll("\" height=\"");
            try num(w, c[3]);
            try w.writeAll("\"/></clipPath></defs>\n");
        }
        try w.writeAll("<g");
        // The clip is in the units at the push, before the transform: an
        // outer group clips, and an inner one turns.
        if (clip != null) try w.print(" clip-path=\"url(#c{d})\"><g", .{s.clips});
        if (!isIdentity(m)) {
            try w.writeAll(" transform=\"matrix(");
            for ([_]f64{ m.a, m.b, m.c, m.d, m.e, m.f }, 0..) |v, i| {
                if (i > 0) try w.writeByte(' ');
                try num(w, v);
            }
            try w.writeAll(")\"");
        }
        if (opacity < 1) {
            try w.writeAll(" opacity=\"");
            try num(w, opacity);
            try w.writeByte('"');
        }
        try w.writeAll(">\n");
        return if (clip != null) 2 else 1;
    }

    /// Writes the gradient of a paint as a `linearGradient` or a
    /// `radialGradient` in the space of the units, and gives its id. A
    /// conic gradient has no SVG form: null, and the color of the paint.
    fn gradient(s: *State, g: draw.Gradient) Error!?u32 {
        if (g.kind == .conic or g.stops.len == 0) return null;
        const w = s.w;
        const id = s.grads;
        s.grads += 1;
        const tag = if (g.kind == .linear) "linearGradient" else "radialGradient";
        try w.print("<{s} id=\"g{d}\" gradientUnits=\"userSpaceOnUse\"", .{ tag, id });
        const ends: []const [2]f64 = if (g.kind == .linear) &.{ g.from, g.to } else &.{ g.center, g.focus orelse g.center };
        const names: []const [2][]const u8 = if (g.kind == .linear) &.{ .{ "x1", "y1" }, .{ "x2", "y2" } } else &.{ .{ "cx", "cy" }, .{ "fx", "fy" } };
        for (ends, names) |q, n| {
            try w.print(" {s}=\"", .{n[0]});
            try num(w, q[0]);
            try w.print("\" {s}=\"", .{n[1]});
            try num(w, q[1]);
            try w.writeByte('"');
        }
        if (g.kind == .radial) {
            try w.writeAll(" r=\"");
            try num(w, g.radius);
            try w.writeByte('"');
        }
        if (g.spread != .pad) try w.print(" spreadMethod=\"{s}\"", .{@tagName(g.spread)});
        if (!isIdentity(g.m)) {
            try w.writeAll(" gradientTransform=\"matrix(");
            for ([_]f64{ g.m.a, g.m.b, g.m.c, g.m.d, g.m.e, g.m.f }, 0..) |v, i| {
                if (i > 0) try w.writeByte(' ');
                try num(w, v);
            }
            try w.writeAll(")\"");
        }
        try w.writeAll(">");
        for (g.stops) |st| {
            try w.writeAll("<stop offset=\"");
            try num(w, std.math.clamp(st.offset, 0, 1));
            try w.writeByte('"');
            try paint(w, "stop-color", st.color, 1);
            try w.writeAll("/>");
        }
        try w.print("</{s}>\n", .{tag});
        return id;
    }

    fn shape(s: *State, pic: *const draw.Picture, c: *const draw.Picture.Cmd) Error!void {
        const grad: ?u32 = if (c.paint.gradient) |gi| (if (gi < pic.gradients.items.len) try s.gradient(pic.gradients.items[gi]) else null) else null;
        const cut = try s.clipPath(pic, c.clip);
        const w = s.w;
        try w.writeAll("<path d=\"");
        try pathData(w, c.path.segs.items);
        try w.writeByte('"');
        if (cut) |id| try w.print(" clip-path=\"url(#c{d})\"", .{id});
        switch (c.op) {
            .fill => {
                if (grad) |id| try urlPaint(w, "fill", id, c.paint.opacity) else try paint(w, "fill", c.paint.color, c.paint.opacity);
                if (c.rule == .evenodd) try w.writeAll(" fill-rule=\"evenodd\"");
            },
            .stroke => {
                const st = c.stroke;
                try w.writeAll(" fill=\"none\"");
                if (grad) |id| try urlPaint(w, "stroke", id, c.paint.opacity) else try paint(w, "stroke", c.paint.color, c.paint.opacity);
                try w.writeAll(" stroke-width=\"");
                try num(w, st.width_px);
                try w.writeAll("\" vector-effect=\"non-scaling-stroke\"");
                if (st.cap != .butt) try w.print(" stroke-linecap=\"{s}\"", .{@tagName(st.cap)});
                if (st.join != .miter) try w.print(" stroke-linejoin=\"{s}\"", .{@tagName(st.join)});
                try w.writeAll(" stroke-miterlimit=\"");
                try num(w, st.miter_limit);
                try w.writeByte('"');
                if (st.dasharray.len > 0) {
                    const unit: f64 = if (st.dash_width_px > 0) st.dash_width_px else st.width_px;
                    try w.writeAll(" stroke-dasharray=\"");
                    for (st.dasharray, 0..) |d, i| {
                        if (i > 0) try w.writeByte(' ');
                        try num(w, d * unit);
                    }
                    try w.writeByte('"');
                }
            },
        }
        try w.writeAll("/>\n");
    }

    fn rect(s: *State, r: [4]f64, st: draw.RectStyle) Error!void {
        try s.box(r, st.radii, "fill", st.color, st.opacity, 0);
        if (st.border_width > 0) {
            const h: f64 = st.border_width / 2;
            var radii = st.radii;
            for (&radii) |*x| x.* = @max(0, x.* - st.border_width / 2);
            try s.box(.{ r[0] + h, r[1] + h, r[2] - 2 * h, r[3] - 2 * h }, radii, "stroke", st.border_color, st.opacity, st.border_width);
        }
    }

    /// One box, filled or stroked with `width`.
    fn box(s: *State, r: [4]f64, radii: [4]f32, kind: []const u8, color: [4]f32, opacity: f32, width: f64) Error!void {
        const w = s.w;
        const same = radii[0] == radii[1] and radii[1] == radii[2] and radii[2] == radii[3];
        if (same) {
            try w.writeAll("<rect x=\"");
            try num(w, r[0]);
            try w.writeAll("\" y=\"");
            try num(w, r[1]);
            try w.writeAll("\" width=\"");
            try num(w, @max(0, r[2]));
            try w.writeAll("\" height=\"");
            try num(w, @max(0, r[3]));
            try w.writeByte('"');
            if (radii[0] > 0) {
                try w.writeAll(" rx=\"");
                try num(w, radii[0]);
                try w.writeByte('"');
            }
        } else {
            var p: draw.Path = .{};
            defer p.deinit(s.gpa);
            try p.roundRect(s.gpa, r[0], r[1], r[2], r[3], .{ radii[0], radii[1], radii[2], radii[3] });
            try w.writeAll("<path d=\"");
            try pathData(w, p.segs.items);
            try w.writeByte('"');
        }
        if (width > 0) {
            try w.writeAll(" fill=\"none\"");
            try paint(w, kind, color, opacity);
            try w.writeAll(" stroke-width=\"");
            try num(w, width);
            try w.writeByte('"');
        } else try paint(w, kind, color, opacity);
        try w.writeAll("/>\n");
    }

    fn text(s: *State, x: f64, y: f64, str: []const u8, st: draw.TextStyle) Error!void {
        const w = s.w;
        try w.writeAll("<text x=\"");
        try num(w, x);
        try w.writeAll("\" y=\"");
        try num(w, y);
        try w.writeByte('"');
        try s.face(st);
        try escape(w, str);
        try w.writeAll("</text>\n");
    }

    /// The path goes in `<defs>`, so it does not draw. `dy` moves the text
    /// off the path on the normal.
    fn textPath(s: *State, t: draw.Picture.TextPath) Error!void {
        const w = s.w;
        s.lines += 1;
        try w.print("<defs><path id=\"t{d}\" d=\"", .{s.lines});
        try pathData(w, t.segs);
        try w.writeAll("\"/></defs>\n<text");
        if (t.dy != 0) {
            try w.writeAll(" dy=\"");
            try num(w, t.dy);
            try w.writeByte('"');
        }
        // `start` of SVG is the right edge of a line from right to left.
        const anchor: @TypeOf(t.anchor) = if (!t.rtl) t.anchor else switch (t.anchor) {
            .start => .end,
            .middle => .middle,
            .end => .start,
        };
        if (t.rtl) try w.writeAll(" direction=\"rtl\"");
        if (anchor != .start) try w.print(" text-anchor=\"{s}\"", .{@tagName(anchor)});
        try s.face(t.style);
        try w.print("<textPath href=\"#t{d}\" startOffset=\"", .{s.lines});
        try num(w, t.offset);
        try w.writeAll("\">");
        try escape(w, t.str);
        try w.writeAll("</textPath></text>\n");
    }

    /// The font and the color of a text, and the end of its tag.
    fn face(s: *State, st: draw.TextStyle) Error!void {
        const w = s.w;
        const f = s.res.font(s.res.ctx, st.font);
        try w.writeAll(" font-family=\"");
        try escape(w, f.family);
        try w.writeAll("\" font-size=\"");
        try num(w, f.size);
        try w.writeByte('"');
        if (f.weight != 400) try w.print(" font-weight=\"{d}\"", .{f.weight});
        if (f.italic) try w.writeAll(" font-style=\"italic\"");
        try paint(w, "fill", st.color, st.opacity);
        try w.writeAll(" xml:space=\"preserve\">");
    }

    fn image(s: *State, name: []const u8, r: [4]f64, st: draw.ImageStyle) Error!void {
        const w = s.w;
        const bytes = s.res.png(s.res.ctx, s.gpa, name) orelse return;
        defer s.gpa.free(bytes);
        try w.writeAll("<image x=\"");
        try num(w, r[0]);
        try w.writeAll("\" y=\"");
        try num(w, r[1]);
        try w.writeAll("\" width=\"");
        try num(w, r[2]);
        try w.writeAll("\" height=\"");
        try num(w, r[3]);
        try w.writeAll("\" preserveAspectRatio=\"none\"");
        if (st.nearest) try w.writeAll(" image-rendering=\"pixelated\"");
        if (st.opacity < 1) {
            try w.writeAll(" opacity=\"");
            try num(w, st.opacity);
            try w.writeByte('"');
        }
        try w.writeAll(" href=\"data:image/png;base64,");
        const enc = std.base64.standard.Encoder;
        const out = try s.gpa.alloc(u8, enc.calcSize(bytes.len));
        defer s.gpa.free(out);
        try w.writeAll(enc.encode(out, bytes));
        try w.writeAll("\"/>\n");
    }
};

fn isIdentity(m: draw.Mat) bool {
    return m.a == 1 and m.b == 0 and m.c == 0 and m.d == 1 and m.e == 0 and m.f == 0;
}

/// ` NAME="url(#gID)"`, and ` NAME-opacity` below 1.
fn urlPaint(w: *Writer, name: []const u8, id: u32, opacity: f32) Writer.Error!void {
    try w.print(" {s}=\"url(#g{d})\"", .{ name, id });
    if (opacity < 1) {
        try w.print(" {s}-opacity=\"", .{name});
        try num(w, opacity);
        try w.writeByte('"');
    }
}

/// ` NAME="#rrggbb"`, and ` NAME-opacity` when the color is not opaque.
fn paint(w: *Writer, name: []const u8, c: [4]f32, opacity: f32) Writer.Error!void {
    const b = struct {
        fn byte(v: f32) u8 {
            return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
        }
    }.byte;
    try w.print(" {s}=\"#{x:0>2}{x:0>2}{x:0>2}\"", .{ name, b(c[0]), b(c[1]), b(c[2]) });
    const a = c[3] * opacity;
    if (a < 1) {
        try w.print(" {s}-opacity=\"", .{name});
        try num(w, a);
        try w.writeByte('"');
    }
}

/// The absolute commands of SVG for the segments.
pub fn pathData(w: *Writer, segs: []const pathdata.Seg) Writer.Error!void {
    for (segs, 0..) |sg, i| {
        if (i > 0) try w.writeByte(' ');
        switch (sg) {
            .move => |p| try pts(w, "M", &.{p}),
            .line => |p| try pts(w, "L", &.{p}),
            .cubic => |c| try pts(w, "C", &c),
            .quad => |q| try pts(w, "Q", &q),
            .arc => |a| {
                try w.writeAll("A");
                try num(w, a.rx);
                try w.writeByte(' ');
                try num(w, a.ry);
                try w.writeByte(' ');
                try num(w, a.rot);
                try w.print(" {d} {d} ", .{ @intFromBool(a.large), @intFromBool(a.sweep) });
                try num(w, a.to[0]);
                try w.writeByte(' ');
                try num(w, a.to[1]);
            },
            .close => try w.writeAll("Z"),
        }
    }
}

fn pts(w: *Writer, cmd: []const u8, ps: []const pathdata.P) Writer.Error!void {
    try w.writeAll(cmd);
    for (ps, 0..) |p, i| {
        if (i > 0) try w.writeByte(' ');
        try num(w, p[0]);
        try w.writeByte(' ');
        try num(w, p[1]);
    }
}

/// A number with at most 3 decimals and no trailing zeros.
pub fn num(w: *Writer, v: f64) Writer.Error!void {
    if (!std.math.isFinite(v)) return w.writeAll("0");
    // A number this large has no decimals, and a product could be infinite.
    const r = if (@abs(v) < 1e15) @round(v * 1000) / 1000 else v;
    // The largest f64 has 309 digits.
    var buf: [320]u8 = undefined;
    const t = std.fmt.bufPrint(&buf, "{d:.3}", .{if (r == 0) 0 else r}) catch return w.writeAll("0");
    var e = t.len;
    if (std.mem.indexOfScalar(u8, t, '.') != null) {
        while (e > 0 and t[e - 1] == '0') e -= 1;
        if (e > 0 and t[e - 1] == '.') e -= 1;
    }
    try w.writeAll(t[0..e]);
}

/// The text with `&`, `<`, `>`, and `"` as entities.
fn escape(w: *Writer, t: []const u8) Writer.Error!void {
    for (t) |c| switch (c) {
        '&' => try w.writeAll("&amp;"),
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '"' => try w.writeAll("&quot;"),
        else => try w.writeByte(c),
    };
}

test "svg: numbers have at most 3 decimals and no trailing zeros" {
    var buf: [64]u8 = undefined;
    var w: Writer = .fixed(&buf);
    for ([_]f64{ 1, 1.5, 0.12345, -2.0004, 100.25 }) |v| {
        try num(&w, v);
        try w.writeByte(',');
    }
    try std.testing.expectEqualStrings("1,1.5,0.123,-2,100.25,", w.buffered());
}

test "svg: a fill, a stroke, and a box of a picture" {
    const gpa = std.testing.allocator;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 10, 0);
    try p.lineTo(gpa, 10, 10);
    try p.close(gpa);
    try pic.fill(gpa, &p, .{ .color = .{ 1, 0, 0, 1 } });
    try pic.stroke(gpa, &p, .{ .width_px = 2, .cap = .round, .miter_limit = 4 }, .{ .color = .{ 0, 0, 1, 0.5 } });
    try pic.rect(gpa, .{ 1, 2, 3, 4 }, .{ .color = .{ 0, 1, 0, 1 }, .radii = .{ 1, 1, 1, 1 } });
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    const none = struct {
        fn picture(_: *anyopaque, _: []const u8) ?*draw.Picture {
            return null;
        }
        fn png(_: *anyopaque, _: std.mem.Allocator, _: []const u8) ?[]u8 {
            return null;
        }
        fn font(_: *anyopaque, _: []const u8) Font {
            return .{};
        }
    };
    var ctx: u8 = 0;
    try write(gpa, &out.writer, &pic, 20, 10, .{ .ctx = &ctx, .picture = none.picture, .png = none.png, .font = none.font });
    try std.testing.expectEqualStrings(
        \\<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10" viewBox="0 0 20 10">
        \\<path d="M0 0 L10 0 L10 10 Z" fill="#ff0000" fill-rule="evenodd"/>
        \\<path d="M0 0 L10 0 L10 10 Z" fill="none" stroke="#0000ff" stroke-opacity="0.5" stroke-width="2" vector-effect="non-scaling-stroke" stroke-linecap="round" stroke-miterlimit="4"/>
        \\<rect x="1" y="2" width="3" height="4" rx="1" fill="#00ff00"/>
        \\</svg>
        \\
    , out.written());
}

test "svg: a shape in a clip has the clip and the one around it" {
    const gpa = std.testing.allocator;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 9, 0);
    try p.lineTo(gpa, 9, 9);
    try p.close(gpa);
    const outer = try pic.addClip(gpa, 0, &p, .nonzero);
    const inner = try pic.addClip(gpa, outer, &p, .evenodd);
    try pic.fillIn(gpa, &p, .{ .color = .{ 1, 0, 0, 1 } }, .nonzero, inner);
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    var s: State = .{ .gpa = gpa, .w = &out.writer, .res = undefined };
    try s.picture(&pic, 0);
    try std.testing.expectEqualStrings(
        \\<defs><clipPath id="c1"><path d="M0 0 L9 0 L9 9 Z"/></clipPath></defs>
        \\<defs><clipPath id="c2" clip-path="url(#c1)"><path d="M0 0 L9 0 L9 9 Z" clip-rule="evenodd"/></clipPath></defs>
        \\<path d="M0 0 L9 0 L9 9 Z" clip-path="url(#c2)" fill="#ff0000"/>
        \\
    , out.written());
}
