//! `PHOTO data ?-option value ...?` and `PHOTO write fileName ?-option
//! value ...?`: the pixels of a photo as a list of rows of colors, or in
//! the PPM, PNG, or GIF format, or a lossless WebP (an addition of ztk). The options, the region of `-from`, the gray of
//! `-grayscale`, and the messages follow the manual page of photo and
//! runs of wish 8.6.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const png = @import("base/png.zig");
const webp = @import("base/webp.zig");
const gif = @import("base/gif.zig");
const Photo = @import("image.zig").Photo;
const list = @import("photo_list.zig");

const Opts = struct {
    background: ?geom.Color = null,
    format: ?[]const u8 = null,
    from: [4]i64 = .{ 0, 0, 0, 0 },
    from_n: usize = 0,
    gray: bool = false,
    /// The file name of `write`: the first word with no '-', before or
    /// after the options, as ParseSubcommandOptions of Tk takes it.
    name: ?Value = null,
    /// The value of -metadata, which Tcl 9 mode takes.
    metadata: ?Value = null,
};

const opt_names = [_][]const u8{ "-background", "-format", "-from", "-grayscale", "-metadata" };

/// The option that `text` names in full or as the start of one name.
/// -metadata is an option of Tk 9 alone.
fn optName(text: []const u8, tcl9: bool) ?[]const u8 {
    var hit: ?[]const u8 = null;
    for (opt_names[0 .. opt_names.len - @intFromBool(!tcl9)]) |n| {
        if (std.mem.eql(u8, n, text)) return n;
        if (text.len > 1 and std.mem.startsWith(u8, n, text)) {
            if (hit != null) return null;
            hit = n;
        }
    }
    return hit;
}

fn parse(it: *ztcl.Interp, args: []const Value, usage: []const u8, want_name: bool) ztcl.Error!Opts {
    var o: Opts = .{};
    var k: usize = 0;
    while (k < args.len) : (k += 1) {
        const given = try it.str(args[k]);
        if (given.len == 0 or given[0] != '-') {
            if (!want_name or o.name != null) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s}\"", .{usage});
            o.name = args[k];
            continue;
        }
        const tcl9 = it.tcl9();
        const name = optName(given, tcl9) orelse {
            if (tcl9) return it.fail("unrecognized option \"{s}\": must be -background, -format, -from, -grayscale, or -metadata", .{given});
            // wish 8.6 gives the usage for an unknown option with no value.
            if (k + 1 >= args.len) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s}\"", .{usage});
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
            if (name[1] == 'm') {
                o.metadata = args[k];
            } else if (name[1] == 'b') {
                o.background = geom.Color.parseTk(v) orelse return @import("options.zig").colorError(it, v);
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

/// What -background and -grayscale do to a region. Runs of wish 8.6 on
/// regions of one and more columns, with and without alpha, give these
/// rules. `alpha` is a pixel of the region with an alpha below 255.
const Plan = struct {
    /// Each pixel on the background by its alpha.
    blend: bool,
    gray: bool,
    /// A GIF keeps index 0 for the pixels with an alpha of 0.
    clear: bool,

    fn of(p: *const Photo, o: Opts, r: [4]u32) Plan {
        const wide = r[2] - r[0] > 1;
        const alpha = regionAlpha(p, r);
        const blend = o.background != null and alpha and (wide or !o.gray);
        const gray = o.gray and (wide or (alpha and o.background == null));
        return .{ .blend = blend, .gray = gray, .clear = !blend and !(gray and !alpha) };
    }
};

fn regionAlpha(p: *const Photo, r: [4]u32) bool {
    for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
        if (p.pixels[(y * p.width + x) * 4 + 3] != 255) return true;
    };
    return false;
}

