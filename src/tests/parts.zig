//! The parts of a scene (`render/gpu/parts.zig`) on a device for the tests
//! that draws triangles with 4 samples for each pixel, as the V3D of the
//! Raspberry Pi does: inside a shape the pixels are those of the exact
//! raster, and at an edge they differ by the samples only.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const raster = @import("raster");
const gpu = @import("../render/gpu/device.zig");
const parts = @import("../render/gpu/parts.zig");
const Scene = @import("../scene.zig").Scene;
const t = std.testing;

const Soft = struct {
    var frames: u32 = 0;
    /// The lists of the last frame: triangles, pictures, primitives, parts.
    var counts: [4]usize = undefined;
    /// The kept vertices of the last frame, and the parts that draw them.
    var kept: usize = 0;
    var kept_parts: usize = 0;

    const vtable: gpu.Device.VTable = .{ .name = "soft", .fill = fill, .scene = scene, .max_prims = 1024 };
    const device: gpu.Device = .{ .vtable = &vtable };

    fn fill(_: ?*anyopaque, _: raster.Image, _: [4]u8, _: []const gpu.Fill) bool {
        return false;
    }

    /// The samples in 1/16 of a pixel. The rows and the columns have one
    /// each.
    const places = [4][2]f32{ .{ 6, 2 }, .{ 14, 6 }, .{ 2, 10 }, .{ 10, 14 } };

    fn scene(_: ?*anyopaque, out: raster.Image, p: *const parts.Parts) bool {
        frames += 1;
        kept = p.kept.items.len;
        kept_parts = 0;
        for (p.list.items) |x| if (x == .mesh and x.mesh.kept) {
            kept_parts += 1;
        };
        counts = .{ (p.vertices.items.len + p.kept.items.len) / 3, p.pictures.items.len / 6, p.prims.items.len, p.list.items.len };
        const n = @as(usize, out.width) * out.height;
        const s = t.allocator.alloc([4][4]u8, n) catch return false;
        defer t.allocator.free(s);
        @memset(s, @splat(p.clear));
        for (p.list.items) |part| switch (part) {
            .mesh => |m| for (p.draws.items[m.first..m.end]) |d| {
                const from = if (m.kept) p.kept.items else p.vertices.items;
                var i = d.first;
                while (i < d.first + d.count) : (i += 3) {
                    var v = from[i..][0..3].*;
                    for (&v) |*c| {
                        c.x += m.offset[0];
                        c.y += m.offset[1];
                    }
                    triangle(s, out.width, &v, m.clip, p.colors.items[d.color]);
                }
            },
            .pictures => |m| {
                var i = m.first;
                if (m.page.kind == .tiles) {
                    while (i < m.end) : (i += 3) tiled(s, out.width, p.pictures.items[i..][0..3], m.clip, &m.page);
                } else while (i < m.end) : (i += 6) picture(s, out.width, p.pictures.items[i], p.pictures.items[i + 2], &m.page);
            },
            .prims => |m| {
                // The mean of the samples, the primitives over it, and the
                // result to each sample.
                resolve(s, out.pixels);
                raster.prim.runAll(false, p.prims.items[m.first..m.end], .{ .pixels = out.pixels, .width = out.width, .height = out.height }, .{ 0, 0, @intCast(out.width), @intCast(out.height) });
                for (s, 0..) |*x, i| {
                    const px = out.pixels[i * 4 ..][0..4].*;
                    if (!std.meta.eql(px, mean(x.*))) x.* = @splat(px);
                }
            },
        };
        resolve(s, out.pixels);
        if (p.bgr) for (0..n) |i| std.mem.swap(u8, &out.pixels[i * 4], &out.pixels[i * 4 + 2]);
        return true;
    }

    fn mean(x: [4][4]u8) [4]u8 {
        var o: [4]u8 = undefined;
        for (&o, 0..) |*c, k| c.* = @intCast((@as(u32, x[0][k]) + x[1][k] + x[2][k] + x[3][k] + 2) / 4);
        return o;
    }

    fn resolve(s: []const [4][4]u8, px: []u8) void {
        for (s, 0..) |x, i| px[i * 4 ..][0..4].* = mean(x);
    }

    fn triangle(s: [][4][4]u8, width: u32, v: *const [3]parts.Vertex, clip: [4]u16, color: [4]u8) void {
        const r = span(v, .x, clip[0], clip[2]);
        const rows = span(v, .y, clip[1], clip[3]);
        for (rows[0]..rows[1]) |y| for (r[0]..r[1]) |x| for (places, 0..) |at, k| {
            const px = @as(f32, @floatFromInt(x)) * 16 + at[0];
            const py = @as(f32, @floatFromInt(y)) * 16 + at[1];
            const e = [3]f32{ side(v[0], v[1], px, py), side(v[1], v[2], px, py), side(v[2], v[0], px, py) };
            if ((e[0] >= 0 and e[1] >= 0 and e[2] >= 0) or (e[0] <= 0 and e[1] <= 0 and e[2] <= 0)) s[y * width + x][k] = color;
        };
    }

    /// The pixels of the triangle V along the axis A, from LO to HI.
    fn span(v: anytype, comptime a: enum { x, y }, lo: usize, hi: usize) [2]usize {
        const n = @tagName(a);
        const from = @divFloor(@as(i32, @min(@field(v[0], n), @field(v[1], n), @field(v[2], n))), 16);
        const to = @divFloor(@as(i32, @max(@field(v[0], n), @field(v[1], n), @field(v[2], n))), 16) + 1;
        const x0: usize = @intCast(std.math.clamp(from, @as(i32, @intCast(lo)), @as(i32, @intCast(@max(lo, hi)))));
        return .{ x0, @max(x0, @as(usize, @intCast(std.math.clamp(to, 0, @as(i32, @intCast(hi)))))) };
    }

    /// How far (X, Y) is on the left of A to B, times the length.
    fn side(a: anytype, b: @TypeOf(a), x: f32, y: f32) f32 {
        const f = struct {
            fn of(v: i16) f32 {
                return @floatFromInt(v);
            }
        }.of;
        return (f(b.x) - f(a.x)) * (y - f(a.y)) - (f(b.y) - f(a.y)) * (x - f(a.x));
    }

    /// A triangle of a pattern: the texel at the middle of a pixel, for each
    /// sample that the triangle covers.
    fn tiled(s: [][4][4]u8, width: u32, v: *const [3]parts.PictureVertex, clip: [4]u16, g: *const parts.Page) void {
        const r = span(v, .x, clip[0], clip[2]);
        const rows = span(v, .y, clip[1], clip[3]);
        const page: [*]const u8 = @ptrFromInt(@as(usize, @intCast(g.addr)));
        const whole = side(v[0], v[1], @floatFromInt(v[2].x), @floatFromInt(v[2].y));
        for (rows[0]..rows[1]) |y| for (r[0]..r[1]) |x| {
            var on: [4]bool = undefined;
            for (places, &on) |at, *o| {
                const px = @as(f32, @floatFromInt(x)) * 16 + at[0];
                const py = @as(f32, @floatFromInt(y)) * 16 + at[1];
                const e = [3]f32{ side(v[0], v[1], px, py), side(v[1], v[2], px, py), side(v[2], v[0], px, py) };
                o.* = (e[0] >= 0 and e[1] >= 0 and e[2] >= 0) or (e[0] <= 0 and e[1] <= 0 and e[2] <= 0);
            }
            if (!(on[0] or on[1] or on[2] or on[3])) continue;
            const cx = @as(f32, @floatFromInt(x)) * 16 + 8;
            const cy = @as(f32, @floatFromInt(y)) * 16 + 8;
            const k = [3]f32{ side(v[1], v[2], cx, cy) / whole, side(v[2], v[0], cx, cy) / whole, side(v[0], v[1], cx, cy) / whole };
            const u = v[0].u * k[0] + v[1].u * k[1] + v[2].u * k[2];
            const w = v[0].v * k[0] + v[1].v * k[1] + v[2].v * k[2];
            // The shader takes no place below 0.
            std.debug.assert(u >= 0 and w >= 0);
            const tx = @as(usize, @intFromFloat(u)) % g.tile[0];
            const ty = @as(usize, @intFromFloat(w)) % g.tile[1];
            const c = page[ty * g.stride + tx * 4 ..][0..4];
            const weight = raster.prim.mul8(c[3], g.a);
            if (weight == 0) continue;
            const d = &s[y * width + x];
            var px = mean(d.*);
            raster.prim.blend(false, &px, c[0..3].*, weight);
            for (d, on) |*z, o| if (o) {
                z.* = px;
            };
        };
    }

    fn picture(s: [][4][4]u8, width: u32, a: parts.PictureVertex, b: parts.PictureVertex, g: *const parts.Page) void {
        const x0: usize = @intCast(@divExact(a.x, 16));
        const y0: usize = @intCast(@divExact(a.y, 16));
        const w: usize = @as(usize, @intCast(@divExact(b.x, 16))) - x0;
        const h: usize = @as(usize, @intCast(@divExact(b.y, 16))) - y0;
        const size: usize = if (g.kind == .images) 4 else 1;
        const page: [*]const u8 = @ptrFromInt(@as(usize, @intCast(g.addr)));
        for (0..h) |y| for (0..w) |x| {
            const tex = page + (@as(usize, @intFromFloat(a.v)) + y) * g.stride + (@as(usize, @intFromFloat(a.u)) + x) * size;
            const c = if (g.kind == .images) tex[0..3].* else g.color;
            const weight = raster.prim.mul8(if (g.kind == .images) tex[3] else tex[0], g.a);
            if (weight == 0) continue;
            const d = &s[(y0 + y) * width + x0 + x];
            var px = mean(d.*);
            raster.prim.blend(false, &px, c, weight);
            d.* = @splat(px);
        };
    }
};

