//! Typed values of declarations: colors, lengths, and box sides. The
//! color forms are #rgb, #rgba, #rrggbb, #rrggbbaa, rgb(), rgba(), hsl(),
//! hsla(), `transparent`, and the 148 named colors of CSS Color Level 4.
//! `currentColor` and `var()` are not colors here. The style system
//! resolves them before it calls `parseColor`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const Token = @import("token.zig").Token;
const colors = @import("colors.zig");

pub const Unit = enum { px, pt, em, rem, percent };
pub const Length = struct { value: f32, unit: Unit };

fn hexDigit(c: u8) ?u8 {
    return std.fmt.charToDigit(c, 16) catch null;
}

fn parseHash(text: []const u8) ?geom.Color {
    var d: [8]u8 = undefined;
    if (text.len != 3 and text.len != 4 and text.len != 6 and text.len != 8) return null;
    for (text, 0..) |c, i| d[i] = hexDigit(c) orelse return null;
    if (text.len <= 4) {
        const a: u8 = if (text.len == 4) d[3] * 17 else 255;
        return .{ .r = d[0] * 17, .g = d[1] * 17, .b = d[2] * 17, .a = a };
    }
    const a: u8 = if (text.len == 8) d[6] * 16 + d[7] else 255;
    return .{ .r = d[0] * 16 + d[1], .g = d[2] * 16 + d[3], .b = d[4] * 16 + d[5], .a = a };
}

fn toByte(x: f32) u8 {
    return num.byte(x);
}

fn hueToRgb(p: f32, q: f32, t_in: f32) f32 {
    var t = t_in;
    if (t < 0) t += 1;
    if (t > 1) t -= 1;
    if (t < 1.0 / 6.0) return p + (q - p) * 6 * t;
    if (t < 0.5) return q;
    if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6;
    return p;
}

/// Reads the arguments of a color function: numbers, percentages, and
/// dimensions, in order. Commas, a slash, and white space separate them.
fn args(tokens: []const Token, out: *[4]Token) ?usize {
    var n: usize = 0;
    for (tokens) |tk| switch (tk) {
        .whitespace, .comma => {},
        .delim => |d| if (d != '/') return null,
        .rparen => return n,
        .number, .percentage, .dimension => {
            if (n == 4) return null;
            out[n] = tk;
            n += 1;
        },
        else => return null,
    };
    return null; // no closing parenthesis
}

fn alphaOf(tk: Token) ?f32 {
    return switch (tk) {
        .number => |v| std.math.clamp(v, 0, 1),
        .percentage => |v| std.math.clamp(v / 100, 0, 1),
        else => null,
    };
}

