//! The shared math of the renderers, and the image type. The CPU renderer
//! and the shader of the Vulkan renderer use the same formulas. A pixel
//! has its center at x + 0.5, y + 0.5. The rounded-rectangle distance is
//! negative inside. Coverage is clamp(0.5 - d, 0, 1), which gives one
//! pixel of anti-aliasing. The inner shape of a box is the rectangle
//! minus the four border widths. Each inner radius is the outer radius
//! minus the larger of its two adjacent border widths, and at least 0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene = @import("../scene.zig");
const Quad = scene.Quad;
const Atlas = @import("../text/atlas.zig").Atlas;

/// RGBA, 8 bits, sRGB, rows from the top.
pub const Image = @import("raster").Image;

/// The interface of a renderer. The CPU renderer and the Vulkan renderer
/// both fill it, so a backend does not know which one it has.
pub const Renderer = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        deinit: *const fn (ptr: *anyopaque) void,
        /// Draws a scene to the current target.
        draw: *const fn (ptr: *anyopaque, scene: *const scene.Scene, atlas: *const Atlas) anyerror!void,
    };

    pub fn deinit(r: Renderer) void {
        r.vtable.deinit(r.ptr);
    }

    pub fn draw(r: Renderer, s: *const scene.Scene, atlas: *const Atlas) !void {
        return r.vtable.draw(r.ptr, s, atlas);
    }
};

// The coverage math is in the module raster (render/raster/raster.zig),
// which the CPU renderer shares.
const raster = @import("raster");
pub const roundedDistance = raster.roundedDistance;
pub const Coverage = raster.Coverage;
pub const boxCoverage = raster.boxCoverage;
pub const shadowCoverage = raster.shadowCoverage;
pub const gradientT = raster.gradientT;

pub const RowRange = struct { first: u32, last: u32 };

/// A rectangle of device pixels: x0, y0, x1, y1, with x1 and y1 outside.
pub const Rect = raster.Rect;

/// The smallest rectangle that holds A and B. An empty rectangle adds nothing.
pub fn unionRect(a: ?Rect, b: Rect) ?Rect {
    if (b[2] <= b[0] or b[3] <= b[1]) return a;
    const r = a orelse return b;
    return .{ @min(r[0], b[0]), @min(r[1], b[1]), @max(r[2], b[2]), @max(r[3], b[3]) };
}