/// A canvas with areas, lines, letters, small images, and a card over them.
/// The text is black on a light area.
const script =
    \\ztk::draw create p
    \\ztk::draw fill p {M 0 0 L 200 10 L 180 120 L 90 60 L 10 140 Z} -color #3080c0
    \\ztk::draw fill p {M 20 20 L 120 25 L 70 90 Z} -color #f0e0b0
    \\ztk::draw stroke p {M 5 150 C 60 40 120 200 230 30} -color #202020 -width 3
    \\ztk::draw stroke p {M 5 160 L 230 155} -color #a00000 -width 0.4
    \\ztk::draw fill p {M 150 20 L 220 40 L 190 100 Z} -color #00ff0080
    \\image create photo sign -width 12 -height 12
    \\sign put #ff00ff -to 2 2 10 10
    \\canvas .c -width 260 -height 180 -background #d8e8f0 -highlightthickness 0
    \\pack .c
    \\.c create picture 10 5 -picture p
    \\foreach {x y} {30 30 60 40 90 44 40 100} { .c create image $x $y -image sign -anchor nw }
    \\image create photo dots -width 7 -height 5
    \\dots put #800000 -to 1 1 3 3
    \\.c paint create waves -type pattern -image dots -units canvas
    \\.c create path {M 30 100 L 120 110 L 110 170 L 20 150 Z} -fill "" -outline "" -fills {{paint waves}}
    \\.c create image 200 60 -image sign -transform {0.866 0.5 -0.5 0.866 56 -92}
    \\.c create path {M 200 110 L 250 110 L 250 170 L 200 170 Z M 215 125 L 235 125 L 235 155 L 215 155 Z} -fill #804000 -outline "" -fillrule evenodd
    \\.c create path {M 160 120 L 195 170 L 195 120 L 160 170 Z} -fill #408000 -outline ""
    \\.c create polygon 125 120 155 120 125 165 155 165 140 110 -fill #004080 -outline ""
    \\.c create line 20 172 90 176 60 150 40 178 -fill #40404080 -width 6
    \\.c create text 130 90 -text "12 fathoms" -anchor nw
    \\frame .card -background white -borderwidth 1 -relief solid
    \\place .card -x 150 -y 100 -width 70 -height 50
