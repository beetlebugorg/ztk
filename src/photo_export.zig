//! `PHOTO data ?-option value ...?` and `PHOTO write fileName ?-option
//! value ...?`: the pixels of a photo as a list of rows of colors, or in
//! the PPM or PNG format. The options, the region of `-from`, the gray of
//! `-grayscale`, and the messages follow the manual page of photo and
//! runs of wish 8.6.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const png = @import("base/png.zig");
const Photo = @import("image.zig").Photo;

const Opts = struct {
    background: ?geom.Color = null,
    format: ?[]const u8 = null,
    from: [4]i64 = .{ 0, 0, 0, 0 },
    from_n: usize = 0,
    gray: bool = false,
};

const opt_names = [_][]const u8{ "-background", "-format", "-from", "-grayscale" };

/// The option that `text` names in full or as the start of one name.
fn optName(text: []const u8) ?[]const u8 {
    var hit: ?[]const u8 = null;
    for (opt_names) |n| {
        if (std.mem.eql(u8, n, text)) return n;
        if (text.len > 1 and std.mem.startsWith(u8, n, text)) {
            if (hit != null) return null;
            hit = n;
        }
    }
    return hit;
}

fn parse(it: *ztcl.Interp, args: []const Value, usage: []const u8) ztcl.Error!Opts {
    var o: Opts = .{};
    var k: usize = 0;
    while (k < args.len) : (k += 1) {
        const given = try it.str(args[k]);
        if (given.len == 0 or given[0] != '-') return it.fail("wrong # args: should be \"{s}\"", .{usage});
        const name = optName(given) orelse {
            // wish 8.6 gives the usage for an unknown option with no value.
            if (k + 1 >= args.len) return it.fail("wrong # args: should be \"{s}\"", .{usage});
            return it.fail("unrecognized option \"{s}\": must be -background, -format, -from, or -grayscale", .{given});
        };
        if (std.mem.eql(u8, name, "-grayscale")) {
            o.gray = true;
        } else if (std.mem.eql(u8, name, "-from")) {
            o.from_n = 0;
            while (k + 1 < args.len and o.from_n < 4) {
                const v = std.fmt.parseInt(i64, std.mem.trim(u8, try it.str(args[k + 1]), " "), 10) catch break;
                if (v < 0) return it.fail("value(s) for the -from option must be non-negative", .{});
                o.from[o.from_n] = v;
                o.from_n += 1;
                k += 1;
            }
            if (o.from_n == 0) return it.fail("the \"-from\" option requires one to four integer values", .{});
        } else {
            if (k + 1 >= args.len) return it.fail("the \"{s}\" option requires a value", .{name});
            k += 1;
            const v = try it.str(args[k]);
            if (name[1] == 'b') {
                o.background = geom.Color.parseTk(v) orelse return it.fail("unknown color name \"{s}\"", .{v});
            } else o.format = v;
        }
    }
    return o;
}

/// The region of the photo: x1, y1, x2, y2, with the end not counted.
/// As wish 8.6 reads `-from`: a missing y is the x of its corner, and
/// with no second corner the region runs to the edges.
fn region(it: *ztcl.Interp, p: *const Photo, o: Opts) ztcl.Error![4]u32 {
    const w: i64 = p.width;
    const h: i64 = p.height;
    var f = o.from;
    if (o.from_n == 1) f[1] = f[0];
    if (o.from_n == 3) f[3] = f[2];
    if (o.from_n < 3) {
        f[2] = w;
        f[3] = h;
    }
    if (o.from_n == 0) {
        f[0] = 0;
        f[1] = 0;
    }
    const x1 = @min(f[0], f[2]);
    const x2 = @max(f[0], f[2]);
    const y1 = @min(f[1], f[3]);
    const y2 = @max(f[1], f[3]);
    if (x2 > w or y2 > h) return it.fail("coordinates for -from option extend outside image", .{});
    return .{ @intCast(x1), @intCast(y1), @intCast(x2), @intCast(y2) };
}

/// -grayscale, which wish 8.6 skips for a region of one column.
fn grayOf(o: Opts, r: [4]u32) bool {
    return o.gray and r[2] - r[0] > 1;
}

