//! box-shadow inset: the shadow falls from the inside edge of the padding
//! box inward and follows its round corners. The CSS value sets the flag,
//! the painter adds the quad after the fill, and the raster draws the
//! shadow only inside the box, strongest at the edge.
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

test "inset shadow: dark at the inside edge, clear in the middle and outside" {
    var sc: scene_mod.Scene = .{};
    defer sc.deinit(t.allocator);
    sc.reset(60, 40);
    var b = scene_mod.Builder.init(t.allocator, &sc, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 60, .h = 40 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255 } });
    try b.insetShadow(.{ .x = 10, .y = 10, .w = 40, .h = 20 }, .{ 6, 6, 6, 6 }, .{ 0, 0, 0, 0 }, .{ .dy = 1, .blur = 4, .color = .{ .r = 0, .g = 0, .b = 0, .a = 255 }, .inset = true });
    var px: [60 * 40 * 4]u8 = undefined;
    const img: raster.Image = .{ .width = 60, .height = 40, .pixels = &px };
    raster.render(sc.quads.items, .{ 1, 1, 1, 1 }, .{}, img);
    // Outside the box: no shadow. The middle: no shadow.
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 5, 5));
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 30, 20));
    // The top inside edge is dark; with dy 1 it is darker than the bottom edge.
    const top = pixel(img, 30, 10)[0];
    const bottom = pixel(img, 30, 29)[0];
    try t.expect(top < 128);
    try t.expect(top < bottom);
    // The corner outside the round edge stays clear.
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 10, 10));
}

test "inset shadow: the CSS keyword sets the flag and adds no outer overflow" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button { box-shadow: inset 0 1px 4px #000 }}; ttk::button .b -text x; pack .b; update");
    const w = h.app.widgets.get(".b").?;
    const st = @import("../anim.zig").shown(h.app, w);
    const sh = st.shadow.?;
    try t.expect(sh.inset);
    try t.expectEqual(@as(f32, 1), sh.dy);
    try t.expectEqual(@as(i32, 0), @import("../paint.zig").overflow(st));
}
