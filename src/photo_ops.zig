//! `ztk::photo`: resize, crop, rotate, flip, and the EXIF orientation of a
//! photo (#900). The operations work on RGBA pixels with ztk's own code,
//! so each platform gives the same pixels. A blend of pixels works on
//! colors times alpha, so a clear pixel gives no dark edge.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const image = @import("image.zig");
const options = @import("options.zig");
const App = @import("app.zig").App;

/// The largest side of a result, as the largest -width of a photo.
const max_side = 8192;

/// RGBA pixels, rows from the top.
pub const Img = struct {
    w: u32,
    h: u32,
    px: []u8,

    fn at(m: Img, x: u32, y: u32) [4]u8 {
        return m.px[(@as(usize, y) * m.w + x) * 4 ..][0..4].*;
    }
};

// ---- The operations ----

/// The pixels of an EXIF orientation from 1 to 8 (2 to 8 turn or mirror
/// the image; 1 keeps it): each pixel of the result at (u, v) comes from
/// one pixel of `src`. 3, 6, and 8 are also the turns by 180, 270, and 90
/// degrees anticlockwise; 2 and 4 the mirrors.
pub fn remap(gpa: std.mem.Allocator, src: Img, orientation: u4) !Img {
    const swap = orientation >= 5;
    const w = if (swap) src.h else src.w;
    const h = if (swap) src.w else src.h;
    const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
    for (0..h) |vv| for (0..w) |uu| {
        const u: u32 = @intCast(uu);
        const v: u32 = @intCast(vv);
        const xy: [2]u32 = switch (orientation) {
            0, 1, 9...15 => .{ u, v },
            2 => .{ src.w - 1 - u, v },
            3 => .{ src.w - 1 - u, src.h - 1 - v },
            4 => .{ u, src.h - 1 - v },
            5 => .{ v, u },
            6 => .{ v, src.h - 1 - u },
            7 => .{ src.w - 1 - v, src.h - 1 - u },
            8 => .{ src.w - 1 - v, u },
        };
        px[(vv * w + uu) * 4 ..][0..4].* = src.at(xy[0], xy[1]);
    };
    return .{ .w = w, .h = h, .px = px };
}

/// The region from (x1, y1) to (x2, y2), the end not counted.
pub fn crop(gpa: std.mem.Allocator, src: Img, x1: u32, y1: u32, x2: u32, y2: u32) !Img {
    const w = x2 - x1;
    const h = y2 - y1;
    const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
    for (0..h) |y| {
        const from = ((y1 + y) * src.w + x1) * 4;
        @memcpy(px[y * w * 4 ..][0 .. @as(usize, w) * 4], src.px[from..][0 .. @as(usize, w) * 4]);
    }
    return .{ .w = w, .h = h, .px = px };
}

pub const Filter = enum { smooth, nearest };

/// `src` at `w` by `h`. `smooth` averages the area under each pixel along
/// an axis that gets smaller, and blends the 2 nearest pixels along an
/// axis that gets larger; one axis and then the other.
pub fn resize(gpa: std.mem.Allocator, src: Img, w: u32, h: u32, filter: Filter) !Img {
    const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
    errdefer gpa.free(px);
    if (filter == .nearest or src.w == 0 or src.h == 0) {
        for (0..h) |y| for (0..w) |x| {
            const sx: u32 = if (src.w == 0) 0 else @intCast(@min(src.w - 1, (x * 2 + 1) * src.w / (2 * w)));
            const sy: u32 = if (src.h == 0) 0 else @intCast(@min(src.h - 1, (y * 2 + 1) * src.h / (2 * h)));
            px[(y * w + x) * 4 ..][0..4].* = if (src.w == 0 or src.h == 0) .{ 0, 0, 0, 0 } else src.at(sx, sy);
        };
        return .{ .w = w, .h = h, .px = px };
    }
    // Colors times alpha, in floats: the source, the rows at the new
    // width, and then the new height.
    const pre = try gpa.alloc([4]f32, @as(usize, src.w) * src.h);
    defer gpa.free(pre);
    for (pre, 0..) |*c, i| c.* = premultiply(src.px[i * 4 ..][0..4].*);
    const mid = try gpa.alloc([4]f32, @as(usize, w) * src.h);
    defer gpa.free(mid);
    const line_in = try gpa.alloc([4]f32, @max(src.w, src.h));
    defer gpa.free(line_in);
    const line_out = try gpa.alloc([4]f32, @max(w, h));
    defer gpa.free(line_out);
    for (0..src.h) |y| {
        resample(pre[y * src.w ..][0..src.w], mid[y * w ..][0..w]);
    }
    for (0..w) |x| {
        for (0..src.h) |y| line_in[y] = mid[y * w + x];
        resample(line_in[0..src.h], line_out[0..h]);
        for (0..h) |y| px[(y * w + x) * 4 ..][0..4].* = unpremultiply(line_out[y]);
    }
    return .{ .w = w, .h = h, .px = px };
}

