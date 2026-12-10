//! The dma-buf formats of a compositor, from `zwp_linux_dmabuf_v1`.
//! Version 3 sends one `modifier` event for each pair of a DRM format and
//! a modifier. Version 4 sends a feedback object instead: a format table
//! in a shared memory file (16 bytes for each pair: the format, 4 bytes of
//! padding, and the modifier), the main device of the compositor, and
//! tranches. Each tranche has a target device, flags, and a list of
//! indexes into the table, and the first tranche is the preferred one.
//! `Formats` keeps the pairs of each tranche. Version 3 pairs go into one
//! tranche with no device. `modifiers` gives the modifiers of one format
//! in the first tranche that lists it, and `dump` writes the whole list
//! for a report.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Pair = struct { format: u32, modifier: u64 };

pub const Tranche = struct {
    /// The dev_t of the target device, or 0 for a version 3 list.
    device: u64 = 0,
    flags: u32 = 0,
    pairs: std.ArrayListUnmanaged(Pair) = .empty,
};

/// The modifier of linear memory.
pub const mod_linear: u64 = 0;
/// The modifier that means "the layout of the driver" (no explicit modifier).
pub const mod_invalid: u64 = 0x00ffffffffffffff;

pub const Formats = struct {
    gpa: std.mem.Allocator,
    /// The version of the bound global: 3 for events, 4 for a feedback.
    version: u32 = 0,
    /// The dev_t of the main device of the compositor (version 4).
    main_device: ?u64 = null,
    table: []Pair = &.{},
    tranches: std.ArrayListUnmanaged(Tranche) = .empty,
    /// The tranche of the feedback that is not done yet.
    pending: Tranche = .{},
    /// A `done` event came. A later table or device starts a new list.
    done: bool = false,

    pub fn init(gpa: std.mem.Allocator) Formats {
        return .{ .gpa = gpa };
    }

    pub fn deinit(f: *Formats) void {
        f.clear();
        f.tranches.deinit(f.gpa);
        f.gpa.free(f.table);
        f.table = &.{};
    }

    fn clear(f: *Formats) void {
        for (f.tranches.items) |*t| t.pairs.deinit(f.gpa);
        f.tranches.clearRetainingCapacity();
        f.pending.pairs.deinit(f.gpa);
        f.pending = .{};
        f.done = false;
    }

    fn startAgain(f: *Formats) void {
        if (f.done) f.clear();
    }

    /// The `modifier` event of version 3.
    pub fn addV3(f: *Formats, format: u32, hi: u32, lo: u32) !void {
        if (f.tranches.items.len == 0) try f.tranches.append(f.gpa, .{});
        try f.tranches.items[0].pairs.append(f.gpa, .{ .format = format, .modifier = @as(u64, hi) << 32 | lo });
    }

    /// The `format_table` event: the bytes of the mapped file.
    pub fn setTable(f: *Formats, bytes: []const u8) !void {
        f.startAgain();
        const n = bytes.len / 16;
        const t = try f.gpa.alloc(Pair, n);
        for (t, 0..) |*p, i| {
            const e = bytes[i * 16 ..][0..16];
            p.* = .{ .format = std.mem.readInt(u32, e[0..4], .little), .modifier = std.mem.readInt(u64, e[8..16], .little) };
        }
        f.gpa.free(f.table);
        f.table = t;
    }

    /// A dev_t from a `wl_array` of the feedback, or null when the size is wrong.
    pub fn devOf(arr: []const u8) ?u64 {
        if (arr.len != 8) return null;
        return std.mem.readInt(u64, arr[0..8], .little);
    }

    pub fn setMainDevice(f: *Formats, arr: []const u8) void {
        f.startAgain();
        f.main_device = devOf(arr);
    }

    pub fn trancheDevice(f: *Formats, arr: []const u8) void {
        f.pending.device = devOf(arr) orelse 0;
    }

    pub fn trancheFlags(f: *Formats, flags: u32) void {
        f.pending.flags = flags;
    }

    /// The `tranche_formats` event: 16-bit indexes into the table.
    pub fn trancheFormats(f: *Formats, arr: []const u8) !void {
        var i: usize = 0;
        while (i + 2 <= arr.len) : (i += 2) {
            const idx = std.mem.readInt(u16, arr[i..][0..2], .little);
            if (idx < f.table.len) try f.pending.pairs.append(f.gpa, f.table[idx]);
        }
    }

    pub fn trancheDone(f: *Formats) !void {
        try f.tranches.append(f.gpa, f.pending);
        f.pending = .{ .device = f.pending.device };
    }

    pub fn feedbackDone(f: *Formats) void {
        f.done = true;
    }

    /// The modifiers of FORMAT in the first tranche that lists it, in the
    /// order of the compositor, and the target device of that tranche.
    pub fn modifiers(f: *const Formats, format: u32, out: []u64) struct { mods: []u64, device: u64 } {
        for (f.tranches.items) |t| {
            var n: usize = 0;
            for (t.pairs.items) |p| if (p.format == format and n < out.len) {
                out[n] = p.modifier;
                n += 1;
            };
            if (n > 0) return .{ .mods = out[0..n], .device = t.device };
        }
        return .{ .mods = out[0..0], .device = 0 };
    }

    /// The device to render on: the target of the first tranche, else the main device.
    pub fn device(f: *const Formats) ?u64 {
        if (f.tranches.items.len > 0 and f.tranches.items[0].device != 0) return f.tranches.items[0].device;
        return f.main_device;
    }

    /// Writes the list: the main device, then each tranche with its
    /// formats in fourcc and their modifiers in hex.
    pub fn dump(f: *const Formats, w: *std.Io.Writer) !void {
        try w.print("zwp_linux_dmabuf_v1 version {d}", .{f.version});
        if (f.main_device) |d| try w.print(", main device {d}:{d}", .{ devMajor(d), devMinor(d) });
        try w.writeAll("\n");
        for (f.tranches.items, 0..) |t, ti| {
            try w.print("  tranche {d}: device {d}:{d}, flags {d}\n", .{ ti, devMajor(t.device), devMinor(t.device), t.flags });
            var done_formats: [64]u32 = undefined;
            var nf: usize = 0;
            for (t.pairs.items) |p| {
                if (std.mem.indexOfScalar(u32, done_formats[0..nf], p.format) != null) continue;
                if (nf < done_formats.len) {
                    done_formats[nf] = p.format;
                    nf += 1;
                }
                try w.print("    {s}", .{fourcc(p.format)});
                for (t.pairs.items) |q| if (q.format == p.format) try w.print(" {x}", .{q.modifier});
                try w.writeAll("\n");
            }
        }
    }
};

