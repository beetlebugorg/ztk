//! The "default" image format of Tk 9: a photo as a list of rows of
//! colors. The read side takes a color as a Tk color name or `#RGB`,
//! with an alpha suffix `@A` (0 to 1) or `#X`/`#XX`, as `#RGBA` or
//! `#RRGGBBAA`, or as a list of 3 or 4 integers. The write side gives
//! `#rrggbb`, `#rrggbbaa`, or lists of 4 integers (`-colorformat rgb`,
//! `rgba`, or `list`). The match checks that each row has the same
//! count of colors, and that the first color parses. The rules and the
//! messages follow ParseFormatOptions, StringMatchDef, StringWriteDef,
//! ParseColor, ParseColorAsList, ParseColorAsHex, and
//! ParseColorAsStandard of generic/tkImgListFormat.c at core-9-1-0.
//! ztk uses this format in Tcl 9 mode only.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const Value = ztcl.Value;

/// The longest color text that the format reads.
const max_color_len = 99;

pub const ColorFormat = enum { rgb, rgba, list };

/// True when the text of `-format` names this format: it starts with
/// "default", in any case, as MatchStringFormat of tkImgPhoto.c compares
/// the start of the text with the name.
pub fn isDefault(format: []const u8) bool {
    return std.ascii.startsWithIgnoreCase(format, "default");
}

fn badOption(it: *ztcl.Interp, word: []const u8, allowed: bool) ztcl.Error {
    if (allowed) return it.fail("bad format option \"{s}\": must be -colorformat", .{word});
    return it.fail("bad format option \"{s}\": no options allowed", .{word});
}

/// The color format of the text of `-format`: the format name first,
/// then the options. `allowed` is false for a read, which takes no
/// option.
pub fn formatOptions(it: *ztcl.Interp, format: ?[]const u8, allowed: bool) ztcl.Error!ColorFormat {
    var cf: ColorFormat = .rgb;
    const text = format orelse return cf;
    const words = try it.list(.{ .str = text });
    var k: usize = 0;
    var first = true;
    while (k < words.len) : (k += 1) {
        const w = try it.str(words[k]);
        if (w.len == 0 or w[0] != '-') {
            if (first) {
                first = false;
                continue;
            }
            return badOption(it, w, allowed);
        }
        first = false;
        if (!allowed or !std.mem.eql(u8, w, "-colorformat")) return badOption(it, w, allowed);
        k += 1;
        if (k >= words.len) return it.fail("the \"{s}\" option requires a value", .{w});
        const v = try it.str(words[k]);
        cf = std.meta.stringToEnum(ColorFormat, v) orelse return it.fail("bad color format \"{s}\": must be rgb, rgba, or list", .{v});
    }
    return cf;
}

/// StringMatchDef: the width and height of the data, or null when it is
/// not this format. An error is a match that failed with a message,
/// which Tk gives as the error of the command.
pub fn match(it: *ztcl.Interp, data: Value) ztcl.Error!?[2]u32 {
    const rows = try it.list(data);
    if (rows.len == 0) return .{ 0, 0 };
    var cols: usize = 0;
    for (rows, 0..) |row, y| {
        const n = (try it.list(row)).len;
        if (y == 0) cols = n else if (n != cols) return it.fail("invalid row # {d}: all rows must have the same number of elements", .{y});
    }
    const first = try it.list(rows[0]);
    if (first.len == 0) return null;
    const t = try it.str(first[0]);
    if (t.len > max_color_len) return null;
    _ = try parseColor(it, t);
    if (cols > std.math.maxInt(u32) or rows.len > std.math.maxInt(u32)) return null;
    return .{ @intCast(cols), @intCast(rows.len) };
}

/// StringReadDef: the RGBA pixels of the data, from `gpa`, after a
/// match. The format text takes no option.
pub fn read(it: *ztcl.Interp, gpa: std.mem.Allocator, data: Value, format: ?[]const u8) ztcl.Error!struct { width: u32, height: u32, pixels: []u8 } {
    _ = try formatOptions(it, format, false);
    const rows = try it.list(data);
    if (rows.len == 0) return .{ .width = 0, .height = 0, .pixels = &.{} };
    const cols = (try it.list(rows[0])).len;
    if (cols == 0) return .{ .width = 0, .height = 0, .pixels = &.{} };
    if (cols > 8192 or rows.len > 8192) return it.fail("photo image dimensions exceed Tcl memory limits", .{});
    const px = try gpa.alloc(u8, cols * rows.len * 4);
    errdefer gpa.free(px);
    var n: usize = 0;
    for (rows) |row| {
        const cells = try it.list(row);
        if (cells.len != cols) return it.fail("invalid row # {d}: all rows must have the same number of elements", .{n / (cols * 4)});
        for (cells) |c| {
            px[n..][0..4].* = try parseColor(it, try it.str(c));
            n += 4;
        }
    }
    return .{ .width = @intCast(cols), .height = @intCast(rows.len), .pixels = px };
}

/// StringWriteDef: the rows of a region of RGBA pixels, `w` wide, in
/// the color format of `format`.
pub fn write(it: *ztcl.Interp, format: ?[]const u8, px: []const u8, w: usize, h: usize) ztcl.Error!Value {
    const cf = try formatOptions(it, format, true);
    if (w == 0 or h == 0) return Value.empty;
    const a = it.alloc();
    const rows = try a.alloc(Value, h);
    for (rows, 0..) |*row, y| {
        var text: std.ArrayListUnmanaged(u8) = .empty;
        for (0..w) |x| {
            const c = px[(y * w + x) * 4 ..][0..4];
            if (x > 0) try text.append(a, ' ');
            switch (cf) {
                .rgb => try text.print(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ c[0], c[1], c[2] }),
                .rgba => try text.print(a, "#{x:0>2}{x:0>2}{x:0>2}{x:0>2}", .{ c[0], c[1], c[2], c[3] }),
                .list => try text.print(a, "{{{d} {d} {d} {d}}}", .{ c[0], c[1], c[2], c[3] }),
            }
        }
        row.* = .{ .str = text.items };
    }
    return ztcl.value.newList(a, rows);
}

