//! Tests of the CFF outlines (`text/cff.zig`). The two fonts are subsets:
//! `cff-cid.otf` of Noto Sans CJK, a CID-keyed font with 6 Font DICTs
//! and subroutines, and `cff-plain.otf` of Inter, with one Private DICT.
//! The count of the contours, the signed area, and the bounds of each
//! glyph come from the pens of fontTools on the cubic curves of the same
//! files (docs/references/rendering.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ttf = @import("../text/ttf.zig");
const font_mod = @import("../text/font.zig");
const fontdir = @import("../text/fontdir.zig");
const raster = @import("../text/raster.zig");
const cff_text = @import("../text/cff.zig");
const t = std.testing;

const cid = @embedFile("cff-cid.otf");
const plain = @embedFile("cff-plain.otf");

/// A code point, its contours, its area, and its bounds in font units.
const Want = struct { u21, usize, f64, f64, f64, f64, f64 };

const cid_want = [_]Want{
    .{ 0x0041, 2, 141993.0, 4.00, 0.00, 604.00, 733.00 },
    .{ 0x0067, 3, 177403.1, 51.00, -250.00, 550.00, 557.00 },
    .{ 0x0026, 3, 182015.8, 36.00, -13.00, 663.00, 746.00 },
    .{ 0x4f60, 4, 266954.2, 16.00, -81.00, 959.00, 836.00 },
    .{ 0x597d, 3, 276368.4, 43.00, -82.00, 963.00, 840.00 },
    .{ 0x6c38, 3, 243071.1, 34.00, -78.00, 965.00, 838.00 },
    .{ 0x9f8d, 5, 378142.8, 42.00, -79.00, 967.00, 840.00 },
    .{ 0x3042, 3, 247623.1, 109.00, -50.00, 905.00, 794.00 },
    .{ 0x30ab, 1, 179014.5, 109.00, -27.00, 855.00, 787.00 },
    .{ 0xd55c, 5, 238884.6, 52.00, -58.00, 885.00, 826.00 },
    .{ 0xae00, 2, 254208.0, 50.00, -67.00, 870.00, 788.00 },
    .{ 0x3002, 2, 40724.7, 42.00, -61.00, 347.00, 244.00 },
};

const plain_want = [_]Want{
    .{ 0x0041, 2, 642421.2, 52.00, 0.00, 1361.00, 1490.00 },
    .{ 0x0042, 3, 815642.8, 180.00, 0.00, 1224.00, 1490.00 },
    .{ 0x0051, 2, 813305.8, 122.00, -140.00, 1444.00, 1510.00 },
    .{ 0x0052, 2, 747082.1, 180.00, 0.00, 1256.00, 1490.00 },
    .{ 0x0067, 2, 738446.8, 104.00, -442.00, 1098.00, 1132.00 },
    .{ 0x0061, 2, 549371.2, 90.00, -26.00, 992.00, 1132.00 },
    .{ 0x0065, 2, 556711.4, 104.00, -24.00, 1094.00, 1132.00 },
    .{ 0x0073, 1, 460159.4, 108.00, -24.00, 979.00, 1132.00 },
    .{ 0x0026, 3, 769044.7, 104.00, -20.00, 1287.00, 1504.00 },
    .{ 0x0040, 2, 1193607.1, 122.00, -395.00, 1856.00, 1438.00 },
    .{ 0x0025, 5, 711799.4, 230.00, -29.00, 1781.00, 1514.00 },
    .{ 0x0038, 3, 726776.9, 122.00, -20.00, 1145.00, 1510.00 },
    .{ 0x00e9, 3, 607867.4, 104.00, -24.00, 1094.00, 1558.00 },
};

fn cross(a: ttf.Point, b: ttf.Point) f64 {
    return @as(f64, a.x) * b.y - @as(f64, b.x) * a.y;
}

/// The signed area of an outline whose off-curve points each have an
/// on-curve point on both sides, and the bounds of 16 points of each curve.
fn measure(o: ttf.Outline) struct { area: f64, box: [4]f64 } {
    var area: f64 = 0;
    var box: [4]f64 = .{ 1e9, 1e9, -1e9, -1e9 };
    var first: usize = 0;
    for (o.contour_ends) |e| {
        const n = e - first + 1;
        for (0..n) |i| {
            const p = o.points[first + i];
            if (!p.on_curve) continue;
            const q = o.points[first + (i + 1) % n];
            const r = o.points[first + (i + 2) % n];
            area += if (q.on_curve) cross(p, q) / 2 else (2 * cross(p, q) + 2 * cross(q, r) + cross(p, r)) / 6;
            for (0..17) |k| {
                const u = @as(f64, @floatFromInt(k)) / 16;
                const v = 1 - u;
                const x = if (q.on_curve) @as(f64, p.x) else v * v * p.x + 2 * u * v * q.x + u * u * r.x;
                const y = if (q.on_curve) @as(f64, p.y) else v * v * p.y + 2 * u * v * q.y + u * u * r.y;
                box = .{ @min(box[0], x), @min(box[1], y), @max(box[2], x), @max(box[3], y) };
            }
        }
        first = @as(usize, e) + 1;
    }
    return .{ .area = area, .box = box };
}

