//! The drawing API: paths and their triangles (docs/dev/drawing-api.md).
//!
//! A `Path` is a list of the segments of `pathdata.zig`: moves, lines,
//! quadratic and cubic curves, elliptical arcs, and closes. `fill` and
//! `stroke` turn a path into a `Mesh`: vertices and the indices of their
//! triangles. A fill and a stroke share one vertex form, so one pipeline
//! of a renderer draws both. A vertex of a fill has an offset of 0.
//!
//! The fill:
//!
//! 1. `pathdata.flatten` turns each subpath into points, with the
//!    tolerance in the units of the path.
//! 2. Each ring of 3 or more points gets its depth: the count of the
//!    other rings that hold its first point. Its parent is the smallest
//!    of those rings by area.
//! 3. A ring of even depth is an outer ring. A ring of odd depth is a
//!    hole of its parent. This is the even-odd rule for rings that do
//!    not cross each other.
//! 4. `earcut.zig` makes the triangles of each outer ring with its holes.
//!    Its last stages repair a ring that crosses itself, so the fill
//!    covers no point twice, but it is not the even-odd or the nonzero
//!    fill of such a ring. A split of the rings at their crossings is a
//!    later step.
//!
//! The stroke flattens each subpath the same way, and `stroke.zig` makes
//! the triangles of each one: a closed subpath gets a join at its seam,
//! and an open one gets a cap at each end.
//!
//! A `Picture` is a retained list of commands: fills and strokes of
//! paths, rects, texts, images, other pictures, and `push` and `pop` of a
//! transform, a clip, and an opacity. It keeps the mesh of each fill and
//! stroke after the first draw, and makes it again only when the pixels
//! of one unit change by more than a factor of 2, for the tolerance of
//! the curves and the length of the dashes. A transform (`Mat`) moves
//! the anchors of a mesh at each draw, and the width of a stroke stays in
//! pixels, so a move, a rotation, or a zoom makes no new triangles.
//! `scene.zig` (`Builder.picture`) puts each mesh in the scene as one
//! quad of the kind mesh. A rect, a text, and an image stay quads, the
//! fast path of the renderers, while the transform has no rotation.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const pathdata = @import("pathdata.zig");
pub const earcut = @import("earcut.zig");
pub const strokes = @import("stroke.zig");
pub const sweeps = @import("sweep.zig");

pub const Vertex = strokes.Vertex;
pub const Stroke = strokes.Options;
pub const Cap = strokes.Cap;
pub const Join = strokes.Join;

/// An affine transform: x' = a x + c y + e, y' = b x + d y + f.
pub const Mat = struct {
    a: f64 = 1,
    b: f64 = 0,
    c: f64 = 0,
    d: f64 = 1,
    e: f64 = 0,
    f: f64 = 0,

    pub const identity: Mat = .{};

    pub fn translate(x: f64, y: f64) Mat {
        return .{ .e = x, .f = y };
    }

    pub fn scale(sx: f64, sy: f64) Mat {
        return .{ .a = sx, .d = sy };
    }

    /// A rotation by `rad` radians, clockwise on a screen where y goes down.
    pub fn rotate(rad: f64) Mat {
        const co = @cos(rad);
        const si = @sin(rad);
        return .{ .a = co, .b = si, .c = -si, .d = co };
    }

    /// The transform that applies `n` first and then `m`.
    pub fn mul(m: Mat, n: Mat) Mat {
        return .{
            .a = m.a * n.a + m.c * n.b,
            .b = m.b * n.a + m.d * n.b,
            .c = m.a * n.c + m.c * n.d,
            .d = m.b * n.c + m.d * n.d,
            .e = m.a * n.e + m.c * n.f + m.e,
            .f = m.b * n.e + m.d * n.f + m.f,
        };
    }

    pub fn apply(m: Mat, x: f64, y: f64) [2]f64 {
        return .{ m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f };
    }

    /// The scale of a unit length: the square root of the determinant.
    pub fn unit(m: Mat) f64 {
        return @sqrt(@abs(m.a * m.d - m.b * m.c));
    }
};

/// The paint of a fill or a stroke: an sRGB color with straight alpha,
/// and an opacity.
pub const Paint = struct {
    color: [4]f32 = .{ 0, 0, 0, 1 },
    opacity: f32 = 1,
    /// A gradient of the picture (`Picture.addGradient`) in place of the
    /// color, for the writers of files. The renderers of a picture fill
    /// with `color`, so a caller sets it to a color of the gradient.
    gradient: ?u32 = null,
};

/// A color stop: an offset from 0 to 1 along the gradient.
pub const Stop = struct { offset: f64, color: [4]f32 };

/// A linear, radial, or conic gradient. Its points are in the space of
/// the gradient, which `m` maps to the units of the picture.
pub const Gradient = struct {
    kind: enum { linear, radial, conic } = .linear,
    /// The line of a linear gradient.
    from: [2]f64 = .{ 0, 0 },
    to: [2]f64 = .{ 1, 0 },
    /// The circle of a radial gradient, and the center of a conic one.
    center: [2]f64 = .{ 0, 0 },
    radius: f64 = 1,
    /// The point of the offset 0 of a radial gradient: the center when null.
    focus: ?[2]f64 = null,
    /// The start of a conic gradient, in degrees.
    angle: f64 = 0,
    stops: []const Stop = &.{},
    spread: enum { pad, repeat, reflect } = .pad,
    m: Mat = .{},
};

/// The rule of a fill: which points of a path with crossings are inside.
pub const Rule = enum { evenodd, nonzero };

/// Vertices and the indices of their triangles, three for each triangle.
pub const Mesh = struct {
    verts: std.ArrayList(Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,

    pub fn deinit(m: *Mesh, gpa: Allocator) void {
        m.verts.deinit(gpa);
        m.indices.deinit(gpa);
    }

    pub fn clear(m: *Mesh) void {
        m.verts.clearRetainingCapacity();
        m.indices.clearRetainingCapacity();
    }

    /// The sum of the areas of the triangles, in pixels when the units of
    /// the anchors are pixels. Overlapping triangles count each time.
    pub fn area(m: *const Mesh) f64 {
        var sum: f64 = 0;
        var i: usize = 0;
        while (i + 2 < m.indices.items.len) : (i += 3) {
            const a = pos(m.verts.items[m.indices.items[i]]);
            const b = pos(m.verts.items[m.indices.items[i + 1]]);
            const c = pos(m.verts.items[m.indices.items[i + 2]]);
            sum += @abs((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])) / 2;
        }
        return sum;
    }

    fn pos(v: Vertex) [2]f64 {
        return .{ @as(f64, v.x) + v.ox + v.ex, @as(f64, v.y) + v.oy + v.ey };
    }
};

