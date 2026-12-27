//! Tests of the scene, the CPU renderer, PNG, and the golden images.
//! The golden files are in tests/golden/. Each scene is 200 by 120
//! logical pixels. A tolerance of zero applies to all of them.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const geom = @import("../base/geom.zig");
const scene_mod = @import("../scene.zig");
const r = @import("../render/renderer.zig");
const cpu = @import("../render/cpu.zig");
const png = @import("../base/png.zig");
const testing_h = @import("../testing.zig");
const Scene = scene_mod.Scene;
const Builder = scene_mod.Builder;
const Quad = scene_mod.Quad;
const draw = @import("../draw/draw.zig");
const meshgpu = @import("../render/meshgpu.zig");
const atlas_mod = @import("../text/atlas.zig");
const font_mod = @import("../text/font.zig");
const shape_mod = @import("../text/shape.zig");
const t = std.testing;

fn c(rgb: u24, a: u8) geom.Color {
    return .{ .r = @truncate(rgb >> 16), .g = @truncate(rgb >> 8), .b = @truncate(rgb), .a = a };
}

fn newImage(gpa: std.mem.Allocator, w: u32, h: u32) !r.Image {
    return .{ .width = w, .height = h, .pixels = try gpa.alloc(u8, @as(usize, w) * h * 4) };
}

fn px(img: r.Image, x: u32, y: u32) [4]u8 {
    return img.pixels[(y * img.width + x) * 4 ..][0..4].*;
}

test "scene: roundedDistance" {
    const rect = [4]f32{ 0, 0, 10, 10 };
    const none = [4]f32{ 0, 0, 0, 0 };
    try t.expectEqual(@as(f32, -5), r.roundedDistance(5, 5, rect, none));
    try t.expectEqual(@as(f32, 0), r.roundedDistance(0, 5, rect, none));
    try t.expectEqual(@as(f32, 0), r.roundedDistance(10, 5, rect, none));
    const round = [4]f32{ 5, 5, 5, 5 };
    // At the corner point of the bounding box the distance is positive.
    try t.expect(r.roundedDistance(0.1, 0.1, rect, round) > 0);
    // A radius larger than half the side is limited.
    try t.expectEqual(r.roundedDistance(5, 5, rect, round), r.roundedDistance(5, 5, rect, .{ 99, 99, 99, 99 }));
}

test "cpu: an opaque box covers exactly its pixels" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(10, 10);
    var b = Builder.init(t.allocator, &s, 1);
    try b.box(.{ .x = 2, .y = 2, .w = 4, .h = 4 }, .{ .fill = c(0xff0000, 255) });
    const img = try newImage(t.allocator, 10, 10);
    defer t.allocator.free(img.pixels);
    var out = img;
    cpu.render(&s, null, &out);
    var red: u32 = 0;
    for (0..10) |y| for (0..10) |x| {
        const p = px(img, @intCast(x), @intCast(y));
        const inside = x >= 2 and x < 6 and y >= 2 and y < 6;
        if (inside) {
            try t.expectEqual([4]u8{ 255, 0, 0, 255 }, p);
            red += 1;
        } else try t.expectEqual([4]u8{ 255, 255, 255, 255 }, p);
    };
    try t.expectEqual(@as(u32, 16), red);
}

test "cpu: stepped corners are stairs of whole pixels at scale 1 and 2" {
    // corner-shape: step 2px with a radius of 8: each pixel of the box is
    // full or empty, and the stairs of the top left corner are these rows.
    for ([_]f32{ 1, 2 }) |scale| {
        const n: u32 = @intFromFloat(40 * scale);
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        s.reset(n, n);
        var b = Builder.init(t.allocator, &s, scale);
        try b.box(.{ .x = 0, .y = 0, .w = 40, .h = 20 }, .{ .fill = c(0x000000, 255), .border = .{ 2, 2, 2, 2 }, .border_color = c(0xff0000, 255), .radii = .{ 8, 8, 8, 8 }, .step = 2 });
        const img = try newImage(t.allocator, n, n);
        defer t.allocator.free(img.pixels);
        var out = img;
        cpu.render(&s, null, &out);
        const k: u32 = @intFromFloat(scale);
        for (0..20 * k) |y| for (0..40 * k) |x| {
            const p = px(img, @intCast(x), @intCast(y));
            const clean = std.meta.eql(p, [4]u8{ 255, 255, 255, 255 }) or std.meta.eql(p, [4]u8{ 255, 0, 0, 255 }) or std.meta.eql(p, [4]u8{ 0, 0, 0, 255 });
            if (!clean) {
                std.debug.print("pixel {d},{d} at scale {d}: {any}\n", .{ x, y, scale, p });
                return error.TestUnexpectedResult;
            }
        };
        // The first empty columns of rows 0, 2, 4, and 6 in logical pixels.
        const first = [_]u32{ 4, 2, 0, 0 };
        for (first, 0..) |f, row| {
            const y: u32 = @intCast(row * 2 * k);
            if (f > 0) try t.expectEqual([4]u8{ 255, 255, 255, 255 }, px(img, f * k - 1, y));
            try t.expectEqual([4]u8{ 255, 0, 0, 255 }, px(img, f * k, y));
        }
        // The border is a stair of the same steps: inside it, the fill.
        try t.expectEqual([4]u8{ 0, 0, 0, 255 }, px(img, 4 * k, 2 * k));
        try t.expectEqual([4]u8{ 255, 0, 0, 255 }, px(img, 2 * k, 2 * k));
    }
}

test "cpu: a half transparent black box on white gives 127" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(4, 4);
    // The alpha is exactly 0.5: the integer raster spec makes it the
    // byte 128 (127.5 rounds up), and the blend over 255 gives
    // div255(255 * (255 - 128)) = 127.
    var q: Quad = undefined;
    q = std.mem.zeroes(Quad);
    q.rect = .{ 0, 0, 4, 4 };
    q.clip = .{ 0, 0, 4, 4 };
    q.fill = .{ 0, 0, 0, 0.5 };
    q.fill2 = q.fill;
    q.params = .{ 0, 0, 0, 1 };
    try s.quads.append(t.allocator, q);
    var img = try newImage(t.allocator, 4, 4);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, null, &img);
    try t.expectEqual([4]u8{ 127, 127, 127, 255 }, px(img, 1, 1));
}

test "cpu: a clip cuts a box in half" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(10, 10);
    var b = Builder.init(t.allocator, &s, 1);
    b.pushClip(.{ .x = 0, .y = 0, .w = 5, .h = 10 });
    try b.box(.{ .x = 2, .y = 0, .w = 6, .h = 10 }, .{ .fill = c(0x000000, 255) });
    b.popClip();
    var img = try newImage(t.allocator, 10, 10);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, null, &img);
    try t.expectEqual([4]u8{ 0, 0, 0, 255 }, px(img, 4, 3));
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, px(img, 5, 3));
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, px(img, 1, 3));
}

test "cpu: the builder rounds edges, borders, and skips invisible boxes" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(100, 100);
    var b = Builder.init(t.allocator, &s, 1.25);
    try b.box(.{ .x = 1, .y = 1, .w = 3, .h = 3 }, .{ .fill = c(0, 255), .border = .{ 0.4, 0, 0, 0 } });
    try t.expectEqual(@as(usize, 1), s.quads.items.len);
    const q = s.quads.items[0];
    // 1 * 1.25 = 1.25 rounds to 1. 4 * 1.25 = 5.
    try t.expectEqual([4]f32{ 1, 1, 4, 4 }, q.rect);
    // A border of 0.4 pixels shows as 1 device pixel.
    try t.expectEqual(@as(f32, 1), q.border[0]);
    try b.box(.{ .x = 0, .y = 0, .w = 5, .h = 5 }, .{});
    try t.expectEqual(@as(usize, 1), s.quads.items.len);
}

test "png: encode and decode round trip" {
    const img = try newImage(t.allocator, 64, 64);
    defer t.allocator.free(img.pixels);
    for (img.pixels, 0..) |*p, i| p.* = @truncate((i * 7) ^ (i >> 3));
    const bytes = try png.encode(t.allocator, img);
    defer t.allocator.free(bytes);
    const back = try png.decode(t.allocator, bytes);
    defer t.allocator.free(back.pixels);
    try t.expectEqual(@as(u32, 64), back.width);
    try t.expectEqualSlices(u8, img.pixels, back.pixels);
}

test "png: decode a file from another program" {
    // Made with the Python standard library (zlib and struct): a 2 by 2
    // image with filter types 1, 2 for the two rows.
    const bytes = [_]u8{
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x08, 0x06, 0x00, 0x00, 0x00, 0x72, 0xb6, 0x0d,
        0x24, 0x00, 0x00, 0x00, 0x17, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xe4, 0x12, 0x91, 0xfb,
        0x2f, 0x27, 0x27, 0xc7, 0xc0, 0x64, 0x63, 0x63, 0xc3, 0x00, 0xc2, 0x00, 0x1d, 0x14, 0x03, 0x01,
        0x40, 0xa7, 0x40, 0x0b, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
    };
    const img = try png.decode(t.allocator, &bytes);
    defer t.allocator.free(img.pixels);
    try t.expectEqual([_]u8{ 10, 20, 30, 255, 40, 50, 60, 255, 70, 80, 90, 255, 100, 110, 120, 255 }, img.pixels[0..16].*);
}

test "png: decode refuses bad input" {
    try t.expectError(error.NotPng, png.decode(t.allocator, "not a png file"));
    const img = try newImage(t.allocator, 2, 2);
    defer t.allocator.free(img.pixels);
    @memset(img.pixels, 7);
    const bytes = try png.encode(t.allocator, img);
    defer t.allocator.free(bytes);
    const bad = try t.allocator.dupe(u8, bytes);
    defer t.allocator.free(bad);
    bad[20] ^= 1;
    try t.expectError(error.BadCrc, png.decode(t.allocator, bad));
    try t.expectError(error.Truncated, png.decode(t.allocator, bytes[0 .. bytes.len - 20]));
}

test "scene: changedRows" {
    const a = try newImage(t.allocator, 4, 12);
    defer t.allocator.free(a.pixels);
    var b = try newImage(t.allocator, 4, 12);
    defer t.allocator.free(b.pixels);
    @memset(a.pixels, 0);
    @memset(b.pixels, 0);
    var out: [8]r.RowRange = undefined;
    try t.expectEqual(@as(usize, 0), r.changedRows(a, b, &out).len);
    for ([_]usize{ 3, 4, 9 }) |row| b.pixels[row * 16 + 5] = 1;
    const got = r.changedRows(a, b, &out);
    try t.expectEqual(@as(usize, 2), got.len);
    try t.expectEqual(r.RowRange{ .first = 3, .last = 5 }, got[0]);
    try t.expectEqual(r.RowRange{ .first = 9, .last = 10 }, got[1]);
    var two: [2]r.RowRange = undefined;
    for ([_]usize{ 0, 2, 4, 6 }) |row| b.pixels[row * 16] = 1;
    const few = r.changedRows(a, b, &two);
    try t.expectEqual(@as(usize, 2), few.len);
    try t.expectEqual(r.RowRange{ .first = 0, .last = 1 }, few[0]);
    try t.expectEqual(r.RowRange{ .first = 2, .last = 10 }, few[1]);
}

// ---- golden scenes ----

pub const names = [_][]const u8{ "box-plain", "box-radius", "box-border", "box-gradient", "box-shadow", "box-clip", "box-smooth", "shadow-smooth" };