/// The damage of a frame: at most `capacity` rectangles. A rectangle that
/// touches one of the list joins it, and a rectangle with no place joins
/// the one that grows the least. Two small changes far apart stay two small rectangles.
pub const Damage = struct {
    pub const capacity = 64;
    /// The rectangles that a frame keeps, at most `capacity`. A GPU draws
    /// once for each, so it wants few; a CPU renderer with cores to spare,
    /// such as the Pi with no OS, sets more, so that small changes far
    /// apart do not join into a large rectangle.
    pub var limit: usize = 24;
    rects: [capacity]Rect = undefined,
    n: usize = 0,

    fn area(r: Rect) i64 {
        return @as(i64, r[2] - r[0]) * @as(i64, r[3] - r[1]);
    }

    fn touches(a: Rect, b: Rect) bool {
        return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3];
    }

    pub fn add(d: *Damage, r: Rect) void {
        if (r[2] <= r[0] or r[3] <= r[1]) return;
        for (d.rects[0..d.n]) |*e| if (touches(e.*, r)) {
            e.* = unionRect(e.*, r).?;
            return;
        };
        if (d.n < @min(limit, d.rects.len)) {
            d.rects[d.n] = r;
            d.n += 1;
            return;
        }
        var best: usize = 0;
        var grow: i64 = std.math.maxInt(i64);
        for (d.rects[0..d.n], 0..) |e, i| {
            const g = area(unionRect(e, r).?) - area(e);
            if (g < grow) {
                grow = g;
                best = i;
            }
        }
        d.rects[best] = unionRect(d.rects[best], r).?;
    }

    /// Joins each two rectangles whose union has no more pixels than the
    /// two have. `add` grows a rectangle and does not look at the others,
    /// so after a change of most of a window the rectangles lie over each
    /// other, and a renderer that draws each one draws a pixel many times.
    pub fn join(d: *Damage) void {
        var i: usize = 0;
        next: while (i < d.n) {
            for (d.rects[i + 1 .. d.n], i + 1..) |r, j| {
                const u = unionRect(d.rects[i], r).?;
                if (area(u) > area(d.rects[i]) + area(r)) continue;
                d.rects[i] = u;
                d.n -= 1;
                d.rects[j] = d.rects[d.n];
                // The larger rectangle can take one before it.
                i = 0;
                continue :next;
            }
            i += 1;
        }
    }

    pub fn items(d: *const Damage) []const Rect {
        return d.rects[0..d.n];
    }

    /// The most rectangles of `parts`.
    pub const max_parts = capacity * 8;

    /// The pixels of the rectangles as rectangles with no common pixel, so
    /// that threads can draw them at the same time and no pixel is drawn
    /// twice. Gives null when OUT is too small.
    pub fn parts(d: *const Damage, out: *[max_parts]Rect) ?[]const Rect {
        var n: usize = 0;
        for (d.items()) |r| {
            // R less each part that is in the list: a cut gives up to four
            // pieces, which go through the rest of the list.
            var todo: [max_parts]Rect = undefined;
            var from: [max_parts]usize = undefined;
            todo[0] = r;
            from[0] = 0;
            var k: usize = 1;
            const have = n;
            next: while (k > 0) {
                k -= 1;
                const p = todo[k];
                for (out[from[k]..have], from[k]..) |e, i| {
                    const c: Rect = .{ @max(p[0], e[0]), @max(p[1], e[1]), @min(p[2], e[2]), @min(p[3], e[3]) };
                    if (c[2] <= c[0] or c[3] <= c[1]) continue;
                    const cuts = [4]Rect{ .{ p[0], p[1], p[2], c[1] }, .{ p[0], c[3], p[2], p[3] }, .{ p[0], c[1], c[0], c[3] }, .{ c[2], c[1], p[2], c[3] } };
                    for (cuts) |q| if (q[2] > q[0] and q[3] > q[1]) {
                        if (k == todo.len) return null;
                        todo[k] = q;
                        from[k] = i + 1;
                        k += 1;
                    };
                    continue :next;
                }
                if (n == out.len) return null;
                out[n] = p;
                n += 1;
            }
        }
        return out[0..n];
    }

    /// The count of pixels of the rectangles (an overlap counts twice).
    pub fn pixels(d: *const Damage) u64 {
        var t: u64 = 0;
        for (d.items()) |r| t += @intCast(area(r));
        return t;
    }
};

/// The compare of two quads. A Debug build calls the copy in the library
/// of the pixel loops: the Debug code needed 10 to 13 ms for the 2323
/// quads of the gallery.
fn sameQuad(a: *const scene.Quad, b: *const scene.Quad) bool {
    if (raster_lib) return ztk_raster_same_quad(a, b);
    return raster.sameQuad(a, b);
}

const raster_lib = @hasDecl(@import("build_options"), "raster_lib") and @import("build_options").raster_lib;
extern fn ztk_raster_same_quad(a: *const scene.Quad, b: *const scene.Quad) bool;

/// Adds to OUT the pixels that differ between the draws of two lists of
/// quads with the same size and clear color. Equal lists add nothing. The
/// quads of the equal head and the equal tail of the lists are left
/// out. In the middle, a walk with one place in each list pairs equal
/// quads. At a quad that differs, the walk looks for the nearest place
/// where the lists are equal again, with at most `resync_reach` quads
/// left out of the two lists together. It adds the bounds of the quads
/// that it leaves out. When it finds no such place, it adds the bounds
/// of the two quads and goes one step in each list. A typed character
/// adds one glyph quad, so the walk finds the rest of the text equal
/// again, also when a quad after it, such as a status line, changes.
/// The paired quads are equal and in the same order in both lists. So
/// a pixel outside the bounds has the same quads in the same order, and
/// it has the same color. The search stops after a fixed count of
/// compares for each quad of the middle, so a scene that changes in
/// each quad costs a small multiple of a compare at each place.
pub fn sceneDamage(prev: []const scene.Quad, cur: []const scene.Quad, width: u32, height: u32, out: *Damage) void {
    const Plain = struct {
        w: u32,
        h: u32,
        fn bounds(c: @This(), q: *const scene.Quad) Rect {
            return raster.quadBounds(q, c.w, c.h);
        }
    };
    sceneDamageOf(prev, cur, out, Plain{ .w = width, .h = height });
}