pub const Path = struct {
    segs: std.ArrayList(pathdata.Seg) = .empty,

    pub fn deinit(p: *Path, gpa: Allocator) void {
        p.segs.deinit(gpa);
    }

    pub fn moveTo(p: *Path, gpa: Allocator, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .move = .{ x, y } });
    }

    pub fn lineTo(p: *Path, gpa: Allocator, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .line = .{ x, y } });
    }

    pub fn quadTo(p: *Path, gpa: Allocator, cx: f64, cy: f64, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .quad = .{ .{ cx, cy }, .{ x, y } } });
    }

    pub fn cubicTo(p: *Path, gpa: Allocator, c1x: f64, c1y: f64, c2x: f64, c2y: f64, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .cubic = .{ .{ c1x, c1y }, .{ c2x, c2y }, .{ x, y } } });
    }

    /// An elliptical arc to (x, y), as the command A of SVG.
    pub fn arcTo(p: *Path, gpa: Allocator, rx: f64, ry: f64, rot: f64, large: bool, sweep: bool, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .arc = .{ .rx = rx, .ry = ry, .rot = rot, .large = large, .sweep = sweep, .to = .{ x, y } } });
    }

    pub fn close(p: *Path, gpa: Allocator) !void {
        try p.segs.append(gpa, .close);
    }

    /// A rect with round corners. `radii` are top-left, top-right,
    /// bottom-right, and bottom-left, each at most half the shorter side.
    pub fn roundRect(p: *Path, gpa: Allocator, x: f64, y: f64, w: f64, h: f64, radii: [4]f64) !void {
        const most = @min(w, h) / 2;
        var r: [4]f64 = undefined;
        for (radii, &r) |a, *o| o.* = std.math.clamp(a, 0, most);
        if (r[0] == 0 and r[1] == 0 and r[2] == 0 and r[3] == 0) return p.rect(gpa, x, y, w, h);
        try p.moveTo(gpa, x + r[0], y);
        try p.lineTo(gpa, x + w - r[1], y);
        if (r[1] > 0) try p.arcTo(gpa, r[1], r[1], 0, false, true, x + w, y + r[1]);
        try p.lineTo(gpa, x + w, y + h - r[2]);
        if (r[2] > 0) try p.arcTo(gpa, r[2], r[2], 0, false, true, x + w - r[2], y + h);
        try p.lineTo(gpa, x + r[3], y + h);
        if (r[3] > 0) try p.arcTo(gpa, r[3], r[3], 0, false, true, x, y + h - r[3]);
        try p.lineTo(gpa, x, y + r[0]);
        if (r[0] > 0) try p.arcTo(gpa, r[0], r[0], 0, false, true, x + r[0], y);
        try p.close(gpa);
    }

    pub fn rect(p: *Path, gpa: Allocator, x: f64, y: f64, w: f64, h: f64) !void {
        try p.moveTo(gpa, x, y);
        try p.lineTo(gpa, x + w, y);
        try p.lineTo(gpa, x + w, y + h);
        try p.lineTo(gpa, x, y + h);
        try p.close(gpa);
    }

    /// An ellipse with its center at (cx, cy): two arcs.
    pub fn ellipse(p: *Path, gpa: Allocator, cx: f64, cy: f64, rx: f64, ry: f64) !void {
        try p.moveTo(gpa, cx + rx, cy);
        try p.arcTo(gpa, rx, ry, 0, false, true, cx - rx, cy);
        try p.arcTo(gpa, rx, ry, 0, false, true, cx + rx, cy);
        try p.close(gpa);
    }
};

// The names of the functions of the file inside `Picture`, which has
// methods of the same names.
const fillMesh = fill;
const strokeMesh = stroke;

/// The style of `Picture.rect`: a box quad of the renderers.
pub const RectStyle = struct {
    /// The fill, sRGB with straight alpha.
    color: [4]f32 = .{ 0, 0, 0, 1 },
    /// Top-left, top-right, bottom-right, and bottom-left, in units.
    radii: [4]f32 = .{ 0, 0, 0, 0 },
    /// Smooth corners (superellipses of degree 4), as `corner-shape:
    /// squircle`. A turned rect has round corners.
    smooth: bool = false,
    /// In units, inside the rect.
    border_width: f32 = 0,
    border_color: [4]f32 = .{ 0, 0, 0, 1 },
    opacity: f32 = 1,
};

/// The style of `Picture.text`.
pub const TextStyle = struct {
    /// A font of Tk: a named font such as "TkDefaultFont", or a
    /// description such as "Helvetica 12 bold".
    font: []const u8 = "TkDefaultFont",
    color: [4]f32 = .{ 0, 0, 0, 1 },
    opacity: f32 = 1,
};

/// The style of `Picture.image`.
pub const ImageStyle = struct {
    opacity: f32 = 1,
    /// The nearest texel for each pixel in place of the bilinear filter,
    /// so each pixel of the image is a sharp block.
    nearest: bool = false,
};

/// The state of `Picture.push`, until its `pop`.
pub const State = struct {
    /// Applies to the commands after the push, inside the transform
    /// that the picture has at the push.
    transform: Mat = .identity,
    /// A rect in the units at the push. The renderers clip to a box of
    /// the screen, so a turned clip clips to the box around it.
    clip: ?[4]f64 = null,
    /// Multiplies the opacity of each command until the pop. Each
    /// command blends on its own, so overlapping shapes show through
    /// each other.
    opacity: f32 = 1,
};

