//! The cursor themes of X11 (ztk#866): the files of the Xcursor format
//! that a desktop installs, such as /usr/share/icons/Adwaita/cursors/.
//!
//! The theme is a folder in one of the folders of the search path. Its
//! subfolder `cursors` has one file for each name of a shape, and its
//! file `index.theme` names the themes that it inherits, in the line
//! `Inherits=`. The lookup of a name tries the theme, then each theme it
//! inherits, depth first, up to a depth of 8, and at last the theme
//! `default`.
//!
//! A file starts with the magic `Xcur`, the size of its header, a
//! version, and the count of the entries of its table. Each entry has a
//! type, a subtype, and the position of its chunk. A chunk of an image
//! (type 0xfffd0002) has the nominal size as its subtype, and then the
//! width, the height, the hot spot, a delay, and the pixels: 32-bit words
//! of premultiplied ARGB, little-endian. The loader uses the first image
//! of the nominal size nearest to the size that it wants. An animated
//! cursor shows its first frame.
//!
//! Each number of a file is checked against its length, so a broken file
//! gives no cursor and the caller tries its next choice.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// An image of a file. `pixels` are premultiplied ARGB words in the
/// order of their bytes on a little-endian host: blue, green, red,
/// alpha. They point into the bytes of the file.
pub const Image = struct {
    width: u32,
    height: u32,
    hot: [2]u32,
    pixels: []const u8,
};

const image_type: u32 = 0xfffd0002;
/// The largest side of an image that the loader accepts.
const max_side: u32 = 1024;

/// The image of `bytes` whose nominal size is nearest to `size`, or null
/// for bytes that are no file of cursors.
pub fn pick(bytes: []const u8, size: u32) ?Image {
    if (bytes.len < 16 or !std.mem.eql(u8, bytes[0..4], "Xcur")) return null;
    const header = word(bytes, 4) orelse return null;
    const ntoc = word(bytes, 12) orelse return null;
    if (header < 16 or ntoc > 4096) return null;
    // The nominal size nearest to size, then the first chunk of it.
    var best: ?u32 = null;
    var i: u32 = 0;
    while (i < ntoc) : (i += 1) {
        const at = @as(usize, header) + @as(usize, i) * 12;
        const kind = word(bytes, at) orelse return null;
        const sub = word(bytes, at + 4) orelse return null;
        if (kind != image_type) continue;
        if (best == null or dist(sub, size) < dist(best.?, size)) best = sub;
    }
    const want = best orelse return null;
    i = 0;
    while (i < ntoc) : (i += 1) {
        const at = @as(usize, header) + @as(usize, i) * 12;
        if (word(bytes, at) != image_type or word(bytes, at + 4) != want) continue;
        const pos = word(bytes, at + 8) orelse return null;
        if (image(bytes, pos)) |img| return img;
    }
    return null;
}

fn image(bytes: []const u8, pos: u32) ?Image {
    const p: usize = pos;
    const len = word(bytes, p) orelse return null;
    if (word(bytes, p + 4) != image_type or len < 36) return null;
    const w = word(bytes, p + 16) orelse return null;
    const h = word(bytes, p + 20) orelse return null;
    const hx = word(bytes, p + 24) orelse return null;
    const hy = word(bytes, p + 28) orelse return null;
    if (w == 0 or h == 0 or w > max_side or h > max_side or hx >= w or hy >= h) return null;
    const start = p + len;
    const n = @as(usize, w) * h * 4;
    if (start > bytes.len or bytes.len - start < n) return null;
    return .{ .width = w, .height = h, .hot = .{ hx, hy }, .pixels = bytes[start..][0..n] };
}

fn word(bytes: []const u8, at: usize) ?u32 {
    if (at > bytes.len or bytes.len - at < 4) return null;
    return std.mem.readInt(u32, bytes[at..][0..4], .little);
}

fn dist(a: u32, b: u32) u32 {
    return if (a > b) a - b else b - a;
}

/// The names of the file of each shape, in the order of the enum
/// `plat.Cursor`: the CSS name first, then the names of the X cursor
/// font that older themes have.
pub const names = [_][]const []const u8{
    &.{ "default", "left_ptr" },
    &.{ "pointer", "hand2", "hand1", "pointing_hand" },
    &.{ "text", "xterm", "ibeam" },
    &.{ "wait", "watch" },
    &.{ "progress", "left_ptr_watch" },
    &.{ "crosshair", "cross", "tcross" },
    &.{ "move", "fleur", "all-scroll", "size_all" },
    &.{ "not-allowed", "crossed_circle", "forbidden" },
    &.{ "help", "question_arrow", "whats_this" },
    &.{ "grab", "openhand" },
    &.{ "grabbing", "closedhand" },
    &.{ "ew-resize", "sb_h_double_arrow", "size_hor" },
    &.{ "ns-resize", "sb_v_double_arrow", "size_ver" },
    &.{ "nwse-resize", "size_fdiag", "bd_double_arrow" },
    &.{ "nesw-resize", "size_bdiag", "fd_double_arrow" },
    // `none`: the X backend shows the arrow.
    &.{ "default", "left_ptr" },
};

