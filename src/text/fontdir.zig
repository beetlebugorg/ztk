//! An index of the installed fonts of the system, for the built-in text
//! path. `readFaces` reads the faces of one font file: each face of a
//! collection (`ttcf`), or the one face of a single font. It keeps only
//! the faces that `ttf.Face.initIndex` reads, so a face with variation
//! tables is left out. For each face it reads the family
//! and the subfamily from the `name` table (the typographic names 16 and
//! 17 when the face has them, else the names 1 and 2), the weight class
//! and the italic bit of `OS/2`, or the style bits of `head` without
//! `OS/2`.
//!
//! `Index` keeps the faces of many files. A lookup lowers the case of the
//! family and finds the faces of that typographic family, or else the
//! faces with that name 1. `choose` gives the nearest face: a face with
//! the asked slant goes first, and then the face with the nearest weight.
//! On a tie of weight, a weight of 500 or more goes to the heavier face,
//! and a lighter weight goes to the lighter face.
//!
//! `Finder` is the hook between `Fonts` and the program. The program
//! reads the files and gives the bytes of a face. The library reads no
//! file.
//! The source is the OpenType specification (see docs/references/rendering.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ttf = @import("ttf.zig");
const seg = @import("ztcl").text;

/// True when a search for a face that has `cp` takes a face of outlines
/// before a face of color images (ztk#630): a sign such as U+25D0 keeps
/// the color of the text. A code point with Emoji_Presentation=Yes, such
/// as U+1F600, has the color form by default, so a color face can come
/// first for it.
pub fn outlineFirst(cp: u21) bool {
    return !seg.props(cp).epres;
}

/// A face that a `Finder` gives: an id that is the same for the same
/// face, the bytes of the file, the index of the face in a collection,
/// and the family name as the face has it. The bytes and the name stay
/// valid until the finder ends.
pub const Found = struct { id: u32, data: []const u8, index: u32, family: []const u8 };

pub const Finder = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The nearest face of a family, or null when the system has no
        /// font of that family.
        find: *const fn (ctx: *anyopaque, family: []const u8, weight: u16, italic: bool) ?Found,
        /// The family names, sorted. The list stays valid until the finder ends.
        families: *const fn (ctx: *anyopaque) []const []const u8,
        /// A face that has a glyph for `cp`, for a code point that no face
        /// of the text has, or null. With `color`, only a face whose glyph
        /// can be a color image.
        cover: ?*const fn (ctx: *anyopaque, cp: u21, color: bool) ?Found = null,
    };

    pub fn cover(f: Finder, cp: u21, color: bool) ?Found {
        const c = f.vtable.cover orelse return null;
        return c(f.ctx, cp, color);
    }

    pub fn find(f: Finder, family: []const u8, weight: u16, italic: bool) ?Found {
        return f.vtable.find(f.ctx, family, weight, italic);
    }
    pub fn families(f: Finder) []const []const u8 {
        return f.vtable.families(f.ctx);
    }
};

/// The longest name in bytes. A longer name is cut.
pub const max_name = 64;

/// One face of a font file.
pub const Info = struct {
    index: u32,
    weight: u16,
    italic: bool,
    family_buf: [max_name]u8 = undefined,
    family_len: u8 = 0,
    /// The name 1, when it differs from the typographic family.
    legacy_buf: [max_name]u8 = undefined,
    legacy_len: u8 = 0,

    pub fn family(i: *const Info) []const u8 {
        return i.family_buf[0..i.family_len];
    }
    pub fn legacy(i: *const Info) []const u8 {
        return i.legacy_buf[0..i.legacy_len];
    }
};

fn be16(d: []const u8, o: usize) ?u16 {
    if (o > d.len or d.len - o < 2) return null;
    return std.mem.readInt(u16, d[o..][0..2], .big);
}

fn be32(d: []const u8, o: usize) ?u32 {
    if (o > d.len or d.len - o < 4) return null;
    return std.mem.readInt(u32, d[o..][0..4], .big);
}

