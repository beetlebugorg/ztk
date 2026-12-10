//! External images: an image with a texture of its own, not a place in
//! the image page of the atlas, such as the frame of a web view. The
//! image page holds 1024 by 1024 texels in all, so a frame of a page at
//! the scale of a Retina screen (1920 by 1200, and more) cannot go there.
//!
//! The patches of an external image go with the other patches of the
//! atlas (`Atlas.takePatchesFor`), so the hand-over of frames to the render
//! thread, a frame that the next one replaces, and a surface that missed
//! a take all work as for the pages:
//!
//!   - On the UI side the owner of an image gives its pixels with `set`
//!     (the pixels stay its own; `set` keeps the slice until the next
//!     `set` or `drop`) and the rectangles that changed with `mark`. A take
//!     copies each changed rectangle into a patch with `ext` = the id and
//!     the size of the image. A new size gives a patch of the whole image.
//!     A surface that missed a take gets a whole patch of each image.
//!   - `drop` removes the image: a patch with the id and a size of 0.
//!   - On the render side (`apply`) each image has its own copy of the
//!     pixels, and the union of the rectangles that changed since the
//!     renderer last took it (`takeDirty`), so a GPU renderer uploads only
//!     that part. A patch with a size of 0 frees the copy.
//!
//! The quads of an image have the kind `ext` and the id in `mesh[0]`
//! (`raster.Kind`, `Builder.external`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const AtlasPatch = @import("../scene.zig").AtlasPatch;

/// The largest id and side of an image: a patch has 16 bits for each.
pub const max_id = std.math.maxInt(u16);
pub const max_side = std.math.maxInt(u16);

/// An image on the UI side: its size and the pixels of its owner.
const Source = struct { id: u32, w: u32, h: u32, pixels: []const u8 };

/// An image on the render side: its own copy of the pixels, RGBA with
/// straight alpha, and the part that changed since `takeDirty`.
pub const Image = struct {
    id: u32,
    w: u32,
    h: u32,
    pixels: []u8,
    /// x0, y0, x1, y1; empty when x1 is 0.
    dirty: [4]u32 = .{ 0, 0, 0, 0 },
};

