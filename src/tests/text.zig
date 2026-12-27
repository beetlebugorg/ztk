//! Tests of the font parser, the rasterizer, the shaper, and the atlas,
//! and the golden images of text. The expected font numbers are the
//! output of tools/font-oracle.tcl for Inter 4.1.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const geom = @import("../base/geom.zig");
const scene_mod = @import("../scene.zig");
const cpu = @import("../render/cpu.zig");
const testing_h = @import("../testing.zig");
const ttf = @import("../text/ttf.zig");
const raster = @import("../text/raster.zig");
const font_mod = @import("../text/font.zig");
const shape_mod = @import("../text/shape.zig");
const atlas_mod = @import("../text/atlas.zig");
const t = std.testing;
const build_options = @import("build_options");

const regular = @embedFile("inter_regular");
const bold = @embedFile("inter_bold");

fn col(rgb: u24, a: u8) geom.Color {
    return .{ .r = @truncate(rgb >> 16), .g = @truncate(rgb >> 8), .b = @truncate(rgb), .a = a };
}

// ---- ttf ----

test "ttf: head and hhea numbers of both fonts" {
    for ([_][]const u8{ regular, bold }) |data| {
        const f = try ttf.Face.init(data);
        try t.expectEqual(@as(u16, 2048), f.units_per_em);
        try t.expectEqual(@as(i16, 1984), f.ascent);
        try t.expectEqual(@as(i16, -494), f.descent);
        try t.expectEqual(@as(i16, 0), f.line_gap);
        try t.expectEqual(@as(u16, 2937), f.glyph_count);
        try t.expectEqualStrings("Inter", f.family());
    }
}

test "ttf: glyph ids and advances of AVa.1 é€" {
    const f = try ttf.Face.init(regular);
    const want = [_][3]u32{
        .{ 65, 2, 1413 },   .{ 86, 456, 1413 }, .{ 97, 507, 1150 },  .{ 46, 1502, 590 },
        .{ 49, 1342, 833 }, .{ 32, 1777, 576 }, .{ 233, 618, 1194 }, .{ 8364, 1316, 1365 },
    };
    for (want) |w| {
        const g = f.glyphIndex(@intCast(w[0]));
        try t.expectEqual(@as(u16, @intCast(w[1])), g);
        try t.expectEqual(@as(u16, @intCast(w[2])), f.advance(g));
    }
}

test "ttf: contours and points of A B i é" {
    const f = try ttf.Face.init(regular);
    const want = [_][3]u32{ .{ 65, 2, 17 }, .{ 66, 3, 39 }, .{ 105, 2, 16 }, .{ 233, 3, 37 } };
    for (want) |w| {
        const o = try f.outline(t.allocator, f.glyphIndex(@intCast(w[0])));
        defer o.deinit(t.allocator);
        try t.expectEqual(@as(usize, w[1]), o.contour_ends.len);
        try t.expectEqual(@as(usize, w[2]), o.points.len);
    }
}

test "ttf: kerning of AV To LT aa" {
    const f = try ttf.Face.init(regular);
    const pairs = [_]struct { []const u8, i16 }{ .{ "AV", -140 }, .{ "To", -160 }, .{ "LT", -197 }, .{ "aa", 0 } };
    for (pairs) |p| {
        const l = f.glyphIndex(p[0][0]);
        const r = f.glyphIndex(p[0][1]);
        try t.expectEqual(p[1], f.kerning(l, r));
    }
}

test "ttf: a code point with no glyph gives 0" {
    const f = try ttf.Face.init(regular);
    try t.expectEqual(@as(u16, 0), f.glyphIndex(0x10ffff));
    try t.expectEqual(@as(u16, 0), f.glyphIndex(0x378));
}

test "ttf: a font cut at 200 lengths gives BadFont" {
    // The tables up to hmtx end at 361028. A cut before that loses a needed table.
    var i: usize = 0;
    while (i < 200) : (i += 1) {
        const len = i * 1700;
        try t.expectError(error.BadFont, ttf.Face.init(regular[0..len]));
    }
}

test "ttf: a font with one changed byte never reads outside the data" {
    const copy = try t.allocator.dupe(u8, regular);
    defer t.allocator.free(copy);
    var prng = std.Random.DefaultPrng.init(0x5eed);
    const rnd = prng.random();
    var n: usize = 0;
    while (n < 1000) : (n += 1) {
        // Half of the changes go to the table directory and the small tables.
        const pos = if (n % 2 == 0) rnd.uintLessThan(usize, 600) else rnd.uintLessThan(usize, copy.len);
        const old = copy[pos];
        copy[pos] = rnd.int(u8);
        defer copy[pos] = old;
        const f = ttf.Face.init(copy) catch continue;
        var cp: u21 = 32;
        while (cp < 82) : (cp += 1) {
            const g = f.glyphIndex(cp);
            _ = f.kerning(g, f.glyphIndex(cp + 1));
            _ = f.advance(g);
            if (f.outline(t.allocator, g)) |o| o.deinit(t.allocator) else |_| {}
        }
        // The glyphs near the changed byte of the glyph table.
        var g: u16 = 0;
        while (g < 50) : (g += 1) {
            if (f.outline(t.allocator, g * 40)) |o| o.deinit(t.allocator) else |_| {}
        }
    }
}

test "ttf: no outline of a glyph beyond the count" {
    const f = try ttf.Face.init(regular);
    try expectBadOutline(&f, 60000);
}

// ---- raster ----

fn squareOutline(x0: f32, y0: f32, x1: f32, y1: f32, ccw: bool, pts: *[4]ttf.Point) void {
    if (ccw) {
        pts.* = .{ .{ .x = x0, .y = y0, .on_curve = true }, .{ .x = x1, .y = y0, .on_curve = true }, .{ .x = x1, .y = y1, .on_curve = true }, .{ .x = x0, .y = y1, .on_curve = true } };
    } else {
        pts.* = .{ .{ .x = x0, .y = y0, .on_curve = true }, .{ .x = x0, .y = y1, .on_curve = true }, .{ .x = x1, .y = y1, .on_curve = true }, .{ .x = x1, .y = y0, .on_curve = true } };
    }
}

fn sum(b: raster.Bitmap) u64 {
    var s: u64 = 0;
    for (b.pixels) |p| s += p;
    return s;
}

test "raster: a square gives 100 full pixels" {
    var pts: [4]ttf.Point = undefined;
    squareOutline(0, 0, 10, 10, true, &pts);
    const ends = [_]u16{3};
    const bm = try raster.rasterize(t.allocator, .{ .points = &pts, .contour_ends = &ends }, 1, 0);
    defer bm.deinit(t.allocator);
    try t.expectEqual(@as(u32, 10), bm.width);
    try t.expectEqual(@as(u32, 10), bm.height);
    try t.expectEqual(@as(i32, -10), bm.top);
    for (bm.pixels) |p| try t.expectEqual(@as(u8, 255), p);
}

test "raster: a square moved by half a pixel has half columns" {
    var pts: [4]ttf.Point = undefined;
    squareOutline(0, 0, 10, 10, true, &pts);
    const ends = [_]u16{3};
    const bm = try raster.rasterize(t.allocator, .{ .points = &pts, .contour_ends = &ends }, 1, 0.5);
    defer bm.deinit(t.allocator);
    try t.expectEqual(@as(u32, 11), bm.width);
    for (0..bm.height) |y| {
        try t.expectEqual(@as(u8, 128), bm.pixels[y * bm.width]);
        try t.expectEqual(@as(u8, 255), bm.pixels[y * bm.width + 5]);
        try t.expectEqual(@as(u8, 128), bm.pixels[y * bm.width + 10]);
    }
}

test "raster: a triangle has the area of its outline" {
    const pts = [_]ttf.Point{ .{ .x = 0, .y = 0, .on_curve = true }, .{ .x = 10, .y = 0, .on_curve = true }, .{ .x = 0, .y = 10, .on_curve = true } };
    const ends = [_]u16{2};
    const bm = try raster.rasterize(t.allocator, .{ .points = &pts, .contour_ends = &ends }, 1, 0);
    defer bm.deinit(t.allocator);
    const want: f64 = 50 * 255;
    const got: f64 = @floatFromInt(sum(bm));
    try t.expect(@abs(got - want) / want < 0.01);
}

test "raster: an inner contour with the other direction is a hole" {
    var outer: [4]ttf.Point = undefined;
    var inner: [4]ttf.Point = undefined;
    squareOutline(0, 0, 10, 10, true, &outer);
    squareOutline(3, 3, 7, 7, false, &inner);
    const pts = outer ++ inner;
    const ends = [_]u16{ 3, 7 };
    const bm = try raster.rasterize(t.allocator, .{ .points = &pts, .contour_ends = &ends }, 1, 0);
    defer bm.deinit(t.allocator);
    try t.expectEqual(@as(u8, 0), bm.pixels[5 * bm.width + 5]);
    try t.expectEqual(@as(u8, 255), bm.pixels[1 * bm.width + 1]);
    try t.expectEqual(@as(u64, 84 * 255), sum(bm));
}

/// The signed area of an outline in font units: the chord polygon plus
/// 2/3 of the triangle of each quadratic curve. Used as an independent
/// check of the rasterizer.
fn outlineArea(o: ttf.Outline) f64 {
    var total: f64 = 0;
    var start: usize = 0;
    for (o.contour_ends) |e| {
        const pts = o.points[start .. @as(usize, e) + 1];
        start = @as(usize, e) + 1;
        const n = pts.len;
        // Expand implied on-curve points.
        var buf: [512]ttf.Point = undefined;
        var m: usize = 0;
        for (pts, 0..) |p, i| {
            const next = pts[(i + 1) % n];
            buf[m] = p;
            m += 1;
            if (!p.on_curve and !next.on_curve) {
                buf[m] = .{ .x = (p.x + next.x) / 2, .y = (p.y + next.y) / 2, .on_curve = true };
                m += 1;
            }
        }
        // Rotate so that the first point is on the curve.
        var s: usize = 0;
        while (s < m and !buf[s].on_curve) s += 1;
        var i: usize = 0;
        while (i < m) {
            const a = buf[(s + i) % m];
            const b = buf[(s + i + 1) % m];
            if (b.on_curve) {
                total += (@as(f64, a.x) * b.y - @as(f64, b.x) * a.y) / 2;
                i += 1;
            } else {
                const c = buf[(s + i + 2) % m];
                total += (@as(f64, a.x) * c.y - @as(f64, c.x) * a.y) / 2;
                const tri = ((@as(f64, b.x) - a.x) * (@as(f64, c.y) - a.y) - (@as(f64, c.x) - a.x) * (@as(f64, b.y) - a.y)) / 2;
                total += tri * 2.0 / 3.0;
                i += 2;
            }
        }
    }
    return @abs(total);
}

test "raster: the coverage of o at 64 pixels equals the area of its outline" {
    const f = try ttf.Face.init(regular);
    const o = try f.outline(t.allocator, f.glyphIndex('o'));
    defer o.deinit(t.allocator);
    const scale: f32 = 64.0 / 2048.0;
    const bm = try raster.rasterize(t.allocator, o, scale, 0);
    defer bm.deinit(t.allocator);
    const want = outlineArea(o) * scale * scale * 255;
    const got: f64 = @floatFromInt(sum(bm));
    try t.expect(@abs(got - want) / want < 0.005);
}

test "raster: sub-pixel offsets change the image and keep the sum" {
    const f = try ttf.Face.init(regular);
    const o = try f.outline(t.allocator, f.glyphIndex('a'));
    defer o.deinit(t.allocator);
    const scale: f32 = 13.0 / 2048.0;
    const a = try raster.rasterize(t.allocator, o, scale, 0);
    defer a.deinit(t.allocator);
    const b = try raster.rasterize(t.allocator, o, scale, 0.25);
    defer b.deinit(t.allocator);
    const sa: f64 = @floatFromInt(sum(a));
    const sb: f64 = @floatFromInt(sum(b));
    try t.expect(@abs(sa - sb) / sa < 0.01);
    try t.expect(!std.mem.eql(u8, a.pixels, b.pixels) or a.width != b.width);
}

test "raster: an empty outline gives an empty bitmap" {
    const bm = try raster.rasterize(t.allocator, .{ .points = &.{}, .contour_ends = &.{} }, 1, 0);
    try t.expectEqual(@as(u32, 0), bm.width);
}

// ---- shape and atlas ----

test "shape: a cached run equals a fresh run, and a second call gives the same glyphs" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    var fresh = try shape_mod.shape(t.allocator, font, "Waiting for you");
    defer fresh.deinit(t.allocator);
    const a = try shape_mod.cached(&fonts, font, "Waiting for you");
    try t.expectEqual(fresh.width, a.width);
    try t.expectEqual(fresh.end_x, a.end_x);
    try t.expectEqualSlices(shape_mod.Glyph, fresh.glyphs, a.glyphs);
    const b = try shape_mod.cached(&fonts, font, "Waiting for you");
    try t.expectEqual(a.glyphs.ptr, b.glyphs.ptr);
    // Another font or another text is another entry.
    const other = try fonts.get(.{ .size = 20 }, 1);
    const c = try shape_mod.cached(&fonts, other, "Waiting for you");
    try t.expect(c.width > a.width);
    // A line longer than the key buffer on the stack.
    const long: [400]u8 = @splat('x');
    const d = try shape_mod.cached(&fonts, font, &long);
    try t.expectEqual(@as(usize, 400), d.glyphs.len);
    try t.expectEqual(@as(u32, 3), fonts.runs.count());
    // A change of the faces clears the cache.
    fonts.clearWidths();
    try t.expectEqual(@as(u32, 0), fonts.runs.count());
}

test "shape: metrics of the Regular font at 13 pixels" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    const m = font_mod.Fonts.metrics(font);
    try t.expectEqual(@as(i32, 13), m.ascent);
    try t.expectEqual(@as(i32, 4), m.descent);
    try t.expect(m.line_height >= 14 and m.line_height <= 20);
}