/// A retained list of commands, and the meshes of its fills and strokes.
pub const Picture = struct {
    /// The fills and the strokes, with their meshes (`meshOf`).
    cmds: std.ArrayList(Cmd) = .empty,
    /// Each command in the order of the calls. A fill or a stroke is the
    /// number of its entry in `cmds`.
    ops: std.ArrayList(Op) = .empty,
    /// The gradients of the paints, with copies of their stops.
    gradients: std.ArrayList(Gradient) = .empty,
    /// The clip paths of `addClip`, as a tree by `Clip.parent`.
    clips: std.ArrayList(Clip) = .empty,
    /// The outlines of `addGlyph`, and their index by id.
    glyphs: std.ArrayList(Glyph) = .empty,
    glyph_ids: std.AutoHashMapUnmanaged(u64, u32) = .empty,

    /// The outline of a glyph of size 1, with the y axis down, its
    /// origin at 0 0: a fill by the nonzero rule (`cmd`, for its mesh),
    /// and its points flattened for the glyph atlas, x and y in turn,
    /// with the index after the last point of each contour.
    pub const Glyph = struct { id: u64, cmd: Cmd, pts: []f32, ends: []u16 };

    pub const Op = union(enum) {
        shape: u32,
        rect: struct { r: [4]f64, style: RectStyle },
        /// The left end of the base line of the text at (x, y). The text
        /// and the font are copies of the call.
        text: struct { x: f64, y: f64, str: []const u8, style: TextStyle },
        /// A photo by its name, a copy of the call, stretched to `r`.
        image: struct { name: []const u8, r: [4]f64, style: ImageStyle },
        push: State,
        pop,
        /// Another picture, with a transform inside the current one.
        picture: struct { ref: Ref, m: Mat },
        /// The outline `glyph` (an index in `glyphs`) at the size `size`
        /// with its origin at (x, y). A drawer puts a glyph that keeps
        /// its axes and a small size as one quad of the glyph atlas.
        glyph: struct { glyph: u32, x: f64, y: f64, size: f64, paint: Paint },
        /// A line of text along a path, for the SVG writer only: the
        /// other drawers leave it out.
        text_path: TextPath,
    };

    /// The text starts, has its middle, or ends (`anchor`) at the length
    /// `offset` of the path, `dy` units under it. A picture has copies of
    /// the segments, the text, and the font.
    pub const TextPath = struct {
        segs: []const pathdata.Seg,
        offset: f64,
        /// `start` is the left edge of the text and `end` the right one,
        /// in both directions.
        anchor: enum { start, middle, end },
        /// The line runs from right to left.
        rtl: bool = false,
        dy: f64 = 0,
        str: []const u8,
        style: TextStyle,
    };

    /// A picture that another one draws: a pointer, which must live as
    /// long as the drawing picture, or a name that the drawer looks up at
    /// each draw (a copy of the call).
    pub const Ref = union(enum) { ptr: *Picture, name: []const u8 };

    pub const Cmd = struct {
        /// A copy of the path of the call.
        path: Path,
        op: enum { fill, stroke },
        /// The rule of a fill for the writers of files. The meshes of a
        /// picture fill with the even-odd rule.
        rule: Rule = .evenodd,
        /// The dashes are a copy of the dashes of the call.
        stroke: Stroke = .{ .width_px = 1 },
        paint: Paint,
        /// The clip of the command (`Picture.addClip`): 0 for none, else
        /// the index in `clips` plus 1.
        clip: u32 = 0,
        /// The mesh of a fill keeps `rule` (`fillIn`), not even-odd.
        exact: bool = false,
        mesh: Mesh = .{},
        /// The pixels of one unit of the mesh; 0 before the first mesh.
        ppu: f64 = 0,
    };

    /// A clip path of `addClip`: the clip around it as `Cmd.clip`, its
    /// path, and its rule.
    pub const Clip = struct { parent: u32, path: Path, rule: Rule };

    pub fn deinit(pic: *Picture, gpa: Allocator) void {
        pic.clear(gpa);
        pic.clips.deinit(gpa);
        pic.glyphs.deinit(gpa);
        pic.glyph_ids.deinit(gpa);
        pic.cmds.deinit(gpa);
        pic.ops.deinit(gpa);
        pic.gradients.deinit(gpa);
    }

    pub fn clear(pic: *Picture, gpa: Allocator) void {
        for (pic.cmds.items) |*c| freeCmd(gpa, c);
        pic.cmds.clearRetainingCapacity();
        for (pic.ops.items) |op| freeOp(gpa, op);
        pic.ops.clearRetainingCapacity();
        for (pic.gradients.items) |g| gpa.free(g.stops);
        pic.gradients.clearRetainingCapacity();
        for (pic.clips.items) |*c| c.path.deinit(gpa);
        pic.clips.clearRetainingCapacity();
        for (pic.glyphs.items) |*g| {
            freeCmd(gpa, &g.cmd);
            gpa.free(g.pts);
            gpa.free(g.ends);
        }
        pic.glyphs.clearRetainingCapacity();
        pic.glyph_ids.clearRetainingCapacity();
    }

    /// The most points of the outline of one glyph.
    pub const max_glyph_points = 16384;

    /// Keeps a copy of the outline of a glyph of size 1 (y down, origin
    /// at 0 0) under `id`, and gives its index for `glyph`. An id that
    /// the picture has keeps its first outline.
    pub fn addGlyph(pic: *Picture, gpa: Allocator, id: u64, path: *const Path) !u32 {
        if (pic.glyph_ids.get(id)) |i| return i;
        for (path.segs.items) |seg| if (seg == .arc) return error.BadGlyph;
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        // A thousandth of the size from the curve: under a quarter of a
        // pixel up to the sizes that the atlas holds.
        var flat = try pathdata.flatten(gpa, path.segs.items, 1e-3);
        defer flat.deinit(gpa);
        var pts: std.ArrayList(f32) = .empty;
        defer pts.deinit(gpa);
        var ends: std.ArrayList(u16) = .empty;
        defer ends.deinit(gpa);
        for (flat.subs) |sub| {
            if (sub.pts.len < 3) continue;
            if (pts.items.len / 2 + sub.pts.len > max_glyph_points) return error.GlyphTooLarge;
            for (sub.pts) |q| try pts.appendSlice(gpa, &.{ @floatCast(q[0]), @floatCast(q[1]) });
            try ends.append(gpa, @intCast(pts.items.len / 2));
        }
        try pic.glyph_ids.ensureUnusedCapacity(gpa, 1);
        try pic.glyphs.ensureUnusedCapacity(gpa, 1);
        const pts_s = try pts.toOwnedSlice(gpa);
        errdefer gpa.free(pts_s);
        const ends_s = try ends.toOwnedSlice(gpa);
        const i: u32 = @intCast(pic.glyphs.items.len);
        pic.glyphs.appendAssumeCapacity(.{ .id = id, .cmd = .{ .path = p, .op = .fill, .rule = .nonzero, .exact = true, .stroke = .{ .width_px = 1, .dasharray = &.{} }, .paint = .{} }, .pts = pts_s, .ends = ends_s });
        pic.glyph_ids.putAssumeCapacity(id, i);
        return i;
    }

    /// The glyph `glyph` of `addGlyph` at the size `size`, with its
    /// origin at (x, y).
    pub fn glyph(pic: *Picture, gpa: Allocator, g: u32, x: f64, y: f64, size: f64, paint: Paint) !void {
        if (g >= pic.glyphs.items.len) return error.BadGlyph;
        try pic.ops.append(gpa, .{ .glyph = .{ .glyph = g, .x = x, .y = y, .size = size, .paint = paint } });
    }

    /// The transform of a glyph op from the outline to the picture.
    pub fn glyphMat(g: anytype) Mat {
        return Mat.translate(g.x, g.y).mul(Mat.scale(g.size, g.size));
    }

    /// The mesh of glyph `i` at `ppu` pixels for each unit of its outline.
    pub fn glyphMesh(pic: *Picture, gpa: Allocator, i: u32, ppu: f64) !*const Mesh {
        return pic.cmdMesh(gpa, &pic.glyphs.items[i].cmd, ppu);
    }

    /// A copy of the command of a glyph op, with its path in the units of
    /// the picture, for the writers of files. The caller frees its path.
    pub fn glyphCmd(pic: *const Picture, gpa: Allocator, g: anytype) Allocator.Error!Cmd {
        const m = glyphMat(g);
        var c = pic.glyphs.items[g.glyph].cmd;
        var p: Path = .{};
        errdefer p.deinit(gpa);
        for (c.path.segs.items) |seg| try p.segs.append(gpa, switch (seg) {
            .move => |q| .{ .move = m.apply(q[0], q[1]) },
            .line => |q| .{ .line = m.apply(q[0], q[1]) },
            .quad => |q| .{ .quad = .{ m.apply(q[0][0], q[0][1]), m.apply(q[1][0], q[1][1]) } },
            .cubic => |q| .{ .cubic = .{ m.apply(q[0][0], q[0][1]), m.apply(q[1][0], q[1][1]), m.apply(q[2][0], q[2][1]) } },
            .close => .close,
            // `addGlyph` keeps no arc.
            .arc => unreachable,
        });
        c.path = p;
        c.paint = g.paint;
        c.mesh = .{};
        c.ppu = 0;
        return c;
    }

    /// Keeps a copy of a clip path inside the clip `parent` (0 for none),
    /// for `fillIn` and `strokeIn`. It gives the clip as `Cmd.clip`.
    pub fn addClip(pic: *Picture, gpa: Allocator, parent: u32, path: *const Path, rule: Rule) !u32 {
        if (parent > pic.clips.items.len) return error.BadClip;
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        try pic.clips.append(gpa, .{ .parent = parent, .path = p, .rule = rule });
        return @intCast(pic.clips.items.len);
    }

    /// A fill by `rule` in the clip `clip` (0 for none), with the mesh of
    /// `sweep.zig`.
    pub fn fillIn(pic: *Picture, gpa: Allocator, path: *const Path, paint: Paint, rule: Rule, clip: u32) !void {
        if (clip > pic.clips.items.len) return error.BadClip;
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        try pic.addShape(gpa, .{ .path = p, .op = .fill, .rule = rule, .clip = clip, .exact = true, .stroke = .{ .width_px = 1, .dasharray = &.{} }, .paint = paint });
    }

    /// A stroke in the clip `clip` (0 for none).
    pub fn strokeIn(pic: *Picture, gpa: Allocator, path: *const Path, st: Stroke, paint: Paint, clip: u32) !void {
        if (clip > pic.clips.items.len) return error.BadClip;
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        var o = st;
        o.dasharray = try gpa.dupe(f32, st.dasharray);
        errdefer gpa.free(o.dasharray);
        try pic.addShape(gpa, .{ .path = p, .op = .stroke, .stroke = o, .paint = paint, .clip = clip });
    }

    /// Keeps a gradient, with a copy of its stops, for `Paint.gradient`.
    pub fn addGradient(pic: *Picture, gpa: Allocator, g: Gradient) !u32 {
        var c = g;
        c.stops = try gpa.dupe(Stop, g.stops);
        errdefer gpa.free(c.stops);
        try pic.gradients.append(gpa, c);
        return @intCast(pic.gradients.items.len - 1);
    }

    fn freeOp(gpa: Allocator, op: Op) void {
        switch (op) {
            .text => |t| {
                gpa.free(t.str);
                gpa.free(t.style.font);
            },
            .text_path => |t| {
                gpa.free(t.segs);
                gpa.free(t.str);
                gpa.free(t.style.font);
            },
            .image => |im| gpa.free(im.name),
            .picture => |pp| if (pp.ref == .name) gpa.free(pp.ref.name),
            else => {},
        }
    }

    /// Appends a fill or a stroke to `cmds` and its op to `ops`.
    fn addShape(pic: *Picture, gpa: Allocator, c: Cmd) !void {
        try pic.ops.ensureUnusedCapacity(gpa, 1);
        try pic.cmds.append(gpa, c);
        pic.ops.appendAssumeCapacity(.{ .shape = @intCast(pic.cmds.items.len - 1) });
    }

    /// A box quad: `r` is x, y, width, and height in units.
    pub fn rect(pic: *Picture, gpa: Allocator, r: [4]f64, style: RectStyle) !void {
        try pic.ops.append(gpa, .{ .rect = .{ .r = r, .style = style } });
    }

    /// A line of text with the left end of its base line at (x, y). The
    /// drawer shapes it with the font at each scale.
    pub fn text(pic: *Picture, gpa: Allocator, x: f64, y: f64, str: []const u8, style: TextStyle) !void {
        const s = try gpa.dupe(u8, str);
        errdefer gpa.free(s);
        var st = style;
        st.font = try gpa.dupe(u8, style.font);
        errdefer gpa.free(st.font);
        try pic.ops.append(gpa, .{ .text = .{ .x = x, .y = y, .str = s, .style = st } });
    }

    /// A line of text along a path, for the SVG writer.
    pub fn textPath(pic: *Picture, gpa: Allocator, t: TextPath) !void {
        var c = t;
        c.segs = try gpa.dupe(pathdata.Seg, t.segs);
        errdefer gpa.free(c.segs);
        c.str = try gpa.dupe(u8, t.str);
        errdefer gpa.free(c.str);
        c.style.font = try gpa.dupe(u8, t.style.font);
        errdefer gpa.free(c.style.font);
        try pic.ops.append(gpa, .{ .text_path = c });
    }

    /// The photo `name` stretched to `r`: x, y, width, and height in units.
    pub fn image(pic: *Picture, gpa: Allocator, name: []const u8, r: [4]f64, style: ImageStyle) !void {
        const n = try gpa.dupe(u8, name);
        errdefer gpa.free(n);
        try pic.ops.append(gpa, .{ .image = .{ .name = n, .r = r, .style = style } });
    }

    /// Draws `other` with the transform `m` inside the current one. Its
    /// meshes stay in `other`, so a symbol makes its triangles once.
    pub fn picture(pic: *Picture, gpa: Allocator, other: Ref, m: Mat) !void {
        var ref = other;
        if (ref == .name) ref = .{ .name = try gpa.dupe(u8, ref.name) };
        errdefer if (ref == .name) gpa.free(ref.name);
        try pic.ops.append(gpa, .{ .picture = .{ .ref = ref, .m = m } });
    }

    /// Starts a state: the commands until the matching `pop` get its
    /// transform, its clip, and its opacity.
    pub fn push(pic: *Picture, gpa: Allocator, state: State) !void {
        try pic.ops.append(gpa, .{ .push = state });
    }

    /// Ends the last state of `push`. A pop with no push is ignored.
    pub fn pop(pic: *Picture, gpa: Allocator) !void {
        try pic.ops.append(gpa, .pop);
    }

    fn freeCmd(gpa: Allocator, c: *Cmd) void {
        c.path.deinit(gpa);
        c.mesh.deinit(gpa);
        gpa.free(c.stroke.dasharray);
    }

    fn copyPath(gpa: Allocator, path: *const Path) !Path {
        var p: Path = .{};
        try p.segs.appendSlice(gpa, path.segs.items);
        return p;
    }

    pub fn fill(pic: *Picture, gpa: Allocator, path: *const Path, paint: Paint) !void {
        return pic.fillRule(gpa, path, paint, .evenodd);
    }

    /// A fill with the rule of the writers of files (`Cmd.rule`).
    pub fn fillRule(pic: *Picture, gpa: Allocator, path: *const Path, paint: Paint, rule: Rule) !void {
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        try pic.addShape(gpa, .{ .path = p, .op = .fill, .rule = rule, .stroke = .{ .width_px = 1, .dasharray = &.{} }, .paint = paint });
    }

    pub fn stroke(pic: *Picture, gpa: Allocator, path: *const Path, st: Stroke, paint: Paint) !void {
        var p = try copyPath(gpa, path);
        errdefer p.deinit(gpa);
        var o = st;
        o.dasharray = try gpa.dupe(f32, st.dasharray);
        errdefer gpa.free(o.dasharray);
        try pic.addShape(gpa, .{ .path = p, .op = .stroke, .stroke = o, .paint = paint });
    }

    /// The box of the picture in its units: x0, y0, x1, y1, from the
    /// points of its paths, with half the width of each stroke as if one
    /// unit is one pixel, the corners of its rects and images, the start
    /// of each text, and the boxes of the pictures it draws by pointer,
    /// each through the transforms of its states. Null for a picture
    /// with no points.
    pub fn bounds(pic: *const Picture, gpa: Allocator) ?[4]f64 {
        return pic.boundsWith(gpa, null);
    }

    /// The box of the picture, with the box of each text from `tm`: the
    /// width, the ascent, and the descent of the text at its baseline.
    /// With no `tm`, a text is its start point (ztk#2359).
    pub fn boundsWith(pic: *const Picture, gpa: Allocator, tm: ?TextMeasure) ?[4]f64 {
        var b: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
        pic.boundsIn(gpa, .identity, &b, 0, tm) catch return null;
        return if (b[0] <= b[2] and b[1] <= b[3]) b else null;
    }

    /// The size of a text in a font: the width, the ascent, and the
    /// descent, in the units of the picture.
    pub const TextMeasure = struct {
        ctx: *anyopaque,
        measure: *const fn (ctx: *anyopaque, font: []const u8, str: []const u8) ?[3]f64,
    };

    /// The most pictures inside pictures that a draw follows, so a
    /// picture that draws itself ends.
    pub const max_depth = 8;

    fn boundsIn(pic: *const Picture, gpa: Allocator, m0: Mat, b: *[4]f64, depth: u32, tm: ?TextMeasure) !void {
        var stack: [32]Mat = undefined;
        var n: usize = 0;
        var m = m0;
        const add = struct {
            fn pt(bb: *[4]f64, mm: Mat, x: f64, y: f64, h: f64) void {
                const q = mm.apply(x, y);
                bb.* = .{ @min(bb[0], q[0] - h), @min(bb[1], q[1] - h), @max(bb[2], q[0] + h), @max(bb[3], q[1] + h) };
            }
            fn box(bb: *[4]f64, mm: Mat, r: [4]f64) void {
                pt(bb, mm, r[0], r[1], 0);
                pt(bb, mm, r[0] + r[2], r[1], 0);
                pt(bb, mm, r[0] + r[2], r[1] + r[3], 0);
                pt(bb, mm, r[0], r[1] + r[3], 0);
            }
        };
        for (pic.ops.items) |op| switch (op) {
            .shape => |i| {
                const c = pic.cmds.items[i];
                var flat = try pathdata.flatten(gpa, c.path.segs.items, 0.5);
                defer flat.deinit(gpa);
                const h: f64 = if (c.op == .stroke) c.stroke.width_px / 2 else 0;
                for (flat.all) |q| add.pt(b, m, q[0], q[1], h);
            },
            .rect => |r| add.box(b, m, r.r),
            .image => |im| add.box(b, m, im.r),
            .text => |t| if (tm) |mm| {
                if (mm.measure(mm.ctx, t.style.font, t.str)) |w| {
                    add.box(b, m, .{ t.x, t.y - w[1], w[0], w[1] + w[2] });
                } else add.pt(b, m, t.x, t.y, 0);
            } else add.pt(b, m, t.x, t.y, 0),
            .glyph => |g| {
                const gm = m.mul(glyphMat(g));
                const pts = pic.glyphs.items[g.glyph].pts;
                var k: usize = 0;
                while (k + 1 < pts.len) : (k += 2) add.pt(b, gm, pts[k], pts[k + 1], 0);
            },
            .text_path => {},
            .picture => |pp| if (pp.ref == .ptr and depth < max_depth) try pp.ref.ptr.boundsIn(gpa, m.mul(pp.m), b, depth + 1, tm),
            .push => |st| {
                if (n < stack.len) stack[n] = m;
                n += 1;
                m = m.mul(st.transform);
            },
            .pop => if (n > 0) {
                n -= 1;
                if (n < stack.len) m = stack[n];
            },
        };
    }

    /// The mesh of command `i` at `ppu` pixels for each unit of the path.
    /// It makes the mesh again only when `ppu` is more than 2 times, or
    /// less than half, the `ppu` of the mesh that it has.
    /// The mesh of a command with a clip or an exact rule: the sweep of
    /// its rings (the triangles of a stroke, each turned the same way)
    /// and the rings of each clip around it.
    fn clippedMesh(pic: *Picture, gpa: Allocator, c: *Cmd, tol: f64, ppu: f64) !void {
        var arena = std.heap.ArenaAllocator.init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var sets: std.ArrayList(sweeps.Set) = .empty;
        switch (c.op) {
            .fill => try sets.append(a, .{ .rings = try ringsOf(a, &c.path, tol), .rule = sweepRule(c.rule) }),
            .stroke => {
                var m: Mesh = .{};
                defer m.deinit(gpa);
                try strokeMesh(gpa, &c.path, tol, ppu, c.stroke, &m);
                var tris: std.ArrayList([]const pathdata.P) = .empty;
                var i: usize = 0;
                while (i + 2 < m.indices.items.len) : (i += 3) {
                    var t = try a.alloc(pathdata.P, 3);
                    for (0..3) |k| {
                        const v = m.verts.items[m.indices.items[i + k]];
                        t[k] = .{ v.x + (v.ox + v.ex) / ppu, v.y + (v.oy + v.ey) / ppu };
                    }
                    const area = (t[1][0] - t[0][0]) * (t[2][1] - t[0][1]) - (t[2][0] - t[0][0]) * (t[1][1] - t[0][1]);
                    if (area < 0) std.mem.swap(pathdata.P, &t[1], &t[2]);
                    try tris.append(a, t);
                }
                try sets.append(a, .{ .rings = tris.items, .rule = .nonzero });
            },
        }
        var k = c.clip;
        while (k != 0) {
            const cl = pic.clips.items[k - 1];
            if (sets.items.len == sweeps.max_sets) break;
            try sets.append(a, .{ .rings = try ringsOf(a, &cl.path, tol), .rule = sweepRule(cl.rule) });
            k = cl.parent;
        }
        try sweeps.fillSets(gpa, sets.items, &c.mesh.verts, &c.mesh.indices);
    }

    pub fn meshOf(pic: *Picture, gpa: Allocator, i: usize, ppu: f64) !*const Mesh {
        return pic.cmdMesh(gpa, &pic.cmds.items[i], ppu);
    }

    fn cmdMesh(pic: *Picture, gpa: Allocator, c: *Cmd, ppu: f64) !*const Mesh {
        const want = if (ppu > 0 and std.math.isFinite(ppu)) ppu else 1;
        if (c.ppu == 0 or want > c.ppu * 2 or want < c.ppu / 2) {
            c.mesh.clear();
            // A quarter of a pixel from the curve.
            const tol = 0.25 / want;
            if (c.clip == 0 and !c.exact) switch (c.op) {
                .fill => try fillMesh(gpa, &c.path, tol, &c.mesh),
                .stroke => try strokeMesh(gpa, &c.path, tol, want, c.stroke, &c.mesh),
            } else try pic.clippedMesh(gpa, c, tol, want);
            c.ppu = want;
        }
        return &c.mesh;
    }
};