pub const Externals = struct {
    // The UI side.
    live: std.ArrayListUnmanaged(Source) = .empty,
    /// The id and the changed rectangle (x, y, w, h) of each image.
    pending: std.ArrayListUnmanaged(struct { id: u32, r: [4]u32 }) = .empty,
    dropped: std.ArrayListUnmanaged(u32) = .empty,
    // The render side.
    images: std.ArrayListUnmanaged(Image) = .empty,
    /// Counts up at each change of an image of the render side.
    generation: u32 = 0,

    pub fn deinit(e: *Externals, gpa: std.mem.Allocator) void {
        e.live.deinit(gpa);
        e.pending.deinit(gpa);
        e.dropped.deinit(gpa);
        for (e.images.items) |im| gpa.free(im.pixels);
        e.images.deinit(gpa);
    }

    fn liveIndex(e: *const Externals, id: u32) ?usize {
        for (e.live.items, 0..) |s, i| if (s.id == id) return i;
        return null;
    }

    /// Gives the pixels of image `id` (w * h * 4 bytes of RGBA). A new
    /// image, or a new size, changes the whole image.
    pub fn set(e: *Externals, gpa: std.mem.Allocator, id: u32, w: u32, h: u32, pixels: []const u8) !void {
        std.debug.assert(id != 0 and id <= max_id and w <= max_side and h <= max_side and pixels.len >= @as(usize, w) * h * 4);
        if (e.liveIndex(id)) |i| {
            const s = &e.live.items[i];
            const resized = s.w != w or s.h != h;
            s.* = .{ .id = id, .w = w, .h = h, .pixels = pixels };
            if (resized) try e.mark(gpa, id, .{ 0, 0, w, h });
            return;
        }
        try e.live.append(gpa, .{ .id = id, .w = w, .h = h, .pixels = pixels });
        try e.mark(gpa, id, .{ 0, 0, w, h });
    }

    /// Adds a changed rectangle (x, y, w, h) of image `id`, cut to its size.
    pub fn mark(e: *Externals, gpa: std.mem.Allocator, id: u32, r: [4]u32) !void {
        const s = e.live.items[e.liveIndex(id) orelse return];
        const x0 = @min(r[0], s.w);
        const y0 = @min(r[1], s.h);
        const x1 = @min(r[0] +| r[2], s.w);
        const y1 = @min(r[1] +| r[3], s.h);
        if (x1 <= x0 or y1 <= y0) return;
        for (e.pending.items) |*p| if (p.id == id) {
            // One rectangle for each image: the union.
            const px1 = p.r[0] + p.r[2];
            const py1 = p.r[1] + p.r[3];
            const nx0 = @min(p.r[0], x0);
            const ny0 = @min(p.r[1], y0);
            p.r = .{ nx0, ny0, @max(px1, x1) - nx0, @max(py1, y1) - ny0 };
            return;
        };
        try e.pending.append(gpa, .{ .id = id, .r = .{ x0, y0, x1 - x0, y1 - y0 } });
    }

    /// Removes image `id`: the render side frees its copy and its texture.
    pub fn drop(e: *Externals, gpa: std.mem.Allocator, id: u32) !void {
        const i = e.liveIndex(id) orelse return;
        _ = e.live.swapRemove(i);
        var k: usize = 0;
        while (k < e.pending.items.len) {
            if (e.pending.items[k].id == id) _ = e.pending.swapRemove(k) else k += 1;
        }
        try e.dropped.append(gpa, id);
    }

    /// True when a take gives a patch.
    pub fn hasPending(e: *const Externals) bool {
        return e.pending.items.len > 0 or e.dropped.items.len > 0;
    }

    fn copy(gpa: std.mem.Allocator, s: Source, r: [4]u32) !AtlasPatch {
        const row = @as(usize, r[2]) * 4;
        const bytes = try gpa.alloc(u8, row * r[3]);
        var y: u32 = 0;
        while (y < r[3]) : (y += 1) {
            const src = (@as(usize, r[1] + y) * s.w + r[0]) * 4;
            @memcpy(bytes[@as(usize, y) * row ..][0..row], s.pixels[src..][0..row]);
        }
        return .{ .x = r[0], .y = r[1], .w = r[2], .h = r[3], .bytes = bytes, .ext = @intCast(s.id), .ext_w = @intCast(s.w), .ext_h = @intCast(s.h) };
    }

    fn put(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch), p: AtlasPatch) !void {
        out.append(gpa, p) catch |err| {
            gpa.free(p.bytes);
            return err;
        };
    }

    /// The patches of the changed rectangles and of the dropped images.
    pub fn takePatches(e: *Externals, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch)) !void {
        for (e.dropped.items) |id| try out.append(gpa, .{ .x = 0, .y = 0, .w = 0, .h = 0, .bytes = &.{}, .ext = @intCast(id) });
        e.dropped.clearRetainingCapacity();
        for (e.pending.items) |p| {
            const s = e.live.items[e.liveIndex(p.id) orelse continue];
            try put(gpa, out, try copy(gpa, s, p.r));
        }
        e.pending.clearRetainingCapacity();
    }

    /// A whole patch of each image, for a surface that missed a take.
    pub fn takeAll(e: *Externals, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch)) !void {
        for (e.dropped.items) |id| try out.append(gpa, .{ .x = 0, .y = 0, .w = 0, .h = 0, .bytes = &.{}, .ext = @intCast(id) });
        e.dropped.clearRetainingCapacity();
        e.pending.clearRetainingCapacity();
        for (e.live.items) |s| try put(gpa, out, try copy(gpa, s, .{ 0, 0, s.w, s.h }));
    }

    fn index(e: *const Externals, id: u32) ?usize {
        for (e.images.items, 0..) |im, i| if (im.id == id) return i;
        return null;
    }

    /// The render side: copies a patch into the copy of its image, or
    /// frees the copy for a patch of size 0.
    pub fn apply(e: *Externals, gpa: std.mem.Allocator, p: AtlasPatch) !void {
        e.generation +%= 1;
        if (p.ext_w == 0 or p.ext_h == 0) {
            if (e.index(p.ext)) |i| {
                gpa.free(e.images.items[i].pixels);
                _ = e.images.swapRemove(i);
            }
            return;
        }
        const im = blk: {
            if (e.index(p.ext)) |i| {
                const im = &e.images.items[i];
                if (im.w == p.ext_w and im.h == p.ext_h) break :blk im;
                gpa.free(im.pixels);
                im.* = .{ .id = im.id, .w = 0, .h = 0, .pixels = &.{} };
                im.pixels = try gpa.alloc(u8, @as(usize, p.ext_w) * p.ext_h * 4);
                im.w = p.ext_w;
                im.h = p.ext_h;
                @memset(im.pixels, 0);
                im.dirty = .{ 0, 0, im.w, im.h };
                break :blk im;
            }
            const pixels = try gpa.alloc(u8, @as(usize, p.ext_w) * p.ext_h * 4);
            errdefer gpa.free(pixels);
            @memset(pixels, 0);
            try e.images.append(gpa, .{ .id = p.ext, .w = p.ext_w, .h = p.ext_h, .pixels = pixels, .dirty = .{ 0, 0, p.ext_w, p.ext_h } });
            break :blk &e.images.items[e.images.items.len - 1];
        };
        if (p.x + p.w > im.w or p.y + p.h > im.h) return error.BadPatch;
        const row = @as(usize, p.w) * 4;
        var y: u32 = 0;
        while (y < p.h) : (y += 1) {
            const dst = (@as(usize, p.y + y) * im.w + p.x) * 4;
            @memcpy(im.pixels[dst..][0..row], p.bytes[@as(usize, y) * row ..][0..row]);
        }
        const d = im.dirty;
        im.dirty = if (d[2] == 0) .{ p.x, p.y, p.x + p.w, p.y + p.h } else .{ @min(d[0], p.x), @min(d[1], p.y), @max(d[2], p.x + p.w), @max(d[3], p.y + p.h) };
    }

    /// The part of image `i` that changed since the last call (x0, y0, x1,
    /// y1), or null; the render side of a GPU renderer uploads it.
    pub fn takeDirty(e: *Externals, i: usize) ?[4]u32 {
        const im = &e.images.items[i];
        if (im.dirty[2] == 0) return null;
        defer im.dirty = .{ 0, 0, 0, 0 };
        return im.dirty;
    }
};