test "shape: the lift puts the capitals in the middle of the line box" {
    // Inter gives sCapHeight 1490 in OS/2. At 13 pixels: ascent 13, line
    // height 17, cap height 9.458, so the middle of the capitals is at
    // 13 - 9.458 / 2 = 8.271 from the top of the line box and its middle
    // at 8.5: the text moves down 0.229.
    const f = try ttf.Face.init(regular);
    try t.expectEqual(@as(i16, 1490), f.cap_height);
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    const m = font_mod.Fonts.metrics(font);
    const cap: f32 = 1490.0 * 13.0 / 2048.0;
    try t.expectApproxEqAbs(@as(f32, @floatFromInt(m.ascent)) - (cap + @as(f32, @floatFromInt(m.line_height))) / 2, m.lift, 1e-4);
    try t.expect(@abs(m.lift) < 0.5);
}

test "shape: measure and kerning" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const big = try fonts.get(.{ .size = 100 }, 1);
    try t.expectEqual(@as(i32, 0), shape_mod.measure(&fonts, big, ""));
    const av = shape_mod.measure(&fonts, big, "AV");
    try t.expect(av < shape_mod.measure(&fonts, big, "A") + shape_mod.measure(&fonts, big, "V"));
    // The cache gives the same value.
    try t.expectEqual(av, shape_mod.measure(&fonts, big, "AV"));
}

test "shape: width at scale 2 is equal to scale 1 or differs by 1" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const f1 = try fonts.get(.{ .size = 13 }, 1);
    const f2 = try fonts.get(.{ .size = 13 }, 2);
    const a = shape_mod.measure(&fonts, f1, "Hello");
    const b = shape_mod.measure(&fonts, f2, "Hello");
    try t.expect(@abs(a - b) <= 1);
}

test "shape: the right edge of the last glyph is near the width at each scale" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    const text = "Right aligned text 0123456789";
    for ([_]f32{ 1.25, 1.5, 2 }) |scale| {
        const font = try fonts.get(.{ .size = 13 }, scale);
        var run = try shape_mod.shape(t.allocator, font, text);
        defer run.deinit(t.allocator);
        const last = run.glyphs[run.glyphs.len - 1];
        const ag = try atlas.get(font, last.id, 0);
        const edge = (last.x + ag.left + ag.w) / scale;
        const width: f32 = @floatFromInt(run.width);
        try t.expect(edge <= width + 1);
        try t.expect(width - edge <= 2);
    }
}

test "shape: tabular digits give each number of one length one width" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        const prop = try fonts.get(.{ .size = 13 }, scale);
        const tab = try fonts.get(.{ .size = 13, .numeric = .tabular }, scale);
        try t.expect(prop != tab);
        // Inter has proportional digits: 1 is narrower than 0.
        try t.expect(shape_mod.measure(&fonts, prop, "11.1%") < shape_mod.measure(&fonts, prop, "00.0%"));
        const want = shape_mod.measure(&fonts, tab, "00.0%");
        for ([_][]const u8{ "11.1%", "47.3%", "98.8%" }) |s| try t.expectEqual(want, shape_mod.measure(&fonts, tab, s));
        // The letters keep their width, and the glyphs keep their order.
        try t.expectEqual(shape_mod.measure(&fonts, prop, "Wait"), shape_mod.measure(&fonts, tab, "Wait"));
        var run = try shape_mod.shape(t.allocator, tab, "a1b");
        defer run.deinit(t.allocator);
        try t.expect(run.glyphs[0].x < run.glyphs[1].x and run.glyphs[1].x < run.glyphs[2].x);
        try t.expectEqual(run.width, shape_mod.measure(&fonts, tab, "a1b"));
    }
}

test "shape: caret positions" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    const text = "Hello, w\u{f6}rld";
    var run = try shape_mod.shape(t.allocator, font, text);
    defer run.deinit(t.allocator);
    try t.expectEqual(@as(i32, 0), run.caretX(text, 0));
    const end = run.caretX(text, text.len);
    try t.expect(end == run.width or end == run.width - 1);
    var prev: i32 = -1;
    var i: usize = 0;
    while (i < text.len) {
        const len = try std.unicode.utf8ByteSequenceLength(text[i]);
        const x = run.caretX(text, i);
        try t.expect(x >= prev);
        prev = x;
        try t.expectEqual(i, run.indexAt(text, x));
        i += len;
    }
    try t.expectEqual(text.len, run.indexAt(text, end));
}

test "shape: Hebrew in a line goes from right to left, with its caret at the right edge" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    // "ab אבג": the Hebrew shows as "גבא" after "ab ".
    const text = "ab \u{5D0}\u{5D1}\u{5D2}";
    var run = try shape_mod.shape(t.allocator, font, text);
    defer run.deinit(t.allocator);
    var clusters: [6]u32 = undefined;
    try t.expectEqual(@as(usize, 6), run.glyphs.len);
    for (run.glyphs, 0..) |g, k| clusters[k] = g.cluster;
    try t.expectEqualSlices(u32, &.{ 0, 1, 2, 7, 5, 3 }, &clusters);
    for (run.glyphs, 0..) |g, k| {
        try t.expectEqual(k >= 3, g.rtl);
        if (k > 0) try t.expect(g.x > run.glyphs[k - 1].x);
    }
    // The caret before א is at the right end, the caret before ג at the
    // right edge of ג (where ב starts), and the end of the text at the
    // left edge of ג.
    const px = struct {
        fn of(r: *const shape_mod.Run, dev: f32) i32 {
            return @import("../base/num.zig").pxRound(dev / r.font.scale);
        }
    }.of;
    try t.expectEqual(px(&run, run.end_x), run.caretX(text, 3));
    try t.expectEqual(px(&run, run.glyphs[4].x), run.caretX(text, 7));
    try t.expectEqual(px(&run, run.glyphs[3].x), run.caretX(text, text.len));
    for ([_]usize{ 0, 1, 2, 3, 5, 7, text.len }) |i| try t.expectEqual(i, run.indexAt(text, run.caretX(text, i)));
}

test "shape: a line that starts with Hebrew runs from right to left, with its brackets mirrored" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    // "א (ב)": the visual order is ")ב( א", and each bracket shows its
    // mirror, so the line reads "(ב) א" from the right.
    const text = "\u{5D0} (\u{5D1})";
    var run = try shape_mod.shape(t.allocator, font, text);
    defer run.deinit(t.allocator);
    try t.expectEqual(@as(usize, 5), run.glyphs.len);
    try t.expectEqual(@as(u32, 6), run.glyphs[0].cluster);
    try t.expectEqual(font.glyph('('), run.glyphs[0].id);
    try t.expectEqual(@as(u32, 3), run.glyphs[2].cluster);
    try t.expectEqual(font.glyph(')'), run.glyphs[2].id);
    try t.expectEqual(@as(u32, 0), run.glyphs[4].cluster);
    // A line of Latin keeps its glyphs from left to right.
    var latin = try shape_mod.shape(t.allocator, font, "a (b)");
    defer latin.deinit(t.allocator);
    for (latin.glyphs) |g| try t.expect(!g.rtl);
    try t.expectEqual(font.glyph('('), latin.glyphs[2].id);
}

test "shape: a mark that no face has and that shows nothing takes no room (ztk#2600)" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const f = try fonts.get(.{ .size = 13 }, 1);
    const plain = shape_mod.measure(&fonts, f, "ab");
    var missing: usize = 0;
    // The marks of direction, a zero-width space, a word joiner, a byte
    // order mark, a filler of Hangul, and a tag.
    for ([_][]const u8{ "\u{200E}", "\u{200F}", "\u{61C}", "\u{200B}", "\u{202C}", "\u{2060}", "\u{2069}", "\u{FEFF}", "\u{3164}", "\u{E0041}" }) |mark| {
        if (shape_mod.has(f, try std.unicode.utf8Decode(mark))) continue;
        missing += 1;
        var buf: [16]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "a{s}b", .{mark});
        var r = try shape_mod.shape(t.allocator, f, text);
        defer r.deinit(t.allocator);
        try t.expectEqual(@as(usize, 2), r.glyphs.len);
        try t.expectEqual(plain, shape_mod.measure(&fonts, f, text));
        // The caret before the mark and after it is at one place.
        try t.expectEqual(r.caretX(text, 1), r.caretX(text, 1 + mark.len));
        try t.expectEqual(@as(i32, 0), shape_mod.measure(&fonts, f, mark));
    }
    try t.expect(missing > 0);
    // Another character that no face has keeps its box.
    try t.expect(!shape_mod.has(f, 0x10FFFD));
    try t.expect(shape_mod.measure(&fonts, f, "a\u{10FFFD}b") > plain);
}

test "shape: a two byte character is one glyph with cluster 0" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    var run = try shape_mod.shape(t.allocator, font, "\u{e9}");
    defer run.deinit(t.allocator);
    try t.expectEqual(@as(usize, 1), run.glyphs.len);
    try t.expectEqual(@as(u32, 0), run.glyphs[0].cluster);
    // An invalid byte gives glyph 0.
    var bad = try shape_mod.shape(t.allocator, font, "a\xffb");
    defer bad.deinit(t.allocator);
    try t.expectEqual(@as(usize, 3), bad.glyphs.len);
    try t.expectEqual(@as(u16, 0), bad.glyphs[1].id);
}

test "shape: 1000 lines leak nothing" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    var i: usize = 0;
    while (i < 1000) : (i += 1) {
        var run = try shape_mod.shape(t.allocator, font, "The quick brown fox");
        run.deinit(t.allocator);
    }
}

test "atlas: the same key gives the same image and no new generation" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    var atlas = atlas_mod.Atlas.init(t.allocator);
    defer atlas.deinit();
    const g = font.face.glyphIndex('a');
    const a = try atlas.get(font, g, 0);
    const gen = atlas.generation;
    const b = try atlas.get(font, g, 0);
    try t.expectEqual(a, b);
    try t.expectEqual(gen, atlas.generation);
    const c = try atlas.get(font, g, 1);
    try t.expect(c.uv[0] != a.uv[0] or c.uv[1] != a.uv[1]);
    try t.expect(atlas.generation > gen);
}

test "shape: parseTk" {
    const base: font_mod.FontDesc = .{};
    const s = 96.0 / 72.0;
    const a = font_mod.Fonts.parseTk("Helvetica 12 bold", base, s).?;
    try t.expectApproxEqAbs(@as(f32, 16), a.size, 0.001);
    try t.expectEqual(@as(u16, 700), a.weight);
    try t.expectEqualStrings("Helvetica", a.family);
    const b = font_mod.Fonts.parseTk("Courier -14", base, s).?;
    try t.expectApproxEqAbs(@as(f32, 14), b.size, 0.001);
    const c = font_mod.Fonts.parseTk("{Liberation Sans} 10", base, s).?;
    try t.expectEqualStrings("Liberation Sans", c.family);
    const d = font_mod.Fonts.parseTk("TkFixedFont", base, s).?;
    try t.expectEqualStrings("monospace", d.family);
    try t.expect(font_mod.Fonts.parseTk("", base, s) == null);
    try t.expect(font_mod.Fonts.parseTk("Arial 12 sparkly", base, s) == null);
}

// ---- golden images ----

pub const Setup = struct {
    fonts: font_mod.Fonts,
    atlas: atlas_mod.Atlas,
    scene: scene_mod.Scene = .{},

    pub fn init(self: *Setup) !void {
        self.* = .{ .fonts = try font_mod.Fonts.init(t.allocator), .atlas = atlas_mod.Atlas.init(t.allocator) };
    }

    pub fn deinit(self: *Setup) void {
        self.scene.deinit(t.allocator);
        self.atlas.deinit();
        self.fonts.deinit();
    }

    pub fn line(self: *Setup, b: *scene_mod.Builder, desc: font_mod.FontDesc, scale: f32, text: []const u8, x: i32, y: i32, color: geom.Color) !void {
        const font = try self.fonts.get(desc, scale);
        var run = try shape_mod.shape(t.allocator, font, text);
        defer run.deinit(t.allocator);
        try b.text(&self.atlas, &run, x, y, color);
    }

    pub fn check(self: *Setup, name: []const u8) !void {
        var img: @import("../render/renderer.zig").Image = .{
            .width = self.scene.width,
            .height = self.scene.height,
            .pixels = try t.allocator.alloc(u8, @as(usize, self.scene.width) * self.scene.height * 4),
        };
        defer t.allocator.free(img.pixels);
        cpu.render(&self.scene, &self.atlas, &img);
        try testing_h.expectGolden(name, img, .{});
        try testing_h.expectScene(name, &self.scene);
    }
};

pub const text_names = [_][]const u8{ "text-sizes", "text-bold", "text-color", "text-scale2", "text-clip", "text-large", "text-weights" };

/// Builds one of the golden text scenes into `s`. The Vulkan tests use it too.
pub fn buildText(s: *Setup, which: usize) !void {
    switch (which) {
        0 => {
            s.scene.reset(260, 120);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            var y: i32 = 18;
            for ([_]f32{ 11, 13, 16, 24 }) |size| {
                try s.line(&b, .{ .size = size }, 1, "The quick brown fox", 6, y, col(0, 255));
                y += @as(i32, @intFromFloat(size)) + 6;
            }
        },
        1 => {
            s.scene.reset(200, 120);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            try s.line(&b, .{ .size = 16 }, 1, "Regular text AVA To", 8, 30, col(0, 255));
            try s.line(&b, .{ .size = 16, .weight = 700 }, 1, "Bold text AVA To", 8, 62, col(0, 255));
        },
        2 => {
            s.scene.reset(200, 120);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            try b.box(.{ .x = 8, .y = 8, .w = 184, .h = 40 }, .{ .fill = col(0x2255aa, 255), .radii = .{ 6, 6, 6, 6 } });
            try s.line(&b, .{ .size = 16, .weight = 700 }, 1, "White on blue", 20, 34, col(0xffffff, 255));
            try s.line(&b, .{ .size = 16 }, 1, "Half alpha text", 20, 80, col(0, 128));
            try s.line(&b, .{ .size = 16 }, 1, "Red text", 20, 104, col(0xcc0000, 255));
        },
        3 => {
            s.scene.reset(400, 240);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 2);
            try s.line(&b, .{ .size = 13 }, 2, "The quick brown fox", 6, 30, col(0, 255));
            try s.line(&b, .{ .size = 24 }, 2, "Scale 2", 6, 70, col(0, 255));
        },
        4 => {
            s.scene.reset(200, 120);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            b.pushClip(.{ .x = 30, .y = 20, .w = 71, .h = 40 });
            try s.line(&b, .{ .size = 24 }, 1, "Clipped text", 10, 50, col(0, 255));
            b.popClip();
        },
        5 => {
            s.scene.reset(400, 130);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            try s.line(&b, .{ .size = 96 }, 1, "aegR&@", 4, 96, col(0, 255));
        },
        else => {
            // Each weight of the variable font of Inter, from 100 to 900.
            s.scene.reset(240, 210);
            var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
            var y: i32 = 20;
            for ([_]u16{ 100, 200, 300, 400, 500, 600, 700, 800, 900 }) |w| {
                var buf: [32]u8 = undefined;
                const text = try std.fmt.bufPrint(&buf, "{d} Handgloves AVA", .{w});
                try s.line(&b, .{ .size = 16, .weight = w }, 1, text, 8, y, col(0, 255));
                y += 22;
            }
        },
    }
}