/// `sceneDamage` with the bounds of a quad from CTX: `ctx.bounds(q)` is
/// the box of the pixels that the quad Q can change. A quad that a map
/// moves draws at another place than its rectangle says, so its bounds
/// are those after the map.
pub fn sceneDamageOf(prev: []const scene.Quad, cur: []const scene.Quad, out: *Damage, ctx: anytype) void {
    const n = @min(prev.len, cur.len);
    var head: usize = 0;
    while (head < n and sameQuad(&prev[head], &cur[head])) head += 1;
    var tail: usize = 0;
    while (tail < n - head and sameQuad(&prev[prev.len - 1 - tail], &cur[cur.len - 1 - tail])) tail += 1;
    const pm = prev[head .. prev.len - tail];
    const cm = cur[head .. cur.len - tail];
    var budget: usize = resync_cost * (pm.len + cm.len);
    var i: usize = 0;
    var j: usize = 0;
    while (i < pm.len and j < cm.len) {
        if (sameQuad(&pm[i], &cm[j])) {
            i += 1;
            j += 1;
            continue;
        }
        const skip = resync(pm[i..], cm[j..], &budget);
        const di = if (skip) |k| k[0] else 1;
        const dj = if (skip) |k| k[1] else 1;
        for (pm[i .. i + di]) |*a| out.add(ctx.bounds(a));
        for (cm[j .. j + dj]) |*b| out.add(ctx.bounds(b));
        i += di;
        j += dj;
    }
    for (pm[i..]) |*a| out.add(ctx.bounds(a));
    for (cm[j..]) |*b| out.add(ctx.bounds(b));
}

/// The most quads that the walk of `sceneDamage` leaves out of the two
/// lists together to find them equal again.
const resync_reach = 12;
/// The compares of the search of `sceneDamage` for each quad of the
/// middle parts.
const resync_cost = 16;

/// The counts of quads to leave out of A and of B, with the least sum,
/// so that the next quads are equal. A[0] and B[0] differ. Null when no
/// such counts exist up to `resync_reach`, or when BUDGET has no compare
/// left.
fn resync(a: []const scene.Quad, b: []const scene.Quad, budget: *usize) ?[2]usize {
    var sum: usize = 1;
    while (sum <= resync_reach) : (sum += 1) {
        var di: usize = 0;
        while (di <= sum) : (di += 1) {
            const dj = sum - di;
            if (di >= a.len or dj >= b.len) continue;
            if (budget.* == 0) return null;
            budget.* -= 1;
            if (sameQuad(&a[di], &b[dj])) return .{ di, dj };
        }
    }
    return null;
}

/// Adds to OUT the bounds of the quads of CUR that read texels of a patch
/// of the atlas: a glyph quad for a glyph patch, an image quad for an
/// image patch. The texels of a patch can change under a quad that did
/// not change.
pub fn patchDamage(cur: []const scene.Quad, patches: []const scene.AtlasPatch, width: u32, height: u32, out: *Damage) void {
    if (patches.len == 0) return;
    for (cur) |*q| {
        const kind: raster.Kind = @fromBackingInt(@intCast(q.kind));
        if (kind == .ext) {
            // An external image: the quad shows its whole image, so a
            // patch damages its own part of the quad, one pixel more on
            // each side for the filter.
            for (patches) |p| if (p.ext == q.mesh[0]) out.add(extPart(q, p, width, height));
            continue;
        }
        if (kind != .glyph and kind != .image and kind != .ramp) continue;
        // One texel more on each side, for the filter of an image.
        const tu0 = q.uv[0] - 1;
        const tv0 = q.uv[1] - 1;
        const tu1 = q.uv[0] + @max(q.uv[2], q.rect[2]) + 1;
        const tv1 = q.uv[1] + @max(q.uv[3], q.rect[3]) + 1;
        for (patches) |p| {
            if (p.ext != 0 or p.rgba != (kind != .glyph)) continue;
            const px0: f32 = @floatFromInt(p.x);
            const py0: f32 = @floatFromInt(p.y);
            const px1: f32 = @floatFromInt(p.x + p.w);
            const py1: f32 = @floatFromInt(p.y + p.h);
            if (tu0 < px1 and px0 < tu1 and tv0 < py1 and py0 < tv1) {
                out.add(raster.quadBounds(q, width, height));
                break;
            }
        }
    }
}

