//! Tests of glyphs with bad data in a font file from outside: a `glyf`
//! outline, a CFF charstring, and the color images of `CBDT` and `sbix`.
//! Each one draws nothing, the atlas keeps the empty image, and the rest
//! of the frame draws. The error of the allocator still goes up.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const png = @import("../base/png.zig");
const atlas_mod = @import("../text/atlas.zig");
const color = @import("../text/color.zig");
const font_mod = @import("../text/font.zig");
const ttf = @import("../text/ttf.zig");
const Kind = @import("../scene.zig").Kind;
const testing_h = @import("../testing.zig");
const t = std.testing;

const plain = @embedFile("cff-plain.otf");
const inter = @embedFile("inter_regular");

/// The place of a table in a font file.
fn tableAt(d: []const u8, tag: *const [4]u8) usize {
    var at: usize = 12;
    while (!std.mem.eql(u8, d[at..][0..4], tag)) at += 16;
    return std.mem.readInt(u32, d[at + 8 ..][0..4], .big);
}

/// The record of a table in the directory of a font file.
fn record(d: []const u8, tag: *const [4]u8) usize {
    var at: usize = 12;
    while (!std.mem.eql(u8, d[at..][0..4], tag)) at += 16;
    return at;
}

/// A copy of a font whose glyph "A" has bad data.
fn badA(data: []const u8) ![]u8 {
    const d = try t.allocator.dupe(u8, data);
    const f = try ttf.Face.init(d);
    const g = f.glyphIndex('A');
    if (f.cff) |c| {
        // endchar with the 4 arguments of an accented character.
        const code = try c.chars.get(g);
        const at = @intFromPtr(code.ptr) - @intFromPtr(d.ptr);
        @memcpy(d[at..][0..5], &[_]u8{ 139, 139, 139, 139, 14 });
    } else {
        const long = d[tableAt(d, "head") + 51] == 1;
        const loca = tableAt(d, "loca");
        const off: usize = if (long) std.mem.readInt(u32, d[loca + 4 * @as(usize, g) ..][0..4], .big) else 2 * @as(usize, std.mem.readInt(u16, d[loca + 2 * @as(usize, g) ..][0..2], .big));
        // More contours than the glyph has bytes.
        @memcpy(d[tableAt(d, "glyf") + off ..][0..2], "\x7f\xff");
    }
    return d;
}

/// A copy of Inter whose "A" says that it has more contours than bytes.
fn badOutline() ![]u8 {
    const d = try t.allocator.dupe(u8, inter);
    errdefer t.allocator.free(d);
    const g: usize = (try ttf.Face.init(d)).glyphIndex('A');
    const loca = tableAt(d, "loca");
    const long = d[tableAt(d, "head") + 51] == 1;
    const off: usize = if (long)
        std.mem.readInt(u32, d[loca + 4 * g ..][0..4], .big)
    else
        2 * @as(usize, std.mem.readInt(u16, d[loca + 2 * g ..][0..2], .big));
    d[tableAt(d, "glyf") + off ..][0..2].* = .{ 0x7f, 0xff };
    return d;
}

/// A copy of Inter with an `sbix` table at its end, in the place of the
/// record of GSUB. "A" has the image `file`, and no other glyph has one.
fn withImage(file: []const u8) ![]u8 {
    const a = t.allocator;
    const face = try ttf.Face.init(inter);
    const g: usize = face.glyphIndex('A');
    const count: usize = face.glyph_count;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try out.appendSlice(a, inter);
    while (out.items.len % 4 != 0) try out.append(a, 0);
    const table_at = out.items.len;
    var word: [4]u8 = undefined;
    // The version and the flags, one strike at byte 12, 16 pixels at 72 ppi.
    for ([_]u32{ 0x00010001, 1, 12, 0x00100048 }) |v| {
        std.mem.writeInt(u32, &word, v, .big);
        try out.appendSlice(a, &word);
    }
    const first = 4 + 4 * (count + 1);
    for (0..count + 1) |i| {
        std.mem.writeInt(u32, &word, @intCast(if (i > g) first + 8 + file.len else first), .big);
        try out.appendSlice(a, &word);
    }
    try out.appendSlice(a, &.{ 0, 0, 0, 0 });
    try out.appendSlice(a, "png ");
    try out.appendSlice(a, file);
    const r = record(out.items, "GSUB");
    out.items[r..][0..4].* = "sbix".*;
    std.mem.writeInt(u32, out.items[r + 8 ..][0..4], @intCast(table_at), .big);
    std.mem.writeInt(u32, out.items[r + 12 ..][0..4], @intCast(out.items.len - table_at), .big);
    return out.toOwnedSlice(a);
}

