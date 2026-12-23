//! Tests of the Direct3D 12 renderer. Each test starts with `D3D12.init`.
//! A machine with no Direct3D 12 prints `SKIP:` with the reason, and the
//! test returns. The scenes are the golden scenes of the CPU renderer,
//! and the tolerance is that of the Vulkan tests: at most 2 levels in a
//! channel, in at most 0.1 % of the pixels. The tests draw offscreen and
//! open no window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const build_options = @import("build_options");
const scene_mod = @import("../scene.zig");
const cpu = @import("../render/cpu.zig");
const png = @import("../base/png.zig");
const r = @import("../render/renderer.zig");
const atlas_mod = @import("../text/atlas.zig");
const dx = @import("../render/d3d12.zig");
const scene_tests = @import("scene.zig");
const text_tests = @import("text.zig");
const testing_h = @import("../testing.zig");
const t = std.testing;

const Scene = scene_mod.Scene;

fn open(opts: dx.Options) ?*dx.D3D12 {
    return dx.D3D12.init(t.allocator, opts) catch |e| {
        tst.note("SKIP: no Direct3D 12 device ({s})", .{@errorName(e)});
        return null;
    };
}

fn newImage(w: u32, h: u32) !r.Image {
    return .{ .width = w, .height = h, .pixels = try t.allocator.alloc(u8, @as(usize, w) * h * 4) };
}

/// Draws a scene with both renderers and compares the images. At most 1
/// pixel of 1000 differs by more than 2.
fn compare(v: *dx.D3D12, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas) !void {
    return compareWith(v, name, s, atlas, .{});
}

/// The limits of `compareWith`, as in the Vulkan tests.
const Limit = struct {
    /// The most pixels of 1000 that differ by more than 2.
    per_mille: usize = 1,
    /// The most pixels of 1000 that differ by more than 32.
    big_per_mille: usize = 1000,
};

/// As `compare`, with the limits of `lim`.
fn compareWith(v: *dx.D3D12, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas, lim: Limit) !void {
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
    const over = count * 1000 > total * lim.per_mille or big * 1000 > total * lim.big_per_mille;
    tst.noteIf(over, "d3d12 {s}: {d} of {d} pixels differ by more than 2, {d} by more than 32, worst {d}", .{ name, count, total, big, worst });
    if (t.environ.contains(t.allocator, "ZTK_GPU_STATS") catch false) std.debug.print("d3d12 {s}: {d} of {d} pixels differ by more than 2, {d} by more than 32, worst {d}\n", .{ name, count, total, big, worst });
    if (over) {
        var pbuf: [512]u8 = undefined;
        const base = try std.fmt.bufPrint(&pbuf, "{s}/tests/golden/{s}", .{ build_options.repo_root, name });
        var p1: [600]u8 = undefined;
        const gp = try std.fmt.bufPrint(&p1, "{s}.d3d12.png", .{base});
        const bytes = try png.encode(t.allocator, gpu_img);
        defer t.allocator.free(bytes);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = gp, .data = bytes });
        var p2: [600]u8 = undefined;
        const dp = try std.fmt.bufPrint(&p2, "{s}.d3d12-diff.png", .{base});
        const db = try png.encode(t.allocator, .{ .width = cpu_img.width, .height = cpu_img.height, .pixels = diff });
        defer t.allocator.free(db);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = dp, .data = db });
        return error.GpuMismatch;
    }
}

fn boxScenes(v: *dx.D3D12) !void {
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
}

test "d3d12: init and deinit" {
    const v = open(.{ .debug = true }) orelse return;
    defer v.deinit();
    tst.note("d3d12 device: {s}, warp: {}, software: {}", .{ v.deviceName(), v.warp, v.software });
}

test "d3d12: the box scenes equal the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try boxScenes(v);
}

test "d3d12: the box scenes equal the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try t.expect(v.warp);
    try boxScenes(v);
}