/// One line of `in` at the length of `out`.
fn resample(in: []const [4]f32, out: [][4]f32) void {
    const n: f64 = @floatFromInt(in.len);
    const m: f64 = @floatFromInt(out.len);
    if (in.len == out.len) {
        @memcpy(out, in);
    } else if (out.len < in.len) {
        // Each new pixel covers in.len / out.len old ones: the average of
        // them, the pixels at the two ends by the part they cover.
        const step = n / m;
        for (out, 0..) |*o, i| {
            const lo = @as(f64, @floatFromInt(i)) * step;
            const hi = lo + step;
            var sum: [4]f64 = .{ 0, 0, 0, 0 };
            var k: usize = @intFromFloat(@floor(lo));
            while (k < in.len and @as(f64, @floatFromInt(k)) < hi) : (k += 1) {
                const kf: f64 = @floatFromInt(k);
                const part = @min(kf + 1, hi) - @max(kf, lo);
                for (0..4) |c| sum[c] += in[k][c] * part;
            }
            for (0..4) |c| o[c] = @floatCast(sum[c] / step);
        }
    } else {
        // The middle of each new pixel, on the old line: a blend of the 2
        // old pixels nearest to it.
        for (out, 0..) |*o, i| {
            const pos = std.math.clamp((@as(f64, @floatFromInt(i)) + 0.5) * n / m - 0.5, 0, n - 1);
            const k: usize = @intFromFloat(@floor(pos));
            const f: f32 = @floatCast(pos - @floor(pos));
            const k2 = @min(k + 1, in.len - 1);
            for (0..4) |c| o[c] = in[k][c] * (1 - f) + in[k2][c] * f;
        }
    }
}

fn premultiply(c: [4]u8) [4]f32 {
    const a: f32 = @as(f32, @floatFromInt(c[3])) / 255;
    return .{ @as(f32, @floatFromInt(c[0])) * a, @as(f32, @floatFromInt(c[1])) * a, @as(f32, @floatFromInt(c[2])) * a, @floatFromInt(c[3]) };
}

fn unpremultiply(c: [4]f32) [4]u8 {
    const a = std.math.clamp(c[3], 0, 255);
    if (a < 0.5) return .{ 0, 0, 0, 0 };
    const k = 255 / a;
    return .{ toByte(c[0] * k), toByte(c[1] * k), toByte(c[2] * k), toByte(a) };
}

fn toByte(v: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(v, 0, 255)));
}