/// The pixels of the quad Q of an external image that show the patch P.
fn extPart(q: *const scene.Quad, p: scene.AtlasPatch, width: u32, height: u32) Rect {
    const all = raster.quadBounds(q, width, height);
    if (p.ext_w == 0 or p.ext_h == 0) return all;
    const sx = q.rect[2] / @as(f32, @floatFromInt(p.ext_w));
    const sy = q.rect[3] / @as(f32, @floatFromInt(p.ext_h));
    const x0 = @floor(q.rect[0] + @as(f32, @floatFromInt(p.x)) * sx) - 1;
    const y0 = @floor(q.rect[1] + @as(f32, @floatFromInt(p.y)) * sy) - 1;
    const x1 = @ceil(q.rect[0] + @as(f32, @floatFromInt(p.x + p.w)) * sx) + 1;
    const y1 = @ceil(q.rect[1] + @as(f32, @floatFromInt(p.y + p.h)) * sy) + 1;
    const r: Rect = .{
        @max(all[0], @as(i32, @intFromFloat(std.math.clamp(x0, -1e9, 1e9)))),
        @max(all[1], @as(i32, @intFromFloat(std.math.clamp(y0, -1e9, 1e9)))),
        @min(all[2], @as(i32, @intFromFloat(std.math.clamp(x1, -1e9, 1e9)))),
        @min(all[3], @as(i32, @intFromFloat(std.math.clamp(y1, -1e9, 1e9)))),
    };
    return if (r[2] > r[0] and r[3] > r[1]) r else .{ 0, 0, 0, 0 };
}

test "renderer: a patch of an external image damages its part of the quad" {
    var q: Quad = .{ .rect = .{ 10, 20, 400, 300 }, .clip = .{ 0, 0, 1000, 1000 }, .radii = @splat(0), .border = @splat(0), .fill = @splat(1), .fill2 = @splat(1), .border_color = @splat(0), .uv = @splat(0), .params = .{ 0, 0, 0, 1 }, .kind = @backingInt(raster.Kind.ext), .mesh = @splat(0) };
    q.mesh[0] = 7;
    // An image of 800 by 600 on a quad of 400 by 300: half the size.
    const p: scene.AtlasPatch = .{ .x = 100, .y = 60, .w = 80, .h = 80, .bytes = &.{}, .ext = 7, .ext_w = 800, .ext_h = 600 };
    var d: Damage = .{};
    patchDamage(&.{q}, &.{p}, 1000, 1000, &d);
    try std.testing.expectEqualSlices(Rect, &.{.{ 59, 49, 101, 91 }}, d.items());
    // A patch of another image damages nothing.
    var e: Damage = .{};
    var o = p;
    o.ext = 8;
    patchDamage(&.{q}, &.{o}, 1000, 1000, &e);
    try std.testing.expectEqual(@as(usize, 0), e.n);
}

test "renderer: the damage of a changed quad is its bounds" {
    var a: [3]Quad = undefined;
    for (&a, 0..) |*q, i| q.* = .{ .rect = .{ @floatFromInt(i * 20), 0, 10, 10 }, .clip = .{ 0, 0, 100, 100 }, .radii = @splat(0), .border = @splat(0), .fill = .{ 1, 0, 0, 1 }, .fill2 = .{ 1, 0, 0, 1 }, .border_color = @splat(0), .uv = @splat(0), .params = .{ 0, 0, 0, 1 }, .kind = 0 };
    var b = a;
    var d: Damage = .{};
    sceneDamage(&a, &b, 100, 100, &d);
    try std.testing.expectEqual(@as(usize, 0), d.n);
    b[1].fill = .{ 0, 1, 0, 1 };
    sceneDamage(&a, &b, 100, 100, &d);
    try std.testing.expectEqualSlices(Rect, &.{.{ 19, 0, 31, 11 }}, d.items());
    // A quad more at the end.
    d = .{};
    sceneDamage(a[0..2], &a, 100, 100, &d);
    try std.testing.expectEqualSlices(Rect, &.{.{ 39, 0, 51, 11 }}, d.items());
    // Two changed quads far apart give two rectangles.
    b = a;
    b[0].fill = .{ 0, 1, 0, 1 };
    b[2].fill = .{ 0, 1, 0, 1 };
    d = .{};
    sceneDamage(&a, &b, 100, 100, &d);
    try std.testing.expectEqualSlices(Rect, &.{ .{ 0, 0, 11, 11 }, .{ 39, 0, 51, 11 } }, d.items());
    // A fifth rectangle joins the one that grows the least.
    d = .{};
    for (0..4) |i| d.add(.{ @intCast(i * 20), 0, @intCast(i * 20 + 5), 5 });
    d.add(.{ 62, 0, 64, 5 });
    try std.testing.expectEqual(@as(usize, 4), d.n);
    try std.testing.expectEqual(Rect{ 60, 0, 65, 5 }, d.rects[3]);
}