fn goldenText(which: usize) !void {
    var s: Setup = undefined;
    try s.init();
    defer s.deinit();
    try buildText(&s, which);
    try s.check(text_names[which]);
}

test "text: golden text-sizes" {
    try goldenText(0);
}

test "text: golden text-weights" {
    try goldenText(6);
}

test "text: golden text-bold" {
    try goldenText(1);
}

test "text: golden text-color" {
    try goldenText(2);
}

test "text: golden text-scale2" {
    try goldenText(3);
}

test "text: golden text-clip" {
    try goldenText(4);
}

test "text: golden text-large" {
    try goldenText(5);
}

test "text-speed: a glyph image and a shaped line" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const font = try fonts.get(.{ .size = 13 }, 1);
    const f = font.face;
    const o = try f.outline(t.allocator, f.glyphIndex('a'));
    defer o.deinit(t.allocator);
    const runs: usize = 2000;
    const t0 = std.Io.Clock.awake.now(t.io);
    for (0..runs) |_| {
        const bm = try raster.rasterize(t.allocator, o, font.unitScale(), 0);
        bm.deinit(t.allocator);
    }
    const ns1 = t0.untilNow(t.io, .awake).toNanoseconds();
    const line = "The quick brown fox jumps over the lazy dog, 0123456789 AV";
    const t1 = std.Io.Clock.awake.now(t.io);
    for (0..runs) |_| {
        var run = try shape_mod.shape(std.heap.smp_allocator, font, line);
        run.deinit(std.heap.smp_allocator);
    }
    const ns2 = t1.untilNow(t.io, .awake).toNanoseconds();
    tst.note("text-speed: glyph image {d:.1} us, line of {d} characters {d:.1} us ({s})", .{
        @as(f64, @floatFromInt(ns1)) / 1000 / runs,
        line.len,
        @as(f64, @floatFromInt(ns2)) / 1000 / runs,
        @tagName(@import("builtin").mode),
    });
}

test "text: the parser equals the font reader on each line of tools/font-oracle.tcl" {
    var path_buf: [512]u8 = undefined;
    const script = try std.fmt.bufPrint(&path_buf, "{s}/tools/font-oracle.tcl", .{build_options.repo_root});
    var font_buf: [512]u8 = undefined;
    const font_path = try std.fmt.bufPrint(&font_buf, "{s}/assets/fonts/Inter-Regular.ttf", .{build_options.repo_root});
    const result = std.process.run(t.allocator, t.io, .{ .argv = &.{ "tclsh", script, font_path } }) catch {
        return tst.skip("no tclsh", .{});
    };
    defer t.allocator.free(result.stdout);
    defer t.allocator.free(result.stderr);
    if (result.stdout.len == 0) {
        return tst.skip("no output of font-oracle.tcl", .{});
    }
    const data = @embedFile("inter_regular");
    const face = try ttf.Face.init(data);
    // tclsh on Windows ends each line of its stdout with CR LF.
    var lines = std.mem.splitScalar(u8, std.mem.trim(u8, result.stdout, "\r\n"), '\n');
    var checked: usize = 0;
    while (lines.next()) |line| {
        var f = std.mem.tokenizeAny(u8, line, " \r");
        const key = f.next() orelse continue;
        if (std.mem.eql(u8, key, "upem")) {
            try t.expectEqual(try std.fmt.parseInt(u16, f.next().?, 10), face.units_per_em);
        } else if (std.mem.eql(u8, key, "hhea")) {
            try t.expectEqual(try std.fmt.parseInt(i16, f.next().?, 10), face.ascent);
            try t.expectEqual(try std.fmt.parseInt(i16, f.next().?, 10), face.descent);
            try t.expectEqual(try std.fmt.parseInt(i16, f.next().?, 10), face.line_gap);
        } else if (std.mem.eql(u8, key, "char")) {
            const cp = try std.fmt.parseInt(u21, f.next().?, 10);
            const g = face.glyphIndex(cp);
            try t.expectEqual(try std.fmt.parseInt(u16, f.next().?, 10), g);
            try t.expectEqual(try std.fmt.parseInt(u16, f.next().?, 10), face.advance(g));
        } else if (std.mem.eql(u8, key, "outline")) {
            const cp = try std.fmt.parseInt(u21, f.next().?, 10);
            const o = try face.outline(t.allocator, face.glyphIndex(cp));
            defer o.deinit(t.allocator);
            try t.expectEqual(try std.fmt.parseInt(usize, f.next().?, 10), o.contour_ends.len);
            try t.expectEqual(try std.fmt.parseInt(usize, f.next().?, 10), o.points.len);
        } else if (std.mem.eql(u8, key, "kern")) {
            const pair = f.next().?;
            const want = try std.fmt.parseInt(i16, f.next().?, 10);
            try t.expectEqual(want, face.kerning(face.glyphIndex(pair[0]), face.glyphIndex(pair[1])));
        } else continue;
        checked += 1;
    }
    try t.expect(checked >= 15);
}

/// Expects `error.BadFont`. A result that has an outline is freed first:
/// the report of a leak in a Debug build takes minutes on this binary.
fn expectBadOutline(f: *const ttf.Face, glyph: u16) !void {
    if (f.outline(t.allocator, glyph)) |o| {
        o.deinit(t.allocator);
        return error.TestExpectedError;
    } else |e| try t.expectEqual(error.BadFont, e);
}

// ---- composite glyphs ----

/// Writes the records of a composite glyph over the glyph `target` of a copy of the font.
/// The records are plain bytes, built here from the OpenType specification.
fn patchComposite(copy: []u8, f: ttf.Face, target: u16, records: []const u8) !void {
    const slot = try f.glyphData(target);
    try t.expect(slot.len >= 10 + records.len);
    const off = @intFromPtr(slot.ptr) - @intFromPtr(f.data.ptr);
    @memset(copy[off..][0..slot.len], 0);
    copy[off] = 0xff;
    copy[off + 1] = 0xff;
    @memcpy(copy[off + 10 ..][0..records.len], records);
}

fn be(buf: *std.ArrayList(u8), v: u16) !void {
    try buf.append(t.allocator, @intCast(v >> 8));
    try buf.append(t.allocator, @intCast(v & 0xff));
}

test "ttf composite: a two by two matrix, and a scaled offset" {
    const copy = try t.allocator.dupe(u8, regular);
    defer t.allocator.free(copy);
    const f0 = try ttf.Face.init(copy);
    const ga = f0.glyphIndex('A');
    const gb = f0.glyphIndex('B');
    var rec: std.ArrayList(u8) = .empty;
    defer rec.deinit(t.allocator);
    // A turn by 90 degrees: x' = -y, y' = x. The order is xscale, scale01, scale10, yscale.
    try be(&rec, 0x0002 | 0x0080 | 0x0020);
    try be(&rec, ga);
    try rec.append(t.allocator, 0);
    try rec.append(t.allocator, 0);
    try be(&rec, 0);
    try be(&rec, 0x4000);
    try be(&rec, 0xc000);
    try be(&rec, 0);
    // Scale 0.5, offset (100, 40) that follows the scale: (50, 20).
    try be(&rec, 0x0002 | 0x0008 | 0x0800);
    try be(&rec, ga);
    try rec.append(t.allocator, 100);
    try rec.append(t.allocator, 40);
    try be(&rec, 0x2000);
    try patchComposite(copy, f0, gb, rec.items);
    const f = try ttf.Face.init(copy);
    const base = try f.outline(t.allocator, ga);
    defer base.deinit(t.allocator);
    const o = try f.outline(t.allocator, gb);
    defer o.deinit(t.allocator);
    for (base.points, 0..) |p, i| {
        try t.expectEqual(-p.y, o.points[i].x);
        try t.expectEqual(p.x, o.points[i].y);
        try t.expectEqual(p.x * 0.5 + 50, o.points[base.points.len + i].x);
        try t.expectEqual(p.y * 0.5 + 20, o.points[base.points.len + i].y);
    }
}

test "ttf composite: matching points move the component" {
    const copy = try t.allocator.dupe(u8, regular);
    defer t.allocator.free(copy);
    const f0 = try ttf.Face.init(copy);
    const ga = f0.glyphIndex('A');
    const gb = f0.glyphIndex('B');
    var rec: std.ArrayList(u8) = .empty;
    defer rec.deinit(t.allocator);
    try be(&rec, 0x0001 | 0x0002 | 0x0020);
    try be(&rec, ga);
    try be(&rec, 200);
    try be(&rec, 100);
    // Point 2 of the new component goes to point 5 of the glyph so far.
    try be(&rec, 0);
    try be(&rec, ga);
    try rec.append(t.allocator, 5);
    try rec.append(t.allocator, 2);
    try patchComposite(copy, f0, gb, rec.items);
    const f = try ttf.Face.init(copy);
    const base = try f.outline(t.allocator, ga);
    defer base.deinit(t.allocator);
    const o = try f.outline(t.allocator, gb);
    defer o.deinit(t.allocator);
    const parent = o.points[5];
    const child = o.points[base.points.len + 2];
    try t.expectEqual(parent.x, child.x);
    try t.expectEqual(parent.y, child.y);
}

test "ttf composite: a bad point number or a cut record gives BadFont" {
    const copy = try t.allocator.dupe(u8, regular);
    defer t.allocator.free(copy);
    const f0 = try ttf.Face.init(copy);
    const ga = f0.glyphIndex('A');
    const gb = f0.glyphIndex('B');
    var rec: std.ArrayList(u8) = .empty;
    defer rec.deinit(t.allocator);
    try be(&rec, 0x0001 | 0x0002 | 0x0020);
    try be(&rec, ga);
    try be(&rec, 0);
    try be(&rec, 0);
    try be(&rec, 0);
    try be(&rec, ga);
    try rec.append(t.allocator, 200);
    try rec.append(t.allocator, 0);
    try patchComposite(copy, f0, gb, rec.items);
    const f = try ttf.Face.init(copy);
    try expectBadOutline(&f, gb);
    // A record that asks for more components and has no more bytes. The slot is zero after it,
    // so cut the glyph slot by a loca that ends after the first record.
    var cut: std.ArrayList(u8) = .empty;
    defer cut.deinit(t.allocator);
    try be(&cut, 0x0001 | 0x0002 | 0x0020);
    try be(&cut, ga);
    try be(&cut, 0);
    try be(&cut, 0);
    try be(&cut, 0x0001 | 0x0002);
    try patchComposite(copy, f0, gb, cut.items);
    // The second record has flags 3 and reads the zero bytes after it as glyph 0 at (0, 0).
    const f2 = try ttf.Face.init(copy);
    const o2 = try f2.outline(t.allocator, gb);
    defer o2.deinit(t.allocator);
    const a_outline = try f2.outline(t.allocator, ga);
    defer a_outline.deinit(t.allocator);
    const notdef = try f2.outline(t.allocator, 0);
    defer notdef.deinit(t.allocator);
    try t.expectEqual(a_outline.points.len + notdef.points.len, o2.points.len);
}

test "ttf fuzz: changed bytes in GPOS, cmap, loca, and glyf never trap" {
    const copy = try t.allocator.dupe(u8, regular);
    defer t.allocator.free(copy);
    const f0 = try ttf.Face.init(copy);
    var prng = std.Random.DefaultPrng.init(0x6709);
    const rnd = prng.random();
    // The tables to change: the start of GPOS, where its offsets are, the start of cmap and loca,
    // and the glyph data of a composite glyph.
    const gpos_off = @intFromPtr(f0.gpos.ptr) - @intFromPtr(copy.ptr);
    const cmap_off = @intFromPtr(f0.cmap.ptr) - @intFromPtr(copy.ptr);
    const loca_off = @intFromPtr(f0.loca.ptr) - @intFromPtr(copy.ptr);
    const composite = try f0.glyphData(f0.glyphIndex(0xe9));
    const comp_off = @intFromPtr(composite.ptr) - @intFromPtr(copy.ptr);
    const regions = [_]struct { off: usize, len: usize }{
        .{ .off = gpos_off, .len = 96 },
        .{ .off = gpos_off, .len = f0.gpos.len },
        .{ .off = cmap_off, .len = 64 },
        .{ .off = loca_off, .len = 4000 },
        .{ .off = comp_off, .len = composite.len },
    };
    var n: usize = 0;
    while (n < 3000) : (n += 1) {
        const r = regions[n % regions.len];
        const pos = r.off + rnd.uintLessThan(usize, r.len);
        const old = copy[pos];
        // Half of the changes use the values that make an offset sum overflow.
        copy[pos] = if (n % 3 == 0) 0xff else rnd.int(u8);
        defer copy[pos] = old;
        const f = ttf.Face.init(copy) catch continue;
        var cp: u21 = 32;
        while (cp < 127) : (cp += 1) {
            const g = f.glyphIndex(cp);
            _ = f.kerning(g, f.glyphIndex(cp + 1));
            _ = f.advance(g);
        }
        _ = f.kerning(f.glyphIndex('A'), f.glyphIndex('V'));
        _ = f.kerning(f.glyphIndex('T'), f.glyphIndex('o'));
        if (f.outline(t.allocator, f.glyphIndex(0xe9))) |o| o.deinit(t.allocator) else |_| {}
    }
}