fn drawScenes(v: *dx.D3D12) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // The GPU blends the edges of a mesh with no exact area of a pixel
    // (render/meshgpu.zig), so the pixels of the edges differ: at most 5 %
    // of the pixels by more than 2, and 1 of 1000 by more than 32, as in
    // the Vulkan test.
    for (scene_tests.draw_names, 0..) |name, which| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildDraw(t.allocator, &s, which, 1);
        try compareWith(v, name, &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
    }
}

/// The golden draw-commands: box rects, a turned rect, states, pictures
/// inside a picture, texts, and images. The turned rect and the
/// triangles of the symbols are meshes, so the bound of the meshes
/// applies.
fn drawCommands(v: *dx.D3D12) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try scene_tests.DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildDrawCommands(t.allocator, &s, 1, &res);
    try compareWith(v, "draw-commands", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
}

/// The golden image-tiles: an image larger than the image page as tiles.
fn imageTiles(v: *dx.D3D12) !void {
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
}

test "d3d12: an image larger than the page as tiles equals the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try imageTiles(v);
}

test "d3d12: an image larger than the page as tiles equals the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try imageTiles(v);
}

/// The golden text-turned: glyph quads of glyphs turned in the atlas,
/// the same pixels as the CPU.
fn textTurned(v: *dx.D3D12) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var dr = try scene_tests.DrawRes.init(&atlas);
    defer dr.deinit();
    const res = dr.res();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.buildTextTurned(t.allocator, &s, 1, &res);
    try compare(v, "text-turned", &s, &atlas);
}

test "d3d12: turned text equals the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try textTurned(v);
}

test "d3d12: turned text equals the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try textTurned(v);
}

test "d3d12: the commands of a picture are near the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try drawCommands(v);
}

test "d3d12: the commands of a picture are near the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try drawCommands(v);
}

test "d3d12: the meshes of the drawing API are near the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try drawScenes(v);
}

test "d3d12: the meshes of the drawing API are near the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try t.expect(v.warp);
    try drawScenes(v);
}

test "d3d12: the text scenes equal the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    for (text_tests.text_names, 0..) |name, which| {
        var s: text_tests.Setup = undefined;
        try s.init();
        defer s.deinit();
        try text_tests.buildText(&s, which);
        try compare(v, name, &s.scene, &s.atlas);
    }
}

test "d3d12: an empty scene gives the clear color" {
    const v = open(.{}) orelse return;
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

test "d3d12: a hole erases the boxes under it, and a box over it draws" {
    // `backdrop` of a sheet (ztk#1078): the hole has its own pipeline, so
    // the draw splits in runs, and each run starts at its own quad. The
    // frame is premultiplied, as the swapchain for composition reads it.
    const v = open(.{}) orelse return;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(96, 64);
    s.clear = .{ 0.95, 0.95, 0.95, 1 };
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    try b.box(.{ .x = 4, .y = 4, .w = 88, .h = 56 }, .{ .fill = .{ .r = 40, .g = 90, .b = 200 } });
    try b.hole(.{ .x = 12, .y = 12, .w = 48, .h = 40 }, .{ 8, 8, 8, 8 }, .window);
    try b.box(.{ .x = 20, .y = 20, .w = 20, .h = 12 }, .{ .fill = .{ .r = 250, .g = 200, .b = 20 }, .radii = .{ 3, 3, 3, 3 } });
    try b.hole(.{ .x = 70, .y = 20, .w = 16, .h = 16 }, .{ 0, 0, 0, 0 }, .menu);
    try t.expectEqual(@as(usize, 2), s.backdrops.items.len);
    const target = try v.createOffscreen(96, 64);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    var img = try newImage(96, 64);
    defer t.allocator.free(img.pixels);
    try v.readPixels(target, &img);
    const at = struct {
        fn f(im: r.Image, x: usize, y: usize) []const u8 {
            return im.pixels[(y * im.width + x) * 4 ..][0..4];
        }
    }.f;
    // The first box, outside the holes.
    try t.expectEqualSlices(u8, &.{ 40, 90, 200, 255 }, at(img, 6, 6));
    // The middle of each hole is clear.
    try t.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, at(img, 50, 45));
    try t.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, at(img, 78, 28));
    // The box after the first hole draws over it, opaque.
    try t.expectEqualSlices(u8, &.{ 250, 200, 20, 255 }, at(img, 30, 26));
    // Outside the round corner of the hole, the box under it stays.
    try t.expectEqualSlices(u8, &.{ 40, 90, 200, 255 }, at(img, 12, 12));
    // Its anti-aliased corner over the hole is premultiplied.
    const e = at(img, 21, 20);
    try t.expect(e[3] > 0 and e[3] < 255 and e[0] <= e[3]);
}