test "a glyph with bad data draws nothing, and the rest of the frame draws" {
    for ([_][]const u8{ plain, inter }) |data| {
        const d = try badA(data);
        defer t.allocator.free(d);
        const face = try ttf.Face.init(d);
        try t.expectError(error.BadFont, face.outline(t.allocator, face.glyphIndex('A')));
        // The atlas keeps the empty image, and passes on the error of the
        // allocator with no image kept.
        var fonts = try font_mod.Fonts.init(t.allocator);
        defer fonts.deinit();
        const fam = try fonts.addFile(try t.allocator.dupe(u8, d), "Bad", null, null);
        const f = try fonts.get(.{ .family = fam, .size = 20 }, 1);
        var atlas = atlas_mod.Atlas.init(t.allocator);
        defer atlas.deinit();
        {
            var none = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = 0 });
            var small = atlas_mod.Atlas.init(none.allocator());
            defer small.deinit();
            try t.expectError(error.OutOfMemory, small.get(f, f.glyph('B'), 0));
            try t.expectEqual(@as(usize, 0), small.map.count());
        }
        try t.expectEqual(@as(f32, 0), (try atlas.get(f, f.glyph('A'), 0)).w);
        try t.expectEqual(@as(f32, 0), (try atlas.getTurned(f, f.glyph('A'), 0, 0, 100)).w);
        try t.expectEqual(@as(usize, 2), atlas.map.count());
        try t.expect((try atlas.get(f, f.glyph('B'), 0)).w > 0);

        var h: testing_h.Harness = .unset;
        try start(&h, d);
        defer h.deinit();
        _ = try h.eval("label .l -font {Bad 20} -text BBB; canvas .c -width 200 -height 100; .c create text 60 50 -font {Bad 20} -text BB -angle 30; pack .l .c; update");
        // Three glyphs of the label and two of the canvas.
        try t.expectEqual(@as(usize, 5), quads(&h, .glyph));
        _ = try h.eval(".l configure -text ABAB; .c itemconfigure all -text ABB; update");
        // The two "A" of the label and that of the canvas have no quad.
        try t.expectEqual(@as(usize, 4), quads(&h, .glyph));
    }
}

test "a glyph with a bad outline draws nothing, and the rest of the frame draws (ztk#2485)" {
    const d = try badOutline();
    defer t.allocator.free(d);
    const face = try ttf.Face.init(d);
    try t.expectError(error.BadFont, face.outline(t.allocator, face.glyphIndex('A')));

    // The atlas still gives the error of the allocator, and keeps no image.
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const fam = try fonts.addFile(try t.allocator.dupe(u8, d), "Bad", null, null);
    const f = try fonts.get(.{ .family = fam, .size = 20 }, 1);
    var none = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = 0 });
    var small = atlas_mod.Atlas.init(none.allocator());
    defer small.deinit();
    try t.expectError(error.OutOfMemory, small.get(f, f.glyph('B'), 0));
    try t.expectEqual(@as(usize, 0), small.map.count());

    // Level text of a label, and turned text of a canvas.
    var h: testing_h.Harness = .unset;
    try start(&h, d);
    defer h.deinit();
    _ = try h.eval("label .l -font {Bad 20} -text BBB; canvas .c -width 200 -height 100; .c create text 60 50 -font {Bad 20} -text BB -angle 30; pack .l .c; update");
    try t.expectEqual(@as(usize, 5), quads(&h, .glyph));
    _ = try h.eval(".l configure -text ABAB; .c itemconfigure all -text ABB; update");
    try t.expectEqual(@as(usize, 4), quads(&h, .glyph));
}

