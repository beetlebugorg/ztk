//! A writer of the resource table of an APK (`resources.arsc`), for the
//! few resources of an app of ztk: the files of its icon. Android finds a
//! resource of the manifest, such as `android:icon="@mipmap/ic_launcher"`,
//! by its ID in this table, and the table gives the file for the density
//! and the version of Android of the device.
//!
//! The table has one package, 0x7f, with its types in order (the type
//! IDs start at 1) and the entries of each type in order, so the ID of a
//! resource is `0x7fTTEEEE`. Each value is the path of a file in the APK,
//! a string of the global string pool. The chunks, in the format of
//! `ResourceTypes.h` of the framework:
//!
//!   ResTable_header         the table, with one package
//!   ResStringPool           the paths of the files (UTF-8)
//!   ResTable_package        0x7f, its name, then:
//!     ResStringPool         the names of the types
//!     ResStringPool         the names of the entries (the keys)
//!     ResTable_typeSpec     for each type: the configurations that vary
//!     ResTable_type         for each type and each configuration: an
//!                           offset for each entry (or none), and the
//!                           entries with their values
//!
//! A configuration (`ResTable_config`) is 64 bytes, of which ztk sets the
//! density (0xfffe for any density) and the minimum version of Android.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;

/// `ACONFIGURATION_DENSITY_ANY`: a file for each density, such as an
/// adaptive icon.
pub const density_any: u16 = 0xfffe;

pub const Config = struct {
    density: u16 = 0,
    sdk: u16 = 0,

    fn eql(x: Config, y: Config) bool {
        return x.density == y.density and x.sdk == y.sdk;
    }
};

pub const Value = struct { config: Config, file: []const u8 };
pub const Entry = struct { name: []const u8, values: []const Value };
pub const Type = struct { name: []const u8, entries: []const Entry };

pub const package_id: u32 = 0x7f;

/// The ID of the entry `entry` of the type `type` (both from 0).
pub fn id(type_index: usize, entry: usize) u32 {
    return (package_id << 24) | (@as(u32, @intCast(type_index + 1)) << 16) | @as(u32, @intCast(entry));
}

const no_entry: u32 = 0xffffffff;
const config_size = 64;

fn put16(out: *std.ArrayList(u8), a: Allocator, v: u16) !void {
    try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u16, v)));
}
fn put32(out: *std.ArrayList(u8), a: Allocator, v: u32) !void {
    try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, v)));
}
fn set32(buf: []u8, at: usize, v: u32) void {
    std.mem.writeInt(u32, buf[at..][0..4], v, .little);
}

/// A length of a string of a UTF-8 pool: one byte under 0x80, else two.
fn putLen(out: *std.ArrayList(u8), a: Allocator, n: usize) !void {
    if (n < 0x80) return out.append(a, @intCast(n));
    try out.append(a, @intCast(0x80 | (n >> 8)));
    try out.append(a, @intCast(n & 0xff));
}

/// A string pool chunk of UTF-8 strings.
fn pool(out: *std.ArrayList(u8), a: Allocator, strings: []const []const u8) !void {
    const start = out.items.len;
    try put16(out, a, 0x0001);
    try put16(out, a, 28);
    try put32(out, a, 0);
    try put32(out, a, @intCast(strings.len));
    try put32(out, a, 0);
    // UTF8_FLAG.
    try put32(out, a, 0x100);
    try put32(out, a, @intCast(28 + 4 * strings.len));
    try put32(out, a, 0);
    const offsets = out.items.len;
    try out.appendNTimes(a, 0, 4 * strings.len);
    const data = out.items.len;
    for (strings, 0..) |s, i| {
        set32(out.items, offsets + 4 * i, @intCast(out.items.len - data));
        const chars = std.unicode.utf8CountCodepoints(s) catch s.len;
        try putLen(out, a, chars);
        try putLen(out, a, s.len);
        try out.appendSlice(a, s);
        try out.append(a, 0);
    }
    while ((out.items.len - start) % 4 != 0) try out.append(a, 0);
    set32(out.items, start + 4, @intCast(out.items.len - start));
}

fn indexOf(list: []const []const u8, s: []const u8) u32 {
    for (list, 0..) |x, i| if (std.mem.eql(u8, x, s)) return @intCast(i);
    unreachable;
}

