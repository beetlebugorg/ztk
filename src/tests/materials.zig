//! The materials of the system (ztk#1073): a hole of the scene erases its
//! pixels, the CSS property `backdrop` gives a hole on a backend with
//! materials and the background on the others, and the hole is in the
//! list of backdrops that the backend gets.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const scene_mod = @import("../scene.zig");
const raster = @import("raster");
const paint = @import("../paint.zig");

fn pixel(img: raster.Image, x: usize, y: usize) [4]u8 {
    const i = (y * img.width + x) * 4;
    return img.pixels[i..][0..4].*;
}

test "materials: a hole erases the pixels of its rounded rect" {
    var sc: scene_mod.Scene = .{};
    defer sc.deinit(t.allocator);
    sc.reset(40, 40);
    var b = scene_mod.Builder.init(t.allocator, &sc, 1);
    b.materials = true;
    try b.box(.{ .x = 0, .y = 0, .w = 40, .h = 40 }, .{ .fill = .{ .r = 255, .g = 0, .b = 0 } });
    try b.hole(.{ .x = 10, .y = 10, .w = 20, .h = 20 }, .{ 6, 6, 6, 6 }, .sidebar);
    try t.expectEqual(@as(usize, 1), sc.backdrops.items.len);
    try t.expectEqual(scene_mod.Material.sidebar, sc.backdrops.items[0].material);
    try t.expectEqual([4]f32{ 10, 10, 20, 20 }, sc.backdrops.items[0].rect);

    var px: [40 * 40 * 4]u8 = undefined;
    const img: raster.Image = .{ .width = 40, .height = 40, .pixels = &px };
    raster.render(sc.quads.items, .{ 1, 1, 1, 1 }, .{}, img);
    // Inside: erased. Outside: the red box. At the round corner: the box.
    try t.expectEqual([4]u8{ 0, 0, 0, 0 }, pixel(img, 20, 20));
    try t.expectEqual([4]u8{ 255, 0, 0, 255 }, pixel(img, 5, 5));
    try t.expectEqual([4]u8{ 255, 0, 0, 255 }, pixel(img, 10, 10));
    // The edge of the round corner keeps part of the box.
    const edge = pixel(img, 11, 12)[3];
    try t.expect(edge > 0 and edge < 255);
}

test "materials: an opaque draw over a hole has alpha 255 in the CPU renderer (ztk#1230)" {
    const red: @import("../base/geom.zig").Color = .{ .r = 200, .g = 40, .b = 30 };
    const styles = [_]scene_mod.BoxStyle{
        .{ .fill = red },
        .{ .fill = red, .radii = .{ 5, 5, 5, 5 } },
        .{ .fill = red, .fill2 = .{ .r = 10, .g = 90, .b = 200 } },
        .{ .fill = red, .border = .{ 2, 2, 2, 2 } },
    };
    for (styles) |style| {
        var sc: scene_mod.Scene = .{};
        defer sc.deinit(t.allocator);
        sc.reset(40, 40);
        sc.clear = .{ 1, 1, 1, 1 };
        var b = scene_mod.Builder.init(t.allocator, &sc, 1);
        b.materials = true;
        try b.hole(.{ .x = 5, .y = 5, .w = 30, .h = 30 }, .{ 0, 0, 0, 0 }, .sidebar);
        try b.box(.{ .x = 12, .y = 12, .w = 16, .h = 16 }, style);
        var px: [40 * 40 * 4]u8 = undefined;
        var img: raster.Image = .{ .width = 40, .height = 40, .pixels = &px };
        @import("../render/cpu.zig").render(&sc, null, &img);
        for ([_][2]usize{ .{ 20, 20 }, .{ 20, 12 }, .{ 27, 20 } }) |p| try t.expectEqual(@as(u8, 255), pixel(img, p[0], p[1])[3]);
        // The hole around the box stays clear, and the frame is opaque.
        try t.expectEqual([4]u8{ 0, 0, 0, 0 }, pixel(img, 8, 20));
        try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 2, 20));
    }
}

test "materials: backdrop in CSS gives a hole only on a backend with materials" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Frame.side { backdrop: sidebar; background-color: #ff0000; border-radius: 4px; } }
        \\frame .s -width 50 -height 30; ztk::class .s add side; pack .s; update
    );
    const w = h.app.find(".s").?;
    try t.expectEqual(scene_mod.Material.sidebar, w.style.backdrop);

    // The headless backend has no materials: the background paints.
    var sc: scene_mod.Scene = .{};
    defer sc.deinit(t.allocator);
    sc.reset(100, 100);
    var b = scene_mod.Builder.init(t.allocator, &sc, 1);
    try paint.box(w, &b, &w.style);
    try t.expectEqual(@as(usize, 0), sc.backdrops.items.len);
    try t.expectEqual(@as(usize, 1), sc.quads.items.len);
    try t.expectEqual(@as(f32, 1), sc.quads.items[0].fill[0]);

    // A backend with materials: a hole with the corners of the box, and
    // no red fill.
    sc.reset(100, 100);
    b = scene_mod.Builder.init(t.allocator, &sc, 1);
    b.materials = true;
    try paint.box(w, &b, &w.style);
    try t.expectEqual(@as(usize, 1), sc.backdrops.items.len);
    try t.expectEqual([4]f32{ 4, 4, 4, 4 }, sc.backdrops.items[0].radii);
    for (sc.quads.items) |q| {
        if (q.kind == @backingInt(scene_mod.Kind.box)) try t.expectEqual(@as(f32, 0), q.fill[3]);
    }

    // An unknown material leaves the property out.
    _ = try h.eval("ztk::style add { Frame.other { backdrop: glass; } }; frame .o; ztk::class .o add other; pack .o; update");
    try t.expectEqual(scene_mod.Material.none, h.app.find(".o").?.style.backdrop);
}
