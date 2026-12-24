//! Tests of the Vulkan renderer. Each test starts with `Vulkan.init`. A
//! machine with no Vulkan device prints `SKIP: no Vulkan device` and the
//! test returns. The scenes are the golden scenes of the CPU renderer.
//! The two images may differ by at most 2 levels in a channel, in at most
//! 0.1 % of the pixels. Validation is on, and any message fails a test.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const build_options = @import("build_options");
const scene_mod = @import("../scene.zig");
const geom = @import("../base/geom.zig");
const cpu = @import("../render/cpu.zig");
const png = @import("../base/png.zig");
const r = @import("../render/renderer.zig");
const atlas_mod = @import("../text/atlas.zig");
const vk = @import("../render/vulkan.zig");
const external = @import("../text/external.zig");
const scene_tests = @import("scene.zig");
const text_tests = @import("text.zig");
const testing_h = @import("../testing.zig");
const t = std.testing;

const Scene = scene_mod.Scene;

fn open() ?*vk.Vulkan {
    if (!build_options.vulkan) {
        tst.note("SKIP: the build has no Vulkan renderer", .{});
        return null;
    }
    return vk.Vulkan.init(t.allocator, .{ .validate = true }) catch |e| {
        tst.note("SKIP: no Vulkan device ({s}: {s})", .{ @errorName(e), vk.reason() });
        return null;
    };
}

test "vulkan: info names the device that a renderer opens" {
    const v = open() orelse return error.SkipZigTest;
    v.deinit();
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try t.expect(try vk.deviceInfo(t.allocator, &w));
    try t.expect(std.mem.startsWith(u8, w.buffered(), "vulkan: "));
    try t.expect(std.mem.indexOf(u8, w.buffered(), "(API 1.") != null);
}

fn newImage(w: u32, h: u32) !r.Image {
    return .{ .width = w, .height = h, .pixels = try t.allocator.alloc(u8, @as(usize, w) * h * 4) };
}

/// Draws a scene with both renderers and compares the images. At most 1
/// pixel of 1000 differs by more than 2.
fn compare(v: *vk.Vulkan, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas) !void {
    return compareWith(v, name, s, atlas, .{});
}

const Limit = struct {
    /// The most pixels of 1000 that differ by more than 2.
    per_mille: usize = 1,
    /// The most pixels of 1000 that differ by more than 32.
    big_per_mille: usize = 1000,
};

/// As `compare`, with the limits of `lim`.
fn compareWith(v: *vk.Vulkan, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas, lim: Limit) !void {
    var cpu_img = try newImage(s.width, s.height);
    defer t.allocator.free(cpu_img.pixels);
    cpu.render(s, atlas, &cpu_img);
    const target = try v.createOffscreen(s.width, s.height);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(s, atlas);
    var gpu_img = try newImage(s.width, s.height);
    defer t.allocator.free(gpu_img.pixels);
    try v.readPixels(target, &gpu_img);
    var count: usize = 0;
    var big: usize = 0;
    var worst: u8 = 0;
    const diff = try t.allocator.alloc(u8, cpu_img.pixels.len);
    defer t.allocator.free(diff);
    var i: usize = 0;
    while (i < cpu_img.pixels.len) : (i += 4) {
        var d: u8 = 0;
        for (0..4) |ch| {
            const a = cpu_img.pixels[i + ch];
            const b = gpu_img.pixels[i + ch];
            d = @max(d, if (a > b) a - b else b - a);
        }
        worst = @max(worst, d);
        if (d > 2) count += 1;
        if (d > 32) big += 1;
        const px: [4]u8 = if (d > 2) .{ 255, 0, 0, 255 } else .{ 255, 255, 255, 255 };
        @memcpy(diff[i..][0..4], &px);
    }
    const total = cpu_img.pixels.len / 4;
    tst.noteIf((count * 1000 > total * lim.per_mille or big * 1000 > total * lim.big_per_mille), "vulkan {s}: {d} of {d} pixels differ by more than 2, worst {d}", .{ name, count, total, worst });
    if (t.environ.contains(t.allocator, "ZTK_GPU_STATS") catch false) std.debug.print("vulkan {s}: {d} of {d} pixels differ by more than 2, {d} by more than 32, worst {d}\n", .{ name, count, total, big, worst });
    if ((count * 1000 > total * lim.per_mille or big * 1000 > total * lim.big_per_mille)) {
        var pbuf: [512]u8 = undefined;
        const base = try std.fmt.bufPrint(&pbuf, "{s}/tests/golden/{s}", .{ build_options.repo_root, name });
        var p1: [600]u8 = undefined;
        const gp = try std.fmt.bufPrint(&p1, "{s}.gpu.png", .{base});
        const bytes = try png.encode(t.allocator, gpu_img);
        defer t.allocator.free(bytes);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = gp, .data = bytes });
        var p2: [600]u8 = undefined;
        const dp = try std.fmt.bufPrint(&p2, "{s}.gpu-diff.png", .{base});
        const db = try png.encode(t.allocator, .{ .width = cpu_img.width, .height = cpu_img.height, .pixels = diff });
        defer t.allocator.free(db);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = dp, .data = db });
        {
            var p3: [600]u8 = undefined;
            const cp = try std.fmt.bufPrint(&p3, "{s}.cpu.png", .{base});
            const cb = try png.encode(t.allocator, cpu_img);
            defer t.allocator.free(cb);
            try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = cp, .data = cb });
        }
        return error.GpuMismatch;
    }
}

test "vulkan: init and deinit with validation" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    tst.note("vulkan device: {s}", .{v.deviceName()});
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: the loader is missing" {
    if (!build_options.vulkan) return;
    try t.expectError(error.NoVulkan, vk.Vulkan.init(t.allocator, .{ .library_name = "libno-such-vulkan.so.9" }));
}