/// The color of a pixel for the output. With -grayscale the pixel and the
/// background turn gray first; then the pixel goes on the background by
/// its alpha. The rounding of each step is the one that fits the results
/// of wish 8.6 at alphas from 1 to 254 on three backgrounds.
fn pixel(p: *const Photo, x: u32, y: u32, o: Opts, pl: Plan) [4]u8 {
    const i = (@as(usize, y) * p.width + x) * 4;
    var c = p.pixels[i..][0..4].*;
    var bgc: [3]u8 = if (o.background) |bg| .{ bg.r, bg.g, bg.b } else .{ 0, 0, 0 };
    if (pl.gray) {
        c = grayOf(c);
        bgc = grayOf(bgc ++ [1]u8{255})[0..3].*;
    }
    if (pl.blend) {
        // The distance to the background, by the part that is clear, with
        // the fraction dropped toward zero.
        const clear: i32 = 255 - @as(i32, c[3]);
        for (0..3) |k| {
            const d: i32 = @as(i32, c[k]) - bgc[k];
            c[k] = @intCast(@as(i32, c[k]) - @divTrunc(d * clear, 255));
        }
        c[3] = 255;
    }
    return c;
}

/// The weights 11, 16, and 5 of 32, rounded: the grays that wish 8.6
/// gives for -grayscale.
fn grayOf(c: [4]u8) [4]u8 {
    const l: u8 = @intCast((@as(u32, c[0]) * 11 + @as(u32, c[1]) * 16 + @as(u32, c[2]) * 5 + 16) / 32);
    return .{ l, l, l, c[3] };
}

const Format = enum { ppm, png, gif, webp };

/// The format whose name starts `-format`, with any case: wish 8.6
/// accepts `gif89a`, `ppmx`, and `png -alpha 1`, and ignores the rest of the
/// text, as these formats have no options for output.
/// The text after the last '.' of the last part of a path, or "".
fn extension(path: []const u8) []const u8 {
    const base = path[if (std.mem.lastIndexOfScalar(u8, path, '/')) |i| i + 1 else 0..];
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return "";
    return base[dot + 1 ..];
}

fn formatOf(text: []const u8) ?Format {
    if (text.len == 0) return null;
    inline for (.{ .{ "ppm", Format.ppm }, .{ "png", Format.png }, .{ "gif", Format.gif }, .{ "webp", Format.webp } }) |f| {
        if (std.ascii.startsWithIgnoreCase(text, f[0])) return f[1];
    }
    return null;
}

/// The bytes of the region in a format, in the arena of `it`.
fn encode(it: *ztcl.Interp, p: *const Photo, o: Opts, r: [4]u32, f: Format) ztcl.Error![]const u8 {
    const a = it.alloc();
    const w = r[2] - r[0];
    const h = r[3] - r[1];
    const pl = Plan.of(p, o, r);
    switch (f) {
        .ppm => {
            const head = try std.fmt.allocPrint(a, "P6\n{d} {d}\n255\n", .{ w, h });
            const out = try a.alloc(u8, head.len + @as(usize, w) * h * 3);
            @memcpy(out[0..head.len], head);
            var n = head.len;
            for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
                const c = pixel(p, @intCast(x), @intCast(y), o, pl);
                @memcpy(out[n..][0..3], c[0..3]);
                n += 3;
            };
            return out;
        },
        .png, .webp => {
            const px = try a.alloc(u8, @as(usize, w) * h * 4);
            var n: usize = 0;
            for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
                px[n..][0..4].* = pixel(p, @intCast(x), @intCast(y), o, pl);
                n += 4;
            };
            // WebP, an addition of ztk: a lossless VP8L (base/webp.zig).
            if (f == .webp) return webp.encode(a, .{ .width = w, .height = h, .pixels = px }) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return it.fail("couldn't write the WebP: {s}", .{@errorName(e)});
            };
            const phys = if (it.tcl9()) try metaPhys(it, p, o) else null;
            const bytes = png.encodePhys(a, .{ .width = w, .height = h, .pixels = px }, phys) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return it.fail("couldn't write the PNG: {s}", .{@errorName(e)});
            };
            return bytes;
        },
        .gif => return encodeGif(it, p, o, r, pl),
    }
}

