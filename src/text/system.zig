//! The text engine of the system, as an optional backend of `Fonts`
//! (step 2 of `docs/dev/native-look.md`). A platform gives one when the
//! system has a text engine: DirectWrite on Windows. With a backend, each
//! font description opens a face of the system, and the metrics, the
//! glyphs, the advances, the kerning, and the glyph images come from the
//! system. Without one, `Fonts` uses its own TrueType faces.
//!
//! The values are in the design units of the face, as `ttf.Face` gives
//! them, so the layout code is the same for both. `raster` gives the
//! image of a glyph at an em size in device pixels, with an x offset of
//! a quarter pixel.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const FontDesc = @import("font.zig").FontDesc;
const Bitmap = @import("raster.zig").Bitmap;

/// The vertical metrics of a face, in design units.
pub const FaceMetrics = struct {
    units_per_em: u16,
    ascent: i32,
    /// Below the baseline, as a negative number, as in `ttf.Face`.
    descent: i32,
    line_gap: i32,
    /// The height of the capitals above the baseline, or 0 when the face
    /// does not give it.
    cap_height: i32 = 0,
    /// The underline and the strikeout, as `post` and `OS/2` give them:
    /// the top of each line above the baseline (below 0 under it), and
    /// its thickness. A thickness of 0 when the face does not give it.
    underline: Line = .{},
    strikeout: Line = .{},

    pub const Line = struct { top: i32 = 0, thickness: i32 = 0 };
};

/// A glyph of a shaped line: its id, its place in device pixels from the
/// line origin, and the byte index of its cluster in the text.
/// `face` is 0 for the face of the font of the run, and k for the
/// fallback face k of that font (`Font.fallback`, k links along).
/// `color` marks a glyph of a system shaper with an image in color, such
/// as an emoji, which `VTable.color` draws. `rtl` marks a glyph of a run
/// from right to left (`shape.zig`).
pub const Glyph = struct { id: u16, x: f32, y: f32, cluster: u32, face: u8 = 0, color: bool = false, rtl: bool = false };

/// The box of the image of a glyph in color, in device pixels from its
/// origin at an em size: one em up, 0.3 em down, and 1.4 em wide, so the
/// place of a cached image needs no record of its own.
pub fn colorBox(em_px: f32) struct { left: i32, top: i32, w: u32, h: u32 } {
    const up: i32 = @intFromFloat(@ceil(em_px));
    const down: i32 = @intFromFloat(@ceil(em_px * 0.3));
    return .{ .left = 0, .top = -up, .w = @intFromFloat(@ceil(em_px * 1.4)), .h = @intCast(up + down) };
}

pub const System = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The id of a face for a description at an em size in logical
        /// pixels, or null when the system has no face for it. The same
        /// face gives the same id.
        open: *const fn (ctx: *anyopaque, desc: FontDesc) ?u32,
        metrics: *const fn (ctx: *anyopaque, face: u32) FaceMetrics,
        glyph: *const fn (ctx: *anyopaque, face: u32, cp: u21) u16,
        advance: *const fn (ctx: *anyopaque, face: u32, glyph: u16) i32,
        kern: *const fn (ctx: *anyopaque, face: u32, left: u16, right: u16) i32,
        /// The image of a glyph. `em_px` is the em size in device pixels,
        /// and `sub_x` the x offset of the origin, from 0 to 1.
        raster: *const fn (ctx: *anyopaque, gpa: std.mem.Allocator, face: u32, glyph: u16, em_px: f32, sub_x: f32) anyerror!Bitmap,
        /// Shapes one line of text with the shaper of the system (the
        /// features of the font, the kerning, the ligatures, and the
        /// marks). Adds the glyphs to `out` and gives the end of the last
        /// advance in device pixels. Null: the system has no shaper, and
        /// `shape.zig` places each glyph by its advance.
        shape: ?*const fn (ctx: *anyopaque, gpa: std.mem.Allocator, face: u32, em_px: f32, text: []const u8, out: *std.ArrayListUnmanaged(Glyph)) anyerror!f32 = null,
        /// `shape` for a run of text from right to left (an odd level of
        /// UAX #9): the shaper mirrors the brackets and places the glyphs
        /// for that direction. The glyphs are in the order of the text,
        /// the first one at the right, and each x is the left edge of
        /// its glyph. Null: `shape.zig` shapes the run from left to
        /// right and turns the order of its clusters.
        shapeRtl: ?*const fn (ctx: *anyopaque, gpa: std.mem.Allocator, face: u32, em_px: f32, text: []const u8, out: *std.ArrayListUnmanaged(Glyph)) anyerror!f32 = null,
        /// The fallback face k (from 1) of a face: a glyph of `shape`
        /// with `face` k comes from it. Null when the face has no such
        /// fallback.
        fallback: ?*const fn (ctx: *anyopaque, face: u32, k: u8) ?u32 = null,
        /// The image in color of a glyph with `color`, in the box of
        /// `colorBox` for `em_px`: straight RGBA, 4 bytes for each pixel.
        /// Null when it has none.
        color: ?*const fn (ctx: *anyopaque, gpa: std.mem.Allocator, face: u32, glyph: u16, em_px: f32) anyerror!?[]u8 = null,
    };

    pub fn open(s: System, desc: FontDesc) ?u32 {
        return s.vtable.open(s.ctx, desc);
    }
    pub fn metrics(s: System, face: u32) FaceMetrics {
        return s.vtable.metrics(s.ctx, face);
    }
    pub fn glyph(s: System, face: u32, cp: u21) u16 {
        return s.vtable.glyph(s.ctx, face, cp);
    }
    pub fn advance(s: System, face: u32, g: u16) i32 {
        return s.vtable.advance(s.ctx, face, g);
    }
    pub fn kern(s: System, face: u32, left: u16, right: u16) i32 {
        return s.vtable.kern(s.ctx, face, left, right);
    }
    pub fn raster(s: System, gpa: std.mem.Allocator, face: u32, g: u16, em_px: f32, sub_x: f32) !Bitmap {
        return s.vtable.raster(s.ctx, gpa, face, g, em_px, sub_x);
    }
};