/// A harness with the font file `data` as the family Bad.
fn start(h: *testing_h.Harness, data: []const u8) !void {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{ .sub_path = "bad.ttf", .data = data });
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, ".", &buf);
    try h.initWith(buf[0..n]);
    errdefer h.deinit();
    try t.expectEqualStrings("Bad", try h.eval("font load bad.ttf -family Bad"));
}

/// The quads of a kind in the last frame.
fn quads(h: *testing_h.Harness, kind: Kind) usize {
    const f = h.app.render.last orelse return 0;
    var n: usize = 0;
    for (f.scene.quads.items) |q| {
        if (q.kind == @backingInt(kind)) n += 1;
    }
    return n;
}

/// Font tables in big-endian numbers.
const Bytes = struct {
    list: std.ArrayListUnmanaged(u8) = .empty,

    fn int(b: *Bytes, comptime T: type, v: T) !void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, v, .big);
        try b.raw(&buf);
    }
    fn raw(b: *Bytes, v: []const u8) !void {
        try b.list.appendSlice(t.allocator, v);
    }
    fn deinit(b: *Bytes) void {
        b.list.deinit(t.allocator);
    }
};

/// A font of 16 units in one em with a color image for "A", "B", "C", and
/// "D": `files`, in `CBDT` (index format 1, image format 17) or in `sbix`.
fn colorFont(files: [4][]const u8, sbix: bool) ![]u8 {
    var image: Bytes = .{};
    defer image.deinit();
    var index: Bytes = .{};
    defer index.deinit();
    if (sbix) {
        // One strike of 16 pixels at byte 12, with the offsets of 5 glyphs
        // and the end. Glyph 0 has no image.
        try image.int(u32, 0x00010001);
        try image.int(u32, 1);
        try image.int(u32, 12);
        try image.int(u32, 0x00100048);
        var at: u32 = 4 + 4 * 6;
        try image.int(u32, at);
        try image.int(u32, at);
        for (files) |f| {
            at += @intCast(8 + f.len);
            try image.int(u32, at);
        }
        for (files) |f| {
            try image.int(u32, 0);
            try image.raw("png ");
            try image.raw(f);
        }
    } else {
        // One strike for the glyphs 1 to 4, with one subtable.
        try index.int(u32, 0x00030000);
        try index.int(u32, 1);
        for ([_]u32{ 56, 0, 1, 0 }) |v| try index.int(u32, v);
        try index.raw(&@as([24]u8, @splat(0)));
        try index.int(u32, 0x00010004);
        try index.raw(&.{ 16, 16, 32, 1 });
        try index.int(u32, 0x00010004);
        try index.int(u32, 8);
        try index.int(u32, 0x00010011);
        try index.int(u32, 4);
        try image.int(u32, 0x00030000);
        var at: u32 = 0;
        try index.int(u32, at);
        for (files) |f| {
            at += @intCast(9 + f.len);
            try index.int(u32, at);
            try image.raw(&.{ 16, 16, 0, 14, 16 });
            try image.int(u32, @intCast(f.len));
            try image.raw(f);
        }
    }
    var head: [54]u8 = @splat(0);
    head[19] = 16;
    var hhea: [36]u8 = @splat(0);
    hhea[5] = 14;
    hhea[35] = 1;
    var cmap: Bytes = .{};
    defer cmap.deinit();
    for ([_]u32{ 1, 0x0003000a, 12, 0x000c0000, 28, 0, 1, 'A', 'D', 1 }) |v| try cmap.int(u32, v);
    const Table = struct { []const u8, []const u8 };
    const all = [_]Table{
        .{ "head", &head },
        .{ "hhea", &hhea },
        .{ "maxp", &.{ 0, 1, 0, 0, 0, 5 } },
        .{ "hmtx", &.{ 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } },
        .{ "cmap", cmap.list.items },
        .{ if (sbix) "sbix" else "CBDT", image.list.items },
        // An `sbix` font has outlines, here one empty glyph for each.
        .{ if (sbix) "glyf" else "CBLC", if (sbix) &.{ 0, 0, 0, 0 } else index.list.items },
        .{ if (sbix) "loca" else "free", &@as([12]u8, @splat(0)) },
    };
    var out: Bytes = .{};
    errdefer out.deinit();
    try out.int(u32, 0x00010000);
    try out.int(u16, all.len);
    try out.raw(&@as([6]u8, @splat(0)));
    var at: u32 = 12 + 16 * all.len;
    for (all) |x| {
        try out.raw(x[0]);
        try out.int(u32, 0);
        try out.int(u32, at);
        try out.int(u32, @intCast(x[1].len));
        at += @intCast(x[1].len);
    }
    for (all) |x| try out.raw(x[1]);
    return out.list.toOwnedSlice(t.allocator);
}