fn sweepRule(r: Rule) sweeps.Rule {
    return switch (r) {
        .evenodd => .evenodd,
        .nonzero => .nonzero,
    };
}

/// The closed rings of the flattened subpaths of `path`, in `a`.
fn ringsOf(a: Allocator, path: *const Path, tol: f64) ![]const []const pathdata.P {
    const flat = try pathdata.flatten(a, path.segs.items, tol);
    var rings: std.ArrayList([]const pathdata.P) = .empty;
    for (flat.subs) |sub| if (sub.pts.len >= 3) try rings.append(a, sub.pts);
    return rings.items;
}

/// Appends the triangles of the inside of `path` to `mesh`. `tol` is the
/// most distance from a curve to its points, in the units of the path.
pub fn fill(gpa: Allocator, path: *const Path, tol: f64, mesh: *Mesh) !void {
    var flat = try pathdata.flatten(gpa, path.segs.items, tol);
    defer flat.deinit(gpa);

    var rings: std.ArrayList([]const pathdata.P) = .empty;
    defer rings.deinit(gpa);
    for (flat.subs) |s| {
        var pts: []const pathdata.P = s.pts;
        // A last point on the first point is the same point.
        if (pts.len > 1 and pts[0][0] == pts[pts.len - 1][0] and pts[0][1] == pts[pts.len - 1][1]) pts = pts[0 .. pts.len - 1];
        if (pts.len >= 3) try rings.append(gpa, pts);
    }
    try fillRings(gpa, rings.items, mesh);
}