pub fn parseColor(tokens: []const Token) ?geom.Color {
    var i: usize = 0;
    var end = tokens.len;
    while (i < end and tokens[i] == .whitespace) i += 1;
    while (end > i and tokens[end - 1] == .whitespace) end -= 1;
    const tk = tokens[i..end];
    if (tk.len == 0) return null;
    switch (tk[0]) {
        .hash => |h| return if (tk.len == 1) parseHash(h) else null,
        .ident => |name| {
            if (tk.len != 1) return null;
            if (std.ascii.eqlIgnoreCase(name, "transparent")) return .{ .r = 0, .g = 0, .b = 0, .a = 0 };
            // The colors of the system of Tk on Windows, such as
            // SystemButtonFace, for the classic theme of win32.
            if (name.len > 6 and std.ascii.eqlIgnoreCase(name[0..6], "system")) {
                if (@import("../base/tkcolors.zig").find(name)) |c| return .{ .r = c[0], .g = c[1], .b = c[2] };
            }
            const v = colors.lookup(name) orelse return null;
            return .{ .r = @truncate(v >> 16), .g = @truncate(v >> 8), .b = @truncate(v) };
        },
        .function => |name| {
            var a: [4]Token = undefined;
            const n = args(tk[1..], &a) orelse return null;
            if (tk[tk.len - 1] != .rparen) return null;
            if (n != 3 and n != 4) return null;
            const alpha: f32 = if (n == 4) (alphaOf(a[3]) orelse return null) else 1;
            const a8 = toByte(alpha * 255);
            if (std.ascii.eqlIgnoreCase(name, "rgb") or std.ascii.eqlIgnoreCase(name, "rgba")) {
                var c: [3]u8 = undefined;
                for (0..3) |k| c[k] = switch (a[k]) {
                    .number => |v| toByte(v),
                    .percentage => |v| toByte(v * 2.55),
                    else => return null,
                };
                return .{ .r = c[0], .g = c[1], .b = c[2], .a = a8 };
            }
            if (std.ascii.eqlIgnoreCase(name, "hsl") or std.ascii.eqlIgnoreCase(name, "hsla")) {
                const h_deg: f32 = switch (a[0]) {
                    .number => |v| v,
                    .dimension => |d| if (std.ascii.eqlIgnoreCase(d.unit, "deg")) d.value else return null,
                    else => return null,
                };
                const s: f32 = switch (a[1]) {
                    .percentage => |v| std.math.clamp(v / 100, 0, 1),
                    else => return null,
                };
                const l: f32 = switch (a[2]) {
                    .percentage => |v| std.math.clamp(v / 100, 0, 1),
                    else => return null,
                };
                const h = (h_deg - 360 * @floor(h_deg / 360)) / 360;
                if (s == 0) {
                    const g = toByte(l * 255);
                    return .{ .r = g, .g = g, .b = g, .a = a8 };
                }
                const q = if (l < 0.5) l * (1 + s) else l + s - l * s;
                const p = 2 * l - q;
                return .{
                    .r = toByte(hueToRgb(p, q, h + 1.0 / 3.0) * 255),
                    .g = toByte(hueToRgb(p, q, h) * 255),
                    .b = toByte(hueToRgb(p, q, h - 1.0 / 3.0) * 255),
                    .a = a8,
                };
            }
            return null;
        },
        else => return null,
    }
}

pub fn parseLength(tok: Token) ?Length {
    switch (tok) {
        .number => |v| return if (v == 0) .{ .value = 0, .unit = .px } else null,
        .percentage => |v| return .{ .value = v, .unit = .percent },
        .dimension => |d| {
            const units = [_]struct { []const u8, Unit }{ .{ "px", .px }, .{ "pt", .pt }, .{ "em", .em }, .{ "rem", .rem } };
            for (units) |u| if (std.ascii.eqlIgnoreCase(d.unit, u[0])) return .{ .value = d.value, .unit = u[1] };
            return null;
        },
        else => return null,
    }
}

/// 1 to 4 lengths in the order top, right, bottom, left, with the CSS
/// rules for missing values.
pub fn parseSides(tokens: []const Token) ?[4]Length {
    var v: [4]Length = undefined;
    var n: usize = 0;
    for (tokens) |tk| {
        if (tk == .whitespace) continue;
        if (n == 4) return null;
        v[n] = parseLength(tk) orelse return null;
        n += 1;
    }
    return switch (n) {
        1 => .{ v[0], v[0], v[0], v[0] },
        2 => .{ v[0], v[1], v[0], v[1] },
        3 => .{ v[0], v[1], v[2], v[1] },
        4 => v,
        else => null,
    };
}

/// One edge of `grid-column`, `grid-row`, and their longhands: a line
/// number from 1, or from -1 at the end, or `span N`. Both 0 is `auto`.
pub const GridEdge = struct { line: i16 = 0, span: u16 = 0 };