test "cff: the outlines of a CID-keyed and of a plain font" {
    for ([_][]const u8{ cid, plain }, [_][]const Want{ &cid_want, &plain_want }) |data, list| {
        const f = try ttf.Face.init(data);
        for (list) |w| {
            const o = try f.outline(t.allocator, f.glyphIndex(w[0]));
            defer o.deinit(t.allocator);
            const got = measure(o);
            t.expectEqual(w[1], o.contour_ends.len) catch |e| {
                std.debug.print("U+{x}\n", .{w[0]});
                return e;
            };
            // The quadratic curves change the area by less than 0.05%.
            try t.expectApproxEqAbs(w[2], got.area, @abs(w[2]) * 0.0005);
            for ([4]f64{ w[3], w[4], w[5], w[6] }, got.box) |a, b| try t.expectApproxEqAbs(a, b, 0.6);
        }
    }
}

/// The coverage of a glyph at 20 pixels, from an image of 8 times the size.
/// The rasterizer replaces a curve by lines with an error of up to 0.1
/// pixels, which depends on how a font splits its curves. The larger image
/// makes that error 8 times smaller.
fn coverage(f: ttf.Face, cp: u21) ![40][40]f32 {
    const o = try f.outline(t.allocator, f.glyphIndex(cp));
    defer o.deinit(t.allocator);
    const b = try raster.rasterize(t.allocator, o, 160.0 / 2048.0, 0);
    defer b.deinit(t.allocator);
    var out: [40][40]f32 = @splat(@splat(0));
    for (0..b.height) |y| for (0..b.width) |x| {
        const px = @divFloor(b.left + @as(i32, @intCast(x)), 8) + 5;
        const py = @divFloor(b.top + @as(i32, @intCast(y)), 8) + 30;
        out[@intCast(py)][@intCast(px)] += @as(f32, @floatFromInt(b.pixels[y * b.width + x])) / 64;
    };
    return out;
}

test "cff: the glyph images of the CFF Inter are those of the TrueType Inter" {
    const c = try ttf.Face.init(plain);
    const g = try ttf.Face.init(@embedFile("inter_regular"));
    for (plain_want) |w| {
        const a = try coverage(c, w[0]);
        const b = try coverage(g, w[0]);
        var most: f32 = 0;
        var ink: f32 = 0;
        for (a, b) |ra, rb| for (ra, rb) |p, q| {
            most = @max(most, @abs(p - q));
            ink += p;
        };
        // The exact coverage of the two files differs by up to 5 levels.
        if (most > 8 or ink < 255) {
            std.debug.print("U+{x}: {d} levels, ink {d}\n", .{ w[0], most, ink });
            return error.TestUnexpectedResult;
        }
    }
}

test "cff: a font file of the app and the index of the installed fonts read it" {
    var fonts = try font_mod.Fonts.init(t.allocator);
    defer fonts.deinit();
    try t.expectEqualStrings("Ztk Test CJK", try fonts.addFile(try t.allocator.dupe(u8, cid), null, null, null));
    const f = try fonts.get(.{ .family = "Ztk Test CJK", .size = 16 }, 1);
    try t.expect(f.face.cff != null);
    try t.expect(f.advance(f.glyph(0x4f60)) == 1000);
    var infos: [2]fontdir.Info = undefined;
    try t.expectEqual(@as(usize, 1), fontdir.readFaces(plain, &infos));
}

test "cff fuzz: changed and cut bytes never trap" {
    for ([_][]const u8{ cid, plain }) |data| {
        const copy = try t.allocator.dupe(u8, data);
        defer t.allocator.free(copy);
        const f0 = try ttf.Face.init(copy);
        const at = @intFromPtr(f0.cff.?.table.ptr) - @intFromPtr(copy.ptr);
        const len = f0.cff.?.table.len;
        var prng = std.Random.DefaultPrng.init(0x1035);
        const rnd = prng.random();
        for (0..4000) |n| {
            var pos: [4]usize = undefined;
            var old: [4]u8 = undefined;
            // One to four bytes, half of the time in the headers.
            const k = 1 + n % 4;
            for (pos[0..k], old[0..k]) |*p, *o| {
                p.* = at + rnd.uintLessThan(usize, if (n % 2 == 0) @min(len, 400) else len);
                o.* = copy[p.*];
                copy[p.*] = if (n % 3 == 0) 0xff else rnd.int(u8);
            }
            if (ttf.Face.init(copy)) |f| {
                for (0..f.glyph_count) |g| {
                    if (f.outline(t.allocator, @intCast(g))) |o| o.deinit(t.allocator) else |_| {}
                }
            } else |_| {}
            var i = k;
            while (i > 0) : (i -= 1) copy[pos[i - 1]] = old[i - 1];
        }
        // A cut table: each read checks the length.
        const cff_mod = @import("../text/cff.zig");
        for (0..len) |n| {
            const c = cff_mod.Cff.parse(f0.cff.?.table[0..n], f0.units_per_em) catch continue;
            for (0..f0.glyph_count) |g| {
                if (c.outline(t.allocator, @intCast(g))) |o| o.deinit(t.allocator) else |_| {}
            }
        }
    }
}

