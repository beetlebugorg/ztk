//! The scene: a flat list of quads in paint order. All numbers of a quad
//! are device pixels. The Builder turns logical boxes into quads: it
//! multiplies by the scale, rounds each rectangle edge to a device pixel,
//! rounds a border width to a whole device pixel (at least 1 when the
//! width is above 0), and tracks an origin offset and a clip. A quad
//! has no pointer, so a scene can be copied or sent to another program.
//! The text dump has a fixed format with two decimals. Golden files
//! depend on it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const geom = @import("base/geom.zig");
const atlas_mod = @import("text/atlas.zig");
const shape_mod = @import("text/shape.zig");
const easing = @import("base/easing.zig");
const draw = @import("draw/draw.zig");
pub const Recording = @import("record.zig").Recording;

pub const Kind = @import("raster").Kind;
pub const Quad = @import("raster").Quad;

/// A region of a page of the atlas with its new bytes: rows of `w` bytes
/// of the coverage page, or of `w * 4` bytes of the image page (`rgba`).
/// A patch with `ext` is a part of the external image of that id, of
/// size `ext_w` by `ext_h`, in rows of `w * 4` bytes; a size of 0 frees
/// the image (`text/external.zig`). A patch with `tex` has no bytes: it
/// shows that texture of the program in place of the image, and it has one
/// use of the texture.
pub const AtlasPatch = struct {
    x: u32,
    y: u32,
    w: u32,
    h: u32,
    bytes: []const u8,
    rgba: bool = false,
    ext: u16 = 0,
    ext_w: u16 = 0,
    ext_h: u16 = 0,
    tex: ?*Texture = null,

    /// Frees the bytes and ends the use of the texture.
    pub fn deinit(p: AtlasPatch, gpa: std.mem.Allocator) void {
        gpa.free(p.bytes);
        if (p.tex) |t| t.release();
    }
};
const Texture = @import("text/external.zig").Texture;

/// The materials of the system that the CSS property `backdrop` names
/// (ztk#1073). A backend with materials shows the material under each
/// hole of the scene; the AppKit backend maps them to NSVisualEffectView.
pub const Material = enum(u8) { none, sidebar, menu, popover, titlebar, header, sheet, window, hud, tooltip, content, @"under-window", @"under-page", selection };

/// A region of the scene where the material shows: device pixels.
pub const Backdrop = struct {
    rect: [4]f32,
    clip: [4]f32,
    radii: [4]f32,
    material: Material,
};

/// A node of the scene: a group of quads that move together. `tx` and
/// `ty` are whole device pixels that move the rect and the clip of each
/// quad of the node. `clip` (x, y, w, h) then cuts the quad, in the
/// pixels of the scene. The quads of a node do not move with the nodes
/// around them. Node 0 is the root and has no change.
pub const Node = extern struct {
    tx: f32 = 0,
    ty: f32 = 0,
    /// The scale of the quads of the node before the move: a point p of
    /// a quad goes to p s + t. The sizes in device pixels of a quad (the
    /// rect, the radii, the border, a blur, the width of a stroke) scale
    /// with it. A glyph does not scale: its texels are the atlas at one
    /// size. 1 for a node that only moves.
    s: f32 = 1,
    _pad: f32 = 0,
    clip: [4]f32 = no_clip,
    /// The map of a node of `Builder.pushTransform` (`Xform`): a point
    /// after the scale and the move goes to (m0 x + m2 y + e0, m1 x +
    /// m3 y + e1). `e[2]` is 1 for a node with a map; then `clip` cuts
    /// after the map. The shaders read the same layout.
    m: [4]f32 = .{ 1, 0, 0, 1 },
    e: [4]f32 = .{ 0, 0, 0, 0 },

    pub fn mapped(n: Node) bool {
        return n.e[2] != 0;
    }

    /// A point of a mesh (`Scene.mesh_pts`: the anchor, the offset of a
    /// stroke, the end offset of a cap) under the scale and the move.
    pub fn point(n: Node, p: [6]f32) [6]f32 {
        const k = n.s;
        const q: [6]f32 = .{ p[0] * k + n.tx, p[1] * k + n.ty, p[2] * k, p[3] * k, p[4] * k, p[5] * k };
        if (!n.mapped()) return q;
        const m = n.m;
        return .{
            m[0] * q[0] + m[2] * q[1] + n.e[0], m[1] * q[0] + m[3] * q[1] + n.e[1],
            m[0] * q[2] + m[2] * q[3],          m[1] * q[2] + m[3] * q[3],
            m[0] * q[4] + m[2] * q[5],          m[1] * q[4] + m[3] * q[5],
        };
    }
};

/// The affine map of a node that turns, skews, or scales its quads
/// (`Builder.pushTransform`): a device point (x, y) of a quad goes to
/// (a x + c y + e, b x + d y + f), with `m` = a, b, c, d, e, f, after the
/// move of the node. `layer` is the node of the `pushTransform` that made
/// it: a renderer draws each run of quads of one layer as a group
/// (`cpu.zig`). The clip of the node cuts the quads after the map, in the
/// pixels of the scene.
pub const Xform = struct {
    m: [6]f32 = identity,
    layer: u16 = 0,
    /// The clip after the map, in the pixels of the scene.
    clip: [4]f32 = no_clip,

    pub const identity: [6]f32 = .{ 1, 0, 0, 1, 0, 0 };

    /// The map of `outer` after the map `inner`.
    pub fn compose(outer: [6]f32, inner: [6]f32) [6]f32 {
        const o = outer;
        const i = inner;
        return .{
            o[0] * i[0] + o[2] * i[1],
            o[1] * i[0] + o[3] * i[1],
            o[0] * i[2] + o[2] * i[3],
            o[1] * i[2] + o[3] * i[3],
            o[0] * i[4] + o[2] * i[5] + o[4],
            o[1] * i[4] + o[3] * i[5] + o[5],
        };
    }

    /// The inverse map, or null for a map with no area.
    pub fn invert(m: [6]f32) ?[6]f32 {
        const det = m[0] * m[3] - m[1] * m[2];
        if (@abs(det) < 1e-6) return null;
        const a = m[3] / det;
        const b = -m[1] / det;
        const c = -m[2] / det;
        const d = m[0] / det;
        return .{ a, b, c, d, -(a * m[4] + c * m[5]), -(b * m[4] + d * m[5]) };
    }

    pub fn apply(m: [6]f32, x: f32, y: f32) [2]f32 {
        return .{ m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5] };
    }
};

/// A clip that cuts nothing, with edges that a float32 holds exactly.
pub const no_clip: [4]f32 = .{ -1e9, -1e9, 2e9, 2e9 };

