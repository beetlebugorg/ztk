//! The binary XML of Android (AXML) for `AndroidManifest.xml` in an APK
//! (ztk#438). The system reads the manifest only in this form.
//!
//! The file is one chunk of the type RES_XML_TYPE with these chunks in
//! it, each one with a header of its type (u16), its header size (u16),
//! and its size (u32), all little endian:
//!
//! 1. The string pool (UTF-16): each name and each text of the file one
//!    time. The names of the attributes of the namespace `android` come
//!    first, in the order of the resource map.
//! 2. The resource map: the resource ID of each of those names. The
//!    system finds an attribute of `android` by this ID.
//! 3. The start of the namespace `android`, the elements in document
//!    order (a start chunk with the attributes, then the children, then
//!    an end chunk), and the end of the namespace.
//!
//! An attribute has a typed value: a string (its index in the pool),
//! a decimal or a hex integer, a boolean, or a reference to a resource
//! of the system. The attributes of an element go in the order of their
//! resource IDs, as aapt2 writes them, and an attribute with no ID
//! (`package`) goes last.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const Allocator = std.mem.Allocator;

pub const android_uri = "http://schemas.android.com/apk/res/android";

pub const Value = union(enum) {
    str: []const u8,
    int: u32,
    hex: u32,
    boolean: bool,
    /// A resource of the system, such as a theme.
    ref: u32,
};

pub const Attr = struct {
    /// True for an attribute of the namespace `android`.
    android: bool = true,
    name: []const u8,
    value: Value,
};

pub const Node = struct {
    name: []const u8,
    attrs: []const Attr = &.{},
    children: []const Node = &.{},
};

/// The resource IDs of the attributes of `android` that the manifest of
/// ztk uses: the public values of `android.R.attr`.
const attr_ids = std.StaticStringMap(u32).initComptime(.{
    .{ "theme", 0x01010000 },
    .{ "label", 0x01010001 },
    .{ "icon", 0x01010002 },
    .{ "drawable", 0x01010199 },
    .{ "roundIcon", 0x0101052c },
    .{ "name", 0x01010003 },
    .{ "hasCode", 0x0101000c },
    .{ "debuggable", 0x0101000f },
    .{ "exported", 0x01010010 },
    .{ "launchMode", 0x0101001d },
    .{ "screenOrientation", 0x0101001e },
    .{ "configChanges", 0x0101001f },
    .{ "value", 0x01010024 },
    .{ "mimeType", 0x01010026 },
    .{ "scheme", 0x01010027 },
    .{ "minSdkVersion", 0x0101020c },
    .{ "versionCode", 0x0101021b },
    .{ "versionName", 0x0101021c },
    .{ "targetSdkVersion", 0x01010270 },
    .{ "extractNativeLibs", 0x010104ea },
    .{ "foregroundServiceType", 0x01010599 },
});

pub const Error = error{ UnknownAttribute, InvalidUtf8 } || Allocator.Error;

const no_index: u32 = 0xffffffff;

const Pool = struct {
    strings: std.ArrayList([]const u8) = .empty,

    fn index(p: *Pool, a: Allocator, s: []const u8) !u32 {
        for (p.strings.items, 0..) |x, i| if (std.mem.eql(u8, x, s)) return @intCast(i);
        try p.strings.append(a, s);
        return @intCast(p.strings.items.len - 1);
    }
};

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

/// Adds the names of the attributes of `android` in the tree to the
/// list, each one time.
fn androidNames(a: Allocator, n: Node, list: *std.ArrayList([]const u8)) Error!void {
    for (n.attrs) |at| {
        if (!at.android) continue;
        if (attr_ids.get(at.name) == null) return error.UnknownAttribute;
        for (list.items) |x| {
            if (std.mem.eql(u8, x, at.name)) break;
        } else try list.append(a, at.name);
    }
    for (n.children) |c| try androidNames(a, c, list);
}

fn lessId(_: void, x: []const u8, y: []const u8) bool {
    return attr_ids.get(x).? < attr_ids.get(y).?;
}

fn attrLess(_: void, x: Attr, y: Attr) bool {
    const ix: u64 = if (x.android) attr_ids.get(x.name).? else 1 << 32;
    const iy: u64 = if (y.android) attr_ids.get(y.name).? else 1 << 32;
    return ix < iy;
}

/// Adds the other strings of the tree to the pool.
fn texts(a: Allocator, n: Node, p: *Pool) !void {
    _ = try p.index(a, n.name);
    for (n.attrs) |at| {
        _ = try p.index(a, at.name);
        if (at.value == .str) _ = try p.index(a, at.value.str);
    }
    for (n.children) |c| try texts(a, c, p);
}