test "vulkan: the box scenes equal the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for (scene_tests.names, 0..) |name, which| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.build(t.allocator, &s, which, 1);
        try compare(v, name, &s, &atlas);
    }
    var s2: Scene = .{};
    defer s2.deinit(t.allocator);
    try scene_tests.build(t.allocator, &s2, 0, 2);
    try compare(v, "box-plain@2", &s2, &atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: the meshes of the drawing API are near the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // The GPU blends the edges of a mesh with no exact area of a pixel
    // (render/meshgpu.zig), so the pixels of the edges differ: at most 5 %
    // of the pixels by more than 2, and 1 of 1000 by more than 32.
    for (scene_tests.draw_names, 0..) |name, which| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildDraw(t.allocator, &s, which, 1);
        try compareWith(v, name, &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: an image larger than the page as tiles equals the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try scene_tests.DrawRes.init(&atlas);
    defer dr.deinit();
    const big = try scene_tests.bigImage(t.allocator);
    defer t.allocator.free(big);
    dr.big = big;
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildImageTiles(t.allocator, &s, 1, &res);
    try compare(v, "image-tiles", &s, &atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: turned text equals the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try scene_tests.DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildTextTurned(t.allocator, &s, 1, &res);
    try compare(v, "text-turned", &s, &atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: the commands of a picture are near the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try scene_tests.DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildDrawCommands(t.allocator, &s, 1, &res);
    // The turned rect and the triangles of the symbols are meshes, so
    // the bound of the meshes applies.
    try compareWith(v, "draw-commands", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: the text scenes equal the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    for (text_tests.text_names, 0..) |name, which| {
        var s: text_tests.Setup = undefined;
        try s.init();
        defer s.deinit();
        try text_tests.buildText(&s, which);
        try compare(v, name, &s.scene, &s.atlas);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: ramp quads of each shape and spread equal the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // A ramp of 256 texels: red to green to blue, with a translucent end.
    var px: [256 * 4]u8 = undefined;
    for (0..256) |i| {
        const u: u8 = @intCast(i);
        px[i * 4 ..][0..4].* = if (i < 128) .{ 255 - 2 * u, 2 * u, 0, 255 } else .{ 0, 255 - 2 * (u - 128), 2 * (u - 128) + 1, 255 - (u - 128) };
    }
    const uv = (try atlas.image(0x7a3b0001, 256, 1, &px)).?;
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(300, 200);
    s.clear = .{ 1, 1, 1, 1 };
    const Case = struct { rect: [4]f32, radius: f32, shape: f32, spread: f32, geo: [4]f32, focus: [3]f32 };
    const cases = [_]Case{
        // Linear in the units of the box, then the same at 45 degrees with repeat.
        .{ .rect = .{ 10, 10, 80, 60 }, .radius = 0, .shape = 0, .spread = 0, .geo = .{ 0, 0, 0, 1 }, .focus = .{ 0, 0, 0 } },
        .{ .rect = .{ 110, 10.5, 80, 60 }, .radius = 12, .shape = 0, .spread = 1, .geo = .{ 0, 0, 0.4, 0.4 }, .focus = .{ 0, 0, 0 } },
        .{ .rect = .{ 210, 10, 80, 60 }, .radius = 30, .shape = 1, .spread = 2, .geo = .{ 0.5, 0.5, 0.3, 0 }, .focus = .{ 0, 0, 0 } },
        // Radial with a focus, and conic with an angle.
        .{ .rect = .{ 10, 110, 120, 80 }, .radius = 6, .shape = 1, .spread = 0, .geo = .{ 0.5, 0.5, 0.5, 0 }, .focus = .{ 0.3, 0.4, 1 } },
        .{ .rect = .{ 160.25, 110, 120, 80 }, .radius = 0, .shape = 2, .spread = 0, .geo = .{ 0.5, 0.5, 30, 0 }, .focus = .{ 0, 0, 0 } },
    };
    for (cases) |cs| {
        // Device to the unit box of the item.
        const rc = cs.rect;
        try s.quads.append(t.allocator, .{
            .rect = rc,
            .clip = .{ 0, 0, 300, 200 },
            .radii = @splat(cs.radius),
            .border = @splat(0),
            .fill = .{ 1 / rc[2], 0, 0, 1 / rc[3] },
            .fill2 = .{ -rc[0] / rc[2], -rc[1] / rc[3], cs.shape, cs.spread },
            .border_color = cs.geo,
            .uv = .{ uv[0], uv[1], 256, 1 },
            .params = .{ cs.focus[0], cs.focus[1], cs.focus[2], 0.9 },
            .kind = @backingInt(scene_mod.Kind.ramp),
        });
    }
    try compare(v, "ramp", &s, &atlas);
    {
        // The ramp pipeline and the pieces of `splitRamp` give the bytes of the main shader.
        const target = try v.createOffscreen(300, 200);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var on = try newImage(300, 200);
        defer t.allocator.free(on.pixels);
        var off = try newImage(300, 200);
        defer t.allocator.free(off.pixels);
        v.shortcuts = false;
        try v.draw(&s, &atlas);
        try v.readPixels(target, &off);
        v.shortcuts = true;
        target.history.forget();
        try v.draw(&s, &atlas);
        // Each ramp but the one whose corners leave no inside.
        try t.expect(v.stats.drawn[3] == cases.len - 1);
        try v.readPixels(target, &on);
        try t.expectEqualSlices(u8, off.pixels, on.pixels);
    }
    // The same ramps in a node moved by (7, -3): the vertex shader moves
    // the matrix of a ramp back, as `Scene.resolve` does for the CPU.
    try s.nodes.append(t.allocator, .{});
    try s.nodes.append(t.allocator, .{ .tx = 7, .ty = -3 });
    for (s.quads.items) |*q| q.node = 1;
    try compare(v, "ramp-node", &s, &atlas);
    // The CPU renderer gave each case a color that is not the clear one.
    var img = try newImage(300, 200);
    defer t.allocator.free(img.pixels);
    cpu.render(&s, &atlas, &img);
    for (cases) |cs| {
        const x: usize = @intFromFloat(cs.rect[0] + 20);
        const y: usize = @intFromFloat(cs.rect[1] + 20);
        const at = (y * 300 + x) * 4;
        try t.expect(!std.mem.eql(u8, img.pixels[at..][0..3], &.{ 255, 255, 255 }));
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a node that moves draws what the same quads moved by hand draw" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    const shifts = [_][2]i32{ .{ 0, 0 }, .{ 13, -7 }, .{ -40, 25 }, .{ 100, 100 }, .{ -300, 5 } };
    for (shifts) |sh| {
        var a: Scene = .{};
        defer a.deinit(t.allocator);
        var b: Scene = .{};
        defer b.deinit(t.allocator);
        try scene_tests.buildMoved(t.allocator, &a, sh[0], sh[1], false);
        try scene_tests.buildMoved(t.allocator, &b, sh[0], sh[1], true);
        const target = try v.createOffscreen(200, 120);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var ia = try newImage(200, 120);
        defer t.allocator.free(ia.pixels);
        var ib = try newImage(200, 120);
        defer t.allocator.free(ib.pixels);
        try v.draw(&a, &atlas);
        try v.readPixels(target, &ia);
        try v.draw(&b, &atlas);
        try v.readPixels(target, &ib);
        try t.expectEqualSlices(u8, ib.pixels, ia.pixels);
        // The CPU renderer draws the node scene within the tolerance of the others.
        try compare(v, "node-moved", &a, &atlas);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a turned and scaled group is near the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for ([_][2]f32{ .{ 0, 1 }, .{ 30, 1 }, .{ -12, 1.25 }, .{ 90, 0.8 } }) |p| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildTurned(t.allocator, &s, p[0], p[1]);
        try compareWith(v, "node-turned", &s, &atlas, .{ .per_mille = 2, .big_per_mille = 0 });
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

/// The pixels of IMG turned by ROT quarter turns clockwise, as a screen
/// with that rotation shows them: one turn takes (x, y) to (H - 1 - y, x).
fn turned(img: *const r.Image, rot: u32) !r.Image {
    const w = img.width;
    const h = img.height;
    var out = if (rot & 1 == 1) try newImage(h, w) else try newImage(w, h);
    for (0..h) |y| for (0..w) |x| {
        const p: [2]usize = switch (rot & 3) {
            0 => .{ x, y },
            1 => .{ h - 1 - y, x },
            2 => .{ w - 1 - x, h - 1 - y },
            else => .{ y, w - 1 - x },
        };
        @memcpy(out.pixels[(p[1] * out.width + p[0]) * 4 ..][0..4], img.pixels[(y * w + x) * 4 ..][0..4]);
    };
    return out;
}

test "vulkan: a turned target holds the turned pixels of a full draw, a damage draw, and a scroll" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // A at rest, B with the node moved (a scroll), C with a box changed (damage).
    var scenes: [3]Scene = .{ .{}, .{}, .{} };
    defer for (&scenes) |*s| s.deinit(t.allocator);
    try scene_tests.buildMovedOn(t.allocator, &scenes[0], 0, 0, false, true);
    try scene_tests.buildMovedOn(t.allocator, &scenes[1], 0, -9, false, true);
    try scene_tests.buildMovedOn(t.allocator, &scenes[2], 0, -9, false, true);
    const bar = &scenes[2].quads.items[scenes[2].quads.items.len - 1];
    bar.fill = .{ 0.2, 0.4, 0.6, 1 };
    bar.fill2 = bar.fill;
    // The pixels of each scene on an upright target, drawn in full.
    var want: [3]r.Image = undefined;
    for (&scenes, &want) |*s, *w| {
        const up = try v.createOffscreen(s.width, s.height);
        defer v.destroyTarget(up);
        v.setTarget(up);
        try v.draw(s, &atlas);
        w.* = try newImage(s.width, s.height);
        try v.readPixels(up, w);
    }
    defer for (&want) |*w| t.allocator.free(w.pixels);
    for (1..4) |rot| {
        const odd = rot & 1 == 1;
        const tw: u32 = if (odd) 120 else 200;
        const th: u32 = if (odd) 200 else 120;
        const target = try v.createOffscreen(tw, th);
        defer v.destroyTarget(target);
        target.turns = @intCast(rot);
        v.setTarget(target);
        for (&scenes, &want, 0..) |*s, *w, i| {
            try v.draw(s, &atlas);
            // The second scene moves the pixels, and the third draws only its damage.
            if (i == 1) try t.expect(v.stats.moved);
            if (i > 0) try t.expect(v.damage != null);
            var got = try newImage(tw, th);
            defer t.allocator.free(got.pixels);
            try v.readPixels(target, &got);
            const exp = try turned(w, @intCast(rot));
            defer t.allocator.free(exp.pixels);
            try t.expectEqualSlices(u8, exp.pixels, got.pixels);
        }
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: an empty scene gives the clear color" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(16, 8);
    s.clear = .{ 1, 0, 0.2, 1 };
    const target = try v.createOffscreen(16, 8);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    var img = try newImage(16, 8);
    defer t.allocator.free(img.pixels);
    try v.readPixels(target, &img);
    try t.expectEqualSlices(u8, &.{ 255, 0, 51, 255 }, img.pixels[0..4]);
    try t.expectEqualSlices(u8, &.{ 255, 0, 51, 255 }, img.pixels[img.pixels.len - 4 ..]);
}

test "vulkan: 20000 quads grow the buffer and draw" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(200, 200);
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    var i: i32 = 0;
    while (i < 20000) : (i += 1) {
        try b.box(.{ .x = @mod(i, 190), .y = @mod(@divTrunc(i, 190), 190), .w = 8, .h = 8 }, .{ .fill = .{ .r = @intCast(@mod(i, 255)), .g = 80, .b = 160 }, .radii = .{ 2, 2, 2, 2 } });
    }
    try t.expectEqual(@as(usize, 20000), s.quads.items.len);
    try compare(v, "many-boxes", &s, &atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: two draws to one target leave no rest of the first" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var a: Scene = .{};
    defer a.deinit(t.allocator);
    var bscene: Scene = .{};
    defer bscene.deinit(t.allocator);
    a.reset(64, 64);
    bscene.reset(64, 64);
    var ba = scene_mod.Builder.init(t.allocator, &a, 1);
    try ba.box(.{ .x = 0, .y = 0, .w = 64, .h = 64 }, .{ .fill = .{ .r = 255, .g = 0, .b = 0 } });
    const target = try v.createOffscreen(64, 64);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&a, &atlas);
    try v.draw(&bscene, &atlas);
    var img = try newImage(64, 64);
    defer t.allocator.free(img.pixels);
    try v.readPixels(target, &img);
    try t.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, img.pixels[0..4]);
}

test "vulkan: a changed atlas uploads again" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var s: text_tests.Setup = undefined;
    try s.init();
    defer s.deinit();
    s.scene.reset(120, 40);
    var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
    try s.line(&b, .{ .size = 16 }, 1, "ab", 4, 24, .{ .r = 0, .g = 0, .b = 0 });
    try compare(v, "atlas-one", &s.scene, &s.atlas);
    // A new glyph changes the atlas page between two draws.
    try s.line(&b, .{ .size = 16 }, 1, "xyz@", 40, 24, .{ .r = 0, .g = 0, .b = 0 });
    try compare(v, "atlas-two", &s.scene, &s.atlas);
}

test "vulkan-speed: 10000 quads" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(1920, 1080);
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    var i: i32 = 0;
    while (i < 10000) : (i += 1) {
        try b.box(.{ .x = @mod(i * 37, 1800), .y = @mod(i * 53, 1000), .w = 100, .h = 60 }, .{ .fill = .{ .r = 40, .g = @intCast(@mod(i, 200)), .b = 200, .a = 200 }, .radii = .{ 8, 8, 8, 8 } });
    }
    const target = try v.createOffscreen(1920, 1080);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    const t0 = std.Io.Clock.awake.now(t.io);
    const runs = 100;
    for (0..runs) |_| try v.draw(&s, &atlas);
    const ns = t0.untilNow(t.io, .awake).toNanoseconds();
    tst.note("vulkan-speed: {d:.3} ms for one draw of 10000 quads on {s} ({s})", .{ @as(f64, @floatFromInt(ns)) / 1e6 / runs, v.deviceName(), @tagName(@import("builtin").mode) });
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: the demo scene equals the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    try compare(v, "demo-start", h.app.lastScene(), &h.app.atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: an exported target maps as a linear dma-buf" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    if (!v.canExport()) {
        return tst.skip("the device has no dma-buf export", .{});
    }
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.build(t.allocator, &s, 0, 1);
    var cpu_img = try newImage(s.width, s.height);
    defer t.allocator.free(cpu_img.pixels);
    cpu.render(&s, &atlas, &cpu_img);
    const target = v.createExported(s.width, s.height, &.{}) catch |e| {
        if (e != error.NoExport) return e;
        return tst.skip("{s}", .{vk.reason()});
    };
    defer v.destroyTarget(target);
    try t.expect(target.fd >= 0);
    try t.expect(target.stride >= s.width * 4);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    // The memory of the dma-buf, read through its descriptor.
    const linux = std.os.linux;
    const size: usize = target.offset + @as(usize, target.stride) * s.height;
    const map = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .SHARED }, target.fd, 0);
    if (@as(isize, @bitCast(map)) < 0) {
        return tst.skip("the dma-buf does not map", .{});
    }
    defer _ = linux.munmap(@ptrFromInt(map), size);
    const mem: [*]const u8 = @ptrFromInt(map);
    var count: usize = 0;
    for (0..s.height) |y| for (0..s.width) |x| {
        const a = cpu_img.pixels[(y * s.width + x) * 4 ..][0..3];
        const b = mem[target.offset + y * target.stride + x * 4 ..][0..3];
        for (0..3) |ch| {
            const d = if (a[ch] > b[ch]) a[ch] - b[ch] else b[ch] - a[ch];
            if (d > 2) {
                count += 1;
                break;
            }
        }
    };
    tst.noteIf(count * 1000 > s.width * s.height, "vulkan dma-buf: {d} of {d} pixels differ by more than 2, stride {d}", .{ count, s.width * s.height, target.stride });
    try t.expect(count * 1000 <= s.width * s.height);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a draw of the damage alone gives the bytes of a full draw" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for (0..4) |variant| {
        var a: Scene = .{};
        defer a.deinit(t.allocator);
        try scene_tests.buildShortcutScene(t.allocator, &a, variant);
        var b: Scene = .{};
        defer b.deinit(t.allocator);
        try scene_tests.buildShortcutScene(t.allocator, &b, variant);
        // A new color, a box moved by a part of a pixel, a quad gone, and
        // the node moved: changes in several places, some translucent.
        const q = b.quads.items;
        q[q.len / 3].fill = .{ 0.2, 0.7, 0.3, 0.6 };
        q[q.len / 2].rect[0] += 7.5;
        _ = b.quads.orderedRemove(q.len * 2 / 3);
        if (variant >= 2) b.nodes.items[1].ty += 3;
        const target = try v.createOffscreen(400, 300);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var part = try newImage(400, 300);
        defer t.allocator.free(part.pixels);
        var full = try newImage(400, 300);
        defer t.allocator.free(full.pixels);
        try v.draw(&a, &atlas);
        try t.expect(v.damage == null);
        // PART holds A, and gets only the damage of B.
        try v.readPixels(target, &part);
        try v.draw(&b, &atlas);
        try t.expect(v.damage != null and v.damage.?.n > 0);
        const part_kept = v.batch.kept.items.len;
        try v.readDamage(target, &part);
        // The same scene again changes nothing.
        try v.draw(&b, &atlas);
        try t.expect(v.damage != null and v.damage.?.n == 0);
        target.history.forget();
        try v.draw(&b, &atlas);
        try t.expect(v.damage == null);
        try v.readPixels(target, &full);
        try t.expect(part_kept <= v.batch.kept.items.len);
        try t.expectEqualSlices(u8, full.pixels, part.pixels);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a scroll moves the pixels of the node and gives the bytes of a full draw" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    const target = try v.createOffscreen(300, 240);
    defer v.destroyTarget(target);
    v.setTarget(target);
    var part = try newImage(300, 240);
    defer t.allocator.free(part.pixels);
    var full = try newImage(300, 240);
    defer t.allocator.free(full.pixels);
    // The positions of the list, one after the other.
    const steps = [_][2]f32{ .{ 0, 0 }, .{ 0, -37 }, .{ 0, -60 }, .{ 0, -59 }, .{ 0, -20 }, .{ 4, -20 }, .{ 4, -80 } };
    for ([_]bool{ false, true }) |gradient_bg| {
        target.history.forget();
        for (steps, 0..) |st, k| {
            var s: Scene = .{};
            defer s.deinit(t.allocator);
            try scene_tests.buildScrollScene(t.allocator, &s, st[0], st[1], gradient_bg);
            try v.draw(&s, &atlas);
            // The pixels move only over a background of one color.
            if (k > 0) try t.expectEqual(!gradient_bg, v.stats.moved);
            if (k == 0) try v.readPixels(target, &part) else try v.readDamage(target, &part);
            target.history.forget();
            try v.draw(&s, &atlas);
            try v.readPixels(target, &full);
            try t.expectEqualSlices(u8, full.pixels, part.pixels);
        }
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: hidden quads left out and split boxes draw the same bytes" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for (0..4) |variant| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildShortcutScene(t.allocator, &s, variant);
        const target = try v.createOffscreen(400, 300);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var on = try newImage(400, 300);
        defer t.allocator.free(on.pixels);
        var off = try newImage(400, 300);
        defer t.allocator.free(off.pixels);
        v.shortcuts = false;
        try v.draw(&s, &atlas);
        try v.readPixels(target, &off);
        v.shortcuts = true;
        // The target holds this scene: forget it, so the draw is a full one.
        target.history.forget();
        try v.draw(&s, &atlas);
        try t.expect(v.stats.culled > 0 or v.batch.kept.items.len > s.quads.items.len);
        try t.expect(v.stats.drawn[1] > 0 and v.stats.drawn[2] > 0);
        if (variant % 2 == 0) try t.expect(v.stats.sliced > 0);
        try v.readPixels(target, &on);
        try t.expectEqualSlices(u8, off.pixels, on.pixels);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a card of the display takes an exported target as a framebuffer" {
    const kms = @import("../platform/kms.zig");
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    const target = v.createExported(800, 480, &.{}) catch return error.SkipZigTest;
    defer v.destroyTarget(target);
    // Each card with mode setting; a render node (`renderD`) has none.
    const show = t.environ.contains(t.allocator, "ZTK_GPU_STATS") catch false;
    var took: usize = 0;
    var tried: usize = 0;
    for (0..8) |n| {
        var buf: [32]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "/dev/dri/card{d}", .{n});
        const fd = @import("../sys/linux.zig").open(path, .{ .ACCMODE = .RDWR, .CLOEXEC = true }) catch continue;
        defer _ = std.os.linux.close(fd);
        tried += 1;
        const im = kms.Kms.importOn(fd, target.fd, target.width, target.height, vk.drm_format_xbgr8888, target.stride, target.offset, target.modifier) catch |e| {
            if (show) std.debug.print("card{d}: {s}\n", .{ n, @errorName(e) });
            continue;
        };
        if (show) std.debug.print("card{d}: framebuffer {d}\n", .{ n, im.fb_id });
        try t.expect(im.fb_id != 0);
        kms.Kms.dropOn(fd, im);
        took += 1;
    }
    if (tried == 0) return error.SkipZigTest;
    try t.expect(took > 0);
}

test "vulkan: the image page grows, and its new rows draw as with the CPU renderer (#2573)" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // A draw with the page of 1024 rows first, so that the page of the
    // renderer grows between two draws.
    {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildMeshPaint(t.allocator, &s, &atlas, false);
        try compareWith(v, "mesh-paint", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
        try t.expectEqual(@as(u32, 1024), atlas.images.rowCount());
    }
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildGrownImages(t.allocator, &s, &atlas);
    try t.expectEqual(@as(u32, 4096), atlas.images.rowCount());
    try compare(v, "image-page-grown", &s, &atlas);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: meshes with a ramp or a tile paint are near the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // The edges as in the meshes of the drawing API; the paint inside
    // reads the image page as the CPU does. Then the same in a node that
    // moves: the paint moves with the mesh.
    for ([_]bool{ false, true }) |moved| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildMeshPaint(t.allocator, &s, &atlas, moved);
        try compareWith(v, if (moved) "mesh-paint-node" else "mesh-paint", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    }
    {
        // A node that moves and scales by 1.5: the paint scales with the mesh.
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildMeshPaint(t.allocator, &s, &atlas, true);
        s.nodes.items[1].s = 1.5;
        try compareWith(v, "mesh-paint-scale", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a node that scales draws near the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // The node table has the scale (`Node.s`): the vertex shaders scale
    // the quads, and the mesh vertices come scaled from meshgpu.zig.
    for ([_]f32{ 2, 1.5, 0.5, 0.75 }) |k| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildScaled(t.allocator, &s, k, false);
        try compareWith(v, "node-scale", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

/// A frame with each pixel its own, as in `tests/external.zig`.
fn extTexel(x: usize, y: usize) [4]u8 {
    return .{ @intCast(x & 255), @intCast(y & 255), @intCast((x >> 8) | ((y >> 8) << 4)), 255 };
}

fn moveExt(ui: *atlas_mod.Atlas, rs: *atlas_mod.Atlas, seen: *u32) !void {
    var patches: std.ArrayListUnmanaged(scene_mod.AtlasPatch) = .empty;
    defer {
        for (patches.items) |p| p.deinit(t.allocator);
        patches.deinit(t.allocator);
    }
    try ui.takePatchesFor(t.allocator, &patches, seen);
    for (patches.items) |p| try rs.applyPatch(p);
}

test "vulkan: an external image of 1920x1200 at scale 2 shows each pixel, and a change uploads its part" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    const fw = 1920;
    const fh = 1200;
    const frame = try t.allocator.alloc(u8, fw * fh * 4);
    defer t.allocator.free(frame);
    for (0..fh) |y| for (0..fw) |x| {
        frame[(y * fw + x) * 4 ..][0..4].* = extTexel(x, y);
    };
    var ui = atlas_mod.Atlas.init(t.allocator);
    defer ui.deinit();
    var rs = atlas_mod.Atlas.init(t.allocator);
    defer rs.deinit();
    var seen: u32 = atlas_mod.Atlas.seen_none;
    try ui.ext.set(t.allocator, 4, fw, fh, frame);
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    try t.expectEqual(@as(usize, 1), v.exts.items.len);

    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(fw, fh);
    var b = scene_mod.Builder.init(t.allocator, &s, 2);
    try b.external(.{ .x = 0, .y = 0, .w = fw / 2, .h = fh / 2 }, 4, fw, fh, 1);
    const target = try v.createOffscreen(fw, fh);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &rs);
    var img = try newImage(fw, fh);
    defer t.allocator.free(img.pixels);
    try v.readPixels(target, &img);
    for (0..fh) |y| for (0..fw) |x| {
        const got = img.pixels[(y * fw + x) * 4 ..][0..4].*;
        if (!std.mem.eql(u8, &got, &extTexel(x, y))) {
            std.debug.print("pixel {d},{d}: {any}, want {any}\n", .{ x, y, got, extTexel(x, y) });
            return error.TestUnexpectedResult;
        }
    };

    // A change of one pixel uploads it, and the draw shows it.
    frame[(1100 * fw + 1800) * 4 ..][0..4].* = .{ 1, 2, 3, 255 };
    try ui.ext.mark(t.allocator, 4, .{ 1800, 1100, 1, 1 });
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    try v.draw(&s, &rs);
    try v.readPixels(target, &img);
    try t.expectEqual([4]u8{ 1, 2, 3, 255 }, img.pixels[(1100 * fw + 1800) * 4 ..][0..4].*);

    // A drop frees the texture.
    try ui.ext.drop(t.allocator, 4);
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    try t.expectEqual(@as(usize, 0), v.exts.items.len);
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

/// A texture that the device V draws, for a renderer on a device of its own.
const Shared = struct {
    v: *vk.Vulkan,
    s: vk.Vulkan.TestShared,
    tex: external.Texture,
    gone: bool = false,

    fn init(self: *Shared, v: *vk.Vulkan, w: u32, h: u32) !void {
        self.* = .{ .v = v, .s = try v.createTestShared(w, h), .tex = undefined };
        self.tex = .init(w, h, .{ .vulkan = self.s.handle }, destroy);
    }

    fn destroy(tex: *external.Texture) void {
        const self: *Shared = @fieldParentPtr("tex", tex);
        self.v.destroyTestShared(&self.s);
        self.gone = true;
    }
};

/// A picture with a ramp of each color, moved by STEP, and rectangles.
fn sharedScene(s: *Scene, w: i32, h: i32, step: i32) !void {
    s.reset(@intCast(w), @intCast(h));
    var b = scene_mod.Builder.init(t.allocator, s, 1);
    const blue: u8 = @intCast(@mod(step, 7) * 36);
    for (0..40) |n| {
        const i: i32 = @intCast(n);
        const k: u8 = @intCast(@mod(i + step, 40) * 6);
        try b.box(.{ .x = @divTrunc(i * w, 40), .y = 0, .w = @divTrunc(w, 40), .h = h }, .{ .fill = .{ .r = k, .g = 255 - k, .b = blue, .a = 255 } });
        try b.box(.{ .x = @divTrunc(i * w, 40), .y = @divTrunc(i * h, 40), .w = 3, .h = 2 }, .{ .fill = .{ .r = 255, .g = k, .b = 0, .a = 255 } });
    }
}

test "vulkan: a texture that another device drew shows each pixel with no copy" {
    const maker = open() orelse return error.SkipZigTest;
    defer maker.deinit();
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    const w = 640;
    const h = 400;
    var ring: [3]Shared = undefined;
    ring[0].init(maker, w, h) catch |e| {
        tst.note("SKIP: the device exports no memory ({s})", .{@errorName(e)});
        return error.SkipZigTest;
    };
    for (ring[1..]) |*x| try x.init(maker, w, h);
    var none = atlas_mod.Atlas.init(t.allocator);
    defer none.deinit();
    const target = try v.createOffscreen(w, h);
    defer v.destroyTarget(target);
    v.setTarget(target);
    const own = try maker.createOffscreen(w, h);
    defer maker.destroyTarget(own);
    maker.setTarget(own);
    var got = try newImage(w, h);
    defer t.allocator.free(got.pixels);
    var want = try newImage(w, h);
    defer t.allocator.free(want.pixels);
    {
        var ui = atlas_mod.Atlas.init(t.allocator);
        defer ui.deinit();
        var rs = atlas_mod.Atlas.init(t.allocator);
        defer rs.deinit();
        var seen: u32 = atlas_mod.Atlas.seen_none;
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        s.reset(w, h);
        var b = scene_mod.Builder.init(t.allocator, &s, 1);
        try b.external(.{ .x = 0, .y = 0, .w = w, .h = h }, 4, w, h, 1);
        var pic: Scene = .{};
        defer pic.deinit(t.allocator);
        // More pictures than textures: each texture shows more than once.
        for (0..8) |step| {
            try sharedScene(&pic, w, h, @intCast(step * 3));
            const x = for (&ring) |*x| {
                if (x.tex.idle()) break x;
            } else return error.NoIdleTexture;
            try maker.drawTestShared(&x.s, &pic, &none);
            try ui.ext.show(t.allocator, 4, &x.tex);
            try moveExt(&ui, &rs, &seen);
            v.syncExternals(&rs);
            try t.expect(!x.tex.refused.load(.acquire));
            try v.draw(&s, &rs);
            try v.readPixels(target, &got);
            try maker.draw(&pic, &none);
            try maker.readPixels(own, &want);
            try t.expectEqualSlices(u8, want.pixels, got.pixels);
        }
        // Two textures were enough here, and each is imported once.
        try t.expectEqual(@as(usize, 2), v.exts.items.len);

        // A renderer that starts anew, as after the app was in the background,
        // shows the picture that is there.
        {
            const again = open() orelse return error.SkipZigTest;
            defer again.deinit();
            const place = try again.createOffscreen(w, h);
            defer again.destroyTarget(place);
            again.setTarget(place);
            again.syncExternals(&rs);
            try again.draw(&s, &rs);
            try again.readPixels(place, &got);
            try t.expectEqualSlices(u8, want.pixels, got.pixels);
        }

        // The program goes to pixels, which free the imports.
        @memset(want.pixels, 255);
        for (0..w * h) |i| want.pixels[i * 4] = 90;
        try ui.ext.set(t.allocator, 4, w, h, want.pixels);
        try moveExt(&ui, &rs, &seen);
        v.syncExternals(&rs);
        try v.draw(&s, &rs);
        try v.readPixels(target, &got);
        try t.expectEqualSlices(u8, want.pixels, got.pixels);
        try t.expectEqual(@as(usize, 1), v.exts.items.len);
        try t.expectEqual(@as(u64, 0), v.exts.items[0].serial);

        // A texture of another GPU: the renderer refuses it.
        ring[2].tex.handle.vulkan.device[0] ^= 1;
        try ui.ext.show(t.allocator, 4, &ring[2].tex);
        try moveExt(&ui, &rs, &seen);
        v.syncExternals(&rs);
        try t.expect(ring[2].tex.refused.load(.acquire));
        try v.draw(&s, &rs);
    }
    for (&ring) |*x| {
        try t.expect(x.tex.idle());
        x.tex.release();
        try t.expect(x.gone);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
    try t.expectEqual(@as(u32, 0), maker.validation_messages);
}

test "vulkan: a stretched external image is near the CPU renderer, edges included" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var frame: [40 * 30 * 4]u8 = undefined;
    for (0..30) |y| for (0..40) |x| {
        frame[(y * 40 + x) * 4 ..][0..4].* = .{ @intCast(x * 6), @intCast(y * 8), @intCast((x * y) & 255), 255 };
    };
    var ui = atlas_mod.Atlas.init(t.allocator);
    defer ui.deinit();
    var rs = atlas_mod.Atlas.init(t.allocator);
    defer rs.deinit();
    var seen: u32 = atlas_mod.Atlas.seen_none;
    try ui.ext.set(t.allocator, 2, 40, 30, &frame);
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(120, 90);
    s.clear = .{ 1, 1, 1, 1 };
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    try b.external(.{ .x = 7, .y = 5, .w = 101, .h = 77 }, 2, 40, 30, 0.9);
    try compare(v, "external-stretched", &s, &rs);
}

/// The widgets of the border test, stacked with no gap: the side of each
/// widget that touches the next one is at half a pixel at the scale 1.5.
const border_script =
    \\foreach i {1 2 3} { ttk::button .b$i -text Redo; pack .b$i -padx 6 -anchor w }
    \\ttk::entry .e -width 12; pack .e -padx 6 -anchor w
    \\ttk::combobox .cb -width 10; pack .cb -padx 6 -anchor w
    \\ttk::spinbox .sp -width 10; pack .sp -padx 6 -anchor w
    \\button .c -text Redo; pack .c -padx 6 -anchor w
    \\entry .f -width 12; pack .f -padx 6 -pady {0 6} -anchor w
;
const border_widgets = [_][]const u8{ ".b1", ".b2", ".b3", ".e", ".cb", ".sp", ".c", ".f" };

fn sumAt(img: r.Image, x: i64, y: i64) ?u32 {
    if (x < 0 or y < 0 or x >= img.width or y >= img.height) return null;
    const i = (@as(usize, @intCast(y)) * img.width + @as(usize, @intCast(x))) * 4;
    return @as(u32, img.pixels[i]) + img.pixels[i + 1] + img.pixels[i + 2];
}

/// The sides and the corners of the widget at x0..x1, y0..y1 (device
/// pixels) whose border is missing in `img`: a border pixel is darker
/// than the background `bg` by 45 or more (a sum of the 3 channels).
/// A theme can draw the border inside a margin of the widget, so each
/// side needs one in the `depth` pixels inside its edge at 95% of the
/// places along its middle, and each corner needs one in the square of
/// `depth` + 4 pixels at its corner.
fn missingBorder(img: r.Image, bg: u32, depth: i64, x0: i64, y0: i64, x1: i64, y1: i64, out: *std.ArrayListUnmanaged(u8)) !void {
    const dark = struct {
        fn f(im: r.Image, b: u32, x: i64, y: i64) bool {
            const s = sumAt(im, x, y) orelse return false;
            return s + 45 <= b;
        }
    }.f;
    const sides = [_][]const u8{ "top", "bottom", "left", "right" };
    for (sides, 0..) |name, si| {
        const along_x = si < 2;
        const a0 = if (along_x) x0 + @divTrunc(x1 - x0, 5) else y0 + @divTrunc(y1 - y0, 5);
        const a1 = if (along_x) x1 - @divTrunc(x1 - x0, 5) else y1 - @divTrunc(y1 - y0, 5);
        var hits: i64 = 0;
        var a = a0;
        while (a < a1) : (a += 1) {
            var hit = false;
            for (0..@intCast(depth)) |d_u| {
                const d: i64 = @intCast(d_u);
                const p: [2]i64 = switch (si) {
                    0 => .{ a, y0 + d },
                    1 => .{ a, y1 - 1 - d },
                    2 => .{ x0 + d, a },
                    else => .{ x1 - 1 - d, a },
                };
                hit = hit or dark(img, bg, p[0], p[1]);
            }
            hits += @intFromBool(hit);
        }
        if (hits * 100 < (a1 - a0) * 95) try out.print(t.allocator, " {s} {d}/{d}", .{ name, hits, a1 - a0 });
    }
    const q = depth + 4;
    const corners = [_][2]i64{ .{ x0, y0 }, .{ x1 - q, y0 }, .{ x0, y1 - q }, .{ x1 - q, y1 - q } };
    for (corners, 0..) |c, ci| {
        var hit = false;
        for (0..@intCast(q)) |dy| for (0..@intCast(q)) |dx| {
            hit = hit or dark(img, bg, c[0] + @as(i64, @intCast(dx)), c[1] + @as(i64, @intCast(dy)));
        };
        if (!hit) try out.print(t.allocator, " corner{d}", .{ci});
    }
}

test "vulkan: each side and corner of a border is drawn at the scales 1 to 2, on the CPU and on Vulkan" {
    const v = open();
    defer if (v) |x| x.deinit();
    for ([_]f32{ 1, 1.25, 1.5, 1.75, 2 }) |scale| {
        var h: testing_h.Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(border_script);
        h.head.setScale(h.win, scale);
        try h.update();
        const s = h.app.lastScene();
        var cpu_img = try newImage(s.width, s.height);
        defer t.allocator.free(cpu_img.pixels);
        cpu.render(s, &h.app.atlas, &cpu_img);
        var gpu_img: ?r.Image = null;
        defer if (gpu_img) |g| t.allocator.free(g.pixels);
        if (v) |vv| {
            const target = try vv.createOffscreen(s.width, s.height);
            defer vv.destroyTarget(target);
            vv.setTarget(target);
            try vv.draw(s, &h.app.atlas);
            gpu_img = try newImage(s.width, s.height);
            try vv.readPixels(target, &gpu_img.?);
        }
        for ([_]?r.Image{ cpu_img, gpu_img }, [_][]const u8{ "cpu", "vulkan" }) |maybe, rname| {
            const img = maybe orelse continue;
            const bg = sumAt(img, @as(i64, img.width) - 2, @as(i64, img.height) - 2).?;
            for (border_widgets) |w| {
                var buf: [96]u8 = undefined;
                const geo = try h.eval(try std.fmt.bufPrint(&buf, "list [winfo rootx {s}] [winfo rooty {s}] [winfo width {s}] [winfo height {s}]", .{ w, w, w, w }));
                var it = std.mem.tokenizeScalar(u8, geo, ' ');
                var g: [4]f32 = undefined;
                for (&g) |*x| x.* = try std.fmt.parseFloat(f32, it.next().?);
                var miss: std.ArrayListUnmanaged(u8) = .empty;
                defer miss.deinit(t.allocator);
                try missingBorder(img, bg, @intFromFloat(@ceil(6 * scale)), @intFromFloat(@round(g[0] * scale)), @intFromFloat(@round(g[1] * scale)), @intFromFloat(@round((g[0] + g[2]) * scale)), @intFromFloat(@round((g[1] + g[3]) * scale)), &miss);
                if (miss.items.len > 0) {
                    std.debug.print("{s} at the scale {d}: {s} misses its border:{s}\n", .{ rname, scale, w, miss.items });
                    return error.TestUnexpectedResult;
                }
            }
        }
    }
}

test "vulkan: hovers that draw only the damage keep each border" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var h: testing_h.Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(border_script);
        h.head.setScale(h.win, scale);
        try h.update();
        var s = h.app.lastScene();
        const w = s.width;
        const ht = s.height;
        const target = try v.createOffscreen(w, ht);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var part = try newImage(w, ht);
        defer t.allocator.free(part.pixels);
        try v.draw(s, &h.app.atlas);
        try v.readPixels(target, &part);
        // The pointer goes over each widget, then away.
        for (border_widgets ++ border_widgets ++ [_][]const u8{""}) |wn| {
            var buf: [160]u8 = undefined;
            const script = if (wn.len == 0)
                "ztk::inject . motion 1 1"
            else
                try std.fmt.bufPrint(&buf, "ztk::inject . motion [expr {{[winfo rootx {s}] + [winfo width {s}]/2}}] [expr {{[winfo rooty {s}] + [winfo height {s}]/2}}]", .{ wn, wn, wn, wn });
            _ = try h.eval(script);
            try h.update();
            s = h.app.lastScene();
            try v.draw(s, &h.app.atlas);
            if (v.damage != null) try v.readDamage(target, &part) else try v.readPixels(target, &part);
        }
        target.history.forget();
        var full = try newImage(w, ht);
        defer t.allocator.free(full.pixels);
        try v.draw(s, &h.app.atlas);
        try v.readPixels(target, &full);
        var differ: usize = 0;
        var i: usize = 0;
        while (i < full.pixels.len) : (i += 4) differ += @intFromBool(!std.mem.eql(u8, full.pixels[i..][0..4], part.pixels[i..][0..4]));
        if (differ > 0) {
            std.debug.print("scale {d}: {d} pixels of the damage draws differ from a full draw\n", .{ scale, differ });
            return error.TestUnexpectedResult;
        }
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}
