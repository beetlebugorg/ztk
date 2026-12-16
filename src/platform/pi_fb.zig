//! The framebuffer of the Raspberry Pi with no operating system
//! (ztcl#2440): a `Host` of `fbdev.zig` on the buffer that the mailbox
//! of the firmware allocates (`ztcl.pi.fb`). `open` gives one fake file,
//! `varInfo` and `fixInfo` fill the screen info from the answer of the
//! firmware as the ioctls of Linux do, and `map` gives the memory of the
//! buffer. `fbdev.zig` then checks the numbers and writes the changed
//! rows as it does for /dev/fb0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const fbdev = @import("fbdev.zig");

/// The answer of the firmware: the fields of `ztcl.pi.fb.Framebuffer`.
pub const Buffer = struct {
    base: usize,
    size: usize,
    width: u32,
    height: u32,
    pitch: u32,
    /// True for blue at the lowest address (XRGB8888).
    xrgb: bool,
};

/// The buffer of the host. One host serves one buffer.
pub var buffer: ?Buffer = null;

fn open(_: ?*anyopaque, _: []const u8) ?i32 {
    return if (buffer != null) 0 else null;
}

fn varInfo(_: ?*anyopaque, _: i32, out: *fbdev.VarInfo) bool {
    const b = buffer orelse return false;
    out.* = .{};
    out.xres = b.width;
    out.yres = b.height;
    out.xres_virtual = b.width;
    out.yres_virtual = b.height;
    out.bits_per_pixel = 32;
    const red: u32 = if (b.xrgb) 16 else 0;
    out.red = .{ .offset = red, .length = 8, .msb_right = 0 };
    out.green = .{ .offset = 8, .length = 8, .msb_right = 0 };
    out.blue = .{ .offset = 16 - red, .length = 8, .msb_right = 0 };
    return true;
}

fn fixInfo(_: ?*anyopaque, _: i32, out: *fbdev.FixInfo) bool {
    const b = buffer orelse return false;
    out.* = .{};
    out.line_length = b.pitch;
    out.smem_len = @intCast(b.size);
    return true;
}

fn map(_: ?*anyopaque, _: i32, len: usize) ?[]u8 {
    const b = buffer orelse return null;
    if (len > b.size) return null;
    const p: [*]u8 = @ptrFromInt(b.base);
    return p[0..len];
}

fn unmap(_: ?*anyopaque, _: []u8) void {}

fn close(_: ?*anyopaque, _: i32) void {}

pub const host: fbdev.Host = .{ .open = open, .varInfo = varInfo, .fixInfo = fixInfo, .map = map, .unmap = unmap, .close = close };

test "the screen info of a buffer of the firmware" {
    var mem: [64 * 4 * 2]u8 = undefined;
    buffer = .{ .base = @intFromPtr(&mem), .size = mem.len, .width = 64, .height = 2, .pitch = 64 * 4, .xrgb = true };
    defer buffer = null;
    const f = try fbdev.Fbdev.open(std.testing.allocator, "pi", .r0, &host);
    defer f.close();
    try std.testing.expectEqual(fbdev.Format.xrgb8888, f.format);
    try std.testing.expectEqual(@as(u32, 64), f.width);
    try std.testing.expectEqual(@as(u32, 256), f.stride);
}