/// The edge of the tokens of one part of a grid place: `auto`, an
/// integer that is not 0, or `span` and an integer above 0, in either
/// order. Null for any other value, such as the name of a line.
pub fn parseGridEdge(v: []const Token) ?GridEdge {
    var e: GridEdge = .{};
    var span = false;
    var n: ?f32 = null;
    var words: usize = 0;
    var i: usize = 0;
    while (i < v.len) : (i += 1) {
        switch (v[i]) {
            .whitespace => continue,
            .ident => |w| {
                if (std.ascii.eqlIgnoreCase(w, "span") and !span) {
                    span = true;
                } else if (std.ascii.eqlIgnoreCase(w, "auto") and v.len > 0) {
                    if (words > 0) return null;
                    words += 1;
                    for (v[i + 1 ..]) |t| if (t != .whitespace) return null;
                    return e;
                } else return null;
            },
            .number => |x| {
                if (n != null) return null;
                n = x;
            },
            .delim => |d| {
                // A sign before a number.
                if ((d != '-' and d != '+') or n != null or i + 1 >= v.len or v[i + 1] != .number) return null;
                i += 1;
                n = if (d == '-') -v[i].number else v[i].number;
            },
            else => return null,
        }
        words += 1;
    }
    const x = n orelse return null;
    if (x != @trunc(x) or x == 0 or @abs(x) > 1000) return null;
    if (span) {
        if (x < 0) return null;
        e.span = @intFromFloat(x);
    } else e.line = @intFromFloat(x);
    return e;
}

/// The most rows, columns, and names of `grid-template-areas`, as the
/// most tracks of a template of the grid.
pub const max_areas = 16;

/// A named area of `grid-template-areas`: the hash of its name, and its
/// first and its last line on each axis, from 1.
pub const Area = struct {
    hash: u64,
    lines: [2][2]i16,
};

/// The areas of a container: at most `max_areas`.
pub const Areas = struct {
    a: [max_areas]Area = undefined,
    len: u8 = 0,

    /// The area of the name with `hash`, or null.
    pub fn find(as: *const Areas, hash: u64) ?Area {
        for (as.a[0..as.len]) |x| if (x.hash == hash) return x;
        return null;
    }
};

/// The hash of the name of an area.
pub fn areaHash(name: []const u8) u64 {
    return std.hash.Wyhash.hash(0x2281, name);
}

/// The areas of the rows of `grid-template-areas`: each row is a string
/// of names and dots, one for each column. A name covers a rectangle of
/// cells. Null for rows of different lengths, a name that is no
/// rectangle, or more than `max_areas` rows, columns, or names.
pub fn parseAreas(rows: []const []const u8) ?Areas {
    var as: Areas = .{};
    var cols: usize = 0;
    // The cells of each name: the first and the last row and column, and
    // the count of cells.
    var count: [max_areas]usize = @splat(0);
    if (rows.len == 0 or rows.len > max_areas) return null;
    for (rows, 0..) |row, r| {
        var it = std.mem.tokenizeAny(u8, row, " \t\n\r");
        var c: usize = 0;
        while (it.next()) |name| : (c += 1) {
            if (c >= max_areas) return null;
            if (std.mem.indexOfNone(u8, name, ".") == null) continue;
            const h = areaHash(name);
            var k: usize = 0;
            while (k < as.len and as.a[k].hash != h) k += 1;
            if (k == as.len) {
                if (as.len == max_areas) return null;
                as.a[k] = .{ .hash = h, .lines = .{ .{ @intCast(c), @intCast(c) }, .{ @intCast(r), @intCast(r) } } };
                as.len += 1;
            }
            const l = &as.a[k].lines;
            l[0] = .{ @min(l[0][0], @as(i16, @intCast(c))), @max(l[0][1], @as(i16, @intCast(c))) };
            l[1] = .{ @min(l[1][0], @as(i16, @intCast(r))), @max(l[1][1], @as(i16, @intCast(r))) };
            count[k] += 1;
        }
        if (r == 0) cols = c else if (c != cols) return null;
    }
    if (cols == 0) return null;
    // A rectangle has as many cells as its box, and the lines of a cell
    // become the lines of the grid: the start and the end after it.
    for (as.a[0..as.len], count[0..as.len]) |*x, n| {
        const w: usize = @intCast(x.lines[0][1] - x.lines[0][0] + 1);
        const h: usize = @intCast(x.lines[1][1] - x.lines[1][0] + 1);
        if (w * h != n) return null;
        for (&x.lines) |*l| l.* = .{ l[0] + 1, l[1] + 2 };
    }
    return as;
}