test "shape: the GPOS anchors of the face place a combining mark on its base" {
    var h: testing_h.Harness = undefined;
    try h.init();
    defer h.deinit();
    const font = try h.app.fonts.get(.{ .size = 100 }, 1);
    const gpa = std.testing.allocator;
    const adv = struct {
        fn of(f: *font_mod.Font, id: u16) f32 {
            return @as(f32, @floatFromInt(f.advance(id))) * f.unitScale();
        }
    }.of;
    // e and a combining acute: the mark is over the letter, at the height
    // that the face draws it.
    var low = try shape_mod.shape(gpa, font, "e\u{301}");
    defer low.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 2), low.glyphs.len);
    try std.testing.expect(low.glyphs[1].x > 0 and low.glyphs[1].x < adv(font, low.glyphs[0].id) / 2);
    try std.testing.expectEqual(@as(f32, 0), low.glyphs[1].y);
    try std.testing.expectEqual(low.end_x, adv(font, low.glyphs[0].id));
    // E and the same mark: the anchor of the capital is higher.
    var cap = try shape_mod.shape(gpa, font, "E\u{301}");
    defer cap.deinit(gpa);
    try std.testing.expectEqual(low.glyphs[1].id, cap.glyphs[1].id);
    try std.testing.expect(cap.glyphs[1].y < -10);
    // A second mark goes on the first mark.
    var two = try shape_mod.shape(gpa, font, "e\u{301}\u{308}");
    defer two.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 3), two.glyphs.len);
    try std.testing.expect(two.glyphs[2].y < two.glyphs[1].y - 10);
    // Each glyph of the cluster has the offset of the cluster start.
    for (two.glyphs) |g| try std.testing.expectEqual(@as(u32, 0), g.cluster);
}

/// An `sbix` table with one strike of `ppem` and three glyphs: glyph 0
/// has no image, glyph 1 has `file` at the origin (2, -3), and glyph 2
/// names glyph 1.
fn sbixTable(gpa: std.mem.Allocator, ppem: u16, file: []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    const w = struct {
        fn be(o: *std.ArrayListUnmanaged(u8), a: std.mem.Allocator, comptime T: type, v: T) !void {
            var b: [@sizeOf(T)]u8 = undefined;
            std.mem.writeInt(T, &b, v, .big);
            try o.appendSlice(a, &b);
        }
    }.be;
    try w(&out, gpa, u16, 1);
    try w(&out, gpa, u16, 1);
    try w(&out, gpa, u32, 1);
    try w(&out, gpa, u32, 12);
    // The strike: ppem, ppi, and four offsets from the strike.
    try w(&out, gpa, u16, ppem);
    try w(&out, gpa, u16, 72);
    const first: u32 = 4 + 4 * 4;
    const len1: u32 = @intCast(8 + file.len);
    try w(&out, gpa, u32, first);
    try w(&out, gpa, u32, first);
    try w(&out, gpa, u32, first + len1);
    try w(&out, gpa, u32, first + len1 + 10);
    try w(&out, gpa, i16, 2);
    try w(&out, gpa, i16, -3);
    try out.appendSlice(gpa, "png ");
    try out.appendSlice(gpa, file);
    try w(&out, gpa, i16, 0);
    try w(&out, gpa, i16, 0);
    try out.appendSlice(gpa, "dupe");
    try w(&out, gpa, u16, 1);
    return out.toOwnedSlice(gpa);
}

test "ttf: sbix gives the image of a glyph, follows dupe, and color.place scales it to the font" {
    const gpa = std.testing.allocator;
    const png = @import("../base/png.zig");
    const color = @import("../text/color.zig");
    // An image of 8 by 4 pixels: the left half red, the right half blue.
    var px: [8 * 4 * 4]u8 = undefined;
    for (0..32) |i| {
        const red = i % 8 < 4;
        px[i * 4 ..][0..4].* = if (red) .{ 255, 0, 0, 255 } else .{ 0, 0, 255, 255 };
    }
    const file = try png.encode(gpa, .{ .width = 8, .height = 4, .pixels = &px });
    defer gpa.free(file);
    const table = try sbixTable(gpa, 8, file);
    defer gpa.free(table);
    var face: ttf.Face = undefined;
    face.sbix = table;
    face.glyph_count = 3;
    face.units_per_em = 1000;
    try t.expect(face.hasColor());
    try t.expect(face.colorImage(0, 8) == null);
    try t.expect(face.colorImage(3, 8) == null);
    const one = face.colorImage(1, 8).?;
    try t.expectEqual(@as(u16, 8), one.ppem);
    try t.expectEqual(@as(i16, 2), one.x);
    try t.expectEqual(@as(i16, -3), one.y);
    try t.expectEqualSlices(u8, file, one.png);
    try t.expectEqualSlices(u8, file, face.colorImage(2, 99).?.png);
    // A font of 4 pixels in one em: half the strike. The image has 4 by
    // 2 pixels, 1 pixel right of the origin, and its lower edge is 1.5
    // pixels below the baseline.
    var font: font_mod.Font = .{ .face = &face, .size = 4, .scale = 1 };
    const p = color.place(&font, 1).?;
    try t.expectEqual(@as(u32, 4), p.image_w);
    try t.expectEqual(@as(u32, 2), p.image_h);
    try t.expectEqual(@as(f32, 1), p.x);
    try t.expectEqual(@as(f32, -0.5), p.y);
    try t.expectEqual(@as(f32, 4), p.w);
    const img = try color.render(gpa, p);
    defer gpa.free(img.pixels);
    try t.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, img.pixels[0..4]);
    try t.expectEqualSlices(u8, &.{ 0, 0, 255, 255 }, img.pixels[12..16]);
    // A font of 16 pixels keeps the pixels of the strike, at twice the size.
    font.size = 16;
    const big = color.place(&font, 1).?;
    try t.expectEqual(@as(u32, 8), big.image_w);
    try t.expectEqual(@as(f32, 16), big.w);
    try t.expect(big.key != p.key);
    try t.expect(color.place(&font, 0) == null);
}

test "shape: a code point that the face lacks comes from a fallback face" {
    const gpa = std.testing.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    // A font from the cache before the fallback face is there.
    const early = try fonts.get(.{ .size = 20 }, 1);
    // U+2500, a box drawing line: JetBrains Mono has it, and Inter does not.
    const line = "a\u{2500}b";
    var before = try shape_mod.shape(gpa, early, line);
    defer before.deinit(gpa);
    try t.expectEqual(@as(u16, 0), before.glyphs[1].id);
    try t.expectEqual(@as(u8, 0), before.glyphs[1].face);
    try fonts.addFallback(@embedFile("mono_regular"), 0);
    const mono = try fonts.get(.{ .family = "monospace", .size = 20 }, 1);
    for ([_]*font_mod.Font{ early, try fonts.get(.{ .size = 31 }, 2) }) |font| {
        var run = try shape_mod.shape(gpa, font, line);
        defer run.deinit(gpa);
        try t.expectEqual(@as(usize, 3), run.glyphs.len);
        try t.expectEqual(@as(u8, 0), run.glyphs[0].face);
        try t.expectEqual(@as(u8, 2), run.glyphs[1].face); // Face 1 is the symbol face (ztk#630).
        try t.expectEqual(mono.glyph(0x2500), run.glyphs[1].id);
        try t.expectEqual(@as(u8, 0), run.glyphs[2].face);
        // The advance of the fallback glyph is the advance of its face.
        const fb = font.fallback.?.fallback.?;
        const adv = @as(f32, @floatFromInt(fb.advance(run.glyphs[1].id))) * fb.unitScale();
        try t.expectApproxEqAbs(adv, run.glyphs[2].x - run.glyphs[1].x, 0.01);
    }
    // The width of the line counts the fallback glyph.
    try t.expect(shape_mod.measure(&fonts, early, line) > shape_mod.measure(&fonts, early, "ab"));
}

/// Appends big-endian numbers and bytes to a list, for the font tables
/// that the tests make.
const Bytes = struct {
    list: std.ArrayListUnmanaged(u8) = .empty,
    gpa: std.mem.Allocator,

    fn int(b: *Bytes, comptime T: type, v: T) !void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, v, .big);
        try b.list.appendSlice(b.gpa, &buf);
    }
    fn raw(b: *Bytes, v: []const u8) !void {
        try b.list.appendSlice(b.gpa, v);
    }
    fn zeros(b: *Bytes, n: usize) !void {
        try b.list.appendNTimes(b.gpa, 0, n);
    }
};

/// `CBLC` and `CBDT` tables with one strike of 8 pixels in one em and
/// the glyphs 1 to 3. Glyph 1 has `file` with small metrics (index format
/// 1, image format 17), glyph 2 has no image, and glyph 3 has `file`
/// with the big metrics of its subtable (index format 2, image format 19).
fn cbdtTables(gpa: std.mem.Allocator, file: []const u8) !struct { cblc: []u8, cbdt: []u8 } {
    const len1: u32 = @intCast(5 + 4 + file.len);
    var c: Bytes = .{ .gpa = gpa };
    errdefer c.list.deinit(gpa);
    try c.int(u16, 3);
    try c.int(u16, 0);
    try c.int(u32, 1);
    // The strike record: the array at byte 56, two subtables.
    try c.int(u32, 56);
    try c.int(u32, 0);
    try c.int(u32, 2);
    try c.int(u32, 0);
    try c.zeros(24);
    try c.int(u16, 1);
    try c.int(u16, 3);
    try c.raw(&.{ 8, 8, 32, 1 });
    // The array: glyphs 1 to 2 at byte 16 of it, glyph 3 at byte 36.
    try c.int(u16, 1);
    try c.int(u16, 2);
    try c.int(u32, 16);
    try c.int(u16, 3);
    try c.int(u16, 3);
    try c.int(u32, 36);
    // Index format 1, image format 17, images at byte 4 of CBDT.
    try c.int(u16, 1);
    try c.int(u16, 17);
    try c.int(u32, 4);
    try c.int(u32, 0);
    try c.int(u32, len1);
    try c.int(u32, len1);
    // Index format 2, image format 19: one size, and big metrics with
    // the height 4, the width 8, and the bearings -2 and 5.
    try c.int(u16, 2);
    try c.int(u16, 19);
    try c.int(u32, 4 + len1);
    try c.int(u32, @intCast(4 + file.len));
    try c.raw(&.{ 4, 8, 0xFE, 5, 8, 0, 0, 0 });
    var d: Bytes = .{ .gpa = gpa };
    errdefer d.list.deinit(gpa);
    try d.int(u32, 0x00030000);
    // Glyph 1: the height 4, the width 8, the bearings 1 and 3.
    try d.raw(&.{ 4, 8, 1, 3, 8 });
    try d.int(u32, @intCast(file.len));
    try d.raw(file);
    try d.int(u32, @intCast(file.len));
    try d.raw(file);
    return .{ .cblc = try c.list.toOwnedSlice(gpa), .cbdt = try d.list.toOwnedSlice(gpa) };
}

/// A font file with the tables `tables`, in the order given.
fn fontFile(gpa: std.mem.Allocator, tables: []const struct { tag: *const [4]u8, data: []const u8 }) ![]u8 {
    var b: Bytes = .{ .gpa = gpa };
    errdefer b.list.deinit(gpa);
    try b.int(u32, 0x00010000);
    try b.int(u16, @intCast(tables.len));
    try b.zeros(6);
    var at: u32 = @intCast(12 + tables.len * 16);
    for (tables) |tb| {
        try b.raw(tb.tag);
        try b.int(u32, 0);
        try b.int(u32, at);
        try b.int(u32, @intCast(tb.data.len));
        at += @intCast(tb.data.len);
    }
    for (tables) |tb| try b.raw(tb.data);
    return b.list.toOwnedSlice(gpa);
}

test "ttf: a face with CBDT bitmaps and no outlines opens and gives its color images" {
    const gpa = std.testing.allocator;
    const png = @import("../base/png.zig");
    const color = @import("../text/color.zig");
    var px: [8 * 4 * 4]u8 = undefined;
    for (0..32) |i| px[i * 4 ..][0..4].* = .{ 0, 200, 0, 255 };
    const file = try png.encode(gpa, .{ .width = 8, .height = 4, .pixels = &px });
    defer gpa.free(file);
    const tabs = try cbdtTables(gpa, file);
    defer gpa.free(tabs.cblc);
    defer gpa.free(tabs.cbdt);
    // head: 16 units in one em at byte 18. hhea: one metric at byte 34.
    // maxp: 4 glyphs. hmtx: the advance 16. cmap: format 12, U+1F600 to
    // U+1F602 are the glyphs 1 to 3.
    var head: [54]u8 = @splat(0);
    head[19] = 16;
    var hhea: [36]u8 = @splat(0);
    hhea[35] = 1;
    const maxp = [_]u8{ 0, 1, 0, 0, 0, 4 };
    const hmtx = [_]u8{ 0, 16, 0, 0 };
    var cmap: Bytes = .{ .gpa = gpa };
    defer cmap.list.deinit(gpa);
    try cmap.int(u16, 0);
    try cmap.int(u16, 1);
    try cmap.int(u16, 3);
    try cmap.int(u16, 10);
    try cmap.int(u32, 12);
    try cmap.int(u16, 12);
    try cmap.int(u16, 0);
    try cmap.int(u32, 28);
    try cmap.int(u32, 0);
    try cmap.int(u32, 1);
    try cmap.int(u32, 0x1F600);
    try cmap.int(u32, 0x1F602);
    try cmap.int(u32, 1);
    const data = try fontFile(gpa, &.{
        .{ .tag = "head", .data = &head },
        .{ .tag = "hhea", .data = &hhea },
        .{ .tag = "maxp", .data = &maxp },
        .{ .tag = "hmtx", .data = &hmtx },
        .{ .tag = "cmap", .data = cmap.list.items },
        .{ .tag = "CBLC", .data = tabs.cblc },
        .{ .tag = "CBDT", .data = tabs.cbdt },
    });
    defer gpa.free(data);
    // With no CBLC table, a font with no outlines is a bad font.
    const plain = try fontFile(gpa, &.{ .{ .tag = "head", .data = &head }, .{ .tag = "hhea", .data = &hhea }, .{ .tag = "maxp", .data = &maxp }, .{ .tag = "hmtx", .data = &hmtx }, .{ .tag = "cmap", .data = cmap.list.items } });
    defer gpa.free(plain);
    try t.expectError(error.BadFont, ttf.Face.init(plain));

    const face = try ttf.Face.init(data);
    try t.expect(face.hasColor());
    try t.expectEqual(@as(u16, 1), face.glyphIndex(0x1F600));
    try t.expectEqual(@as(u16, 3), face.glyphIndex(0x1F602));
    // A glyph has an empty outline.
    const o = try face.outline(gpa, 1);
    defer o.deinit(gpa);
    try t.expectEqual(@as(usize, 0), o.points.len);
    // Glyph 1: small metrics. The lower edge is 3 - 4 pixels from the baseline.
    const one = face.colorImage(1, 8).?;
    try t.expectEqual(@as(u16, 8), one.ppem);
    try t.expectEqual(@as(i16, 1), one.x);
    try t.expectEqual(@as(i16, -1), one.y);
    try t.expectEqualSlices(u8, file, one.png);
    // Glyph 2 has no image, and glyph 3 has the metrics of its subtable.
    try t.expect(face.colorImage(2, 8) == null);
    const three = face.colorImage(3, 40).?;
    try t.expectEqual(@as(i16, -2), three.x);
    try t.expectEqual(@as(i16, 1), three.y);
    try t.expectEqualSlices(u8, file, three.png);
    try t.expect(face.colorImage(0, 8) == null);
    // As a fallback face, its glyph comes into a line of Inter with the
    // advance of one em, and the image has the size of the font.
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    try fonts.addFallback(data, 0);
    const font = try fonts.get(.{ .size = 16 }, 1);
    var run = try shape_mod.shape(gpa, font, "a\u{1F600}b");
    defer run.deinit(gpa);
    try t.expectEqual(@as(usize, 3), run.glyphs.len);
    try t.expectEqual(@as(u8, 2), run.glyphs[1].face);
    try t.expectEqual(@as(u16, 1), run.glyphs[1].id);
    try t.expectApproxEqAbs(@as(f32, 16), run.glyphs[2].x - run.glyphs[1].x, 0.01);
    const p = color.place(font.fallback.?.fallback.?, 1).?;
    try t.expectEqual(@as(f32, 16), p.w);
    try t.expectEqual(@as(f32, 8), p.h);
    try t.expectEqual(@as(f32, 2), p.x);
    // The image is 2 - 8 pixels from the baseline: its lower edge is 2 below.
    try t.expectEqual(@as(f32, -6), p.y);
}