pub fn build(gpa: std.mem.Allocator, s: *Scene, which: usize, scale: f32) !void {
    s.reset(@intFromFloat(200 * scale), @intFromFloat(120 * scale));
    var b = Builder.init(gpa, s, scale);
    switch (which) {
        0 => try b.box(.{ .x = 20, .y = 20, .w = 80, .h = 50 }, .{ .fill = c(0x3366cc, 255) }),
        1 => {
            try b.box(.{ .x = 10, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0x3366cc, 255), .radii = .{ 8, 8, 8, 8 } });
            try b.box(.{ .x = 110, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0xcc6633, 255), .radii = .{ 4, 16, 28, 0 } });
            try b.box(.{ .x = 10, .y = 70, .w = 40, .h = 40 }, .{ .fill = c(0x339966, 255), .radii = .{ 20, 20, 20, 20 } });
        },
        2 => {
            try b.box(.{ .x = 10, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0xe8f0ff, 255), .border = .{ 1, 1, 1, 1 }, .border_color = c(0x224488, 255), .radii = .{ 6, 6, 6, 6 } });
            try b.box(.{ .x = 110, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0xe8f0ff, 255), .border = .{ 3, 3, 3, 3 }, .border_color = c(0x224488, 255), .radii = .{ 6, 6, 6, 6 } });
            try b.box(.{ .x = 10, .y = 70, .w = 80, .h = 40 }, .{ .fill = c(0xffffff, 255), .border = .{ 1, 3, 1, 3 }, .border_color = c(0x884422, 255) });
        },
        3 => {
            try b.box(.{ .x = 10, .y = 10, .w = 80, .h = 100 }, .{ .fill = c(0xffffff, 255), .fill2 = c(0x2244aa, 255), .gradient_angle_deg = 180 });
            try b.box(.{ .x = 110, .y = 10, .w = 80, .h = 100 }, .{ .fill = c(0xff0000, 255), .fill2 = c(0xffff00, 255), .gradient_angle_deg = 90, .radii = .{ 10, 10, 10, 10 } });
        },
        4 => {
            try b.shadow(.{ .x = 50, .y = 30, .w = 100, .h = 60 }, .{ 8, 8, 8, 8 }, .{ .dy = 4, .blur = 12, .color = c(0x000000, 128) });
            try b.box(.{ .x = 50, .y = 30, .w = 100, .h = 60 }, .{ .fill = c(0xffffff, 255), .radii = .{ 8, 8, 8, 8 }, .border = .{ 1, 1, 1, 1 }, .border_color = c(0xcccccc, 255) });
        },
        5 => {
            b.pushClip(.{ .x = 20, .y = 20, .w = 100, .h = 60 });
            try b.box(.{ .x = 10, .y = 10, .w = 60, .h = 40 }, .{ .fill = c(0x3366cc, 255), .radii = .{ 8, 8, 8, 8 } });
            try b.box(.{ .x = 90, .y = 50, .w = 60, .h = 60 }, .{ .fill = c(0xcc6633, 255), .radii = .{ 30, 30, 30, 30 } });
            try b.box(.{ .x = 40, .y = 30, .w = 40, .h = 40 }, .{ .fill = c(0x339966, 200), .border = .{ 2, 2, 2, 2 }, .border_color = c(0x000000, 255) });
            b.popClip();
        },
        6 => {
            try b.box(.{ .x = 10, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0x3366cc, 255), .radii = .{ 8, 8, 8, 8 }, .smooth = true });
            try b.box(.{ .x = 110, .y = 10, .w = 80, .h = 50 }, .{ .fill = c(0xe8f0ff, 255), .border = .{ 3, 3, 3, 3 }, .border_color = c(0x224488, 255), .radii = .{ 12, 12, 12, 12 }, .smooth = true });
            try b.box(.{ .x = 10, .y = 70, .w = 40, .h = 40 }, .{ .fill = c(0x339966, 255), .radii = .{ 20, 20, 20, 20 }, .smooth = true });
            try b.box(.{ .x = 70, .y = 70, .w = 60, .h = 40 }, .{ .fill = c(0xcc6633, 255), .radii = .{ 2, 14, 6, 0 }, .smooth = true });
        },
        7 => {
            try b.shadow(.{ .x = 30, .y = 25, .w = 60, .h = 50 }, .{ 12, 12, 12, 12 }, .{ .dy = 4, .blur = 10, .color = c(0x000000, 140), .smooth = true });
            try b.box(.{ .x = 30, .y = 25, .w = 60, .h = 50 }, .{ .fill = c(0xffffff, 255), .radii = .{ 12, 12, 12, 12 }, .smooth = true });
            try b.box(.{ .x = 120, .y = 25, .w = 60, .h = 50 }, .{ .fill = c(0xe8f0ff, 255), .border = .{ 1, 1, 1, 1 }, .border_color = c(0x224488, 255), .radii = .{ 10, 10, 10, 10 }, .smooth = true });
            try b.insetShadow(.{ .x = 120, .y = 25, .w = 60, .h = 50 }, .{ 10, 10, 10, 10 }, .{ 1, 1, 1, 1 }, .{ .dy = 3, .blur = 6, .color = c(0x000000, 120), .inset = true, .smooth = true });
        },
        else => unreachable,
    }
}

fn goldenCase(which: usize, scale: f32, suffix: []const u8) !void {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try build(t.allocator, &s, which, scale);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, null, &img);
    var nbuf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&nbuf, "{s}{s}", .{ names[which], suffix });
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, &s);
}

test "scene: golden box-plain at scale 1 and 2" {
    try goldenCase(0, 1, "");
    try goldenCase(0, 2, "@2");
}
test "scene: golden box-radius" {
    try goldenCase(1, 1, "");
}
test "scene: golden box-border" {
    try goldenCase(2, 1, "");
}
test "scene: golden box-gradient" {
    try goldenCase(3, 1, "");
}
test "scene: golden box-shadow" {
    try goldenCase(4, 1, "");
}
test "scene: golden box-clip" {
    try goldenCase(5, 1, "");
}
test "scene: golden box-smooth" {
    try goldenCase(6, 1, "");
}
test "scene: golden shadow-smooth" {
    try goldenCase(7, 1, "");
}

// ---- golden scenes of the drawing API ----
//
// The GPU renderers draw no mesh yet (docs/dev/drawing-api.md, step 3),
// so these scenes are not in `names`, which the GPU tests compare.

pub const draw_names = [_][]const u8{ "draw-fill", "draw-stroke", "draw-transform", "draw-zoom" };

fn rgba(rgb: u24, a: f32) [4]f32 {
    return .{ @as(f32, @floatFromInt(rgb >> 16)) / 255, @as(f32, @floatFromInt((rgb >> 8) & 0xff)) / 255, @as(f32, @floatFromInt(rgb & 0xff)) / 255, a };
}

pub fn buildDraw(gpa: std.mem.Allocator, s: *Scene, which: usize, scale: f32) !void {
    s.reset(@intFromFloat(200 * scale), @intFromFloat(120 * scale));
    var b = Builder.init(gpa, s, scale);
    try b.box(.{ .x = 0, .y = 0, .w = 200, .h = 120 }, .{ .fill = c(0xffffff, 255) });
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    switch (which) {
        // A concave star, a ring with a hole, and an ellipse at half
        // alpha over both.
        0 => {
            for (0..10) |k| {
                const a = std.math.pi * (@as(f64, @floatFromInt(k)) / 5.0 - 0.5);
                const rad: f64 = if (k % 2 == 0) 48 else 20;
                const x = 50 + rad * @cos(a);
                const y = 58 + rad * @sin(a);
                if (k == 0) try p.moveTo(gpa, x, y) else try p.lineTo(gpa, x, y);
            }
            try p.close(gpa);
            try pic.fill(gpa, &p, .{ .color = rgba(0x3366cc, 1) });
            p.segs.clearRetainingCapacity();
            try p.ellipse(gpa, 145, 55, 45, 45);
            try p.ellipse(gpa, 145, 55, 20, 20);
            try pic.fill(gpa, &p, .{ .color = rgba(0xcc6633, 1) });
            p.segs.clearRetainingCapacity();
            try p.ellipse(gpa, 100, 60, 60, 25);
            try pic.fill(gpa, &p, .{ .color = rgba(0x339966, 0.5) });
            try b.picture(&pic, .identity);
        },
        // Strokes of 1, 3, and 8 pixels with each join and cap, a dashed
        // curve, and a closed curve.
        1 => {
            const joins = [_]draw.Join{ .miter, .round, .bevel };
            const caps = [_]draw.Cap{ .butt, .round, .square };
            const widths = [_]f32{ 1, 3, 8 };
            for (0..3) |k| {
                const x: f64 = 15 + @as(f64, @floatFromInt(k)) * 45;
                p.segs.clearRetainingCapacity();
                try p.moveTo(gpa, x, 50);
                try p.lineTo(gpa, x + 15, 12);
                try p.lineTo(gpa, x + 30, 50);
                try pic.stroke(gpa, &p, .{ .width_px = widths[k], .join = joins[k], .cap = caps[k] }, .{ .color = rgba(0x222222, 1) });
            }
            p.segs.clearRetainingCapacity();
            try p.moveTo(gpa, 15, 100);
            try p.cubicTo(gpa, 50, 60, 90, 120, 130, 80);
            try pic.stroke(gpa, &p, .{ .width_px = 3, .cap = .round, .dasharray = &.{ 3, 2 } }, .{ .color = rgba(0x3366cc, 1) });
            p.segs.clearRetainingCapacity();
            try p.ellipse(gpa, 165, 70, 25, 35);
            try pic.stroke(gpa, &p, .{ .width_px = 4, .join = .round }, .{ .color = rgba(0xcc3333, 0.8) });
            try b.picture(&pic, .identity);
        },
        // One square drawn 3 times: moved, turned, and scaled. The stroke
        // keeps its width of 2 pixels.
        2 => {
            try p.rect(gpa, -15, -15, 30, 30);
            try pic.fill(gpa, &p, .{ .color = rgba(0x3366cc, 1) });
            try pic.stroke(gpa, &p, .{ .width_px = 2 }, .{ .color = rgba(0x000000, 1) });
            try b.picture(&pic, draw.Mat.translate(35, 60));
            try b.picture(&pic, draw.Mat.translate(100, 60).mul(draw.Mat.rotate(std.math.pi / 6.0)));
            try b.picture(&pic, draw.Mat.translate(165, 60).mul(draw.Mat.scale(1.5, 1.5)));
        },
        // One picture in three nodes of the scene, at the scales 1, 0.5,
        // and 2 of the node (`Node.s`), the last cut by the clip of its
        // node. The triangles are made once, at scale 1: the node moves
        // their points, and the stroke, the radii, and the border get
        // wider with it.
        3 => {
            try buildZoomPicture(gpa, &pic, &p);
            const k = b.scale;
            const zooms = [_][3]f32{ .{ 1, 4, 4 }, .{ 0.5, 70, 30 }, .{ 2, 100, -4 } };
            for (zooms, 0..) |z, i| {
                const clip: [4]f32 = if (i == 2) .{ 100 * k, 6 * k, 94 * k, 108 * k } else scene_mod.no_clip;
                const n = try b.pushNode(@round(z[1] * k), @round(z[2] * k), clip);
                s.nodes.items[n].s = z[0];
                try b.picture(&pic, .identity);
                b.popNode();
            }
        },
        else => unreachable,
    }
}