/// The areas of `grid-template-areas`: one string for each row.
pub fn parseGridAreas(v: []const Token) ?Areas {
    var rows: [max_areas][]const u8 = undefined;
    var n: usize = 0;
    for (v) |t| switch (t) {
        .whitespace => {},
        .string => |s| {
            if (n == max_areas) return null;
            rows[n] = s;
            n += 1;
        },
        else => return null,
    };
    return parseAreas(rows[0..n]);
}

/// `grid-auto-flow`: `row` or `column`, and `dense`, in any order. The
/// first is true for `column`, the second for `dense`.
pub fn parseGridFlow(v: []const Token) ?[2]bool {
    var out: [2]bool = .{ false, false };
    var axis = false;
    var any = false;
    for (v) |t| switch (t) {
        .whitespace => {},
        .ident => |s| {
            any = true;
            if (std.ascii.eqlIgnoreCase(s, "dense")) {
                if (out[1]) return null;
                out[1] = true;
            } else if (std.ascii.eqlIgnoreCase(s, "row") or std.ascii.eqlIgnoreCase(s, "column")) {
                if (axis) return null;
                axis = true;
                out[0] = std.ascii.eqlIgnoreCase(s, "column");
            } else return null;
        },
        else => return null,
    };
    return if (any) out else null;
}

/// The hash of the area name of `grid-area`.
pub fn parseGridArea(v: []const Token) ?u64 {
    var out: ?u64 = null;
    for (v) |t| switch (t) {
        .whitespace => {},
        .ident => |s| {
            if (out != null) return null;
            out = areaHash(s);
        },
        else => return null,
    };
    return out;
}

/// `container-type`: the axes that a container query can ask about.
pub const ContainerType = enum { normal, size, inline_size };

pub fn parseContainerType(v: []const Token) ?ContainerType {
    var out: ?ContainerType = null;
    for (v) |t| switch (t) {
        .whitespace => {},
        .ident => |w| {
            if (out != null) return null;
            const eq = std.ascii.eqlIgnoreCase;
            out = if (eq(w, "normal")) .normal else if (eq(w, "size")) .size else if (eq(w, "inline-size")) .inline_size else return null;
        },
        else => return null,
    };
    return out;
}

/// The width and the height of `aspect-ratio`: `auto`, a ratio `W / H` or
/// `W`, or both in any order (CSS Sizing Level 4, section 4.1). A widget
/// has no ratio of its own, so `auto` beside a ratio changes nothing.
/// Two zeros are `auto`, also for a ratio with a 0, which acts as `auto`.
pub fn parseRatio(v: []const Token) ?[2]f32 {
    var n: [2]f32 = .{ 0, 1 };
    var auto = false;
    // The parts of the ratio that came: 1 the width, 2 the slash, 3 both.
    var got: u8 = 0;
    for (v) |t| switch (t) {
        .whitespace => {},
        .ident => |w| {
            if (auto or got == 2 or !std.ascii.eqlIgnoreCase(w, "auto")) return null;
            auto = true;
        },
        .number => |x| {
            if (!(x >= 0) or !std.math.isFinite(x) or got == 1 or got == 3) return null;
            // The word `auto` cannot be inside the ratio.
            n[if (got == 0) 0 else 1] = x;
            got += 1;
        },
        .delim => |d| {
            if (d != '/' or got != 1) return null;
            got = 2;
        },
        else => return null,
    };
    if (got == 2 or (got == 0 and !auto)) return null;
    return if (got == 0 or n[0] == 0 or n[1] == 0) .{ 0, 0 } else n;
}