test "shape: the ligatures of a color face make an emoji sequence one glyph" {
    const gpa = std.testing.allocator;
    // The glyphs: 1 U+1F1F8, 2 U+1F1FA, 3 U+1F44D, 4 U+1F3FD, 5 U+200D,
    // 6 U+1F469. The ligatures: 7 = 2 1 (a flag), 8 = 3 4 (a toned
    // hand), 9 = 6 5 3 (a ZWJ sequence).
    var cmap: Bytes = .{ .gpa = gpa };
    defer cmap.list.deinit(gpa);
    const groups = [_][2]u32{ .{ 0x200D, 5 }, .{ 0x1F1F8, 1 }, .{ 0x1F1FA, 2 }, .{ 0x1F3FD, 4 }, .{ 0x1F44D, 3 }, .{ 0x1F469, 6 } };
    try cmap.int(u16, 0);
    try cmap.int(u16, 1);
    try cmap.int(u16, 3);
    try cmap.int(u16, 10);
    try cmap.int(u32, 12);
    try cmap.int(u16, 12);
    try cmap.int(u16, 0);
    try cmap.int(u32, 16 + groups.len * 12);
    try cmap.int(u32, 0);
    try cmap.int(u32, groups.len);
    for (groups) |g| {
        try cmap.int(u32, g[0]);
        try cmap.int(u32, g[0]);
        try cmap.int(u32, g[1]);
    }
    // GSUB: a header with the lookup list at byte 10, one lookup of type
    // 4 with one subtable. The coverage has the first glyphs 2, 3, and 6,
    // and each one has a set of one ligature.
    var gs: Bytes = .{ .gpa = gpa };
    defer gs.list.deinit(gpa);
    try gs.int(u32, 0x00010000);
    try gs.int(u16, 0);
    try gs.int(u16, 0);
    try gs.int(u16, 10);
    try gs.int(u16, 1);
    try gs.int(u16, 4);
    // The lookup, at byte 14: type, flag, one subtable at byte 8 of it.
    try gs.int(u16, 4);
    try gs.int(u16, 0);
    try gs.int(u16, 1);
    try gs.int(u16, 8);
    // The subtable, at byte 22: format, coverage at 12, three sets.
    try gs.int(u16, 1);
    try gs.int(u16, 12);
    try gs.int(u16, 3);
    try gs.int(u16, 22);
    try gs.int(u16, 32);
    try gs.int(u16, 42);
    // The coverage, at byte 12 of the subtable.
    try gs.int(u16, 1);
    try gs.int(u16, 3);
    try gs.int(u16, 2);
    try gs.int(u16, 3);
    try gs.int(u16, 6);
    // Each set: one ligature at byte 4 of it, with its glyph, the count
    // of its parts, and the parts after the first one.
    for ([_][]const u16{ &.{ 7, 2, 1 }, &.{ 8, 2, 4 } }) |lig| {
        try gs.int(u16, 1);
        try gs.int(u16, 4);
        for (lig) |v| try gs.int(u16, v);
    }
    try gs.int(u16, 1);
    try gs.int(u16, 4);
    for ([_]u16{ 9, 3, 5, 3 }) |v| try gs.int(u16, v);

    var px: [4]u8 = .{ 1, 2, 3, 255 };
    const file = try @import("../base/png.zig").encode(gpa, .{ .width = 1, .height = 1, .pixels = &px });
    defer gpa.free(file);
    const tabs = try cbdtTables(gpa, file);
    defer gpa.free(tabs.cblc);
    defer gpa.free(tabs.cbdt);
    var head: [54]u8 = @splat(0);
    head[19] = 16;
    var hhea: [36]u8 = @splat(0);
    hhea[35] = 1;
    const maxp = [_]u8{ 0, 1, 0, 0, 0, 10 };
    const hmtx = [_]u8{ 0, 16, 0, 0 };
    const data = try fontFile(gpa, &.{
        .{ .tag = "head", .data = &head },
        .{ .tag = "hhea", .data = &hhea },
        .{ .tag = "maxp", .data = &maxp },
        .{ .tag = "hmtx", .data = &hmtx },
        .{ .tag = "cmap", .data = cmap.list.items },
        .{ .tag = "GSUB", .data = gs.list.items },
        .{ .tag = "CBLC", .data = tabs.cblc },
        .{ .tag = "CBDT", .data = tabs.cbdt },
    });
    defer gpa.free(data);
    const face = try ttf.Face.init(data);
    try t.expectEqual(@as(u8, 1), face.lig_count);
    try t.expectEqual(ttf.Face.Ligature{ .glyph = 7, .len = 2 }, face.ligature(&.{ 2, 1, 3 }).?);
    try t.expectEqual(ttf.Face.Ligature{ .glyph = 9, .len = 3 }, face.ligature(&.{ 6, 5, 3 }).?);
    try t.expect(face.ligature(&.{ 1, 2 }) == null);
    try t.expect(face.ligature(&.{ 6, 5 }) == null);

    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    try fonts.addFallback(data, 0);
    const font = try fonts.get(.{ .size = 16 }, 1);
    const Case = struct { text: []const u8, ids: []const u16 };
    const cases = [_]Case{
        // A flag, and a hand with a tone: one glyph each.
        .{ .text = "\u{1F1FA}\u{1F1F8}", .ids = &.{7} },
        .{ .text = "\u{1F44D}\u{1F3FD}", .ids = &.{8} },
        // The variation selector is no part of the ligature.
        .{ .text = "\u{1F469}\u{FE0F}\u{200D}\u{1F44D}", .ids = &.{9} },
        // Then a tone on the last part: the ZWJ ligature has no tone, so
        // the tone shows no glyph.
        .{ .text = "\u{1F469}\u{200D}\u{1F44D}\u{1F3FD}", .ids = &.{9} },
        // A sequence with no ligature: its parts, with no glyph for ZWJ.
        .{ .text = "\u{1F44D}\u{200D}\u{1F469}", .ids = &.{ 3, 6 } },
        // A flag pair that the face lacks: the two letters.
        .{ .text = "\u{1F1F8}\u{1F1FA}", .ids = &.{ 1, 2 } },
    };
    for (cases) |c| {
        errdefer std.debug.print("case: {s}\n", .{c.text});
        var run = try shape_mod.shape(gpa, font, c.text);
        defer run.deinit(gpa);
        try t.expectEqual(c.ids.len, run.glyphs.len);
        for (c.ids, run.glyphs, 0..) |id, g, k| {
            try t.expectEqual(id, g.id);
            try t.expectEqual(@as(u8, 2), g.face);
            try t.expectEqual(@as(u32, 0), g.cluster);
            // Each glyph has the advance of one em: 16 pixels.
            try t.expectApproxEqAbs(@as(f32, @floatFromInt(k * 16)), g.x, 0.01);
        }
        try t.expectApproxEqAbs(@as(f32, @floatFromInt(c.ids.len * 16)), run.end_x, 0.01);
    }
}

test "text: with no culling, a run under a clip gives the same glyphs at each offset" {
    var s: Setup = undefined;
    try s.init();
    defer s.deinit();
    s.scene.width = 120;
    s.scene.height = 40;
    var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
    // The text moves under a narrow clip, as the text of a scrolled entry
    // does between the sets of an animation.
    b.pushClip(.{ .x = 10, .y = 0, .w = 40, .h = 40 });
    const desc: font_mod.FontDesc = .{ .family = "Inter", .size = 14 };
    const black: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
    const Set = struct { n: usize, uvs: [64][4]f32 = undefined };
    var sets: [2][2]Set = undefined;
    for ([_]bool{ true, false }, 0..) |cull, ci| {
        b.cull = cull;
        for ([_]i32{ 0, -60 }, 0..) |x, xi| {
            const first = s.scene.quads.items.len;
            try s.line(&b, desc, 1, "the scrollbar under it moves", x, 20, black);
            const got = s.scene.quads.items[first..];
            var set: Set = .{ .n = got.len };
            for (got, 0..) |q, k| set.uvs[k] = q.uv;
            sets[ci][xi] = set;
        }
    }
    // With culling, each offset keeps other glyphs.
    try t.expect(sets[0][0].n != sets[0][1].n or !std.mem.eql(u8, std.mem.sliceAsBytes(sets[0][0].uvs[0..sets[0][0].n]), std.mem.sliceAsBytes(sets[0][1].uvs[0..sets[0][1].n])));
    // With no culling, quad k is the same glyph at each offset.
    try t.expectEqual(sets[1][0].n, sets[1][1].n);
    for (0..sets[1][0].n) |k| {
        try t.expectEqual(sets[1][0].uvs[k][2], sets[1][1].uvs[k][2]);
        try t.expectEqual(sets[1][0].uvs[k][3], sets[1][1].uvs[k][3]);
    }
}

fn glyphQuads(h: *@import("../testing.zig").Harness) usize {
    const f = h.app.render.last orelse return 0;
    var n: usize = 0;
    for (f.scene.quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.glyph)) n += 1;
    }
    return n;
}

test "atlas: text draws all its glyphs after many sizes fill the glyph page" {
    // ztk#779: a full screen of the web build drew the glyphs at a new
    // scale until the page was full, and then left out each new glyph.
    var h: @import("../testing.zig").Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .l -text "Endless street, the flame went out" -font {Inter 20}
        \\pack .l
        \\update
    );
    const before = glyphQuads(&h);
    try t.expect(before > 20);
    _ = try h.eval(
        \\label .big
        \\pack .big
        \\for {set s 8} {$s < 90} {incr s} {
        \\    .big configure -font [list Inter $s] -text "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz"
        \\    update
        \\}
        \\destroy .big
        \\.l configure -font {Inter 21}
        \\update
    );
    try t.expectEqual(before, glyphQuads(&h));
    try t.expectEqual(@as(u32, 0), h.app.atlas.dropped);
}

test "font load reads a font file of the app folder, and its family selects it (#756)" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "app");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/brand.ttf", .data = regular });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/brand-bold.ttf", .data = bold });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/bad.ttf", .data = "not a font at all" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "outside.ttf", .data = regular });
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, "app", &buf);
    var h: testing_h.Harness = .unset;
    try h.initWith(buf[0..n]);
    defer h.deinit();
    // The family of the name table, or the name of -family.
    try t.expectEqualStrings("Inter", try h.eval("font load brand.ttf"));
    try t.expectEqualStrings("Brand", try h.eval("font load brand.ttf -family Brand"));
    try t.expectEqualStrings("Brand", try h.eval("font load brand-bold.ttf -family Brand"));
    try t.expectEqualStrings("Brand", try h.eval("font actual {Brand 12} -family"));
    try t.expectEqualStrings("1", try h.eval("expr {\"Brand\" in [font families]}"));
    // The weight picks the face of the file with the nearest weight.
    const app = h.app;
    const reg = try app.fonts.get(.{ .family = "brand", .size = 12 }, 1);
    const bld = try app.fonts.get(.{ .family = "Brand", .size = 12, .weight = 700 }, 1);
    try t.expectEqual(@as(u16, 400), reg.face.weight);
    try t.expectEqual(@as(u16, 700), bld.face.weight);
    try t.expect(reg.face != bld.face);
    try t.expect(reg.system == null);
    try t.expectEqualStrings(try h.eval("font measure {Inter 12} Hello"), try h.eval("font measure {Brand 12} Hello"));
    // The errors.
    try t.expectEqualStrings("\"bad.ttf\" is not a font file that ztk reads", try h.evalError("font load bad.ttf"));
    try t.expectEqualStrings("file \"../outside.ttf\" is outside the app folder", try h.evalError("font load ../outside.ttf"));
    try t.expect(std.mem.startsWith(u8, try h.evalError("font load none.ttf"), "cannot read \"none.ttf\""));
    try t.expectEqualStrings("bad option \"-size\": must be -family", try h.evalError("font load brand.ttf -size 3"));
    try t.expectEqualStrings("wrong # args: should be \"font load fileName ?-family name?\"", try h.evalError("font load"));
    try t.expectEqualStrings("the family name is empty", try h.evalError("font load brand.ttf -family {}"));
}

