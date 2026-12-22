//! Tests of the bands of a gradient of many stops (render/gradband.zig).
//! They count the pixels that a GPU fills, with no GPU and no clock, so a
//! gradient that fills its box once for each pair of stops fails here. The
//! float raster, with the formulas of the shaders, draws the cut quads and
//! the boxes: the bytes are the same.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
const raster = @import("raster");
const geom = @import("../base/geom.zig");
const cpu = @import("../render/cpu.zig");
const gradband = @import("../render/gradband.zig");
const Batch = @import("../render/batch.zig").Batch;
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const w = 640;
const h = 400;

/// The pixels that the quads with a gradient reach.
fn filled(quads: []const scene_mod.Quad) f32 {
    var sum: f32 = 0;
    for (quads) |*q| {
        const one = @reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
        if (q.kind != 0 or (one and !gradband.windowed(q))) continue;
        const r = Batch.reach(q, &.{});
        sum += @max(r[2] - r[0], 0) * @max(r[3] - r[1], 0);
    }
    return sum;
}

fn draw(s: *const scene_mod.Scene) ![]u8 {
    const px = try t.allocator.alloc(u8, s.width * s.height * 4);
    var img: cpu.Image = .{ .width = s.width, .height = s.height, .pixels = px };
    cpu.render(s, null, &img);
    return px;
}

/// Draws S with the float raster, which has the formulas of the shaders
/// for each pixel.
fn drawFloat(s: *const scene_mod.Scene) ![]u8 {
    const px = try t.allocator.alloc(u8, s.width * s.height * 4);
    @memset(px, 255);
    var scratch: scene_mod.Scene.Flat = .{};
    defer scratch.deinit(t.allocator);
    const flat = try s.flattened(t.allocator, &scratch);
    raster.renderFloat(false, flat.quads.items, &.{}, .{}, .{ .width = s.width, .height = s.height, .pixels = px }, .{ 0, 0, @intCast(s.width), @intCast(s.height) });
    return px;
}

/// Checks that CUT gives the bytes of WANT in the float raster, and the
/// colors of the CPU renderer within LEVELS.
fn equal(want: *const scene_mod.Scene, cut: *const scene_mod.Scene, levels: u8) !void {
    const fa = try drawFloat(want);
    defer t.allocator.free(fa);
    const fb = try drawFloat(cut);
    defer t.allocator.free(fb);
    try t.expectEqualSlices(u8, fa, fb);
    const a = try draw(want);
    defer t.allocator.free(a);
    const b = try draw(cut);
    defer t.allocator.free(b);
    var most: u8 = 0;
    for (a, b) |x, y| most = @max(most, @max(x, y) - @min(x, y));
    if (most > levels) {
        std.debug.print("{d} levels apart, at most {d}\n", .{ most, levels });
        return error.TestUnexpectedResult;
    }
}

/// Shows a frame with the style CSS, and checks that the pieces of each
/// GPU renderer give the bytes of the boxes. Gives the filled pixels, as a
/// part of the frame.
fn check(css: []const u8) !f32 {
    var hn: Harness = undefined;
    try hn.init();
    defer hn.deinit();
    var buf: [512]u8 = undefined;
    _ = try hn.eval(try std.fmt.bufPrint(&buf, "ztk::style add {{Frame.g {{ {s} }}}}; frame .f -width {d} -height {d}; ztk::class .f add g; pack .f; update", .{ css, w, h }));
    return same(hn.app.lastScene(), w * h, 0);
}

/// Checks that the pieces of S give its bytes. Gives the filled pixels as
/// a part of AREA.
fn same(s: *const scene_mod.Scene, area: f32, levels: u8) !f32 {
    var part: f32 = 0;
    for ([_]Batch.Options{ .{}, .{ .split = false } }) |o| {
        var b = Batch.init(t.allocator);
        defer b.deinit();
        try b.build(s, o);
        part = @max(part, filled(b.kept.items) / area);
        var cut = s.*;
        cut.quads = b.kept;
        try equal(s, &cut, levels);
    }
    // The page of the web build reads a flat list.
    var out: std.ArrayListUnmanaged(scene_mod.Quad) = .empty;
    defer out.deinit(t.allocator);
    const flat = try gradband.flat(t.allocator, s.quads.items, &out);
    part = @max(part, filled(flat) / area);
    var cut = s.*;
    cut.quads = .fromOwnedSlice(@constCast(flat));
    try equal(s, &cut, levels);
    return part;
}