test "d3d12: 20,000 quads grow the buffer and draw" {
    const v = open(.{}) orelse return;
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
    try compare(v, "many-boxes", &s, &atlas);
}

test "d3d12: two draws to one target leave no rest of the first" {
    const v = open(.{}) orelse return;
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

test "d3d12: a changed atlas uploads again" {
    const v = open(.{}) orelse return;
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

test "d3d12: the demo scene equals the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    try compare(v, "demo-start", h.app.lastScene(), &h.app.atlas);
}

test "d3d12-speed: 10,000 quads" {
    const v = open(.{}) orelse return;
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
    // A software adapter needs about 1 second for one draw in Debug, so it draws 3 times.
    const runs: u32 = if (v.software) 3 else 100;
    for (0..runs) |_| try v.draw(&s, &atlas);
    const ns = t0.untilNow(t.io, .awake).toNanoseconds();
    tst.note("d3d12-speed: {d:.3} ms for one draw of 10000 quads on {s} ({s})", .{ @as(f64, @floatFromInt(ns)) / 1e6 / @as(f64, @floatFromInt(runs)), v.deviceName(), @tagName(@import("builtin").mode) });
}

/// Image quads at the size of the image, scaled up, and with an opacity.
fn imageScene(v: *dx.D3D12) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // A 6 by 4 image with a color ramp and a ramp of alpha.
    var px: [6 * 4 * 4]u8 = undefined;
    for (0..4) |y| for (0..6) |x| {
        const o = (y * 6 + x) * 4;
        px[o..][0..4].* = .{ @intCast(x * 50), @intCast(y * 80), 200, @intCast(255 - x * 30) };
    };
    const uv = (try atlas.image(1, 6, 4, &px)).?;
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(80, 40);
    s.clear = .{ 0.9, 0.9, 0.9, 1 };
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    try b.image(.{ .x = 2, .y = 2, .w = 6, .h = 4 }, uv, 1);
    try b.image(.{ .x = 12, .y = 2, .w = 18, .h = 12 }, uv, 1);
    try b.image(.{ .x = 40, .y = 2, .w = 30, .h = 30 }, uv, 0.5);
    try compare(v, "image-quads", &s, &atlas);
}

test "d3d12: image quads equal the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try imageScene(v);
}

test "d3d12: image quads equal the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try imageScene(v);
}

/// A 2 by 2 image of four colors at 4 times its size with the nearest
/// filter (`params[0]` 1 of an image quad): 4 solid blocks of 4 by 4.
fn nearestScene(v: *dx.D3D12) !void {
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    const colors = [4][4]u8{ .{ 255, 0, 0, 255 }, .{ 0, 0, 255, 255 }, .{ 0, 255, 0, 255 }, .{ 255, 255, 255, 255 } };
    var px: [16]u8 = undefined;
    for (colors, 0..) |c, i| px[i * 4 ..][0..4].* = c;
    const uv = (try atlas.image(1, 2, 2, &px)).?;
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(16, 16);
    s.clear = .{ 0, 0, 0, 1 };
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    try b.image(.{ .x = 4, .y = 4, .w = 8, .h = 8 }, uv, 1);
    s.quads.items[s.quads.items.len - 1].params[0] = 1;
    const target = try v.createOffscreen(16, 16);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    var img = try newImage(16, 16);
    defer t.allocator.free(img.pixels);
    try v.readPixels(target, &img);
    for (0..8) |y| for (0..8) |x| {
        const want = colors[(y / 4) * 2 + x / 4];
        const o = ((y + 4) * 16 + x + 4) * 4;
        const got = img.pixels[o..][0..4];
        tst.noteIf(!std.mem.eql(u8, got, &want), "d3d12 nearest: pixel {d},{d} is {any}, want {any}", .{ x + 4, y + 4, got.*, want });
        try t.expectEqualSlices(u8, &want, got);
    };
}