/// The table `tag` of the font with its table directory at `dir`.
fn table(data: []const u8, dir: usize, tag: *const [4]u8) ?[]const u8 {
    const n = be16(data, dir + 4) orelse return null;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const rec = dir + 12 + i * 16;
        if (rec + 16 > data.len) return null;
        if (!std.mem.eql(u8, data[rec..][0..4], tag)) continue;
        const off = be32(data, rec + 8) orelse return null;
        const len = be32(data, rec + 12) orelse return null;
        if (@as(u64, off) + len > data.len) return null;
        return data[off..][0..len];
    }
    return null;
}

/// The number of faces of a font file: the count of a collection, or 1.
pub fn faceCount(data: []const u8) u32 {
    if ((be32(data, 0) orelse return 0) == 0x74746366) return @min(be32(data, 8) orelse 0, 256);
    return 1;
}

/// Reads the faces of a font file into `out` and gives their count.
pub fn readFaces(data: []const u8, out: []Info) usize {
    var n: usize = 0;
    const count = faceCount(data);
    var k: u32 = 0;
    while (k < count and n < out.len) : (k += 1) {
        _ = ttf.Face.initIndex(data, k) catch continue;
        const dir: usize = if ((be32(data, 0) orelse 0) == 0x74746366) (be32(data, 12 + @as(usize, k) * 4) orelse continue) else 0;
        if (readFace(data, dir, k, &out[n])) n += 1;
    }
    return n;
}

fn readFace(data: []const u8, dir: usize, index: u32, out: *Info) bool {
    out.* = .{ .index = index, .weight = 400, .italic = false };
    const names = table(data, dir, "name") orelse return false;
    if (!readName(names, 16, &out.family_buf, &out.family_len)) {
        if (!readName(names, 1, &out.family_buf, &out.family_len)) return false;
    } else {
        var buf: [max_name]u8 = undefined;
        var len: u8 = 0;
        if (readName(names, 1, &buf, &len) and !std.ascii.eqlIgnoreCase(buf[0..len], out.family())) {
            out.legacy_buf = buf;
            out.legacy_len = len;
        }
    }
    if (out.family_len == 0) return false;
    if (table(data, dir, "OS/2")) |os2| {
        var w = be16(os2, 4) orelse 400;
        // Some old fonts give the weight class as 1 to 9.
        if (w >= 1 and w <= 9) w *= 100;
        out.weight = std.math.clamp(w, 1, 1000);
        const sel = be16(os2, 62) orelse 0;
        out.italic = sel & 0x0201 != 0; // ITALIC or OBLIQUE
    } else if (table(data, dir, "head")) |head| {
        const style = be16(head, 44) orelse 0;
        if (style & 1 != 0) out.weight = 700;
        out.italic = style & 2 != 0;
    }
    return true;
}