/// The picture of the golden draw-zoom, about 60 by 60 units: a round
/// rect with a border, a star, and a stroke of 2 pixels around it.
fn buildZoomPicture(gpa: std.mem.Allocator, pic: *draw.Picture, p: *draw.Path) !void {
    try pic.rect(gpa, .{ 2, 2, 56, 56 }, .{ .color = rgba(0xf2efe6, 1), .radii = @splat(8), .border_width = 2, .border_color = rgba(0x8a6d3b, 1) });
    p.segs.clearRetainingCapacity();
    for (0..10) |k| {
        const a = std.math.pi * (@as(f64, @floatFromInt(k)) / 5.0 - 0.5);
        const rad: f64 = if (k % 2 == 0) 24 else 10;
        const x = 30 + rad * @cos(a);
        const y = 31 + rad * @sin(a);
        if (k == 0) try p.moveTo(gpa, x, y) else try p.lineTo(gpa, x, y);
    }
    try p.close(gpa);
    try pic.fill(gpa, p, .{ .color = rgba(0x3366cc, 1) });
    try pic.stroke(gpa, p, .{ .width_px = 2, .join = .round }, .{ .color = rgba(0x222222, 1) });
}

fn drawGolden(which: usize, scale: f32, suffix: []const u8) !void {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try buildDraw(t.allocator, &s, which, scale);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, null, &img);
    var nbuf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&nbuf, "{s}{s}", .{ draw_names[which], suffix });
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, &s);
}

test "scene: golden draw-fill at scale 1 and 2" {
    try drawGolden(0, 1, "");
    try drawGolden(0, 2, "@2");
}
test "scene: golden draw-stroke" {
    try drawGolden(1, 1, "");
}
test "scene: golden draw-transform" {
    try drawGolden(2, 1, "");
}
test "scene: golden draw-zoom at scale 1 and 2" {
    try drawGolden(3, 1, "");
    try drawGolden(3, 2, "@2");
}

// ---- the commands of a picture: rects, states, pictures, texts, images ----

/// The fonts and the images of the golden draw-commands, in place of an
/// app: each text has the default font of 13 pixels, and the image
/// "checker" is 2 by 2 texels and "ramp" 4 by 2.
pub const DrawRes = struct {
    fonts: font_mod.Fonts,
    atlas: *atlas_mod.Atlas,
    /// The pixels of the image "big" (`bigImage`), when a test sets them.
    big: ?[]const u8 = null,

    pub fn init(atlas: *atlas_mod.Atlas) !DrawRes {
        return .{ .fonts = try font_mod.Fonts.init(t.allocator), .atlas = atlas };
    }

    pub fn deinit(d: *DrawRes) void {
        d.fonts.deinit();
    }

    pub fn res(d: *DrawRes) scene_mod.PictureRes {
        return .{ .ctx = d, .atlas = d.atlas, .text = text, .image = image, .picture = picture };
    }

    fn text(ctx: *anyopaque, _: []const u8, str: []const u8, scale: f32) ?shape_mod.Run {
        const d: *DrawRes = @ptrCast(@alignCast(ctx));
        const f = d.fonts.get(.{ .size = 13 }, scale) catch return null;
        return shape_mod.cached(&d.fonts, f, str) catch null;
    }

    const checker = [16]u8{ 204, 51, 51, 255, 255, 255, 255, 255, 255, 255, 255, 255, 51, 102, 204, 255 };
    const ramp = blk: {
        var texels: [32]u8 = undefined;
        for (0..2) |y| for (0..4) |x| {
            texels[(y * 4 + x) * 4 ..][0..4].* = .{ @intCast(x * 80), @intCast(100 + y * 100), 150, 255 };
        };
        break :blk texels;
    };

    fn image(ctx: *anyopaque, name: []const u8) ?scene_mod.ImageSrc {
        const d: *DrawRes = @ptrCast(@alignCast(ctx));
        if (std.mem.eql(u8, name, "checker")) return .{ .key = 0xd1, .width = 2, .height = 2, .rgba = &checker };
        if (std.mem.eql(u8, name, "ramp")) return .{ .key = 0xd2, .width = 4, .height = 2, .rgba = &ramp };
        if (std.mem.eql(u8, name, "big")) if (d.big) |texels| return .{ .key = 0xd3, .width = big_w, .height = big_h, .rgba = texels };
        return null;
    }

    fn picture(_: *anyopaque, _: []const u8) ?*draw.Picture {
        return null;
    }
};

/// The size of the image "big", wider than the image page.
pub const big_w = 1200;
pub const big_h = 240;

/// The texel of the image "big" at x, y: stripes and a grid, so a seam
/// of two tiles shows.
pub fn bigTexel(x: u32, y: u32) [4]u8 {
    const grid = x % 50 == 0 or y % 40 == 0;
    if (grid) return .{ 20, 20, 30, 255 };
    return .{ @intCast((x * 7 + y * 3) % 256), @intCast((x / 4 + y) % 200 + 40), @intCast((y * 5 + x / 10) % 256), 255 };
}

/// The pixels of the image "big"; the caller frees them.
pub fn bigImage(gpa: std.mem.Allocator) ![]u8 {
    const texels = try gpa.alloc(u8, big_w * big_h * 4);
    for (0..big_h) |y| for (0..big_w) |x| {
        texels[(y * big_w + x) * 4 ..][0..4].* = bigTexel(@intCast(x), @intCast(y));
    };
    return texels;
}

/// The scene of the golden image-tiles: the image "big", 1200 by 240
/// texels, larger than the image page, at its size with its middle in
/// view, then the whole of it in a strip with the bilinear filter, and a
/// part of it at twice its size with the nearest filter.
pub fn buildImageTiles(gpa: std.mem.Allocator, s: *Scene, scale: f32, res: *const scene_mod.PictureRes) !void {
    s.reset(@intFromFloat(240 * scale), @intFromFloat(160 * scale));
    var b = Builder.init(gpa, s, scale);
    try b.box(.{ .x = 0, .y = 0, .w = 240, .h = 160 }, .{ .fill = c(0xffffff, 255) });
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    try pic.push(gpa, .{ .clip = .{ 0, 0, 240, 60 } });
    try pic.image(gpa, "big", .{ -600, -40, big_w, big_h }, .{});
    try pic.pop(gpa);
    try pic.image(gpa, "big", .{ 10, 66, 220, 44 }, .{});
    try pic.push(gpa, .{ .clip = .{ 0, 116, 240, 44 } });
    try pic.image(gpa, "big", .{ -2 * 110, 116 - 2 * 30, 2 * big_w, 2 * big_h }, .{ .nearest = true });
    try pic.pop(gpa);
    try b.pictureWith(&pic, .identity, res);
}

fn imageTilesGolden(scale: f32, suffix: []const u8) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try DrawRes.init(&atlas);
    defer dr.deinit();
    const big = try bigImage(t.allocator);
    defer t.allocator.free(big);
    dr.big = big;
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try buildImageTiles(t.allocator, &s, scale, &res);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    if (scale == 1) {
        // The image at its size: each pixel is its texel, across the
        // edges of the tiles.
        var y: u32 = 0;
        while (y < 60) : (y += 1) {
            var x: u32 = 0;
            while (x < 240) : (x += 1) try t.expectEqual(bigTexel(x + 600, y + 40), px(img, x, y));
        }
        // Tiles of 126 texels: 3 by 1 in view, 10 by 2 for the strip,
        // and 2 by 1 at twice the size.
        var quads: usize = 0;
        for (s.quads.items) |q| {
            if (q.kind == @backingInt(scene_mod.Kind.image)) quads += 1;
        }
        try t.expectEqual(@as(usize, 3 + 20 + 2), quads);
    }
    var nbuf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&nbuf, "image-tiles{s}", .{suffix});
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, &s);
}

test "scene: golden image-tiles at scale 1 and 2" {
    try imageTilesGolden(1, "");
    try imageTilesGolden(2, "@2");
}

test "scene: an image larger than the page shows each of its texels (ztk#2530)" {
    const gpa = t.allocator;
    var atlas = atlas_mod.Atlas.init(gpa);
    defer atlas.deinit();
    const side = 1400;
    const texels = try gpa.alloc(u8, side * side * 4);
    defer gpa.free(texels);
    for (0..side) |y| for (0..side) |x| {
        texels[(y * side + x) * 4 ..][0..4].* = bigTexel(@intCast(x), @intCast(y));
    };
    var s: Scene = .{};
    defer s.deinit(gpa);
    s.reset(side, side);
    var b = Builder.init(gpa, &s, 1);
    const src: scene_mod.ImageSrc = .{ .key = 7, .width = side, .height = side, .rgba = texels };
    atlas.beginPaint();
    while (true) {
        s.reset(side, side);
        b = Builder.init(gpa, &s, 1);
        try t.expect(try b.imageTiles(&atlas, src, .{ 0, 0, side, side }, 1, false));
        if (!atlas.paintAgain()) break;
    }
    try t.expectEqual(0, atlas.images_reduced);
    var img = try newImage(gpa, side, side);
    defer gpa.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    for (0..side) |y| for (0..side) |x| try t.expectEqual(bigTexel(@intCast(x), @intCast(y)), px(img, @intCast(x), @intCast(y)));
    // A corner of it in view is 4 tiles.
    s.reset(side, side);
    b = Builder.init(gpa, &s, 1);
    b.clip = .{ 0, 0, 200, 200 };
    try t.expect(try b.imageTiles(&atlas, src, .{ 0, 0, side, side }, 1, false));
    try t.expectEqual(4, s.quads.items.len);
}

test "scene: an image with more texels in view than the page has room for is at half of its size (ztk#2530)" {
    const gpa = t.allocator;
    var atlas = atlas_mod.Atlas.init(gpa);
    defer atlas.deinit();
    const w = 2101;
    const h = 1001;
    const texels = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(texels);
    // Blocks of 2 by 2: a red texel and three clear ones with another color.
    for (0..h) |y| for (0..w) |x| {
        texels[(y * w + x) * 4 ..][0..4].* = if (x % 2 == 0 and y % 2 == 0) .{ 200, 0, 0, 255 } else .{ 0, 255, 0, 0 };
    };
    var s: Scene = .{};
    defer s.deinit(gpa);
    s.reset(w, h);
    var b = Builder.init(gpa, &s, 1);
    const src: scene_mod.ImageSrc = .{ .key = 7, .width = w, .height = h, .rgba = texels };
    try t.expect(try b.imageTiles(&atlas, src, .{ 0, 0, w, h }, 1, true));
    try t.expectEqual(1, atlas.images_reduced);
    // 1051 by 501 texels in tiles of 126, and the mean takes no color of a
    // clear texel.
    try t.expectEqual(9 * 4, s.quads.items.len);
    const uv = s.quads.items[0].uv;
    const page = atlas.imagePage();
    const at = (@as(usize, @intFromFloat(uv[1])) * atlas_mod.Atlas.page_size + @as(usize, @intFromFloat(uv[0]))) * 4;
    try t.expectEqual([4]u8{ 200, 0, 0, 64 }, page[at..][0..4].*);
    // The tiles cover the whole rect, up to its far corner.
    const q = s.quads.items[s.quads.items.len - 1].rect;
    try t.expectEqual([2]f32{ w, h }, [2]f32{ q[0] + q[2], q[1] + q[3] });
    // On a small place the screen could not show more: no word about it.
    atlas.beginPaint();
    try t.expect(try b.imageTiles(&atlas, src, .{ 0, 0, 800, 400 }, 1, false));
    try t.expectEqual(0, atlas.images_reduced);
}