test "d3d12: an image quad with the nearest filter draws whole texels" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try nearestScene(v);
}

test "d3d12: an image quad with the nearest filter draws whole texels on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try nearestScene(v);
}

test "d3d12: the scene of the label-photo golden equals the CPU renderer" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 60x40");
    _ = try h.eval("image create photo dot -width 4 -height 2; dot put {{#ff0000 #00ff00 #0000ff #ffffff} {#000000 #000000 #000000 #000000}}; ttk::label .l -image dot -padding 0; place .l -x 10 -y 10");
    try h.update();
    try compare(v, "label-photo", h.app.lastScene(), &h.app.atlas);
}

// ztk#1356: on some machines a draw after a pause waits about 0.5 s. This
// test times draws after pauses of 16 to 300 ms and prints where the time
// goes: in `ExecuteCommandLists` or in the wait for the fence. It lasts
// about 30 s, so it runs only with ZTK_TEST_D3D12_PAUSES=1, best in a
// ReleaseFast build:
//   ZTK_TEST_D3D12_PAUSES=1 zig build test -Doptimize=ReleaseFast -Dtest-filter="d3d12: draws after"
test "d3d12: draws after a pause" {
    if (std.c.getenv("ZTK_TEST_D3D12_PAUSES") == null) {
        tst.note("SKIP: set ZTK_TEST_D3D12_PAUSES=1", .{});
        return;
    }
    const host = @import("../sys/host.zig");
    const v = open(.{}) orelse return;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    try scene_tests.build(t.allocator, &s, 0, 1);
    const target = try v.createOffscreen(s.width, s.height);
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(&s, &atlas);
    std.debug.print("d3d12 device: {s}\n", .{v.deviceName()});
    const pauses = [_]i64{ 16, 50, 150, 300 };
    const counts = [_]usize{ 60, 60, 40, 20 };
    for (pauses, counts) |pause, n| {
        var over: usize = 0;
        var worst: i64 = 0;
        var in_submit: usize = 0;
        for (0..n) |_| {
            host.sleepUs(pause * 1000);
            const a = host.nowUs();
            try v.draw(&s, &atlas);
            const d = host.nowUs() - a;
            worst = @max(worst, d);
            if (d > 50_000) {
                over += 1;
                if (v.submit_us > v.wait_us) in_submit += 1;
            }
        }
        std.debug.print("pause {d} ms: {d} of {d} draws over 50 ms ({d} of them in ExecuteCommandLists), worst {d} ms\n", .{ pause, over, n, in_submit, @divTrunc(worst, 1000) });
    }
}

/// The largest difference of a channel between A and B.
fn worstOf(a: []const u8, b: []const u8) u8 {
    var w: u8 = 0;
    for (a, b) |x, y| w = @max(w, if (x > y) x - y else y - x);
    return w;
}