// An edge can cross a horizontal ray only between its two y values.
// The first edge in a block runs from the last point in the preceding
// block (or the last point in the ring). Keep the same crossing test,
// including its half-open upper boundary, as a full walk of the ring.
const RayBlock = struct {
    low: f64,
    high: f64,

    const size = 32;

    fn build(gpa: Allocator, blocks: *std.ArrayList(RayBlock), points: []const pathdata.P) !void {
        var prev = points[points.len - 1][1];
        var i: usize = 0;
        while (i < points.len) : (i += size) {
            var low = prev;
            var high = prev;
            for (points[i..@min(i + size, points.len)]) |q| {
                low = @min(low, q[1]);
                high = @max(high, q[1]);
                prev = q[1];
            }
            try blocks.append(gpa, .{ .low = low, .high = high });
        }
    }

    fn contains(blocks: []const RayBlock, points: []const pathdata.P, point: pathdata.P) bool {
        if (blocks.len == 0) return inside(points, point);
        var in = false;
        for (blocks, 0..) |block, k| {
            if (point[1] < block.low or point[1] >= block.high) continue;
            const start = k * size;
            const last = if (start == 0) points.len - 1 else start - 1;
            in = in != crossings(points[last], points[start..@min(start + size, points.len)], point);
        }
        return in;
    }
};