test "scene: a photo larger than its window keeps each texel while it scrolls (ztk#2530)" {
    const gpa = t.allocator;
    const w = 4000;
    const h = 2400;
    const texels = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(texels);
    @memset(texels, 200);
    var s: Scene = .{};
    defer s.deinit(gpa);
    const src: scene_mod.ImageSrc = .{ .key = 7, .width = w, .height = h, .rgba = texels };
    for ([_][2]u32{ .{ 1920, 1080 }, .{ 1680, 1050 }, .{ 1080, 1920 }, .{ 1440, 1440 } }) |view| {
        var atlas = atlas_mod.Atlas.init(gpa);
        defer atlas.deinit();
        for ([_]f32{ 0, 1, 50, 63.5, 125, 126, 410 }) |off| {
            atlas.beginPaint();
            while (true) {
                s.reset(view[0], view[1]);
                var b = Builder.init(gpa, &s, 1);
                b.clip = .{ 0, 0, @floatFromInt(view[0]), @floatFromInt(view[1]) };
                try t.expect(try b.imageTiles(&atlas, src, .{ -off, -off, w, h }, 1, false));
                if (!atlas.paintAgain()) break;
            }
            try t.expectEqual(0, atlas.images_reduced);
            try t.expectEqual(0, atlas.images_dropped);
        }
    }
    // A view with more texels than the limit has the half size at each place.
    for ([_]f32{ 0, 1, 63.5, 125 }) |off| {
        var atlas = atlas_mod.Atlas.init(gpa);
        defer atlas.deinit();
        s.reset(2560, 1440);
        var b = Builder.init(gpa, &s, 1);
        b.clip = .{ 0, 0, 2560, 1440 };
        try t.expect(try b.imageTiles(&atlas, src, .{ -off, -off, w, h }, 1, false));
        try t.expectEqual(1, atlas.images_reduced);
    }
}

/// The scene of the golden draw-commands: box rects with radii, smooth
/// corners, and borders, a turned rect, a clip, an opacity, a picture
/// drawn twice inside another, texts at scale 1 and 1.5, and images with
/// the nearest and the bilinear filter.
pub fn buildDrawCommands(gpa: std.mem.Allocator, s: *Scene, scale: f32, res: *const scene_mod.PictureRes) !void {
    s.reset(@intFromFloat(200 * scale), @intFromFloat(120 * scale));
    var b = Builder.init(gpa, s, scale);
    try b.box(.{ .x = 0, .y = 0, .w = 200, .h = 120 }, .{ .fill = c(0xffffff, 255) });
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var sym: draw.Picture = .{};
    defer sym.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try pic.rect(gpa, .{ 10, 10, 50, 30 }, .{ .color = rgba(0x3366cc, 1), .radii = @splat(6), .border_width = 2, .border_color = rgba(0xcc3333, 1) });
    try pic.rect(gpa, .{ 70, 10, 50, 30 }, .{ .color = rgba(0x339966, 1), .radii = @splat(12), .smooth = true });
    try pic.push(gpa, .{ .transform = draw.Mat.translate(155, 28).mul(draw.Mat.rotate(std.math.pi / 8.0)) });
    try pic.rect(gpa, .{ -22, -12, 44, 24 }, .{ .color = rgba(0xee9933, 1), .radii = @splat(5), .border_width = 2, .border_color = rgba(0x222222, 1) });
    try pic.pop(gpa);
    try pic.push(gpa, .{ .clip = .{ 10, 50, 40, 20 } });
    try pic.rect(gpa, .{ 0, 44, 80, 40 }, .{ .color = rgba(0x8844aa, 1) });
    try pic.pop(gpa);
    try pic.push(gpa, .{ .opacity = 0.5 });
    try pic.rect(gpa, .{ 60, 50, 30, 24 }, .{ .color = rgba(0x3366cc, 1) });
    try pic.rect(gpa, .{ 75, 58, 30, 24 }, .{ .color = rgba(0xcc3333, 1) });
    try pic.pop(gpa);
    try p.moveTo(gpa, 0, -10);
    try p.lineTo(gpa, 10, 8);
    try p.lineTo(gpa, -10, 8);
    try p.close(gpa);
    try sym.fill(gpa, &p, .{ .color = rgba(0x226688, 1) });
    try sym.rect(gpa, .{ -3, -3, 6, 6 }, .{ .color = rgba(0xffcc00, 1) });
    try pic.picture(gpa, .{ .ptr = &sym }, draw.Mat.translate(130, 65));
    try pic.picture(gpa, .{ .ptr = &sym }, draw.Mat.translate(160, 65).mul(draw.Mat.scale(1.5, 1.5)));
    try pic.text(gpa, 10, 100, "ztk 12", .{ .color = rgba(0x000000, 1) });
    try pic.push(gpa, .{ .transform = draw.Mat.translate(60, 110).mul(draw.Mat.scale(1.5, 1.5)) });
    try pic.text(gpa, 0, 0, "Aa", .{ .color = rgba(0xcc3333, 1) });
    try pic.pop(gpa);
    try pic.image(gpa, "checker", .{ 120, 92, 16, 16 }, .{ .nearest = true });
    try pic.image(gpa, "ramp", .{ 145, 92, 40, 20 }, .{ .opacity = 0.8 });
    try b.pictureWith(&pic, .identity, res);
}

fn drawCommandsGolden(scale: f32, suffix: []const u8) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try buildDrawCommands(t.allocator, &s, scale, &res);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    var nbuf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&nbuf, "draw-commands{s}", .{suffix});
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, &s);
}

test "scene: golden draw-commands at scale 1 and 2" {
    try drawCommandsGolden(1, "");
    try drawCommandsGolden(2, "@2");
}

/// The scene of the golden text-turned: a line of text turned by 0, 30,
/// 90, 180, and -45 degrees and at 1.5 times its size turned by 60, each
/// as glyph quads of glyphs turned in the atlas, with a dot at its start.
pub fn buildTextTurned(gpa: std.mem.Allocator, s: *Scene, scale: f32, res: *const scene_mod.PictureRes) !void {
    s.reset(@intFromFloat(200 * scale), @intFromFloat(160 * scale));
    var b = Builder.init(gpa, s, scale);
    try b.box(.{ .x = 0, .y = 0, .w = 200, .h = 160 }, .{ .fill = c(0xffffff, 255) });
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    const turns = [_]struct { x: f64, y: f64, deg: f64, k: f64 }{
        .{ .x = 10, .y = 20, .deg = 0, .k = 1 },
        .{ .x = 10, .y = 90, .deg = -30, .k = 1 },
        .{ .x = 110, .y = 150, .deg = -90, .k = 1 },
        .{ .x = 190, .y = 40, .deg = 180, .k = 1 },
        .{ .x = 120, .y = 60, .deg = 45, .k = 1 },
        .{ .x = 20, .y = 150, .deg = -60, .k = 1.5 },
    };
    for (turns) |tn| {
        const m = draw.Mat.translate(tn.x, tn.y).mul(draw.Mat.rotate(tn.deg * std.math.pi / 180.0)).mul(draw.Mat.scale(tn.k, tn.k));
        try pic.push(gpa, .{ .transform = m });
        try pic.text(gpa, 0, 0, "Turn 42", .{ .color = rgba(0x202040, 1) });
        try pic.pop(gpa);
        // A level box, so the scene has no mesh and the GPU check is exact.
        try pic.rect(gpa, .{ tn.x - 1.5, tn.y - 1.5, 3, 3 }, .{ .color = rgba(0xcc3333, 1) });
    }
    try b.pictureWith(&pic, .identity, res);
}

fn textTurnedGolden(scale: f32, suffix: []const u8) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try buildTextTurned(t.allocator, &s, scale, &res);
    var glyphs: usize = 0;
    for (s.quads.items) |q| {
        if (q.kind == @backingInt(scene_mod.Kind.glyph)) glyphs += 1;
    }
    // "Turn 42" has 6 glyphs with ink in each of 6 texts.
    try t.expectEqual(@as(usize, 36), glyphs);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    var nbuf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&nbuf, "text-turned{s}", .{suffix});
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, &s);
}

test "scene: golden text-turned at scale 1 and 2" {
    try textTurnedGolden(1, "");
    try textTurnedGolden(2, "@2");
}

test "scene: a turn of a glyph rounds to a step of the atlas, and a level turn is 0" {
    try t.expectEqual(@as(u16, 0), Builder.turnOf(1, 0));
    try t.expectEqual(@as(u16, atlas_mod.Atlas.turn_steps / 4), Builder.turnOf(0, -1));
    try t.expectEqual(@as(u16, atlas_mod.Atlas.turn_steps * 3 / 4), Builder.turnOf(0, 1));
    try t.expectEqual(@as(u16, atlas_mod.Atlas.turn_steps / 2), Builder.turnOf(-1, 0));
}

test "scene: a rect of a picture is a box quad until a rotation, then a mesh" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(100, 100);
    var b = Builder.init(t.allocator, &s, 1);
    var pic: draw.Picture = .{};
    defer pic.deinit(t.allocator);
    try pic.rect(t.allocator, .{ 0, 0, 20, 10 }, .{ .radii = @splat(3) });
    try b.picture(&pic, draw.Mat.translate(10, 10).mul(draw.Mat.scale(2, 2)));
    try t.expectEqual(@as(usize, 1), s.quads.items.len);
    try t.expectEqual(@backingInt(scene_mod.Kind.box), s.quads.items[0].kind);
    try t.expectEqual([4]f32{ 10, 10, 40, 20 }, s.quads.items[0].rect);
    try t.expectEqual(@as(f32, 6), s.quads.items[0].radii[0]);
    try b.picture(&pic, draw.Mat.translate(50, 50).mul(draw.Mat.rotate(0.5)));
    try t.expectEqual(@as(usize, 2), s.quads.items.len);
    try t.expectEqual(@backingInt(scene_mod.Kind.mesh), s.quads.items[1].kind);
}

test "scene: a push clips and fades until its pop, and a picture that draws itself ends" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(100, 100);
    var b = Builder.init(t.allocator, &s, 1);
    b.cull = false;
    var pic: draw.Picture = .{};
    defer pic.deinit(t.allocator);
    try pic.push(t.allocator, .{ .clip = .{ 5, 5, 10, 10 }, .opacity = 0.5, .transform = draw.Mat.translate(1, 0) });
    try pic.rect(t.allocator, .{ 0, 0, 20, 20 }, .{});
    try pic.pop(t.allocator);
    try pic.rect(t.allocator, .{ 0, 0, 20, 20 }, .{});
    try pic.picture(t.allocator, .{ .ptr = &pic }, .identity);
    try b.picture(&pic, .identity);
    const q = s.quads.items;
    try t.expectEqual([4]f32{ 5, 5, 10, 10 }, q[0].clip);
    try t.expectEqual([4]f32{ 1, 0, 20, 20 }, q[0].rect);
    try t.expectEqual(@as(f32, 0.5), q[0].params[3]);
    try t.expectEqual(b.clip, q[1].clip);
    try t.expectEqual(@as(f32, 1), q[1].params[3]);
    // Each level draws its two rects, and the levels end at the depth limit.
    try t.expectEqual(@as(usize, 2 * (draw.Picture.max_depth + 1)), q.len);
}

test "scene: a mesh quad changes with its points" {
    var s1: Scene = .{};
    defer s1.deinit(t.allocator);
    var s2: Scene = .{};
    defer s2.deinit(t.allocator);
    try buildDraw(t.allocator, &s1, 2, 1);
    try buildDraw(t.allocator, &s2, 2, 1);
    // The same build gives the same quads, byte for byte.
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(s1.quads.items), std.mem.sliceAsBytes(s2.quads.items));
    // Quad 0 is the background; 1 and 3 are the fills of the moved and
    // the turned square: other points, another hash.
    try t.expectEqual(scene_mod.Kind.mesh, @as(scene_mod.Kind, @fromBackingInt(@intCast(s1.quads.items[1].kind))));
    try t.expect(@as(u32, @bitCast(s1.quads.items[1].uv[0])) != @as(u32, @bitCast(s1.quads.items[3].uv[0])));
}