test "d3d12: hidden quads left out and split boxes draw as the main pipeline" {
    const v = open(.{}) orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for (0..4) |variant| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildShortcutScene(t.allocator, &s, variant);
        const target = try v.createOffscreen(s.width, s.height);
        defer v.destroyTarget(target);
        v.setTarget(target);
        var slow = try newImage(s.width, s.height);
        defer t.allocator.free(slow.pixels);
        var fast = try newImage(s.width, s.height);
        defer t.allocator.free(fast.pixels);
        v.shortcuts = false;
        try v.draw(&s, &atlas);
        try v.readPixels(target, &slow);
        v.shortcuts = true;
        target.history.forget();
        try v.draw(&s, &atlas);
        try v.readPixels(target, &fast);
        // `culled` counts the quads less the pieces: a split can add more than the cull takes.
        try t.expect(v.batch.culled > 0 or v.batch.kept.items.len > s.quads.items.len);
        // The cheap pipelines call the functions of the main one; the
        // compiler of the shaders may still fuse the arithmetic in another way.
        const w = worstOf(slow.pixels, fast.pixels);
        tst.noteIf(w > 0, "d3d12 shortcuts, variant {d}: worst difference {d}", .{ variant, w });
        try t.expect(w <= 1);
    }
}

test "d3d12: a draw of the damage alone gives the bytes of a full draw" {
    const v = open(.{}) orelse return error.SkipZigTest;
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
        try v.draw(&b, &atlas);
        try t.expect(v.damage != null and v.damage.?.n > 0);
        try v.readPixels(target, &part);
        // The same scene again changes nothing.
        try v.draw(&b, &atlas);
        try t.expect(v.damage != null and v.damage.?.n == 0);
        target.history.forget();
        try v.draw(&b, &atlas);
        try t.expect(v.damage == null);
        try v.readPixels(target, &full);
        try t.expectEqualSlices(u8, full.pixels, part.pixels);
    }
}

test "d3d12: a mesh of a node that moves goes to the GPU one time" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    // The steps of the same test in `vulkan.zig`.
    for ([_]struct { x: f32, y: f32, s: f32, sends: bool }{
        .{ .x = 0, .y = 0, .s = 1, .sends = true },
        .{ .x = 13, .y = -7, .s = 1, .sends = false },
        .{ .x = 5, .y = 5, .s = 1.5, .sends = true },
        .{ .x = 3, .y = 9, .s = 1, .sends = false },
    }) |step| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try scene_tests.buildStayingMeshes(t.allocator, &s, step.x, step.y, step.s);
        try compareWith(v, "mesh-stays", &s, &atlas, .{ .per_mille = 50, .big_per_mille = 1 });
        try t.expect(v.meshes.still.used > 0);
        try t.expectEqual(step.sends, v.meshes.still.wrote > 0);
    }
}

test "d3d12: meshes with a ramp or a tile paint are near the CPU renderer" {
    const v = open(.{}) orelse return;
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
}

/// A frame with each pixel its own, as in `tests/external.zig`.
fn extTexel(x: usize, y: usize) [4]u8 {
    return .{ @intCast(x & 255), @intCast(y & 255), @intCast((x >> 8) | ((y >> 8) << 4)), 255 };
}

/// Moves the patches of the atlas UI to the atlas RS of the render side.
fn moveExt(ui: *atlas_mod.Atlas, rs: *atlas_mod.Atlas, seen: *u32) !void {
    var patches: std.ArrayListUnmanaged(scene_mod.AtlasPatch) = .empty;
    defer {
        for (patches.items) |p| t.allocator.free(p.bytes);
        patches.deinit(t.allocator);
    }
    try ui.takePatchesFor(t.allocator, &patches, seen);
    for (patches.items) |p| try rs.applyPatch(p);
}

fn expectFrame(img: *const r.Image, fw: usize, fh: usize) !void {
    for (0..fh) |y| for (0..fw) |x| {
        const got = img.pixels[(y * fw + x) * 4 ..][0..4].*;
        if (!std.mem.eql(u8, &got, &extTexel(x, y))) {
            std.debug.print("pixel {d},{d}: {any}, want {any}\n", .{ x, y, got, extTexel(x, y) });
            return error.TestUnexpectedResult;
        }
    };
}