;

/// The pixels of the canvas with the option -edges EDGES.
fn drawn(h: *Harness, edges: []const u8) ![]u8 {
    var buf: [80]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, ".c configure -edges {s}; update", .{edges}));
    return t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
}

test "parts: a canvas with fast edges differs from the exact one only at the edges" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const before = gpu.device;
    defer gpu.device = before;
    gpu.device = Soft.device;
    Soft.frames = 0;
    _ = try h.eval(script);
    const exact = try drawn(&h, "exact");
    defer t.allocator.free(exact);
    // An app that did not ask gets the exact edges.
    try t.expectEqual(0, Soft.frames);
    const fast = try drawn(&h, "fast");
    defer t.allocator.free(fast);
    try t.expectEqual(1, Soft.frames);
    try t.expect(Soft.counts[0] > 40);
    // The signs and the letters are pictures and no primitives of their own.
    try t.expect(Soft.counts[1] >= 4 + 9);
    try t.expect(Soft.counts[2] < 24);
    const width = h.head.image(h.win).?.width;
    var differ: usize = 0;
    var inside: usize = 0;
    for (0..exact.len / 4) |i| {
        const a = exact[i * 4 ..][0..3];
        const b = fast[i * 4 ..][0..3];
        var most: u32 = 0;
        for (a, b) |x, y| most = @max(most, @abs(@as(i32, x) - y));
        if (most > 2) differ += 1;
        // A pixel whose neighbors have its color is inside a shape.
        const x = i % width;
        const y = i / width;
        if (x == 0 or y == 0 or x + 1 == width or (i + width) * 4 + 4 > exact.len) continue;
        const same = for ([_]usize{ i - 1, i + 1, i - width, i + width }) |j| {
            if (!std.mem.eql(u8, exact[j * 4 ..][0..3], a)) break false;
        } else true;
        if (!same) continue;
        inside += 1;
        try t.expectEqualSlices(u8, a, b);
    }
    try t.expect(inside > 20_000);
    try t.expect(differ > 100 and differ < 3000);
    // The exact way comes back with no pixel of the other.
    const again = try drawn(&h, "exact");
    defer t.allocator.free(again);
    try t.expectEqualSlices(u8, exact, again);
}