/// `src` turned by `degrees` anticlockwise on the screen. A multiple of 90
/// moves the pixels with `remap`. Another angle gives a box that holds
/// the turned image; each pixel blends the 4 pixels of `src` nearest to
/// its middle turned back, and the place outside `src` is `outside`.
pub fn rotate(gpa: std.mem.Allocator, src: Img, degrees: f64, outside: [4]u8) !Img {
    const turn = @mod(degrees, 360);
    const quarter = @round(turn / 90);
    if (@abs(turn - quarter * 90) < 1e-9) {
        return remap(gpa, src, switch (@as(u32, @intFromFloat(quarter)) % 4) {
            0 => 1,
            1 => 8,
            2 => 3,
            else => 6,
        });
    }
    const r = std.math.degreesToRadians(turn);
    const cs = @cos(r);
    const sn = @sin(r);
    const sw: f64 = @floatFromInt(src.w);
    const sh: f64 = @floatFromInt(src.h);
    // The size of the box, with a small margin for the error of floats.
    const bw = @abs(sw * cs) + @abs(sh * sn);
    const bh = @abs(sw * sn) + @abs(sh * cs);
    const w: u32 = @intFromFloat(@max(1, @ceil(bw - 1e-6)));
    const h: u32 = @intFromFloat(@max(1, @ceil(bh - 1e-6)));
    if (w > max_side or h > max_side) return error.TooLarge;
    const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
    const out_pre = premultiply(outside);
    const ocx = @as(f64, @floatFromInt(w)) / 2;
    const ocy = @as(f64, @floatFromInt(h)) / 2;
    for (0..h) |y| for (0..w) |x| {
        // The middle of the pixel, turned back into `src`: the inverse of
        // the turn that `canvas rotate` makes.
        const dx = @as(f64, @floatFromInt(x)) + 0.5 - ocx;
        const dy = @as(f64, @floatFromInt(y)) + 0.5 - ocy;
        const sx = cs * dx - sn * dy + sw / 2 - 0.5;
        const sy = sn * dx + cs * dy + sh / 2 - 0.5;
        px[(y * w + x) * 4 ..][0..4].* = unpremultiply(sample(src, sx, sy, out_pre));
    };
    return .{ .w = w, .h = h, .px = px };
}

/// The blend of the 4 pixels nearest to (x, y), with `outside` for a
/// place past the edge.
fn sample(src: Img, x: f64, y: f64, outside: [4]f32) [4]f32 {
    const x0 = @floor(x);
    const y0 = @floor(y);
    const fx: f32 = @floatCast(x - x0);
    const fy: f32 = @floatCast(y - y0);
    var sum: [4]f32 = .{ 0, 0, 0, 0 };
    for ([_][3]f32{ .{ 0, 0, (1 - fx) * (1 - fy) }, .{ 1, 0, fx * (1 - fy) }, .{ 0, 1, (1 - fx) * fy }, .{ 1, 1, fx * fy } }) |k| {
        const px = x0 + k[0];
        const py = y0 + k[1];
        const c = if (px < 0 or py < 0 or px >= @as(f64, @floatFromInt(src.w)) or py >= @as(f64, @floatFromInt(src.h)))
            outside
        else
            premultiply(src.at(@intFromFloat(px), @intFromFloat(py)));
        for (0..4) |i| sum[i] += c[i] * k[2];
    }
    return sum;
}

/// The EXIF orientation of the bytes of a JPEG file (the Exif segment
/// APP1) or a PNG file (the chunk eXIf): 1 to 8, or 1 when there is none.
/// The forms come from the specifications of Exif 2.3 (TIFF tag 274) and
/// of PNG 1.2 with its extension eXIf.
pub fn exifOrientation(bytes: []const u8) u4 {
    if (bytes.len > 4 and bytes[0] == 0xff and bytes[1] == 0xd8) {
        var at: usize = 2;
        while (at + 4 <= bytes.len and bytes[at] == 0xff) {
            const marker = bytes[at + 1];
            // The start of the image data: no more headers.
            if (marker == 0xda or marker == 0xd9) break;
            const len = std.mem.readInt(u16, bytes[at + 2 ..][0..2], .big);
            if (len < 2 or at + 2 + len > bytes.len) break;
            const body = bytes[at + 4 .. at + 2 + len];
            if (marker == 0xe1 and body.len > 6 and std.mem.eql(u8, body[0..6], "Exif\x00\x00")) return tiffOrientation(body[6..]);
            at += 2 + len;
        }
        return 1;
    }
    const sig = "\x89PNG\r\n\x1a\n";
    if (bytes.len > 8 and std.mem.eql(u8, bytes[0..8], sig)) {
        var at: usize = 8;
        while (at + 8 <= bytes.len) {
            const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
            const kind = bytes[at + 4 ..][0..4];
            if (at + 12 + @as(usize, len) > bytes.len) break;
            if (std.mem.eql(u8, kind, "eXIf")) return tiffOrientation(bytes[at + 8 ..][0..len]);
            if (std.mem.eql(u8, kind, "IDAT") or std.mem.eql(u8, kind, "IEND")) break;
            at += 12 + len;
        }
    }
    return 1;
}