/// The color of a clear pixel in the table of a GIF, as wish 8.6 writes it.
const clear_color = [3]u8{ 0xd9, 0xd9, 0xd9 };

/// A GIF of the region, as runs of wish 8.6 give it. With `Plan.clear`,
/// index 0 of the table is for the pixels with an alpha of 0, in a
/// GIF89a; without it, the file is a GIF87a with no clear index. The
/// colors follow in the order of their first pixel; a pixel with some
/// alpha keeps its color.
fn encodeGif(it: *ztcl.Interp, p: *const Photo, o: Opts, r: [4]u32, pl: Plan) ztcl.Error![]const u8 {
    const a = it.alloc();
    const w = r[2] - r[0];
    const h = r[3] - r[1];
    if (w > std.math.maxInt(u16) or h > std.math.maxInt(u16)) return it.fail("image too large for the GIF format", .{});
    const clear = pl.clear;
    var palette: std.ArrayListUnmanaged([3]u8) = .empty;
    var seen: std.AutoHashMapUnmanaged([3]u8, u8) = .empty;
    if (clear) try palette.append(a, clear_color);
    const indices = try a.alloc(u8, @as(usize, w) * h);
    var n: usize = 0;
    for (r[1]..r[3]) |y| for (r[0]..r[2]) |x| {
        const c = pixel(p, @intCast(x), @intCast(y), o, pl);
        if (clear and c[3] == 0) {
            indices[n] = 0;
        } else {
            const rgb = [3]u8{ c[0], c[1], c[2] };
            const got = try seen.getOrPut(a, rgb);
            if (!got.found_existing) {
                if (palette.items.len == 256) return it.fail("too many colors", .{});
                got.value_ptr.* = @intCast(palette.items.len);
                try palette.append(a, rgb);
            }
            indices[n] = got.value_ptr.*;
        }
        n += 1;
    };
    return gif.encode(a, .{
        .width = @intCast(w),
        .height = @intCast(h),
        .indices = indices,
        .palette = palette.items,
        .transparent = if (clear) 0 else null,
        .comment = if (it.tcl9()) try metaComment(it, p, o) else null,
    });
}

/// The key "comment" of -metadata of the call, else of the photo: Tk 9
/// writes it in a comment block of a GIF (tkImgGIF.c at core-9-1-0).
fn metaComment(it: *ztcl.Interp, p: *const Photo, o: Opts) ztcl.Error!?[]const u8 {
    const md: Value = o.metadata orelse .{ .str = p.metadata };
    const words = try it.list(md);
    var k: usize = 0;
    var found: ?Value = null;
    while (k + 1 < words.len) : (k += 2) {
        if (std.mem.eql(u8, try it.str(words[k]), "comment")) found = words[k + 1];
    }
    const v = found orelse return null;
    return try @import("image.zig").binaryBytes(it, v);
}

/// The pHYs chunk of the keys DPI and aspect of -metadata of the call,
/// else of the photo, as WritePNG of Tk 9 writes it: with DPI, the pixels
/// per meter; with only aspect, the unit 0 and 1000 on the short axis.
fn metaPhys(it: *ztcl.Interp, p: *const Photo, o: Opts) ztcl.Error!?png.Phys {
    const md: Value = o.metadata orelse .{ .str = p.metadata };
    const words = try it.list(md);
    var dpi: ?f64 = null;
    var aspect: ?f64 = null;
    var k: usize = 0;
    while (k + 1 < words.len) : (k += 2) {
        const key = try it.str(words[k]);
        if (std.mem.eql(u8, key, "DPI")) dpi = try it.real(words[k + 1]);
        if (std.mem.eql(u8, key, "aspect")) aspect = try it.real(words[k + 1]);
    }
    const ratio = aspect orelse 1.0;
    if (!(ratio > 0)) return null;
    if (dpi) |d| {
        if (!(d > 0)) return null;
        const x = std.math.lossyCast(u32, @round(d / 0.0254));
        return .{ .unit = 1, .x = x, .y = std.math.lossyCast(u32, @round(@as(f64, @floatFromInt(x)) * ratio)) };
    }
    if (aspect == null) return null;
    if (ratio >= 1) return .{ .unit = 0, .x = 1000, .y = std.math.lossyCast(u32, @round(1000 * ratio)) };
    return .{ .unit = 0, .x = std.math.lossyCast(u32, @round(1000 / ratio)), .y = 1000 };
}