test "parts: a thin line keeps one pixel of width, and a far corner is cut" {
    var p: parts.Parts = .{};
    defer p.deinit(t.allocator);
    var sc: Scene = .{};
    defer sc.quads.deinit(t.allocator);
    try sc.quads.append(t.allocator, undefined);
    var q = std.mem.zeroes(raster.Quad);
    q.kind = @backingInt(raster.Kind.mesh);
    q.rect = .{ -9000, -9000, 18000, 18000 };
    q.clip = .{ 0, 0, 100, 80 };
    q.fill = .{ 1, 0, 0, 1 };
    q.params = .{ parts.fast_edges, 0, 0.1, 1 };
    q.mesh = .{ 0, 6 };
    // A line of 0.2 pixels at y 40, with its corners as offsets.
    const line = [4][6]f32{ .{ 10, 40, 0, -0.1, 0, 0 }, .{ 90, 40, 0, -0.1, 0, 0 }, .{ 90, 40, 0, 0.1, 0, 0 }, .{ 10, 40, 0, 0.1, 0, 0 } };
    const idx = [6]u32{ 0, 1, 2, 0, 2, 3 };
    const img: raster.Image = .{ .width = 100, .height = 80, .pixels = &.{} };
    sc.quads.items[0] = q;
    try p.build(t.allocator, &sc, .{ .mesh_pts = &line, .mesh_idx = &idx }, img, null, &.{}, 8);
    try t.expectEqual(6, p.vertices.items.len);
    try t.expectEqual(39.5 * 16, @as(f32, @floatFromInt(p.vertices.items[0].y)));
    try t.expectEqual(40.5 * 16, @as(f32, @floatFromInt(p.vertices.items[2].y)));
    // A triangle around the image, with corners past the range of a vertex:
    // all of the image keeps its color.
    q.params[2] = 0;
    q.mesh = .{ 0, 3 };
    const far = [3][6]f32{ .{ -9000, -9000, 0, 0, 0, 0 }, .{ 9000, -200, 0, 0, 0, 0 }, .{ -200, 9000, 0, 0, 0, 0 } };
    sc.quads.items[0] = q;
    try p.build(t.allocator, &sc, .{ .mesh_pts = &far, .mesh_idx = &idx }, img, null, &.{}, 8);
    try t.expect(p.vertices.items.len > 3);
    var pixels: [100 * 80 * 4]u8 = undefined;
    try t.expect(Soft.scene(null, .{ .width = 100, .height = 80, .pixels = &pixels }, &p));
    for (0..100 * 80) |i| try t.expectEqual([4]u8{ 255, 0, 0, 255 }, pixels[i * 4 ..][0..4].*);
    // A triangle outside of the clip is left out.
    q.clip = .{ 0, 0, 5, 5 };
    sc.quads.items[0] = q;
    try p.build(t.allocator, &sc, .{ .mesh_pts = &line, .mesh_idx = &idx }, img, null, &.{}, 8);
    try t.expectEqual(0, p.list.items.len);
}

