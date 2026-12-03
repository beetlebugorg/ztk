//! The cursors of ztk that Windows does not have (ztk#862): an open hand
//! for `grab` and a closed hand for `grabbing`. Windows has a pointing
//! hand (`IDC_HAND`) and no other hand, so with only the cursors of the
//! system `grab` looked like `pointer`, and `grabbing` like `move`.
//!
//! The art is ours, in `src/platform/cursors/`: the same files draw the
//! cursor sheet of the docs (`tools/sheets.tcl`). The reader of SVG of
//! ztk (`base/svg.zig`) draws a file at the size of the cursor of the
//! screen, 32 pixels at 100 % and 32 times the scale of the window above
//! that, with straight alpha. A 32-bit DIB of those pixels and a mask of
//! zeros make the cursor with `CreateIconIndirect`, as the icons of the
//! tray do, with the hot spot in the middle of the palm.
//!
//! A cursor is made at its first use for each shape and size, and kept
//! until the backend ends.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");
const svg = @import("../base/svg.zig");
const wintray = @import("wintray.zig");

pub const Hand = enum { grab, grabbing };

const art = [_][]const u8{ @embedFile("cursors/grab.svg"), @embedFile("cursors/grabbing.svg") };

/// The side of a file, in its units, and the hot spot of each hand in
/// those units from the corner of the viewBox, which starts at -2.
const units: f32 = 40;
const hot = [_][2]f32{ .{ 20, 22 }, .{ 20, 22 } };

/// The side in pixels of the cursor of a window with this scale: 32 at
/// 100 %, 48 at 150 %, and 64 at 200 %.
pub fn sizeFor(scale: f32) u32 {
    const s = if (std.math.isFinite(scale)) scale else 1;
    return @intFromFloat(std.math.clamp(@round(32 * s), 16, 256));
}

/// The pixels of a hand at a size, in straight RGBA, and its hot spot.
pub fn draw(gpa: std.mem.Allocator, hand: Hand, size: u32) !struct { width: u32, height: u32, pixels: []u8, hot: [2]u32 } {
    const img = try svg.decode(gpa, art[@intFromEnum(hand)], .{ .scale_to_width = size });
    const k = @as(f32, @floatFromInt(size)) / units;
    const h = hot[@intFromEnum(hand)];
    return .{
        .width = img.width,
        .height = img.height,
        .pixels = img.pixels,
        .hot = .{ @intFromFloat(@round(h[0] * k)), @intFromFloat(@round(h[1] * k)) },
    };
}

/// The cursors made so far.
pub const Cache = struct {
    const Entry = struct { hand: Hand, size: u32, cursor: w32.HCURSOR };
    list: std.ArrayListUnmanaged(Entry) = .empty,

    /// The cursor of a hand at a size, or null when Windows refuses it.
    pub fn get(c: *Cache, gpa: std.mem.Allocator, hand: Hand, size: u32) ?w32.HCURSOR {
        for (c.list.items) |e| if (e.hand == hand and e.size == size) return e.cursor;
        const d = draw(gpa, hand, size) catch return null;
        defer gpa.free(d.pixels);
        const icon = wintray.makeIconAt(.{ .width = d.width, .height = d.height, .pixels = d.pixels }, d.hot) orelse return null;
        const cur: w32.HCURSOR = @ptrCast(icon);
        c.list.append(gpa, .{ .hand = hand, .size = size, .cursor = cur }) catch {
            _ = w32.DestroyIcon(icon);
            return null;
        };
        return cur;
    }

    pub fn deinit(c: *Cache, gpa: std.mem.Allocator) void {
        for (c.list.items) |e| _ = w32.DestroyIcon(@ptrCast(e.cursor));
        c.list.deinit(gpa);
    }
};

const t = std.testing;

test "wincursor: the size of a cursor follows the scale" {
    try t.expectEqual(@as(u32, 32), sizeFor(1));
    try t.expectEqual(@as(u32, 48), sizeFor(1.5));
    try t.expectEqual(@as(u32, 64), sizeFor(2));
    try t.expectEqual(@as(u32, 16), sizeFor(0.1));
    try t.expectEqual(@as(u32, 32), sizeFor(std.math.nan(f32)));
}

test "wincursor: each hand draws at each size, with the hot spot inside the hand" {
    for ([_]Hand{ .grab, .grabbing }) |hand| for ([_]u32{ 32, 48, 64 }) |size| {
        const d = try draw(t.allocator, hand, size);
        defer t.allocator.free(d.pixels);
        try t.expectEqual(size, d.width);
        try t.expectEqual(size, d.height);
        // The hot spot is on the white of the palm, and a corner is clear.
        const o = (d.hot[1] * size + d.hot[0]) * 4;
        try t.expectEqual(@as(u8, 255), d.pixels[o + 3]);
        try t.expect(d.pixels[o] > 200);
        try t.expectEqual(@as(u8, 0), d.pixels[3]);
    };
}

test "wincursor: the two hands differ" {
    const a = try draw(t.allocator, .grab, 32);
    defer t.allocator.free(a.pixels);
    const b = try draw(t.allocator, .grabbing, 32);
    defer t.allocator.free(b.pixels);
    var diff: usize = 0;
    for (a.pixels, b.pixels) |x, y| diff += @intFromBool(x != y);
    try t.expect(diff > a.pixels.len / 20);
}