test "renderer: an inserted quad and a changed last quad damage only them" {
    // A line of glyphs, a glyph typed in it, and a status quad at the end
    // that changes, as when a key is typed in a text with a status line.
    var a: [8]Quad = undefined;
    for (&a, 0..) |*q, i| q.* = .{ .rect = .{ @floatFromInt(i * 10), @floatFromInt(i * 10), 5, 5 }, .clip = .{ 0, 0, 100, 100 }, .radii = @splat(0), .border = @splat(0), .fill = .{ 1, 0, 0, 1 }, .fill2 = .{ 1, 0, 0, 1 }, .border_color = @splat(0), .uv = @splat(0), .params = .{ 0, 0, 0, 1 }, .kind = 0 };
    var b: [9]Quad = undefined;
    @memcpy(b[0..2], a[0..2]);
    b[2] = a[0];
    b[2].rect = .{ 15, 15, 5, 5 };
    @memcpy(b[3..9], a[2..8]);
    b[8].fill = .{ 0, 1, 0, 1 };
    var d: Damage = .{};
    sceneDamage(&a, &b, 100, 100, &d);
    try std.testing.expectEqualSlices(Rect, &.{ .{ 14, 14, 21, 21 }, .{ 69, 69, 76, 76 } }, d.items());
    // A quad that goes away in the middle.
    d = .{};
    sceneDamage(&b, &a, 100, 100, &d);
    try std.testing.expectEqualSlices(Rect, &.{ .{ 14, 14, 21, 21 }, .{ 69, 69, 76, 76 } }, d.items());
}

test "renderer: a draw of the damage equals a full draw" {
    var q: [2]Quad = undefined;
    q[0] = .{ .rect = .{ 3.5, 4, 40, 30 }, .clip = .{ 0, 0, 64, 48 }, .radii = @splat(6), .border = @splat(1.5), .fill = .{ 0.2, 0.4, 0.9, 1 }, .fill2 = .{ 0.9, 0.4, 0.2, 1 }, .border_color = .{ 0, 0, 0, 0.7 }, .uv = @splat(0), .params = .{ 1, 0.5, 0, 1 }, .kind = 0 };
    q[1] = .{ .rect = .{ 20, 10, 30, 30 }, .clip = .{ 0, 0, 64, 48 }, .radii = @splat(15), .border = @splat(0), .fill = .{ 0, 0, 0, 0.5 }, .fill2 = .{ 0, 0, 0, 0.5 }, .border_color = @splat(0), .uv = @splat(0), .params = .{ 0, 0, 4, 1 }, .kind = 1 };
    const gpa = std.testing.allocator;
    const full = try gpa.alloc(u8, 64 * 48 * 4);
    defer gpa.free(full);
    const part = try gpa.alloc(u8, 64 * 48 * 4);
    defer gpa.free(part);
    const clear: [4]f32 = .{ 1, 1, 1, 1 };
    raster.render(&q, clear, .{}, .{ .width = 64, .height = 48, .pixels = full });
    @memset(part, 7);
    // Bands of rows and columns, as the damage and the threads draw them.
    const cuts = [_]Rect{ .{ 0, 0, 64, 13 }, .{ 0, 13, 31, 48 }, .{ 31, 13, 64, 30 }, .{ 31, 30, 64, 48 } };
    for (cuts) |r| raster.renderRegion(&q, clear, .{}, .{ .width = 64, .height = 48, .pixels = part }, r);
    try std.testing.expectEqualSlices(u8, full, part);
}

/// The rows that differ between two images of equal size, as ranges in
/// order. `out` gets at most `out.len` ranges. When more ranges exist,
/// the last range covers the rest.
pub fn changedRows(prev: Image, cur: Image, out: []RowRange) []RowRange {
    std.debug.assert(prev.width == cur.width and prev.height == cur.height);
    if (out.len == 0) return out[0..0];
    const stride: usize = @as(usize, cur.width) * 4;
    var n: usize = 0;
    var first: ?u32 = null;
    var last: u32 = 0;
    var y: u32 = 0;
    while (y < cur.height) : (y += 1) {
        const a = prev.pixels[y * stride ..][0..stride];
        const b = cur.pixels[y * stride ..][0..stride];
        if (!std.mem.eql(u8, a, b)) {
            if (first == null) first = y;
            last = y;
        } else if (first) |f| {
            // The last slot stays open and grows to the last changed row.
            if (n + 1 < out.len) {
                out[n] = .{ .first = f, .last = y };
                n += 1;
                first = null;
            }
        }
    }
    if (first) |f| {
        out[n] = .{ .first = f, .last = last + 1 };
        n += 1;
    }
    return out[0..n];
}

