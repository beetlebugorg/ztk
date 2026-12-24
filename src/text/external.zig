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
//! A texture of the program: a program that draws with the GPU itself,
//! such as a map, can show its texture with no copy of the pixels. It
//! calls `show` with a `Texture` in place of `set` and `mark`. The patch
//! then has the texture and no bytes, and the renderer samples the memory
//! of the texture. The program draws the next picture into another texture
//! of its own, and shows that one with the same id. `Texture.idle` gives
//! the textures that no frame uses, so three textures are enough: one that
//! shows, one that waits, and one to draw into. A renderer that cannot
//! sample the texture sets `Texture.refused`, and the program gives the
//! pixels with `set` from then on.
//!
//! The quads of an image have the kind `ext` and the id in `mesh[0]`
//! (`raster.Kind`, `Builder.external`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const AtlasPatch = @import("../scene.zig").AtlasPatch;
const Quad = @import("../scene.zig").Quad;
const Kind = @import("../scene.zig").Kind;

/// The largest id and side of an image: a patch has 16 bits for each.
pub const max_id = std.math.maxInt(u16);
pub const max_side = std.math.maxInt(u16);

/// A texture that the program makes and draws, which a renderer samples
/// with no copy. The program has the first use of it. Each frame and each
/// surface that shows it adds a use and ends it on any thread.
pub const Texture = struct {
    w: u32,
    h: u32,
    handle: Handle,
    /// Frees the texture. The last `release` calls it, on any thread.
    destroy: *const fn (t: *Texture) void,
    /// Copies the picture as RGBA with straight alpha into w * h * 4 bytes,
    /// for `ztk::snapshot`, which draws with the CPU. It runs on the UI
    /// thread. Without it, or with false, a snapshot has a hole there.
    read: ?*const fn (t: *Texture, dst: []u8) bool = null,
    /// A renderer could not sample the texture: the program must give the
    /// pixels with `Externals.set`.
    refused: std.atomic.Value(bool) = .init(false),
    uses: std.atomic.Value(u32) = .init(1),
    /// A number that no other texture of the process has. `init` sets it.
    serial: u64 = 0,
    /// Counts the pictures of the texture. `Externals.show` adds one.
    pictures: std.atomic.Value(u32) = .init(0),

    pub const Handle = union(enum) {
        /// An `MTLTexture` of the default device, RGBA8 or BGRA8, with the
        /// usage shader read. The GPU has ended its draw before `show`.
        metal: *anyopaque,
        vulkan: Vulkan,
    };

    /// The memory of an image of another `VkDevice`, on the same GPU and
    /// driver. The image has the type 2D, one mip level, one layer, one
    /// sample, optimal tiling, no flags, the format R8G8B8A8_UNORM, and
    /// exactly the usage color attachment, sampled, and transfer source.
    /// The memory has the offset 0. Before `show`, the program waits for
    /// its draw to end, with the image in SHADER_READ_ONLY_OPTIMAL and a
    /// release of it to VK_QUEUE_FAMILY_EXTERNAL. It draws the next picture
    /// from the layout UNDEFINED, which needs no release by ztk.
    pub const Vulkan = struct {
        /// A handle OPAQUE_FD of the memory. It stays the property of the
        /// program, open until `destroy`.
        fd: c_int,
        /// `allocationSize` and `memoryTypeIndex` of the allocation.
        size: u64,
        memory_type: u32,
        /// The allocation has a VkMemoryDedicatedAllocateInfo.
        dedicated: bool,
        /// `deviceUUID` and `driverUUID` of VkPhysicalDeviceIDProperties.
        device: [16]u8,
        driver: [16]u8,
    };

    var serials: std.atomic.Value(u64) = .init(0);

    pub fn init(w: u32, h: u32, handle: Handle, destroy: *const fn (t: *Texture) void) Texture {
        std.debug.assert(w > 0 and h > 0 and w <= max_side and h <= max_side);
        return .{ .w = w, .h = h, .handle = handle, .destroy = destroy, .serial = serials.fetchAdd(1, .monotonic) + 1 };
    }

    pub fn retain(t: *Texture) void {
        _ = t.uses.fetchAdd(1, .monotonic);
    }

    /// Ends one use. The program calls it once, for its own use.
    pub fn release(t: *Texture) void {
        if (t.uses.fetchSub(1, .acq_rel) == 1) t.destroy(t);
    }

    /// True when only the program uses the texture, so it can draw into it.
    pub fn idle(t: *const Texture) bool {
        return t.uses.load(.acquire) == 1;
    }
};

