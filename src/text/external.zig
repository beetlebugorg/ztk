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
//! An image can also be a texture of the program itself (`setTexture`), such
//! as a chart that another library draws on the same GPU. Then no pixel is
//! copied: the patch has a counted reference to the `Texture`, and the
//! renderer draws from it. Only the Metal renderer shows such an image. The
//! others, and the CPU renderer of `ztk::snapshot`, leave it out.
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

/// A texture of the program that a renderer draws from with no copy. The
/// program makes one with `refs` 1, its own reference, and each `setTexture`,
/// patch, and render side adds one. When `refs` is 1 again, ztk no longer
/// reads the texture, and the program can draw into it: a program with a ring
/// of textures takes the next one with `idle`. A renderer waits for the GPU
/// before it gives a reference back.
///
/// On Metal the handle is an `id<MTLTexture>` of the default device, with the
/// usage of a shader read, in RGBA8 or BGRA8 with straight alpha. The program
/// gives it with `setTexture` after the GPU has drawn it.
pub const Texture = struct {
    handle: *anyopaque,
    refs: std.atomic.Value(u32) = .init(1),
    /// Runs when the last reference goes, on the thread that gave it back:
    /// the UI thread or a render thread.
    free: *const fn (*Texture) void,

    pub fn retain(x: *Texture) *Texture {
        _ = x.refs.fetchAdd(1, .monotonic);
        return x;
    }

    pub fn release(x: *Texture) void {
        if (x.refs.fetchSub(1, .acq_rel) == 1) x.free(x);
    }

    /// True when only the program has a reference.
    pub fn idle(x: *const Texture) bool {
        return x.refs.load(.acquire) == 1;
    }
};

/// An image on the UI side: its size, and the pixels of its owner or a texture.
const Source = struct { id: u32, w: u32, h: u32, pixels: []const u8, texture: ?*Texture = null };