/// The hash of a frame: the scene, and each page and external image of the
/// atlas by its generation. A backend that draws no frame twice compares it,
/// so each thing that a frame shows must be in it.
pub fn frameHash(s: *const scene.Scene, atlas: *const Atlas) u64 {
    var h = std.hash.Wyhash.init(0);
    h.update(std.mem.sliceAsBytes(s.quads.items));
    h.update(std.mem.sliceAsBytes(s.nodes.items));
    h.update(std.mem.asBytes(&s.clear));
    h.update(std.mem.asBytes(&[5]u32{ s.width, s.height, atlas.generation, atlas.images.generation, atlas.ext.generation }));
    return h.final();
}

/// What a render target of a GPU holds, for its damage: the flat quads
/// (no nodes) and the clear color of its last draw, its size, and the key
/// of the atlas it read. A GPU backend keeps one for each image it draws
/// into, so an image that is several frames old (a swapchain, or buffers
/// that the compositor or the display hold) is compared with what it
/// holds: the age of the buffer comes with it. A new glyph in the atlas
/// changes no pixel of an old quad, so the key is the epoch of the atlas
/// and the generation of its image page, which an update of a photo in
/// place changes.
pub const History = struct {
    quads: std.ArrayListUnmanaged(scene.Quad) = .empty,
    /// The quads and the nodes as the scene had them, before `flattened`:
    /// a frame where only a node moved has the same quads.
    raw: std.ArrayListUnmanaged(scene.Quad) = .empty,
    nodes: std.ArrayListUnmanaged(scene.Node) = .empty,
    clear: [4]f32 = .{ 0, 0, 0, 0 },
    width: u32 = 0,
    height: u32 = 0,
    key: u64 = 0,
    valid: bool = false,

    pub fn deinit(h: *History, gpa: std.mem.Allocator) void {
        h.quads.deinit(gpa);
        h.raw.deinit(gpa);
        h.nodes.deinit(gpa);
        h.* = .{};
    }

    /// Records the quads and the nodes of S as it was sent, for `scrollOf`.
    pub fn keepRaw(h: *History, gpa: std.mem.Allocator, s: *const scene.Scene) !void {
        try h.raw.resize(gpa, s.quads.items.len);
        @memcpy(h.raw.items, s.quads.items);
        try h.nodes.resize(gpa, s.nodes.items.len);
        @memcpy(h.nodes.items, s.nodes.items);
    }

    /// A frame that the target can make by a move of its pixels: one node
    /// moved by whole pixels, and nothing else changed.
    pub const Scroll = struct {
        node: u32,
        dx: i32,
        dy: i32,
        /// The pixels that move with the node: the clip of the node on the
        /// target, x0, y0, x1, y1.
        area: Rect,
        /// What to draw after the move: the part of AREA that comes into
        /// view, and the old and the new place of each quad above the
        /// node in AREA, which did not move.
        damage: Damage,
    };

    /// The move of the pixels that turns what the target holds into S, or
    /// null. The quads of S must equal those that the target drew, and
    /// only one node may move, by whole pixels, with its clip on whole
    /// pixels. In its clip, each quad of another node under it must be one
    /// color over the whole clip, so that it looks the same moved, and the
    /// quads over it draw again. Any other case is null, and the caller
    /// draws the damage.
    pub fn scrollOf(h: *const History, s: *const scene.Scene, key: u64) ?Scroll {
        if (!h.valid or h.width != s.width or h.height != s.height or h.key != key or
            !std.mem.eql(f32, &h.clear, &s.clear)) return null;
        if (h.raw.items.len != s.quads.items.len or h.nodes.items.len != s.nodes.items.len) return null;
        if (!std.mem.eql(u8, std.mem.sliceAsBytes(h.raw.items), std.mem.sliceAsBytes(s.quads.items))) return null;
        var moved: ?u32 = null;
        for (h.nodes.items, s.nodes.items, 0..) |a, b, i| {
            if (std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&b))) continue;
            if (moved != null or !std.mem.eql(f32, &a.clip, &b.clip)) return null;
            moved = @intCast(i);
        }
        const k = moved orelse return null;
        const a = h.nodes.items[k];
        const b = s.nodes.items[k];
        // A change of the scale of the node moves no old pixel to a new place.
        if (a.s != b.s) return null;
        const fdx = b.tx - a.tx;
        const fdy = b.ty - a.ty;
        if (fdx != @round(fdx) or fdy != @round(fdy) or @abs(fdx) > 1e6 or @abs(fdy) > 1e6) return null;
        const dx: i32 = @intFromFloat(fdx);
        const dy: i32 = @intFromFloat(fdy);
        // The clip of the node on the target, on whole pixels.
        const c = b.clip;
        const cl: [4]f32 = .{ @max(c[0], 0), @max(c[1], 0), @min(c[0] + c[2], @as(f32, @floatFromInt(s.width))), @min(c[1] + c[3], @as(f32, @floatFromInt(s.height))) };
        for (cl) |e| if (e != @round(e)) return null;
        const area: Rect = .{ @intFromFloat(cl[0]), @intFromFloat(cl[1]), @intFromFloat(cl[2]), @intFromFloat(cl[3]) };
        if (area[2] <= area[0] or area[3] <= area[1]) return null;
        // The pixels that still show after the move, and those that come into view.
        const kept: Rect = .{ @max(area[0], area[0] + dx), @max(area[1], area[1] + dy), @min(area[2], area[2] + dx), @min(area[3], area[3] + dy) };
        var out: Scroll = .{ .node = k, .dx = dx, .dy = dy, .area = area, .damage = .{} };
        if (kept[2] <= kept[0] or kept[3] <= kept[1]) return null;
        out.damage.add(.{ area[0], area[1], area[2], kept[1] });
        out.damage.add(.{ area[0], kept[3], area[2], area[3] });
        out.damage.add(.{ area[0], kept[1], kept[0], kept[3] });
        out.damage.add(.{ kept[2], kept[1], area[2], kept[3] });
        // The quads of the node are one run; those before it are under it.
        var first: ?usize = null;
        var last: usize = 0;
        for (s.quads.items, 0..) |q, i| if (q.node == k) {
            if (first == null) first = i;
            last = i;
        };
        const f = first orelse return null;
        for (s.quads.items, 0..) |*q, i| {
            if (q.node == k) {
                if (i < f or i > last) return null;
                continue;
            }
            const o = s.resolve(q.*);
            const bd = raster.quadBounds(&o, s.width, s.height);
            const in: Rect = .{ @max(bd[0], area[0]), @max(bd[1], area[1]), @min(bd[2], area[2]), @min(bd[3], area[3]) };
            if (in[2] <= in[0] or in[3] <= in[1]) continue;
            if (i < f) {
                if (!uniformOver(&o, area)) return null;
            } else if (i > last) {
                out.damage.add(in);
                // Where its pixels go with the move, in AREA.
                out.damage.add(.{ @max(in[0] + dx, area[0]), @max(in[1] + dy, area[1]), @min(in[2] + dx, area[2]), @min(in[3] + dy, area[3]) });
            } else return null;
        }
        return out;
    }

    /// True when the box Q gives each pixel of AREA the same color: one
    /// color, no border, no window, and its square rectangle and clip hold AREA.
    fn uniformOver(q: *const scene.Quad, area: Rect) bool {
        if (q.kind != @backingInt(raster.Kind.box) or q.uv[3] > 0) return false;
        if (!std.mem.eql(f32, &q.fill, &q.fill2)) return false;
        for (q.border) |w| if (w != 0) return false;
        for (q.radii) |r| if (r != 0) return false;
        const x0: f32 = @floatFromInt(area[0]);
        const y0: f32 = @floatFromInt(area[1]);
        const x1: f32 = @floatFromInt(area[2]);
        const y1: f32 = @floatFromInt(area[3]);
        // A pixel center half a pixel inside the edge has full coverage.
        if (q.rect[0] > x0 or q.rect[1] > y0 or q.rect[0] + q.rect[2] < x1 or q.rect[1] + q.rect[3] < y1) return false;
        return q.clip[0] <= x0 and q.clip[1] <= y0 and q.clip[0] + q.clip[2] >= x1 and q.clip[1] + q.clip[3] >= y1;
    }

    /// The key of an atlas for `damage`: its epoch and the generation of its image page.
    pub fn atlasKey(epoch: u32, image_generation: u32) u64 {
        return (@as(u64, epoch) << 32) | image_generation;
    }

    /// Fills OUT with the pixels that differ between what the target holds
    /// and FLAT, a scene with no nodes. True when the target must draw all:
    /// it holds nothing, or the size, the clear color, or the atlas changed.
    pub fn damage(h: *const History, flat: *const scene.Scene, key: u64, out: *Damage) bool {
        out.* = .{};
        if (!h.valid or h.width != flat.width or h.height != flat.height or h.key != key or
            !std.mem.eql(f32, &h.clear, &flat.clear)) return true;
        sceneDamage(h.quads.items, flat.quads.items, flat.width, flat.height, out);
        return false;
    }

    /// Records that the target now holds FLAT.
    pub fn remember(h: *History, gpa: std.mem.Allocator, flat: *const scene.Scene, key: u64) !void {
        h.valid = false;
        try h.quads.resize(gpa, flat.quads.items.len);
        @memcpy(h.quads.items, flat.quads.items);
        h.clear = flat.clear;
        h.width = flat.width;
        h.height = flat.height;
        h.key = key;
        h.valid = true;
    }

    /// Records that the target holds the quads of SCRATCH, the list that
    /// `Scene.flattened` filled, by a swap of the lists: no copy. SCRATCH
    /// gets the old list, for the next flatten.
    pub fn take(h: *History, scratch: *std.ArrayListUnmanaged(scene.Quad), flat: *const scene.Scene, key: u64) void {
        std.mem.swap(std.ArrayListUnmanaged(scene.Quad), &h.quads, scratch);
        h.clear = flat.clear;
        h.width = flat.width;
        h.height = flat.height;
        h.key = key;
        h.valid = true;
    }

    /// True when the boxes of D cover half the area of a W by H target or
    /// more: a full draw then costs less than a draw of each box.
    pub fn mostly(d: *const Damage, w: u32, h: u32) bool {
        var sum: i64 = 0;
        for (d.items()) |r| sum += Damage.area(r);
        return 2 * sum >= @as(i64, w) * h;
    }

    /// Forgets what the target holds, after a failed draw: the next draws all.
    pub fn forget(h: *History) void {
        h.valid = false;
    }
};

