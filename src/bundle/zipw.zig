//! A ZIP writer for an APK (ztk#438). `write` lays the entries out in
//! the order of the list: for each one a local file header, then its
//! bytes, stored or with raw deflate. The central directory and the end
//! record follow. The APK signer puts its block between the last entry
//! and the central directory, so `write` gives the offsets of both.
//!
//! An entry has an alignment of its data. The local header pads its
//! extra field to the alignment, in the form of the Android tool
//! zipalign: an extra field with the ID 0xD935, the alignment as two
//! bytes, and zeros. The system maps a stored native library of 16 KiB
//! alignment from the APK with no copy (`extractNativeLibs="false"`), and
//! it reads a stored file at an alignment of 4.
//!
//! Each entry has the time of 1980-01-01 00:00, so the bytes of an APK
//! depend only on the entries.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;

pub const Method = enum(u16) { store = 0, deflate = 8 };

pub const Entry = struct {
    name: []const u8,
    data: []const u8,
    method: Method = .deflate,
    /// The alignment of the data in the file, for a stored entry.
    alignment: u32 = 4,
};

pub const Zip = struct {
    bytes: []u8,
    /// The offset of the central directory: the end of the last entry.
    cd_offset: usize,
    /// The offset of the end record.
    eocd_offset: usize,
};

/// The ID of the extra field of alignment.
const align_id: u16 = 0xD935;
/// 1980-01-01 in the date form of DOS.
const dos_date: u16 = (0 << 9) | (1 << 5) | 1;

fn put16(out: *std.ArrayList(u8), a: Allocator, v: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .little);
    try out.appendSlice(a, &b);
}

fn put32(out: *std.ArrayList(u8), a: Allocator, v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try out.appendSlice(a, &b);
}

/// The raw deflate form of `data`.
pub fn deflate(a: Allocator, data: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = try .initCapacity(a, data.len / 2 + 64);
    defer out.deinit();
    const window = try a.alloc(u8, flate.max_window_len);
    defer a.free(window);
    var c = try flate.Compress.init(&out.writer, window, .raw, .default);
    try c.writer.writeAll(data);
    try c.finish();
    return a.dupe(u8, out.written());
}

/// The ZIP file of `entries`, in memory of `a`.
pub fn write(a: Allocator, entries: []const Entry) !Zip {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    var cd: std.ArrayList(u8) = .empty;
    defer cd.deinit(a);
    for (entries) |e| {
        const data = if (e.method == .deflate) try deflate(a, e.data) else e.data;
        defer if (e.method == .deflate) a.free(data);
        // A deflated entry that is no smaller is stored.
        const method: Method = if (e.method == .deflate and data.len >= e.data.len) .store else e.method;
        const body = if (method == .store) e.data else data;
        const crc = std.hash.Crc32.hash(e.data);
        const offset = out.items.len;
        var extra_len: usize = 0;
        if (method == .store and e.alignment > 1) {
            const start = offset + 30 + e.name.len + 6;
            extra_len = 6 + (e.alignment - start % e.alignment) % e.alignment;
        }
        const version: u16 = if (method == .deflate) 20 else 10;
        try put32(&out, a, 0x04034b50);
        try put16(&out, a, version);
        try put16(&out, a, 0);
        try put16(&out, a, @backingInt(method));
        try put16(&out, a, 0);
        try put16(&out, a, dos_date);
        try put32(&out, a, crc);
        try put32(&out, a, @intCast(body.len));
        try put32(&out, a, @intCast(e.data.len));
        try put16(&out, a, @intCast(e.name.len));
        try put16(&out, a, @intCast(extra_len));
        try out.appendSlice(a, e.name);
        if (extra_len > 0) {
            try put16(&out, a, align_id);
            try put16(&out, a, @intCast(extra_len - 4));
            try put16(&out, a, @intCast(e.alignment));
            try out.appendNTimes(a, 0, extra_len - 6);
        }
        try out.appendSlice(a, body);

        try put32(&cd, a, 0x02014b50);
        try put16(&cd, a, version);
        try put16(&cd, a, version);
        try put16(&cd, a, 0);
        try put16(&cd, a, @backingInt(method));
        try put16(&cd, a, 0);
        try put16(&cd, a, dos_date);
        try put32(&cd, a, crc);
        try put32(&cd, a, @intCast(body.len));
        try put32(&cd, a, @intCast(e.data.len));
        try put16(&cd, a, @intCast(e.name.len));
        try put16(&cd, a, 0);
        try put16(&cd, a, 0);
        try put16(&cd, a, 0);
        try put16(&cd, a, 0);
        try put32(&cd, a, 0);
        try put32(&cd, a, @intCast(offset));
        try cd.appendSlice(a, e.name);
    }
    const cd_offset = out.items.len;
    try out.appendSlice(a, cd.items);
    const eocd_offset = out.items.len;
    try put32(&out, a, 0x06054b50);
    try put16(&out, a, 0);
    try put16(&out, a, 0);
    try put16(&out, a, @intCast(entries.len));
    try put16(&out, a, @intCast(entries.len));
    try put32(&out, a, @intCast(cd.items.len));
    try put32(&out, a, @intCast(cd_offset));
    try put16(&out, a, 0);
    return .{ .bytes = try out.toOwnedSlice(a), .cd_offset = cd_offset, .eocd_offset = eocd_offset };
}

test "apk zip: the entries read back with the zip reader of std, and a stored entry is aligned" {
    const a = std.testing.allocator;
    var text_buf: [1200]u8 = undefined;
    for (&text_buf, 0..) |*c, i| c.* = "hello "[i % 6];
    const text: []const u8 = &text_buf;
    const z = try write(a, &.{
        .{ .name = "AndroidManifest.xml", .data = text },
        .{ .name = "lib/x86_64/libztk.so", .data = "\x7fELF....", .method = .store, .alignment = 16384 },
        .{ .name = "assets/a.txt", .data = "a", .method = .store },
    });
    defer a.free(z.bytes);
    // The data of the library starts at a multiple of 16 KiB.
    const at = std.mem.indexOf(u8, z.bytes, "\x7fELF").?;
    try std.testing.expectEqual(@as(usize, 0), at % 16384);
    try std.testing.expectEqual(@as(u32, 0x02014b50), std.mem.readInt(u32, z.bytes[z.cd_offset..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x06054b50), std.mem.readInt(u32, z.bytes[z.eocd_offset..][0..4], .little));

    // Each entry, through the reader of std.zip.
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "t.zip", .data = z.bytes });
    var file = try tmp.dir.openFile(io, "t.zip", .{});
    defer file.close(io);
    var read_buf: [512]u8 = undefined;
    var reader = file.reader(io, &read_buf);
    var iter = try std.zip.Iterator.init(&reader);
    const want = [_][2][]const u8{ .{ "AndroidManifest.xml", text }, .{ "lib/x86_64/libztk.so", "\x7fELF...." }, .{ "assets/a.txt", "a" } };
    var n: usize = 0;
    while (try iter.next()) |entry| : (n += 1) {
        var name_buf: [64]u8 = undefined;
        try std.testing.expectEqualStrings(want[n][0], try entry.getFilename(&reader, &name_buf, .{}));
        var buf: [2048]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        try entry.extractTo(&reader, &w);
        try std.testing.expectEqualStrings(want[n][1], w.buffered());
    }
    try std.testing.expectEqual(want.len, n);
    // The text of 1,200 bytes is deflated.
    try std.testing.expect(z.bytes.len < 16384 + 1200);
}