/// Tag 274 of the first directory of a TIFF structure.
fn tiffOrientation(t: []const u8) u4 {
    if (t.len < 8) return 1;
    const endian: std.builtin.Endian = if (std.mem.eql(u8, t[0..2], "II")) .little else if (std.mem.eql(u8, t[0..2], "MM")) .big else return 1;
    if (std.mem.readInt(u16, t[2..4], endian) != 42) return 1;
    const dir = std.mem.readInt(u32, t[4..8], endian);
    if (@as(usize, dir) + 2 > t.len) return 1;
    const count = std.mem.readInt(u16, t[dir..][0..2], endian);
    for (0..count) |i| {
        const e = @as(usize, dir) + 2 + i * 12;
        if (e + 12 > t.len) return 1;
        if (std.mem.readInt(u16, t[e..][0..2], endian) != 274) continue;
        // A SHORT, in the first 2 bytes of the value.
        if (std.mem.readInt(u16, t[e + 2 ..][0..2], endian) != 3) return 1;
        const v = std.mem.readInt(u16, t[e + 8 ..][0..2], endian);
        return if (v >= 1 and v <= 8) @intCast(v) else 1;
    }
    return 1;
}

// ---- The command ----

const usage = [_][2][]const u8{
    .{ "crop", "src dst x1 y1 x2 y2" },
    .{ "flip", "src dst horizontal|vertical" },
    .{ "orient", "src dst orientation" },
    .{ "orientation", "data" },
    .{ "resize", "src dst width height ?-filter smooth|nearest?" },
    .{ "rotate", "src dst degrees ?-background color?" },
};

fn wrongArgs(it: *ztcl.Interp, sub: []const u8) ztcl.Error {
    for (usage) |u| if (std.mem.eql(u8, u[0], sub)) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::photo {s} {s}\"", .{ sub, u[1] });
    unreachable;
}

fn photo(it: *ztcl.Interp, v: Value) ztcl.Error!*image.Photo {
    const name = try it.str(v);
    const p = App.of(it).images.find(name) orelse return it.fail("image \"{s}\" {s} or is not a photo image", .{ name, options.notExist(it) });
    if (!p.isPhoto()) return it.fail("image \"{s}\" {s} or is not a photo image", .{ name, options.notExist(it) });
    return p;
}

fn imgOf(p: *const image.Photo) Img {
    return .{ .w = p.width, .h = p.height, .px = p.pixels };
}

fn int(it: *ztcl.Interp, v: Value) ztcl.Error!i64 {
    const t = try it.str(v);
    return std.fmt.parseInt(i64, std.mem.trim(u8, t, " \t"), 0) catch options.notInt(it, t);
}