test "external: a take copies the changed part, a new size the whole image" {
    const gpa = std.testing.allocator;
    var ui: Externals = .{};
    defer ui.deinit(gpa);
    var px: [4 * 3 * 4]u8 = undefined;
    for (&px, 0..) |*b, i| b.* = @intCast(i);
    try ui.set(gpa, 7, 4, 3, &px);
    var out: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer {
        for (out.items) |p| gpa.free(p.bytes);
        out.deinit(gpa);
    }
    try ui.takePatches(gpa, &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expectEqual([4]u32{ 0, 0, 4, 3 }, [4]u32{ out.items[0].x, out.items[0].y, out.items[0].w, out.items[0].h });

    var rs: Externals = .{};
    defer rs.deinit(gpa);
    try rs.apply(gpa, out.items[0]);
    try std.testing.expectEqualSlices(u8, &px, rs.images.items[0].pixels);
    try std.testing.expectEqual([4]u32{ 0, 0, 4, 3 }, rs.takeDirty(0).?);
    try std.testing.expect(rs.takeDirty(0) == null);

    // Two changed parts of one image give one patch of their union.
    px[(1 * 4 + 1) * 4] = 200;
    px[(2 * 4 + 2) * 4] = 201;
    try ui.mark(gpa, 7, .{ 1, 1, 1, 1 });
    try ui.mark(gpa, 7, .{ 2, 2, 1, 1 });
    const before = out.items.len;
    try ui.takePatches(gpa, &out);
    try std.testing.expectEqual(before + 1, out.items.len);
    const p = out.items[before];
    try std.testing.expectEqual([4]u32{ 1, 1, 2, 2 }, [4]u32{ p.x, p.y, p.w, p.h });
    try rs.apply(gpa, p);
    try std.testing.expectEqualSlices(u8, &px, rs.images.items[0].pixels);
    try std.testing.expectEqual([4]u32{ 1, 1, 3, 3 }, rs.takeDirty(0).?);

    // A drop frees the copy of the render side.
    try ui.drop(gpa, 7);
    try ui.takePatches(gpa, &out);
    try rs.apply(gpa, out.items[out.items.len - 1]);
    try std.testing.expectEqual(@as(usize, 0), rs.images.items.len);
}