/// The color of a pixel for the output: on the background by its alpha,
/// when there is a background, and then as a gray.
fn pixel(p: *const Photo, x: u32, y: u32, o: Opts, gray: bool) [4]u8 {
    const i = (@as(usize, y) * p.width + x) * 4;
    var c = p.pixels[i..][0..4].*;
    if (o.background) |bg| {
        const a: u32 = c[3];
        const bgc = [3]u8{ bg.r, bg.g, bg.b };
        for (0..3) |k| c[k] = @intCast((@as(u32, c[k]) * a + @as(u32, bgc[k]) * (255 - a) + 127) / 255);
        c[3] = 255;
    }
    if (gray) {
        // The weights 11, 16, and 5 of 32, rounded: the grays that wish
        // 8.6 gives for -grayscale.
        const l: u8 = @intCast((@as(u32, c[0]) * 11 + @as(u32, c[1]) * 16 + @as(u32, c[2]) * 5 + 16) / 32);
        c[0] = l;
        c[1] = l;
        c[2] = l;
    }
    return c;
}

const Format = enum { ppm, png };

/// The format of the first word of `-format`; the other words are
/// options of the format, which these formats have none of.
fn formatOf(text: []const u8) ?Format {
    var words = std.mem.tokenizeAny(u8, text, " \t\n");
    const first = words.next() orelse return null;
    if (std.ascii.eqlIgnoreCase(first, "ppm")) return .ppm;
    if (std.ascii.eqlIgnoreCase(first, "png")) return .png;
    return null;
}

/// The bytes of the region in a format, in the arena of `it`.
fn encode(it: *ztcl.Interp, p: *const Photo, o: Opts, r: [4]u32, f: Format) ztcl.Error![]const u8 {
    const a = it.alloc();
    const w = r[2] - r[0];
    const h = r[3] - r[1];
    const gray = grayOf(o, r);
    switch (f) {
        .ppm => {
            const head = try std.fmt.allocPrint(a, "P6\n{d} {d}\n255\n", .{ w, h });
            const out = try a.alloc(u8, head.len + @as(usize, w) * h * 3);
            @memcpy(out[0..head.len], head);
            var n = head.len;
            for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
                const c = pixel(p, @intCast(x), @intCast(y), o, gray);
                @memcpy(out[n..][0..3], c[0..3]);
                n += 3;
            };
            return out;
        },
        .png => {
            const px = try a.alloc(u8, @as(usize, w) * h * 4);
            var n: usize = 0;
            for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
                px[n..][0..4].* = pixel(p, @intCast(x), @intCast(y), o, gray);
                n += 4;
            };
            const bytes = png.encode(a, .{ .width = w, .height = h, .pixels = px }) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return it.fail("couldn't write the PNG: {s}", .{@errorName(e)});
            };
            return bytes;
        },
    }
}

/// `PHOTO data ?-option value ...?`.
pub fn data(it: *ztcl.Interp, p: *const Photo, name: []const u8, args: []const Value) ztcl.Error!Value {
    const usage = try std.fmt.allocPrint(it.alloc(), "{s} data ?-option value ...?", .{name});
    const o = try parse(it, args, usage);
    const fmt: ?Format = if (o.format) |t| (formatOf(t) orelse return it.fail("image string format \"{s}\" is unknown", .{t})) else null;
    const r = try region(it, p, o);
    if (fmt) |f| return ztcl.value.newBytes(it.alloc(), try encode(it, p, o, r, f));
    // A list of rows, each a text of colors as #rrggbb with a space
    // between them. An empty region gives an empty list.
    if (r[2] == r[0] or r[3] == r[1]) return Value.empty;
    const a = it.alloc();
    const gray = grayOf(o, r);
    const rows = try a.alloc(Value, r[3] - r[1]);
    for (rows, r[1]..) |*row, y| {
        var text: std.ArrayListUnmanaged(u8) = .empty;
        for (r[0]..r[2]) |x| {
            const c = pixel(p, @intCast(x), @intCast(y), o, gray);
            if (x > r[0]) try text.append(a, ' ');
            try text.print(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ c[0], c[1], c[2] });
        }
        row.* = .{ .str = text.items };
    }
    return ztcl.value.newList(a, rows);
}

/// `PHOTO write fileName ?-option value ...?`: PPM unless `-format`
/// names another format. The file opens through `open`, so the file
/// capability of the interpreter applies.
pub fn write(it: *ztcl.Interp, p: *const Photo, name: []const u8, args: []const Value) ztcl.Error!Value {
    const usage = try std.fmt.allocPrint(it.alloc(), "{s} write fileName ?-option value ...?", .{name});
    if (args.len < 1) return it.fail("wrong # args: should be \"{s}\"", .{usage});
    const o = try parse(it, args[1..], usage);
    const f: Format = if (o.format) |t| (formatOf(t) orelse return it.fail("image file format \"{s}\" is unknown", .{t})) else .ppm;
    const r = try region(it, p, o);
    const bytes = try encode(it, p, o, r, f);
    _ = try it.evalWords(&.{ .{ .str = "::ztk::priv::writebinary" }, args[0], try ztcl.value.newBytes(it.alloc(), bytes) });
    return Value.empty;
}