pub const Scene = struct {
    quads: std.ArrayListUnmanaged(Quad) = .empty,
    /// The node table. Empty: every quad is in node 0.
    nodes: std.ArrayListUnmanaged(Node) = .empty,
    /// The maps of the nodes (`Xform`), one for each node, or empty when
    /// no node has one. A node with `layer` 0 has none.
    xforms: std.ArrayListUnmanaged(Xform) = .empty,
    /// The holes of the scene with their materials, in paint order.
    backdrops: std.ArrayListUnmanaged(Backdrop) = .empty,
    /// The points of the triangles of the mesh quads, in device pixels:
    /// the anchor x, y, the offset x, y of a stroke, and its end offset
    /// x, y (0 for a fill; `draw.Vertex`). Three indices into them for
    /// each triangle (`Quad.mesh`).
    mesh_pts: std.ArrayListUnmanaged([6]f32) = .empty,
    mesh_idx: std.ArrayListUnmanaged(u32) = .empty,
    /// Device pixels.
    width: u32 = 0,
    height: u32 = 0,
    clear: [4]f32 = .{ 1, 1, 1, 1 },

    pub fn reset(s: *Scene, width: u32, height: u32) void {
        s.quads.clearRetainingCapacity();
        s.nodes.clearRetainingCapacity();
        s.xforms.clearRetainingCapacity();
        s.backdrops.clearRetainingCapacity();
        s.mesh_pts.clearRetainingCapacity();
        s.mesh_idx.clearRetainingCapacity();
        s.width = width;
        s.height = height;
    }

    pub fn deinit(s: *Scene, gpa: std.mem.Allocator) void {
        s.quads.deinit(gpa);
        s.nodes.deinit(gpa);
        s.xforms.deinit(gpa);
        s.backdrops.deinit(gpa);
        s.mesh_pts.deinit(gpa);
        s.mesh_idx.deinit(gpa);
    }

    /// True when a quad has a node that moves or cuts it.
    pub fn hasNodes(s: *const Scene) bool {
        for (s.quads.items) |q| if (q.node != 0 and q.node < s.nodes.items.len) return true;
        return false;
    }

    /// The map of a node, or null for a node with none.
    pub fn xformOf(s: *const Scene, node: u16) ?Xform {
        if (node == 0 or node >= s.xforms.items.len) return null;
        const x = s.xforms.items[node];
        return if (x.layer == 0) null else x;
    }

    /// True when a quad of the scene has a node with a map.
    pub fn hasXforms(s: *const Scene) bool {
        if (s.xforms.items.len == 0) return false;
        for (s.quads.items) |q| if (s.xformOf(q.node) != null) return true;
        return false;
    }

    /// The quad with its node applied: the rect and the clip move by the
    /// translation of the node, and the clip of the node cuts the clip.
    /// The node of the result is 0.
    pub fn resolve(s: *const Scene, q: Quad) Quad {
        if (q.node == 0 or q.node >= s.nodes.items.len) return q;
        const n = s.nodes.items[q.node];
        var o = q;
        o.node = 0;
        const k = n.s;
        o.rect = .{ q.rect[0] * k + n.tx, q.rect[1] * k + n.ty, q.rect[2] * k, q.rect[3] * k };
        // A clip of no_clip stays one that cuts nothing. A scaled clip
        // has its edges on whole pixels, as the builder puts a clip, so
        // the CPU and the GPU cut the same pixels.
        const qc: [4]f32 = if (k == 1) q.clip else blk: {
            const cx0 = @floor(q.clip[0] * k + 0.5);
            const cy0 = @floor(q.clip[1] * k + 0.5);
            break :blk .{ cx0, cy0, @floor((q.clip[0] + q.clip[2]) * k + 0.5) - cx0, @floor((q.clip[1] + q.clip[3]) * k + 0.5) - cy0 };
        };
        // The clip of a node with a map cuts after the map (`Xform`).
        const nc = if (s.xformOf(q.node) != null) no_clip else n.clip;
        const x0 = @max(qc[0] + n.tx, nc[0]);
        const y0 = @max(qc[1] + n.ty, nc[1]);
        const x1 = @min(qc[0] + qc[2] + n.tx, nc[0] + nc[2]);
        const y1 = @min(qc[1] + qc[3] + n.ty, nc[1] + nc[3]);
        o.clip = .{ x0, y0, @max(x1 - x0, 0), @max(y1 - y0, 0) };
        scaleSizes(&o, n);
        // The matrix of a ramp takes a device point to the paint: a point
        // of the moved quad first moves back, then scales back.
        if (q.kind == @backingInt(Kind.ramp)) {
            o.fill = .{ q.fill[0] / k, q.fill[1] / k, q.fill[2] / k, q.fill[3] / k };
            o.fill2[0] -= (q.fill[0] * n.tx + q.fill[2] * n.ty) / k;
            o.fill2[1] -= (q.fill[1] * n.tx + q.fill[3] * n.ty) / k;
        }
        // The same for the paint of a mesh (`MeshPaint` of the raster),
        // whose matrix is in radii and border[0..2].
        if (q.kind == @backingInt(Kind.mesh) and q.shape != 0) {
            o.radii = .{ q.radii[0] / k, q.radii[1] / k, q.radii[2] / k, q.radii[3] / k };
            o.border[0] -= (q.radii[0] * n.tx + q.radii[2] * n.ty) / k;
            o.border[1] -= (q.radii[1] * n.tx + q.radii[3] * n.ty) / k;
        }
        return o;
    }

    /// The sizes in device pixels of a quad, and its other points, under
    /// the scale and the move of the node N: those of each kind that
    /// `Node.s` scales.
    fn scaleSizes(o: *Quad, n: Node) void {
        const k = n.s;
        for (&o.radii) |*v| v.* *= k;
        switch (o.kind) {
            @backingInt(Kind.box), @backingInt(Kind.hole) => for (&o.border) |*v| {
                v.* *= k;
            },
            // The blur; the hole of an inset shadow (uv a rect, fill2 its
            // radii), or the center and the band of a flare.
            @backingInt(Kind.shadow) => {
                o.params[2] *= k;
                if (o.params[0] > 1.5) {
                    o.uv = .{ o.uv[0] * k + n.tx, o.uv[1] * k + n.ty, o.uv[2] * k, if (o.uv[3] < 0) o.uv[3] else o.uv[3] * k };
                } else if (o.params[0] > 0.5) {
                    o.uv = .{ o.uv[0] * k + n.tx, o.uv[1] * k + n.ty, o.uv[2] * k, o.uv[3] * k };
                    for (&o.fill2) |*v| v.* *= k;
                }
            },
            // The half width of a stroke.
            @backingInt(Kind.mesh) => o.params[2] *= k,
            else => {},
        }
    }

    /// The lists that `flattened` fills: the quads with their nodes
    /// applied, and the points of the meshes when a mesh is in a node
    /// that moves. The caller owns them and frees them with `deinit`.
    pub const Flat = struct {
        quads: std.ArrayListUnmanaged(Quad) = .empty,
        pts: std.ArrayListUnmanaged([6]f32) = .empty,

        pub fn deinit(f: *Flat, gpa: std.mem.Allocator) void {
            f.quads.deinit(gpa);
            f.pts.deinit(gpa);
        }
    };

    /// True when no pixel of the quad is inside its clip.
    fn hidden(q: *const Quad) bool {
        const pad: f32 = switch (q.kind) {
            // The edge of a mesh blends half a pixel out (meshgpu.zig).
            @backingInt(Kind.box), @backingInt(Kind.hole), @backingInt(Kind.mesh), @backingInt(Kind.ramp) => 1,
            @backingInt(Kind.shadow) => @max(q.params[2], 1) + 1,
            else => 0,
        };
        const c = q.clip;
        return c[2] <= 0 or c[3] <= 0 or q.rect[0] - pad >= c[0] + c[2] or q.rect[0] + q.rect[2] + pad <= c[0] or
            q.rect[1] - pad >= c[1] + c[3] or q.rect[1] + q.rect[3] + pad <= c[1];
    }

    /// A scene with the quads of the nodes applied, for a renderer that
    /// reads a flat list. When no quad has a node, the result shares the
    /// lists of `s`. Else it has the quads in `scratch`, without the quads
    /// that their node hides, and, when a mesh is in a node that moves,
    /// the mesh points with those of each such mesh moved. The result owns
    /// nothing: do not free it.
    pub fn flattened(s: *const Scene, gpa: std.mem.Allocator, scratch: *Flat) !Scene {
        var out = s.*;
        out.nodes = .empty;
        if (!s.hasNodes()) {
            out.xforms = .empty;
            return out;
        }
        // A quad that the clip of its node hides leaves the list: a canvas
        // keeps quads for a margin around its view.
        scratch.quads.clearRetainingCapacity();
        try scratch.quads.ensureTotalCapacity(gpa, s.quads.items.len);
        var moved_mesh = false;
        for (s.quads.items) |q| {
            var o = s.resolve(q);
            // A quad of a node with a map keeps the node: the table of
            // maps goes with the result, and the renderer maps the quad.
            if (s.xformOf(q.node) != null) {
                o.node = q.node;
            } else if (q.node != 0 and hidden(&o)) continue;
            if (q.kind == @backingInt(Kind.mesh) and q.node != 0 and q.node < s.nodes.items.len) moved_mesh = true;
            scratch.quads.appendAssumeCapacity(o);
        }
        out.quads = scratch.quads;
        if (!moved_mesh) return out;
        try scratch.pts.resize(gpa, s.mesh_pts.items.len);
        @memcpy(scratch.pts.items, s.mesh_pts.items);
        // The points of a mesh are a range of their own (`Builder.picture`):
        // move the range from its lowest index to its highest, once.
        const pts = scratch.pts.items;
        for (s.quads.items) |q| {
            if (q.kind != @backingInt(Kind.mesh) or q.node == 0 or q.node >= s.nodes.items.len) continue;
            const first: usize = q.mesh[0];
            const count: usize = q.mesh[1];
            if (count == 0 or first + count > s.mesh_idx.items.len) continue;
            const idx = s.mesh_idx.items[first..][0..count];
            const lo = std.mem.min(u32, idx);
            const hi = std.mem.max(u32, idx);
            if (hi >= pts.len) continue;
            const nd = s.nodes.items[q.node];
            for (pts[lo .. hi + 1]) |*p| p.* = nd.point(p.*);
        }
        out.mesh_pts = scratch.pts;
        return out;
    }

    /// One line for each quad, with fixed number formats.
    pub fn dump(s: *const Scene, w: *std.Io.Writer) !void {
        try w.print("scene {d}x{d} clear {s}\n", .{ s.width, s.height, hex(s.clear)[0..] });
        for (s.quads.items) |q| {
            const name = switch (@as(Kind, @fromBackingInt(@intCast(q.kind)))) {
                .box => "box",
                .shadow => "shadow",
                .glyph => "glyph",
                .image => "image",
                .ext => "ext",
                .hole => "hole",
                .mesh => "mesh",
                .ramp => "ramp",
            };
            try w.print("{s} rect {f} clip {f} radii {f} border {f} fill {s} fill2 {s} bcolor {s} params {f}", .{
                name,             N4{ .v = q.rect }, N4{ .v = q.clip },        N4{ .v = q.radii },  N4{ .v = q.border },
                hex(q.fill)[0..], hex(q.fill2)[0..], hex(q.border_color)[0..], N4{ .v = q.params },
            });
            if (q.kind == @backingInt(Kind.mesh)) {
                try w.print(" triangles {d}", .{q.mesh[1] / 3});
            } else if (q.kind >= @backingInt(Kind.glyph)) try w.print(" uv {f}", .{N4{ .v = q.uv }});
            if (q.node != 0) try w.print(" node {d}", .{q.node});
            try w.writeByte('\n');
        }
    }
};

/// Four numbers with two decimals, in parentheses.
const N4 = struct {
    v: [4]f32,

    pub fn format(n: N4, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.writeByte('(');
        for (n.v, 0..) |x, i| {
            if (i > 0) try w.writeByte(',');
            const y: f32 = if (@abs(x) < 0.005) 0 else x;
            try w.print("{d:.2}", .{y});
        }
        try w.writeByte(')');
    }
};

fn hex(c: [4]f32) [9]u8 {
    const digits = "0123456789abcdef";
    var out: [9]u8 = undefined;
    out[0] = '#';
    for (c, 0..) |x, i| {
        const v = num.byte(x * 255);
        out[1 + i * 2] = digits[v >> 4];
        out[2 + i * 2] = digits[v & 15];
    }
    return out;
}

/// What a picture needs from the app for its texts, its images, and the
/// pictures that it draws by name (`Builder.pictureWith`). A function
/// that gives null leaves its command out of the frame.
pub const PictureRes = struct {
    ctx: *anyopaque,
    atlas: *atlas_mod.Atlas,
    /// The run of `str` in the font of Tk `font`, at `scale` device
    /// pixels for each logical pixel. It stays valid for the frame.
    text: *const fn (ctx: *anyopaque, font: []const u8, str: []const u8, scale: f32) ?shape_mod.Run,
    /// The pixels of the photo `name`, for the image page of `atlas`.
    image: *const fn (ctx: *anyopaque, name: []const u8) ?ImageSrc,
    picture: *const fn (ctx: *anyopaque, name: []const u8) ?*draw.Picture,
};

/// The RGBA pixels of an image for `Builder.imageTiles`. `key` names the
/// image and its version in the image page; the pixels stay valid for the
/// frame.
pub const ImageSrc = struct { key: u64, width: u32, height: u32, rgba: []const u8 };

/// The texels on each side of a tile of an image larger than the image
/// page: 128 with its border, so a page holds 8 by 8 tiles.
pub const tile_texels = 126;

/// The most texels that the tiles of one image take in one frame: half of
/// the largest image page, so the other images of the frame have room. An
/// image with more in view is drawn at a half, a quarter, and so on of its
/// size (`Builder.tiles`).
pub const max_image_texels = atlas_mod.ImagePage.page_size * atlas_mod.ImagePage.max_rows / 2;

/// The most tiles of one image in one frame: three quarters of the largest
/// image page. The tiles at the edges of the view are whole in the page.
const max_image_tiles = 3 * (atlas_mod.ImagePage.page_size / 128) * (atlas_mod.ImagePage.max_rows / 128) / 4;

pub const BoxStyle = struct {
    fill: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 },
    fill2: ?geom.Color = null,
    /// The CSS angle: 180 is top to bottom.
    gradient_angle_deg: f32 = 180,
    /// Logical pixels: top, right, bottom, left.
    border: [4]f32 = .{ 0, 0, 0, 0 },
    border_color: geom.Color = .{ .r = 0, .g = 0, .b = 0 },
    /// top-left, top-right, bottom-right, bottom-left
    radii: [4]f32 = .{ 0, 0, 0, 0 },
    /// Smooth corners (`corner-shape: squircle`): superellipses of
    /// degree 4 with the same radii.
    smooth: bool = false,
    /// Stepped corners (`corner-shape: step`): stairs of this many
    /// logical pixels. 0 for no steps. It wins over `smooth`.
    step: f32 = 0,
    opacity: f32 = 1,
    /// A part of a gradient of more than two stops (#753): the fill
    /// shows only from offset [0] to offset [1] of the gradient line,
    /// with `fill` at [0] and `fill2` at [1]. [2] is 1 for the last
    /// part, which also shows its end.
    window: ?[3]f32 = null,
    /// True for the outline of a box, which can go past the box of the
    /// parent, as a shadow does (`Builder.wide`).
    outside: bool = false,
};

pub const Shadow = struct {
    dx: f32 = 0,
    dy: f32 = 0,
    blur: f32 = 0,
    spread: f32 = 0,
    color: geom.Color,
    inset: bool = false,
    /// The box has smooth corners (`corner-shape: squircle`).
    smooth: bool = false,
    /// The box has stepped corners of this many logical pixels.
    step: f32 = 0,
};

/// Quad.shape for smooth corners of `radii` on `rect` (device pixels):
/// 1, or 0 when a radius is half the short side, so a pill or a circle
/// stays round.
fn smoothShape(rect: [4]f32, radii: [4]f32) u16 {
    const half = @min(rect[2], rect[3]) * 0.5;
    for (radii) |rad| if (rad >= half - 0.5) return 0;
    return 1;
}

/// Quad.shape for the corners of a box: stepped when `step` (logical
/// pixels) is above 0, smooth, or round. A stepped corner has steps of
/// a whole count of device pixels, and each radius becomes a whole
/// count of steps, so the stairs fall on the pixel grid of a box with
/// whole edges.
fn cornerShape(rect: [4]f32, radii: *[4]f32, smooth: bool, step: f32, scale: f32) u16 {
    if (step > 0) {
        const s = std.math.clamp(@round(step * scale), 1, 255);
        for (radii) |*rad| rad.* = @round(rad.* / s) * s;
        return 2 | (@as(u16, @intFromFloat(s)) << 8);
    }
    if (smooth) return smoothShape(rect, radii.*);
    return 0;
}

fn colorF(c: geom.Color) [4]f32 {
    return .{
        @as(f32, @floatFromInt(c.r)) / 255,
        @as(f32, @floatFromInt(c.g)) / 255,
        @as(f32, @floatFromInt(c.b)) / 255,
        @as(f32, @floatFromInt(c.a)) / 255,
    };
}

const max_depth = 64;