fn element(a: Allocator, n: Node, p: *Pool, uri: u32, out: *std.ArrayList(u8), line: *u32) Error!void {
    const attrs = try a.dupe(Attr, n.attrs);
    defer a.free(attrs);
    sort.stable(Attr, attrs, {}, attrLess);
    line.* += 1;
    try put16(out, a, 0x0102);
    try put16(out, a, 0x10);
    try put32(out, a, @intCast(0x10 + 0x14 + 0x14 * attrs.len));
    try put32(out, a, line.*);
    try put32(out, a, no_index);
    try put32(out, a, no_index);
    try put32(out, a, try p.index(a, n.name));
    try put16(out, a, 0x14);
    try put16(out, a, 0x14);
    try put16(out, a, @intCast(attrs.len));
    try put16(out, a, 0);
    try put16(out, a, 0);
    try put16(out, a, 0);
    for (attrs) |at| {
        try put32(out, a, if (at.android) uri else no_index);
        try put32(out, a, try p.index(a, at.name));
        const raw: u32 = if (at.value == .str) try p.index(a, at.value.str) else no_index;
        try put32(out, a, raw);
        const ty: u8, const data: u32 = switch (at.value) {
            .str => .{ 0x03, raw },
            .int => |v| .{ 0x10, v },
            .hex => |v| .{ 0x11, v },
            .boolean => |v| .{ 0x12, if (v) 0xffffffff else 0 },
            .ref => |v| .{ 0x01, v },
        };
        try put16(out, a, 8);
        try out.append(a, 0);
        try out.append(a, ty);
        try put32(out, a, data);
    }
    for (n.children) |c| try element(a, c, p, uri, out, line);
    try put16(out, a, 0x0103);
    try put16(out, a, 0x10);
    try put32(out, a, 0x18);
    try put32(out, a, line.*);
    try put32(out, a, no_index);
    try put32(out, a, no_index);
    try put32(out, a, try p.index(a, n.name));
}

/// The binary XML of the tree `root`, in memory of `a`.
pub fn encode(a: Allocator, root: Node) Error![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const ar = arena_state.allocator();

    var names: std.ArrayList([]const u8) = .empty;
    try androidNames(ar, root, &names);
    sort.stable([]const u8, names.items, {}, lessId);
    var pool: Pool = .{};
    for (names.items) |n| _ = try pool.index(ar, n);
    const prefix = try pool.index(ar, "android");
    const uri = try pool.index(ar, android_uri);
    try texts(ar, root, &pool);

    var body: std.ArrayList(u8) = .empty;
    var line: u32 = 0;
    try put16(&body, ar, 0x0100);
    try put16(&body, ar, 0x10);
    try put32(&body, ar, 0x18);
    try put32(&body, ar, 1);
    try put32(&body, ar, no_index);
    try put32(&body, ar, prefix);
    try put32(&body, ar, uri);
    try element(ar, root, &pool, uri, &body, &line);
    try put16(&body, ar, 0x0101);
    try put16(&body, ar, 0x10);
    try put32(&body, ar, 0x18);
    try put32(&body, ar, line);
    try put32(&body, ar, no_index);
    try put32(&body, ar, prefix);
    try put32(&body, ar, uri);

    // The string pool. Each string: its length in UTF-16 units, the units,
    // and a zero unit.
    var data: std.ArrayList(u8) = .empty;
    var offsets: std.ArrayList(u32) = .empty;
    for (pool.strings.items) |s| {
        try offsets.append(ar, @intCast(data.items.len));
        const units = try std.unicode.utf8ToUtf16LeAlloc(ar, s);
        if (units.len > 0x7fff) {
            try put16(&data, ar, @intCast(0x8000 | (units.len >> 16)));
            try put16(&data, ar, @truncate(units.len));
        } else try put16(&data, ar, @intCast(units.len));
        for (units) |u| try put16(&data, ar, u);
        try put16(&data, ar, 0);
    }
    while (data.items.len % 4 != 0) try data.append(ar, 0);
    const count = pool.strings.items.len;
    const pool_header = 0x1c;
    const pool_size = pool_header + 4 * count + data.items.len;
    const map_size = 8 + 4 * names.items.len;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try put16(&out, a, 0x0003);
    try put16(&out, a, 8);
    try put32(&out, a, @intCast(8 + pool_size + map_size + body.items.len));
    try put16(&out, a, 0x0001);
    try put16(&out, a, pool_header);
    try put32(&out, a, @intCast(pool_size));
    try put32(&out, a, @intCast(count));
    try put32(&out, a, 0);
    try put32(&out, a, 0);
    try put32(&out, a, @intCast(pool_header + 4 * count));
    try put32(&out, a, 0);
    for (offsets.items) |o| try put32(&out, a, o);
    try out.appendSlice(a, data.items);
    try put16(&out, a, 0x0180);
    try put16(&out, a, 8);
    try put32(&out, a, @intCast(map_size));
    for (names.items) |n| try put32(&out, a, attr_ids.get(n).?);
    try out.appendSlice(a, body.items);
    return out.toOwnedSlice(a);
}

fn rd16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .little);
}

fn rd32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .little);
}

