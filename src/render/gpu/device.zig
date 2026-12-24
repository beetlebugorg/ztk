//! A GPU device for the CPU renderer: a small interface that a driver of
//! a GPU with no API of an operating system implements, such as the V3D
//! of a Raspberry Pi with no OS (`v3d.zig`). A driver for another GPU
//! gives the same `VTable`, and `cpu.zig` uses it with no change.
//!
//! The device draws the part of a frame that is cheap for it: the clear,
//! then the quads at the start of the scene that are opaque boxes of one
//! color with whole-pixel edges (`prefix`). The CPU renderer then draws
//! the other quads over that part, with no clear. The pixels are the same
//! as those of the CPU alone: the clear and each such box give each pixel
//! its color with no blend, as `raster.byte` rounds it.
//!
//! A device gives more operations in later versions (copies, images,
//! text) with new fields of `VTable` that are null when it has none.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const prim = @import("raster").prim;
const raster = @import("raster");
const Quad = raster.Quad;
const Image = raster.Image;
const Batch = @import("../batch.zig").Batch;

/// A rectangle (x0, y0) to (x1, y1), x1 and y1 not included, and its color
/// as the 4 bytes of a pixel of the image (R, G, B, A).
pub const Fill = extern struct { x0: u16, y0: u16, x1: u16, y1: u16, rgba: [4]u8 };

/// The most fills of one frame. A scene with more boxes at its start
/// gives the rest to the CPU.
pub const max_fills = 1024;

pub const Device = struct {
    ptr: ?*anyopaque = null,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The name of the device, for the status of an app.
        name: []const u8,
        /// Clears `out` to `clear`, then fills each rectangle in order.
        /// False when the device failed: the CPU then draws the frame.
        fill: *const fn (ptr: ?*anyopaque, out: Image, clear: [4]u8, fills: []const Fill) bool,
        /// Starts the draw of the tiles TILES (64 by 64 pixels, the index
        /// row * columns + column of each) of `out`: the clear, then the
        /// primitives of the integer raster spec in order. ALPHA for an
        /// image with alpha. It returns before the device ends: `wait`
        /// joins it. The masks and the textures of PRIMS stay in place
        /// until then. False when the job does not start. Null for a
        /// device with no tiles.
        tiles: ?*const fn (ptr: ?*anyopaque, out: Image, clear: [4]u8, prims: []const prim.Prim, tiles: []const u16, alpha: bool) bool = null,
        /// Waits for the job of `tiles`. False when it failed: the CPU
        /// then draws its tiles.
        wait: ?*const fn (ptr: ?*anyopaque) bool = null,
        /// The most primitives of one job of `tiles`.
        max_prims: usize = 0,
    };
};

/// The device of the program, or null for the CPU alone.
pub var device: ?Device = null;
/// 1 while a thread uses the device and the list of fills of `cpu.zig`.
var claimed = std.atomic.Value(u32).init(0);

/// The device for one image, or null when there is none or another thread
/// draws with it. Give it back with `release`.
pub fn claim() ?Device {
    const d = device orelse return null;
    return if (claimed.swap(1, .acquire) == 0) d else null;
}

pub fn release() void {
    claimed.store(0, .release);
}
/// The frames that the device started, and the fills it drew.
pub var frames: u32 = 0;
pub var fills_drawn: u64 = 0;

/// Gives the fills of the quads at the start of `quads` that the device
/// can draw, in `out`, and their count. A quad that the device cannot
/// draw ends the list. A box outside the image gives no fill but stays
/// in the count.
/// True when the fills other than the largest cover a quarter of the
/// image or more.
pub fn worth(fills: []const Fill, width: u32, height: u32) bool {
    var total: u64 = 0;
    var most: u64 = 0;
    for (fills) |f| {
        const a = @as(u64, f.x1 -| f.x0) * (f.y1 -| f.y0);
        total += a;
        most = @max(most, a);
    }
    return (total - most) * 4 >= @as(u64, width) * height;
}

pub fn prefix(quads: []const Quad, width: u32, height: u32, out: []Fill) struct { quads: usize, fills: usize } {
    var nf: usize = 0;
    for (quads, 0..) |*q, i| {
        if (nf == out.len) return .{ .quads = i, .fills = nf };
        const r = solidRect(q, width, height) orelse return .{ .quads = i, .fills = nf };
        if (r[2] <= r[0] or r[3] <= r[1]) continue;
        out[nf] = .{
            .x0 = @intCast(r[0]),
            .y0 = @intCast(r[1]),
            .x1 = @intCast(r[2]),
            .y1 = @intCast(r[3]),
            .rgba = .{ raster.byte(q.fill[0] * 255), raster.byte(q.fill[1] * 255), raster.byte(q.fill[2] * 255), 255 },
        };
        nf += 1;
    }
    return .{ .quads = quads.len, .fills = nf };
}