/// A CFF table with one glyph, whose charstring is `code`, and one
/// global subroutine that calls itself.
fn oneGlyph(buf: *[256]u8, code: []const u8) []const u8 {
    const head = "\x01\x00\x04\x01" ++ // the header
        "\x00\x01\x01\x01\x02a" ++ // the names
        "\x00\x01\x01\x01\x05\x1c\x00\x1b\x11" ++ // CharStrings, set below
        "\x00\x00" ++ // the strings
        "\x00\x01\x01\x01\x03\x20\x1d"; // callgsubr with -107
    comptime std.debug.assert(head.len == 28);
    @memcpy(buf[0..head.len], head);
    // The offset of the charstrings is the length of the parts before.
    buf[17] = head.len;
    const index = [_]u8{ 0, 1, 1, 1, @intCast(1 + code.len) };
    @memcpy(buf[head.len..][0..index.len], &index);
    @memcpy(buf[head.len + index.len ..][0..code.len], code);
    return buf[0 .. head.len + index.len + code.len];
}

test "cff: the operators of a charstring, and the limits" {
    const cff_mod = @import("../text/cff.zig");
    var buf: [256]u8 = undefined;
    // 10 20 rmoveto, 30 hlineto, 40 vlineto, endchar: with the width 5.
    {
        const c = try cff_mod.Cff.parse(oneGlyph(&buf, &.{ 144, 149, 159, 21, 169, 6, 179, 7, 14 }), 1000);
        const o = try c.outline(t.allocator, 0);
        defer o.deinit(t.allocator);
        try t.expectEqualSlices(ttf.Point, &.{ .{ .x = 10, .y = 20, .on_curve = true }, .{ .x = 40, .y = 20, .on_curve = true }, .{ .x = 40, .y = 60, .on_curve = true } }, o.points);
        try t.expectEqualSlices(u16, &.{2}, o.contour_ends);
    }
    // The units of the face scale the outline.
    {
        const c = try cff_mod.Cff.parse(oneGlyph(&buf, &.{ 149, 159, 21, 169, 6, 14 }), 2000);
        const o = try c.outline(t.allocator, 0);
        defer o.deinit(t.allocator);
        try t.expectApproxEqAbs(@as(f32, 20), o.points[0].x, 1e-3);
        try t.expectApproxEqAbs(@as(f32, 80), o.points[1].x, 1e-3);
    }
    // hflex: 7 numbers give two curves that end at the first height.
    {
        const c = try cff_mod.Cff.parse(oneGlyph(&buf, &.{ 139, 139, 21, 149, 149, 144, 149, 149, 149, 149, 12, 34, 14 }), 1000);
        const o = try c.outline(t.allocator, 0);
        defer o.deinit(t.allocator);
        const last = o.points[o.points.len - 1];
        try t.expectApproxEqAbs(@as(f32, 60), last.x, 1e-3);
        try t.expectApproxEqAbs(@as(f32, 0), last.y, 1e-3);
    }
    const bad = [_][]const u8{
        &.{ 32, 29 }, // a subroutine that calls itself
        &.{10}, // a call with no number
        &.{ 32, 10 }, // a local subroutine that is not there
        &.{ 139, 139, 12, 12 }, // a division by 0
        &.{ 21, 14 }, // rmoveto with no number
        &.{ 28, 1 }, // a cut number
        &@as([49]u8, @splat(139)), // more than 48 numbers
        &.{ 139, 139, 139, 139, 14 }, // endchar with an accented character
    };
    for (bad) |code| {
        const c = try cff_mod.Cff.parse(oneGlyph(&buf, code), 1000);
        try t.expectError(error.BadFont, c.outline(t.allocator, 0));
    }
}

test "cff: the matrix of a Font DICT with and without that of the Top DICT" {
    const one: [6]f64 = .{ 1, 0, 0, 1, 0, 0 };
    const full: [6]f64 = .{ 0.001, 0, 0, 0.001, 0, 0 };
    const Case = struct { ?[6]f64, ?[6]f64 };
    // The Top DICT and the Font DICT. Each pair gives the identity.
    for ([_]Case{ .{ null, null }, .{ null, one }, .{ null, full }, .{ full, null }, .{ full, one }, .{ one, full } }) |c| {
        const m = try cff_text.Matrix.of(c[0], c[1], 1000);
        try t.expectApproxEqAbs(@as(f32, 1), m.a, 1e-6);
        try t.expectApproxEqAbs(@as(f32, 1), m.d, 1e-6);
        try t.expectEqual(@as(f32, 0), m.b);
    }
    const half = try cff_text.Matrix.of(null, .{ 0.5, 0, 0, 0.5, 10, 0 }, 2000);
    try t.expectApproxEqAbs(@as(f32, 1), half.a, 1e-6);
    try t.expectApproxEqAbs(@as(f32, 20), half.e, 1e-4);
}
