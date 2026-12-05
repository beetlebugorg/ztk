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

/// Draws a scene with both renderers and compares the images.
fn compare(v: *vk.Vulkan, name: []const u8, s: *const Scene, atlas: *const atlas_mod.Atlas) !void {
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
        const px: [4]u8 = if (d > 2) .{ 255, 0, 0, 255 } else .{ 255, 255, 255, 255 };
        @memcpy(diff[i..][0..4], &px);
    }
    const total = cpu_img.pixels.len / 4;
    tst.noteIf(count * 1000 > total, "vulkan {s}: {d} of {d} pixels differ by more than 2, worst {d}", .{ name, count, total, worst });
    if (count * 1000 > total) {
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

test "vulkan: an imported dma-buf draws the scene turned as the framebuffer does" {
    // The GPU path of --direct draws into the buffers of KMS turned by the
    // rotation. Each turn must equal the CPU image that Fbdev.view turns,
    // the rotation of the CPU path: R, G, B, X against B, G, R, X.
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const fbdev = @import("../platform/fbdev.zig");
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    if (!v.canExport()) return tst.skip("the device has no dma-buf export", .{});
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    const s = h.app.lastScene();
    var cpu_img = try newImage(s.width, s.height);
    defer t.allocator.free(cpu_img.pixels);
    cpu.render(s, &h.app.atlas, &cpu_img);
    const rots = [_]fbdev.Rotation{ .r0, .r90, .r180, .r270 };
    for (rots, 0..) |rot, turns| {
        const odd = turns & 1 == 1;
        const pw = if (odd) s.height else s.width;
        const ph = if (odd) s.width else s.height;
        // A dma-buf from the device itself stands in for a dumb buffer of a display.
        const src = v.createExported(pw, ph, &.{vk.drm_mod_linear}) catch |e| {
            if (e == error.NoExport) return tst.skip("no linear export: {s}", .{vk.reason()});
            return e;
        };
        defer v.destroyTarget(src);
        const fd = std.os.linux.dup(src.fd);
        const target = v.importDmabuf(@intCast(fd), pw, ph, src.stride, @intCast(turns)) catch |e| {
            _ = std.os.linux.close(@intCast(fd));
            if (e == error.NoExport) return tst.skip("no dma-buf import: {s}", .{vk.reason()});
            return e;
        };
        defer v.destroyTarget(target);
        v.setTarget(target);
        try v.draw(s, &h.app.atlas);
        var gpu_img = try newImage(pw, ph);
        defer t.allocator.free(gpu_img.pixels);
        try v.readPixels(target, &gpu_img);
        const want = try t.allocator.alloc(u8, gpu_img.pixels.len);
        defer t.allocator.free(want);
        var view = fbdev.Fbdev.view(want, pw, ph, pw * 4, .xrgb8888, rot);
        const stride = @as(usize, s.width) * 4;
        for (0..s.height) |y| view.writeRow(@intCast(y), cpu_img.pixels[y * stride ..][0..stride]);
        var count: usize = 0;
        var i: usize = 0;
        while (i < want.len) : (i += 4) {
            const g = gpu_img.pixels[i..][0..3];
            const c = [3]u8{ want[i + 2], want[i + 1], want[i] };
            for (0..3) |ch| {
                const d = if (g[ch] > c[ch]) g[ch] - c[ch] else c[ch] - g[ch];
                if (d > 2) {
                    count += 1;
                    break;
                }
            }
        }
        tst.noteIf(count * 1000 > want.len / 4, "turn {d}: {d} of {d} pixels differ", .{ turns, count, want.len / 4 });
        try t.expect(count * 1000 <= want.len / 4);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan-speed: the demo at 800x480 into an optimal and a linear target" {
    // The GPU path of --direct draws into linear buffers of a display.
    if (@import("builtin").os.tag != .linux or !build_options.vulkan) return error.SkipZigTest;
    const v = vk.Vulkan.init(t.allocator, .{}) catch return error.SkipZigTest;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    const s = h.app.lastScene();
    const kinds = [_][]const u8{ "optimal", "linear" };
    for (kinds) |kind| {
        const target = if (std.mem.eql(u8, kind, "optimal")) try v.createOffscreen(s.height, s.width) else v.createExported(s.height, s.width, &.{vk.drm_mod_linear}) catch return error.SkipZigTest;
        defer v.destroyTarget(target);
        target.turns = 3;
        v.setTarget(target);
        try v.draw(s, &h.app.atlas);
        const t0 = std.Io.Clock.awake.now(t.io);
        const runs = 100;
        for (0..runs) |_| try v.draw(s, &h.app.atlas);
        const ns = t0.untilNow(t.io, .awake).toNanoseconds();
        tst.note("vulkan-speed: {d:.3} ms for one draw of {d} quads at {d}x{d} into an {s} target", .{ @as(f64, @floatFromInt(ns)) / 1e6 / runs, s.quads.items.len, s.width, s.height, kind });
    }
}

test "vulkan: a turned rect covers the places of its pixels in Fbdev" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const fbdev = @import("../platform/fbdev.zig");
    const sw: u32 = 7;
    const sh: u32 = 5;
    const rect: r.Rect = .{ 1, 2, 4, 5 };
    const rots = [_]fbdev.Rotation{ .r0, .r90, .r180, .r270 };
    for (rots, 0..) |rot, turns| {
        const odd = turns & 1 == 1;
        const pw = if (odd) sh else sw;
        const ph = if (odd) sw else sh;
        var mem: [7 * 5 * 4]u8 = undefined;
        @memset(&mem, 0);
        var view = fbdev.Fbdev.view(&mem, pw, ph, pw * 4, .xrgb8888, rot);
        // A white rect on a black scene: its panel pixels must be the turned rect.
        var row: [7 * 4]u8 = undefined;
        for (0..sh) |y| {
            for (0..sw) |x| {
                const in = x >= rect[0] and x < rect[2] and y >= rect[1] and y < rect[3];
                @memset(row[x * 4 ..][0..4], if (in) 255 else 0);
            }
            view.writeRow(@intCast(y), row[0 .. sw * 4]);
        }
        const q = vk.Vulkan.turnRect(rect, @intCast(turns), pw, ph);
        for (0..ph) |y| for (0..pw) |x| {
            const white = mem[(y * pw + x) * 4] == 255;
            const in = x >= q[0] and x < q[2] and y >= q[1] and y < q[3];
            try t.expectEqual(white, in);
        };
    }
}

test "vulkan: a draw of the damage into an imported target equals a whole draw" {
    // The GPU path of --direct keeps the image of each buffer and draws the
    // damage of the last two frames, turned.
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    if (!v.canExport()) return tst.skip("the device has no dma-buf export", .{});
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    for (0..4) |turns| {
        _ = try h.eval("set msg {Type a name, then press Enter.}; update");
        const s0 = h.app.lastScene();
        const odd = turns & 1 == 1;
        const pw = if (odd) s0.height else s0.width;
        const ph = if (odd) s0.width else s0.height;
        const src = v.createExported(pw, ph, &.{vk.drm_mod_linear}) catch |e| {
            if (e == error.NoExport) return tst.skip("no linear export: {s}", .{vk.reason()});
            return e;
        };
        defer v.destroyTarget(src);
        const fd = std.os.linux.dup(src.fd);
        const target = v.importDmabuf(@intCast(fd), pw, ph, src.stride, @intCast(turns)) catch |e| {
            _ = std.os.linux.close(@intCast(fd));
            if (e == error.NoExport) return tst.skip("no dma-buf import: {s}", .{vk.reason()});
            return e;
        };
        defer v.destroyTarget(target);
        v.setTarget(target);
        try v.draw(s0, &h.app.atlas);
        const before = try t.allocator.dupe(scene_mod.Quad, s0.quads.items);
        defer t.allocator.free(before);
        _ = try h.eval("set msg {Hello, Ada! A longer line.}; update");
        const s1 = h.app.lastScene();
        var damage: r.Damage = .{};
        r.sceneDamage(before, s1.quads.items, s1.width, s1.height, &damage);
        try t.expect(damage.n > 0);
        try v.drawDamage(s1, &h.app.atlas, damage.items());
        var got = try newImage(pw, ph);
        defer t.allocator.free(got.pixels);
        try v.readPixels(target, &got);
        // The whole draw of the same scene into a second target.
        const whole = try v.createOffscreen(pw, ph);
        defer v.destroyTarget(whole);
        whole.turns = @intCast(turns);
        v.setTarget(whole);
        try v.draw(s1, &h.app.atlas);
        var want = try newImage(pw, ph);
        defer t.allocator.free(want.pixels);
        try v.readPixels(whole, &want);
        var count: usize = 0;
        var i: usize = 0;
        while (i < want.pixels.len) : (i += 4) {
            if (!std.mem.eql(u8, got.pixels[i..][0..3], want.pixels[i..][0..3])) count += 1;
        }
        tst.noteIf(count > 0, "turn {d}: {d} pixels differ", .{ turns, count });
        try t.expectEqual(@as(usize, 0), count);
    }
    try t.expectEqual(@as(u32, 0), v.validation_messages);
}

test "vulkan: a buffer of the CMA heap imports and draws as the framebuffer does" {
    // A display that scans out only contiguous memory (the DSI of a Pi 5)
    // gets buffers of the CMA heap, which the GPU draws into.
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const kms = @import("../platform/kms.zig");
    const fbdev = @import("../platform/fbdev.zig");
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    var h: testing_h.Harness = undefined;
    try h.initExamples(false);
    defer h.deinit();
    try h.loadFile("examples/demo.tcl");
    try h.update();
    const s = h.app.lastScene();
    // Turned once, so the panel is s.height x s.width.
    const pw = s.height;
    const ph = s.width;
    const stride = std.mem.alignForward(u32, pw * 4, 64);
    const fd = kms.allocCma(kms.Kms.gpuBytes(stride, ph)) catch |e| return tst.skip("no CMA heap: {s}", .{@errorName(e)});
    const map = std.posix.mmap(null, @intCast(kms.Kms.gpuBytes(stride, ph)), .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0) catch {
        _ = std.os.linux.close(fd);
        return error.SkipZigTest;
    };
    defer std.posix.munmap(map);
    const target = v.importDmabuf(fd, pw, ph, stride, 1) catch |e| {
        _ = std.os.linux.close(fd);
        if (e == error.NoExport) return tst.skip("no import of the CMA buffer: {s}", .{vk.reason()});
        return e;
    };
    defer v.destroyTarget(target);
    v.setTarget(target);
    try v.draw(s, &h.app.atlas);
    var cpu_img = try newImage(s.width, s.height);
    defer t.allocator.free(cpu_img.pixels);
    cpu.render(s, &h.app.atlas, &cpu_img);
    const want = try t.allocator.alloc(u8, @as(usize, stride) * ph);
    defer t.allocator.free(want);
    var view = fbdev.Fbdev.view(want, pw, ph, stride, .xrgb8888, .r90);
    const row_len = @as(usize, s.width) * 4;
    for (0..s.height) |y| view.writeRow(@intCast(y), cpu_img.pixels[y * row_len ..][0..row_len]);
    // The CPU reads the memory that a display would scan out.
    var count: usize = 0;
    for (0..ph) |y| for (0..pw) |x| {
        const at = y * stride + x * 4;
        const g = map[at..][0..3];
        const c = [3]u8{ want[at + 2], want[at + 1], want[at] };
        for (0..3) |ch| {
            const d = if (g[ch] > c[ch]) g[ch] - c[ch] else c[ch] - g[ch];
            if (d > 2) {
                count += 1;
                break;
            }
        }
    };
    tst.noteIf(count * 1000 > pw * ph, "cma: {d} of {d} pixels differ", .{ count, pw * ph });
    try t.expect(count * 1000 <= pw * ph);
}

test "vulkan: a CMA buffer of a 720x1280 panel imports, before and after a display imports it" {
    // The DSI panel of a Pi 5 (card1). A machine with no CMA heap or no
    // card1 skips the parts it cannot do.
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const kms = @import("../platform/kms.zig");
    const v = open() orelse return error.SkipZigTest;
    defer v.deinit();
    const w: u32 = 720;
    const h: u32 = 1280;
    const stride: u32 = w * 4;
    for (0..2) |pass| {
        const fd = kms.allocCma(kms.Kms.gpuBytes(stride, h)) catch |e| return tst.skip("no CMA heap: {s}", .{@errorName(e)});
        var card: i32 = -1;
        defer if (card >= 0) {
            _ = std.os.linux.close(card);
        };
        if (pass == 1) {
            card = @intCast(std.os.linux.open("/dev/dri/card1", .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0));
            if (card < 0) {
                _ = std.os.linux.close(fd);
                return tst.skip("no card1", .{});
            }
            const handle = kms.primeImport(card, fd) catch |e| {
                _ = std.os.linux.close(fd);
                return tst.skip("card1 does not import: {s}", .{@errorName(e)});
            };
            _ = handle;
        }
        const target = v.importDmabuf(fd, w, h, stride, 0) catch |e| {
            _ = std.os.linux.close(fd);
            tst.note("pass {d}: {s}: {s}", .{ pass, @errorName(e), vk.reason() });
            return e;
        };
        v.destroyTarget(target);
    }
}
