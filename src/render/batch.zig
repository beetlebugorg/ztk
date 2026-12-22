//! The quads of a scene as a GPU renderer draws them: those that can change
//! a pixel, in paint order, with large boxes cut into pieces that cheap
//! pipelines fill. Each quad has the pipeline of `pipelineOf`. A renderer
//! with only the main pipeline gives `split = false`. The pieces give the
//! bytes of the main shader: the Vulkan tests compare them.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
const renderer_mod = @import("renderer.zig");
const gradband = @import("gradband.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const Node = scene_mod.Node;
const Kind = scene_mod.Kind;

pub const Batch = struct {
    gpa: std.mem.Allocator,
    /// The quads to draw, after `build`.
    kept: std.ArrayListUnmanaged(Quad) = .empty,
    occluders: std.ArrayListUnmanaged(Occluder) = .empty,
    /// The quads of the scene that `build` left out, and the boxes it sliced.
    culled: usize = 0,
    sliced: usize = 0,

    pub fn init(gpa: std.mem.Allocator) Batch {
        return .{ .gpa = gpa };
    }

    pub fn deinit(b: *Batch) void {
        b.kept.deinit(b.gpa);
        b.occluders.deinit(b.gpa);
    }

    /// What `build` may do: with `shortcuts` false, `kept` is the scene as
    /// it is. `damage`: keep only the quads that reach its boxes. `split`:
    /// cut boxes into pieces for the solid, gradient, and ramp pipelines.
    pub const Options = struct {
        shortcuts: bool = true,
        damage: ?*const renderer_mod.Damage = null,
        split: bool = true,
    };

    /// True when the quad is a box with a whole-pixel rectangle, square corners, no border, and
    /// one color. Its pixels inside the rectangle have full coverage and the pixels around it
    /// have none, so the solid pipeline draws it with the same pixels as the main one. A node
    /// moves the quad by whole pixels, so the rectangle stays whole.
    pub fn isSolid(q: *const Quad) bool {
        if (q.kind != 0 or q.uv[3] > 0) return false;
        const z: @Vector(4, f32) = @splat(0);
        const r: @Vector(4, f32) = q.rect;
        if (@reduce(.Or, r != @round(r))) return false;
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z) or @reduce(.Or, @as(@Vector(4, f32), q.border) != z)) return false;
        return @reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
    }

    /// True when the quad is an opaque box with square corners, no border,
    /// and a gradient, whose drawn area (its rectangle cut to its clip)
    /// has whole-pixel edges. Each pixel of that area is at least a half
    /// inside the rectangle, so the main shader gives it full coverage of
    /// the fill and none of a border, which is what `grad.frag` draws. A
    /// node moves the area by whole pixels, and its clip cuts at whole
    /// pixels or cuts nothing.
    pub fn isGradient(q: *const Quad) bool {
        if (q.kind != 0) return false;
        const z: @Vector(4, f32) = @splat(0);
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z) or @reduce(.Or, @as(@Vector(4, f32), q.border) != z)) return false;
        if (q.fill[3] < 1 or q.fill2[3] < 1 or q.params[3] < 1) return false;
        const x0 = @max(q.rect[0], q.clip[0]);
        const y0 = @max(q.rect[1], q.clip[1]);
        const x1 = @min(q.rect[0] + q.rect[2], q.clip[0] + q.clip[2]);
        const y1 = @min(q.rect[1] + q.rect[3], q.clip[1] + q.clip[3]);
        const e: @Vector(4, f32) = .{ x0, y0, x1, y1 };
        return @reduce(.And, e == @round(e));
    }

    /// True when the quad is a ramp with square corners whose drawn area
    /// has whole-pixel edges: each pixel has full coverage, which is what
    /// `ramp.frag` draws.
    pub fn isRampFast(q: *const Quad) bool {
        if (q.kind != @backingInt(Kind.ramp)) return false;
        const z: @Vector(4, f32) = @splat(0);
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z)) return false;
        const x0 = @max(q.rect[0], q.clip[0]);
        const y0 = @max(q.rect[1], q.clip[1]);
        const x1 = @min(q.rect[0] + q.rect[2], q.clip[0] + q.clip[2]);
        const y1 = @min(q.rect[1] + q.rect[3], q.clip[1] + q.clip[3]);
        const e: @Vector(4, f32) = .{ x0, y0, x1, y1 };
        return @reduce(.And, e == @round(e));
    }

    /// True when the node of Q has a map (CSS transform): the main
    /// pipeline draws it, and it hides no quad under it.
    pub fn mappedQuad(scene: *const Scene, q: *const Quad) bool {
        return q.node != 0 and q.node < scene.nodes.items.len and scene.nodes.items[q.node].mapped();
    }

    /// The pipeline of a quad: 1 solid, 2 gradient, 3 ramp, 0 the main one.
    pub fn pipelineOf(q: *const Quad) u2 {
        if (isSolid(q)) return 1;
        if (isGradient(q)) return 2;
        if (isRampFast(q)) return 3;
        return 0;
    }

    /// The pixels a quad touches on the target, as x0, y0, x1, y1: the
    /// rectangle with the padding of `quad.vert`, cut to the quad's clip,
    /// moved by its node, and cut to the node's clip. Empty when x1 <= x0
    /// or y1 <= y0.
    pub fn reach(q: *const Quad, nodes: []const Node) [4]f32 {
        const pad: f32 = switch (q.kind) {
            // A box and a ramp, and a mesh, whose edges blend half a pixel out (meshgpu.zig).
            @backingInt(Kind.box), @backingInt(Kind.mesh), @backingInt(Kind.ramp) => 1,
            @backingInt(Kind.shadow) => @max(q.params[2], 1) + 1,
            else => 0,
        };
        return place(q, nodes, pad);
    }

    pub fn place(q: *const Quad, nodes: []const Node, pad: f32) [4]f32 {
        var x0 = @max(q.rect[0] - pad, q.clip[0]);
        var y0 = @max(q.rect[1] - pad, q.clip[1]);
        var x1 = @min(q.rect[0] + q.rect[2] + pad, q.clip[0] + q.clip[2]);
        var y1 = @min(q.rect[1] + q.rect[3] + pad, q.clip[1] + q.clip[3]);
        if (q.node != 0 and q.node < nodes.len and nodes[q.node].mapped()) {
            // The box of the four mapped corners, cut to the clip of the node.
            const nd = nodes[q.node];
            const k = nd.s;
            var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
            var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
            for ([4][2]f32{ .{ x0, y0 }, .{ x1, y0 }, .{ x1, y1 }, .{ x0, y1 } }) |c| {
                const px = c[0] * k + nd.tx;
                const py = c[1] * k + nd.ty;
                const mx = nd.m[0] * px + nd.m[2] * py + nd.e[0];
                const my = nd.m[1] * px + nd.m[3] * py + nd.e[1];
                lo = .{ @min(lo[0], mx), @min(lo[1], my) };
                hi = .{ @max(hi[0], mx), @max(hi[1], my) };
            }
            return .{ @max(@floor(lo[0]), nd.clip[0]), @max(@floor(lo[1]), nd.clip[1]), @min(@ceil(hi[0]), nd.clip[0] + nd.clip[2]), @min(@ceil(hi[1]), nd.clip[1] + nd.clip[3]) };
        }
        if (q.node != 0 and q.node < nodes.len) {
            const nd = nodes[q.node];
            x0 = @max(x0 + nd.tx, nd.clip[0]);
            y0 = @max(y0 + nd.ty, nd.clip[1]);
            x1 = @min(x1 + nd.tx, nd.clip[0] + nd.clip[2]);
            y1 = @min(y1 + nd.ty, nd.clip[1] + nd.clip[3]);
        }
        return .{ x0, y0, x1, y1 };
    }

    /// A solid box with full alpha and opacity: every pixel of its
    /// rectangle (cut to its clips) gets its color, whatever was below.
    const Occluder = struct { index: usize, r: [4]f32 };

    /// Area in pixels from which an opaque box counts as an occluder.
    /// Small boxes hide little and would make the test longer.
    const occluder_area: f32 = 128 * 128;

    /// True when the box R (x0, y0, x1, y1) of a quad meets a box of the damage D.
    pub fn reachesDamage(r: [4]f32, d: renderer_mod.Damage) bool {
        for (d.items()) |b| {
            if (r[0] < @as(f32, @floatFromInt(b[2])) and r[2] > @as(f32, @floatFromInt(b[0])) and
                r[1] < @as(f32, @floatFromInt(b[3])) and r[3] > @as(f32, @floatFromInt(b[1]))) return true;
        }
        return false;
    }

    /// Fills `kept` with the quads of the scene that can change a pixel:
    /// a quad that touches no pixel, or whose pixels all lie inside a
    /// later opaque solid box, is left out. Blending a color of alpha 1
    /// replaces the pixel, so the frame has the same bytes.
    pub fn build(b: *Batch, scene: *const Scene, opts: Options) !void {
        const quads = scene.quads.items;
        const nodes = scene.nodes.items;
        b.kept.clearRetainingCapacity();
        b.occluders.clearRetainingCapacity();
        b.sliced = 0;
        try b.kept.ensureTotalCapacity(b.gpa, quads.len);
        if (!opts.shortcuts) {
            b.kept.appendSliceAssumeCapacity(quads);
            b.culled = 0;
            return;
        }
        for (quads, 0..) |*q_in, i| {
            if (mappedQuad(scene, q_in)) continue;
            const qr = flatOf(scene, q_in);
            const q = &qr;
            if (!isSolid(q) or q.fill[3] * q.params[3] < 1) continue;
            const r = place(q, nodes, 0);
            if ((r[2] - r[0]) * (r[3] - r[1]) >= occluder_area and r[2] > r[0] and r[3] > r[1])
                try b.occluders.append(b.gpa, .{ .index = i, .r = r });
        }
        const occ = b.occluders.items;
        // The occluders after quad i are occ[first..].
        var first: usize = 0;
        for (quads, 0..) |*q_in, i| {
            while (first < occ.len and occ[first].index <= i) first += 1;
            const qr = flatOf(scene, q_in);
            const q = &qr;
            const r = reach(q, nodes);
            if (r[2] <= r[0] or r[3] <= r[1]) continue;
            // A draw of the damage keeps only the quads that reach its boxes.
            if (opts.damage) |d| if (!reachesDamage(r, d.*)) continue;
            const hidden = for (occ[first..]) |o| {
                if (o.r[0] <= r[0] and o.r[1] <= r[1] and o.r[2] >= r[2] and o.r[3] >= r[3]) break true;
            } else false;
            if (hidden) continue;
            // A mesh keeps its node: meshgpu.zig scales its points.
            const keep = if (q_in.kind == @backingInt(Kind.mesh)) q_in else q;
            const flat = !mappedQuad(scene, q_in);
            const at = b.kept.items.len;
            if (!(opts.split and flat and try b.split(keep))) try b.kept.append(b.gpa, keep.*);
            // The parts of a gradient of many stops fill only their bands.
            if (flat and gradband.windowed(keep)) try gradband.cut(b.gpa, &b.kept, at);
        }
        b.culled = quads.len -| b.kept.items.len;
    }

    /// The quad Q, resolved to node 0 (`Scene.resolve`) when its node
    /// scales: the cull, the occluders, the cuts, and the pipelines of a
    /// quad then see its pixels on the target, which a scale moves off
    /// whole pixels. A quad of a node that only moves stays as it is, and
    /// the vertex shader moves it.
    fn flatOf(scene: *const Scene, q: *const Quad) Quad {
        if (q.node == 0 or q.node >= scene.nodes.items.len or scene.nodes.items[q.node].s == 1) return q.*;
        // A quad of a node with a map keeps it: the vertex shader maps it.
        if (scene.nodes.items[q.node].mapped()) return q.*;
        return scene.resolve(q.*);
    }

    /// Cuts an opaque box with a whole-pixel rectangle and whole-pixel
    /// borders into nine slices, as a skin of nine pieces would, but with no
    /// texture: the four corner squares of the largest radius go to the main
    /// shader, and the rest is plain color. Along a straight side each pixel
    /// is either all border or all fill, since the sides and the borders fall
    /// on pixel edges: the main shader gives a border pixel the border color
    /// with alpha 1 (border coverage 1, fill coverage 0) and a fill pixel the
    /// fill with alpha 1, which the solid and gradient pipelines give too.
    /// The pixels of the padding outside the rectangle have no coverage and
    /// draw nothing, so no piece covers them. False when the box does not
    /// qualify; `split` then cuts it into strips.
    fn slice(b: *Batch, q: *const Quad, gradient: bool) !bool {
        const r: @Vector(4, f32) = q.rect;
        const bv: @Vector(4, f32) = q.border;
        if (@reduce(.Or, r != @round(r)) or @reduce(.Or, bv != @round(bv))) return false;
        const has_border = @reduce(.Or, bv != @as(@Vector(4, f32), @splat(0)));
        if (has_border and q.border_color[3] * q.params[3] < 1) return false;
        const rad = @ceil(@reduce(.Max, @as(@Vector(4, f32), q.radii)));
        const bt = q.border[0];
        const br = q.border[1];
        const bb = q.border[2];
        const bl = q.border[3];
        const x0 = q.rect[0];
        const y0 = q.rect[1];
        const x1 = q.rect[0] + q.rect[2];
        const y1 = q.rect[1] + q.rect[3];
        // A corner square holds the round of the outer and the inner edge
        // (the inner radius is at most the outer one less the border) and
        // the meeting of two borders, so it is as wide as the largest
        // radius and the widest border. Then the border sides, the fill
        // column, and the two fill bands beside it tile the rest.
        const cs = @max(@max(rad, 0), @reduce(.Max, bv));
        if (2 * cs >= x1 - x0 or 2 * cs >= y1 - y0) return false;
        if (bl + br >= x1 - x0 or bt + bb >= y1 - y0) return false;
        try b.kept.ensureUnusedCapacity(b.gpa, 16);
        b.sliced += 1;
        // The corners, drawn by the main shader with the clip cut to them.
        if (cs > 0) {
            const corners = [4][4]f32{
                .{ x0, y0, x0 + cs, y0 + cs },
                .{ x1 - cs, y0, x1, y0 + cs },
                .{ x1 - cs, y1 - cs, x1, y1 },
                .{ x0, y1 - cs, x0 + cs, y1 },
            };
            for (corners) |cr| b.pieceMain(q, cr);
        }
        // The border along each side, between the corners.
        if (has_border) {
            const sides = [4][4]f32{
                .{ x0 + cs, y0, x1 - cs, y0 + bt },
                .{ x0 + cs, y1 - bb, x1 - cs, y1 },
                .{ x0, y0 + cs, x0 + bl, y1 - cs },
                .{ x1 - br, y0 + cs, x1, y1 - cs },
            };
            for (sides) |s| b.pieceSolid(q, s, q.border_color);
        }
        // The fill: inside the borders, less the corner squares.
        const fx0 = x0 + bl;
        const fy0 = y0 + bt;
        const fx1 = x1 - br;
        const fy1 = y1 - bb;
        const fills = [3][4]f32{
            .{ @max(fx0, x0 + cs), fy0, @min(fx1, x1 - cs), fy1 }, // the middle column, full height
            .{ fx0, @max(fy0, y0 + cs), @max(fx0, x0 + cs), @min(fy1, y1 - cs) }, // left of it
            .{ @min(fx1, x1 - cs), @max(fy0, y0 + cs), fx1, @min(fy1, y1 - cs) }, // right of it
        };
        for (fills) |f| {
            if (gradient) b.pieceGradient(q, f) else b.pieceSolid(q, f, q.fill);
        }
        return true;
    }

    /// The quad Q cut to the piece P (x0, y0, x1, y1) by its clip.
    fn cutClip(q: *const Quad, p: [4]f32) ?[4]f32 {
        const cx0 = @max(q.clip[0], p[0]);
        const cy0 = @max(q.clip[1], p[1]);
        const cx1 = @min(q.clip[0] + q.clip[2], p[2]);
        const cy1 = @min(q.clip[1] + q.clip[3], p[3]);
        if (cx1 <= cx0 or cy1 <= cy0) return null;
        return .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
    }

    fn pieceMain(b: *Batch, q: *const Quad, p: [4]f32) void {
        var e = q.*;
        e.clip = cutClip(q, p) orelse return;
        b.kept.appendAssumeCapacity(e);
    }

    fn pieceSolid(b: *Batch, q: *const Quad, p: [4]f32, color: [4]f32) void {
        if (p[2] <= p[0] or p[3] <= p[1]) return;
        var e = q.*;
        e.rect = .{ p[0], p[1], p[2] - p[0], p[3] - p[1] };
        e.radii = .{ 0, 0, 0, 0 };
        e.border = .{ 0, 0, 0, 0 };
        e.fill = color;
        e.fill2 = color;
        e.uv = .{ 0, 0, 0, 0 };
        b.kept.appendAssumeCapacity(e);
    }

    fn pieceGradient(b: *Batch, q: *const Quad, p: [4]f32) void {
        if (p[2] <= p[0] or p[3] <= p[1]) return;
        var e = q.*;
        e.clip = cutClip(q, p) orelse return;
        e.radii = .{ 0, 0, 0, 0 };
        e.border = .{ 0, 0, 0, 0 };
        b.kept.appendAssumeCapacity(e);
    }
    /// The smallest inside, in pixels, for which `split` pays.
    const split_area: f32 = 32 * 32;

    /// Draws a box with round corners or a border as its inside and
    /// four strips around it. The inside of a box of one color is a solid
    /// box, and that of a gradient is the box with square corners, no
    /// border, and its clip cut to the inside, which keeps the gradient line
    /// of the box. The solid and gradient pipelines fill them at a fraction
    /// of the cost of the main shader. The strips are the box with its clip cut to them, so the
    /// main shader draws only the edge. A pixel of the inside is at least
    /// the largest radius plus the widest border plus a half from each
    /// side, so the main shader would give it full coverage of the fill and
    /// none of the border: the color with alpha 1, as the solid pipeline
    /// gives. The strips and the inside meet at whole pixels and do not
    /// overlap. False when the box does not qualify.
    fn split(b: *Batch, q: *const Quad) !bool {
        if (q.kind == @backingInt(Kind.ramp)) return b.splitRamp(q);
        if (q.kind != 0) return false;
        const gradient = q.uv[3] > 0 or !@reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
        // The gradient pipeline takes opaque boxes only; the solid one takes any alpha.
        if (gradient and (q.fill[3] < 1 or q.fill2[3] < 1 or q.params[3] < 1)) return false;
        if (isSolid(q) or isGradient(q)) return false;
        if (try b.slice(q, gradient)) return true;
        const rad = @reduce(.Max, @as(@Vector(4, f32), q.radii));
        const bw = @reduce(.Max, @as(@Vector(4, f32), q.border));
        const inset = @ceil(@max(rad, 0) + @max(bw, 0));
        const x0 = @ceil(q.rect[0]) + inset;
        const y0 = @ceil(q.rect[1]) + inset;
        const x1 = @floor(q.rect[0] + q.rect[2]) - inset;
        const y1 = @floor(q.rect[1] + q.rect[3]) - inset;
        if (x1 - x0 < 1 or y1 - y0 < 1 or (x1 - x0) * (y1 - y0) < split_area) return false;
        const far: f32 = 1e9;
        const strips = [4][4]f32{
            .{ -far, -far, far, y0 }, // top, full width
            .{ -far, y1, far, far }, // bottom, full width
            .{ -far, y0, x0, y1 }, // left
            .{ x1, y0, far, y1 }, // right
        };
        try b.kept.ensureUnusedCapacity(b.gpa, 5);
        for (strips) |s| {
            var e = q.*;
            const cx0 = @max(q.clip[0], s[0]);
            const cy0 = @max(q.clip[1], s[1]);
            const cx1 = @min(q.clip[0] + q.clip[2], s[2]);
            const cy1 = @min(q.clip[1] + q.clip[3], s[3]);
            if (cx1 <= cx0 or cy1 <= cy0) continue;
            e.clip = .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
            b.kept.appendAssumeCapacity(e);
        }
        var in = q.*;
        if (gradient) {
            const cx0 = @max(q.clip[0], x0);
            const cy0 = @max(q.clip[1], y0);
            const cx1 = @min(q.clip[0] + q.clip[2], x1);
            const cy1 = @min(q.clip[1] + q.clip[3], y1);
            if (cx1 <= cx0 or cy1 <= cy0) return true;
            in.clip = .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
        } else in.rect = .{ x0, y0, x1 - x0, y1 - y0 };
        in.radii = .{ 0, 0, 0, 0 };
        in.border = .{ 0, 0, 0, 0 };
        b.kept.appendAssumeCapacity(in);
        return true;
    }

    /// Draws a ramp with round corners or edges between pixels as its
    /// inside and four strips around it, as `split` does a box: the inside
    /// is the ramp with square corners and its clip cut to the pixels that
    /// the shape covers in full, for the ramp pipeline, and the strips are
    /// the ramp with its clip cut to them, for the main shader. A cut of the
    /// clip leaves the matrix and the row of the ramp, so a pixel has the
    /// same color in either piece, translucent or not. False when the ramp
    /// does not qualify.
    fn splitRamp(b: *Batch, q: *const Quad) !bool {
        if (isRampFast(q)) return false;
        const rad = @reduce(.Max, @as(@Vector(4, f32), q.radii));
        const inset = @ceil(@max(rad, 0));
        const x0 = @ceil(q.rect[0]) + inset;
        const y0 = @ceil(q.rect[1]) + inset;
        const x1 = @floor(q.rect[0] + q.rect[2]) - inset;
        const y1 = @floor(q.rect[1] + q.rect[3]) - inset;
        if (x1 - x0 < 1 or y1 - y0 < 1 or (x1 - x0) * (y1 - y0) < split_area) return false;
        const far: f32 = 1e9;
        const pieces = [4][4]f32{
            .{ -far, -far, far, y0 }, // top, full width
            .{ -far, y1, far, far }, // bottom, full width
            .{ -far, y0, x0, y1 }, // left
            .{ x1, y0, far, y1 }, // right
        };
        try b.kept.ensureUnusedCapacity(b.gpa, 5);
        for (pieces) |p| b.pieceMain(q, p);
        var in = q.*;
        in.clip = cutClip(q, .{ x0, y0, x1, y1 }) orelse return true;
        in.radii = .{ 0, 0, 0, 0 };
        b.kept.appendAssumeCapacity(in);
        return true;
    }
};