/// Reads a whole file, or gives null. The caller frees the bytes.
pub const ReadFn = *const fn (gpa: std.mem.Allocator, path: []const u8) ?[]u8;

/// The settings of a lookup: the theme, the size in device pixels, and
/// the folders of the search path, apart by ':'.
pub const Theme = struct {
    name: []const u8,
    size: u32,
    path: []const u8,
};

/// The search path of libXcursor, with the home folder for "~".
pub fn defaultPath(buf: []u8, home: ?[]const u8) []const u8 {
    const h = home orelse return "/usr/share/icons:/usr/share/pixmaps";
    return std.fmt.bufPrint(buf, "{s}/.local/share/icons:{s}/.icons:/usr/share/icons:/usr/share/pixmaps", .{ h, h }) catch "/usr/share/icons:/usr/share/pixmaps";
}

/// The bytes of the file of the first name of `list` in the theme or in
/// a theme it inherits. The caller frees the bytes.
pub fn find(gpa: std.mem.Allocator, read: ReadFn, theme: Theme, list: []const []const u8) ?[]u8 {
    var seen: [16][]const u8 = undefined;
    var n_seen: usize = 0;
    if (search(gpa, read, theme.path, theme.name, list, 0, &seen, &n_seen)) |b| return b;
    if (!std.mem.eql(u8, theme.name, "default")) {
        if (search(gpa, read, theme.path, "default", list, 0, &seen, &n_seen)) |b| return b;
    }
    return null;
}

fn search(gpa: std.mem.Allocator, read: ReadFn, path: []const u8, name: []const u8, list: []const []const u8, depth: u8, seen: *[16][]const u8, n_seen: *usize) ?[]u8 {
    if (depth > 8 or name.len == 0 or std.mem.indexOfScalar(u8, name, '/') != null) return null;
    for (seen[0..n_seen.*]) |s| if (std.mem.eql(u8, s, name)) return null;
    if (n_seen.* < seen.len) {
        seen[n_seen.*] = name;
        n_seen.* += 1;
    }
    var buf: [4096]u8 = undefined;
    for (list) |file| {
        var dirs = std.mem.splitScalar(u8, path, ':');
        while (dirs.next()) |d| {
            if (d.len == 0) continue;
            const p = std.fmt.bufPrint(&buf, "{s}/{s}/cursors/{s}", .{ d, name, file }) catch continue;
            if (read(gpa, p)) |b| return b;
        }
    }
    // The themes that it inherits, from the first index.theme of the path.
    var dirs = std.mem.splitScalar(u8, path, ':');
    while (dirs.next()) |d| {
        if (d.len == 0) continue;
        const p = std.fmt.bufPrint(&buf, "{s}/{s}/index.theme", .{ d, name }) catch continue;
        const text = read(gpa, p) orelse continue;
        defer gpa.free(text);
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (!std.mem.startsWith(u8, line, "Inherits")) continue;
            const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            if (std.mem.trim(u8, line["Inherits".len..eq], " \t").len != 0) continue;
            var parents = std.mem.tokenizeAny(u8, line[eq + 1 ..], ",; \t");
            while (parents.next()) |parent| {
                if (search(gpa, read, path, parent, list, depth + 1, seen, n_seen)) |b| return b;
            }
        }
        break;
    }
    return null;
}

/// The value of `Xcursor.theme` or `Xcursor.size` in the text of the X
/// resources, or null.
pub fn resource(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (!std.mem.startsWith(u8, line, key)) continue;
        const rest = std.mem.trimStart(u8, line[key.len..], " \t");
        if (rest.len == 0 or rest[0] != ':') continue;
        const v = std.mem.trim(u8, rest[1..], " \t");
        if (v.len > 0) return v;
    }
    return null;
}

const t = std.testing;