/// The start and the end edge of `grid-column` or `grid-row`: one or
/// two parts with a `/` between them. Null for a value outside the
/// subset of `parseGridEdge`.
pub fn parseGridPlace(v: []const Token) ?[2]GridEdge {
    for (v, 0..) |t, k| if (t == .delim and t.delim == '/') {
        return .{ parseGridEdge(v[0..k]) orelse return null, parseGridEdge(v[k + 1 ..]) orelse return null };
    };
    return .{ parseGridEdge(v) orelse return null, .{} };
}

fn tokenizeInto(src: []const u8, buf: []Token) []const Token {
    var t: @import("token.zig").Tokenizer = .{ .src = src };
    var n: usize = 0;
    while (n < buf.len) : (n += 1) {
        const x = t.next();
        if (x == .eof) break;
        buf[n] = x;
    }
    return buf[0..n];
}

test "value: grid edges and places" {
    var buf: [16]Token = undefined;
    const cases = .{
        .{ "2", GridEdge{ .line = 2 } },
        .{ "-1", GridEdge{ .line = -1 } },
        .{ "span 3", GridEdge{ .span = 3 } },
        .{ "3 span", GridEdge{ .span = 3 } },
        .{ "auto", GridEdge{} },
    };
    inline for (cases) |cs| {
        const v = tokenizeInto(cs[0], &buf);
        try std.testing.expectEqual(@as(?GridEdge, cs[1]), parseGridEdge(v));
    }
    for ([_][]const u8{ "0", "a", "span -1", "1.5", "span", "1 2" }) |bad| {
        try std.testing.expectEqual(@as(?GridEdge, null), parseGridEdge(tokenizeInto(bad, &buf)));
    }
    const p = parseGridPlace(tokenizeInto("1 / span 2", &buf)).?;
    try std.testing.expectEqual(GridEdge{ .line = 1 }, p[0]);
    try std.testing.expectEqual(GridEdge{ .span = 2 }, p[1]);
}

test "value: aspect-ratio" {
    var buf: [16]Token = undefined;
    const cases = .{
        .{ "16 / 9", [2]f32{ 16, 9 } }, .{ "16/9", [2]f32{ 16, 9 } },      .{ "1.5", [2]f32{ 1.5, 1 } },
        .{ "auto", [2]f32{ 0, 0 } },    .{ "auto 2 / 1", [2]f32{ 2, 1 } }, .{ "2 / 1 auto", [2]f32{ 2, 1 } },
        .{ "0 / 1", [2]f32{ 0, 0 } },   .{ "1 / 0", [2]f32{ 0, 0 } },
    };
    inline for (cases) |cs| try std.testing.expectEqual(@as(?[2]f32, cs[1]), parseRatio(tokenizeInto(cs[0], &buf)));
    for ([_][]const u8{ "", "16 /", "/ 9", "1 2", "1 / 2 / 3", "none", "10px / 5px", "auto auto", "1 / auto" }) |bad| {
        try std.testing.expectEqual(@as(?[2]f32, null), parseRatio(tokenizeInto(bad, &buf)));
    }
}

test "grid-template-areas: the lines of each name, and the bad rows" {
    const as = parseAreas(&.{ "a a b", "c . b" }).?;
    try std.testing.expectEqual(@as(u8, 3), as.len);
    try std.testing.expectEqual([2][2]i16{ .{ 1, 3 }, .{ 1, 2 } }, as.find(areaHash("a")).?.lines);
    try std.testing.expectEqual([2][2]i16{ .{ 3, 4 }, .{ 1, 3 } }, as.find(areaHash("b")).?.lines);
    try std.testing.expect(as.find(areaHash("z")) == null);
    // Rows of different lengths, and a name that is no rectangle.
    try std.testing.expect(parseAreas(&.{ "a a", "b" }) == null);
    try std.testing.expect(parseAreas(&.{ "a b", "b b" }) == null);
    try std.testing.expect(parseAreas(&.{}) == null);
}