const RingInfo = struct {
    depth: u32 = 0,
    parent: ?usize = null,
    area: ?f64 = null,
    first: usize = 0,
    end: usize = 0,
};

/// Appends the triangles of the inside of the closed rings to `mesh`, by
/// steps 2 to 4 of the fill.
pub fn fillRings(gpa: Allocator, rings: []const []const pathdata.P, mesh: *Mesh) !void {
    if (rings.len == 0) return;
    var tess = earcut.Tess.init(gpa);
    defer tess.deinit();
    // The usual case has neither holes nor islands. The coordinates
    // already have the layout the triangulator reads.
    if (rings.len == 1) return addRing(gpa, &tess, @ptrCast(rings[0]), &.{}, mesh);

    const info = try gpa.alloc(RingInfo, rings.len);
    defer gpa.free(info);
    @memset(info, .{});
    var blocks: std.ArrayList(RayBlock) = .empty;
    defer blocks.deinit(gpa);
    if (rings.len >= 4) for (info, rings) |*entry, points| {
        if (points.len < RayBlock.size) continue;
        entry.first = blocks.items.len;
        try RayBlock.build(gpa, &blocks, points);
        entry.end = blocks.items.len;
    };
    for (info, rings, 0..) |*entry, r, i| {
        if (r.len == 0) continue;
        var best: f64 = std.math.inf(f64);
        for (info, rings, 0..) |*other, o, j| {
            if (i == j or o.len == 0 or !RayBlock.contains(blocks.items[other.first..other.end], o, r[0])) continue;
            entry.depth += 1;
            if (other.area == null) other.area = @abs(ringArea(o));
            const a = other.area.?;
            if (a < best) {
                best = a;
                entry.parent = j;
            }
        }
    }

    var coords: std.ArrayList(f64) = .empty;
    defer coords.deinit(gpa);
    var holes: std.ArrayList(u32) = .empty;
    defer holes.deinit(gpa);
    for (info, rings, 0..) |entry, outer, i| {
        if (entry.depth % 2 != 0 or outer.len == 0) continue;
        coords.clearRetainingCapacity();
        holes.clearRetainingCapacity();
        for (info, rings) |child, h| {
            if (child.depth % 2 == 0 or child.parent != i) continue;
            if (holes.items.len == 0) try coords.appendSlice(gpa, @ptrCast(outer));
            try holes.append(gpa, @intCast(coords.items.len / 2));
            try coords.appendSlice(gpa, @ptrCast(h));
        }
        const data: []const f64 = if (holes.items.len == 0) @ptrCast(outer) else coords.items;
        try addRing(gpa, &tess, data, holes.items, mesh);
    }
}