pub const Builder = struct {
    gpa: std.mem.Allocator,
    scene: *Scene,
    scale: f32,
    off: geom.Point = .{},
    offs: [max_depth]geom.Point = undefined,
    n_offs: usize = 0,
    /// The clip in device pixels: x, y, w, h.
    clip: [4]f32,
    /// The clip of what a widget draws outside its box: a shadow, an
    /// outline, and a flare. It holds `clip`, and `pushWide` lets it go
    /// past the box of a parent (ztk#2578).
    wide: [4]f32,
    clips: [max_depth]Clips = undefined,
    n_clips: usize = 0,
    /// Set when a stack is too deep.
    failed: bool = false,
    /// False while the sets of an animation paint (`App.paintStops`): a
    /// quad outside the clip stays, so each set has the same quads in the
    /// same order. The clip of each quad still hides it.
    cull: bool = true,
    /// The color of each fill and stroke of a picture, in place of its
    /// own (`pictureTinted`).
    tint: ?[4]f32 = null,
    /// The window shows materials under holes (`hole`): set by the app
    /// for a backend with materials.
    materials: bool = false,
    /// The node of the quads that the builder adds, and the nodes that
    /// `pushNode` left, each with the count of quads at its start.
    node: u16 = 0,
    nodes: [max_depth]struct { node: u16, first: usize, outside: u16 } = undefined,
    /// Inside a map, the node of the quads that can go past the box of the
    /// parent (a shadow, an outline), whose clip after the map is `wide`.
    /// 0: they are in `node`, as the others.
    outside: u16 = 0,
    n_nodes: usize = 0,
    /// The clips that `pushTransform` set aside, one for each open map.
    xclips: [max_depth]Clips = undefined,
    n_xclips: usize = 0,
    /// The recording mode (`record.zig`): each call adds a command here
    /// and adds its quads as before. A call made inside another call
    /// (the commands of a picture) adds no command of its own.
    record: ?*Recording = null,
    /// The memory of the recordings, which belong to the app of the widget:
    /// a guest records with its own (`guest.zig`). Null: `gpa`.
    record_gpa: ?std.mem.Allocator = null,

    /// The device point of the offset, the origin of the commands of a
    /// recording in device pixels.
    pub fn origin(b: *const Builder) [2]f32 {
        return .{ @as(f32, @floatFromInt(b.off.x)) * b.scale, @as(f32, @floatFromInt(b.off.y)) * b.scale };
    }

    pub fn recordGpa(b: *const Builder) std.mem.Allocator {
        return b.record_gpa orelse b.gpa;
    }

    /// Adds a command to the recording, if there is one. A recording with
    /// no memory for it is broken.
    fn note(b: *Builder, op: Recording.Op) void {
        if (b.record) |r| r.add(b.recordGpa(), op) catch {
            r.broken = true;
        };
    }

    /// Marks the recording broken: a call that a replay cannot make.
    fn unrecorded(b: *Builder) void {
        if (b.record) |r| r.broken = true;
    }

    /// Takes the recording away for the calls inside a call; the caller
    /// puts it back with `defer b.record = ...`.
    fn hold(b: *Builder) ?*Recording {
        const r = b.record;
        b.record = null;
        return r;
    }

    pub const Clips = struct { clip: [4]f32, wide: [4]f32 };

    pub fn init(gpa: std.mem.Allocator, scene: *Scene, scale: f32) Builder {
        const all: [4]f32 = .{ 0, 0, @floatFromInt(scene.width), @floatFromInt(scene.height) };
        return .{
            .gpa = gpa,
            .scene = scene,
            .scale = scale,
            .clip = all,
            .wide = all,
        };
    }

    /// Moves the origin for the quads that follow. Logical pixels.
    pub fn pushOffset(b: *Builder, dx: i32, dy: i32) void {
        b.note(.{ .offset = .{ .dx = dx, .dy = dy } });
        if (b.n_offs == max_depth) {
            b.failed = true;
            return;
        }
        b.offs[b.n_offs] = b.off;
        b.n_offs += 1;
        b.off = .{ .x = b.off.x + dx, .y = b.off.y + dy };
    }

    pub fn popOffset(b: *Builder) void {
        b.note(.pop_offset);
        if (b.n_offs == 0) return;
        b.n_offs -= 1;
        b.off = b.offs[b.n_offs];
    }

    /// Opens a node: the quads that the builder adds until `popNode` are
    /// in it. `tx` and `ty` are whole device pixels, and `clip` is in the
    /// pixels of the scene, or `no_clip`. The first node of a scene makes
    /// the root (node 0). Nodes do not nest: a node inside a node keeps
    /// its own translation. Returns the index of the node. A scene has at
    /// most 65,535 nodes besides the root (`Quad.node` has 16 bits).
    pub fn pushNode(b: *Builder, tx: f32, ty: f32, clip: [4]f32) !u32 {
        b.unrecorded();
        if (b.n_nodes == max_depth) {
            b.failed = true;
            return error.NestingTooDeep;
        }
        const nodes = &b.scene.nodes;
        if (nodes.items.len > std.math.maxInt(u16)) return error.TooManyNodes;
        if (nodes.items.len == 0) try nodes.append(b.gpa, .{});
        const index: u16 = @intCast(nodes.items.len);
        try nodes.append(b.gpa, .{ .tx = tx, .ty = ty, .clip = clip });
        // A node inside a node with a map has the same map: its quads
        // move by its own translation, then the map moves them.
        if (b.scene.xformOf(b.node)) |x| try b.setXform(index, x);
        b.nodes[b.n_nodes] = .{ .node = b.node, .first = b.scene.quads.items.len, .outside = b.outside };
        b.n_nodes += 1;
        b.node = index;
        b.outside = 0;
        return index;
    }

    fn setXform(b: *Builder, index: u16, x: Xform) !void {
        const xs = &b.scene.xforms;
        if (xs.items.len <= index) try xs.appendNTimes(b.gpa, .{}, index + 1 - xs.items.len);
        xs.items[index] = x;
        // The node has the map too, for a renderer that maps the quads.
        const n = &b.scene.nodes.items[index];
        n.m = .{ x.m[0], x.m[1], x.m[2], x.m[3] };
        n.e = .{ x.m[4], x.m[5], 1, 0 };
        n.clip = x.clip;
    }

    /// Opens a map: the quads that the builder adds until `popTransform`
    /// go through the affine map M (`Xform`) in device pixels. Inside a
    /// map, M follows the outer map. The clip of the builder cuts the
    /// quads after the map; inside, the quads have no clip but their own
    /// and the clips that the content pushes. A map with no area hides
    /// the quads. A shadow and an outline have the wide clip, and all else
    /// the clip of the box: where the two differ, the map has a second
    /// node for the wide one (`outside`).
    pub fn pushTransform(b: *Builder, m: [6]f32) !void {
        if (b.n_xclips == max_depth) {
            b.failed = true;
            return error.NestingTooDeep;
        }
        const outer = b.scene.xformOf(b.node);
        const total = if (outer) |o| Xform.compose(o.m, m) else m;
        // The clip cuts after the map: the clip of an outer map stays.
        const nodes = &b.scene.nodes;
        const clip = if (outer != null) nodes.items[b.node].clip else b.clip;
        const wide = if (outer == null) b.wide else if (b.outside != 0) nodes.items[b.outside].clip else clip;
        const index: u16 = @intCast(try b.pushNode(0, 0, clip));
        try b.setXform(index, .{ .m = total, .layer = index, .clip = clip });
        if (!std.meta.eql(clip, wide)) {
            if (nodes.items.len > std.math.maxInt(u16)) return error.TooManyNodes;
            const second: u16 = @intCast(nodes.items.len);
            try nodes.append(b.gpa, .{ .clip = wide });
            try b.setXform(second, .{ .m = total, .layer = second, .clip = wide });
            b.outside = second;
        }
        b.xclips[b.n_xclips] = .{ .clip = b.clip, .wide = b.wide };
        b.n_xclips += 1;
        b.clip = no_clip;
        b.wide = no_clip;
    }

    pub fn popTransform(b: *Builder) void {
        if (b.n_xclips == 0) return;
        b.popNode();
        b.n_xclips -= 1;
        b.clip = b.xclips[b.n_xclips].clip;
        b.wide = b.xclips[b.n_xclips].wide;
    }

    /// Closes the node of the last `pushNode`. The quads added since, which
    /// no inner node has, get its index.
    pub fn popNode(b: *Builder) void {
        if (b.n_nodes == 0) return;
        b.n_nodes -= 1;
        const open = b.nodes[b.n_nodes];
        for (b.scene.quads.items[open.first..]) |*q| if (q.node == 0) {
            q.node = b.node;
        };
        b.node = open.node;
        b.outside = open.outside;
    }

    pub fn deviceRect(b: *const Builder, r: geom.Rect) [4]f32 {
        const x0 = @round(@as(f32, @floatFromInt(r.x + b.off.x)) * b.scale);
        const y0 = @round(@as(f32, @floatFromInt(r.y + b.off.y)) * b.scale);
        const x1 = @round(@as(f32, @floatFromInt(r.x + b.off.x + r.w)) * b.scale);
        const y1 = @round(@as(f32, @floatFromInt(r.y + b.off.y + r.h)) * b.scale);
        return .{ x0, y0, x1 - x0, y1 - y0 };
    }

    fn intersect(a: [4]f32, c: [4]f32) [4]f32 {
        const x0 = @max(a[0], c[0]);
        const y0 = @max(a[1], c[1]);
        const x1 = @min(a[0] + a[2], c[0] + c[2]);
        const y1 = @min(a[1] + a[3], c[1] + c[3]);
        return .{ x0, y0, @max(x1 - x0, 0), @max(y1 - y0, 0) };
    }

    /// Intersects the clip with a rectangle. Logical pixels.
    pub fn pushClip(b: *Builder, r: geom.Rect) void {
        b.note(.{ .clip = r });
        if (b.n_clips == max_depth) {
            b.failed = true;
            return;
        }
        b.clips[b.n_clips] = .{ .clip = b.clip, .wide = b.wide };
        b.n_clips += 1;
        const rect = b.deviceRect(r);
        b.clip = intersect(b.clip, rect);
        b.wide = intersect(b.wide, rect);
    }

    /// Sets the clip of the shadows and the outlines (`wide`) to a
    /// rectangle inside the clip `outer`, an earlier value of `wide`.
    /// `clip` stays. `popClip` restores the current clips.
    pub fn pushWide(b: *Builder, outer: [4]f32, r: geom.Rect) void {
        b.unrecorded();
        if (b.n_clips == max_depth) {
            b.failed = true;
            return;
        }
        b.clips[b.n_clips] = .{ .clip = b.clip, .wide = b.wide };
        b.n_clips += 1;
        b.wide = intersect(outer, b.deviceRect(r));
    }

    /// Puts both clips on one rectangle in device pixels, or in the units
    /// of a node, for content that has no widget around it (the items of a
    /// canvas). Gives the clips before, for `restoreClips`. A shadow in
    /// content that sets `clip` alone keeps the old `wide`.
    pub fn setClip(b: *Builder, rect: [4]f32) Clips {
        defer {
            b.clip = rect;
            b.wide = rect;
        }
        return .{ .clip = b.clip, .wide = b.wide };
    }

    pub fn restoreClips(b: *Builder, old: Clips) void {
        b.clip = old.clip;
        b.wide = old.wide;
    }

    pub fn popClip(b: *Builder) void {
        b.note(.pop_clip);
        if (b.n_clips == 0) return;
        b.n_clips -= 1;
        b.clip = b.clips[b.n_clips].clip;
        b.wide = b.clips[b.n_clips].wide;
    }

    fn base(b: *const Builder, kind: Kind, rect: [4]f32) Quad {
        return .{
            .rect = rect,
            .clip = b.clip,
            .radii = .{ 0, 0, 0, 0 },
            .border = .{ 0, 0, 0, 0 },
            .fill = .{ 0, 0, 0, 0 },
            .fill2 = .{ 0, 0, 0, 0 },
            .border_color = .{ 0, 0, 0, 0 },
            .uv = .{ 0, 0, 0, 0 },
            .params = .{ 0, 0, 0, 1 },
            .kind = @backingInt(kind),
        };
    }

    pub fn box(b: *Builder, r: geom.Rect, style: BoxStyle) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .box = .{ .r = r, .style = style } });
        try b.boxAt(b.deviceRect(r), style, b.scale);
    }

    /// `box` at a rect of device pixels, with `s` device pixels for each
    /// logical pixel of the borders and the radii of `style`.
    fn boxAt(b: *Builder, rect: [4]f32, style: BoxStyle, s: f32) !void {
        if (rect[2] <= 0 or rect[3] <= 0) return;
        const clip = if (style.outside) b.wide else b.clip;
        if (b.cull and (intersect(rect, clip)[2] <= 0 or intersect(rect, clip)[3] <= 0)) return;
        var q = b.base(.box, rect);
        q.clip = clip;
        if (style.outside) q.node = b.outside;
        var has_border = false;
        for (style.border, 0..) |w, i| {
            if (w > 0) {
                q.border[i] = @max(1, @round(w * s));
                has_border = true;
            }
        }
        const fill2 = style.fill2 orelse style.fill;
        const shows_fill = style.fill.a > 0 or fill2.a > 0;
        if (!shows_fill and !has_border) return;
        if (has_border and style.border_color.a == 0 and !shows_fill) return;
        for (style.radii, 0..) |rad, i| q.radii[i] = rad * s;
        q.shape = cornerShape(rect, &q.radii, style.smooth, style.step, s);
        q.fill = colorF(style.fill);
        q.fill2 = colorF(fill2);
        q.border_color = colorF(style.border_color);
        const a = style.gradient_angle_deg * std.math.pi / 180.0;
        q.params = .{ @sin(a), -@cos(a), 0, style.opacity };
        if (style.window) |w| q.uv = .{ w[0], w[1], w[2], 1 };
        try b.scene.quads.append(b.gpa, q);
    }

    /// Erases a rounded rect, so the material under the window shows
    /// there, and adds it to the backdrops of the scene. Logical pixels.
    pub fn hole(b: *Builder, r: geom.Rect, radii: [4]f32, material: Material) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .hole = .{ .r = r, .radii = radii, .material = material } });
        const rect = b.deviceRect(r);
        if (rect[2] <= 0 or rect[3] <= 0) return;
        if (b.cull and (intersect(rect, b.clip)[2] <= 0 or intersect(rect, b.clip)[3] <= 0)) return;
        var q = b.base(.hole, rect);
        for (radii, 0..) |rad, i| q.radii[i] = rad * b.scale;
        q.fill = .{ 0, 0, 0, 0 };
        q.fill2 = q.fill;
        q.params = .{ 0, 0, 0, 1 };
        try b.scene.quads.append(b.gpa, q);
        try b.scene.backdrops.append(b.gpa, .{ .rect = rect, .clip = q.clip, .radii = q.radii, .material = material });
    }

    /// An image of the image page of the atlas, stretched to `r` with a
    /// filter. `uv` is its place in the page (`Atlas.image`), in texels.
    /// Adds the commands of `pic`, with the transform `m` from its units
    /// to the logical pixels of the widget, and no texts, images, or
    /// pictures by name (`pictureWith`).
    pub fn picture(b: *Builder, pic: *draw.Picture, m: draw.Mat) !void {
        return b.pictureWith(pic, m, null);
    }

    /// Adds the commands of `pic`, with the transform `m` from its units
    /// to the logical pixels of the widget. A fill or a stroke is one
    /// quad of the kind mesh, and the width of a stroke is in logical
    /// pixels, whatever the transform. A rect, a text, and an image are
    /// quads while the transform keeps the axes: a rect gets the smaller
    /// scale of the two axes for its radii and its border, and a text
    /// needs the same scale on both. Under a rotation a rect is a mesh
    /// with round corners, a text with the same scale on both axes and
    /// no mirror is glyph quads of glyphs turned in the atlas
    /// (`textTurned`), and an image is left out of the frame. `res` gives
    /// the fonts, the photos, and the pictures by name; with none they
    /// are left out.
    pub fn pictureWith(b: *Builder, pic: *draw.Picture, m: draw.Mat, res: ?*const PictureRes) !void {
        if (b.failed) return error.NestingTooDeep;
        b.unrecorded();
        const rec = b.hold();
        defer b.record = rec;
        const clip = b.clip;
        defer b.clip = clip;
        try b.replay(pic, m, 1, res, 0);
    }

    fn replay(b: *Builder, pic: *draw.Picture, m0: draw.Mat, opacity0: f32, res: ?*const PictureRes, depth: u32) !void {
        const Saved = struct { m: draw.Mat, opacity: f32, clip: [4]f32 };
        // A push past the last slot is left out, with its pop.
        var stack: [32]Saved = undefined;
        var n: usize = 0;
        var over: usize = 0;
        var m = m0;
        var opacity = opacity0;
        for (pic.ops.items) |op| switch (op) {
            .shape => |i| try b.pictureShape(pic, i, m, opacity),
            .rect => |r| try b.pictureRect(r.r, r.style, m, opacity),
            .text => |tx| if (res) |rs| try b.pictureText(rs, tx.x, tx.y, tx.str, tx.style, m, opacity),
            .image => |im| if (res) |rs| try b.pictureImage(rs, im.name, im.r, im.style, m, opacity),
            .glyph => |g| try b.pictureGlyph(pic, g, m, opacity, res),
            .text_path => {},
            .picture => |pp| if (depth < draw.Picture.max_depth) {
                const other: *draw.Picture = switch (pp.ref) {
                    .ptr => |p| p,
                    .name => |name| (if (res) |rs| rs.picture(rs.ctx, name) else null) orelse continue,
                };
                try b.replay(other, m.mul(pp.m), opacity, res, depth + 1);
            },
            .push => |st| {
                if (n == stack.len) {
                    over += 1;
                    continue;
                }
                stack[n] = .{ .m = m, .opacity = opacity, .clip = b.clip };
                n += 1;
                if (st.clip) |c| b.clip = intersect(b.clip, b.pictureBox(m, c));
                m = m.mul(st.transform);
                opacity *= st.opacity;
            },
            .pop => {
                if (over > 0) {
                    over -= 1;
                } else if (n > 0) {
                    n -= 1;
                    m = stack[n].m;
                    opacity = stack[n].opacity;
                    b.clip = stack[n].clip;
                }
            },
        };
        if (n > 0) b.clip = stack[0].clip;
    }

    /// A point of a picture in device pixels.
    fn picturePoint(b: *const Builder, m: draw.Mat, x: f64, y: f64) [2]f32 {
        const a = m.apply(x, y);
        const sc: f64 = b.scale;
        return .{ @floatCast((a[0] + @as(f64, @floatFromInt(b.off.x))) * sc), @floatCast((a[1] + @as(f64, @floatFromInt(b.off.y))) * sc) };
    }

    /// The box in device pixels around the rect `r` (x, y, width, height)
    /// of a picture.
    fn pictureBox(b: *const Builder, m: draw.Mat, r: [4]f64) [4]f32 {
        var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
        var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
        const xs = [2]f64{ r[0], r[0] + r[2] };
        const ys = [2]f64{ r[1], r[1] + r[3] };
        for (xs) |x| for (ys) |y| {
            const p = b.picturePoint(m, x, y);
            lo = .{ @min(lo[0], p[0]), @min(lo[1], p[1]) };
            hi = .{ @max(hi[0], p[0]), @max(hi[1], p[1]) };
        };
        return .{ lo[0], lo[1], hi[0] - lo[0], hi[1] - lo[1] };
    }

    /// Whether `m` keeps the axes, with a positive scale on each.
    fn keepsAxes(m: draw.Mat) bool {
        return m.b == 0 and m.c == 0 and m.a > 0 and m.d > 0;
    }

    fn color8(c: [4]f32, opacity: f32) geom.Color {
        const k = struct {
            fn byte(v: f32) u8 {
                return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
            }
        };
        return .{ .r = k.byte(c[0]), .g = k.byte(c[1]), .b = k.byte(c[2]), .a = k.byte(c[3] * opacity) };
    }

    fn pictureShape(b: *Builder, pic: *draw.Picture, i: usize, m: draw.Mat, opacity: f32) !void {
        const cmd = pic.cmds.items[i];
        const mesh = try pic.meshOf(b.gpa, i, m.unit() * b.scale);
        const hw: f64 = if (cmd.op == .stroke) cmd.stroke.width_px * 0.5 else 0;
        try b.pictureMesh(mesh, m, b.tint orelse cmd.paint.color, cmd.paint.opacity * opacity, hw);
    }

    /// A picture with each fill and stroke in `color`: an icon in the
    /// color of the text of its widget (`icon.zig`).
    pub fn pictureTinted(b: *Builder, pic: *draw.Picture, m: draw.Mat, color: [4]f32, opacity: f32) !void {
        if (b.failed) return error.NestingTooDeep;
        b.unrecorded();
        const rec = b.hold();
        defer b.record = rec;
        const clip = b.clip;
        defer b.clip = clip;
        const tint = b.tint;
        defer b.tint = tint;
        b.tint = color;
        try b.replay(pic, m, opacity, null, 0);
    }

    /// The hash of the device points and the indices of a mesh quad, for
    /// the damage. One pass over all bytes: a hash of each byte cost more
    /// than the rest of the mesh.
    pub fn meshHash(pts: []const [6]f32, idx: []const u32) u32 {
        const h = std.hash.Wyhash.hash(std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(pts)), std.mem.sliceAsBytes(idx));
        return @truncate(h ^ (h >> 32));
    }

    /// One quad of the kind mesh for `mesh` with the transform `m`. `hw`
    /// is the half width of a stroke in logical pixels, or 0 for a fill.
    fn pictureMesh(b: *Builder, mesh: *const draw.Mesh, m: draw.Mat, color: [4]f32, opacity: f32, hw: f64) !void {
        if (mesh.indices.items.len == 0) return;
        const ox: f64 = @floatFromInt(b.off.x);
        const oy: f64 = @floatFromInt(b.off.y);
        const sc: f64 = b.scale;
        const first_pt = b.scene.mesh_pts.items.len;
        var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
        var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
        try b.scene.mesh_pts.ensureUnusedCapacity(b.gpa, mesh.verts.items.len);
        for (mesh.verts.items) |v| {
            const a = m.apply(v.x, v.y);
            const p: [6]f32 = .{ @floatCast((a[0] + ox) * sc), @floatCast((a[1] + oy) * sc), @floatCast(v.ox * sc), @floatCast(v.oy * sc), @floatCast(v.ex * sc), @floatCast(v.ey * sc) };
            lo = .{ @min(lo[0], p[0] + p[2] + p[4]), @min(lo[1], p[1] + p[3] + p[5]) };
            hi = .{ @max(hi[0], p[0] + p[2] + p[4]), @max(hi[1], p[1] + p[3] + p[5]) };
            b.scene.mesh_pts.appendAssumeCapacity(p);
        }
        const rect: [4]f32 = .{ lo[0], lo[1], hi[0] - lo[0], hi[1] - lo[1] };
        const vis = intersect(rect, b.clip);
        if (!(std.math.isFinite(rect[2]) and std.math.isFinite(rect[3])) or (b.cull and (vis[2] <= 0 or vis[3] <= 0))) {
            b.scene.mesh_pts.shrinkRetainingCapacity(first_pt);
            return;
        }
        const first_idx = b.scene.mesh_idx.items.len;
        try b.scene.mesh_idx.ensureUnusedCapacity(b.gpa, mesh.indices.items.len);
        const base_pt: u32 = @intCast(first_pt);
        for (b.scene.mesh_idx.addManyAsSliceAssumeCapacity(mesh.indices.items.len), mesh.indices.items) |*d, k| d.* = base_pt + k;
        var q = b.base(.mesh, rect);
        q.fill = color;
        q.fill2 = color;
        q.params[3] = opacity;
        // The half width of a stroke in device pixels; 0 for a fill.
        q.params[2] = @floatCast(hw * sc);
        q.uv[0] = @bitCast(meshHash(b.scene.mesh_pts.items[first_pt..], mesh.indices.items));
        q.mesh = .{ @intCast(first_idx), @intCast(mesh.indices.items.len) };
        try b.scene.quads.append(b.gpa, q);
    }

    /// The largest glyph of a picture in the atlas, in device pixels.
    pub const max_atlas_glyph = 200;

    /// A glyph of a picture: one glyph quad of its image in the atlas,
    /// when the transform keeps the axes with the same scale on both and
    /// the size is at most `max_atlas_glyph`, else one quad of the kind
    /// mesh of its outline. The image has a size in quarter pixels and
    /// an x offset in quarter pixels, as the glyphs of a text.
    fn pictureGlyph(b: *Builder, pic: *draw.Picture, g: anytype, m: draw.Mat, opacity: f32, res: ?*const PictureRes) !void {
        const shape = &pic.glyphs.items[g.glyph];
        const gm = m.mul(draw.Picture.glyphMat(g));
        const color = b.tint orelse g.paint.color;
        const alpha = g.paint.opacity * opacity;
        const sc: f64 = b.scale;
        const size = gm.a * sc;
        const level = gm.b == 0 and gm.c == 0 and gm.a > 0 and @abs(gm.d - gm.a) <= gm.a * 1e-6;
        if (res) |rs| if (level and size <= max_atlas_glyph and size > 0) {
            if (color[3] * alpha <= 0) return;
            const ox = (gm.e + @as(f64, @floatFromInt(b.off.x))) * sc;
            const oy = (gm.f + @as(f64, @floatFromInt(b.off.y))) * sc;
            const q4 = num.pxRound(ox * 4);
            const whole: i32 = @divFloor(q4, 4);
            const sub: u2 = @intCast(@mod(q4, 4));
            const size4: u32 = @intFromFloat(@max(@round(size * 4), 1));
            const ag = rs.atlas.getOutline(shape.id, size4, sub, shape.pts, shape.ends) catch |e| switch (e) {
                error.GlyphTooLarge => return,
                error.AtlasFull => {
                    rs.atlas.dropped +%= 1;
                    return;
                },
                else => return e,
            };
            if (ag.w == 0 or ag.h == 0) return;
            const rect = [4]f32{ @as(f32, @floatFromInt(whole)) + ag.left, @as(f32, @floatFromInt(num.pxRound(oy))) + ag.top, ag.w, ag.h };
            const vis = intersect(rect, b.clip);
            if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
            var q = b.base(.glyph, rect);
            q.fill = .{ color[0], color[1], color[2], color[3] * alpha };
            q.fill2 = q.fill;
            q.uv = ag.uv;
            try b.scene.quads.append(b.gpa, q);
            return;
        };
        const mesh = try pic.glyphMesh(b.gpa, g.glyph, gm.unit() * sc);
        try b.pictureMesh(mesh, gm, color, alpha, 0);
    }

    fn pictureRect(b: *Builder, r: [4]f64, st: draw.RectStyle, m: draw.Mat, opacity: f32) !void {
        if (!(r[2] > 0 and r[3] > 0)) return;
        if (keepsAxes(m)) {
            const k: f32 = @floatCast(@min(m.a, m.d));
            try b.boxAt(b.pictureBox(m, r), .{
                .fill = color8(st.color, 1),
                .border = @splat(st.border_width),
                .border_color = color8(st.border_color, 1),
                .radii = st.radii,
                .smooth = st.smooth,
                .opacity = st.opacity * opacity,
            }, b.scale * k);
            return;
        }
        // A turned rect: a mesh of its fill, and a stroke of its border
        // on the middle line of the border.
        var p: draw.Path = .{};
        defer p.deinit(b.gpa);
        var mesh: draw.Mesh = .{};
        defer mesh.deinit(b.gpa);
        const tol = 0.25 / @max(m.unit() * b.scale, 1e-6);
        var radii: [4]f64 = undefined;
        for (st.radii, &radii) |a, *o| o.* = a;
        try p.roundRect(b.gpa, r[0], r[1], r[2], r[3], radii);
        try draw.fill(b.gpa, &p, tol, &mesh);
        try b.pictureMesh(&mesh, m, st.color, st.opacity * opacity, 0);
        const bw: f64 = st.border_width;
        if (bw > 0 and st.border_color[3] > 0) {
            p.segs.clearRetainingCapacity();
            mesh.clear();
            const h = @min(bw, @min(r[2], r[3]) / 2) / 2;
            for (st.radii, &radii) |a, *o| o.* = @max(a - h, 0);
            try p.roundRect(b.gpa, r[0] + h, r[1] + h, r[2] - 2 * h, r[3] - 2 * h, radii);
            const wpx = 2 * h * m.unit();
            try draw.stroke(b.gpa, &p, tol, m.unit() * b.scale, .{ .width_px = @floatCast(wpx), .join = .round }, &mesh);
            try b.pictureMesh(&mesh, m, st.border_color, st.opacity * opacity, wpx / 2);
        }
    }

    fn pictureText(b: *Builder, rs: *const PictureRes, x: f64, y: f64, str: []const u8, st: draw.TextStyle, m: draw.Mat, opacity: f32) !void {
        if (str.len == 0) return;
        const p = b.picturePoint(m, x, y);
        const color = color8(st.color, st.opacity * opacity);
        if (keepsAxes(m) and m.a == m.d) {
            var run = rs.text(rs.ctx, st.font, str, b.scale * @as(f32, @floatCast(m.a))) orelse return;
            return b.textAt(rs.atlas, &run, p[0], @round(p[1]), color);
        }
        // A turn with the same scale on both axes and no mirror: glyph
        // quads turned in the atlas. Another transform leaves it out.
        const k = @sqrt(m.a * m.a + m.b * m.b);
        if (!(k > 0) or @abs(m.d - m.a) > 1e-9 * k or @abs(m.c + m.b) > 1e-9 * k) return;
        var run = rs.text(rs.ctx, st.font, str, b.scale * @as(f32, @floatCast(k))) orelse return;
        _ = try b.textTurned(rs.atlas, &run, p[0], p[1], turnOf(m.a, m.b), color);
    }

    fn pictureImage(b: *Builder, rs: *const PictureRes, name: []const u8, r: [4]f64, st: draw.ImageStyle, m: draw.Mat, opacity: f32) !void {
        if (!keepsAxes(m) or !(r[2] > 0 and r[3] > 0)) return;
        const rect = b.pictureBox(m, r);
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
        const src = rs.image(rs.ctx, name) orelse return;
        const refused = rs.atlas.images.refused;
        const done = try b.imageTiles(rs.atlas, src, rect, st.opacity * opacity, st.nearest);
        if (!done and rs.atlas.images.refused != refused) rs.atlas.images_dropped +%= 1;
    }

    /// Adds an image stretched to `rect` in device pixels. An image that
    /// the image page holds is one image quad. A larger image is tiles of
    /// `tile_texels`, each an image quad with its own place in the page,
    /// for the tiles in the clip only. With more than `max_image_texels` in
    /// the clip, the tiles have the image at a half of its size, or a
    /// quarter, and so on. False, with no quad, when the page has no room
    /// for one of them.
    pub fn imageTiles(b: *Builder, atlas: *atlas_mod.Atlas, src: ImageSrc, rect: [4]f32, opacity: f32, nearest: bool) !bool {
        if (b.failed) return error.NestingTooDeep;
        const rec = b.hold();
        defer b.record = rec;
        const done = try b.tiles(atlas, src, rect, opacity, nearest);
        // A false call adds no quad, and the caller draws in its place.
        if (done) if (rec) |r| r.add(b.gpa, .{ .image_tiles = .{ .src = src, .rect = rect, .opacity = opacity, .nearest = nearest, .origin = b.origin() } }) catch {
            r.broken = true;
        };
        return done;
    }

    fn tiles(b: *Builder, atlas: *atlas_mod.Atlas, src: ImageSrc, rect: [4]f32, opacity: f32, nearest: bool) !bool {
        if (src.width == 0 or src.height == 0 or !(rect[2] > 0 and rect[3] > 0)) return true;
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return true;
        const page = atlas_mod.Atlas.page_size;
        if (src.width + 2 <= page and src.height + 2 <= page) {
            const uv = (try atlas.image(src.key, src.width, src.height, src.rgba)) orelse return false;
            try b.scene.quads.append(b.gpa, b.imageQuad(rect, uv, opacity, nearest, atlas.imageSolid(src.key)));
            return true;
        }
        const area = if (b.cull) vis else rect;
        const first = b.scene.quads.items.len;
        var level: u5 = 0;
        const g = while (true) : (level += 1) {
            const g = TileGrid.of(src, rect, area, level);
            if (g.fits(area)) break g;
        };
        // A texel that covers more than one device pixel loses detail that
        // the screen could show.
        if (level > 0 and @max(g.sx, g.sy) > 1.001) atlas.images_reduced +%= 1;
        var ty = g.y0;
        while (ty < g.y1) : (ty += 1) {
            var tx = g.x0;
            while (tx < g.x1) : (tx += 1) {
                const part = [4]u32{ tx * tile_texels, ty * tile_texels, @min(tile_texels, g.w - tx * tile_texels), @min(tile_texels, g.h - ty * tile_texels) };
                const key = if (level == 0) std.hash.Wyhash.hash(src.key, std.mem.asBytes(&[2]u32{ tx, ty })) else std.hash.Wyhash.hash(src.key, std.mem.asBytes(&[3]u32{ tx, ty, level }));
                const uv = atlas.imageAt(key) orelse (try placeTile(atlas, key, src, part, level)) orelse {
                    b.scene.quads.shrinkRetainingCapacity(first);
                    return false;
                };
                // An edge between two tiles is at a whole device pixel, so
                // each pixel is in one tile on each renderer. The place in
                // the page moves with it: a pixel reads the texels of the
                // whole image at its center.
                const x0 = tileEdge(rect[0], rect[2], g.sx, part[0], g.w);
                const x1 = tileEdge(rect[0], rect[2], g.sx, part[0] + part[2], g.w);
                const y0 = tileEdge(rect[1], rect[3], g.sy, part[1], g.h);
                const y1 = tileEdge(rect[1], rect[3], g.sy, part[1] + part[3], g.h);
                if (!(x1 > x0 and y1 > y0)) continue;
                const du = (x0 - rect[0]) / g.sx - @as(f32, @floatFromInt(part[0]));
                const dv = (y0 - rect[1]) / g.sy - @as(f32, @floatFromInt(part[1]));
                const tuv = [4]f32{ uv[0] + du, uv[1] + dv, (x1 - x0) / g.sx, (y1 - y0) / g.sy };
                try b.scene.quads.append(b.gpa, b.imageQuad(.{ x0, y0, x1 - x0, y1 - y0 }, tuv, opacity, nearest, atlas.imageSolid(key)));
            }
        }
        return true;
    }

    /// The tiles of an image at 1 / 2^level of its size.
    const TileGrid = struct {
        /// The size of the image at this level, in texels.
        w: u32,
        h: u32,
        /// The device pixels of one texel.
        sx: f32,
        sy: f32,
        /// The tiles in view.
        x0: u32,
        x1: u32,
        y0: u32,
        y1: u32,

        fn of(src: ImageSrc, rect: [4]f32, area: [4]f32, level: u5) TileGrid {
            const w = levelSize(src.width, level);
            const h = levelSize(src.height, level);
            // The last texel of a side that is no multiple of 2^level
            // covers less of the image.
            const n: f32 = @floatFromInt(@as(u32, 1) << level);
            const sx = rect[2] * n / @as(f32, @floatFromInt(src.width));
            const sy = rect[3] * n / @as(f32, @floatFromInt(src.height));
            const nx = (w + tile_texels - 1) / tile_texels;
            const ny = (h + tile_texels - 1) / tile_texels;
            return .{
                .w = w,
                .h = h,
                .sx = sx,
                .sy = sy,
                .x0 = tileOf((area[0] - rect[0]) / sx, nx),
                .x1 = @min(tileOf((area[0] + area[2] - rect[0]) / sx, nx) + 1, nx),
                .y0 = tileOf((area[1] - rect[1]) / sy, ny),
                .y1 = @min(tileOf((area[1] + area[3] - rect[1]) / sy, ny) + 1, ny),
            };
        }

        /// 1 when one frame can have the texels in `area`. The place of the
        /// image in the view changes nothing here, so an image does not
        /// change its level while it scrolls.
        fn fits(g: TileGrid, area: [4]f32) bool {
            const w = inView(area[2] / g.sx, g.w);
            const h = inView(area[3] / g.sy, g.h);
            return @as(u64, w) * h <= max_image_texels and
                @as(u64, tilesFor(w, g.w)) * tilesFor(h, g.h) <= max_image_tiles;
        }

        fn inView(n: f32, side: u32) u32 {
            return @intFromFloat(@min(@ceil(@max(n - 0.01, 1)), @as(f32, @floatFromInt(side))));
        }

        /// The most tiles that `n` texels of a side can touch.
        fn tilesFor(n: u32, side: u32) u32 {
            return @min(n / tile_texels + 2, (side + tile_texels - 1) / tile_texels);
        }
    };

    fn levelSize(n: u32, level: u5) u32 {
        return ((n - 1) >> level) + 1;
    }

    /// Puts one tile in the image page: `part` of the image at the level.
    fn placeTile(atlas: *atlas_mod.Atlas, key: u64, src: ImageSrc, part: [4]u32, level: u5) !?[4]f32 {
        if (level == 0) return atlas.imagePart(key, src.width, src.height, src.rgba, part);
        if (src.rgba.len < @as(usize, src.width) * src.height * 4) return null;
        // The tile with its border of one texel, from the image around it.
        const side = tile_texels + 2;
        var px: [side * side * 4]u8 = undefined;
        const last_x: i64 = levelSize(src.width, level) - 1;
        const last_y: i64 = levelSize(src.height, level) - 1;
        const w = part[2] + 2;
        const h = part[3] + 2;
        for (0..h) |y| for (0..w) |x| {
            const lx: u32 = @intCast(std.math.clamp(@as(i64, part[0]) + @as(i64, @intCast(x)) - 1, 0, last_x));
            const ly: u32 = @intCast(std.math.clamp(@as(i64, part[1]) + @as(i64, @intCast(y)) - 1, 0, last_y));
            px[(y * w + x) * 4 ..][0..4].* = meanTexel(src, lx, ly, level);
        };
        return atlas.imagePart(key, w, h, px[0 .. @as(usize, w) * h * 4], .{ 1, 1, part[2], part[3] });
    }

    /// The mean of the texels that a texel of the level covers, each color
    /// by its alpha, so a clear texel gives no color.
    fn meanTexel(src: ImageSrc, lx: u32, ly: u32, level: u5) [4]u8 {
        const x0 = lx << level;
        const y0 = ly << level;
        const x1 = @min(x0 + (@as(u32, 1) << level), src.width);
        const y1 = @min(y0 + (@as(u32, 1) << level), src.height);
        var sum: [4]u64 = @splat(0);
        for (y0..y1) |y| for (x0..x1) |x| {
            const p = src.rgba[(y * src.width + x) * 4 ..][0..4];
            for (0..3) |k| sum[k] += @as(u64, p[k]) * p[3];
            sum[3] += p[3];
        };
        const n = @as(u64, x1 - x0) * (y1 - y0);
        if (sum[3] == 0) return @splat(0);
        var out: [4]u8 = undefined;
        for (0..3) |k| out[k] = @intCast((sum[k] + sum[3] / 2) / sum[3]);
        out[3] = @intCast((sum[3] + n / 2) / n);
        return out;
    }

    /// The device position of the texel edge `texel` of an image at
    /// `pos` with the size `size` and `scale` device pixels for each
    /// texel: the edges of the image as they are, an edge inside it at
    /// the nearest whole pixel.
    fn tileEdge(pos: f32, size: f32, scale: f32, texel: u32, n: u32) f32 {
        if (texel == 0) return pos;
        if (texel >= n) return pos + size;
        return @round(pos + @as(f32, @floatFromInt(texel)) * scale);
    }

    /// The tile of a texel position, 0 to n - 1.
    fn tileOf(texel: f32, n: u32) u32 {
        if (!(texel > 0)) return 0;
        const k: u32 = @intFromFloat(@min(@floor(texel / tile_texels), @as(f32, @floatFromInt(n - 1))));
        return k;
    }

    fn imageQuad(b: *Builder, rect: [4]f32, uv: [4]f32, opacity: f32, nearest: bool, solid: bool) Quad {
        var q = b.base(.image, rect);
        q.uv = uv;
        q.params[0] = if (nearest) 1 else 0;
        q.params[3] = opacity;
        q.mesh[1] = @intFromBool(solid);
        return q;
    }

    /// Adds a mesh whose points are in device pixels already (the canvas
    /// maps its items to device pixels itself), as one quad of the kind
    /// mesh. `hw` is the half width of a stroke in device pixels, or 0
    /// for a fill. `clip` is the clip of the quad in device pixels.
    pub fn meshDevice(b: *Builder, mesh: *const draw.Mesh, color: [4]f32, opacity: f32, hw: f32, clip: [4]f32) !void {
        if (b.failed) return error.NestingTooDeep;
        if (b.record) |r| {
            const spans = r.mesh(b.recordGpa(), mesh) catch blk: {
                r.broken = true;
                break :blk null;
            };
            if (spans) |sp| b.note(.{ .mesh = .{ .verts = sp[0], .indices = sp[1], .color = color, .opacity = opacity, .hw = hw, .clip = clip, .origin = b.origin() } });
        }
        if (mesh.indices.items.len == 0) return;
        const first_pt = b.scene.mesh_pts.items.len;
        var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
        var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
        try b.scene.mesh_pts.ensureUnusedCapacity(b.gpa, mesh.verts.items.len);
        for (mesh.verts.items) |v| {
            const p: [6]f32 = .{ v.x, v.y, v.ox, v.oy, v.ex, v.ey };
            lo = .{ @min(lo[0], p[0] + p[2] + p[4]), @min(lo[1], p[1] + p[3] + p[5]) };
            hi = .{ @max(hi[0], p[0] + p[2] + p[4]), @max(hi[1], p[1] + p[3] + p[5]) };
            b.scene.mesh_pts.appendAssumeCapacity(p);
        }
        const rect: [4]f32 = .{ lo[0], lo[1], hi[0] - lo[0], hi[1] - lo[1] };
        const vis = intersect(rect, clip);
        if (!(std.math.isFinite(rect[2]) and std.math.isFinite(rect[3])) or (b.cull and (vis[2] <= 0 or vis[3] <= 0))) {
            b.scene.mesh_pts.shrinkRetainingCapacity(first_pt);
            return;
        }
        const first_idx = b.scene.mesh_idx.items.len;
        try b.scene.mesh_idx.ensureUnusedCapacity(b.gpa, mesh.indices.items.len);
        const base_pt: u32 = @intCast(first_pt);
        for (b.scene.mesh_idx.addManyAsSliceAssumeCapacity(mesh.indices.items.len), mesh.indices.items) |*d, k| d.* = base_pt + k;
        var q = b.base(.mesh, rect);
        q.clip = clip;
        q.fill = color;
        q.fill2 = color;
        q.params[3] = opacity;
        q.params[2] = hw;
        q.uv[0] = @bitCast(meshHash(b.scene.mesh_pts.items[first_pt..], mesh.indices.items));
        q.mesh = .{ @intCast(first_idx), @intCast(mesh.indices.items.len) };
        try b.scene.quads.append(b.gpa, q);
    }

    /// The paint of a mesh quad (`MeshPaint` of the raster): the fields
    /// that it sets, as `meshColor` of render/raster/raster.zig reads them.
    pub const MeshPaintFields = struct {
        kind: u16,
        radii: [4]f32,
        border: [4]f32,
        border_color: [4]f32,
        /// uv[1], uv[2], and uv[3]; uv[0] is the hash of the mesh.
        uv: [3]f32 = .{ 0, 0, 0 },
        /// params[0] and params[1].
        focus: [2]f32 = .{ 0, 0 },
        /// The color that multiplies the paint, straight alpha.
        color: [4]f32 = .{ 1, 1, 1, 1 },
    };

    /// A fill of device points with a paint: a ramp or a tile of the image page.
    pub fn meshPaint(b: *Builder, mesh: *const draw.Mesh, paint: MeshPaintFields, opacity: f32, clip: [4]f32) !void {
        b.unrecorded();
        const rec = b.hold();
        defer b.record = rec;
        const at = b.scene.quads.items.len;
        try b.meshDevice(mesh, paint.color, opacity, 0, clip);
        if (b.scene.quads.items.len == at) return;
        const q = &b.scene.quads.items[at];
        q.shape = paint.kind;
        q.radii = paint.radii;
        q.border = paint.border;
        q.border_color = paint.border_color;
        q.uv[1] = paint.uv[0];
        q.uv[2] = paint.uv[1];
        q.uv[3] = paint.uv[2];
        q.params[0] = paint.focus[0];
        q.params[1] = paint.focus[1];
    }

    pub fn image(b: *Builder, r: geom.Rect, uv: [4]f32, opacity: f32) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .image = .{ .r = r, .uv = uv, .opacity = opacity } });
        const rect = b.deviceRect(r);
        if (rect[2] <= 0 or rect[3] <= 0 or uv[2] <= 0 or uv[3] <= 0) return;
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
        var q = b.base(.image, rect);
        q.uv = uv;
        q.params[3] = opacity;
        try b.scene.quads.append(b.gpa, q);
    }

    /// Adds the quad of the external image `id` (`text/external.zig`) of
    /// `w` by `h` texels, stretched to `r`. The atlas has the pixels.
    pub fn external(b: *Builder, r: geom.Rect, id: u32, w: u32, h: u32, opacity: f32) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .external = .{ .r = r, .id = id, .w = w, .h = h, .opacity = opacity } });
        const rect = b.deviceRect(r);
        if (rect[2] <= 0 or rect[3] <= 0 or w == 0 or h == 0) return;
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
        var q = b.base(.ext, rect);
        q.uv = .{ 0, 0, @floatFromInt(w), @floatFromInt(h) };
        q.params[3] = opacity;
        q.mesh = .{ id, 0 };
        try b.scene.quads.append(b.gpa, q);
    }

    /// Adds the image quad of a color glyph (`text/color.zig`) at whole
    /// device pixels. A glyph with no image, or with an image that the
    /// image page cannot hold, is left out of the frame.
    fn colorGlyph(b: *Builder, atlas: *atlas_mod.Atlas, font: *const @import("text/font.zig").Font, g: shape_mod.Glyph, ox: f32, baseline: f32, alpha: u8) !void {
        const color_mod = @import("text/color.zig");
        const p = color_mod.place(font, g.id) orelse return;
        const uv = atlas.imageAt(p.key) orelse blk: {
            // A bad image draws nothing, and the atlas keeps that.
            const img = color_mod.render(b.gpa, p) catch |e| switch (e) {
                error.OutOfMemory => return e,
                else => return atlas.noImage(p.key),
            };
            defer b.gpa.free(img.pixels);
            break :blk (try atlas.image(p.key, img.width, img.height, img.pixels)) orelse {
                atlas.images_dropped +%= 1;
                return;
            };
        };
        if (uv[2] == 0) return;
        const rect = [4]f32{ @round(ox + g.x + p.x), @round(baseline + g.y + p.y), @round(p.w), @round(p.h) };
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
        var q = b.base(.image, rect);
        q.uv = uv;
        q.params[3] = @as(f32, @floatFromInt(alpha)) / 255;
        try b.scene.quads.append(b.gpa, q);
    }

    /// A ring in device pixels: the border of a rounded rect, `width`
    /// device pixels wide, with no fill. The rect can be at a fraction of a
    /// pixel, so a ring that moves moves smoothly (`lamplight.zig`).
    pub fn ring(b: *Builder, rect: [4]f32, radius: f32, width: f32, color: geom.Color) !void {
        if (b.failed) return error.NestingTooDeep;
        if (color.a == 0 or width <= 0) return;
        try b.boxAt(rect, .{ .border = @splat(width), .border_color = color, .radii = @splat(radius) }, 1);
    }

    /// A glyph in color of a text engine of the system (an emoji of the
    /// browser), as an image in the box of `colorBox`. The key of the
    /// image is the font and the glyph.
    fn systemColorGlyph(b: *Builder, atlas: *atlas_mod.Atlas, font: *const @import("text/font.zig").Font, s: @import("text/system.zig").System, f: anytype, g: shape_mod.Glyph, ox: f32, baseline: f32, alpha: u8) !void {
        const system = @import("text/system.zig");
        const em = font.size * font.scale;
        const cbox = system.colorBox(em);
        var h = std.hash.Wyhash.init(0x5c);
        h.update(std.mem.asBytes(&@intFromPtr(font)));
        h.update(std.mem.asBytes(&g.id));
        const key = h.final();
        const uv = atlas.imageAt(key) orelse blk: {
            const px = (f(s.ctx, b.gpa, font.sys_face, g.id, em) catch |e| switch (e) {
                error.OutOfMemory => return e,
                else => return,
            }) orelse return;
            defer b.gpa.free(px);
            break :blk (try atlas.image(key, cbox.w, cbox.h, px)) orelse {
                atlas.images_dropped +%= 1;
                return;
            };
        };
        const rect = [4]f32{ @round(ox + g.x) + @as(f32, @floatFromInt(cbox.left)), baseline + g.y + @as(f32, @floatFromInt(cbox.top)), @floatFromInt(cbox.w), @floatFromInt(cbox.h) };
        const vis = intersect(rect, b.clip);
        if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) return;
        var q = b.base(.image, rect);
        q.uv = uv;
        q.params[3] = @as(f32, @floatFromInt(alpha)) / 255;
        try b.scene.quads.append(b.gpa, q);
    }

    pub fn shadow(b: *Builder, r: geom.Rect, radii: [4]f32, s: Shadow) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .shadow = .{ .r = r, .radii = radii, .s = s } });
        if (s.color.a == 0) return;
        var rect = b.deviceRect(r);
        const dx = s.dx * b.scale;
        const dy = s.dy * b.scale;
        const sp = s.spread * b.scale;
        rect = .{ rect[0] + dx - sp, rect[1] + dy - sp, rect[2] + 2 * sp, rect[3] + 2 * sp };
        if (rect[2] <= 0 or rect[3] <= 0) return;
        var q = b.base(.shadow, rect);
        q.clip = b.wide;
        q.node = b.outside;
        for (radii, 0..) |rad, i| q.radii[i] = @max(0, rad * b.scale + sp);
        q.shape = cornerShape(rect, &q.radii, s.smooth, s.step, b.scale);
        q.fill = colorF(s.color);
        q.fill2 = q.fill;
        q.params = .{ 0, 0, s.blur * b.scale, 1 };
        try b.scene.quads.append(b.gpa, q);
    }

    /// An inset shadow: a shadow quad on the padding box (the rect `r`
    /// less the border `bw`, top right bottom left). The shadow falls from
    /// the edge of the padding box inward and follows its corners. The
    /// hole that stays clear is the padding box, moved by dx and dy and
    /// smaller by the spread; `uv` carries its rect and `fill2` its radii.
    /// `params[0]` is 1 for an inset shadow.
    pub fn insetShadow(b: *Builder, r: geom.Rect, radii: [4]f32, bw: [4]f32, s: Shadow) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .inset_shadow = .{ .r = r, .radii = radii, .bw = bw, .s = s } });
        const rec = b.hold();
        defer b.record = rec;
        if (s.color.a == 0) return;
        const k = b.scale;
        var rect = b.deviceRect(r);
        rect = .{ rect[0] + bw[3] * k, rect[1] + bw[0] * k, rect[2] - (bw[1] + bw[3]) * k, rect[3] - (bw[0] + bw[2]) * k };
        if (rect[2] <= 0 or rect[3] <= 0) return;
        const bmax = @max(@max(bw[0], bw[1]), @max(bw[2], bw[3])) * k;
        var q = b.base(.shadow, rect);
        for (radii, 0..) |rad, i| q.radii[i] = @max(0, rad * k - bmax);
        const sp = s.spread * k;
        q.uv = .{ rect[0] + s.dx * k + sp, rect[1] + s.dy * k + sp, @max(rect[2] - 2 * sp, 0), @max(rect[3] - 2 * sp, 0) };
        for (q.radii, 0..) |rad, i| q.fill2[i] = @max(0, rad - sp);
        q.shape = cornerShape(rect, &q.radii, s.smooth, s.step, k);
        if (q.shape & 0xff == 2) for (q.radii, 0..) |rad, i| {
            q.fill2[i] = @max(0, rad - sp);
        };
        q.fill = colorF(s.color);
        q.params = .{ 1, 0, s.blur * k, 1 };
        try b.scene.quads.append(b.gpa, q);
    }

    /// One band of a flare (`corner-flare`): the part of the rect `r`
    /// (logical px) whose distance from the center `c` is from `r0` to
    /// `r1`; `r1` < 0 has no outer end. A flare is two bands: its line and
    /// its fill. `params[0]` is 2; `uv` carries the center and the radii
    /// in device pixels.
    pub fn flareBand(b: *Builder, r: geom.Rect, c: [2]f32, r0: f32, r1: f32, color: geom.Color) !void {
        if (b.failed) return error.NestingTooDeep;
        b.note(.{ .flare = .{ .r = r, .c = c, .r0 = r0, .r1 = r1, .color = color } });
        if (color.a == 0) return;
        const k = b.scale;
        const rect = b.deviceRect(r);
        if (rect[2] <= 0 or rect[3] <= 0) return;
        var q = b.base(.shadow, rect);
        q.clip = b.wide;
        q.node = b.outside;
        q.radii = .{ 0, 0, 0, 0 };
        q.fill = colorF(color);
        q.fill2 = q.fill;
        const ox: f32 = @floatFromInt(b.off.x);
        const oy: f32 = @floatFromInt(b.off.y);
        q.uv = .{ (c[0] + ox) * k, (c[1] + oy) * k, r0 * k, if (r1 < 0) -1 else r1 * k };
        q.params = .{ 2, 0, 1, 1 };
        try b.scene.quads.append(b.gpa, q);
    }

    /// Adds one glyph quad for each glyph. x and y are the left end of the
    /// baseline in logical pixels. The position of a glyph rounds down to
    /// a quarter pixel: the whole part goes in the quad, and the rest
    /// selects the image in the atlas. The baseline rounds to a whole pixel.
    pub fn text(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, x: i32, y: i32, color: geom.Color) !void {
        return b.textLifted(atlas, run, x, y, 0, color);
    }

    /// `text` with the baseline `lift` logical pixels higher, a fraction
    /// of a pixel too: the baseline is on the nearest device pixel.
    pub fn textLifted(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, x: i32, y: i32, lift: f32, color: geom.Color) !void {
        return b.textPlaced(atlas, run, x, y, 0, lift, color);
    }

    /// `textLifted` with the run `dx` logical pixels to the right, a
    /// fraction of a pixel too: a piece of a line that starts at a
    /// fraction keeps its glyphs where the whole line has them.
    pub fn textPlaced(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, x: i32, y: i32, dx: f32, lift: f32, color: geom.Color) !void {
        if (b.failed) return error.NestingTooDeep;
        if (b.record) |r| {
            if (r.run(b.recordGpa(), run)) |rr| b.note(.{ .text = .{ .run = rr, .x = x, .y = y, .dx = dx, .lift = lift, .color = color } }) else |_| r.broken = true;
        }
        const ox = (@as(f32, @floatFromInt(x + b.off.x)) + dx) * b.scale;
        const baseline = @round((@as(f32, @floatFromInt(y + b.off.y)) - lift) * b.scale);
        try b.textAt(atlas, run, ox, baseline, color);
    }

    /// A run at (x, baseline) in device pixels, with no offset or scale
    /// of the builder: for a run laid out at a size of its own, as the
    /// text of a canvas at a zoom.
    pub fn textDevice(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, x: f32, baseline: f32, color: geom.Color) !void {
        if (b.failed) return error.NestingTooDeep;
        b.unrecorded();
        try b.textAt(atlas, run, x, baseline, color);
    }

    /// The turn of `textTurned` for a direction of the base line on the
    /// screen (y down), in steps of `Atlas.turn_steps`.
    pub fn turnOf(dx: f64, dy: f64) u16 {
        const r = std.math.atan2(-dy, dx);
        const steps: f64 = atlas_mod.Atlas.turn_steps;
        const k: i64 = @intFromFloat(@round(r / (2 * std.math.pi) * steps));
        return @intCast(@mod(k, atlas_mod.Atlas.turn_steps));
    }

    /// A run turned by `turn` (`turnOf`) about the left end of its base
    /// line at (ox, oy) in device pixels: each glyph is one glyph quad of
    /// its image turned in the atlas, at the turned place of its pen.
    /// False, with no quad, when a glyph of the run has no outline to
    /// turn: a font of the system, or a color glyph.
    pub fn textTurned(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, ox: f64, oy: f64, turn: u16, color: geom.Color) !bool {
        if (b.failed) return error.NestingTooDeep;
        const rec = b.hold();
        defer b.record = rec;
        const done = try b.turnedRun(atlas, run, ox, oy, turn, color);
        // A false call adds no quad, and the caller draws in its place.
        if (done) if (rec) |r| {
            if (r.run(b.recordGpa(), run)) |rr| r.add(b.recordGpa(), .{ .text_turned = .{ .run = rr, .ox = ox, .oy = oy, .turn = turn, .color = color, .origin = b.origin() } }) catch {
                r.broken = true;
            } else |_| r.broken = true;
        };
        return done;
    }

    fn turnedRun(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, ox: f64, oy: f64, turn: u16, color: geom.Color) !bool {
        for (run.glyphs) |g| {
            const font = glyphFont(run, g);
            if (font.system != null or font.face.hasColor()) return false;
        }
        if (color.a == 0) return true;
        const r = @as(f64, @floatFromInt(turn)) * (2 * std.math.pi / @as(f64, atlas_mod.Atlas.turn_steps));
        const dx = @cos(r);
        const dy = -@sin(r);
        for (run.glyphs) |g| {
            const font = glyphFont(run, g);
            // The pen along the base line, and g.y down from it.
            const px = ox + g.x * dx - g.y * dy;
            const py = oy + g.x * dy + g.y * dx;
            const qx: i64 = @intFromFloat(@floor(px * 4));
            const qy: i64 = @intFromFloat(@floor(py * 4));
            const ag = atlas.getTurned(font, g.id, @intCast(@mod(qx, 4)), @intCast(@mod(qy, 4)), turn) catch |e| switch (e) {
                error.GlyphTooLarge => continue,
                error.AtlasFull => {
                    atlas.dropped +%= 1;
                    continue;
                },
                else => return e,
            };
            if (ag.w == 0 or ag.h == 0) continue;
            const rect = [4]f32{ @as(f32, @floatFromInt(@divFloor(qx, 4))) + ag.left, @as(f32, @floatFromInt(@divFloor(qy, 4))) + ag.top, ag.w, ag.h };
            const vis = intersect(rect, b.clip);
            if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) continue;
            var q = b.base(.glyph, rect);
            q.fill = colorF(color);
            q.fill2 = q.fill;
            q.uv = ag.uv;
            try b.scene.quads.append(b.gpa, q);
        }
        return true;
    }

    /// The font of a glyph of a run: the font of the run, or its fallback
    /// font number `face`.
    fn glyphFont(run: *const shape_mod.Run, g: shape_mod.Glyph) *@import("text/font.zig").Font {
        var font = run.font;
        var k = g.face;
        while (k > 0) : (k -= 1) font = font.fallback orelse break;
        return font;
    }

    /// `text` with the left end of the base line at (ox, baseline) in
    /// device pixels. The base line is a whole pixel.
    fn textAt(b: *Builder, atlas: *atlas_mod.Atlas, run: *const shape_mod.Run, ox: f32, baseline: f32, color: geom.Color) !void {
        if (color.a == 0) return;
        for (run.glyphs) |g| {
            // The font of the glyph: the font of the run, or its fallback
            // font number `face`.
            var font = run.font;
            var k = g.face;
            while (k > 0) : (k -= 1) font = font.fallback orelse break;
            if (font.system == null and font.face.hasColor()) {
                try b.colorGlyph(atlas, font, g, ox, baseline, color.a);
                continue;
            }
            if (g.color) if (font.system) |s| if (s.vtable.color) |f| {
                try b.systemColorGlyph(atlas, font, s, f, g, ox, baseline, color.a);
                continue;
            };
            // A pixel font starts each glyph on a whole pixel.
            const q4 = if (font.face.pixel) 4 * num.pxRound(ox + g.x) else num.pxFloor((ox + g.x) * 4);
            const whole: i32 = @divFloor(q4, 4);
            const sub: u2 = @intCast(@mod(q4, 4));
            // A glyph that does not fit in the atlas is left out of the frame.
            const ag = atlas.get(font, g.id, sub) catch |e| switch (e) {
                error.GlyphTooLarge => continue,
                error.AtlasFull => {
                    atlas.dropped +%= 1;
                    continue;
                },
                else => return e,
            };
            if (ag.w == 0 or ag.h == 0) continue;
            const rect = [4]f32{ @as(f32, @floatFromInt(whole)) + ag.left, baseline + g.y + ag.top, ag.w, ag.h };
            const vis = intersect(rect, b.clip);
            if (b.cull and (vis[2] <= 0 or vis[3] <= 0)) continue;
            var q = b.base(.glyph, rect);
            q.fill = colorF(color);
            q.fill2 = q.fill;
            q.uv = ag.uv;
            // A subpixel glyph: three texels for each pixel.
            if (ag.lcd) q.mesh[0] = 1;
            try b.scene.quads.append(b.gpa, q);
        }
    }
};