test "font fuzz: changed and cut font files of the app never trap, and a bad one adds no face (#756)" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const faces0 = fonts.faces.items.len;
    const f0 = try ttf.Face.init(regular);
    _ = f0;
    var prng = std.Random.DefaultPrng.init(0x756);
    const rnd = prng.random();
    // The table directory, and the tables name, OS/2, head, hhea, and maxp
    // that the face reads first.
    const ntab = std.mem.readInt(u16, regular[4..6], .big);
    const dir_len = 12 + @as(usize, ntab) * 16;
    var regions: [8]struct { off: usize, len: usize } = undefined;
    var nreg: usize = 0;
    regions[nreg] = .{ .off = 0, .len = dir_len };
    nreg += 1;
    var i: usize = 0;
    while (i < ntab) : (i += 1) {
        const rec = regular[12 + i * 16 ..][0..16];
        for ([_]*const [4]u8{ "name", "OS/2", "head", "hhea", "maxp" }) |tag| if (std.mem.eql(u8, rec[0..4], tag)) {
            const off = std.mem.readInt(u32, rec[8..12], .big);
            const len = std.mem.readInt(u32, rec[12..16], .big);
            regions[nreg] = .{ .off = off, .len = @min(len, 256) };
            nreg += 1;
        };
    }
    var loaded: usize = 0;
    var k: usize = 0;
    while (k < 1500) : (k += 1) {
        const r = regions[k % nreg];
        // Each tenth file is cut short instead.
        const len = if (k % 10 == 9) rnd.uintLessThan(usize, regular.len) else regular.len;
        const copy = try t.allocator.dupe(u8, regular[0..len]);
        if (len == regular.len) {
            var c: usize = 0;
            while (c < 4) : (c += 1) {
                const pos = r.off + rnd.uintLessThan(usize, r.len);
                copy[pos] = if (c % 2 == 0) 0xff else rnd.int(u8);
            }
        }
        const before = fonts.faces.items.len;
        // `addFile` owns `copy` either way.
        _ = fonts.addFile(copy, if (k % 2 == 0) "Fuzz" else null, null, null) catch {
            try t.expectEqual(before, fonts.faces.items.len);
            continue;
        };
        loaded += 1;
        // A face that loads draws text with no trap.
        const font = try fonts.get(.{ .family = "Fuzz", .size = 14 }, 1);
        var cp: u21 = 32;
        while (cp < 127) : (cp += 1) _ = font.advance(font.glyph(cp));
        if (fonts.faces.items.len > 100) break;
    }
    try t.expect(loaded > 0);
    try t.expect(fonts.faces.items.len > faces0);
}

test "@font-face loads the font files of a sheet, and its family selects them (#756)" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "app/css/fonts");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/css/fonts/brand.ttf", .data = regular });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/heavy.ttf", .data = regular });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/css/brand.css", .data =
        \\@font-face { font-family: "Brand Sans"; src: url(missing.woff2) format("woff2"), url( fonts/brand.ttf ) format("truetype"); }
        \\Label { font-family: "Brand Sans" }
    });
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, "app", &buf);
    var h: testing_h.Harness = .unset;
    try h.initWith(buf[0..n]);
    defer h.deinit();
    // A url is beside the sheet; the first url that loads counts.
    const id = try h.eval("ztk::style load css/brand.css");
    var cmd: [64]u8 = undefined;
    try t.expectEqualStrings("", try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style diagnostics {s}", .{id})));
    try t.expectEqualStrings("Brand Sans", try h.eval("font actual {{Brand Sans} 12} -family"));
    // A sheet of text has its urls in the folder of the app; font-weight
    // replaces the weight of the file.
    _ = try h.eval("ztk::style add {@font-face { font-family: Heavy; src: url('heavy.ttf'); font-weight: 800 }}");
    const heavy = try h.app.fonts.get(.{ .family = "Heavy", .size = 12, .weight = 800 }, 1);
    try t.expectEqual(@as(u16, 400), heavy.face.weight);
    try t.expectEqual(@as(usize, 1), for (h.app.fonts.app_faces.items) |af| {
        if (std.mem.eql(u8, af.family, "Heavy")) break @as(usize, if (af.weight == 800) 1 else 0);
    } else 0);
    // The diagnostics of a rule with no file.
    const bad = try h.eval("ztk::style add {@font-face { font-family: Gone; src: url(gone.ttf) }\n@font-face { font-family: Out; src: url(../x.ttf) }\n@font-face { src: url(a.ttf) }}");
    const diags = try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style diagnostics {s}", .{bad}));
    try t.expect(std.mem.indexOf(u8, diags, "@font-face Gone: cannot read") != null);
    try t.expect(std.mem.indexOf(u8, diags, "@font-face Out: url \"../x.ttf\" is outside the app folder") != null);
    try t.expect(std.mem.indexOf(u8, diags, "@font-face has no font-family") != null);
}

test "@font-face with font-smooth: never draws a pixel font: full and empty pixels only" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "app");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "app/px.ttf", .data = regular });
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, "app", &buf);
    var h: testing_h.Harness = .unset;
    try h.initWith(buf[0..n]);
    defer h.deinit();
    const id = try h.eval("ztk::style add {@font-face { font-family: Px; src: url(px.ttf); font-smooth: never }\n@font-face { font-family: Soft; src: url(px.ttf); font-smooth: auto }}");
    var cmd: [64]u8 = undefined;
    try t.expectEqualStrings("", try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style diagnostics {s}", .{id})));
    const px_font = try h.app.fonts.get(.{ .family = "Px", .size = 13 }, 1);
    const soft = try h.app.fonts.get(.{ .family = "Soft", .size = 13 }, 1);
    try t.expect(px_font.face.pixel);
    try t.expect(!soft.face.pixel);
    const g = px_font.face.glyphIndex('o');
    const hard = try atlas_mod.Atlas.glyphBitmap(t.allocator, px_font, g, 0.25);
    defer hard.deinit(t.allocator);
    for (hard.pixels) |p| try t.expect(p == 0 or p == 255);
    const smooth = try atlas_mod.Atlas.glyphBitmap(t.allocator, soft, g, 0.25);
    defer smooth.deinit(t.allocator);
    var mid: usize = 0;
    for (smooth.pixels) |p| mid += @intFromBool(p != 0 and p != 255);
    try t.expect(mid > 0);
    const bad = try h.eval("ztk::style add {@font-face { font-family: B; src: url(px.ttf); font-smooth: crisp }}");
    const diags = try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style diagnostics {s}", .{bad}));
    try t.expect(std.mem.indexOf(u8, diags, "bad font-smooth") != null);
}

const variable = @embedFile("inter_variable");

/// The box of the points of an outline, in font units.
fn outlineBox(o: ttf.Outline) [4]f32 {
    var b: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
    for (o.points) |p| {
        b[0] = @min(b[0], p.x);
        b[1] = @min(b[1], p.y);
        b[2] = @max(b[2], p.x);
        b[3] = @max(b[3], p.y);
    }
    return b;
}

test "variable Inter: the outline at wght 400 and 700 has the box of the static faces" {
    const gpa = t.allocator;
    const v = try ttf.Face.initVariable(variable);
    try t.expectEqual(@as(u8, 2), v.axes.count);
    try t.expect(v.gvar != null);
    // A face with fvar stays refused by init.
    try t.expectError(error.Unsupported, ttf.Face.init(variable));
    const reg = try ttf.Face.init(regular);
    const bld = try ttf.Face.init(bold);
    var at700: [4]i16 = undefined;
    v.axes.normalize(&.{ std.math.nan(f64), 700 }, &at700);
    var worst: f32 = 0;
    // a, g, n, W, 0, and the composite glyphs é and Å.
    for ([_]u21{ 'a', 'g', 'n', 'W', '0', 0xe9, 0xc5 }) |cp| {
        const g = v.glyphIndex(cp);
        for ([_]struct { face: *const ttf.Face, coords: []const i16 }{
            .{ .face = &reg, .coords = &.{ 0, 0 } },
            .{ .face = &bld, .coords = at700[0..2] },
        }) |c| {
            const want = try c.face.outline(gpa, c.face.glyphIndex(cp));
            defer want.deinit(gpa);
            const got = try v.outlineAt(gpa, g, c.coords);
            defer got.deinit(gpa);
            const a = outlineBox(want);
            const b = outlineBox(got);
            for (a, b) |x, y| worst = @max(worst, @abs(x - y));
            if (tst.verbose()) std.debug.print("U+{X:0>4} {any} {any}\n", .{ cp, a, b });
        }
    }
    try t.expect(worst <= 1);
}

test "variable Inter: advances, kerning, and the x height at wght 700 equal Inter Bold" {
    const v = try ttf.Face.initVariable(variable);
    const bld = try ttf.Face.init(bold);
    var at: [4]i16 = undefined;
    v.axes.normalize(&.{ std.math.nan(f64), 700 }, &at);
    const coords = at[0..2];
    // The advance of each code point of the Basic Latin and Latin-1 blocks.
    var worst: f32 = 0;
    var cp: u21 = 0x20;
    while (cp < 0x100) : (cp += 1) {
        const g = v.glyphIndex(cp);
        if (g == 0) continue;
        const want: f32 = @floatFromInt(bld.advance(bld.glyphIndex(cp)));
        worst = @max(worst, @abs(v.advanceAt(g, coords) - want));
    }
    if (tst.verbose()) std.debug.print("advance: worst {d}\n", .{worst});
    // The static face comes from the sources of the design, rounded to
    // whole units, so the two can differ by one unit.
    try t.expect(worst <= 1);
    // At the default the advance has no delta.
    try t.expectEqual(@as(f32, @floatFromInt(v.advance(v.glyphIndex('W')))), v.advanceAt(v.glyphIndex('W'), &.{ 0, 0 }));
    // The kerning of some pairs.
    var kern_worst: f32 = 0;
    var kerned: usize = 0;
    for ([_][2]u21{ .{ 'A', 'V' }, .{ 'T', 'o' }, .{ 'T', 'y' }, .{ 'L', 'T' }, .{ 'F', 'a' }, .{ 'V', 'a' }, .{ 'y', '.' }, .{ 'r', ',' } }) |pair| {
        const want: f32 = @floatFromInt(bld.kerning(bld.glyphIndex(pair[0]), bld.glyphIndex(pair[1])));
        const got = v.kerningAt(v.glyphIndex(pair[0]), v.glyphIndex(pair[1]), coords);
        const plain: f32 = @floatFromInt(v.kerning(v.glyphIndex(pair[0]), v.glyphIndex(pair[1])));
        if (tst.verbose()) std.debug.print("kern {u}{u}: bold {d} at 700 {d} default {d}\n", .{ pair[0], pair[1], want, got, plain });
        if (want != 0) kerned += 1;
        kern_worst = @max(kern_worst, @abs(got - want));
    }
    try t.expect(kerned >= 4);
    try t.expect(kern_worst <= 0.5);
    // The x height of OS/2 (sxHeight, byte 86) and the delta of MVAR.
    const want_x: f32 = @floatFromInt(xHeightOf(bold));
    const got_x = @as(f32, @floatFromInt(xHeightOf(variable))) + v.metricDelta("xhgt", coords);
    if (tst.verbose()) std.debug.print("x height: bold {d} at 700 {d}\n", .{ want_x, got_x });
    try t.expect(@abs(got_x - want_x) <= 1);
    try t.expectEqual(@as(f32, 0), v.metricDelta("hasc", coords));
}

/// sxHeight of the OS/2 table of a font file.
fn xHeightOf(data: []const u8) i16 {
    const n = std.mem.readInt(u16, data[4..6], .big);
    for (0..n) |i| {
        const rec = data[12 + i * 16 ..][0..16];
        if (!std.mem.eql(u8, rec[0..4], "OS/2")) continue;
        const off = std.mem.readInt(u32, rec[8..12], .big);
        return std.mem.readInt(i16, data[off + 86 ..][0..2], .big);
    }
    return 0;
}

test "variable Inter: Fonts.get gives a font for each weight" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    var last: i32 = 0;
    var seen: [4]*font_mod.Font = undefined;
    for ([_]u16{ 400, 500, 600, 700 }, 0..) |w, k| {
        const f = try fonts.get(.{ .family = "Inter", .size = 14, .weight = w }, 1);
        try t.expect(f == try fonts.get(.{ .family = "Inter", .size = 14, .weight = w }, 1));
        for (seen[0..k]) |s| try t.expect(s != f);
        seen[k] = f;
        // The advance of n grows with the weight.
        const adv = f.advance(f.glyph('n'));
        try t.expect(adv > last);
        last = adv;
    }
    // 700 has the advance of Inter Bold, within one unit.
    const bld = try ttf.Face.init(bold);
    const want = bld.advance(bld.glyphIndex('n'));
    try t.expect(@abs(last - want) <= 1);
}

/// The ink of one line of black text on an image of 240 by 40 pixels:
/// the sum of the darkness of its pixels.
fn inkOf(desc: font_mod.FontDesc, text: []const u8) !u64 {
    var s: Setup = undefined;
    try s.init();
    defer s.deinit();
    s.scene.reset(240, 40);
    var b = scene_mod.Builder.init(t.allocator, &s.scene, 1);
    try s.line(&b, desc, 1, text, 4, 28, col(0, 255));
    var img: @import("../render/renderer.zig").Image = .{
        .width = s.scene.width,
        .height = s.scene.height,
        .pixels = try t.allocator.alloc(u8, @as(usize, s.scene.width) * s.scene.height * 4),
    };
    defer t.allocator.free(img.pixels);
    @memset(img.pixels, 0);
    cpu.render(&s.scene, &s.atlas, &img);
    // The render fills each pixel, so the ink is the darkness of the
    // red channel under the black text.
    var ink: u64 = 0;
    var k: usize = 0;
    while (k < img.pixels.len) : (k += 4) ink += 255 - img.pixels[k];
    return ink;
}

test "text: bold monospace text has more ink than regular, at the same width (ztk#1473)" {
    const text = "Heading bold 0123";
    const thin = try inkOf(.{ .family = "Mono", .size = 13 }, text);
    const heavy = try inkOf(.{ .family = "Mono", .size = 13, .weight = 700 }, text);
    if (tst.verbose()) std.debug.print("mono ink: regular {d} bold {d}\n", .{ thin, heavy });
    try t.expect(thin > 0);
    // The bold weight of JetBrains Mono has about a third more ink.
    try t.expect(heavy * 10 > thin * 12);
    // The advances stay the same: the face is monospace at each weight.
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const r = try fonts.get(.{ .family = "Mono", .size = 13 }, 1);
    const b = try fonts.get(.{ .family = "Mono", .size = 13, .weight = 700 }, 1);
    try t.expect(r != b);
    try t.expectEqual(r.advance(r.glyph('m')), b.advance(b.glyph('m')));
    try t.expectEqual(r.advance(r.glyph('i')), b.advance(b.glyph('i')));
}