fn addRing(gpa: Allocator, tess: *earcut.Tess, coords: []const f64, holes: []const u32, mesh: *Mesh) !void {
    // The tessellator appends. Keep its indices in the destination and
    // rebase just the new range. No half-written ring survives an error.
    const first = mesh.indices.items.len;
    errdefer mesh.indices.shrinkRetainingCapacity(first);
    try tess.run(coords, holes, &mesh.indices);
    const base: u32 = @intCast(mesh.verts.items.len);
    const verts = try mesh.verts.addManyAsSlice(gpa, coords.len / 2);
    for (verts, 0..) |*v, k| {
        v.* = .{ .x = @floatCast(coords[2 * k]), .y = @floatCast(coords[2 * k + 1]), .ox = 0, .oy = 0 };
    }
    if (base != 0) for (mesh.indices.items[first..]) |*index| {
        index.* += base;
    };
}

/// Appends the triangles of the stroke of `path` to `mesh`. `tol` is as
/// for `fill`. `px_per_unit` is the pixels of one unit of the path; only
/// the dashes read it.
pub fn stroke(gpa: Allocator, path: *const Path, tol: f64, px_per_unit: f64, opts: Stroke, mesh: *Mesh) !void {
    var flat = try pathdata.flatten(gpa, path.segs.items, tol);
    defer flat.deinit(gpa);
    var pts: std.ArrayList(strokes.Point) = .empty;
    defer pts.deinit(gpa);
    for (flat.subs) |s| {
        pts.clearRetainingCapacity();
        for (s.pts) |q| try pts.append(gpa, .{ .x = q[0], .y = q[1] });
        var o = opts;
        o.closed = s.closed;
        const parts = [_][]const strokes.Point{pts.items};
        try strokes.stroke(gpa, &parts, px_per_unit, o, &mesh.verts, &mesh.indices);
    }
}

/// The signed area of a ring (shoelace).
fn ringArea(r: []const pathdata.P) f64 {
    var sum: f64 = 0;
    for (r, 0..) |a, i| {
        const b = r[(i + 1) % r.len];
        sum += a[0] * b[1] - b[0] * a[1];
    }
    return sum / 2;
}

/// Whether `p` is inside the ring, by the even-odd count of crossings.
fn inside(r: []const pathdata.P, p: pathdata.P) bool {
    return crossings(r[r.len - 1], r, p);
}

fn crossings(prev: pathdata.P, points: []const pathdata.P, p: pathdata.P) bool {
    var in = false;
    var b = prev;
    for (points) |a| {
        if ((a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]) in = !in;
        b = a;
    }
    return in;
}

test "ring blocks preserve crossings at the boundary of every block" {
    const gpa = std.testing.allocator;
    var blocks: std.ArrayList(RayBlock) = .empty;
    defer blocks.deinit(gpa);
    var rng = std.Random.DefaultPrng.init(58003);
    const rnd = rng.random();
    var buf: [221]pathdata.P = undefined;
    for (1..buf.len + 1) |n| {
        const points = buf[0..n];
        for (points, 0..) |*q, k| q.* = .{ @floatFromInt(rnd.uintLessThan(u32, 64)), @floatFromInt(k / 3) };
        blocks.clearRetainingCapacity();
        try RayBlock.build(gpa, &blocks, points);
        for (points) |q| {
            for ([_]pathdata.P{ q, .{ q[0] - 1, q[1] - 0.25 }, .{ 5, q[1] + 0.5 } }) |probe| {
                try std.testing.expectEqual(inside(points, probe), RayBlock.contains(blocks.items, points, probe));
            }
        }
    }
}

// ---- tests ----

test "a picture keeps its mesh until the scale changes by more than 2" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.ellipse(gpa, 0, 0, 10, 10);
    var pic: Picture = .{};
    defer pic.deinit(gpa);
    try pic.fill(gpa, &p, .{});
    try pic.stroke(gpa, &p, .{ .width_px = 2, .dasharray = &.{ 2, 1 } }, .{});
    const m1 = try pic.meshOf(gpa, 0, 1);
    const n1 = m1.indices.items.len;
    _ = try pic.meshOf(gpa, 0, 1.9);
    try testing.expectEqual(n1, pic.cmds.items[0].mesh.indices.items.len);
    _ = try pic.meshOf(gpa, 0, 8);
    try testing.expect(pic.cmds.items[0].mesh.indices.items.len > n1);
    _ = try pic.meshOf(gpa, 1, 1);
    try testing.expect(pic.cmds.items[1].mesh.indices.items.len > 0);
}

test "the transforms compose in order" {
    const m = Mat.translate(10, 0).mul(Mat.scale(2, 2));
    const q = m.apply(1, 1);
    try testing.expectEqual(@as(f64, 12), q[0]);
    try testing.expectEqual(@as(f64, 2), q[1]);
    const r = Mat.rotate(std.math.pi / 2.0).apply(1, 0);
    try testing.expectApproxEqAbs(@as(f64, 0), r[0], 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 1), r[1], 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 2), Mat.scale(2, 2).unit(), 1e-12);
}

const testing = std.testing;

test "a square fills with two triangles" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 10, 10);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectEqual(@as(usize, 6), m.indices.items.len);
    try testing.expectApproxEqAbs(@as(f64, 100), m.area(), 1e-9);
}

test "a ring inside a ring is a hole, and a ring inside the hole is an island" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 30, 30);
    try p.rect(gpa, 5, 5, 20, 20);
    try p.rect(gpa, 10, 10, 10, 10);
    try p.rect(gpa, 40, 0, 10, 10);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectApproxEqAbs(@as(f64, 900 - 400 + 100 + 100), m.area(), 1e-6);
}

test "an ellipse fills to its area within the tolerance" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.ellipse(gpa, 50, 50, 40, 20);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.1, &m);
    const want = std.math.pi * 40 * 20;
    try testing.expect(@abs(m.area() - want) / want < 0.01);
}

test "a curve fills between its chord and the curve" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    // A quadratic with its control point at the apex of the triangle:
    // the area under it is 2/3 of the triangle.
    try p.moveTo(gpa, 0, 0);
    try p.quadTo(gpa, 50, 100, 100, 0);
    try p.close(gpa);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.05, &m);
    try testing.expect(@abs(m.area() - 2.0 / 3.0 * 5000) < 20);
}

test "a path with fewer than 3 points fills nothing" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 10, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectEqual(@as(usize, 0), m.indices.items.len);
}

test "a stroke covers its width along its length, and a square cap adds half the width at each end" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10 }, &m);
    try testing.expectApproxEqAbs(@as(f64, 1000), m.area(), 1e-3);
    m.clear();
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10, .cap = .square }, &m);
    try testing.expectApproxEqAbs(@as(f64, 1100), m.area(), 1e-3);
}

test "the dashes of a stroke are in multiples of its width" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    // Dashes of 10 px and gaps of 10 px on 100 px: 5 dashes.
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10, .dasharray = &.{ 1, 1 } }, &m);
    try testing.expectApproxEqAbs(@as(f64, 500), m.area(), 1e-3);
}

test "the anchors of a stroke are on the line, and the offsets carry the width" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 8 }, &m);
    for (m.verts.items) |v| {
        try testing.expectEqual(@as(f32, 0), v.y);
        try testing.expectApproxEqAbs(@as(f32, 4), @abs(v.oy), 1e-5);
    }
}