/// `ztk::photo subcommand ?arg ...?`.
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::photo subcommand ?arg ...?\"", .{});
    const given = try it.str(argv[1]);
    var sub: ?[]const u8 = null;
    for (usage) |u| {
        if (std.mem.eql(u8, u[0], given)) {
            sub = u[0];
            break;
        }
        if (given.len > 0 and std.mem.startsWith(u8, u[0], given)) {
            if (sub != null) {
                sub = null;
                break;
            }
            sub = u[0];
        }
    }
    const s = sub orelse return it.fail("unknown or ambiguous subcommand \"{s}\": must be crop, flip, orient, orientation, resize, or rotate", .{given});
    const args = argv[2..];
    const app = App.of(it);
    const gpa = image.pixelGpa(app);
    if (std.mem.eql(u8, s, "orientation")) {
        if (args.len != 1) return wrongArgs(it, s);
        return .{ .int = exifOrientation(try image.binaryBytes(it, args[0])) };
    }
    if (args.len < 2) return wrongArgs(it, s);
    const src = try photo(it, args[0]);
    const dst = try photo(it, args[1]);
    const in = imgOf(src);
    const rest = args[2..];
    const out: Img = if (std.mem.eql(u8, s, "crop")) blk: {
        if (rest.len != 4) return wrongArgs(it, s);
        var c: [4]i64 = undefined;
        for (&c, rest) |*v, a| v.* = try int(it, a);
        if (c[0] < 0 or c[1] < 0 or c[2] > in.w or c[3] > in.h or c[0] > c[2] or c[1] > c[3])
            return it.fail("the region {d} {d} {d} {d} is outside the image of {d} by {d}", .{ c[0], c[1], c[2], c[3], in.w, in.h });
        break :blk try crop(gpa, in, @intCast(c[0]), @intCast(c[1]), @intCast(c[2]), @intCast(c[3]));
    } else if (std.mem.eql(u8, s, "flip")) blk: {
        if (rest.len != 1) return wrongArgs(it, s);
        const how = try it.str(rest[0]);
        const o: u4 = if (std.mem.eql(u8, how, "horizontal")) 2 else if (std.mem.eql(u8, how, "vertical")) 4 else return it.fail("bad direction \"{s}\": must be horizontal or vertical", .{how});
        break :blk try remap(gpa, in, o);
    } else if (std.mem.eql(u8, s, "orient")) blk: {
        if (rest.len != 1) return wrongArgs(it, s);
        const o = try int(it, rest[0]);
        if (o < 1 or o > 8) return it.fail("bad orientation \"{s}\": must be 1 to 8", .{try it.str(rest[0])});
        break :blk try remap(gpa, in, @intCast(o));
    } else if (std.mem.eql(u8, s, "resize")) blk: {
        if (rest.len != 2 and rest.len != 4) return wrongArgs(it, s);
        var filter: Filter = .smooth;
        if (rest.len == 4) {
            const o = try it.str(rest[2]);
            if (!std.mem.eql(u8, o, "-filter")) return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -filter", .{o});
            const f = try it.str(rest[3]);
            filter = std.meta.stringToEnum(Filter, f) orelse return it.fail("bad filter \"{s}\": must be smooth or nearest", .{f});
        }
        var w = try int(it, rest[0]);
        var h = try int(it, rest[1]);
        if (w < 0 or h < 0 or (w == 0 and h == 0)) return it.fail("bad size \"{d} {d}\": the width and the height must be 0 or more, and one more than 0", .{ w, h });
        // Each side past the limit fails here, before the aspect ratio
        // math: a huge side gives a float past the range of i64 (F-07 of
        // the review of 2026-12-18).
        if (w > max_side or h > max_side) return it.fail("the result of {d} by {d} pixels is larger than {d}", .{ w, h, max_side });
        // A 0 keeps the aspect ratio of the source, rounded, at least 1.
        if (w == 0) w = if (in.h == 0) 0 else @max(1, @as(i64, @intFromFloat(@round(@as(f64, @floatFromInt(h)) * @as(f64, @floatFromInt(in.w)) / @as(f64, @floatFromInt(in.h))))));
        if (h == 0) h = if (in.w == 0) 0 else @max(1, @as(i64, @intFromFloat(@round(@as(f64, @floatFromInt(w)) * @as(f64, @floatFromInt(in.h)) / @as(f64, @floatFromInt(in.w))))));
        if (w > max_side or h > max_side) return it.fail("the result of {d} by {d} pixels is larger than {d}", .{ w, h, max_side });
        break :blk try resize(gpa, in, @intCast(w), @intCast(h), filter);
    } else blk: {
        // rotate
        if (rest.len != 1 and rest.len != 3) return wrongArgs(it, s);
        const dt = try it.str(rest[0]);
        const deg = std.fmt.parseFloat(f64, std.mem.trim(u8, dt, " \t")) catch return it.fail("expected floating-point number but got \"{s}\"", .{dt});
        if (!std.math.isFinite(deg)) return it.fail("expected floating-point number but got \"{s}\"", .{dt});
        var outside: [4]u8 = .{ 0, 0, 0, 0 };
        if (rest.len == 3) {
            const o = try it.str(rest[1]);
            if (!std.mem.eql(u8, o, "-background")) return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -background", .{o});
            const ct = try it.str(rest[2]);
            const c = geom.Color.parseTk(ct) orelse return @import("options.zig").colorError(it, ct);
            outside = .{ c.r, c.g, c.b, 255 };
        }
        break :blk rotate(gpa, in, deg, outside) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.TooLarge => return it.fail("the turned image is larger than {d} pixels on a side", .{max_side}),
        };
    };
    image.replacePixels(app, dst, out.w, out.h, out.px, src.density);
    return Value.empty;
}