test "text: a typed key damages its line and the status line, not the lines below" {
    // An editor: a text of 40 lines with tags, and a status line under it
    // that shows the place of the cursor. Before the walk of
    // renderer.sceneDamage found the quads equal again, the typed glyph and
    // the changed status line damaged each quad between them.
    const renderer = @import("../render/renderer.zig");
    var h: tst.Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x600
        \\text .t -wrap word -font {Courier 12}
        \\label .s -text 1.0 -anchor w
        \\pack .s -side bottom -fill x
        \\pack .t -fill both -expand 1
        \\.t tag configure h -foreground red
        \\for {set i 1} {$i <= 40} {incr i} { .t insert end "Line $i has some words of text.\n" }
        \\for {set i 1} {$i <= 40} {incr i 5} { .t tag add h $i.0 "$i.0 lineend" }
        \\bind .t <KeyRelease> { .s configure -text [.t index insert] }
        \\focus -force .t
        \\.t mark set insert 3.4
        \\update
    );
    const gpa = t.allocator;
    const before = try gpa.dupe(scene_mod.Quad, (h.app.render.last orelse return error.NoFrame).scene.quads.items);
    defer gpa.free(before);
    _ = try h.eval("ztk::inject . key e; update");
    try t.expectEqualStrings("3.5", try h.eval(".s cget -text"));
    const after = (h.app.render.last orelse return error.NoFrame).scene.quads.items;
    try t.expect(after.len > before.len);
    const w: u32 = @intCast(try std.fmt.parseInt(i64, try h.eval("winfo width ."), 10));
    const hh: u32 = @intCast(try std.fmt.parseInt(i64, try h.eval("winfo height ."), 10));
    var d: renderer.Damage = .{};
    renderer.sceneDamage(before, after, w, hh, &d);
    // Line 3, the status line, and the scroll bar: less than a quarter
    // of 400x600. The text below line 3 is more than half of the window.
    const px = d.pixels();
    tst.noteIf(px * 4 > @as(u64, w) * hh, "damage {d} px of {d}x{d}", .{ px, w, hh });
    try t.expect(px * 4 <= @as(u64, w) * hh);
}

test "text: the family Mono of fontconfig is the monospace face, as Tk on X11 gives" {
    var h: tst.Harness = undefined;
    try h.init();
    defer h.deinit();
    // wish 8.6.16 on Linux: 1 for each, and the family of the monospace font.
    for ([_][]const u8{ "Mono", "mono", "Monospace" }) |fam| {
        var buf: [96]u8 = undefined;
        try t.expectEqualStrings("1", try h.eval(try std.fmt.bufPrint(&buf, "font metrics {{{s} 13}} -fixed", .{fam})));
        try t.expectEqualStrings("JetBrains Mono", try h.eval(try std.fmt.bufPrint(&buf, "font actual {{{s} 13}} -family", .{fam})));
    }
    // The width of a text in the face is the same for each name.
    try t.expectEqualStrings("1", try h.eval("expr {[font measure {{JetBrains Mono} 13} iiii] == [font measure {Mono 13} iiii]}"));
}

test "font: an XLFD size that is no finite number, or is too large, does not crash" {
    const Harness = @import("../testing.zig").Harness;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const bad = [_][]const u8{
        "font actual {-*-times-medium-r-*-*-[1e39-*-*-*-*-*-*-*}",
        "font actual {-*-times-medium-r-*-*-[inf-*-*-*-*-*-*-*}",
        "font actual {-*-times-medium-r-*-*-2000000000-*-*-*-*-*-*-*}",
        "font actual {-*-times-medium-r-*-*-*-2000000000-*-*-*-*-*-*}",
        "label .l -font {-*-times-medium-r-*-*-[1e39-*-*-*-*-*-*-*}",
    };
    for (bad) |s| _ = h.eval(s) catch |e| {
        std.debug.print("script: {s}\n", .{s});
        return e;
    };
    _ = try h.eval("font actual {-*-times-medium-r-*-*-[12 0 0 12]-*-*-*-*-*-*-*} -size");
}

/// The first and the last row of a glyph image, from the baseline, with
/// the coverage of half a pixel or more.
fn inkRows(bm: raster.Bitmap) [2]i32 {
    var first: i32 = std.math.maxInt(i32);
    var last: i32 = std.math.minInt(i32);
    for (0..bm.height) |r| {
        const row = bm.pixels[r * bm.width ..][0..bm.width];
        var cover: u32 = 0;
        for (row) |p| cover += p;
        if (cover < 128) continue;
        const y = bm.top + @as(i32, @intCast(r));
        first = @min(first, y);
        last = @max(last, y);
    }
    return .{ first, last };
}

test "atlas: slight hinting puts the x-height and the baseline of each letter on one row" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const letters = "vxozuncesawmr";
    // The sizes 9 to 12 points of ztk#2347 are 12 to 16 pixels.
    for ([_][]const u8{ "system-ui", "Helvetica" }) |family| for (9..18) |px| {
        const size: f32 = @floatFromInt(px);
        const font = try fonts.get(.{ .family = family, .size = size }, 1);
        var want: ?[2]i32 = null;
        for (letters) |ch| {
            const g = font.face.glyphIndex(ch);
            const bm = try atlas_mod.Atlas.glyphBitmapWith(t.allocator, font, g, 0, .{ .hint = .slight });
            defer bm.deinit(t.allocator);
            const plain = try atlas_mod.Atlas.glyphBitmapWith(t.allocator, font, g, 0, .{});
            defer plain.deinit(t.allocator);
            // Slight hinting moves no vertical edge.
            try t.expectEqual(plain.left, bm.left);
            try t.expectEqual(plain.width, bm.width);
            const rows = inkRows(bm);
            if (want) |w| {
                t.expectEqual(w, rows) catch |e| {
                    std.debug.print("{s} {d}: \"{c}\" has the rows {any}, \"{c}\" has {any}\n", .{ family, size, letters[0], w, ch, rows });
                    return e;
                };
            } else want = rows;
        }
    };
}

/// A finder of one face, JetBrains Mono, for each code point it has.
const CoverFinder = struct {
    asked: u32 = 0,
    const fd = @import("../text/fontdir.zig");
    const vt: fd.Finder.VTable = .{ .find = find, .families = families, .cover = cover };
    fn find(_: *anyopaque, _: []const u8, _: u16, _: bool) ?fd.Found {
        return null;
    }
    fn families(_: *anyopaque) []const []const u8 {
        return &.{};
    }
    fn cover(ctx: *anyopaque, cp: u21, color: bool) ?fd.Found {
        const self: *CoverFinder = @ptrCast(@alignCast(ctx));
        if (color) return null;
        self.asked += 1;
        const data = @embedFile("mono_regular");
        const face = @import("../text/ttf.zig").Face.initIndex(data, 0) catch return null;
        if (face.glyphIndex(cp) == 0) return null;
        return .{ .id = 0, .data = data, .index = 0, .family = "JetBrains Mono" };
    }
};

test "shape: a code point that no face has comes from a face of the finder (ztk#2392)" {
    const gpa = std.testing.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    var cf: CoverFinder = .{};
    fonts.finder = .{ .ctx = &cf, .vtable = &CoverFinder.vt };
    const font = try fonts.get(.{ .size = 20 }, 1);
    // U+2500: Inter lacks it, and the face of the finder has it.
    var run = try shape_mod.shape(gpa, font, "a\u{2500}\u{2502}b");
    defer run.deinit(gpa);
    try t.expect(run.glyphs[1].id != 0);
    try t.expectEqual(@as(u8, 2), run.glyphs[1].face);
    try t.expect(run.glyphs[2].id != 0);
    // One question for the block of U+2500 to U+257F.
    try t.expectEqual(@as(u32, 1), cf.asked);
}

test "text: the -locale of a tag and locale of an index at Tk 9.1 (ztk#2387)" {
    var h: testing_h.Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk 8.6 has no -locale of a tag.
    _ = try h.eval("text .t0");
    try t.expectEqualStrings("unknown option \"-locale\"", try h.evalError(".t0 tag configure x -locale en_US"));
    try t.expectEqualStrings("0", try h.eval("expr {[lsearch -index 0 [.t0 tag configure x] -locale] >= 0}"));
    try h.it.setTclVersion(.v9_1);
    // textTag-1.38 and 1.39 of textTag.test of Tk 9.1.
    _ = try h.eval("text .t; .t insert end abcdef; .t tag configure x -locale en_US; .t tag add x 1.0 1.3");
    try t.expectEqualStrings("en_US en_US C", try h.eval("list [.t locale 1.0] [.t locale 1.2] [.t locale 1.3]"));
    _ = try h.eval(".t configure -locale TCL8; .t tag configure x -locale nl_NL");
    try t.expectEqualStrings("nl_NL nl_NL tcl8", try h.eval("list [.t locale 1.0] [.t locale 1.2] [.t locale 1.3]"));
    try t.expectEqualStrings("1", try h.eval("expr {[lsearch -index 0 [.t tag configure x] -locale] >= 0}"));
}

test "text: the subcommand errors of wish (#2400)" {
    var h: tst.Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t");
    const cases = [_][2][]const u8{
        .{ ".t mark x", "1 {bad mark option \"x\": must be gravity, names, next, previous, set, or unset} {TCL LOOKUP INDEX {mark option} x}" },
        .{ ".t edit {}", "1 {ambiguous edit option \"\": must be canundo, canredo, modified, redo, reset, separator, or undo} {TCL LOOKUP INDEX {edit option} {}}" },
        .{ ".t tag r", "1 {ambiguous tag option \"r\": must be add, bind, cget, configure, delete, lower, names, nextrange, prevrange, raise, ranges, or remove} {TCL LOOKUP INDEX {tag option} r}" },
        .{ ".t peer x", "1 {bad peer option \"x\": must be create or names} {TCL LOOKUP INDEX {peer option} x}" },
        .{ ".t debug 0.0", "0 {}" },
    };
    for (cases) |c| {
        var buf: [256]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try std.testing.expectEqualStrings(c[1], try h.eval(s));
    }
}

test "text: an insert with newlines into a view on the line after the last newline makes lines after the buffer, as in wish 8.6 (ztk#692)" {
    var h: tst.Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .a -startline 2
        \\.a insert end "a\nb\nc\n" t1
        \\.a peer create .a.p -startline {} -endline {}
        \\text .c
        \\.c insert end "q\n"
        \\.c configure -startline 3
        \\.c insert end "a\nb"
        \\text .h -startline 2
        \\.h insert end "x"
    );
    try std.testing.expectEqualStrings("{\na\nb\nc\n} {a\nb\nc\n} 4.0 {1.0 4.0}", try h.eval("list [.a.p get 1.0 end] [.a get 1.0 end] [.a index end] [.a tag ranges t1]"));
    try std.testing.expectEqualStrings("{a\n} 2.0", try h.eval("list [.c get 1.0 end] [.c index end]"));
    try std.testing.expectEqualStrings("{} 1.0", try h.eval("list [.h get 1.0 end] [.h index end]"));
}

test "kerning index: each pair of Latin glyphs kerns as the searches give" {
    const gpa = t.allocator;
    // The code points of Basic Latin, Latin-1, and Latin Extended-A.
    var cps: [0x180 - 0x20]u21 = undefined;
    for (&cps, 0..) |*c, i| c.* = @intCast(0x20 + i);
    const v = try ttf.Face.initVariable(variable);
    var at: [4]i16 = undefined;
    v.axes.normalize(&.{ std.math.nan(f64), 700 }, &at);
    const Case = struct { face: ttf.Face, coords: []const i16 };
    const cases = [_]Case{
        .{ .face = try ttf.Face.init(regular), .coords = &.{} },
        .{ .face = try ttf.Face.init(bold), .coords = &.{} },
        .{ .face = v, .coords = &.{} },
        .{ .face = v, .coords = at[0..2] },
    };
    for (cases) |c| {
        var ix = try ttf.KernIndex.build(gpa, &c.face);
        defer ix.deinit(gpa);
        var kerned: usize = 0;
        for (cps) |a| {
            const l = c.face.glyphIndex(a);
            if (l == 0) continue;
            for (cps) |b| {
                const r = c.face.glyphIndex(b);
                if (r == 0) continue;
                const want: f32 = if (c.coords.len > 0) c.face.kerningAt(l, r, c.coords) else @floatFromInt(c.face.kerning(l, r));
                const got = c.face.kerningIndexed(&ix, l, r, c.coords);
                if (want != got) std.debug.print("{u}{u}: want {d} got {d}\n", .{ a, b, want, got });
                try t.expectEqual(want, got);
                if (want != 0) kerned += 1;
            }
        }
        try t.expect(kerned > 1000);
    }
}

test "kerning index: a font measures with the index as with the searches" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    for ([_]u16{ 400, 700 }) |w| {
        const f = try fonts.get(.{ .family = "Inter", .size = 13, .weight = w }, 1);
        try t.expect(f.kern_index != null);
        const text = "AVATAR Tyo LT Wa. Fa, y. r, \u{c5}V \u{153}T";
        const indexed = shape_mod.measure(&fonts, f, text);
        f.kern_index = null;
        f.kern_cache = @splat(.{});
        fonts.clearWidths();
        try t.expectEqual(shape_mod.measure(&fonts, f, text), indexed);
    }
}