test "scene: expectGolden fails on a changed pixel and writes the extra files" {
    // In update mode expectGolden would write the changed image over the golden file.
    if (t.environ.contains(t.allocator, "ZTK_UPDATE_GOLDEN") catch false) return error.SkipZigTest;
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try build(t.allocator, &s, 0, 1);
    var img = try newImage(t.allocator, s.width, s.height);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, null, &img);
    img.pixels[(5 * img.width + 5) * 4] ^= 0x10;
    try t.expectError(error.GoldenMismatch, testing_h.expectGolden("box-plain", img, .{ .quiet = true }));
    const build_options = @import("build_options");
    var buf: [512]u8 = undefined;
    for ([_][]const u8{ ".actual.png", ".diff.png" }) |suffix| {
        const path = try std.fmt.bufPrint(&buf, "{s}/tests/golden/box-plain{s}", .{ build_options.repo_root, suffix });
        try std.Io.Dir.cwd().deleteFile(t.io, path);
    }
    // A tolerance of one level in each channel does not accept 16.
    try t.expectError(error.GoldenMismatch, testing_h.expectGolden("box-plain", img, .{ .max_level = 8, .quiet = true }));
    for ([_][]const u8{ ".actual.png", ".diff.png" }) |suffix| {
        const path = try std.fmt.bufPrint(&buf, "{s}/tests/golden/box-plain{s}", .{ build_options.repo_root, suffix });
        try std.Io.Dir.cwd().deleteFile(t.io, path);
    }
}

/// A scene of 200 by 120 pixels with a root box and a group of boxes
/// that moves by (DX, DY): in a node, or, with `by_hand`, with the
/// origin and the clip of the builder.
pub fn buildMoved(gpa: std.mem.Allocator, s: *Scene, dx: i32, dy: i32, by_hand: bool) !void {
    return buildMovedOn(gpa, s, dx, dy, by_hand, false);
}

/// As `buildMoved`; `flat_bg` has one opaque color under the group.
pub fn buildMovedOn(gpa: std.mem.Allocator, s: *Scene, dx: i32, dy: i32, by_hand: bool, flat_bg: bool) !void {
    s.reset(200, 120);
    var b = Builder.init(gpa, s, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 200, .h = 120 }, .{ .fill = c(0xffffff, 255), .fill2 = if (flat_bg) null else c(0xccddee, 255) });
    const view: geom.Rect = .{ .x = 20, .y = 15, .w = 150, .h = 90 };
    if (by_hand) {
        b.pushClip(view);
        b.pushOffset(dx, dy);
    } else {
        _ = try b.pushNode(@floatFromInt(dx), @floatFromInt(dy), .{ 20, 15, 150, 90 });
    }
    try b.shadow(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ 6, 6, 6, 6 }, .{ .dy = 3, .blur = 8, .color = c(0x000000, 100) });
    try b.box(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ .fill = c(0x3366cc, 255), .fill2 = c(0x99ccff, 255), .radii = .{ 6, 6, 6, 6 }, .border = .{ 2, 2, 2, 2 }, .border_color = c(0x112244, 255) });
    try b.box(.{ .x = 110, .y = 60, .w = 50, .h = 50 }, .{ .fill = c(0xcc6633, 200), .radii = .{ 25, 25, 25, 25 } });
    b.pushClip(.{ .x = 60, .y = 50, .w = 70, .h = 40 });
    try b.box(.{ .x = 50, .y = 45, .w = 90, .h = 30 }, .{ .fill = c(0x339966, 255) });
    b.popClip();
    if (by_hand) {
        b.popOffset();
        b.popClip();
    } else b.popNode();
    try b.box(.{ .x = 0, .y = 110, .w = 200, .h = 10 }, .{ .fill = c(0x222222, 255) });
}

/// A scene with a turned group (`Builder.pushTransform`): the boxes of
/// `buildMoved` turned by DEG about (100, 60) and scaled by K, cut to
/// the view after the map.
pub fn buildTurned(gpa: std.mem.Allocator, s: *Scene, deg: f32, k: f32) !void {
    s.reset(200, 120);
    var b = Builder.init(gpa, s, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 200, .h = 120 }, .{ .fill = c(0xffffff, 255), .fill2 = c(0xccddee, 255) });
    b.pushClip(.{ .x = 10, .y = 5, .w = 180, .h = 100 });
    const rad = deg * std.math.pi / 180;
    const ca = @cos(rad) * k;
    const sa = @sin(rad) * k;
    // About (100, 60): x' = A (x - o) + o.
    try b.pushTransform(.{ ca, sa, -sa, ca, 100 - ca * 100 + sa * 60, 60 - sa * 100 - ca * 60 });
    try b.shadow(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ 6, 6, 6, 6 }, .{ .dy = 3, .blur = 8, .color = c(0x000000, 100) });
    try b.box(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ .fill = c(0x3366cc, 255), .fill2 = c(0x99ccff, 255), .radii = .{ 6, 6, 6, 6 }, .border = .{ 2, 2, 2, 2 }, .border_color = c(0x112244, 255) });
    try b.box(.{ .x = 110, .y = 60, .w = 50, .h = 50 }, .{ .fill = c(0xcc6633, 200), .radii = .{ 25, 25, 25, 25 } });
    b.pushClip(.{ .x = 60, .y = 50, .w = 70, .h = 40 });
    try b.box(.{ .x = 50, .y = 45, .w = 90, .h = 30 }, .{ .fill = c(0x339966, 255) });
    b.popClip();
    b.popTransform();
    b.popClip();
    try b.box(.{ .x = 0, .y = 110, .w = 200, .h = 10 }, .{ .fill = c(0x222222, 255) });
}

test "scene: a node that moves draws what the same quads moved by hand draw" {
    const gpa = t.allocator;
    const shifts = [_][2]i32{ .{ 0, 0 }, .{ 13, -7 }, .{ -40, 25 }, .{ 100, 100 }, .{ -300, 5 } };
    for (shifts) |sh| {
        var a: Scene = .{};
        defer a.deinit(gpa);
        var b: Scene = .{};
        defer b.deinit(gpa);
        try buildMoved(gpa, &a, sh[0], sh[1], false);
        try buildMoved(gpa, &b, sh[0], sh[1], true);
        try t.expect(a.hasNodes());
        var ia = try newImage(gpa, 200, 120);
        defer gpa.free(ia.pixels);
        var ib = try newImage(gpa, 200, 120);
        defer gpa.free(ib.pixels);
        cpu.render(&a, null, &ia);
        cpu.render(&b, null, &ib);
        try t.expectEqualSlices(u8, ib.pixels, ia.pixels);
    }
}

/// The fills of `buildDraw` 0 on white, in a node at (DX, DY).
fn buildMeshNode(gpa: std.mem.Allocator, s: *Scene, dx: f32, dy: f32) !void {
    s.reset(260, 180);
    var b = Builder.init(gpa, s, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 260, .h = 180 }, .{ .fill = c(0xffffff, 255) });
    _ = try b.pushNode(dx, dy, scene_mod.no_clip);
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.ellipse(gpa, 70, 60, 45, 30);
    try pic.fill(gpa, &p, .{ .color = rgba(0x3366cc, 1) });
    p.segs.clearRetainingCapacity();
    try p.ellipse(gpa, 110, 70, 30, 30);
    try pic.fill(gpa, &p, .{ .color = rgba(0xcc6633, 0.5) });
    try b.picture(&pic, .identity);
    b.popNode();
}

test "scene: a mesh in a node that moves draws as it does at its place" {
    const gpa = t.allocator;
    const shifts = [_][2]i32{ .{ 13, -7 }, .{ -20, 31 }, .{ 60, 50 } };
    var a: Scene = .{};
    defer a.deinit(gpa);
    try buildMeshNode(gpa, &a, 0, 0);
    var ia = try newImage(gpa, 260, 180);
    defer gpa.free(ia.pixels);
    cpu.render(&a, null, &ia);
    for (shifts) |sh| {
        var b: Scene = .{};
        defer b.deinit(gpa);
        try buildMeshNode(gpa, &b, @floatFromInt(sh[0]), @floatFromInt(sh[1]));
        try t.expect(b.hasNodes());
        var ib = try newImage(gpa, 260, 180);
        defer gpa.free(ib.pixels);
        cpu.render(&b, null, &ib);
        // Each pixel of the moved image that has a source in the first
        // differs by at most 1 level: a point plus a whole pixel rounds
        // as a float32.
        var worst: u8 = 0;
        for (0..180) |y| for (0..260) |x| {
            const sx = @as(i32, @intCast(x)) - sh[0];
            const sy = @as(i32, @intCast(y)) - sh[1];
            if (sx < 0 or sy < 0 or sx >= 260 or sy >= 180) continue;
            const pa = px(ia, @intCast(sx), @intCast(sy));
            const pb = px(ib, @intCast(x), @intCast(y));
            for (pa, pb) |u, v| worst = @max(worst, if (u > v) u - v else v - u);
        };
        try t.expect(worst <= 1);
    }
    // The vertices for a GPU move with the node too.
    var b: Scene = .{};
    defer b.deinit(gpa);
    try buildMeshNode(gpa, &b, 13, -7);
    var va: std.ArrayList(meshgpu.Vert) = .empty;
    defer va.deinit(gpa);
    var vb: std.ArrayList(meshgpu.Vert) = .empty;
    defer vb.deinit(gpa);
    for (a.quads.items, b.quads.items) |*qa, *qb| {
        if (qa.kind != @backingInt(scene_mod.Kind.mesh)) continue;
        try meshgpu.append(gpa, &a, qa, 0, &va);
        try meshgpu.append(gpa, &b, qb, 0, &vb);
    }
    try t.expect(va.items.len > 0);
    try t.expectEqual(va.items.len, vb.items.len);
    for (va.items, vb.items) |u, v| {
        try t.expectApproxEqAbs(u.pos[0] + 13, v.pos[0], 1e-3);
        try t.expectApproxEqAbs(u.pos[1] - 7, v.pos[1], 1e-3);
    }
}

test "scene: a cpu back image shifts the pixels of a node that moves, and draws the strip" {
    const gpa = t.allocator;
    var back: @import("../render/cpuframe.zig").Back = .{};
    defer back.deinit(gpa);
    var a: Scene = .{};
    defer a.deinit(gpa);
    try buildMovedOn(gpa, &a, 0, 0, false, true);
    _ = try back.draw(gpa, &a, null, &.{});
    // A flat background lets the back image shift: the damage is the clip, not more.
    const shifts = [_][2]i32{ .{ 0, -7 }, .{ 0, 13 }, .{ 5, 5 }, .{ -11, 0 }, .{ 0, 200 }, .{ 1, -1 }, .{ 0, 0 } };
    var shifted: usize = 0;
    var tx: i32 = 0;
    var ty: i32 = 0;
    for (shifts) |sh| {
        tx += sh[0];
        ty += sh[1];
        a.nodes.items[1].tx = @floatFromInt(tx);
        a.nodes.items[1].ty = @floatFromInt(ty);
        const drawn = try back.draw(gpa, &a, null, &.{});
        if (drawn.damage.n == 1 and drawn.damage.pixels() == 150 * 90) shifted += 1;
        var want: Scene = .{};
        defer want.deinit(gpa);
        try buildMovedOn(gpa, &want, tx, ty, true, true);
        var img = try newImage(gpa, 200, 120);
        defer gpa.free(img.pixels);
        cpu.render(&want, null, &img);
        try t.expectEqualSlices(u8, img.pixels, back.image.?.pixels);
    }
    try t.expect(shifted >= 5);
    // A background with a gradient does not shift: the frame is still exact.
    var g: Scene = .{};
    defer g.deinit(gpa);
    var back2: @import("../render/cpuframe.zig").Back = .{};
    defer back2.deinit(gpa);
    try buildMoved(gpa, &g, 0, 0, false);
    _ = try back2.draw(gpa, &g, null, &.{});
    g.nodes.items[1].ty = 9;
    _ = try back2.draw(gpa, &g, null, &.{});
    var want: Scene = .{};
    defer want.deinit(gpa);
    try buildMoved(gpa, &want, 0, 9, true);
    var img = try newImage(gpa, 200, 120);
    defer gpa.free(img.pixels);
    cpu.render(&want, null, &img);
    try t.expectEqualSlices(u8, img.pixels, back2.image.?.pixels);
}