/// A file of cursors with one image for each size of `sizes`, each of
/// side `size`, filled with the byte of its size.
fn testFile(gpa: std.mem.Allocator, sizes: []const u32) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const put = struct {
        fn f(o: *std.ArrayList(u8), a: std.mem.Allocator, v: u32) !void {
            var b: [4]u8 = undefined;
            std.mem.writeInt(u32, &b, v, .little);
            try o.appendSlice(a, &b);
        }
    }.f;
    try out.appendSlice(gpa, "Xcur");
    try put(&out, gpa, 16);
    try put(&out, gpa, 0x10000);
    try put(&out, gpa, @intCast(sizes.len));
    var pos: u32 = 16 + @as(u32, @intCast(sizes.len)) * 12;
    for (sizes) |s| {
        try put(&out, gpa, image_type);
        try put(&out, gpa, s);
        try put(&out, gpa, pos);
        pos += 36 + s * s * 4;
    }
    for (sizes) |s| {
        for ([_]u32{ 36, image_type, s, 1, s, s, s / 2, s / 3, 0 }) |v| try put(&out, gpa, v);
        try out.appendNTimes(gpa, @intCast(s), s * s * 4);
    }
    return out.toOwnedSlice(gpa);
}

test "xcursor: the image of the nearest nominal size" {
    const f = try testFile(t.allocator, &.{ 24, 32, 48 });
    defer t.allocator.free(f);
    const a = pick(f, 30).?;
    try t.expectEqual(@as(u32, 32), a.width);
    try t.expectEqual([2]u32{ 16, 10 }, a.hot);
    try t.expectEqual(@as(usize, 32 * 32 * 4), a.pixels.len);
    try t.expectEqual(@as(u8, 32), a.pixels[0]);
    try t.expectEqual(@as(u32, 48), pick(f, 96).?.width);
    try t.expectEqual(@as(u32, 24), pick(f, 1).?.width);
}

test "xcursor: a broken file gives no image" {
    const f = try testFile(t.allocator, &.{24});
    defer t.allocator.free(f);
    try t.expectEqual(@as(?Image, null), pick("Xcur", 24));
    // Cut in the pixels.
    try t.expectEqual(@as(?Image, null), pick(f[0 .. f.len - 1], 24));
    const g = try t.allocator.dupe(u8, f);
    defer t.allocator.free(g);
    // A hot spot out of the image: the chunk is at 28, its hot spot x at 24 in it.
    std.mem.writeInt(u32, g[28 + 24 ..][0..4], 24, .little);
    try t.expectEqual(@as(?Image, null), pick(g, 24));
    g[0] = 'Y';
    try t.expectEqual(@as(?Image, null), pick(g, 24));
}

/// The files of a made-up search path for the tests of `find`.
const fake = struct {
    const files = [_][2][]const u8{
        .{ "/a/mine/index.theme", "[Icon Theme]\nName=Mine\nInherits=base, other\n" },
        .{ "/a/mine/cursors/text", "MINE-TEXT" },
        .{ "/b/base/cursors/left_ptr", "BASE-PTR" },
        .{ "/b/other/cursors/hand2", "OTHER-HAND" },
        .{ "/b/default/index.theme", "Inherits=fallback\n" },
        .{ "/b/fallback/cursors/watch", "FALLBACK-WATCH" },
        .{ "/a/loop/index.theme", "Inherits=loop\n" },
    };
    fn read(gpa: std.mem.Allocator, path: []const u8) ?[]u8 {
        for (files) |f| if (std.mem.eql(u8, f[0], path)) return gpa.dupe(u8, f[1]) catch null;
        return null;
    }
};

test "xcursor: a name in the theme, in the themes it inherits, and in default" {
    const th: Theme = .{ .name = "mine", .size = 24, .path = "/a::/b" };
    const cases = [_][2][]const u8{
        .{ "text", "MINE-TEXT" },
        .{ "default", "BASE-PTR" },
        .{ "pointer", "OTHER-HAND" },
        .{ "wait", "FALLBACK-WATCH" },
    };
    const order = [_]usize{ 2, 0, 1, 3 };
    for (cases, order) |c, i| {
        const b = find(t.allocator, fake.read, th, names[i]) orelse return error.TestNotFound;
        defer t.allocator.free(b);
        try t.expectEqualStrings(c[1], b);
    }
    try t.expectEqual(@as(?[]u8, null), find(t.allocator, fake.read, th, names[9]));
    // A theme that inherits itself ends.
    try t.expectEqual(@as(?[]u8, null), find(t.allocator, fake.read, .{ .name = "loop", .size = 24, .path = "/a" }, names[0]));
    // A name with a slash is no theme.
    try t.expectEqual(@as(?[]u8, null), find(t.allocator, fake.read, .{ .name = "../b/base", .size = 24, .path = "/a" }, names[0]));
}

test "xcursor: the theme and the size in the X resources" {
    const text = "Xft.dpi:\t96\nXcursor.theme:\tAdwaita\nXcursor.size: 32\nXcursor.themeX: no\n";
    try t.expectEqualStrings("Adwaita", resource(text, "Xcursor.theme").?);
    try t.expectEqualStrings("32", resource(text, "Xcursor.size").?);
    try t.expectEqual(@as(?[]const u8, null), resource("Xft.dpi: 96\n", "Xcursor.theme"));
}
