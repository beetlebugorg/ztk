//! The fonts of the browser, for the web build: the last fallback of the
//! built-in faces (`Fonts.last_resort`), for a character that Inter and
//! JetBrains Mono lack, such as Hangul, kana, Han, Devanagari, Thai,
//! Arabic, or an emoji. The page draws such text with a 2D canvas
//! (`web/ztk.js`), so the fonts of the system of the person show it.
//!
//! The page shapes each stretch of such characters (`shape` in
//! `shape.zig`). A glyph is one cluster of the text, and a word of a
//! script that joins its letters or runs from right to left (Arabic,
//! Hebrew, and the like) is one glyph with the spaces between its
//! words, so the canvas joins and orders it. The id of a glyph names its
//! text in a table of the page, the same for each face. The units of a
//! face are a thousandth of the em, and the page measures each glyph
//! with `measureText`. The image of a glyph is the alpha of `fillText`
//! in white on an `OffscreenCanvas`. A glyph of an emoji is in color:
//! its image is the RGBA of `fillText` in the box of `colorBox`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const system = @import("../text/system.zig");
const FontDesc = @import("../text/font.zig").FontDesc;
const Bitmap = @import("../text/raster.zig").Bitmap;

/// A glyph of `ztk_text_glyphs`: its id, its x in device pixels from the
/// start of the stretch, the byte index of its cluster, and 1 for an
/// image in color.
const Shaped = extern struct { id: u32, x: f32, cluster: u32, color: u32 };

/// The face of a CSS family, a weight, and a style, or -1.
extern "env" fn ztk_text_open(family: [*]const u8, len: usize, weight: u32, italic: bool) i32;
/// The ascent, the descent below the baseline (negative), and the line
/// gap of a face, in its units.
extern "env" fn ztk_text_metrics(face: u32, out: *[3]i32) void;
/// The id of the glyph of one code point, or 0.
extern "env" fn ztk_text_glyph(cp: u32) u32;
/// The advance of a glyph of a face, in its units.
extern "env" fn ztk_text_advance(face: u32, glyph: u32) i32;
/// Shapes the UTF-8 text at an em size in device pixels. Gives the count
/// of glyphs, which `ztk_text_glyphs` copies, and the width in `width`.
extern "env" fn ztk_text_shape(face: u32, em_px: f32, text: [*]const u8, len: usize, width: *f32) u32;
extern "env" fn ztk_text_glyphs(out: [*]Shaped) void;
/// Draws a glyph: gives its width, height, left, and top (from the
/// origin, y down) in `out`. `ztk_text_pixels` copies the alpha.
extern "env" fn ztk_text_raster(face: u32, glyph: u32, em_px: f32, sub_x: f32, out: *[4]i32) void;
extern "env" fn ztk_text_pixels(out: [*]u8) void;
/// Draws a glyph in color in a box of `w` by `h` pixels whose top is
/// `top` pixels from the origin (y down). Gives false for none.
/// `ztk_text_pixels` copies the RGBA.
extern "env" fn ztk_text_color(face: u32, glyph: u32, em_px: f32, w: u32, h: u32, top: i32) bool;

const units_per_em = 1000;

/// The engine has no state of its own: the page keeps the faces and the
/// glyphs.
var no_state: u8 = 0;

pub fn backend() system.System {
    return .{ .ctx = &no_state, .vtable = &vtable };
}

const vtable: system.System.VTable = .{
    .open = open,
    .metrics = metrics,
    .glyph = glyph,
    .advance = advance,
    .kern = kern,
    .raster = raster,
    .shape = shape,
    .color = color,
};

fn open(_: *anyopaque, desc: FontDesc) ?u32 {
    const id = ztk_text_open(desc.family.ptr, desc.family.len, desc.weight, desc.italic);
    return if (id < 0) null else @intCast(id);
}

fn metrics(_: *anyopaque, face: u32) system.FaceMetrics {
    var m: [3]i32 = .{ 800, -200, 0 };
    ztk_text_metrics(face, &m);
    return .{ .units_per_em = units_per_em, .ascent = m[0], .descent = m[1], .line_gap = m[2] };
}

fn glyph(_: *anyopaque, _: u32, cp: u21) u16 {
    return @intCast(@min(ztk_text_glyph(cp), std.math.maxInt(u16)));
}

fn advance(_: *anyopaque, face: u32, g: u16) i32 {
    return ztk_text_advance(face, g);
}

fn kern(_: *anyopaque, _: u32, _: u16, _: u16) i32 {
    return 0;
}

fn raster(_: *anyopaque, gpa: std.mem.Allocator, face: u32, g: u16, em_px: f32, sub_x: f32) anyerror!Bitmap {
    var box: [4]i32 = .{ 0, 0, 0, 0 };
    ztk_text_raster(face, g, em_px, sub_x, &box);
    const w: u32 = @intCast(@max(box[0], 0));
    const h: u32 = @intCast(@max(box[1], 0));
    const pixels = try gpa.alloc(u8, w * h);
    if (w > 0 and h > 0) ztk_text_pixels(pixels.ptr);
    return .{ .width = w, .height = h, .left = box[2], .top = box[3], .pixels = pixels };
}

fn shape(_: *anyopaque, gpa: std.mem.Allocator, face: u32, em_px: f32, text: []const u8, out: *std.ArrayListUnmanaged(system.Glyph)) anyerror!f32 {
    var width: f32 = 0;
    const n = ztk_text_shape(face, em_px, text.ptr, text.len, &width);
    const got = try gpa.alloc(Shaped, n);
    defer gpa.free(got);
    if (n > 0) ztk_text_glyphs(got.ptr);
    try out.ensureUnusedCapacity(gpa, n);
    for (got) |g| out.appendAssumeCapacity(.{ .id = @intCast(@min(g.id, std.math.maxInt(u16))), .x = g.x, .y = 0, .cluster = g.cluster, .color = g.color != 0 });
    return width;
}

fn color(_: *anyopaque, gpa: std.mem.Allocator, face: u32, g: u16, em_px: f32) anyerror!?[]u8 {
    const box = system.colorBox(em_px);
    if (box.w == 0 or box.h == 0) return null;
    if (!ztk_text_color(face, g, em_px, box.w, box.h, box.top)) return null;
    const px = try gpa.alloc(u8, @as(usize, box.w) * box.h * 4);
    ztk_text_pixels(px.ptr);
    return px;
}