test "a closed subpath strokes with a join at its seam and no caps" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 100, 100);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 2, .join = .miter, .cap = .square }, &m);
    // The ring of a square of 102 outside and 98 inside: 102^2 - 98^2,
    // with the joins as extra triangles over the corners.
    try testing.expect(m.area() >= 102 * 102 - 98 * 98 - 1e-3);
    try testing.expect(m.area() < 102 * 102 - 98 * 98 + 4 * 4);
}

test "a round rect fills to its area: the rect less the corners outside the arcs" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.roundRect(gpa, 0, 0, 40, 20, @splat(5));
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.01, &m);
    const want = 40 * 20 - 4 * 25 + std.math.pi * 25;
    try testing.expect(@abs(m.area() - want) < 0.5);
}

test "a picture keeps its commands in order and frees their copies" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 10, 10);
    var other: Picture = .{};
    defer other.deinit(gpa);
    var pic: Picture = .{};
    defer pic.deinit(gpa);
    try pic.rect(gpa, .{ 0, 0, 5, 5 }, .{});
    try pic.fill(gpa, &p, .{});
    try pic.push(gpa, .{ .opacity = 0.5 });
    var name = "Helvetica 12".*;
    try pic.text(gpa, 1, 2, "abc", .{ .font = &name });
    name[0] = 'X';
    try pic.pop(gpa);
    try pic.image(gpa, "photo", .{ 0, 0, 4, 4 }, .{});
    try pic.picture(gpa, .{ .name = "other" }, .identity);
    try pic.picture(gpa, .{ .ptr = &other }, .identity);
    const tags = [_]std.meta.Tag(Picture.Op){ .rect, .shape, .push, .text, .pop, .image, .picture, .picture };
    try testing.expectEqual(tags.len, pic.ops.items.len);
    for (tags, pic.ops.items) |tag, op| try testing.expectEqual(tag, std.meta.activeTag(op));
    try testing.expectEqualStrings("Helvetica 12", pic.ops.items[3].text.style.font);
    try testing.expectEqual(@as(usize, 1), pic.cmds.items.len);
    pic.clear(gpa);
    try testing.expectEqual(@as(usize, 0), pic.ops.items.len);
}

test "the bounds of a picture follow the transforms of its states and of its pictures" {
    const gpa = testing.allocator;
    var sym: Picture = .{};
    defer sym.deinit(gpa);
    try sym.rect(gpa, .{ 0, 0, 2, 2 }, .{});
    var pic: Picture = .{};
    defer pic.deinit(gpa);
    try pic.push(gpa, .{ .transform = Mat.translate(10, 20) });
    try pic.rect(gpa, .{ 0, 0, 5, 5 }, .{});
    try pic.pop(gpa);
    try pic.picture(gpa, .{ .ptr = &sym }, Mat.translate(-4, 0).mul(Mat.scale(2, 2)));
    try testing.expectEqual([4]f64{ -4, 0, 15, 25 }, pic.bounds(gpa).?);
}

fn meshArea(m: *const Mesh) f64 {
    var sum: f64 = 0;
    var i: usize = 0;
    while (i + 2 < m.indices.items.len) : (i += 3) {
        const a = m.verts.items[m.indices.items[i]];
        const b = m.verts.items[m.indices.items[i + 1]];
        const c = m.verts.items[m.indices.items[i + 2]];
        sum += @abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2;
    }
    return sum;
}

test "draw: fillIn keeps the nonzero rule and a fill and a stroke keep to their clips" {
    const gpa = testing.allocator;
    var pic: Picture = .{};
    defer pic.deinit(gpa);
    // Two squares the same way: nonzero fills the inner one too.
    var sq: Path = .{};
    defer sq.deinit(gpa);
    try sq.rect(gpa, 0, 0, 10, 10);
    try sq.rect(gpa, 3, 3, 4, 4);
    try pic.fillIn(gpa, &sq, .{}, .nonzero, 0);
    try testing.expectApproxEqAbs(@as(f64, 100), meshArea(try pic.meshOf(gpa, 0, 1)), 1e-3);
    // The clip of 0 to 5 by 0 to 5 inside the clip of 0 to 10 by 4 to 6
    // leaves 0 to 5 by 4 to 5. By even-odd the inner square is a hole,
    // which takes 3 to 5 by 4 to 5 of it: 5 - 2.
    var c1: Path = .{};
    defer c1.deinit(gpa);
    try c1.rect(gpa, 0, 4, 10, 2);
    var c2: Path = .{};
    defer c2.deinit(gpa);
    try c2.rect(gpa, 0, 0, 5, 5);
    const outer = try pic.addClip(gpa, 0, &c1, .nonzero);
    const inner = try pic.addClip(gpa, outer, &c2, .nonzero);
    try pic.fillIn(gpa, &sq, .{}, .evenodd, inner);
    try testing.expectApproxEqAbs(@as(f64, 3), meshArea(try pic.meshOf(gpa, 1, 1)), 1e-3);
    // A stroke of width 2 on y = 5, from 0 to 10, in the clip 0 to 5 by
    // 4 to 6: 5 by 2.
    var ln: Path = .{};
    defer ln.deinit(gpa);
    try ln.moveTo(gpa, 0, 5);
    try ln.lineTo(gpa, 10, 5);
    var box: Path = .{};
    defer box.deinit(gpa);
    try box.rect(gpa, 0, 4, 5, 2);
    const k = try pic.addClip(gpa, 0, &box, .nonzero);
    try pic.strokeIn(gpa, &ln, .{ .width_px = 2 }, .{}, k);
    try testing.expectApproxEqAbs(@as(f64, 10), meshArea(try pic.meshOf(gpa, 2, 1)), 0.05);
    try testing.expectError(error.BadClip, pic.fillIn(gpa, &sq, .{}, .nonzero, 9));
}

test "fillRings: an allocation failure during append preserves the old ring" {
    const check = struct {
        fn run(gpa: Allocator) !void {
            var mesh: Mesh = .{};
            defer mesh.deinit(gpa);
            const r = [_]pathdata.P{ .{ 0, 0 }, .{ 4, 0 }, .{ 4, 2 }, .{ 0, 2 } };
            try fillRings(gpa, &.{&r}, &mesh);
            const start = mesh.indices.items[0..6].*;
            fillRings(gpa, &.{&r}, &mesh) catch |err| {
                try std.testing.expectEqualSlices(u32, &start, mesh.indices.items);
                try std.testing.expectEqual(4, mesh.verts.items.len);
                return err;
            };
            try std.testing.expectEqual(8, mesh.verts.items.len);
            try std.testing.expectEqual(12, mesh.indices.items.len);
            for (start, mesh.indices.items[6..]) |i, j| try std.testing.expectEqual(i + 4, j);
        }
    };
    try std.testing.checkAllAllocationFailures(std.testing.allocator, check.run, .{});
}