test "cpu: headless draw gives an image" {
    var h: testing_h.Harness = undefined;
    try h.init();
    defer h.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(20, 20);
    var b = Builder.init(t.allocator, &s, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 20, .h = 20 }, .{ .fill = c(0x00ff00, 255) });
    const target = h.head.platform().target(h.win);
    const frame: scene_mod.Frame = .{ .scene = s };
    try target.draw(target.ctx, &frame);
    try t.expectEqual(@as(u32, 1), h.head.frames_drawn);
    const im = h.head.image(h.win).?;
    try t.expectEqual([4]u8{ 0, 255, 0, 255 }, px(im, 3, 3));
}

test "cpu-speed: 10000 boxes of 100 by 30 in 1920 by 1080" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(1920, 1080);
    var b = Builder.init(t.allocator, &s, 1);
    var i: i32 = 0;
    while (i < 10000) : (i += 1) {
        const x = @mod(i * 37, 1820);
        const y = @mod(i * 53, 1050);
        try b.box(.{ .x = x, .y = y, .w = 100, .h = 30 }, .{ .fill = c(@intCast(@mod(i * 7919, 0xffffff)), 255), .radii = .{ 4, 4, 4, 4 }, .border = .{ 1, 1, 1, 1 }, .border_color = c(0x333333, 255) });
    }
    var img = try newImage(t.allocator, 1920, 1080);
    defer t.allocator.free(img.pixels);
    const t0 = std.Io.Clock.awake.now(t.io);
    cpu.render(&s, null, &img);
    const ns = t0.untilNow(t.io, .awake).toNanoseconds();
    tst.note("cpu-speed: {d:.1} ms ({s})", .{ @as(f64, @floatFromInt(ns)) / 1e6, @tagName(@import("builtin").mode) });
}

/// A list in a node scrolled to (DX, DY), over a background of one color
/// (or a gradient with GRADIENT_BG), with a bar over the node.
pub fn buildScrollScene(gpa: std.mem.Allocator, s: *Scene, dx: f32, dy: f32, gradient_bg: bool) !void {
    s.reset(300, 240);
    var b = scene_mod.Builder.init(gpa, s, 1);
    const bg: geom.Color = .{ .r = 240, .g = 236, .b = 228 };
    const navy: geom.Color = .{ .r = 30, .g = 58, .b = 138 };
    const gold: geom.Color = .{ .r = 192, .g = 160, .b = 32 };
    if (gradient_bg) {
        try b.box(.{ .x = 0, .y = 0, .w = 300, .h = 240 }, .{ .fill = navy, .fill2 = gold, .gradient_angle_deg = 160 });
    } else try b.box(.{ .x = 0, .y = 0, .w = 300, .h = 240 }, .{ .fill = bg });
    _ = try b.pushNode(dx, dy, .{ 20, 30, 250, 180 });
    for (0..12) |i| {
        const y: i32 = @intCast(30 + i * 40);
        const fi: f32 = @floatFromInt(i);
        try b.box(.{ .x = 25, .y = y, .w = 230, .h = 34 }, .{ .fill = .{ .r = @intFromFloat(40 + fi * 15), .g = 90, .b = 160 }, .fill2 = gold, .gradient_angle_deg = 90, .radii = .{ 8, 8, 8, 8 }, .border = .{ 1, 1, 1, 1 }, .border_color = navy });
        try b.box(.{ .x = 35, .y = y + 6, .w = 80, .h = 20 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255, .a = 90 }, .radii = .{ 10, 10, 10, 10 } });
    }
    b.popNode();
    // A bar over the right edge of the list, which does not scroll.
    try b.box(.{ .x = 260, .y = 40, .w = 8, .h = 60 }, .{ .fill = .{ .r = 0, .g = 0, .b = 0, .a = 120 }, .radii = .{ 4, 4, 4, 4 } });
}

/// Opaque boxes with round corners, borders, fractional and whole edges,
/// clips, a moved node, and boxes that hide others: what `cull` splits and
/// leaves out.
pub fn buildShortcutScene(gpa: std.mem.Allocator, s: *Scene, variant: usize) !void {
    s.reset(400, 300);
    // At 1 the boxes are on whole pixels, and `slice` cuts them. At 1.25
    // the edges of most boxes fall between pixels, and `split` cuts them
    // into strips.
    var b = scene_mod.Builder.init(gpa, s, if (variant % 2 == 0) 1 else 1.25);
    const fv: f32 = @floatFromInt(variant);
    const iv: i32 = @intCast(variant);
    // A background of 3 stops at 135 degrees, in two parts, then boxes that the later big box hides.
    const navy: geom.Color = .{ .r = 30, .g = 58, .b = 138 };
    const gold: geom.Color = .{ .r = 192, .g = 160, .b = 32 };
    const green: geom.Color = .{ .r = 6, .g = 105, .b = 76 };
    try b.box(.{ .x = 0, .y = 0, .w = 320, .h = 240 }, .{ .fill = navy, .fill2 = gold, .gradient_angle_deg = 135, .window = .{ 0, 0.5, 0 } });
    try b.box(.{ .x = 0, .y = 0, .w = 320, .h = 240 }, .{ .fill = gold, .fill2 = green, .gradient_angle_deg = 135, .window = .{ 0.5, 1, 1 } });
    // An opaque card with a gradient and round corners, one with a border, and a translucent one.
    try b.box(.{ .x = 100 + iv, .y = 180, .w = 120, .h = 50 }, .{ .fill = gold, .fill2 = navy, .gradient_angle_deg = 160, .radii = .{ 9, 9, 9, 9 } });
    try b.box(.{ .x = 240, .y = 150, .w = 70, .h = 80 }, .{ .fill = green, .fill2 = gold, .radii = .{ 5, 5, 5, 5 }, .border = .{ 2, 2, 2, 2 }, .border_color = navy });
    try b.box(.{ .x = 60, .y = 100, .w = 90, .h = 60 }, .{ .fill = gold, .fill2 = .{ .r = 6, .g = 105, .b = 76, .a = 100 }, .gradient_angle_deg = 90 });
    try b.box(.{ .x = 40, .y = 40, .w = 30, .h = 20 }, .{ .fill = .{ .r = 200, .g = 0, .b = 0 }, .radii = .{ 4, 4, 4, 4 } });
    try b.box(.{ .x = 15, .y = 13, .w = 141 + iv, .h = 91 }, .{ .fill = .{ .r = 240, .g = 240, .b = 230 }, .radii = .{ 12, 3, 20, 0 }, .border = .{ 2, 3, 1, 4 }, .border_color = .{ .r = 10, .g = 10, .b = 10 } });
    try b.box(.{ .x = 170, .y = 20, .w = 130, .h = 100 }, .{ .fill = .{ .r = 6, .g = 105, .b = 76 }, .radii = .{ 16, 16, 16, 16 } });
    // Translucent rounded boxes, one with a border and an opacity: the
    // solid pipeline draws their insides with the alpha of the main shader.
    try b.box(.{ .x = 200, .y = 60, .w = 90, .h = 90 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255, .a = 120 }, .radii = .{ 10, 10, 10, 10 } });
    try b.box(.{ .x = 20 + iv, .y = 150, .w = 110, .h = 80 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255, .a = 51 }, .radii = .{ 14, 14, 14, 14 }, .border = .{ 2, 2, 2, 2 }, .border_color = .{ .r = 20, .g = 20, .b = 60, .a = 200 }, .opacity = 0.7 });
    b.pushClip(.{ .x = 30, .y = 130, .w = 120, .h = 70 });
    try b.box(.{ .x = 10, .y = 120, .w = 180, .h = 110 }, .{ .fill = .{ .r = 180, .g = 120, .b = 20 }, .radii = .{ 25, 25, 25, 25 }, .border = .{ 3, 3, 3, 3 }, .border_color = .{ .r = 90, .g = 30, .b = 0 } });
    b.popClip();
    _ = try b.pushNode(3 + fv * 2, -5, .{ 160, 130, 150, 100 });
    try b.box(.{ .x = 165, .y = 140, .w = 120, .h = 90 }, .{ .fill = .{ .r = 90, .g = 20, .b = 140 }, .radii = .{ 6, 6, 6, 6 }, .opacity = 1 });
    try b.box(.{ .x = 168, .y = 200, .w = 110, .h = 28 }, .{ .fill = navy, .fill2 = green, .gradient_angle_deg = 45, .radii = .{ 4, 4, 4, 4 } });
    // Hidden inside the node by the next box.
    try b.box(.{ .x = 180, .y = 150, .w = 20, .h = 20 }, .{ .fill = .{ .r = 0, .g = 200, .b = 0 } });
    try b.box(.{ .x = 170, .y = 145, .w = 100, .h = 70 }, .{ .fill = .{ .r = 250, .g = 200, .b = 0 } });
    b.popNode();
    // The big box that hides the two small ones at the top left.
    try b.box(.{ .x = 30, .y = 30, .w = 60, .h = 40 }, .{ .fill = .{ .r = 0, .g = 0, .b = 0 } });
}

/// A convex polygon of N corners around (cx, cy) as a fill mesh: a fan.
fn polygonMesh(gpa: std.mem.Allocator, m: *draw.Mesh, cx: f32, cy: f32, rx: f32, ry: f32, n: usize) !void {
    m.clear();
    for (0..n) |k| {
        const a = 2 * std.math.pi * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(n)) + 0.3;
        try m.verts.append(gpa, .{ .x = cx + rx * @cos(a), .y = cy + ry * @sin(a), .ox = 0, .oy = 0 });
    }
    for (1..n - 1) |k| try m.indices.appendSlice(gpa, &.{ 0, @intCast(k), @intCast(k + 1) });
}

/// The points where `buildMeshPaint` puts a mesh, each with a paint.
pub const mesh_paint_centers = [_][2]usize{ .{ 50, 50 }, .{ 150, 50 }, .{ 250, 50 }, .{ 60, 150 }, .{ 200, 150 } };

/// Images of the image page past its row 1024 (ztk#2573): 60 images of 250
/// by 250, 16 in 1024 rows, start the page again once and then make it grow.
/// The scene draws the last three, with the nearest texel and with a
/// bilinear read.
pub fn buildGrownImages(gpa: std.mem.Allocator, s: *Scene, atlas: anytype) !void {
    const n = 250;
    const texels = try gpa.alloc(u8, n * n * 4);
    defer gpa.free(texels);
    s.reset(300, 200);
    s.clear = .{ 1, 1, 1, 1 };
    atlas.beginPaint();
    for (0..60) |k| {
        for (0..n * n) |i| texels[i * 4 ..][0..4].* = .{ @intCast(i % n), @intCast(i / n), @intCast(k * 4), if (i % 7 == 0) 128 else 255 };
        const uv = (try atlas.image(0x7a3b1000 + k, n, n, texels)).?;
        if (k < 57) continue;
        try std.testing.expect(uv[1] > 2048);
        const x: f32 = @floatFromInt((k - 57) * 95 + 5);
        for ([_]f32{ 1, 0 }, [_]f32{ 5, 100 }) |nearest, y| {
            var q = std.mem.zeroes(Quad);
            q.kind = @backingInt(scene_mod.Kind.image);
            q.rect = .{ x, y, 90, 90 };
            q.clip = .{ 0, 0, 300, 200 };
            q.uv = uv;
            q.params = .{ nearest, 0, 0, 1 };
            try s.quads.append(gpa, q);
        }
    }
}