test "damage: the parts cover each pixel of the rectangles one time" {
    var prng = std.Random.DefaultPrng.init(0xda);
    const rnd = prng.random();
    for (0..400) |_| {
        var d: Damage = .{};
        // Straight into the list: `add` would join most of them.
        d.n = rnd.intRangeAtMost(usize, 0, 12);
        var want: [48][64]u8 = @splat(@splat(0));
        for (d.rects[0..d.n]) |*r| {
            const x = rnd.intRangeLessThan(i32, 0, 60);
            const y = rnd.intRangeLessThan(i32, 0, 44);
            r.* = .{ x, y, rnd.intRangeAtMost(i32, x + 1, 64), rnd.intRangeAtMost(i32, y + 1, 48) };
            for (@intCast(r[1])..@intCast(r[3])) |py| @memset(want[py][@intCast(r[0])..@intCast(r[2])], 1);
        }
        var buf: [Damage.max_parts]Rect = undefined;
        const got = d.parts(&buf) orelse continue;
        var sum: [48][64]u8 = @splat(@splat(0));
        for (got) |r| for (@intCast(r[1])..@intCast(r[3])) |py| {
            for (sum[py][@intCast(r[0])..@intCast(r[2])]) |*v| v.* += 1;
        };
        try std.testing.expectEqualDeep(want, sum);
    }
}