test "a color glyph with a bad image draws nothing, and the rest of the frame draws" {
    var px: [16 * 16 * 4]u8 = undefined;
    for (0..256) |i| px[i * 4 ..][0..4].* = .{ 0, 200, 0, 255 };
    const good = try png.encode(t.allocator, .{ .width = 16, .height = 16, .pixels = &px });
    defer t.allocator.free(good);
    // "A": a good header, and no pixels after it. "C": no PNG at all.
    const cut = good[0..33];
    for ([_]bool{ false, true }) |sbix| {
        const data = try colorFont(.{ cut, good, "not a PNG file, and longer than its header", good }, sbix);
        defer t.allocator.free(data);
        const face = try ttf.Face.init(data);
        try t.expect(face.hasColor());
        const font: font_mod.Font = .{ .face = &face, .size = 24, .scale = 1 };
        // The bad image has a place, and only the decoder finds the error.
        const p = color.place(&font, face.glyphIndex('A')).?;
        if (color.render(t.allocator, p)) |img| {
            t.allocator.free(img.pixels);
            return error.TestUnexpectedResult;
        } else |e| try t.expect(e != error.OutOfMemory);
        try t.expect(color.place(&font, face.glyphIndex('C')) == null);

        var h: testing_h.Harness = .unset;
        try start(&h, data);
        defer h.deinit();
        _ = try h.eval("label .l -font {Bad -24} -text BDB; label .m -text xyz; pack .l .m; update");
        try t.expectEqual(@as(usize, 3), quads(&h, .image));
        try t.expectEqual(@as(usize, 3), quads(&h, .glyph));
        const before = h.app.atlas.images.map.count();
        for (0..2) |_| {
            _ = try h.eval(".l configure -text ABCD; update; .l configure -text ABCDA; update");
            try t.expectEqual(@as(usize, 2), quads(&h, .image));
            try t.expectEqual(@as(usize, 3), quads(&h, .glyph));
            // The atlas keeps one empty image, that of "A".
            try t.expectEqual(before + 1, h.app.atlas.images.map.count());
        }
    }
}

test "a glyph with a bad color image draws nothing, and is decoded one time (ztk#2485)" {
    var px: [16 * 16 * 4]u8 = @splat(255);
    const good = try png.encode(t.allocator, .{ .width = 16, .height = 16, .pixels = &px });
    defer t.allocator.free(good);
    // The head of the file gives the size, and the pixels are cut off.
    for ([_][]const u8{ good, good[0..40] }, [_]usize{ 1, 0 }) |file, images| {
        const d = try withImage(file);
        defer t.allocator.free(d);
        var h: testing_h.Harness = .unset;
        try start(&h, d);
        defer h.deinit();
        const before = h.app.atlas.images.map.count();
        _ = try h.eval("label .l -font {Bad -24} -text BAB; label .m -text xy; pack .l .m; update");
        try t.expectEqual(images, quads(&h, .image));
        // The two letters of the other label.
        try t.expectEqual(@as(usize, 2), quads(&h, .glyph));
        // The atlas keeps one entry for "A", also for the bad image.
        for (0..2) |_| {
            try t.expectEqual(before + 1, h.app.atlas.images.map.count());
            _ = try h.eval(".l configure -text BABB; update; .l configure -text BAB; update");
            try t.expectEqual(images, quads(&h, .image));
        }
    }
}
