//! box-shadow inset: the shadow falls from the inside edge of the padding
//! box inward and follows its round corners. The CSS value sets the flag,
//! the painter adds the quad after the fill, and the raster draws the
//! shadow only inside the box, strongest at the edge.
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

test "raster: the spans of a shadow give the bytes of the full loop" {
    var prng = std.Random.DefaultPrng.init(0x5ad0);
    const r = prng.random();
    var a: [64 * 48 * 4]u8 = undefined;
    var b: [64 * 48 * 4]u8 = undefined;
    var n: usize = 0;
    while (n < 400) : (n += 1) {
        for (&a, 0..) |*p, k| p.* = @truncate(k *% 37);
        b = a;
        const x = r.float(f32) * 50 - 8;
        const y = r.float(f32) * 36 - 8;
        const w = r.float(f32) * 50 + 1;
        const h = r.float(f32) * 36 + 1;
        const rad = r.float(f32) * 14;
        const inset = r.boolean();
        const hb = r.float(f32) * 6;
        var q = std.mem.zeroes(raster.Quad);
        q.rect = .{ x, y, w, h };
        q.clip = .{ r.float(f32) * 10 - 5, r.float(f32) * 10 - 5, 70, 50 };
        q.radii = .{ rad, rad * 0.5, rad, 0 };
        q.fill = .{ r.float(f32), r.float(f32), r.float(f32), r.float(f32) };
        q.fill2 = .{ rad * 0.7, rad * 0.7, rad * 0.7, rad * 0.7 };
        q.uv = .{ x + hb, y + hb * 0.5, @max(w - 2 * hb, 0), @max(h - hb, 0) };
        q.params = .{ if (inset) 1 else 0, 0, r.float(f32) * 12, r.float(f32) };
        const ia: raster.Image = .{ .width = 64, .height = 48, .pixels = &a };
        const ib: raster.Image = .{ .width = 64, .height = 48, .pixels = &b };
        if (n % 2 == 0) {
            raster.drawShadowWith(true, true, &q, ia);
            raster.drawShadowWith(true, false, &q, ib);
        } else {
            raster.drawShadowWith(false, true, &q, ia);
            raster.drawShadowWith(false, false, &q, ib);
        }
        try t.expectEqualSlices(u8, &b, &a);
    }
}