/// Reads the name `id` of a `name` table into `buf` as UTF-8: the
/// Windows name in US English, else the first Windows or Unicode name,
/// else a Macintosh name in Roman. False when the table has none.
fn readName(n: []const u8, id: u16, buf: *[max_name]u8, len: *u8) bool {
    const count = be16(n, 2) orelse return false;
    const str_off = be16(n, 4) orelse return false;
    var best: ?[]const u8 = null;
    var best_score: u8 = 0;
    var utf16 = false;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const rec = 6 + i * 12;
        const platform = be16(n, rec) orelse return false;
        const encoding = be16(n, rec + 2) orelse return false;
        const lang = be16(n, rec + 4) orelse return false;
        if ((be16(n, rec + 6) orelse return false) != id) continue;
        const l = be16(n, rec + 8) orelse return false;
        const off = @as(usize, str_off) + (be16(n, rec + 10) orelse return false);
        if (off + l > n.len) continue;
        const score: u8 = if (platform == 3 and lang == 0x0409) 4 else if (platform == 3 and (encoding == 1 or encoding == 10)) 3 else if (platform == 0) 2 else if (platform == 1 and encoding == 0) 1 else 0;
        if (score > best_score) {
            best_score = score;
            best = n[off..][0..l];
            utf16 = platform != 1;
        }
    }
    const s = best orelse return false;
    var out: usize = 0;
    if (utf16) {
        var j: usize = 0;
        while (j + 1 < s.len) : (j += 2) {
            var cp: u21 = std.mem.readInt(u16, s[j..][0..2], .big);
            if (cp >= 0xd800 and cp < 0xdc00 and j + 3 < s.len) {
                const lo = std.mem.readInt(u16, s[j + 2 ..][0..2], .big);
                if (lo >= 0xdc00 and lo < 0xe000) {
                    cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
                    j += 2;
                }
            }
            if (cp >= 0xd800 and cp < 0xe000) cp = 0xfffd;
            var tmp: [4]u8 = undefined;
            const k = std.unicode.utf8Encode(cp, &tmp) catch continue;
            if (out + k > buf.len) break;
            @memcpy(buf[out..][0..k], tmp[0..k]);
            out += k;
        }
    } else {
        // Macintosh Roman: keep the ASCII bytes.
        for (s) |c| {
            if (out == buf.len) break;
            buf[out] = if (c < 0x80) c else '?';
            out += 1;
        }
    }
    const t = std.mem.trim(u8, buf[0..out], " ");
    std.mem.copyForwards(u8, buf, t);
    len.* = @intCast(t.len);
    return t.len > 0;
}

/// One face of the index.
pub const Entry = struct {
    family: []const u8,
    legacy: []const u8,
    weight: u16,
    italic: bool,
    /// The number of the file, from the caller of `add`.
    file: u32,
    index: u32,
};

/// The nearest face to a weight and a slant in `entries`, as an index
/// into `ids`.
pub fn choose(entries: []const Entry, ids: []const u32, weight: u16, italic: bool) ?u32 {
    var best: ?u32 = null;
    var best_cost: u32 = std.math.maxInt(u32);
    for (ids) |id| {
        const e = entries[id];
        const d: u32 = @abs(@as(i32, e.weight) - @as(i32, weight));
        // A tie goes to the heavier face for a weight of 500 or more.
        const side: u32 = if ((e.weight > weight) == (weight >= 500)) 0 else 1;
        const cost = (if (e.italic != italic) @as(u32, 1 << 20) else 0) + d * 2 + side;
        if (cost < best_cost) {
            best_cost = cost;
            best = id;
        }
    }
    return best;
}