/// The direction of the iterations of a frame animation, as in CSS.
pub const Direction = enum(u8) { normal, reverse, alternate, alternate_reverse };

/// An animation that the render thread moves: a transition, a keyframe
/// animation, an option animation of `ztk::animate`, or the move of a
/// part. The quads `first` to `first + count` of the scene take their
/// values from `stops` sets of `count` quads in `Frame.anim_quads`,
/// which start at `from`. Set k is the paint at the offset
/// `Frame.anim_offsets[offsets + k]` of the iteration. With `base`, one
/// more set follows the stops: the paint with no animation, which shows
/// before the delay with no backward fill and after the end with no
/// forward fill.
pub const FrameAnim = struct {
    first: u32,
    count: u32,
    from: u32,
    stops: u32 = 2,
    offsets: u32 = 0,
    /// The time of the start, on the clock of the UI thread.
    start_us: i64,
    delay_us: i64,
    /// The time of one iteration.
    len_us: i64,
    timing: easing.Timing,
    /// The count of iterations. 0 is no end.
    iterations: f32 = 1,
    direction: Direction = .normal,
    fill_backwards: bool = true,
    fill_forwards: bool = true,
    base: bool = false,

    pub const Sample = struct {
        /// The eased progress in the iteration, or null for the base set.
        p: ?f32,
        done: bool,
    };

    fn reversedAt(a: FrameAnim, n: u64) bool {
        return switch (a.direction) {
            .normal => false,
            .reverse => true,
            .alternate => n % 2 == 1,
            .alternate_reverse => n % 2 == 0,
        };
    }

    /// The eased progress at a time, with the iterations, the direction,
    /// and the fill.
    pub fn sample(a: FrameAnim, time_us: i64) Sample {
        const since = time_us - a.start_us - a.delay_us;
        if (since < 0) {
            if (!a.fill_backwards and a.base) return .{ .p = null, .done = false };
            return .{ .p = a.timing.eval(if (a.reversedAt(0)) 1 else 0), .done = false };
        }
        const len: f64 = @floatFromInt(@max(a.len_us, 1));
        const iters: f64 = @as(f64, @floatFromInt(since)) / len;
        const count: f64 = a.iterations;
        if (count > 0 and iters >= count) {
            if (!a.fill_forwards and a.base) return .{ .p = null, .done = true };
            const last: u64 = @intFromFloat(@max(@ceil(count) - 1, 0));
            const frac: f32 = @floatCast(count - @floor(count));
            const p: f32 = if (frac == 0) 1 else frac;
            const q = if (a.reversedAt(last)) 1 - p else p;
            // The end of a move is exact: a spring can end near 1.
            return .{ .p = if (q == 1) 1 else a.timing.eval(q), .done = true };
        }
        const n: u64 = @intFromFloat(@floor(iters));
        var p: f32 = @floatCast(iters - @floor(iters));
        if (a.reversedAt(n)) p = 1 - p;
        return .{ .p = a.timing.eval(p), .done = false };
    }

    /// The eased progress of a transition at a time.
    pub fn progress(a: FrameAnim, time_us: i64) f32 {
        return a.sample(time_us).p orelse 0;
    }

    pub fn done(a: FrameAnim, time_us: i64) bool {
        return a.sample(time_us).done;
    }
};

