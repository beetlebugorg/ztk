//! Tests of a font file whose glyph "A" has bad data, as an outline and as
//! a color image (ztk#2485): it draws nothing, and the rest of the frame
//! draws.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const atlas_mod = @import("../text/atlas.zig");
const font_mod = @import("../text/font.zig");
const png = @import("../base/png.zig");
const ttf = @import("../text/ttf.zig");
const Kind = @import("../scene.zig").Kind;
const testing_h = @import("../testing.zig");
const t = std.testing;

const inter = @embedFile("inter_regular");

/// The record of a table in the directory of a font file.
fn record(d: []const u8, tag: *const [4]u8) usize {
    var at: usize = 12;
    while (!std.mem.eql(u8, d[at..][0..4], tag)) at += 16;
    return at;
}

fn tableAt(d: []const u8, tag: *const [4]u8) usize {
    return std.mem.readInt(u32, d[record(d, tag) + 8 ..][0..4], .big);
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
    const start = out.items.len;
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
    std.mem.writeInt(u32, out.items[r + 8 ..][0..4], @intCast(start), .big);
    std.mem.writeInt(u32, out.items[r + 12 ..][0..4], @intCast(out.items.len - start), .big);
    return out.toOwnedSlice(a);
}

/// A harness with the font file `data` as the family Bad.
fn begin(h: *testing_h.Harness, data: []const u8) !void {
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
    var h: testing_h.Harness = undefined;
    try begin(&h, d);
    defer h.deinit();
    _ = try h.eval("label .l -font {Bad 20} -text BBB; canvas .c -width 200 -height 100; .c create text 60 50 -font {Bad 20} -text BB -angle 30; pack .l .c; update");
    try t.expectEqual(@as(usize, 5), quads(&h, .glyph));
    _ = try h.eval(".l configure -text ABAB; .c itemconfigure all -text ABB; update");
    try t.expectEqual(@as(usize, 4), quads(&h, .glyph));
}

test "a glyph with a bad color image draws nothing, and is decoded one time (ztk#2485)" {
    var px: [16 * 16 * 4]u8 = @splat(255);
    const good = try png.encode(t.allocator, .{ .width = 16, .height = 16, .pixels = &px });
    defer t.allocator.free(good);
    // The head of the file gives the size, and the pixels are cut off.
    for ([_][]const u8{ good, good[0..40] }, [_]usize{ 1, 0 }) |file, images| {
        const d = try withImage(file);
        defer t.allocator.free(d);
        var h: testing_h.Harness = undefined;
        try begin(&h, d);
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