/// A scene of 300 by 200 of meshes with a paint (`MeshPaint` of the
/// raster): a linear ramp with pad, a radial one with a focus and
/// reflect, a conic one with repeat, a tile of 2 device pixels a texel,
/// and a stipple, white texels times the color of the item. With `moved`,
/// each quad is in a node moved by (7, -3), and the paint moves with it.
pub fn buildMeshPaint(gpa: std.mem.Allocator, s: *Scene, atlas: anytype, moved: bool) !void {
    const raster = @import("raster");
    var ramp: [256 * 4]u8 = undefined;
    for (0..256) |i| {
        const u: u8 = @intCast(i);
        ramp[i * 4 ..][0..4].* = if (i < 128) .{ 255 - 2 * u, 2 * u, 0, 255 } else .{ 0, 255 - 2 * (u - 128), 2 * (u - 128) + 1, 255 - (u - 128) };
    }
    const row = (try atlas.image(0x7a3b0002, 256, 1, &ramp)).?;
    // A tile of 5 by 3 texels: a checker of two colors, one translucent.
    var tile: [5 * 3 * 4]u8 = undefined;
    for (0..15) |i| tile[i * 4 ..][0..4].* = if (i % 2 == 0) .{ 200, 30, 40, 255 } else .{ 20, 90, 220, 128 };
    const place = (try atlas.image(0x7a3b0003, 5, 3, &tile)).?;
    var bits: [3 * 3 * 4]u8 = undefined;
    for (0..9) |i| @memset(bits[i * 4 ..][0..4], if (i % 4 == 0) 255 else 0);
    const stip = (try atlas.image(0x7a3b0004, 3, 3, &bits)).?;
    s.reset(300, 200);
    s.clear = .{ 1, 1, 1, 1 };
    var b = Builder.init(gpa, s, 1);
    var m: draw.Mesh = .{};
    defer m.deinit(gpa);
    const clip: [4]f32 = .{ 0, 0, 300, 200 };
    const Case = struct { shape: f32, spread: f32, geo: [4]f32, focus: ?[2]f32 };
    const cases = [_]Case{
        .{ .shape = 0, .spread = 0, .geo = .{ 0, 0, 1, 1 }, .focus = null },
        .{ .shape = 1, .spread = 2, .geo = .{ 0.5, 0.5, 0.3, 0 }, .focus = .{ 0.35, 0.4 } },
        .{ .shape = 2, .spread = 1, .geo = .{ 0.5, 0.5, 30, 0 }, .focus = null },
    };
    for (cases, 0..) |cs, k| {
        const cx: f32 = @floatFromInt(mesh_paint_centers[k][0]);
        const cy: f32 = @floatFromInt(mesh_paint_centers[k][1]);
        try polygonMesh(gpa, &m, cx, cy, 44, 38, 7);
        // Device to the unit box around the polygon.
        try b.meshPaint(&m, .{
            .kind = @backingInt(raster.MeshPaint.ramp),
            .radii = .{ 1.0 / 88.0, 0, 0, 1.0 / 76.0 },
            .border = .{ -(cx - 44) / 88, -(cy - 38) / 76, cs.shape, cs.spread },
            .border_color = cs.geo,
            .uv = .{ row[0], row[1], if (cs.focus != null) 1 else 0 },
            .focus = cs.focus orelse .{ 0, 0 },
        }, 0.9, clip);
    }
    try polygonMesh(gpa, &m, 60, 150, 50, 40, 9);
    try b.meshPaint(&m, .{
        .kind = @backingInt(raster.MeshPaint.tile),
        .radii = .{ 0.5, 0, 0, 0.5 },
        .border = .{ 0.25, 0.75, 0, 0 },
        .border_color = .{ place[0], place[1], 5, 3 },
    }, 1, clip);
    try polygonMesh(gpa, &m, 200, 150, 60, 40, 5);
    try b.meshPaint(&m, .{
        .kind = @backingInt(raster.MeshPaint.tile),
        .radii = .{ 1, 0, 0, 1 },
        .border = .{ -0.5, -0.5, 0, 0 },
        .border_color = .{ stip[0], stip[1], 3, 3 },
        .color = .{ 0.1, 0.6, 0.2, 1 },
    }, 0.8, clip);
    try t.expectEqual(@as(usize, mesh_paint_centers.len), s.quads.items.len);
    if (moved) {
        try s.nodes.append(gpa, .{});
        try s.nodes.append(gpa, .{ .tx = 7, .ty = -3 });
        for (s.quads.items) |*q| q.node = 1;
    }
}

test "scene: each mesh paint gives more than one color inside its mesh" {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try buildMeshPaint(t.allocator, &s, &atlas, false);
    var img: r.Image = .{ .width = 300, .height = 200, .pixels = try t.allocator.alloc(u8, 300 * 200 * 4) };
    defer t.allocator.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    for (mesh_paint_centers) |ct| {
        var colors: usize = 0;
        var last: [3]u8 = .{ 255, 255, 255 };
        for (ct[0] - 20..ct[0] + 20) |x| {
            const pix = img.pixels[(ct[1] * 300 + x) * 4 ..][0..3].*;
            if (!std.mem.eql(u8, &pix, &last)) colors += 1;
            last = pix;
        }
        try t.expect(colors > 3);
    }
}

// ---- the recording mode of the Builder (docs/dev/widget-recording.md) ----

/// A paint with each command of a recording: offsets, clips, boxes with
/// borders and gradients, shadows, an inset shadow, a hole, a flare
/// band, an image of the page, an image larger than the page, a text, a
/// turned text, and a fill mesh in device pixels.
fn paintAll(b: *Builder, atlas: *atlas_mod.Atlas, fonts: *font_mod.Fonts, big: []const u8) !void {
    b.pushOffset(6, 4);
    defer b.popOffset();
    b.pushClip(.{ .x = 0, .y = 0, .w = 180, .h = 110 });
    defer b.popClip();
    try b.box(.{ .x = 2, .y = 2, .w = 60, .h = 30 }, .{ .fill = c(0x3366cc, 255), .fill2 = c(0x99ccff, 255), .border = .{ 1, 2, 1, 2 }, .border_color = c(0x112233, 255), .radii = .{ 6, 6, 2, 2 }, .smooth = true });
    try b.shadow(.{ .x = 70, .y = 4, .w = 40, .h = 20 }, .{ 4, 4, 4, 4 }, .{ .dy = 2, .blur = 6, .color = c(0x000000, 90) });
    try b.insetShadow(.{ .x = 120, .y = 4, .w = 40, .h = 20 }, .{ 3, 3, 3, 3 }, .{ 1, 1, 1, 1 }, .{ .blur = 3, .color = c(0x000000, 120), .inset = true });
    try b.hole(.{ .x = 4, .y = 40, .w = 30, .h = 16 }, .{ 2, 2, 2, 2 }, .sidebar);
    try b.flareBand(.{ .x = 40, .y = 40, .w = 30, .h = 16 }, .{ 55, 48 }, 2, 6, c(0xcc8800, 255));
    const texels = [16]u8{ 204, 51, 51, 255, 255, 255, 255, 255, 255, 255, 255, 255, 51, 102, 204, 255 };
    const uv = (try atlas.image(0x51, 2, 2, &texels)).?;
    try b.image(.{ .x = 80, .y = 40, .w = 16, .h = 16 }, uv, 0.8);
    try b.external(.{ .x = 100, .y = 40, .w = 24, .h = 16 }, 9, 48, 32, 0.9);
    _ = try b.imageTiles(atlas, .{ .key = 0x52, .width = big_w, .height = big_h, .rgba = big }, b.deviceRect(.{ .x = 110, .y = 40, .w = 60, .h = 12 }), 1, false);
    const f = try fonts.get(.{ .size = 13 }, b.scale);
    const run = try shape_mod.cached(fonts, f, "Rec 7");
    b.pushClip(.{ .x = 0, .y = 60, .w = 90, .h = 40 });
    try b.text(atlas, &run, 4, 76, c(0x202020, 255));
    b.popClip();
    const o = b.origin();
    _ = try b.textTurned(atlas, &run, o[0] + 100 * b.scale, o[1] + 96 * b.scale, Builder.turnOf(0.866, -0.5), c(0x204080, 255));
    var mesh: draw.Mesh = .{};
    defer mesh.deinit(t.allocator);
    var path: draw.Path = .{};
    defer path.deinit(t.allocator);
    try path.moveTo(t.allocator, o[0] + 150 * b.scale, o[1] + 70 * b.scale);
    try path.lineTo(t.allocator, o[0] + 175 * b.scale, o[1] + 100 * b.scale);
    try path.lineTo(t.allocator, o[0] + 140 * b.scale, o[1] + 100 * b.scale);
    try path.close(t.allocator);
    try draw.fill(t.allocator, &path, 0.25, &mesh);
    try b.meshDevice(&mesh, .{ 0.2, 0.6, 0.3, 1 }, 1, 0, b.clip);
}

fn expectSameScene(a: *const Scene, b: *const Scene) !void {
    try t.expectEqual(a.quads.items.len, b.quads.items.len);
    for (a.quads.items, b.quads.items, 0..) |qa, qb, i| if (!std.mem.eql(u8, std.mem.asBytes(&qa), std.mem.asBytes(&qb))) {
        std.debug.print("quad {d} kind {d}\n{any}\n{any}\n", .{ i, qa.kind, qa, qb });
        break;
    };
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(a.quads.items), std.mem.sliceAsBytes(b.quads.items));
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(a.mesh_pts.items), std.mem.sliceAsBytes(b.mesh_pts.items));
    try t.expectEqualSlices(u32, a.mesh_idx.items, b.mesh_idx.items);
}

test "record: a replay at the same place gives the quads of the paint, byte for byte" {
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var atlas = atlas_mod.Atlas.init(t.allocator);
        defer atlas.deinit();
        var fonts = try font_mod.Fonts.init(t.allocator);
        defer fonts.deinit();
        const big = try bigImage(t.allocator);
        defer t.allocator.free(big);
        const w: u32 = @intFromFloat(200 * scale);
        const h: u32 = @intFromFloat(120 * scale);

        var painted: Scene = .{};
        defer painted.deinit(t.allocator);
        painted.reset(w, h);
        var rec: scene_mod.Recording = .{};
        defer rec.deinit(t.allocator);
        var b = Builder.init(t.allocator, &painted, scale);
        b.record = &rec;
        try paintAll(&b, &atlas, &fonts, big);
        b.record = null;
        try t.expect(!rec.broken);
        // Each kind of command is in the recording.
        var kinds: std.EnumSet(std.meta.Tag(scene_mod.Recording.Op)) = .empty;
        for (rec.ops.items) |op| kinds.insert(op);
        try t.expectEqual(std.enums.values(std.meta.Tag(scene_mod.Recording.Op)).len, kinds.count());

        var replayed: Scene = .{};
        defer replayed.deinit(t.allocator);
        replayed.reset(w, h);
        var b2 = Builder.init(t.allocator, &replayed, scale);
        var scratch: draw.Mesh = .{};
        defer scratch.deinit(t.allocator);
        try rec.replay(&b2, &atlas, &scratch);
        try expectSameScene(&painted, &replayed);
        try t.expectEqual(@as(usize, 0), b2.n_offs);
        try t.expectEqual(@as(usize, 0), b2.n_clips);
    }
}