/// ParseColor: one color as red, green, blue, and alpha. The empty
/// text is a clear black.
pub fn parseColor(it: *ztcl.Interp, spec: []const u8) ztcl.Error![4]u8 {
    if (spec.len == 0) return .{ 0, 0, 0, 0 };
    if (spec.len > max_color_len) return it.fail("invalid color", .{});
    if (spec[0] == '#') return asHex(it, spec);
    if (asList(spec)) |c| return c;
    return asStandard(it, spec);
}

/// strtol of C with base 0: the value and the count of bytes it reads,
/// 0 when no number starts the text.
fn strtol(t: []const u8) struct { v: i64, len: usize } {
    var i: usize = 0;
    while (i < t.len and std.ascii.isWhitespace(t[i])) i += 1;
    var neg = false;
    if (i < t.len and (t[i] == '+' or t[i] == '-')) {
        neg = t[i] == '-';
        i += 1;
    }
    var base: u8 = 10;
    if (i + 1 < t.len and t[i] == '0' and (t[i + 1] == 'x' or t[i + 1] == 'X') and i + 2 < t.len and std.ascii.isHex(t[i + 2])) {
        base = 16;
        i += 2;
    } else if (i < t.len and t[i] == '0') base = 8;
    const start = i;
    var v: i64 = 0;
    while (i < t.len) : (i += 1) {
        const d = std.fmt.charToDigit(t[i], base) catch break;
        v = std.math.add(i64, std.math.mul(i64, v, base) catch std.math.maxInt(i64), d) catch std.math.maxInt(i64);
    }
    if (i == start) return .{ .v = 0, .len = 0 };
    return .{ .v = if (neg) -v else v, .len = i };
}

/// ParseColorAsList: 3 or 4 integers from 0 to 255, with white space
/// between them.
fn asList(spec: []const u8) ?[4]u8 {
    var vals: [4]u8 = .{ 0, 0, 0, 255 };
    var pos: usize = 0;
    while (pos < spec.len and std.ascii.isWhitespace(spec[pos])) pos += 1;
    var i: usize = 0;
    while (i < 4 and pos < spec.len) : (i += 1) {
        const r = strtol(spec[pos..]);
        if (r.v < 0 or r.v > 255) return null;
        vals[i] = @intCast(r.v);
        pos += r.len;
        while (pos < spec.len and std.ascii.isWhitespace(spec[pos])) pos += 1;
    }
    if (i < 3 or pos < spec.len) return null;
    return vals;
}

/// ParseColorAsHex: `#RGBA` and `#RRGGBBAA`; other texts are Tk colors.
fn asHex(it: *ztcl.Interp, spec: []const u8) ztcl.Error![4]u8 {
    const d = spec[1..];
    if (d.len != 4 and d.len != 8) return asStandard(it, spec);
    for (d) |ch| if (!std.ascii.isHex(ch)) return asStandard(it, spec);
    const v = std.fmt.parseInt(u32, d, 16) catch unreachable;
    if (d.len == 4) return .{
        @intCast((v >> 12) * 0x11),
        @intCast(((v >> 8) & 0xf) * 0x11),
        @intCast(((v >> 4) & 0xf) * 0x11),
        @intCast((v & 0xf) * 0x11),
    };
    return .{ @truncate(v >> 24), @truncate(v >> 16), @truncate(v >> 8), @truncate(v) };
}

/// ParseColorAsStandard: a Tk color, then an alpha suffix after the
/// last '@', or else after the last '#' that does not start the text.
fn asStandard(it: *ztcl.Interp, spec: []const u8) ztcl.Error![4]u8 {
    const cut: usize = std.mem.lastIndexOfScalar(u8, spec, '@') orelse blk: {
        const h = std.mem.lastIndexOfScalar(u8, spec, '#') orelse break :blk spec.len;
        break :blk if (h == 0) spec.len else h;
    };
    const c = geom.Color.parseTk(spec[0..cut]) orelse return it.fail("invalid color name \"{s}\"", .{spec});
    const suffix = spec[cut..];
    var alpha: u8 = 255;
    if (suffix.len > 0 and suffix[0] == '@') {
        const f = ztcl.value.parseDouble(suffix[1..]) orelse return it.fail("invalid alpha suffix \"{s}\": expected floating-point value", .{suffix});
        if (!(f >= 0 and f <= 1)) return it.fail("invalid alpha suffix \"{s}\": value must be in the range from 0 to 1", .{suffix});
        alpha = @intFromFloat(@floor(f * 255 + 0.5));
    } else if (suffix.len > 0) {
        const hex = suffix[1..];
        if (hex.len < 1 or hex.len > 2) return it.fail("invalid alpha suffix \"{s}\"", .{suffix});
        for (hex) |ch| if (!std.ascii.isHex(ch)) return it.fail("invalid alpha suffix \"{s}\": expected hex digit", .{suffix});
        const v = std.fmt.parseInt(u8, hex, 16) catch unreachable;
        alpha = if (hex.len == 1) v * 0x11 else v;
    }
    return .{ c.r, c.g, c.b, alpha };
}