test "parts: a scroll of a canvas writes no triangle again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The way of a screen that keeps its last frame, as the Raspberry Pi.
    h.head.damage_only = true;
    const before = gpu.device;
    defer gpu.device = before;
    gpu.device = Soft.device;
    _ = try h.eval(script);
    _ = try h.eval(".c configure -edges fast -scrollregion {-400 -400 800 800} -xscrollincrement 1 -yscrollincrement 1; update");
    // The second paint of a content is the one that the canvas keeps.
    _ = try h.eval(".c xview scroll 1 units; update");
    Soft.frames = 0;
    _ = try h.eval(".c xview scroll 3 units; .c yview scroll 2 units; update");
    try t.expectEqual(1, Soft.frames);
    try t.expect(Soft.kept_parts > 0);
    const kept = Soft.kept;
    try t.expect(kept > 100);
    const first = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(first);
    // The same frame again draws nothing.
    _ = try h.eval(".c xview scroll 0 units; update");
    try t.expectEqual(1, Soft.frames);
    _ = try h.eval(".c xview scroll 5 units; .c yview scroll 1 units; update");
    try t.expectEqual(2, Soft.frames);
    try t.expectEqual(kept, Soft.kept);
    // Back at the first place, the picture is the first one, and the kept
    // triangles give the pixels of triangles that are made new.
    _ = try h.eval(".c xview scroll -5 units; .c yview scroll -1 units; update");
    try t.expectEqual(kept, Soft.kept);
    try t.expectEqualSlices(u8, first, h.head.image(h.win).?.pixels);
    const fresh = fresh: {
        var other: Harness = undefined;
        try other.init();
        defer other.deinit();
        _ = try other.eval(script);
        _ = try other.eval(".c configure -edges fast -scrollregion {-400 -400 800 800} -xscrollincrement 1 -yscrollincrement 1; .c xview scroll 4 units; .c yview scroll 2 units; update");
        break :fresh try t.allocator.dupe(u8, other.head.image(other.win).?.pixels);
    };
    defer t.allocator.free(fresh);
    try t.expectEqualSlices(u8, fresh, first);
    // With the memory of a screen, the frame goes there, red and blue in
    // the places of a screen, and nothing is left to copy.
    const im = h.head.image(h.win).?;
    const screen = try t.allocator.alloc(u8, im.pixels.len);
    defer t.allocator.free(screen);
    @memset(screen, 0);
    const ctx = h.head.windows.items[0].surface;
    @TypeOf(h.head.*).screenTo(ctx, screen, im.width, im.height);
    _ = try h.eval(".c xview scroll 1 units; update; .c xview scroll -1 units; update");
    for (0..first.len / 4) |i| {
        const a = first[i * 4 ..][0..3];
        const b = screen[i * 4 ..][0..3];
        if (a[0] != b[2] or a[1] != b[1] or a[2] != b[0]) return error.WrongScreen;
    }
    var seen: u64 = 0;
    const other = try t.allocator.alloc(u8, im.pixels.len);
    defer t.allocator.free(other);
    @memset(other, 7);
    try t.expect(@TypeOf(h.head.*).copyTo(ctx, other, im.width, im.height, &seen));
    try t.expect(std.mem.allEqual(u8, other, 7));
    // Off the screen again, the next frame of parts is copied in whole.
    @TypeOf(h.head.*).screenTo(ctx, null, 0, 0);
    _ = try h.eval(".c xview scroll 1 units; update; .c xview scroll -1 units; update");
    try t.expect(@TypeOf(h.head.*).copyTo(ctx, other, im.width, im.height, &seen));
    for (0..first.len / 4) |i| {
        const a = first[i * 4 ..][0..3];
        const b = other[i * 4 ..][0..3];
        if (a[0] != b[2] or a[1] != b[1] or a[2] != b[0]) return error.WrongCopy;
    }
    // The exact edges come back through the image of the last frame.
    _ = try h.eval(".c configure -edges exact; update");
    const exact = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(exact);
    var differ: usize = 0;
    for (0..exact.len / 4) |i| {
        if (!std.mem.eql(u8, exact[i * 4 ..][0..3], first[i * 4 ..][0..3])) differ += 1;
    }
    try t.expect(differ > 100 and differ < 4000);
}