pub fn devMajor(d: u64) u32 {
    return @truncate(((d >> 32) & 0xfffff000) | ((d >> 8) & 0xfff));
}

pub fn devMinor(d: u64) u32 {
    return @truncate(((d >> 12) & 0xffffff00) | (d & 0xff));
}

pub fn fourcc(format: u32) [4]u8 {
    var s: [4]u8 = undefined;
    std.mem.writeInt(u32, &s, format, .little);
    for (&s) |*ch| if (ch.* < 0x20 or ch.* > 0x7e) {
        ch.* = '?';
    };
    return s;
}

const testing = std.testing;

fn devT(major: u32, minor: u32) u64 {
    const ma: u64 = major;
    const mi: u64 = minor;
    return ((ma & 0xfffff000) << 32) | ((ma & 0xfff) << 8) | ((mi & 0xffffff00) << 12) | (mi & 0xff);
}

test "dmabuf: a feedback with two tranches gives the modifiers of the first one" {
    var f = Formats.init(testing.allocator);
    defer f.deinit();
    var table: [3 * 16]u8 = @splat(0);
    const xb24: u32 = 0x34324258;
    const ar24: u32 = 0x34325241;
    const pairs = [_]Pair{ .{ .format = xb24, .modifier = 0x0300000000606010 }, .{ .format = xb24, .modifier = mod_invalid }, .{ .format = ar24, .modifier = 0 } };
    for (pairs, 0..) |p, i| {
        std.mem.writeInt(u32, table[i * 16 ..][0..4], p.format, .little);
        std.mem.writeInt(u64, table[i * 16 + 8 ..][0..8], p.modifier, .little);
    }
    try f.setTable(&table);
    var dev: [8]u8 = undefined;
    std.mem.writeInt(u64, &dev, devT(226, 128), .little);
    f.setMainDevice(&dev);
    f.trancheDevice(&dev);
    try f.trancheFormats(&[_]u8{ 0, 0, 1, 0 });
    try f.trancheDone();
    std.mem.writeInt(u64, &dev, devT(226, 129), .little);
    f.trancheDevice(&dev);
    try f.trancheFormats(&[_]u8{ 2, 0, 9, 0 });
    try f.trancheDone();
    f.feedbackDone();
    var out: [8]u64 = undefined;
    const r = f.modifiers(xb24, &out);
    try testing.expectEqualSlices(u64, &.{ 0x0300000000606010, mod_invalid }, r.mods);
    try testing.expectEqual(devT(226, 128), r.device);
    try testing.expectEqual(devT(226, 129), f.modifiers(ar24, &out).device);
    try testing.expectEqual(@as(u32, 226), devMajor(f.device().?));
    try testing.expectEqual(@as(u32, 128), devMinor(f.device().?));
    var buf: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try f.dump(&w);
    try testing.expect(std.mem.indexOf(u8, w.buffered(), "XB24 300000000606010 ffffffffffffff") != null);
    // A new table after done starts a new list.
    try f.setTable(&table);
    try testing.expectEqual(@as(usize, 0), f.tranches.items.len);
}

test "dmabuf: version 3 events form one tranche with no device" {
    var f = Formats.init(testing.allocator);
    defer f.deinit();
    try f.addV3(0x34324258, 0, 0);
    try f.addV3(0x34324258, 0x03000000, 0x00606010);
    var out: [8]u64 = undefined;
    const r = f.modifiers(0x34324258, &out);
    try testing.expectEqualSlices(u64, &.{ 0, 0x0300000000606010 }, r.mods);
    try testing.expectEqual(@as(?u64, null), f.device());
}