test "gradband: a gradient of 2, 4, and 8 stops fills each pixel about once (#2520)" {
    const stops = [_][]const u8{
        "#1e3a8a, #06694c",
        "#1e3a8a, #1e40af 30%, #06694c 70%, #06694c 100%",
        "#1e3a8a, #1e40af 10%, #06694c 20%, red 40%, blue 55%, #0a0 70%, #333 85%, white",
    };
    for (stops, [_]f32{ 1.02, 1.08, 1.2 }) |s, most| {
        for ([_]u32{ 0, 20, 45, 90, 135, 180, 250, 315 }) |angle| {
            var buf: [256]u8 = undefined;
            const part = try check(try std.fmt.bufPrint(&buf, "background: linear-gradient({d}deg, {s});", .{ angle, s }));
            if (part > most or part < 1) {
                std.debug.print("{d}deg {s}: {d}\n", .{ angle, s, part });
                return error.TestUnexpectedResult;
            }
        }
    }
}

test "gradband: hard and clear stops, borders, and round corners keep their pixels (#2520)" {
    for ([_][]const u8{
        "background: linear-gradient(135deg, red, red 25%, blue 25%, blue 60%, white 60%, black);",
        "background: linear-gradient(60deg, rgba(255,0,0,0), rgba(0,255,0,0.5) 40%, transparent 70%, blue);",
        "background: linear-gradient(135deg, #1e3a8a, red 30%, #06694c); border: 5px solid black; border-radius: 24px;",
        "background: linear-gradient(110deg, rgba(0,0,0,0.3), red 30%, #06694c); border: 3px solid rgba(0,0,0,0.5); border-radius: 9px;",
        "background: linear-gradient(200deg, #1e3a8a, red 30%, #06694c); border: 4px solid white; opacity: 0.6;",
    }) |css| {
        const part = try check(css);
        // The edge of the box with the border fills twice.
        if (part > 1.2) {
            std.debug.print("{s}: {d}\n", .{ css, part });
            return error.TestUnexpectedResult;
        }
    }
}

test "gradband: parts at fractions of a pixel, in a small clip, and in a node keep their pixels (#2520)" {
    const c = struct {
        fn c(rgb: u24, a: u8) geom.Color {
            return .{ .r = @truncate(rgb >> 16), .g = @truncate(rgb >> 8), .b = @truncate(rgb), .a = a };
        }
    }.c;
    // The windows leave the start and the end of the line with no fill.
    const windows = [_][3]f32{ .{ 0.1, 0.35, 0 }, .{ 0.35, 0.6, 0 }, .{ 0.6, 0.9, 1 } };
    for (0..5) |mode| for ([_]f32{ 0, 33, 90, 135, 171 }) |angle| {
        var s: scene_mod.Scene = .{};
        defer s.deinit(t.allocator);
        // Mode 4 is larger than the most strips allow at the usual width.
        const side: u32 = if (mode == 4) 1500 else 420;
        s.reset(side, side);
        var b = scene_mod.Builder.init(t.allocator, &s, 1);
        const node = mode == 2 or mode == 3;
        if (mode == 1) b.pushClip(.{ .x = 90, .y = 41, .w = 130, .h = 201 });
        if (node) {
            const n = try b.pushNode(17, 9, .{ 30, 40, 300, 310 });
            if (mode == 3) s.nodes.items[n].s = 1.25;
        }
        const big: i32 = if (mode == 4) 1480 else 300;
        for (windows, [_]u24{ 0x1e3a8a, 0xff0000, 0x06694c }) |win, rgb| {
            try b.box(.{ .x = 10, .y = 7, .w = big, .h = big - 40 }, .{ .fill = c(rgb, 255), .fill2 = c(0x204060, 180), .gradient_angle_deg = angle, .radii = .{ 6, 6, 6, 6 }, .window = win });
        }
        if (node) b.popNode();
        if (mode == 1) b.popClip();
        // A box of a script is on whole units: move these to fractions.
        for (s.quads.items) |*q| {
            for (&q.rect, [4]f32{ 0.3, 0.6, 0.25, 0.5 }) |*v, d| v.* += d;
            if (mode == 1) for (&q.clip, [4]f32{ 0.5, 0, 0.25, 0.75 }) |*v, d| {
                v.* += d;
            };
        }
        // The integer path of the CPU renderer takes another primitive
        // for a piece with no corner. It is within 2 levels of the float
        // raster (render/raster/lower.zig). It never draws the strips.
        const part = try same(&s, @floatFromInt(big * big), 2);
        // `flat` gets the quads of a node with the node applied, not here.
        if (!node) try t.expect(part <= 1.12);
    };
}