/// A web view of 960 by 600 at scale 2 gives a frame of 1920 by 1200,
/// larger than the image page: the draw shows each of its pixels. A
/// change copies only its part, and a drop frees the buffer.
fn externalFrame(v: *dx.D3D12) !void {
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
    try expectFrame(&img, fw, fh);

    // A change of one pixel copies it, and the next draw shows it. A
    // pixel of the copy outside the part that changed stays as it was in
    // the buffer: only the part goes to the GPU.
    frame[(1100 * fw + 1800) * 4 ..][0..4].* = .{ 1, 2, 3, 255 };
    try ui.ext.mark(t.allocator, 4, .{ 1800, 1100, 1, 1 });
    try moveExt(&ui, &rs, &seen);
    rs.ext.images.items[0].pixels[0..4].* = .{ 9, 9, 9, 255 };
    v.syncExternals(&rs);
    try v.draw(&s, &rs);
    try t.expect(v.damage == null);
    try v.readPixels(target, &img);
    try t.expectEqual([4]u8{ 1, 2, 3, 255 }, img.pixels[(1100 * fw + 1800) * 4 ..][0..4].*);
    try t.expectEqual(extTexel(0, 0), img.pixels[0..4].*);
    try t.expectEqual(extTexel(1801, 1100), img.pixels[(1100 * fw + 1801) * 4 ..][0..4].*);

    // A new size gets a new buffer with all of the pixels.
    try ui.ext.set(t.allocator, 4, fw / 2, fh, frame[0 .. fw / 2 * fh * 4]);
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    try t.expectEqual(@as(usize, 1), v.exts.items.len);
    try t.expectEqual(@as(u32, fw / 2), v.exts.items[0].w);

    // A drop frees the buffer.
    try ui.ext.drop(t.allocator, 4);
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    try t.expectEqual(@as(usize, 0), v.exts.items.len);
}

test "d3d12: an external image of 1920x1200 at scale 2 shows each pixel, and a change copies its part" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try externalFrame(v);
}

test "d3d12: an external image of 1920x1200 at scale 2 shows each pixel on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try externalFrame(v);
}

/// A stretched external image with an opacity, between two boxes, near
/// the CPU renderer at its edges too. The boxes check that the quad of
/// the image keeps the paint order, and that the quads after it read
/// the image page again.
fn externalStretched(v: *dx.D3D12) !void {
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
    var px: [6 * 4 * 4]u8 = undefined;
    for (0..4) |y| for (0..6) |x| {
        px[(y * 6 + x) * 4 ..][0..4].* = .{ @intCast(x * 50), @intCast(y * 80), 200, 255 };
    };
    const uv = (try ui.image(1, 6, 4, &px)).?;
    try moveExt(&ui, &rs, &seen);
    v.syncExternals(&rs);
    var s: Scene = .{};
    defer s.deinit(t.allocator);
    s.reset(140, 90);
    s.clear = .{ 1, 1, 1, 1 };
    var b = scene_mod.Builder.init(t.allocator, &s, 1);
    try b.box(.{ .x = 0, .y = 0, .w = 60, .h = 40 }, .{ .fill = .{ .r = 50, .g = 100, .b = 200 } });
    try b.external(.{ .x = 7, .y = 5, .w = 101, .h = 77 }, 2, 40, 30, 0.9);
    try b.box(.{ .x = 90, .y = 60, .w = 40, .h = 25 }, .{ .fill = .{ .r = 230, .g = 80, .b = 20, .a = 128 } });
    try b.image(.{ .x = 112, .y = 4, .w = 24, .h = 16 }, uv, 1);
    try compare(v, "external-stretched", &s, &rs);
}

test "d3d12: a stretched external image is near the CPU renderer, edges included" {
    const v = open(.{}) orelse return;
    defer v.deinit();
    try externalStretched(v);
}

test "d3d12: a stretched external image is near the CPU renderer on the WARP adapter" {
    const v = open(.{ .warp = true }) orelse return;
    defer v.deinit();
    try externalStretched(v);
}