test "font: the underline and the strikeout have the place and the thickness of the face" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    // `post` and `OS/2` of the two faces of the package: the underline of
    // Inter is at -348 and 140 thick of 2,048 units, and that of JetBrains
    // Mono at -155 and 50 of 1,000. The strikeouts are at 671 and 320.
    const inter = (try fonts.get(.{ .family = "Inter", .size = 13 }, 1)).faceMetrics();
    try t.expectEqual(@as(i32, -348), inter.underline.top);
    try t.expectEqual(@as(i32, 140), inter.underline.thickness);
    try t.expectEqual(@as(i32, 671), inter.strikeout.top);
    try t.expectEqual(@as(i32, 140), inter.strikeout.thickness);
    const mono = (try fonts.get(.{ .family = "JetBrains Mono", .size = 13 }, 1)).faceMetrics();
    try t.expectEqual(@as(i32, -155), mono.underline.top);
    try t.expectEqual(@as(i32, 50), mono.underline.thickness);
    try t.expectEqual(@as(i32, 320), mono.strikeout.top);
    // The deltas of MVAR: the static bold face has its lines at the values
    // of the variable face at 700.
    const b = try ttf.Face.init(bold);
    const v = (try fonts.get(.{ .family = "Inter", .size = 13, .weight = 700 }, 1)).faceMetrics();
    try t.expect(@abs(v.underline.top - b.underline.top) <= 1);
    try t.expect(@abs(v.underline.thickness - b.underline.thickness) <= 1);
    try t.expect(@abs(v.strikeout.thickness - b.strikeout.thickness) <= 1);
    // Whole logical pixels: 13 px of Inter has 2.2 down and 0.9 thick.
    const small = font_mod.Fonts.metrics(try fonts.get(.{ .family = "Inter", .size = 13 }, 1));
    try t.expectEqual(font_mod.Metrics.Line{ .y = 2, .h = 1 }, small.underline);
    try t.expectEqual(font_mod.Metrics.Line{ .y = -4, .h = 1 }, small.strikeout);
    const large = font_mod.Fonts.metrics(try fonts.get(.{ .family = "Inter", .size = 40 }, 1));
    try t.expectEqual(font_mod.Metrics.Line{ .y = 7, .h = 3 }, large.underline);
    try t.expectEqual(font_mod.Metrics.Line{ .y = -13, .h = 3 }, large.strikeout);
    // At each size the underline is under the baseline and in the line box.
    for (6..80) |size| for ([_][]const u8{ "Inter", "JetBrains Mono" }) |fam| for ([_]u16{ 400, 700 }) |w| {
        const m = font_mod.Fonts.metrics(try fonts.get(.{ .family = fam, .size = @floatFromInt(size), .weight = w }, 1));
        try t.expect(m.underline.y >= 1 and m.underline.h >= 1 and m.strikeout.h >= 1);
        try t.expect(m.underline.y + m.underline.h <= m.descent);
        try t.expect(m.strikeout.y < 0 and m.strikeout.y > -m.ascent);
    };
}

test "font: the underline and the strikeout follow a small line-height" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    // The box of Inter at 13 pixels falls from 17 rows to 13, with 2 rows
    // below the baseline in place of 4.
    const tight = font_mod.Fonts.metrics(try fonts.get(.{ .family = "Inter", .size = 13, .leading = -1 }, 1));
    try t.expectEqual(@as(i32, 13), tight.line_height);
    try t.expectEqual(@as(i32, 2), tight.descent);
    try t.expectEqual(font_mod.Metrics.Line{ .y = 1, .h = 1 }, tight.underline);
    try t.expectEqual(font_mod.Metrics.Line{ .y = -4, .h = 1 }, tight.strikeout);
    // A larger line-height does not move the lines.
    const loose = font_mod.Fonts.metrics(try fonts.get(.{ .family = "Inter", .size = 13, .leading = -2 }, 1));
    try t.expectEqual(font_mod.Metrics.Line{ .y = 2, .h = 1 }, loose.underline);
    try t.expectEqual(font_mod.Metrics.Line{ .y = -4, .h = 1 }, loose.strikeout);
    for (8..80) |size| for ([_][]const u8{ "Inter", "JetBrains Mono" }) |fam| {
        const m = font_mod.Fonts.metrics(try fonts.get(.{ .family = fam, .size = @floatFromInt(size), .leading = -1 }, 1));
        // The space under the baseline goes before the box.
        try t.expect(m.underline.y == 1 or m.underline.y + m.underline.h <= m.descent);
        try t.expect(m.strikeout.y >= -m.ascent and m.strikeout.y + m.strikeout.h <= m.descent);
    };
}

test "font: bad values of post and OS/2 do not cover the text" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const f = try fonts.get(.{ .family = "Inter", .size = 26 }, 1);
    for ([_]i32{ 32767, -32768 }) |top| {
        f.underline = .{ .top = top, .thickness = 32767 };
        f.strikeout = f.underline;
        const m = font_mod.Fonts.metrics(f);
        const most = @divTrunc(m.line_height, 6);
        try t.expectEqual(most, m.underline.h);
        try t.expectEqual(most, m.strikeout.h);
        try t.expect(m.underline.y >= 1 and m.underline.y + most <= m.descent);
        try t.expect(m.strikeout.y >= -m.ascent and m.strikeout.y + most <= m.descent);
    }
}

test "font: the underline of a face with no descent is below the line box" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const data = try t.allocator.dupe(u8, @embedFile("pixel_font"));
    const fam = try fonts.addFile(data, null, null, null);
    const m = font_mod.Fonts.metrics(try fonts.get(.{ .family = fam, .size = 16 }, 1));
    try t.expectEqual(@as(i32, 0), m.descent);
    try t.expectEqual(font_mod.Metrics.Line{ .y = 1, .h = 1 }, m.underline);
}

test "font: a face with no underline of its own gets a line from its line height" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    const f = try fonts.get(.{ .family = "Inter", .size = 26 }, 1);
    f.underline = .{};
    f.strikeout = .{};
    const m = font_mod.Fonts.metrics(f);
    try t.expectEqual(font_mod.Metrics.Line{ .y = 1, .h = @divTrunc(m.line_height + 8, 16) }, m.underline);
    try t.expectEqual(font_mod.Metrics.Line{ .y = -@divTrunc(m.ascent * 3, 10), .h = m.underline.h }, m.strikeout);
}

test "the signs of ztk#630 come from a face of outlines" {
    if (!font_mod.Fonts.embedded) return error.SkipZigTest;
    const gpa = t.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    for ([_][]const u8{ "Inter", "monospace" }) |family| {
        const font = try fonts.get(.{ .family = family, .size = 13 }, 1);
        for ([_]u21{ 0x25D0, 0x275A, 0x21BB, 0x2315, 0x25BE, 0x2715, 0x2699 }) |cp| {
            var f: ?*font_mod.Font = font;
            const hit = while (f) |x| : (f = x.fallback) {
                if (x.system == null and x.face.glyphIndex(cp) != 0) break x;
            } else null;
            try t.expect(hit != null);
            try t.expect(!hit.?.face.hasColor());
        }
    }
    // A code point with Emoji_Presentation=Yes is not in the symbol face,
    // so a color emoji face can draw it with no U+FE0F.
    const sym = try @import("../text/ttf.zig").Face.initIndex(font_mod.Fonts.symbols, 0);
    for ([_]u21{ 0x2B50, 0x26BD, 0x231A, 0x2614 }) |cp| try t.expectEqual(@as(u16, 0), sym.glyphIndex(cp));
    try t.expect(sym.glyphIndex(0x25D0) != 0);
}

test "fontdir: a search takes a face of outlines first only for a sign with a text form" {
    const fontdir = @import("../text/fontdir.zig");
    for ([_]u21{ 0x25D0, 0x2699, 0x2764, 0x2715 }) |cp| try t.expect(fontdir.outlineFirst(cp));
    for ([_]u21{ 0x1F600, 0x2B50, 0x26BD, 0x231A }) |cp| try t.expect(!fontdir.outlineFirst(cp));
}

test "shape: a sign with the emoji selector is no empty box when no face has its color form (ztk#630)" {
    if (!font_mod.Fonts.embedded) return error.SkipZigTest;
    const gpa = t.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    const font = try fonts.get(.{ .family = "Inter", .size = 13 }, 1);
    for ([_][]const u8{ "\u{2699}\u{FE0F}", "\u{2714}\u{FE0F}" }) |s| {
        var run = try shape_mod.shape(gpa, font, s);
        defer run.deinit(gpa);
        try t.expectEqual(@as(usize, 1), run.glyphs.len);
        try t.expect(run.glyphs[0].id != 0);
        try t.expectEqual(@as(u8, 1), run.glyphs[0].face);
    }
}

/// A face of color images with the code points `cps`, sorted, as the
/// glyphs 1, 2, and so on.
fn colorFace(gpa: std.mem.Allocator, cps: []const u32) ![]u8 {
    var cmap: Bytes = .{ .gpa = gpa };
    defer cmap.list.deinit(gpa);
    for ([_]u16{ 0, 1, 3, 10, 0, 12, 12, 0 }) |v| try cmap.int(u16, v);
    for ([_]u32{ @intCast(16 + 12 * cps.len), 0, @intCast(cps.len) }) |v| try cmap.int(u32, v);
    for (cps, 1..) |cp, gid| for ([_]u32{ cp, cp, @intCast(gid) }) |v| try cmap.int(u32, v);
    var px: [4]u8 = .{ 1, 2, 3, 255 };
    const file = try @import("../base/png.zig").encode(gpa, .{ .width = 1, .height = 1, .pixels = &px });
    defer gpa.free(file);
    const tabs = try cbdtTables(gpa, file);
    defer gpa.free(tabs.cblc);
    defer gpa.free(tabs.cbdt);
    var head: [54]u8 = @splat(0);
    head[19] = 16;
    var hhea: [36]u8 = @splat(0);
    hhea[35] = 1;
    return fontFile(gpa, &.{
        .{ .tag = "head", .data = &head },
        .{ .tag = "hhea", .data = &hhea },
        .{ .tag = "maxp", .data = &.{ 0, 1, 0, 0, 0, @intCast(cps.len + 1) } },
        .{ .tag = "hmtx", .data = &.{ 0, 16, 0, 0 } },
        .{ .tag = "cmap", .data = cmap.list.items },
        .{ .tag = "CBLC", .data = tabs.cblc },
        .{ .tag = "CBDT", .data = tabs.cbdt },
    });
}

test "shape: a sign with the emoji selector takes the color image when a face has one (ztk#630)" {
    if (!font_mod.Fonts.embedded) return error.SkipZigTest;
    const gpa = t.allocator;
    const data = try colorFace(gpa, &.{ 0x2699, 0x2714 });
    defer gpa.free(data);
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    try fonts.addFallback(data, 0);
    const font = try fonts.get(.{ .family = "Inter", .size = 13 }, 1);
    // With the selector the color image, and without it the outline.
    for ([_]struct { []const u8, u8 }{
        .{ "\u{2699}\u{FE0F}", 2 },
        .{ "\u{2714}\u{FE0F}", 2 },
        .{ "\u{2699}", 1 },
        .{ "\u{2699}\u{FE0E}", 1 },
    }) |c| {
        var run = try shape_mod.shape(gpa, font, c[0]);
        defer run.deinit(gpa);
        try t.expectEqual(@as(usize, 1), run.glyphs.len);
        try t.expect(run.glyphs[0].id != 0);
        try t.expectEqual(c[1], run.glyphs[0].face);
    }
}

/// The fonts of a system with a face of color images and a face of
/// outlines, which both have the signs with a text form. It gives the
/// outlines first, as the search on Linux does.
const TwoFinder = struct {
    color: []const u8,
    outline: []const u8,
    const fd = @import("../text/fontdir.zig");
    const vt: fd.Finder.VTable = .{ .find = CoverFinder.find, .families = CoverFinder.families, .cover = cover };
    fn cover(ctx: *anyopaque, cp: u21, color: bool) ?fd.Found {
        const self: *TwoFinder = @ptrCast(@alignCast(ctx));
        for ([_][]const u8{ self.outline, self.color }, 0..) |data, id| {
            if (color and id == 0) continue;
            const face = @import("../text/ttf.zig").Face.initIndex(data, 0) catch continue;
            if (face.glyphIndex(cp) != 0) return .{ .id = @intCast(id), .data = data, .index = 0, .family = "x" };
        }
        return null;
    }
};

test "shape: a sign with the emoji selector is in color in each order of the text (ztk#630)" {
    if (!font_mod.Fonts.embedded) return error.SkipZigTest;
    const gpa = t.allocator;
    // The outlines of U+2600, U+2699, and U+2714 are the ones of the symbol
    // face, as DejaVu Sans has them on many systems.
    const data = try colorFace(gpa, &.{ 0x2600, 0x2699, 0x2714, 0x1F600 });
    defer gpa.free(data);
    const gear, const check, const sun, const face = .{ "\u{2699}\u{FE0F}", "\u{2714}\u{FE0F}", "\u{2600}\u{FE0F}", "\u{1F600}" };
    for ([_][5][]const u8{
        .{ gear, check, sun, face, gear },
        .{ face, gear, check, sun, gear },
        // A sign with no selector asks for outlines first.
        .{ "\u{2600}", sun, gear, check, face },
    }, 0..) |order, n| {
        var two: TwoFinder = .{ .color = data, .outline = font_mod.Fonts.symbols };
        var fonts = try font_mod.Fonts.init(gpa);
        defer fonts.deinit();
        fonts.finder = .{ .ctx = &two, .vtable = &TwoFinder.vt };
        const font = try fonts.get(.{ .family = "Inter", .size = 13 }, 1);
        for (order, 0..) |s, k| {
            var run = try shape_mod.shape(gpa, font, s);
            defer run.deinit(gpa);
            var f = font;
            for (0..run.glyphs[0].face) |_| f = f.fallback.?;
            try t.expectEqual(!(n == 2 and k == 0), f.face.hasColor());
            try t.expect(run.glyphs[0].id != 0);
        }
    }
}

test "shape: a font with spacing or tabular digits has a face that came after it (ztk#2595)" {
    const gpa = t.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    // As in a build with no symbol face: the finder gives the first fallback.
    while (fonts.fallbacks.pop()) |face| gpa.destroy(face);
    var cf: CoverFinder = .{};
    fonts.finder = .{ .ctx = &cf, .vtable = &CoverFinder.vt };
    const descs = [_]font_mod.FontDesc{
        .{ .size = 20 },
        .{ .size = 20, .tracking = 2 },
        .{ .size = 20, .leading = 30 },
        .{ .size = 20, .numeric = .tabular },
        .{ .size = 20, .numeric = .tabular, .tracking = 2, .leading = 30 },
    };
    var all: [descs.len]*font_mod.Font = undefined;
    for (descs, &all) |d, *font| font.* = try fonts.get(d, 1);
    // U+2500: Inter lacks it, and the face of the finder has it.
    for (all, 0..) |font, i| {
        errdefer std.debug.print("font {d}\n", .{i});
        var run = try shape_mod.shape(gpa, font, "\u{2500}");
        defer run.deinit(gpa);
        try t.expect(run.glyphs[0].id != 0);
        try t.expectEqual(1, run.glyphs[0].face);
        for (all[0..i]) |other| try t.expect(other != font);
    }
}