/// `PHOTO data ?-option value ...?`.
pub fn data(it: *ztcl.Interp, p: *const Photo, name: []const u8, args: []const Value) ztcl.Error!Value {
    const usage = try std.fmt.allocPrint(it.alloc(), "{s} data ?-option value ...?", .{name});
    const o = try parse(it, args, usage, false);
    if (it.tcl9()) {
        // Tk 9: the format "default" when none is given, and the list
        // format of photo_list.zig.
        const text = o.format orelse "default";
        if (list.isDefault(text)) {
            const r = try region(it, p, o);
            const w: usize = r[2] - r[0];
            const h: usize = r[3] - r[1];
            const pl = Plan.of(p, o, r);
            const raw = o.background == null and !o.gray;
            const px = try it.alloc().alloc(u8, w * h * 4);
            for (0..h) |yy| for (0..w) |xx| {
                const x: u32 = @intCast(r[0] + xx);
                const y: u32 = @intCast(r[1] + yy);
                px[(yy * w + xx) * 4 ..][0..4].* = if (raw) p.pixels[(@as(usize, y) * p.width + x) * 4 ..][0..4].* else pixel(p, x, y, o, pl);
            };
            return list.write(it, text, px, w, h);
        }
    }
    const fmt: ?Format = if (o.format) |t| (formatOf(t) orelse return it.fail("image string format \"{s}\" is unknown", .{t})) else null;
    const r = try region(it, p, o);
    if (fmt) |f| return ztcl.value.newBytes(it.alloc(), try encode(it, p, o, r, f));
    // A list of rows, each a text of colors as #rrggbb with a space
    // between them. An empty region gives an empty list.
    if (r[2] == r[0] or r[3] == r[1]) return Value.empty;
    const a = it.alloc();
    const pl = Plan.of(p, o, r);
    const rows = try a.alloc(Value, r[3] - r[1]);
    for (rows, r[1]..) |*row, y| {
        var text: std.ArrayListUnmanaged(u8) = .empty;
        for (r[0]..r[2]) |x| {
            const c = pixel(p, @intCast(x), @intCast(y), o, pl);
            if (x > r[0]) try text.append(a, ' ');
            try text.print(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ c[0], c[1], c[2] });
        }
        row.* = .{ .str = text.items };
    }
    return ztcl.value.newList(a, rows);
}

/// `PHOTO write fileName ?-option value ...?`: the format of `-format`,
/// else of the extension of the file name, as GetExtension of
/// tkImgPhoto.c guesses it, else PPM. The file opens through `open`, so the file
/// capability of the interpreter applies.
pub fn write(it: *ztcl.Interp, p: *const Photo, name: []const u8, args: []const Value) ztcl.Error!Value {
    const usage = try std.fmt.allocPrint(it.alloc(), "{s} write fileName ?-option value ...?", .{name});
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s}\"", .{usage});
    const o = try parse(it, args, usage, true);
    const file = o.name orelse return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s}\"", .{usage});
    // Tk 9 has the format "default", which writes no file.
    if (it.tcl9() and list.isDefault(o.format orelse extension(try it.str(file)))) return it.fail("image file format \"default\" has no file writing capability", .{});
    const f: Format = if (o.format) |t| (formatOf(t) orelse return it.fail("image file format \"{s}\" is unknown", .{t})) else formatOf(extension(try it.str(file))) orelse .ppm;
    const r = try region(it, p, o);
    const bytes = try encode(it, p, o, r, f);
    _ = try it.evalWords(&.{ .{ .str = "::ztk::priv::writebinary" }, file, try ztcl.value.newBytes(it.alloc(), bytes) });
    return Value.empty;
}
