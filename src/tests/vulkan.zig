//! Tests of the Vulkan renderer. Each test starts with `Vulkan.init`. A
//! machine with no Vulkan device prints `SKIP: no Vulkan device` and the
//! test returns. The scenes are the golden scenes of the CPU renderer.
//! The two images may differ by at most 2 levels in a channel, in at most
//! 0.1 % of the pixels. Validation is on, and any message fails a test.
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
        try buildShortcutScene(t.allocator, &a, variant);
        var b: Scene = .{};
        defer b.deinit(t.allocator);
        try buildShortcutScene(t.allocator, &b, variant);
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
        const part_kept = v.kept.items.len;
        try v.readDamage(target, &part);
        // The same scene again changes nothing.
        try v.draw(&b, &atlas);
        try t.expect(v.damage != null and v.damage.?.n == 0);
        target.history.forget();
        try v.draw(&b, &atlas);
        try t.expect(v.damage == null);
        try v.readPixels(target, &full);
        try t.expect(part_kept <= v.kept.items.len);
        try t.expectEqualSlices(u8, full.pixels, part.pixels);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

/// A list in a node scrolled to (DX, DY), over a background of one color
/// (or a gradient with GRADIENT_BG), with a bar over the node.
fn buildScrollScene(gpa: std.mem.Allocator, s: *Scene, dx: f32, dy: f32, gradient_bg: bool) !void {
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
            try buildScrollScene(t.allocator, &s, st[0], st[1], gradient_bg);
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

/// Opaque boxes with round corners, borders, fractional and whole edges,
/// clips, a moved node, and boxes that hide others: what `cull` splits and
/// leaves out.
fn buildShortcutScene(gpa: std.mem.Allocator, s: *Scene, variant: usize) !void {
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

test "vulkan: hidden quads left out and split boxes draw the same bytes" {
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    for (0..4) |variant| {
        var s: Scene = .{};
        defer s.deinit(t.allocator);
        try buildShortcutScene(t.allocator, &s, variant);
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
        try t.expect(v.stats.culled > 0 or v.kept.items.len > s.quads.items.len);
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