test "parts: with the memory of a screen, a canvas with exact edges still draws by the damage" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.damage_only = true;
    const before = gpu.device;
    defer gpu.device = before;
    gpu.device = Soft.device;
    _ = try h.eval(script);
    _ = try h.eval(".c configure -scrollregion {-400 -400 800 800} -xscrollincrement 1 -yscrollincrement 1; update");
    _ = try h.eval(".c xview scroll 1 units; update");
    const im = h.head.image(h.win).?;
    const screen = try t.allocator.alloc(u8, im.pixels.len);
    defer t.allocator.free(screen);
    @memset(screen, 0);
    const shown = try t.allocator.alloc(u8, im.pixels.len);
    defer t.allocator.free(shown);
    @memset(shown, 0);
    const H = @TypeOf(h.head.*);
    const ctx = h.head.windows.items[0].surface;
    var seen: u64 = 0;
    Soft.frames = 0;
    // The frames of the board: it offers a page of the screen before each
    // draw, asks if the frame went there, and copies when it did not.
    for (0..4) |k| {
        H.screenTo(ctx, screen, im.width, im.height);
        _ = try h.eval(".c xview scroll 2 units; update");
        try t.expect(!H.onScreen(ctx, &seen));
        // The image of the last frame stays: a new one costs a whole draw.
        try t.expectEqual(im.pixels.ptr, h.head.image(h.win).?.pixels.ptr);
        try t.expect(H.copyTo(ctx, shown, im.width, im.height, &seen));
        const d = H.lastDamage(ctx);
        var area: i64 = 0;
        for (d.items()) |r| area += @as(i64, r[2]) * r[3];
        // After the first copy, a scroll of 2 pixels draws a strip, and
        // not the canvas.
        if (k > 0 and area >= @as(i64, im.width) * im.height) return error.WholeFrame;
    }
    try t.expectEqual(0, Soft.frames);
    try t.expect(std.mem.allEqual(u8, screen, 0));
    for (0..im.pixels.len / 4) |i| {
        const a = h.head.image(h.win).?.pixels[i * 4 ..][0..3];
        const b = shown[i * 4 ..][0..3];
        if (a[0] != b[2] or a[1] != b[1] or a[2] != b[0]) return error.WrongCopy;
    }
}
