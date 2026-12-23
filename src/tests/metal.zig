//! Tests of the Metal renderer, with the scenes and the tolerance of the
//! Vulkan tests: the golden scenes of the CPU renderer, drawn by both
//! renderers, may differ by at most 2 levels in a channel, in at most
//! 0.1 % of the pixels. A build with no AppKit backend, or a machine with
//! no Metal device, prints a `SKIP:` line and the test returns.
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
const external = @import("../text/external.zig");
const mtl = if (build_options.appkit) @import("../render/metal.zig") else @import("../render/metal_off.zig");
const scene_tests = @import("scene.zig");
const text_tests = @import("text.zig");
const testing_h = @import("../testing.zig");
const t = std.testing;

const Scene = scene_mod.Scene;

fn open() ?*mtl.Metal {
    if (!build_options.appkit) {
        tst.note("SKIP: the build has no Metal renderer", .{});
        return null;
    }
    return mtl.Metal.init(t.allocator, .{}) catch |e| {
        tst.note("SKIP: no Metal device ({s})", .{@errorName(e)});
        return null;
    };
}

fn newImage(w: u32, h: u32) !r.Image {
    return .{ .width = w, .height = h, .pixels = try t.allocator.alloc(u8, @as(usize, w) * h * 4) };
}

/// Draws a scene with both renderers and compares the images. At most 1
/// pixel of 1000 differs by more than 2.
fn compare(v: *mtl.Metal, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas) !void {
    return compareWith(v, name, s, atlas, .{});
}

const Limit = struct {
    /// The most pixels of 1000 that differ by more than 2.
    per_mille: usize = 1,
    /// The most pixels of 1000 that differ by more than 32.
    big_per_mille: usize = 1000,
};

/// As `compare`, with the limits of `lim`.
fn compareWith(v: *mtl.Metal, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas, lim: Limit) !void {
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
    tst.noteIf(over, "metal {s}: {d} of {d} pixels differ by more than 2, {d} by more than 32, worst {d}", .{ name, count, total, big, worst });
    if (t.environ.contains(t.allocator, "ZTK_GPU_STATS") catch false) std.debug.print("metal {s}: {d} of {d} pixels differ by more than 2, {d} by more than 32, worst {d}\n", .{ name, count, total, big, worst });
    if (over) {
        var pbuf: [512]u8 = undefined;
        const base = try std.fmt.bufPrint(&pbuf, "{s}/tests/golden/{s}", .{ build_options.repo_root, name });
        var p1: [600]u8 = undefined;
        const gp = try std.fmt.bufPrint(&p1, "{s}.metal.png", .{base});
        const bytes = try png.encode(t.allocator, gpu_img);
        defer t.allocator.free(bytes);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = gp, .data = bytes });
        var p2: [600]u8 = undefined;
        const dp = try std.fmt.bufPrint(&p2, "{s}.metal-diff.png", .{base});
        const db = try png.encode(t.allocator, .{ .width = cpu_img.width, .height = cpu_img.height, .pixels = diff });
        defer t.allocator.free(db);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = dp, .data = db });
        return error.GpuMismatch;
    }
}

test "metal: init and deinit" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    tst.note("metal device: {s}", .{v.deviceName()});
}

test "metal: the box scenes equal the CPU renderer" {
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
}

test "metal: the meshes of the drawing API are near the CPU renderer" {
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
}

test "metal: the text scenes equal the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    for (text_tests.text_names, 0..) |name, which| {
        var s: text_tests.Setup = undefined;
        try s.init();
        defer s.deinit();
        try text_tests.buildText(&s, which);
        try compare(v, name, &s.scene, &s.atlas);
    }
}

