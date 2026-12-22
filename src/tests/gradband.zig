//! Tests of the bands of a gradient of many stops (render/gradband.zig).
//! They count the pixels that a GPU fills, with no GPU and no clock, so a
//! gradient that fills its box once for each pair of stops fails here. The
//! CPU renderer draws the cut quads and the boxes: the bytes are the same.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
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
        const same = @reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
        if (q.kind != 0 or (same and !gradband.windowed(q))) continue;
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

/// Shows a frame with the style CSS, and checks that the pieces of each
/// GPU renderer give the bytes of the boxes. Gives the filled pixels, as a
/// part of the frame.
fn check(css: []const u8) !f32 {
    var hn: Harness = undefined;
    try hn.init();
    defer hn.deinit();
    var buf: [512]u8 = undefined;
    _ = try hn.eval(try std.fmt.bufPrint(&buf, "ztk::style add {{Frame.g {{ {s} }}}}; frame .f -width {d} -height {d}; ztk::class .f add g; pack .f; update", .{ css, w, h }));
    const s = hn.app.lastScene();
    const want = try draw(s);
    defer t.allocator.free(want);
    var part: f32 = 0;
    for ([_]Batch.Options{ .{}, .{ .split = false } }) |o| {
        var b = Batch.init(t.allocator);
        defer b.deinit();
        try b.build(s, o);
        part = @max(part, filled(b.kept.items) / (w * h));
        var cut = s.*;
        cut.quads = b.kept;
        const got = try draw(&cut);
        defer t.allocator.free(got);
        try t.expectEqualSlices(u8, want, got);
    }
    // The page of the web build reads a flat list.
    var out: std.ArrayListUnmanaged(scene_mod.Quad) = .empty;
    defer out.deinit(t.allocator);
    const flat = try gradband.flat(t.allocator, s.quads.items, &out);
    part = @max(part, filled(flat) / (w * h));
    var cut = s.*;
    cut.quads = .fromOwnedSlice(@constCast(flat));
    const got = try draw(&cut);
    defer t.allocator.free(got);
    try t.expectEqualSlices(u8, want, got);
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