fn lerp4(a: [4]f32, b: [4]f32, t: f32) [4]f32 {
    var o: [4]f32 = undefined;
    for (&o, a, b) |*x, p, q| x.* = p + (q - p) * t;
    return o;
}

fn mixQuad(p: Quad, q: Quad, t: f32) Quad {
    var out = q;
    out.rect = lerp4(p.rect, q.rect, t);
    // The clip moves with a box that moves, such as an open list.
    out.clip = lerp4(p.clip, q.clip, t);
    out.radii = lerp4(p.radii, q.radii, t);
    out.border = lerp4(p.border, q.border, t);
    out.fill = lerp4(p.fill, q.fill, t);
    out.fill2 = lerp4(p.fill2, q.fill2, t);
    out.border_color = lerp4(p.border_color, q.border_color, t);
    out.params = lerp4(p.params, q.params, t);
    return out;
}

/// Writes the quads of each animation of the frame for a time. Returns
/// true when an animation still runs at that time.
pub fn applyAnims(f: *Frame, time_us: i64) bool {
    return animsInto(f, f.scene.quads.items, time_us);
}

/// As `applyAnims`, into `quads`, a copy of the quads of the scene of
/// the frame: `ztk::snapshot` draws a frame at the time of the clock and
/// leaves the frame of the render thread as it is.
pub fn animsInto(f: *const Frame, quads: []Quad, time_us: i64) bool {
    var running = false;
    const src = f.anim_quads.items;
    const offs = f.anim_offsets.items;
    for (f.anims.items) |a| {
        const sets = a.stops + @intFromBool(a.base);
        if (a.stops < 2 or a.first + a.count > quads.len or a.from + sets * a.count > src.len or a.offsets + a.stops > offs.len) continue;
        const s = a.sample(time_us);
        if (!s.done) running = true;
        const out = quads[a.first..][0..a.count];
        const p = s.p orelse {
            @memcpy(out, src[a.from + a.stops * a.count ..][0..a.count]);
            continue;
        };
        // The two stops around the progress, and the progress between them.
        const o = offs[a.offsets..][0..a.stops];
        var i: u32 = 1;
        while (i < a.stops - 1 and p > o[i]) i += 1;
        const span = o[i] - o[i - 1];
        // A spring or a curve can go past the ends, so the progress is not clamped.
        const t = if (span <= 0) 1 else (p - o[i - 1]) / span;
        const lo = src[a.from + (i - 1) * a.count ..][0..a.count];
        const hi = src[a.from + i * a.count ..][0..a.count];
        for (out, lo, hi) |*q, x, y| q.* = mixQuad(x, y, t);
    }
    return running;
}