/// The bytes of `resources.arsc` for the package `name` and its types.
pub fn write(gpa: Allocator, name: []const u8, types: []const Type) ![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();

    var files: std.ArrayList([]const u8) = .empty;
    var keys: std.ArrayList([]const u8) = .empty;
    var type_names: std.ArrayList([]const u8) = .empty;
    for (types) |t| {
        try type_names.append(a, t.name);
        for (t.entries) |e| {
            var have = false;
            for (keys.items) |k| have = have or std.mem.eql(u8, k, e.name);
            if (!have) try keys.append(a, e.name);
            for (e.values) |v| try files.append(a, v.file);
        }
    }

    var out: std.ArrayList(u8) = .empty;
    // ResTable_header.
    try put16(&out, a, 0x0002);
    try put16(&out, a, 12);
    try put32(&out, a, 0);
    try put32(&out, a, 1);
    try pool(&out, a, files.items);

    // ResTable_package.
    const pkg = out.items.len;
    try put16(&out, a, 0x0200);
    try put16(&out, a, 288);
    try put32(&out, a, 0);
    try put32(&out, a, package_id);
    var name16: [128]u16 = @splat(0);
    _ = std.unicode.utf8ToUtf16Le(name16[0..127], name) catch 0;
    for (name16) |c| try put16(&out, a, c);
    const type_strings_at = out.items.len;
    try put32(&out, a, 0);
    try put32(&out, a, @intCast(types.len));
    const key_strings_at = out.items.len;
    try put32(&out, a, 0);
    try put32(&out, a, @intCast(keys.items.len));
    try put32(&out, a, 0);
    set32(out.items, type_strings_at, @intCast(out.items.len - pkg));
    try pool(&out, a, type_names.items);
    set32(out.items, key_strings_at, @intCast(out.items.len - pkg));
    try pool(&out, a, keys.items);

    for (types, 0..) |t, ti| {
        // The configurations of the type, in the order of their first use.
        var configs: std.ArrayList(Config) = .empty;
        for (t.entries) |e| for (e.values) |v| {
            var have = false;
            for (configs.items) |c| have = have or c.eql(v.config);
            if (!have) try configs.append(a, v.config);
        };
        // ResTable_typeSpec: each entry varies with the density and the version.
        try put16(&out, a, 0x0202);
        try put16(&out, a, 16);
        try put32(&out, a, @intCast(16 + 4 * t.entries.len));
        try out.append(a, @intCast(ti + 1));
        try out.append(a, 0);
        try put16(&out, a, 0);
        try put32(&out, a, @intCast(t.entries.len));
        for (t.entries) |_| try put32(&out, a, 0x0100 | 0x0400);
        for (configs.items) |c| {
            const start = out.items.len;
            const header: u32 = 20 + config_size;
            try put16(&out, a, 0x0201);
            try put16(&out, a, @intCast(header));
            try put32(&out, a, 0);
            try out.append(a, @intCast(ti + 1));
            try out.append(a, 0);
            try put16(&out, a, 0);
            try put32(&out, a, @intCast(t.entries.len));
            try put32(&out, a, @intCast(header + 4 * t.entries.len));
            var cfg: [config_size]u8 = @splat(0);
            std.mem.writeInt(u32, cfg[0..4], config_size, .little);
            std.mem.writeInt(u16, cfg[14..16], c.density, .little);
            std.mem.writeInt(u16, cfg[24..26], c.sdk, .little);
            try out.appendSlice(a, &cfg);
            const offsets = out.items.len;
            try out.appendNTimes(a, 0xff, 4 * t.entries.len);
            const entries = out.items.len;
            for (t.entries, 0..) |e, ei| {
                const v = for (e.values) |x| {
                    if (x.config.eql(c)) break x;
                } else continue;
                set32(out.items, offsets + 4 * ei, @intCast(out.items.len - entries));
                // ResTable_entry, then Res_value of TYPE_STRING (3).
                try put16(&out, a, 8);
                try put16(&out, a, 0);
                try put32(&out, a, indexOf(keys.items, e.name));
                try put16(&out, a, 8);
                try out.append(a, 0);
                try out.append(a, 0x03);
                try put32(&out, a, indexOf(files.items, v.file));
            }
            set32(out.items, start + 4, @intCast(out.items.len - start));
        }
    }
    set32(out.items, pkg + 4, @intCast(out.items.len - pkg));
    set32(out.items, 4, @intCast(out.items.len));
    return gpa.dupe(u8, out.items);
}

const testing = std.testing;

test "arsc: the table of an icon, with its sizes and its chunks" {
    const a = testing.allocator;
    const b = try write(a, "org.ztk.demo", &.{.{ .name = "mipmap", .entries = &.{
        .{ .name = "ic_launcher", .values = &.{
            .{ .config = .{ .density = 160, .sdk = 4 }, .file = "res/mipmap-mdpi-v4/ic_launcher.png" },
            .{ .config = .{ .density = density_any, .sdk = 26 }, .file = "res/mipmap-anydpi-v26/ic_launcher.xml" },
        } },
        .{ .name = "ic_launcher_foreground", .values = &.{
            .{ .config = .{ .density = 160, .sdk = 4 }, .file = "res/mipmap-mdpi-v4/ic_launcher_foreground.png" },
        } },
    } }});
    defer a.free(b);
    try testing.expectEqual(@as(u16, 0x0002), std.mem.readInt(u16, b[0..2], .little));
    try testing.expectEqual(@as(u32, @intCast(b.len)), std.mem.readInt(u32, b[4..8], .little));
    try testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, b[8..12], .little));
    // The global pool has the three files, and the package follows it.
    try testing.expectEqual(@as(u32, 3), std.mem.readInt(u32, b[20..24], .little));
    const pool_size = std.mem.readInt(u32, b[16..20], .little);
    const pkg = 12 + pool_size;
    try testing.expectEqual(@as(u16, 0x0200), std.mem.readInt(u16, b[pkg..][0..2], .little));
    try testing.expectEqual(@as(u32, 0x7f), std.mem.readInt(u32, b[pkg + 8 ..][0..4], .little));
    try testing.expectEqual(@as(u32, @intCast(b.len - pkg)), std.mem.readInt(u32, b[pkg + 4 ..][0..4], .little));
    try testing.expectEqual(@as(u32, 0x7f010001), id(0, 1));
}