// ---- Tests of the operations ----

fn testImg(w: u32, h: u32) !Img {
    const px = try std.testing.allocator.alloc(u8, @as(usize, w) * h * 4);
    for (0..@as(usize, w) * h) |i| px[i * 4 ..][0..4].* = .{ @intCast(i), @intCast(i * 2), 0, 255 };
    return .{ .w = w, .h = h, .px = px };
}

test "the 8 orientations of a 3 by 2 image, and 4 turns by 90 give the image back" {
    const a = std.testing.allocator;
    const src = try testImg(3, 2);
    defer a.free(src.px);
    // The first row of each result, by the index of the source pixel
    // (0 1 2 on the top row, 3 4 5 below).
    const first = [_][]const u8{ &.{ 0, 1, 2 }, &.{ 2, 1, 0 }, &.{ 5, 4, 3 }, &.{ 3, 4, 5 }, &.{ 0, 3 }, &.{ 3, 0 }, &.{ 5, 2 }, &.{ 2, 5 } };
    for (first, 1..) |want, o| {
        const r = try remap(a, src, @intCast(o));
        defer a.free(r.px);
        for (want, 0..) |idx, x| try std.testing.expectEqual(idx, r.px[x * 4]);
    }
    var cur = try remap(a, src, 1);
    for (0..4) |_| {
        const next = try rotate(a, cur, 90, .{ 0, 0, 0, 0 });
        a.free(cur.px);
        cur = next;
    }
    defer a.free(cur.px);
    try std.testing.expectEqualSlices(u8, src.px, cur.px);
}

test "resize: smooth averages a 4 by 1 to 2 by 1 and keeps a flat color; nearest picks pixels" {
    const a = std.testing.allocator;
    var px = [_]u8{ 0, 0, 0, 255, 100, 0, 0, 255, 200, 0, 0, 255, 250, 0, 0, 255 };
    const src: Img = .{ .w = 4, .h = 1, .px = &px };
    const r = try resize(a, src, 2, 1, .smooth);
    defer a.free(r.px);
    try std.testing.expectEqual(@as(u8, 50), r.px[0]);
    try std.testing.expectEqual(@as(u8, 225), r.px[4]);
    const n = try resize(a, src, 2, 1, .nearest);
    defer a.free(n.px);
    try std.testing.expectEqual(@as(u8, 100), n.px[0]);
    try std.testing.expectEqual(@as(u8, 250), n.px[4]);
    // A clear pixel next to red: the blend keeps the red and halves the alpha.
    var px2 = [_]u8{ 255, 0, 0, 255, 0, 0, 0, 0 };
    const half = try resize(a, .{ .w = 2, .h = 1, .px = &px2 }, 1, 1, .smooth);
    defer a.free(half.px);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 128 }, half.px[0..4]);
}

test "exifOrientation reads a JPEG and a PNG in both byte orders" {
    // A JPEG with an APP1 Exif segment, little-endian TIFF, tag 274 = 6.
    const tiff_le = "II\x2a\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00";
    const app1 = "Exif\x00\x00" ++ tiff_le;
    const jpeg = "\xff\xd8\xff\xe1" ++ [_]u8{ 0, app1.len + 2 } ++ app1 ++ "\xff\xda\x00\x02";
    try std.testing.expectEqual(@as(u4, 6), exifOrientation(jpeg));
    const tiff_be = "MM\x00\x2a\x00\x00\x00\x08\x00\x01\x01\x12\x00\x03\x00\x00\x00\x01\x00\x08\x00\x00\x00\x00\x00\x00";
    const png = "\x89PNG\r\n\x1a\n" ++ [_]u8{ 0, 0, 0, tiff_be.len } ++ "eXIf" ++ tiff_be ++ "\x00\x00\x00\x00" ++ "\x00\x00\x00\x00IEND\xae\x42\x60\x82";
    try std.testing.expectEqual(@as(u4, 8), exifOrientation(png));
    try std.testing.expectEqual(@as(u4, 1), exifOrientation("\xff\xd8\xff\xd9"));
    try std.testing.expectEqual(@as(u4, 1), exifOrientation("not an image"));
}