/// A drag that the render thread moves with the pointer: the quads
/// `first` to `first + count` of the scene move along one axis by the
/// distance from `base` to the pointer, between `lo` and `hi`. A `stretch`
/// drag moves only the far edge of each quad. The distances are logical
/// pixels and `scale` turns them into device pixels. `rects` is the
/// index of the rectangles of the quads at the paint in `Frame.drag_rects`.
/// `gain` multiplies the distance: the content of a scrolled view moves
/// against its scrollbar thumb, by the ratio of the view to the track.
pub const FrameDrag = struct {
    first: u32,
    count: u32,
    rects: u32,
    axis: u1,
    stretch: bool = false,
    base: f32,
    lo: f32,
    hi: f32,
    scale: f32,
    gain: f32 = 1,
};

/// Moves the quads of each drag for a pointer position in logical pixels
/// of the window.
pub fn applyDrags(f: *Frame, px: f32, py: f32) void {
    const quads = f.scene.quads.items;
    const rects = f.drag_rects.items;
    for (f.drags.items) |d| {
        if (d.first + d.count > quads.len or d.rects + d.count > rects.len) continue;
        const ptr = if (d.axis == 0) px else py;
        const off = std.math.clamp(ptr - d.base, d.lo, d.hi) * d.gain * d.scale;
        for (quads[d.first..][0..d.count], rects[d.rects..][0..d.count]) |*q, r| {
            q.rect = r;
            if (d.stretch) q.rect[2 + @as(usize, d.axis)] = @max(r[2 + @as(usize, d.axis)] + off, 0) else q.rect[d.axis] = r[d.axis] + off;
        }
    }
}