test "metal: an empty scene gives the clear color" {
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

test "metal: 20000 quads grow the buffer and draw" {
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
}

test "metal: two draws to one target leave no rest of the first" {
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

test "metal: a changed atlas uploads again" {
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

test "metal-speed: 10000 quads" {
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
    tst.note("metal-speed: {d:.3} ms for one draw of 10000 quads on {s} ({s})", .{ @as(f64, @floatFromInt(ns)) / 1e6 / runs, v.deviceName(), @tagName(@import("builtin").mode) });
}

test "metal: the demo scene equals the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    try compare(v, "demo-start", h.app.lastScene(), &h.app.atlas);
}

test "metal: image quads equal the CPU renderer" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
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

/// The largest difference of a channel between A and B.
fn worstOf(a: []const u8, b: []const u8) u8 {
    var w: u8 = 0;
    for (a, b) |x, y| w = @max(w, if (x > y) x - y else y - x);
    return w;
}

test "metal: hidden quads left out and split boxes draw as the main pipeline" {
    const v = open() orelse return error.SkipZigTest;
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
        // compiler of Metal may still fuse the arithmetic in another way.
        const w = worstOf(slow.pixels, fast.pixels);
        tst.noteIf(w > 0, "metal shortcuts, variant {d}: worst difference {d}", .{ variant, w });
        try t.expect(w <= 1);
    }
}

test "metal: a draw of the damage alone gives the bytes of a full draw" {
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

/// A 2 by 2 image of four colors at 4 times its size with the nearest
/// filter (`params[0]` 1 of an image quad): 4 solid blocks of 4 by 4.
fn nearestScene(v: *mtl.Metal) !void {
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
        tst.noteIf(!std.mem.eql(u8, got, &want), "metal nearest: pixel {d},{d} is {any}, want {any}", .{ x + 4, y + 4, got.*, want });
        try t.expectEqualSlices(u8, &want, got);
    };
}

test "metal: an image quad with the nearest filter draws whole texels (#2573)" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    try nearestScene(v);
}

test "metal: the image page grows, and its new rows draw as with the CPU renderer (#2573)" {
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
}

test "metal: meshes with a ramp or a tile paint are near the CPU renderer" {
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

fn keepTexture(_: *external.Texture) void {}

test "metal: textures of the program show each pixel with no copy" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    const w = 320;
    const h = 200;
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
    const target = try v.createOffscreen(w, h);
    defer v.destroyTarget(target);
    var img = try newImage(w, h);
    defer t.allocator.free(img.pixels);
    var want = try newImage(w, h);
    defer t.allocator.free(want.pixels);
    // The renderer draws the pictures itself, into two other targets.
    var made: [2]*mtl.Target = undefined;
    var tex: [2]external.Texture = undefined;
    for (&made, &tex) |*m, *x| {
        m.* = try v.createOffscreen(w, h);
        x.* = .init(w, h, .{ .metal = @ptrCast(m.*.texture) }, keepTexture);
    }
    defer for (made) |m| v.destroyTarget(m);
    var none = atlas_mod.Atlas.init(t.allocator);
    defer none.deinit();
    for (0..4) |step| {
        const k = step % 2;
        var pic: Scene = .{};
        defer pic.deinit(t.allocator);
        pic.reset(w, h);
        var pb = scene_mod.Builder.init(t.allocator, &pic, 1);
        for (0..32) |i| try pb.box(.{ .x = @intCast(i * 10), .y = 0, .w = 10, .h = h }, .{ .fill = .{ .r = @intCast(i * 7 + step), .g = @intCast(255 - i * 8), .b = @intCast(step * 60), .a = 255 } });
        try t.expect(tex[k].idle());
        v.setTarget(made[k]);
        try v.draw(&pic, &none);
        try v.readPixels(made[k], &want);
        try ui.ext.show(t.allocator, 4, &tex[k]);
        try moveExt(&ui, &rs, &seen);
        v.syncExternals(&rs);
        try t.expect(!tex[k].refused.load(.acquire));
        v.setTarget(target);
        try v.draw(&s, &rs);
        try v.readPixels(target, &img);
        try t.expectEqualSlices(u8, want.pixels, img.pixels);
    }
    try t.expectEqual(@as(usize, 1), v.exts.items.len);
}

test "metal: an external image of 1920x1200 at scale 2 shows each pixel, and a change uploads its part" {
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
}

test "metal: a stretched external image is near the CPU renderer, edges included" {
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
