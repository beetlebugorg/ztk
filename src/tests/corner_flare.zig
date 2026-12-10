//! corner-flare: the bottom corners of a box flare outward with a concave
//! curve. The CSS value sets the radius and the offset, the flare counts
//! in the overflow, and the raster draws each band at its distance from
//! the center of the curve.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const scene_mod = @import("../scene.zig");
const raster = @import("raster");

fn pixel(img: raster.Image, x: usize, y: usize) [4]u8 {
    const i = (y * img.width + x) * 4;
    return img.pixels[i..][0..4].*;
}

test "corner flare: a band covers only its distances from the center" {
    var sc: scene_mod.Scene = .{};
    defer sc.deinit(t.allocator);
    sc.reset(40, 40);
    var b = scene_mod.Builder.init(t.allocator, &sc, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 40, .h = 40 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255 } });
    // The line of a flare of radius 8 and width 2 around the center (10, 10).
    try b.flareBand(.{ .x = 10, .y = 10, .w = 12, .h = 12 }, .{ 10, 10 }, 8, 10, .{ .r = 0, .g = 0, .b = 0, .a = 255 });
    var px: [40 * 40 * 4]u8 = undefined;
    const img: raster.Image = .{ .width = 40, .height = 40, .pixels = &px };
    raster.render(sc.quads.items, .{ 1, 1, 1, 1 }, .{}, img);
    // On the band: distance 9 along each axis and on the diagonal.
    try t.expect(pixel(img, 19, 10)[0] < 64);
    try t.expect(pixel(img, 10, 19)[0] < 64);
    try t.expect(pixel(img, 16, 16)[0] < 128);
    // Inside the band (distance 4) and past it (distance 15): clear.
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 13, 13));
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 21, 21));
    // Outside the rect of the band: clear.
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 5, 19));
}

test "corner flare: the CSS value sets the radius and the offset, and the overflow" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label.a { corner-flare: 4px } Label.b { corner-flare: 4px 5px }}; label .a -text x; label .b -text y; ztk::class .a add a; ztk::class .b add b; pack .a .b; update");
    const shown = @import("../anim.zig").shown;
    const overflow = @import("../paint.zig").overflow;
    const sa = shown(h.app, h.app.widgets.get(".a").?);
    try t.expectEqual(@as(f32, 4), sa.flare);
    try t.expectEqual(@as(f32, -1), sa.flare_off);
    try t.expect(overflow(sa) >= 4);
    const sb = shown(h.app, h.app.widgets.get(".b").?);
    try t.expectEqual(@as(f32, 5), sb.flare_off);
}