/// All that the render thread needs for one frame. It has no pointer into
/// the widget tree or the interpreter. The patches own their bytes.
pub const Frame = struct {
    scene: Scene = .{},
    patches: std.ArrayListUnmanaged(AtlasPatch) = .empty,
    serial: u64 = 0,
    /// The transitions that the render thread moves, and their quads.
    anims: std.ArrayListUnmanaged(FrameAnim) = .empty,
    anim_quads: std.ArrayListUnmanaged(Quad) = .empty,
    anim_offsets: std.ArrayListUnmanaged(f32) = .empty,
    /// The drags that the render thread moves, and the rectangles of their quads.
    drags: std.ArrayListUnmanaged(FrameDrag) = .empty,
    drag_rects: std.ArrayListUnmanaged([4]f32) = .empty,
    /// The time of the frame on the clock of the UI thread, and the
    /// system time when the UI thread handed it over.
    time_us: i64 = 0,
    wall_us: i64 = 0,
    /// The size of the window in logical pixels that the frame was drawn
    /// for, or 0 by 0 when the frame does not say. A backend commits the
    /// window geometry of this size with the frame.
    logical_w: i32 = 0,
    logical_h: i32 = 0,
    /// The system time when the first input event that this frame shows
    /// came to the app, or 0 when no input event came since the last
    /// frame. The render thread gives the time from it to the end of the
    /// draw (`ZTK_FRAME_STATS`).
    input_us: i64 = 0,

    /// Frees the patches and clears the quads. The capacity stays.
    pub fn reset(f: *Frame, gpa: std.mem.Allocator) void {
        for (f.patches.items) |p| p.deinit(gpa);
        f.patches.clearRetainingCapacity();
        f.scene.quads.clearRetainingCapacity();
        f.scene.nodes.clearRetainingCapacity();
        f.anims.clearRetainingCapacity();
        f.anim_quads.clearRetainingCapacity();
        f.anim_offsets.clearRetainingCapacity();
        f.drags.clearRetainingCapacity();
        f.drag_rects.clearRetainingCapacity();
    }

    /// Removes the patches with a texture of the program after their draw.
    /// The frame stays in memory until a later frame uses it again, and
    /// the program waits for the end of each use of a texture.
    pub fn releaseTextures(f: *Frame) void {
        var n: usize = 0;
        for (f.patches.items) |p| {
            if (p.tex) |t| {
                t.release();
            } else {
                f.patches.items[n] = p;
                n += 1;
            }
        }
        f.patches.shrinkRetainingCapacity(n);
    }

    pub fn deinit(f: *Frame, gpa: std.mem.Allocator) void {
        for (f.patches.items) |p| p.deinit(gpa);
        f.patches.deinit(gpa);
        f.scene.deinit(gpa);
        f.anims.deinit(gpa);
        f.anim_quads.deinit(gpa);
        f.anim_offsets.deinit(gpa);
        f.drags.deinit(gpa);
        f.drag_rects.deinit(gpa);
    }
};