/// An image on the render side: its own copy of the pixels, RGBA with
/// straight alpha, and the part that changed since `takeDirty`. An image
/// with a texture of the program has no pixels.
pub const Image = struct {
    id: u32,
    w: u32,
    h: u32,
    pixels: []u8,
    /// x0, y0, x1, y1; empty when x1 is 0.
    dirty: [4]u32 = .{ 0, 0, 0, 0 },
    texture: ?*Texture = null,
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
        for (e.live.items) |s| if (s.texture) |x| x.release();
        e.live.deinit(gpa);
        e.pending.deinit(gpa);
        e.dropped.deinit(gpa);
        for (e.images.items) |im| {
            gpa.free(im.pixels);
            if (im.texture) |x| x.release();
        }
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
            const resized = s.w != w or s.h != h or s.texture != null;
            if (s.texture) |x| x.release();
            s.* = .{ .id = id, .w = w, .h = h, .pixels = pixels };
            if (resized) try e.mark(gpa, id, .{ 0, 0, w, h });
            return;
        }
        try e.live.append(gpa, .{ .id = id, .w = w, .h = h, .pixels = pixels });
        try e.mark(gpa, id, .{ 0, 0, w, h });
    }

    /// Shows the texture `x` of the program as image `id`, in place of the
    /// pixels or the texture that it had. Call it for each new frame, also
    /// when the texture is the same one with new content.
    pub fn setTexture(e: *Externals, gpa: std.mem.Allocator, id: u32, w: u32, h: u32, x: *Texture) !void {
        std.debug.assert(id != 0 and id <= max_id and w <= max_side and h <= max_side);
        const new: Source = .{ .id = id, .w = w, .h = h, .pixels = &.{}, .texture = x };
        if (e.liveIndex(id)) |i| {
            const old = e.live.items[i].texture;
            e.live.items[i] = new;
            _ = x.retain();
            if (old) |o| o.release();
        } else {
            try e.live.append(gpa, new);
            _ = x.retain();
        }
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
        if (e.live.swapRemove(i).texture) |x| x.release();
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
        if (s.texture) |x| return .{ .x = 0, .y = 0, .w = s.w, .h = s.h, .bytes = @as([*]const u8, @ptrCast(x.retain()))[0..0], .shared = true, .ext = @intCast(s.id), .ext_w = @intCast(s.w), .ext_h = @intCast(s.h) };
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
            p.free(gpa);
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
                const old = e.images.swapRemove(i);
                gpa.free(old.pixels);
                if (old.texture) |x| x.release();
            }
            return;
        }
        if (p.texture()) |x| {
            const new: Image = .{ .id = p.ext, .w = p.ext_w, .h = p.ext_h, .pixels = &.{}, .texture = x };
            if (e.index(p.ext)) |i| {
                const old = e.images.items[i];
                e.images.items[i] = new;
                _ = x.retain();
                gpa.free(old.pixels);
                if (old.texture) |o| o.release();
            } else {
                try e.images.append(gpa, new);
                _ = x.retain();
            }
            return;
        }
        const im = blk: {
            if (e.index(p.ext)) |i| {
                const im = &e.images.items[i];
                if (im.w == p.ext_w and im.h == p.ext_h and im.texture == null) break :blk im;
                gpa.free(im.pixels);
                if (im.texture) |x| x.release();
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

test "external: a texture of the program goes to the render side with no copy, and comes back" {
    const gpa = std.testing.allocator;
    const Probe = struct {
        var freed: u32 = 0;
        fn free(_: *Texture) void {
            freed += 1;
        }
        fn move(ui: *Externals, rs: *Externals) !usize {
            var out: std.ArrayListUnmanaged(AtlasPatch) = .empty;
            defer {
                for (out.items) |p| p.free(gpa);
                out.deinit(gpa);
            }
            try ui.takePatches(gpa, &out);
            var bytes: usize = 0;
            for (out.items) |p| {
                try rs.apply(gpa, p);
                bytes += p.bytes.len;
            }
            return bytes;
        }
    };
    Probe.freed = 0;
    var dummy: [2]u32 = .{ 0, 0 };
    var a: Texture = .{ .handle = &dummy[0], .free = Probe.free };
    var b: Texture = .{ .handle = &dummy[1], .free = Probe.free };
    var ui: Externals = .{};
    var rs: Externals = .{};

    // The first texture is on both sides, then the second takes its place.
    try ui.setTexture(gpa, 3, 40, 30, &a);
    try std.testing.expectEqual(@as(usize, 0), try Probe.move(&ui, &rs));
    try std.testing.expect(rs.images.items[0].texture == &a);
    try std.testing.expectEqual(@as(usize, 0), rs.images.items[0].pixels.len);
    try std.testing.expect(!a.idle());
    try ui.setTexture(gpa, 3, 40, 30, &b);
    // The render side still shows the first one.
    try std.testing.expect(!a.idle());
    const before = rs.generation;
    _ = try Probe.move(&ui, &rs);
    try std.testing.expect(a.idle() and !b.idle());
    // The same texture with new content is a change too.
    try ui.setTexture(gpa, 3, 40, 30, &b);
    _ = try Probe.move(&ui, &rs);
    try std.testing.expect(rs.generation != before +% 1);
    try std.testing.expectEqual(@as(u32, 3), b.refs.load(.monotonic));

    // A frame that nobody draws gives its reference back.
    try ui.setTexture(gpa, 3, 40, 30, &a);
    var lost: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer lost.deinit(gpa);
    try ui.takePatches(gpa, &lost);
    for (lost.items) |p| p.free(gpa);

    // Pixels of the same size in place of the texture, and back.
    const px: [40 * 30 * 4]u8 = @splat(9);
    try ui.set(gpa, 3, 40, 30, &px);
    try std.testing.expectEqual(@as(usize, px.len), try Probe.move(&ui, &rs));
    try std.testing.expectEqualSlices(u8, &px, rs.images.items[0].pixels);
    try std.testing.expect(a.idle() and b.idle());
    try ui.setTexture(gpa, 3, 40, 30, &a);
    _ = try Probe.move(&ui, &rs);

    // A drop, and the end of both sides, leave only the reference of the program.
    try ui.drop(gpa, 3);
    _ = try Probe.move(&ui, &rs);
    try std.testing.expect(a.idle());
    try ui.setTexture(gpa, 4, 40, 30, &a);
    _ = try Probe.move(&ui, &rs);
    ui.deinit(gpa);
    rs.deinit(gpa);
    try std.testing.expect(a.idle() and Probe.freed == 0);
    a.release();
    b.release();
    try std.testing.expectEqual(@as(u32, 2), Probe.freed);
}