test "record: a replay at another offset gives the quads of a paint there" {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const big = try bigImage(t.allocator);
    defer t.allocator.free(big);
    var rec: scene_mod.Recording = .{};
    defer rec.deinit(t.allocator);
    var first: Scene = .{};
    defer first.deinit(t.allocator);
    first.reset(400, 300);
    var b = Builder.init(t.allocator, &first, 2);
    b.record = &rec;
    try paintAll(&b, &atlas, &fonts, big);

    // The paint at an offset of 10, 20, and the replay there.
    var painted: Scene = .{};
    defer painted.deinit(t.allocator);
    painted.reset(400, 300);
    var bp = Builder.init(t.allocator, &painted, 2);
    bp.pushOffset(10, 20);
    try paintAll(&bp, &atlas, &fonts, big);
    var replayed: Scene = .{};
    defer replayed.deinit(t.allocator);
    replayed.reset(400, 300);
    var br = Builder.init(t.allocator, &replayed, 2);
    br.pushOffset(10, 20);
    var scratch: draw.Mesh = .{};
    defer scratch.deinit(t.allocator);
    try rec.replay(&br, &atlas, &scratch);
    try expectSameScene(&painted, &replayed);
}

test "record: a node, a clip of the parent, a picture, or a mesh paint breaks a recording" {
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(50, 50);
    var b = Builder.init(t.allocator, &s, 1);
    var rec: scene_mod.Recording = .{};
    defer rec.deinit(t.allocator);
    b.record = &rec;
    try b.box(.{ .x = 0, .y = 0, .w = 4, .h = 4 }, .{ .fill = c(0xff0000, 255) });
    try t.expect(!rec.broken);
    b.pushWide(b.wide, .{ .x = 0, .y = 0, .w = 10, .h = 10 });
    b.popClip();
    try t.expect(rec.broken);
    rec.clear();
    try t.expectEqual(@as(usize, 0), rec.ops.items.len);
    var pic: draw.Picture = .{};
    defer pic.deinit(t.allocator);
    try pic.rect(t.allocator, .{ 0, 0, 4, 4 }, .{});
    try b.pictureWith(&pic, .identity, null);
    try t.expect(rec.broken);
    // The commands of the picture add no command of their own.
    try t.expectEqual(@as(usize, 0), rec.ops.items.len);
}
/// A scene of 200 by 120 logical pixels at the scale K: boxes with
/// radii, a border, and a gradient, a shadow, a clip, a filled polygon,
/// and a stroke. With `by_hand` the builder has the scale K; else the
/// content is at scale 1 in a node with the scale K (`Node.s`), as a zoom
/// between two levels draws it.
pub fn buildScaled(gpa: std.mem.Allocator, s: *Scene, k: f32, by_hand: bool) !void {
    const wd: u32 = @intFromFloat(@ceil(200 * k));
    const ht: u32 = @intFromFloat(@ceil(120 * k));
    s.reset(wd, ht);
    var b = Builder.init(gpa, s, if (by_hand) k else 1);
    try b.box(if (by_hand) .{ .x = 0, .y = 0, .w = 200, .h = 120 } else .{ .x = 0, .y = 0, .w = @intCast(wd), .h = @intCast(ht) }, .{ .fill = c(0xffffff, 255) });
    const view: geom.Rect = .{ .x = 20, .y = 16, .w = 150, .h = 88 };
    if (by_hand) {
        b.pushClip(view);
    } else {
        const n = try b.pushNode(0, 0, .{ 20 * k, 16 * k, 150 * k, 88 * k });
        s.nodes.items[n].s = k;
        // The clip of the items in the node is in its own units, as the
        // canvas gives it: the view, not the target at scale 1.
        _ = b.setClip(.{ 20, 16, 150, 88 });
    }
    try b.shadow(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ 6, 6, 6, 6 }, .{ .dy = 4, .blur = 8, .color = c(0x000000, 100) });
    try b.box(.{ .x = 40, .y = 30, .w = 60, .h = 40 }, .{ .fill = c(0x3366cc, 255), .fill2 = c(0x99ccff, 255), .radii = .{ 6, 6, 6, 6 }, .border = .{ 2, 2, 2, 2 }, .border_color = c(0x112244, 255) });
    try b.box(.{ .x = 110, .y = 60, .w = 50, .h = 50 }, .{ .fill = c(0xcc6633, 200), .radii = .{ 25, 25, 25, 25 } });
    b.pushClip(.{ .x = 60, .y = 50, .w = 70, .h = 40 });
    try b.box(.{ .x = 50, .y = 44, .w = 90, .h = 30 }, .{ .fill = c(0x339966, 255) });
    b.popClip();
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 30, 96);
    try p.lineTo(gpa, 90, 80);
    try p.lineTo(gpa, 60, 100);
    try p.close(gpa);
    try pic.fill(gpa, &p, .{ .color = rgba(0x993399, 0.8) });
    p.segs.clearRetainingCapacity();
    try p.moveTo(gpa, 100, 24);
    try p.lineTo(gpa, 160, 40);
    try p.lineTo(gpa, 130, 56);
    try pic.stroke(gpa, &p, .{ .width_px = 3, .join = .miter, .cap = .butt }, .{ .color = rgba(0x222222, 1) });
    try b.picture(&pic, .identity);
    if (by_hand) b.popClip() else b.popNode();
}

test "scene: a node that scales draws what the same content at that scale draws" {
    const gpa = t.allocator;
    // The coordinates are even, so each edge of a rect is on a whole
    // device pixel at each of these scales, as the builder puts it: the
    // images differ only by the anti-aliasing of the edges of a shape.
    // (At another scale the builder rounds an edge to a whole pixel and
    // the node does not, as between two zoom levels.)
    for ([_]f32{ 1, 2, 1.5, 0.5 }) |k| {
        var a: Scene = .{};
        defer a.deinit(gpa);
        var b: Scene = .{};
        defer b.deinit(gpa);
        try buildScaled(gpa, &a, k, false);
        try buildScaled(gpa, &b, k, true);
        try t.expect(a.hasNodes());
        var ia = try newImage(gpa, a.width, a.height);
        defer gpa.free(ia.pixels);
        var ib = try newImage(gpa, b.width, b.height);
        defer gpa.free(ib.pixels);
        cpu.render(&a, null, &ia);
        cpu.render(&b, null, &ib);
        var off: usize = 0;
        var worst: u8 = 0;
        for (ia.pixels, ib.pixels) |x, y| {
            const d = if (x > y) x - y else y - x;
            worst = @max(worst, d);
            if (d > 2) off += 1;
        }
        if (k == 1) try t.expectEqualSlices(u8, ib.pixels, ia.pixels);
        // At most 1 % of the channels by more than 2.
        t.expect(off * 100 <= ia.pixels.len) catch |e| {
            std.debug.print("scale {d}: {d} of {d} channels off by more than 2, worst {d}\n", .{ k, off, ia.pixels.len, worst });
            return e;
        };
    }
}

/// The outline k of the glyph test: a box with a hole and a curve on its
/// top that grows with k, in a glyph of size 1 with the y axis down.
fn testGlyph(gpa: std.mem.Allocator, p: *draw.Path, k: usize, size: f64, x: f64, y: f64) !void {
    const kf: f64 = @floatFromInt(k);
    const at = struct {
        fn f(s: f64, ox: f64, oy: f64, u: f64, v: f64) [2]f64 {
            return .{ ox + u * s, oy + v * s };
        }
    }.f;
    p.segs.clearRetainingCapacity();
    var q = at(size, x, y, 0.05, 0);
    try p.moveTo(gpa, q[0], q[1]);
    q = at(size, x, y, 0.55, 0);
    try p.lineTo(gpa, q[0], q[1]);
    q = at(size, x, y, 0.55, -0.7);
    try p.lineTo(gpa, q[0], q[1]);
    const c1 = at(size, x, y, 0.45, -0.7 - kf * 0.01);
    const c2 = at(size, x, y, 0.15, -0.7 - kf * 0.01);
    q = at(size, x, y, 0.05, -0.7);
    try p.cubicTo(gpa, c1[0], c1[1], c2[0], c2[1], q[0], q[1]);
    try p.close(gpa);
    // The hole goes the other way.
    q = at(size, x, y, 0.2, -0.2);
    try p.moveTo(gpa, q[0], q[1]);
    q = at(size, x, y, 0.2, -0.5);
    try p.lineTo(gpa, q[0], q[1]);
    q = at(size, x, y, 0.4, -0.5);
    try p.lineTo(gpa, q[0], q[1]);
    q = at(size, x, y, 0.4, -0.2);
    try p.lineTo(gpa, q[0], q[1]);
    try p.close(gpa);
}

test "scene: 2,000 glyphs of a picture are glyph quads of a few atlas images (ztk#1756)" {
    const gpa = t.allocator;
    var atlas = atlas_mod.Atlas.init(gpa);
    defer atlas.deinit();
    var dr = try DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    // 50 outlines, 40 rows of 50 glyphs at 12 pixels, with a pen that
    // does not stop on whole pixels.
    var glyphs: draw.Picture = .{};
    defer glyphs.deinit(gpa);
    var paths: draw.Picture = .{};
    defer paths.deinit(gpa);
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    const size = 12;
    const paint: draw.Paint = .{ .color = .{ 0.1, 0.1, 0.4, 1 } };
    for (0..40) |row| for (0..50) |col| {
        const k = (row * 7 + col) % 50;
        const x = 4 + @as(f64, @floatFromInt(col)) * 7.3;
        const y = 14 + @as(f64, @floatFromInt(row)) * 14;
        try testGlyph(gpa, &p, k, 1, 0, 0);
        const g = try glyphs.addGlyph(gpa, 0x1756_0000 + k, &p);
        try glyphs.glyph(gpa, g, x, y, size, paint);
        try testGlyph(gpa, &p, k, size, x, y);
        try paths.fillIn(gpa, &p, paint, .nonzero, 0);
    };
    try t.expectEqual(@as(usize, 50), glyphs.glyphs.items.len);
    var imgs: [2]r.Image = undefined;
    for ([2]*draw.Picture{ &glyphs, &paths }, 0..) |pic, i| {
        var s: Scene = .{};
        defer s.deinit(gpa);
        s.reset(380, 580);
        var b = Builder.init(gpa, &s, 1);
        try b.box(.{ .x = 0, .y = 0, .w = 380, .h = 580 }, .{ .fill = c(0xffffff, 255) });
        try b.pictureWith(pic, .identity, &res);
        if (i == 0) {
            var n: usize = 0;
            for (s.quads.items) |q| {
                if (q.kind == @backingInt(scene_mod.Kind.glyph)) n += 1;
                try t.expect(q.kind != @backingInt(scene_mod.Kind.mesh));
            }
            try t.expectEqual(@as(usize, 2000), n);
            // An image for each outline and quarter pixel at most.
            try t.expect(atlas.outlines.count() <= 200);
        }
        imgs[i] = try newImage(gpa, 380, 580);
        cpu.render(&s, &atlas, &imgs[i]);
    }
    defer for (imgs) |im| gpa.free(im.pixels);
    // The glyphs of the atlas and the paths differ only at the edges: a
    // glyph of the atlas starts on a quarter pixel, at most an eighth of
    // a pixel from its pen. On quarter pixels the mean is under 0.5.
    var sum: u64 = 0;
    var worst: u32 = 0;
    var i: usize = 0;
    while (i < imgs[0].pixels.len) : (i += 4) for (0..3) |ch| {
        const d = @abs(@as(i32, imgs[0].pixels[i + ch]) - @as(i32, imgs[1].pixels[i + ch]));
        sum += d;
        worst = @max(worst, d);
    };
    const mean = @as(f64, @floatFromInt(sum)) / @as(f64, @floatFromInt(imgs[0].pixels.len / 4 * 3));
    if (tst.verbose()) std.debug.print("glyph atlas vs paths: mean {d:.3} worst {d}\n", .{ mean, worst });
    try t.expect(mean < 4);
    try t.expect(worst <= 64);
}