test "damage: rectangles that lie over each other join, and small ones far apart do not" {
    // Many small boxes all over the image: `add` gives rectangles that
    // cover it several times.
    var prng = std.Random.DefaultPrng.init(7);
    const rnd = prng.random();
    var d: Damage = .{};
    for (0..20_000) |_| {
        const x = rnd.intRangeLessThan(i32, 0, 793);
        const y = rnd.intRangeLessThan(i32, 0, 591);
        d.add(.{ x, y, x + 7, y + 9 });
    }
    var sum: i64 = 0;
    for (d.items()) |r| sum += Damage.area(r);
    try std.testing.expect(sum > 2 * 800 * 600);
    var old = d;
    d.join();
    try std.testing.expectEqual(@as(usize, 1), d.n);
    // The join loses no pixel.
    for (old.items()) |r| {
        const j = d.rects[0];
        try std.testing.expect(j[0] <= r[0] and j[1] <= r[1] and j[2] >= r[2] and j[3] >= r[3]);
    }
    var far: Damage = .{};
    far.add(.{ 0, 0, 10, 10 });
    far.add(.{ 500, 0, 510, 10 });
    far.add(.{ 0, 400, 10, 410 });
    old = far;
    far.join();
    try std.testing.expectEqualSlices(Rect, old.items(), far.items());
}