/// The text form of binary XML, for the tests: one line for each start
/// and end of an element, with the attributes as `name=value`.
pub fn dump(a: Allocator, b: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    if (rd16(b, 0) != 0x0003 or rd32(b, 4) != b.len) return error.BadXml;
    var strings: std.ArrayList([]const u8) = .empty;
    defer {
        for (strings.items) |s| a.free(s);
        strings.deinit(a);
    }
    var ids: []const u8 = &.{};
    var at: usize = 8;
    var depth: usize = 0;
    while (at < b.len) {
        const ty = rd16(b, at);
        const size = rd32(b, at + 4);
        const c = b[at .. at + size];
        switch (ty) {
            0x0001 => {
                const n = rd32(c, 8);
                const start = rd32(c, 20);
                for (0..n) |i| {
                    const o = start + rd32(c, 28 + 4 * i);
                    const len = rd16(c, o);
                    const units = try a.alloc(u16, len);
                    defer a.free(units);
                    for (units, 0..) |*u, k| u.* = rd16(c, o + 2 + 2 * k);
                    try strings.append(a, try std.unicode.utf16LeToUtf8Alloc(a, units));
                }
            },
            0x0180 => ids = c[8..],
            0x0102 => {
                for (0..depth) |_| try out.appendSlice(a, "  ");
                try out.print(a, "<{s}", .{strings.items[rd32(c, 20)]});
                const count = rd16(c, 28);
                for (0..count) |i| {
                    const o = 0x24 + 0x14 * i;
                    const name = rd32(c, o + 4);
                    const ns: []const u8 = if (rd32(c, o) == no_index) "" else "android:";
                    if (ns.len > 0) {
                        // The resource map gives the ID of the name.
                        if (4 * name + 4 > ids.len) return error.BadXml;
                        try out.print(a, " {s}{s}(0x{x:0>8})=", .{ ns, strings.items[name], rd32(ids, 4 * name) });
                    } else try out.print(a, " {s}=", .{strings.items[name]});
                    const data = rd32(c, o + 16);
                    switch (c[o + 15]) {
                        0x03 => try out.print(a, "\"{s}\"", .{strings.items[data]}),
                        0x10 => try out.print(a, "{d}", .{data}),
                        0x11 => try out.print(a, "0x{x}", .{data}),
                        0x12 => try out.appendSlice(a, if (data != 0) "true" else "false"),
                        0x01 => try out.print(a, "@0x{x:0>8}", .{data}),
                        else => return error.BadXml,
                    }
                }
                try out.appendSlice(a, ">\n");
                depth += 1;
            },
            0x0103 => depth -= 1,
            else => {},
        }
        at += size;
    }
    return out.toOwnedSlice(a);
}

test "apk xml: a manifest gives the elements, the attributes, and the IDs of the resource map" {
    const a = std.testing.allocator;
    const root: Node = .{ .name = "manifest", .attrs = &.{
        .{ .android = false, .name = "package", .value = .{ .str = "org.ztk.demo" } },
        .{ .name = "versionName", .value = .{ .str = "1.0" } },
        .{ .name = "versionCode", .value = .{ .int = 1 } },
    }, .children = &.{
        .{ .name = "uses-sdk", .attrs = &.{
            .{ .name = "targetSdkVersion", .value = .{ .int = 35 } },
            .{ .name = "minSdkVersion", .value = .{ .int = 29 } },
        } },
        .{ .name = "application", .attrs = &.{
            .{ .name = "label", .value = .{ .str = "Démo" } },
            .{ .name = "hasCode", .value = .{ .boolean = false } },
            .{ .name = "theme", .value = .{ .ref = 0x01030006 } },
        }, .children = &.{
            .{ .name = "activity", .attrs = &.{
                .{ .name = "name", .value = .{ .str = "android.app.NativeActivity" } },
                .{ .name = "configChanges", .value = .{ .hex = 0x1bb0 } },
            } },
        } },
    } };
    const bin = try encode(a, root);
    defer a.free(bin);
    try std.testing.expectEqual(@as(usize, 0), bin.len % 4);
    const text = try dump(a, bin);
    defer a.free(text);
    try std.testing.expectEqualStrings(
        \\<manifest android:versionCode(0x0101021b)=1 android:versionName(0x0101021c)="1.0" package="org.ztk.demo">
        \\  <uses-sdk android:minSdkVersion(0x0101020c)=29 android:targetSdkVersion(0x01010270)=35>
        \\  <application android:theme(0x01010000)=@0x01030006 android:label(0x01010001)="Démo" android:hasCode(0x0101000c)=false>
        \\    <activity android:name(0x01010003)="android.app.NativeActivity" android:configChanges(0x0101001f)=0x1bb0>
        \\
    , text);
    // An attribute with no ID in the table is an error.
    try std.testing.expectError(error.UnknownAttribute, encode(a, .{ .name = "x", .attrs = &.{.{ .name = "nosuch", .value = .{ .int = 1 } }} }));
}