/// An image on the UI side: its size and the pixels of its owner, or a
/// texture of the program.
const Source = struct {
    id: u32,
    w: u32,
    h: u32,
    pixels: []const u8,
    tex: ?*Texture = null,
    /// The pixels are a copy of `readTextures`.
    copied: bool = false,
};

/// An image on the render side: its own copy of the pixels, RGBA with
/// straight alpha, and the part that changed since `takeDirty`.
pub const Image = struct {
    id: u32,
    w: u32,
    h: u32,
    pixels: []u8,
    /// x0, y0, x1, y1; empty when x1 is 0.
    dirty: [4]u32 = .{ 0, 0, 0, 0 },
    /// The texture that shows in place of `pixels`, which is then empty.
    tex: ?*Texture = null,
    /// The `Texture.pictures` of the picture that `tex` shows.
    picture: u32 = 0,

    fn deinit(im: *Image, gpa: std.mem.Allocator) void {
        gpa.free(im.pixels);
        im.pixels = &.{};
        if (im.tex) |t| t.release();
        im.tex = null;
    }
};

/// Removes each texture patch that a later patch of the same image
/// replaces. A frame gets the patches of the frame that it replaces, and
/// the older texture never shows.
pub fn dropReplaced(gpa: std.mem.Allocator, patches: *std.ArrayListUnmanaged(AtlasPatch)) void {
    var i: usize = 0;
    outer: while (i < patches.items.len) {
        const p = patches.items[i];
        if (p.tex != null) for (patches.items[i + 1 ..]) |q| if (q.ext == p.ext) {
            p.deinit(gpa);
            _ = patches.orderedRemove(i);
            continue :outer;
        };
        i += 1;
    }
}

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
        e.freeRead(gpa);
        for (e.live.items) |s| if (s.tex) |t| t.release();
        e.live.deinit(gpa);
        e.pending.deinit(gpa);
        e.dropped.deinit(gpa);
        for (e.images.items) |*im| im.deinit(gpa);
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
            const resized = s.w != w or s.h != h or s.tex != null;
            if (s.tex) |t| t.release();
            s.* = .{ .id = id, .w = w, .h = h, .pixels = pixels };
            if (resized) try e.mark(gpa, id, .{ 0, 0, w, h });
            return;
        }
        try e.live.append(gpa, .{ .id = id, .w = w, .h = h, .pixels = pixels });
        try e.mark(gpa, id, .{ 0, 0, w, h });
    }

    /// Shows the texture T of the program as image `id`. Call it again for
    /// each new picture. A texture that shows is not idle, so the next
    /// picture goes to another one.
    pub fn show(e: *Externals, gpa: std.mem.Allocator, id: u32, t: *Texture) !void {
        std.debug.assert(id != 0 and id <= max_id);
        // The places come first, so a failure changes nothing.
        try e.pending.ensureUnusedCapacity(gpa, 1);
        if (e.liveIndex(id) == null) try e.live.append(gpa, .{ .id = id, .w = 0, .h = 0, .pixels = &.{} });
        const s = &e.live.items[e.liveIndex(id).?];
        t.retain();
        _ = t.pictures.fetchAdd(1, .monotonic);
        if (s.tex) |old| old.release();
        s.* = .{ .id = id, .w = t.w, .h = t.h, .pixels = &.{}, .tex = t };
        for (e.pending.items) |*p| if (p.id == id) {
            p.r = .{ 0, 0, t.w, t.h };
            return;
        };
        e.pending.appendAssumeCapacity(.{ .id = id, .r = .{ 0, 0, t.w, t.h } });
    }

    /// Reads the pixels of each texture of the program, for a draw of the
    /// UI side with the CPU. `freeRead` frees them.
    pub fn readTextures(e: *Externals, gpa: std.mem.Allocator) !void {
        for (e.live.items) |*s| {
            const t = s.tex orelse continue;
            const read = t.read orelse continue;
            if (s.copied) continue;
            const px = try gpa.alloc(u8, @as(usize, s.w) * s.h * 4);
            if (!read(t, px)) {
                gpa.free(px);
                continue;
            }
            s.pixels = px;
            s.copied = true;
        }
    }

    pub fn freeRead(e: *Externals, gpa: std.mem.Allocator) void {
        for (e.live.items) |*s| if (s.copied) {
            gpa.free(s.pixels);
            s.pixels = &.{};
            s.copied = false;
        };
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
        if (e.live.items[i].tex) |t| t.release();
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

    /// The patch of the part R of S. A texture shows whole, with no bytes.
    fn copy(gpa: std.mem.Allocator, s: Source, r: [4]u32) !AtlasPatch {
        if (s.tex) |t| {
            t.retain();
            return .{ .x = 0, .y = 0, .w = s.w, .h = s.h, .bytes = &.{}, .ext = @intCast(s.id), .ext_w = @intCast(s.w), .ext_h = @intCast(s.h), .tex = t };
        }
        const row = @as(usize, r[2]) * 4;
        const bytes = try gpa.alloc(u8, row * r[3]);
        var y: u32 = 0;
        while (y < r[3]) : (y += 1) {
            const src = (@as(usize, r[1] + y) * s.w + r[0]) * 4;
            @memcpy(bytes[@as(usize, y) * row ..][0..row], s.pixels[src..][0..row]);
        }
        return .{ .x = r[0], .y = r[1], .w = r[2], .h = r[3], .bytes = bytes, .ext = @intCast(s.id), .ext_w = @intCast(s.w), .ext_h = @intCast(s.h) };
    }

    /// Fits the texture patches of a frame to its QUADS: a texture that they
    /// show has one patch, and another texture has the patch that frees it.
    /// A surface gives up a texture only with its next frame. So a menu with
    /// a texture that it does not show would keep it from the program for as
    /// long as the menu is open.
    pub fn keepShown(e: *Externals, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch), quads: []const Quad) !void {
        try out.ensureUnusedCapacity(gpa, e.live.items.len);
        for (e.live.items) |s| {
            if (s.tex == null) continue;
            var i: usize = 0;
            while (i < out.items.len) {
                if (out.items[i].ext == s.id and out.items[i].tex != null) out.orderedRemove(i).deinit(gpa) else i += 1;
            }
            const shows = for (quads) |*q| {
                if (q.kind == @backingInt(Kind.ext) and q.mesh[0] == s.id) break true;
            } else false;
            out.appendAssumeCapacity(if (shows) try copy(gpa, s, .{ 0, 0, s.w, s.h }) else .{ .x = 0, .y = 0, .w = 0, .h = 0, .bytes = &.{}, .ext = @intCast(s.id) });
        }
    }

    fn put(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch), p: AtlasPatch) !void {
        out.append(gpa, p) catch |err| {
            p.deinit(gpa);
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
        // Each frame names its textures, and most show the picture of the
        // frame before.
        const same = if (e.index(p.ext)) |i| blk: {
            const t = p.tex orelse break :blk false;
            break :blk e.images.items[i].tex == t and e.images.items[i].picture == t.pictures.load(.monotonic);
        } else p.ext_w == 0 or p.ext_h == 0;
        if (same) return;
        e.generation +%= 1;
        if (p.ext_w == 0 or p.ext_h == 0) {
            if (e.index(p.ext)) |i| {
                e.images.items[i].deinit(gpa);
                _ = e.images.swapRemove(i);
            }
            return;
        }
        if (p.tex) |t| {
            const i = e.index(p.ext) orelse i: {
                try e.images.append(gpa, .{ .id = p.ext, .w = 0, .h = 0, .pixels = &.{} });
                break :i e.images.items.len - 1;
            };
            const im = &e.images.items[i];
            t.retain();
            im.deinit(gpa);
            im.* = .{ .id = p.ext, .w = t.w, .h = t.h, .pixels = &.{}, .dirty = .{ 0, 0, t.w, t.h }, .tex = t, .picture = t.pictures.load(.monotonic) };
            return;
        }
        const im = blk: {
            if (e.index(p.ext)) |i| {
                const im = &e.images.items[i];
                if (im.tex == null and im.w == p.ext_w and im.h == p.ext_h) break :blk im;
                im.deinit(gpa);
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

/// A texture of a test, which counts its `destroy`.
const TestTexture = struct {
    t: Texture,
    gone: u32 = 0,

    fn destroy(t: *Texture) void {
        const self: *TestTexture = @fieldParentPtr("t", t);
        self.gone += 1;
    }

    fn read(_: *Texture, dst: []u8) bool {
        @memset(dst, 77);
        return true;
    }

    fn init() TestTexture {
        return .{ .t = Texture.init(2, 2, .{ .metal = @ptrFromInt(16) }, destroy) };
    }
};

fn testMove(gpa: std.mem.Allocator, ui: *Externals, rs: *Externals) !void {
    var out: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer {
        for (out.items) |p| p.deinit(gpa);
        out.deinit(gpa);
    }
    try ui.takePatches(gpa, &out);
    for (out.items) |p| try rs.apply(gpa, p);
}

test "external: a texture of the program is idle after the render side shows another" {
    const gpa = std.testing.allocator;
    var a = TestTexture.init();
    var b = TestTexture.init();
    try std.testing.expect(a.t.serial != b.t.serial);
    {
        var ui: Externals = .{};
        defer ui.deinit(gpa);
        var rs: Externals = .{};
        defer rs.deinit(gpa);
        try std.testing.expect(a.t.idle());
        try ui.show(gpa, 3, &a.t);
        try std.testing.expect(!a.t.idle());
        try testMove(gpa, &ui, &rs);
        try std.testing.expectEqual(&a.t, rs.images.items[0].tex.?);
        const gen = rs.generation;
        try ui.show(gpa, 3, &b.t);
        // The render side still shows the first one.
        try std.testing.expect(!a.t.idle());
        try testMove(gpa, &ui, &rs);
        try std.testing.expect(a.t.idle());
        try std.testing.expect(!b.t.idle());
        try std.testing.expect(rs.generation != gen);
        // The same texture again gives a patch: it has a new picture.
        try ui.show(gpa, 3, &b.t);
        try std.testing.expect(ui.hasPending());
        try testMove(gpa, &ui, &rs);

        // The program goes back to pixels of the same size.
        const px: [16]u8 = @splat(5);
        try ui.set(gpa, 3, 2, 2, &px);
        try testMove(gpa, &ui, &rs);
        try std.testing.expect(b.t.idle());
        try std.testing.expect(rs.images.items[0].tex == null);
        try std.testing.expectEqualSlices(u8, &px, rs.images.items[0].pixels);

        // And to a texture again, which a drop ends.
        try ui.show(gpa, 3, &a.t);
        try testMove(gpa, &ui, &rs);
        try ui.drop(gpa, 3);
        try testMove(gpa, &ui, &rs);
        try std.testing.expect(a.t.idle());
        try std.testing.expectEqual(@as(usize, 0), rs.images.items.len);

        // Both sides end while they show one.
        try ui.show(gpa, 3, &a.t);
        try testMove(gpa, &ui, &rs);
        a.t.release();
        try std.testing.expectEqual(@as(u32, 0), a.gone);
    }
    try std.testing.expectEqual(@as(u32, 1), a.gone);
    b.t.release();
    try std.testing.expectEqual(@as(u32, 1), b.gone);
}

test "external: a second surface keeps no texture that it does not show" {
    const gpa = std.testing.allocator;
    const quads = [_]Quad{q: {
        var q = std.mem.zeroes(Quad);
        q.kind = @backingInt(Kind.ext);
        q.mesh[0] = 3;
        break :q q;
    }};
    var a = TestTexture.init();
    var b = TestTexture.init();
    var ui: Externals = .{};
    defer ui.deinit(gpa);
    // A window with the image, and a menu above it.
    var win: Externals = .{};
    defer win.deinit(gpa);
    var menu: Externals = .{};
    defer menu.deinit(gpa);
    const Move = struct {
        fn all(u: *Externals, rs: *Externals, qs: []const Quad) !void {
            var out: std.ArrayListUnmanaged(AtlasPatch) = .empty;
            defer {
                for (out.items) |p| p.deinit(gpa);
                out.deinit(gpa);
            }
            try u.takeAll(gpa, &out);
            try u.keepShown(gpa, &out, qs);
            for (out.items) |p| try rs.apply(gpa, p);
        }
    };
    try ui.show(gpa, 3, &a.t);
    try Move.all(&ui, &win, &quads);
    try Move.all(&ui, &menu, &.{});
    try std.testing.expectEqual(@as(usize, 0), menu.images.items.len);
    try ui.show(gpa, 3, &b.t);
    try Move.all(&ui, &win, &quads);
    // The menu draws nothing new, and the program has its texture back.
    try std.testing.expect(a.t.idle());
    // A frame with the same picture changes nothing on the render side.
    const gen = win.generation;
    try Move.all(&ui, &win, &quads);
    try std.testing.expectEqual(gen, win.generation);
    // A window that hides the image gives it up too, and gets it again.
    try Move.all(&ui, &win, &.{});
    try std.testing.expectEqual(@as(usize, 0), win.images.items.len);
    try Move.all(&ui, &win, &quads);
    try std.testing.expectEqual(&b.t, win.images.items[0].tex.?);
}

test "external: a replaced frame ends the use of its texture" {
    const gpa = std.testing.allocator;
    var a = TestTexture.init();
    var b = TestTexture.init();
    var ui: Externals = .{};
    defer ui.deinit(gpa);
    var out: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer {
        for (out.items) |p| p.deinit(gpa);
        out.deinit(gpa);
    }
    // A patch of a page between the two stays.
    try ui.show(gpa, 3, &a.t);
    try ui.takePatches(gpa, &out);
    try out.append(gpa, .{ .x = 0, .y = 0, .w = 1, .h = 1, .bytes = try gpa.dupe(u8, "x") });
    try ui.show(gpa, 3, &b.t);
    try ui.takePatches(gpa, &out);
    try std.testing.expect(!a.t.idle());
    dropReplaced(gpa, &out);
    try std.testing.expect(a.t.idle());
    try std.testing.expectEqual(@as(usize, 2), out.items.len);
    try std.testing.expectEqual(&b.t, out.items[1].tex.?);
}

test "external: a snapshot reads the pixels of a texture" {
    const gpa = std.testing.allocator;
    var a = TestTexture.init();
    var ui: Externals = .{};
    defer ui.deinit(gpa);
    try ui.show(gpa, 3, &a.t);
    try ui.readTextures(gpa);
    try std.testing.expectEqual(@as(usize, 0), ui.live.items[0].pixels.len);
    a.t.read = TestTexture.read;
    try ui.readTextures(gpa);
    try std.testing.expectEqual(@as(usize, 16), ui.live.items[0].pixels.len);
    try std.testing.expectEqual(@as(u8, 77), ui.live.items[0].pixels[15]);
    ui.freeRead(gpa);
    try std.testing.expectEqual(@as(usize, 0), ui.live.items[0].pixels.len);
}