pub const Index = struct {
    arena: std.heap.ArenaAllocator,
    entries: std.ArrayListUnmanaged(Entry) = .empty,
    /// The faces of each typographic family, by the family in lower case.
    by_family: std.StringHashMapUnmanaged(std.ArrayListUnmanaged(u32)) = .empty,
    /// The faces of each name 1 that differs from the family.
    by_legacy: std.StringHashMapUnmanaged(std.ArrayListUnmanaged(u32)) = .empty,
    /// The sorted family names, after `finish`.
    names: []const []const u8 = &.{},

    pub fn init(gpa: std.mem.Allocator) Index {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(ix: *Index) void {
        ix.arena.deinit();
    }

    /// Adds a face of the file number `file`. A face with the same
    /// family, weight, and slant as an earlier face is left out.
    pub fn add(ix: *Index, file: u32, info: *const Info) !void {
        const a = ix.arena.allocator();
        var low: [max_name]u8 = undefined;
        const key = std.ascii.lowerString(&low, info.family());
        if (ix.by_family.get(key)) |list| for (list.items) |id| {
            const e = ix.entries.items[id];
            if (e.weight == info.weight and e.italic == info.italic and std.mem.eql(u8, e.legacy, info.legacy())) return;
        };
        const id: u32 = @intCast(ix.entries.items.len);
        const e: Entry = .{ .family = try a.dupe(u8, info.family()), .legacy = try a.dupe(u8, info.legacy()), .weight = info.weight, .italic = info.italic, .file = file, .index = info.index };
        try ix.entries.append(a, e);
        try put(a, &ix.by_family, key, id);
        if (e.legacy.len > 0) try put(a, &ix.by_legacy, std.ascii.lowerString(&low, e.legacy), id);
    }

    fn put(a: std.mem.Allocator, map: *std.StringHashMapUnmanaged(std.ArrayListUnmanaged(u32)), key: []const u8, id: u32) !void {
        const gop = try map.getOrPut(a, key);
        if (!gop.found_existing) {
            gop.key_ptr.* = try a.dupe(u8, key);
            gop.value_ptr.* = .empty;
        }
        try gop.value_ptr.append(a, id);
    }

    /// Makes the sorted list of the family names.
    pub fn finish(ix: *Index) !void {
        const a = ix.arena.allocator();
        var list: std.ArrayListUnmanaged([]const u8) = .empty;
        var it = ix.by_family.valueIterator();
        while (it.next()) |ids| try list.append(a, ix.entries.items[ids.items[0]].family);
        sort.stable([]const u8, list.items, {}, lessName);
        ix.names = list.items;
    }

    fn lessName(_: void, x: []const u8, y: []const u8) bool {
        return std.mem.lessThan(u8, x, y);
    }

    /// The nearest face of a family, or null.
    pub fn lookup(ix: *const Index, family: []const u8, weight: u16, italic: bool) ?*const Entry {
        if (family.len == 0 or family.len > max_name) return null;
        var low: [max_name]u8 = undefined;
        const key = std.ascii.lowerString(&low, family);
        const ids = if (ix.by_family.get(key)) |l| l.items else if (ix.by_legacy.get(key)) |l| l.items else return null;
        const id = choose(ix.entries.items, ids, weight, italic) orelse return null;
        return &ix.entries.items[id];
    }
};

const regular = @embedFile("inter_regular");
const bold = @embedFile("inter_bold");
const mono = @embedFile("mono_regular");

/// A collection of two fonts: the bytes of each font after a header,
/// with the offsets of its tables moved.
fn testCollection(gpa: std.mem.Allocator, a: []const u8, b: []const u8) ![]u8 {
    const head = 12 + 2 * 4;
    const pad_a = std.mem.alignForward(usize, a.len, 4);
    const out = try gpa.alloc(u8, head + pad_a + b.len);
    @memset(out, 0);
    @memcpy(out[0..4], "ttcf");
    std.mem.writeInt(u32, out[4..8], 0x00010000, .big);
    std.mem.writeInt(u32, out[8..12], 2, .big);
    const offs = [_]usize{ head, head + pad_a };
    for ([_][]const u8{ a, b }, offs, 0..) |font, off, k| {
        std.mem.writeInt(u32, out[12 + k * 4 ..][0..4], @intCast(off), .big);
        @memcpy(out[off..][0..font.len], font);
        const n = std.mem.readInt(u16, font[4..6], .big);
        for (0..n) |i| {
            const p = off + 12 + i * 16 + 8;
            const t = std.mem.readInt(u32, out[p..][0..4], .big);
            std.mem.writeInt(u32, out[p..][0..4], t + @as(u32, @intCast(off)), .big);
        }
    }
    return out;
}

test "fontdir: the names, the weight, and the slant of a face" {
    var infos: [4]Info = undefined;
    try std.testing.expectEqual(@as(usize, 1), readFaces(regular, &infos));
    try std.testing.expectEqualStrings("Inter", infos[0].family());
    try std.testing.expectEqual(@as(u16, 400), infos[0].weight);
    try std.testing.expect(!infos[0].italic);
    try std.testing.expectEqual(@as(usize, 1), readFaces(bold, &infos));
    try std.testing.expectEqualStrings("Inter", infos[0].family());
    try std.testing.expectEqual(@as(u16, 700), infos[0].weight);
    try std.testing.expectEqual(@as(usize, 1), readFaces(mono, &infos));
    try std.testing.expectEqualStrings("JetBrains Mono", infos[0].family());
}

test "fontdir: the faces of a collection, and a cut file" {
    const gpa = std.testing.allocator;
    const ttc = try testCollection(gpa, mono, bold);
    defer gpa.free(ttc);
    var infos: [4]Info = undefined;
    try std.testing.expectEqual(@as(usize, 2), readFaces(ttc, &infos));
    try std.testing.expectEqualStrings("JetBrains Mono", infos[0].family());
    try std.testing.expectEqual(@as(u32, 1), infos[1].index);
    try std.testing.expectEqualStrings("Inter", infos[1].family());
    try std.testing.expectEqual(@as(u16, 700), infos[1].weight);
    _ = try ttf.Face.initIndex(ttc, 1);
    // A cut file, and a file with no outlines, give no face.
    try std.testing.expectEqual(@as(usize, 0), readFaces(regular[0..4096], &infos));
    var otto = try gpa.dupe(u8, regular);
    defer gpa.free(otto);
    @memcpy(otto[0..4], "OTTO");
    const glyf = std.mem.indexOf(u8, otto[0..512], "glyf").?;
    @memcpy(otto[glyf..][0..4], "none");
    try std.testing.expectEqual(@as(usize, 0), readFaces(otto, &infos));
}

test "fontdir: the nearest face of a family" {
    var ix = Index.init(std.testing.allocator);
    defer ix.deinit();
    const faces = [_]struct { w: u16, i: bool, legacy: []const u8 }{
        .{ .w = 400, .i = false, .legacy = "" },
        .{ .w = 700, .i = false, .legacy = "" },
        .{ .w = 400, .i = true, .legacy = "" },
        .{ .w = 900, .i = false, .legacy = "Test Sans Black" },
        .{ .w = 300, .i = false, .legacy = "Test Sans Light" },
    };
    for (faces, 0..) |f, k| {
        var info: Info = .{ .index = 0, .weight = f.w, .italic = f.i };
        @memcpy(info.family_buf[0..9], "Test Sans");
        info.family_len = 9;
        @memcpy(info.legacy_buf[0..f.legacy.len], f.legacy);
        info.legacy_len = @intCast(f.legacy.len);
        try ix.add(@intCast(k), &info);
        // The same face again is left out.
        try ix.add(99, &info);
    }
    try ix.finish();
    try std.testing.expectEqual(@as(usize, 5), ix.entries.items.len);
    try std.testing.expectEqual(@as(usize, 1), ix.names.len);
    try std.testing.expectEqual(@as(u32, 0), ix.lookup("test sans", 400, false).?.file);
    try std.testing.expectEqual(@as(u32, 1), ix.lookup("TEST SANS", 700, false).?.file);
    try std.testing.expectEqual(@as(u32, 1), ix.lookup("Test Sans", 600, false).?.file);
    try std.testing.expectEqual(@as(u32, 2), ix.lookup("Test Sans", 700, true).?.file);
    try std.testing.expectEqual(@as(u32, 3), ix.lookup("Test Sans", 850, false).?.file);
    // 350 is between 300 and 400: the lighter face.
    try std.testing.expectEqual(@as(u32, 4), ix.lookup("Test Sans", 350, false).?.file);
    // 540 is between 400 and 700 with 400 nearer.
    try std.testing.expectEqual(@as(u32, 0), ix.lookup("Test Sans", 540, false).?.file);
    // The name 1 of a face finds the faces with that name.
    try std.testing.expectEqual(@as(u32, 3), ix.lookup("Test Sans Black", 400, false).?.file);
    try std.testing.expect(ix.lookup("Other", 400, false) == null);
}

test "fontdir: the tie of two weights" {
    const entries = [_]Entry{
        .{ .family = "A", .legacy = "", .weight = 300, .italic = false, .file = 0, .index = 0 },
        .{ .family = "A", .legacy = "", .weight = 500, .italic = false, .file = 1, .index = 0 },
        .{ .family = "A", .legacy = "", .weight = 600, .italic = false, .file = 2, .index = 0 },
    };
    try std.testing.expectEqual(@as(u32, 0), choose(&entries, &.{ 0, 1 }, 400, false).?);
    try std.testing.expectEqual(@as(u32, 2), choose(&entries, &.{ 1, 2 }, 550, false).?);
}