/// The pixels (x0, y0, x1, y1) of an opaque box of one color, cut to its
/// clip and to the image, or null for a quad that the device cannot draw.
fn solidRect(q: *const Quad, width: u32, height: u32) ?[4]i32 {
    if (q.node != 0 or !Batch.isSolid(q)) return null;
    if (q.fill[3] != 1 or q.params[3] != 1 or q.params[2] != 0) return null;
    var r = [4]f32{ q.rect[0], q.rect[1], q.rect[0] + q.rect[2], q.rect[1] + q.rect[3] };
    const c = [4]f32{ q.clip[0], q.clip[1], q.clip[0] + q.clip[2], q.clip[1] + q.clip[3] };
    // A clip with a part of a pixel at an edge that cuts the box gives
    // that pixel part of the color: the CPU draws it.
    if (c[0] > r[0]) {
        if (c[0] != @round(c[0])) return null;
        r[0] = c[0];
    }
    if (c[1] > r[1]) {
        if (c[1] != @round(c[1])) return null;
        r[1] = c[1];
    }
    if (c[2] < r[2]) {
        if (c[2] != @round(c[2])) return null;
        r[2] = c[2];
    }
    if (c[3] < r[3]) {
        if (c[3] != @round(c[3])) return null;
        r[3] = c[3];
    }
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    return .{
        @intFromFloat(std.math.clamp(r[0], 0, w)),
        @intFromFloat(std.math.clamp(r[1], 0, h)),
        @intFromFloat(std.math.clamp(r[2], 0, w)),
        @intFromFloat(std.math.clamp(r[3], 0, h)),
    };
}

fn boxQuad(rect: [4]f32, fill: [4]f32) Quad {
    var q = std.mem.zeroes(Quad);
    q.rect = rect;
    q.clip = .{ -1e6, -1e6, 2e6, 2e6 };
    q.fill = fill;
    q.fill2 = fill;
    q.params = .{ 0, 0, 0, 1 };
    return q;
}

/// The ranges of memory that one job cleaned already. Many primitives of
/// a job read the same texture, as each tile of a chart reads the image
/// page: the page goes to memory one time for the job, and not one time
/// for each of them.
pub const Once = struct {
    seen: [16][2]usize = undefined,
    n: usize = 0,

    /// True the first time for the range of LEN bytes at ADDR. With more
    /// ranges than it can hold, it says true again: a range is then
    /// cleaned twice, which costs time and is not wrong.
    pub fn first(o: *Once, addr: usize, len: usize) bool {
        for (o.seen[0..o.n]) |r| if (r[0] == addr and r[1] == len) return false;
        if (o.n < o.seen.len) {
            o.seen[o.n] = .{ addr, len };
            o.n += 1;
        }
        return true;
    }
};

test "a range of memory is cleaned once for a job" {
    var o: Once = .{};
    try std.testing.expect(o.first(4096, 100));
    try std.testing.expect(!o.first(4096, 100));
    // Another length is another range: the page grew.
    try std.testing.expect(o.first(4096, 200));
    try std.testing.expect(o.first(8192, 100));
    try std.testing.expect(!o.first(4096, 200));
    // Past its room it cleans again, and forgets nothing that it has.
    for (0..40) |k| _ = o.first(1 << 20, k + 1);
    try std.testing.expect(!o.first(4096, 100));
    try std.testing.expect(o.first(1 << 20, 40));
    // A new job starts with nothing.
    o = .{};
    try std.testing.expect(o.first(4096, 100));
}

test "the fills of the opaque boxes at the start of a scene" {
    var quads = [_]Quad{
        boxQuad(.{ 0, 0, 100, 50 }, .{ 1, 0, 0, 1 }),
        boxQuad(.{ 10, 10, 20, 20 }, .{ 0, 0.5, 0, 1 }),
        boxQuad(.{ 200, 200, 10, 10 }, .{ 0, 0, 1, 1 }),
        boxQuad(.{ 5, 5, 10, 10 }, .{ 0, 0, 1, 0.5 }),
        boxQuad(.{ 0, 0, 10, 10 }, .{ 0, 0, 1, 1 }),
    };
    quads[1].clip = .{ 15, 0, 100, 100 };
    var out: [8]Fill = undefined;
    const p = prefix(&quads, 64, 64, &out);
    // The box outside the image counts but gives no fill; the box with an
    // alpha of a half ends the list.
    try std.testing.expectEqual(@as(usize, 3), p.quads);
    try std.testing.expectEqual(@as(usize, 2), p.fills);
    try std.testing.expectEqual(Fill{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 50, .rgba = .{ 255, 0, 0, 255 } }, out[0]);
    try std.testing.expectEqual(Fill{ .x0 = 15, .y0 = 10, .x1 = 30, .y1 = 30, .rgba = .{ 0, 128, 0, 255 } }, out[1]);
    // A clip edge with a part of a pixel ends the list.
    quads[0].clip = .{ 0.5, 0, 100, 100 };
    try std.testing.expectEqual(@as(usize, 0), prefix(&quads, 64, 64, &out).quads);
}
