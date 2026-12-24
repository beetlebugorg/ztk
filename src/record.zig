//! The recording mode of `scene.Builder` (docs/dev/widget-recording.md).
//! While `Builder.record` is set, each call of the Builder adds a command
//! with its arguments here, and adds its quads to the scene as before.
//! `replay` makes the calls again, so a replay at the same place gives
//! the same quads, byte for byte.
//!
//! The rects of the commands are in logical pixels from the offset of
//! the Builder, as the calls have them. A mesh, a clip of a mesh, the
//! rect of `imageTiles`, and the origin of `textTurned` are in device
//! pixels: the command keeps them as they are, with the device origin of
//! the offset at the call, and a replay at another origin moves them by
//! the difference.
//!
//! The commands are here, next to the Builder, because they keep the
//! types of the scene; `src/draw/` has no type of the scene.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;
const geom = @import("base/geom.zig");
const draw = @import("draw/draw.zig");
const scene = @import("scene.zig");
const shape_mod = @import("text/shape.zig");
const atlas_mod = @import("text/atlas.zig");
const Font = @import("text/font.zig").Font;

pub const Recording = struct {
    ops: std.ArrayList(Op) = .empty,
    /// The glyphs of the runs of `text` and `text_turned`.
    glyphs: std.ArrayList(shape_mod.Glyph) = .empty,
    /// The vertices and the indices of the meshes of `mesh`.
    verts: std.ArrayList(draw.Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,
    /// Set by a call that a recording cannot replay: `pushNode`,
    /// `pushClipIn`, `pictureWith`, `meshPaint`. A broken recording is
    /// no picture of the widget; the widget paints again.
    broken: bool = false,

    /// A range of `glyphs`, `verts`, or `indices`.
    pub const Span = struct { first: u32, len: u32 };

    /// A run of glyphs, with its glyphs in `glyphs`.
    pub const RunRec = struct { font: *Font, glyphs: Span, width: i32, end_x: f32 };

    pub const Op = union(enum) {
        box: struct { r: geom.Rect, style: scene.BoxStyle },
        hole: struct { r: geom.Rect, radii: [4]f32, material: scene.Material },
        shadow: struct { r: geom.Rect, radii: [4]f32, s: scene.Shadow },
        inset_shadow: struct { r: geom.Rect, radii: [4]f32, bw: [4]f32, s: scene.Shadow },
        flare: struct { r: geom.Rect, c: [2]f32, r0: f32, r1: f32, color: geom.Color },
        text: struct { run: RunRec, x: i32, y: i32, dx: f32 = 0, lift: f32 = 0, color: geom.Color },
        /// `ox`, `oy` in device pixels, with `origin`.
        text_turned: struct { run: RunRec, ox: f64, oy: f64, turn: u16, color: geom.Color, origin: [2]f32 },
        /// `uv` is a place in the image page: a restart of the atlas
        /// makes it stale (`Atlas.epoch`).
        image: struct { r: geom.Rect, uv: [4]f32, opacity: f32 },
        external: struct { r: geom.Rect, id: u32, w: u32, h: u32, opacity: f32 },
        /// The pixels of `src` belong to the photo; a new version of the
        /// photo invalidates its widget.
        image_tiles: struct { src: scene.ImageSrc, rect: [4]f32, opacity: f32, nearest: bool, origin: [2]f32 },
        mesh: struct { verts: Span, indices: Span, color: [4]f32, opacity: f32, hw: f32, clip: [4]f32, origin: [2]f32, fast_edges: bool = false },
        offset: struct { dx: i32, dy: i32 },
        pop_offset,
        clip: geom.Rect,
        pop_clip,
    };

    pub fn deinit(r: *Recording, gpa: Allocator) void {
        r.ops.deinit(gpa);
        r.glyphs.deinit(gpa);
        r.verts.deinit(gpa);
        r.indices.deinit(gpa);
    }

    /// Empties the recording and keeps its memory.
    pub fn clear(r: *Recording) void {
        r.ops.clearRetainingCapacity();
        r.glyphs.clearRetainingCapacity();
        r.verts.clearRetainingCapacity();
        r.indices.clearRetainingCapacity();
        r.broken = false;
    }

    pub fn add(r: *Recording, gpa: Allocator, op: Op) !void {
        try r.ops.append(gpa, op);
    }

    /// A copy of a run, with its glyphs in `glyphs`.
    pub fn run(r: *Recording, gpa: Allocator, rn: *const shape_mod.Run) !RunRec {
        const first: u32 = @intCast(r.glyphs.items.len);
        try r.glyphs.appendSlice(gpa, rn.glyphs);
        return .{ .font = rn.font, .glyphs = .{ .first = first, .len = @intCast(rn.glyphs.len) }, .width = rn.width, .end_x = rn.end_x };
    }

    /// A copy of a mesh, in `verts` and `indices`.
    pub fn mesh(r: *Recording, gpa: Allocator, m: *const draw.Mesh) !struct { Span, Span } {
        const v0: u32 = @intCast(r.verts.items.len);
        const n0: u32 = @intCast(r.indices.items.len);
        try r.verts.appendSlice(gpa, m.verts.items);
        try r.indices.appendSlice(gpa, m.indices.items);
        return .{ .{ .first = v0, .len = @intCast(m.verts.items.len) }, .{ .first = n0, .len = @intCast(m.indices.items.len) } };
    }

    fn runOf(r: *const Recording, rr: RunRec) shape_mod.Run {
        return .{ .font = rr.font, .glyphs = r.glyphs.items[rr.glyphs.first..][0..rr.glyphs.len], .width = rr.width, .end_x = rr.end_x };
    }

    /// Makes the calls of the recording on `b`, at its offset. `scratch`
    /// holds the mesh of a `mesh` command for the call. The Builder
    /// records none of them.
    pub fn replay(r: *const Recording, b: *scene.Builder, atlas: *atlas_mod.Atlas, scratch: *draw.Mesh) !void {
        const saved = b.record;
        b.record = null;
        defer b.record = saved;
        for (r.ops.items) |op| switch (op) {
            .box => |x| try b.box(x.r, x.style),
            .hole => |x| try b.hole(x.r, x.radii, x.material),
            .shadow => |x| try b.shadow(x.r, x.radii, x.s),
            .inset_shadow => |x| try b.insetShadow(x.r, x.radii, x.bw, x.s),
            .flare => |x| try b.flareBand(x.r, x.c, x.r0, x.r1, x.color),
            .text => |x| {
                const rn = r.runOf(x.run);
                try b.textPlaced(atlas, &rn, x.x, x.y, x.dx, x.lift, x.color);
            },
            .text_turned => |x| {
                const rn = r.runOf(x.run);
                const d = delta(x.origin, b.origin());
                _ = try b.textTurned(atlas, &rn, x.ox + d[0], x.oy + d[1], x.turn, x.color);
            },
            .image => |x| try b.image(x.r, x.uv, x.opacity),
            .external => |x| try b.external(x.r, x.id, x.w, x.h, x.opacity),
            .image_tiles => |x| {
                const d = delta(x.origin, b.origin());
                _ = try b.imageTiles(atlas, x.src, moved(x.rect, d), x.opacity, x.nearest);
            },
            .mesh => |x| {
                const d = delta(x.origin, b.origin());
                scratch.clear();
                try scratch.verts.appendSlice(b.gpa, r.verts.items[x.verts.first..][0..x.verts.len]);
                try scratch.indices.appendSlice(b.gpa, r.indices.items[x.indices.first..][0..x.indices.len]);
                if (d[0] != 0 or d[1] != 0) for (scratch.verts.items) |*v| {
                    v.x += @floatCast(d[0]);
                    v.y += @floatCast(d[1]);
                };
                const fast = b.fast_edges;
                defer b.fast_edges = fast;
                b.fast_edges = x.fast_edges;
                try b.meshDevice(scratch, x.color, x.opacity, x.hw, moved(x.clip, d));
            },
            .offset => |x| b.pushOffset(x.dx, x.dy),
            .pop_offset => b.popOffset(),
            .clip => |x| b.pushClip(x),
            .pop_clip => b.popClip(),
        };
    }

    /// The move from the origin of a command to the origin of a replay,
    /// 0 at the same origin, so the values stay as they are.
    fn delta(from: [2]f32, to: [2]f32) [2]f64 {
        return .{ @as(f64, to[0]) - from[0], @as(f64, to[1]) - from[1] };
    }

    fn moved(rect: [4]f32, d: [2]f64) [4]f32 {
        if (d[0] == 0 and d[1] == 0) return rect;
        return .{ rect[0] + @as(f32, @floatCast(d[0])), rect[1] + @as(f32, @floatCast(d[1])), rect[2], rect[3] };
    }
};

/// When a widget paints through its picture (docs/dev/widget-recording.md).
pub const Mode = enum {
    /// Each widget paints each frame.
    off,
    /// A widget replays its picture while its key is the same.
    on,
    /// As `on`, and each replay is compared with a paint, byte for byte.
    check,
};

/// What the paint of a widget depends on, besides its own state: a
/// picture with another key is painted again.
pub const Key = struct {
    /// `Widget.paint_serial`: each change of the widget, a scroll too.
    serial: u32,
    width: i32,
    height: i32,
    scale: f32,
    /// `StyleSet.generation`: a new font or a change of a named font.
    styles: u32,
    /// `Atlas.epoch`: the places of the images in the page.
    epoch: u32,
    /// `ImageTable.generation`: a change of the pixels of a photo. A
    /// picture keeps the photo as a quad of the page, so a replay after a
    /// change shows the old pixels.
    images: u32,
    /// The clip at the start of the paint, from the device origin of the
    /// widget: the clip of a mesh is in device pixels.
    clip: [4]f32,
    /// `Builder.cull`.
    cull: bool,
    /// `Class.paint_key`, or 0.
    class: u64 = 0,

    pub fn eql(a: Key, b: Key) bool {
        return std.meta.eql(a, b);
    }
};

/// The picture of a widget and the key of its paint.
pub const WidgetPicture = struct {
    rec: Recording = .{},
    key: ?Key = null,

    pub fn deinit(p: *WidgetPicture, gpa: Allocator) void {
        p.rec.deinit(gpa);
    }
};
