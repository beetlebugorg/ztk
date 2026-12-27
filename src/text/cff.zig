//! The outlines of a face with the `CFF ` table (Compact Font Format,
//! version 1), as in most `.otf` files and in the CJK font collections.
//!
//! `Cff.parse` reads the header, the Name, Top DICT, String, and global
//! subroutine INDEX structures, and from the Top DICT the place of the
//! charstrings. A plain font has one Private DICT with its local
//! subroutines. A CID-keyed font has an array of Font DICTs, each with its
//! own Private DICT, and `FDSelect` gives the Font DICT of a glyph. The
//! face keeps slices of the table and allocates no memory.
//!
//! `Cff.outline` runs the Type 2 charstring of a glyph: a stack machine
//! whose operators move the pen, draw lines and cubic curves, and call
//! subroutines. The hint operators only count the stems, which gives the
//! length of the mask after `hintmask` and `cntrmask`. An outline of ztk
//! has quadratic curves (`ttf.Outline`), so `Pen.curve` splits each cubic
//! curve into 1 to 16 parts of equal parameter length and replaces each
//! part by one quadratic curve. The distance between a cubic curve with
//! the third difference d and that curve is at most |d| * sqrt(3) / 36,
//! and it falls with the cube of the count of parts. The count keeps it
//! under `tolerance` font units.
//!
//! Each read checks its offset against the length of the table. A
//! charstring has a limit of steps, of nested calls, and of points, so a
//! bad font gives `error.BadFont` and cannot hang the program. `endchar`
//! with the 4 arguments of an accented character (a deprecated form of
//! Type 1 fonts) and the `CFF2` table are not supported.
//! The sources are Adobe Technical Notes 5176 and 5177 (see
//! docs/references/rendering.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ttf = @import("ttf.zig");

const Err = error{BadFont};
const RunError = error{ BadFont, OutOfMemory };

/// The largest distance in font units between a cubic curve and the
/// quadratic curves that replace it, for a face of 1,000 units in one em.
const tolerance = 0.1;
const max_points = 16384;
/// The limits of the Type 2 charstring format: 48 numbers on the stack,
/// 10 nested calls, 96 stems, and 32 places of the transient array.
const max_stack = 48;
const max_calls = 10;
const max_stems = 96;
const max_transient = 32;
/// The most operators and numbers of one glyph.
const max_steps = 1 << 18;
/// The most bytes of a DICT. A glyph of a CID-keyed font reads two.
const max_dict = 1 << 16;

fn u8at(d: []const u8, o: usize) Err!u8 {
    if (o >= d.len) return error.BadFont;
    return d[o];
}

fn be16(d: []const u8, o: usize) Err!u16 {
    if (o > d.len or d.len - o < 2) return error.BadFont;
    return std.mem.readInt(u16, d[o..][0..2], .big);
}

/// An INDEX: a count, the size of an offset, count + 1 offsets that
/// count from the byte before the data, and the data.
const Index = struct {
    d: []const u8 = &.{},
    count: usize = 0,
    off_size: usize = 1,
    /// The byte after the INDEX, from the start of the table.
    end: usize = 0,

    fn parse(table: []const u8, at: usize) Err!Index {
        const count: usize = try be16(table, at);
        if (count == 0) return .{ .end = at + 2 };
        const size: usize = try u8at(table, at + 2);
        if (size < 1 or size > 4) return error.BadFont;
        const data = at + 3 + (count + 1) * size - 1;
        if (data > table.len) return error.BadFont;
        var ix: Index = .{ .d = table[at..], .count = count, .off_size = size };
        const last = try ix.offset(count);
        if (last < 1 or last > table.len - data) return error.BadFont;
        ix.end = data + last;
        ix.d = table[at..ix.end];
        return ix;
    }

    fn offset(ix: *const Index, i: usize) Err!usize {
        const at = 3 + i * ix.off_size;
        if (at + ix.off_size > ix.d.len) return error.BadFont;
        var v: usize = 0;
        for (ix.d[at..][0..ix.off_size]) |b| v = v << 8 | b;
        return v;
    }

    pub fn get(ix: *const Index, i: usize) Err![]const u8 {
        if (i >= ix.count) return error.BadFont;
        const a = try ix.offset(i);
        const b = try ix.offset(i + 1);
        const data = 3 + (ix.count + 1) * ix.off_size - 1;
        if (a < 1 or b < a or b > ix.d.len - data) return error.BadFont;
        return ix.d[data + a .. data + b];
    }
};

/// The values of a DICT that the outlines need. A real or an integer is
/// an f64, which holds each offset exactly.
const Dict = struct {
    charstrings: usize = 0,
    private_size: usize = 0,
    private_at: usize = 0,
    subrs: usize = 0,
    fd_array: usize = 0,
    fd_select: usize = 0,
    cid: bool = false,
    charstring_type: f64 = 2,
    matrix: ?[6]f64 = null,

    fn parse(d: []const u8) Err!Dict {
        if (d.len > max_dict) return error.BadFont;
        var out: Dict = .{};
        var stack: [max_stack]f64 = undefined;
        var n: usize = 0;
        var i: usize = 0;
        while (i < d.len) {
            const b = d[i];
            i += 1;
            if (b > 21) {
                if (n == stack.len) return error.BadFont;
                stack[n] = try number(d, &i, b);
                n += 1;
                continue;
            }
            const op: u16 = if (b == 12) blk: {
                i += 1;
                break :blk 0x0c00 | @as(u16, try u8at(d, i - 1));
            } else b;
            const args = stack[0..n];
            n = 0;
            switch (op) {
                17 => out.charstrings = try offsetOf(args, 0),
                18 => {
                    out.private_size = try offsetOf(args, 0);
                    out.private_at = try offsetOf(args, 1);
                },
                19 => out.subrs = try offsetOf(args, 0),
                0x0c06 => out.charstring_type = if (args.len > 0) args[0] else return error.BadFont,
                0x0c07 => if (args.len == 6) {
                    out.matrix = args[0..6].*;
                },
                0x0c1e => out.cid = true,
                0x0c24 => out.fd_array = try offsetOf(args, 0),
                0x0c25 => out.fd_select = try offsetOf(args, 0),
                else => {},
            }
        }
        return out;
    }

    fn offsetOf(args: []const f64, i: usize) Err!usize {
        if (i >= args.len) return error.BadFont;
        const v = args[i];
        if (!(v >= 0 and v <= std.math.maxInt(u31))) return error.BadFont;
        return @intFromFloat(v);
    }

    fn number(d: []const u8, i: *usize, b: u8) Err!f64 {
        switch (b) {
            28 => {
                const v: i16 = @bitCast(try be16(d, i.*));
                i.* += 2;
                return @floatFromInt(v);
            },
            29 => {
                const hi: u32 = try be16(d, i.*);
                const lo: u32 = try be16(d, i.* + 2);
                i.* += 4;
                return @floatFromInt(@as(i32, @bitCast(hi << 16 | lo)));
            },
            30 => {
                // A real: one decimal character in each 4 bits.
                var buf: [40]u8 = undefined;
                var n: usize = 0;
                while (true) {
                    const x = try u8at(d, i.*);
                    i.* += 1;
                    for ([_]u8{ x >> 4, x & 15 }) |nib| {
                        if (nib == 15) return std.fmt.parseFloat(f64, buf[0..n]) catch error.BadFont;
                        const s: []const u8 = switch (nib) {
                            0...9 => "0123456789"[nib..][0..1],
                            10 => ".",
                            11 => "E",
                            12 => "E-",
                            14 => "-",
                            else => return error.BadFont,
                        };
                        if (n + s.len > buf.len) return error.BadFont;
                        @memcpy(buf[n..][0..s.len], s);
                        n += s.len;
                    }
                }
            },
            32...246 => return @floatFromInt(@as(i32, b) - 139),
            247...250 => {
                i.* += 1;
                return @floatFromInt((@as(i32, b) - 247) * 256 + try u8at(d, i.* - 1) + 108);
            },
            251...254 => {
                i.* += 1;
                return @floatFromInt(-(@as(i32, b) - 251) * 256 - @as(i32, try u8at(d, i.* - 1)) - 108);
            },
            else => return error.BadFont,
        }
    }
};

/// The map of the units of a charstring to font units, as `FontMatrix`
/// gives it. Most fonts have the identity.
pub const Matrix = struct {
    a: f32 = 1,
    b: f32 = 0,
    c: f32 = 0,
    d: f32 = 1,
    e: f32 = 0,
    f: f32 = 0,

    const default: [6]f64 = .{ 0.001, 0, 0, 0.001, 0, 0 };

    /// The matrix of the Top DICT times that of the Font DICT, times the
    /// units in one em. A Font DICT of a CID font has either the full
    /// matrix, or a matrix beside that of the Top DICT. A Top DICT with no
    /// matrix has the default one, but many fonts then have the full matrix
    /// in the Font DICT. A face has 16 units or more in one em, so a full
    /// matrix has a scale of at most 1/16, and a Font DICT with a larger
    /// one goes with the default matrix.
    pub fn of(top: ?[6]f64, fd: ?[6]f64, units: u16) Err!Matrix {
        var m = if (top == null and fd == null) default else fd orelse .{ 1, 0, 0, 1, 0, 0 };
        const beside = fd != null and @max(@abs(m[0]), @abs(m[1]), @abs(m[2]), @abs(m[3])) > 1.0 / 16.0;
        if (top orelse if (beside) default else null) |t| m = .{
            m[0] * t[0] + m[1] * t[2],        m[0] * t[1] + m[1] * t[3],
            m[2] * t[0] + m[3] * t[2],        m[2] * t[1] + m[3] * t[3],
            m[4] * t[0] + m[5] * t[2] + t[4], m[4] * t[1] + m[5] * t[3] + t[5],
        };
        const u: f64 = @floatFromInt(units);
        for (&m) |*v| {
            v.* *= u;
            if (!(@abs(v.*) < 1e6)) return error.BadFont;
        }
        return .{ .a = @floatCast(m[0]), .b = @floatCast(m[1]), .c = @floatCast(m[2]), .d = @floatCast(m[3]), .e = @floatCast(m[4]), .f = @floatCast(m[5]) };
    }

    fn identity(m: Matrix) bool {
        return @abs(m.a - 1) < 1e-6 and @abs(m.d - 1) < 1e-6 and m.b == 0 and m.c == 0 and m.e == 0 and m.f == 0;
    }
};

pub const Cff = struct {
    table: []const u8,
    units: u16,
    chars: Index,
    global: Index,
    /// The local subroutines and the matrix of a font that has no Font
    /// DICTs.
    local: Index = .{},
    matrix: Matrix = .{},
    /// The Font DICTs of a CID-keyed font, the place of `FDSelect`, and
    /// the matrix of the Top DICT.
    fonts: Index = .{},
    fd_select: usize = 0,
    top_matrix: ?[6]f64 = null,

    /// Reads the table of a face with `units` font units in one em.
    pub fn parse(t: []const u8, units: u16) error{ BadFont, Unsupported }!Cff {
        if (try u8at(t, 0) != 1) return error.Unsupported;
        const names = try Index.parse(t, try u8at(t, 2));
        const tops = try Index.parse(t, names.end);
        const strings = try Index.parse(t, tops.end);
        const top = try Dict.parse(try tops.get(0));
        if (top.charstring_type != 2) return error.Unsupported;
        if (top.charstrings == 0) return error.BadFont;
        var c: Cff = .{
            .table = t,
            .units = units,
            .global = try Index.parse(t, strings.end),
            .chars = try Index.parse(t, top.charstrings),
        };
        if (top.cid) {
            if (top.fd_array == 0 or top.fd_select == 0) return error.BadFont;
            c.fonts = try Index.parse(t, top.fd_array);
            c.fd_select = top.fd_select;
            c.top_matrix = top.matrix;
        } else {
            c.local = try localSubrs(t, &top);
            c.matrix = try Matrix.of(top.matrix, null, units);
        }
        return c;
    }

    /// The local subroutines of the Private DICT that `d` names. Their
    /// offset counts from the start of that DICT.
    fn localSubrs(t: []const u8, d: *const Dict) Err!Index {
        if (d.private_size == 0) return .{};
        if (d.private_at > t.len or d.private_size > t.len - d.private_at) return error.BadFont;
        const p = try Dict.parse(t[d.private_at..][0..d.private_size]);
        if (p.subrs == 0) return .{};
        return Index.parse(t, d.private_at + p.subrs);
    }

    /// The Font DICT of a glyph. `FDSelect` has one byte for each glyph
    /// (format 0), or ranges with the first glyph of each (format 3).
    fn fontOf(c: *const Cff, glyph: u16) Err!usize {
        const t = c.table;
        const at = c.fd_select;
        switch (try u8at(t, at)) {
            0 => return try u8at(t, at + 1 + @as(usize, glyph)),
            3 => {
                var lo: usize = 0;
                var hi: usize = try be16(t, at + 1);
                // The last range whose first glyph is at most `glyph`.
                while (lo < hi) {
                    const mid = lo + (hi - lo) / 2;
                    if (try be16(t, at + 3 + mid * 3) <= glyph) lo = mid + 1 else hi = mid;
                }
                if (lo == 0) return error.BadFont;
                return try u8at(t, at + 3 + (lo - 1) * 3 + 2);
            },
            else => return error.BadFont,
        }
    }

    /// The outline of a glyph in font units, with quadratic curves.
    pub fn outline(c: *const Cff, gpa: std.mem.Allocator, glyph: u16) !ttf.Outline {
        const code = try c.chars.get(glyph);
        var m: Machine = .{ .gpa = gpa, .global = &c.global, .local = c.local };
        var matrix = c.matrix;
        if (c.fonts.count > 0) {
            const fd = try Dict.parse(try c.fonts.get(try c.fontOf(glyph)));
            m.local = try localSubrs(c.table, &fd);
            matrix = try Matrix.of(c.top_matrix, fd.matrix, c.units);
        }
        // A curve is as smooth on a face with more units in one em.
        m.pen.tol = tolerance * @as(f32, @floatFromInt(c.units)) / 1000 / @max(@abs(matrix.a), @abs(matrix.d), 1e-3);
        errdefer m.pen.deinit(gpa);
        try m.run(code, 0);
        try m.pen.close(gpa);
        for (m.pen.points.items) |*p| {
            if (!matrix.identity()) p.* = .{
                .x = p.x * matrix.a + p.y * matrix.c + matrix.e,
                .y = p.x * matrix.b + p.y * matrix.d + matrix.f,
                .on_curve = p.on_curve,
            };
            // The range of the coordinates of `glyf`. NaN fails too.
            if (!(@abs(p.x) <= 32768 and @abs(p.y) <= 32768)) return error.BadFont;
        }
        const pts = try m.pen.points.toOwnedSlice(gpa);
        errdefer gpa.free(pts);
        return .{ .points = pts, .contour_ends = try m.pen.ends.toOwnedSlice(gpa) };
    }
};

/// The points of the outline and the current point.
const Pen = struct {
    points: std.ArrayListUnmanaged(ttf.Point) = .empty,
    ends: std.ArrayListUnmanaged(u16) = .empty,
    x: f32 = 0,
    y: f32 = 0,
    open: bool = false,
    tol: f32 = tolerance,

    fn deinit(p: *Pen, gpa: std.mem.Allocator) void {
        p.points.deinit(gpa);
        p.ends.deinit(gpa);
    }

    fn add(p: *Pen, gpa: std.mem.Allocator, x: f32, y: f32, on: bool) RunError!void {
        if (p.points.items.len >= max_points) return error.BadFont;
        try p.points.append(gpa, .{ .x = x, .y = y, .on_curve = on });
    }

    /// Ends the contour. Its last point joins its first point.
    fn close(p: *Pen, gpa: std.mem.Allocator) RunError!void {
        if (!p.open) return;
        p.open = false;
        try p.ends.append(gpa, @intCast(p.points.items.len - 1));
    }

    fn move(p: *Pen, gpa: std.mem.Allocator, dx: f32, dy: f32) RunError!void {
        try p.close(gpa);
        p.x += dx;
        p.y += dy;
    }

    /// The first point of a contour, at its first line or curve. A move
    /// with no line after it makes no contour.
    fn begin(p: *Pen, gpa: std.mem.Allocator) RunError!void {
        if (p.open) return;
        p.open = true;
        try p.add(gpa, p.x, p.y, true);
    }

    fn line(p: *Pen, gpa: std.mem.Allocator, dx: f32, dy: f32) RunError!void {
        try p.begin(gpa);
        p.x += dx;
        p.y += dy;
        try p.add(gpa, p.x, p.y, true);
    }

    /// A cubic curve from the current point, with each point of `d` from
    /// the point before it.
    fn curve(p: *Pen, gpa: std.mem.Allocator, d: [6]f32) RunError!void {
        try p.begin(gpa);
        const p0: [2]f32 = .{ p.x, p.y };
        const p1: [2]f32 = .{ p0[0] + d[0], p0[1] + d[1] };
        const p2: [2]f32 = .{ p1[0] + d[2], p1[1] + d[3] };
        const p3: [2]f32 = .{ p2[0] + d[4], p2[1] + d[5] };
        p.x = p3[0];
        p.y = p3[1];
        // The polynomial p0 + a t + b t^2 + c t^3 of each axis.
        var a: [2]f32 = undefined;
        var b: [2]f32 = undefined;
        var c: [2]f32 = undefined;
        for (0..2) |k| {
            a[k] = 3 * (p1[k] - p0[k]);
            b[k] = 3 * (p2[k] - 2 * p1[k] + p0[k]);
            c[k] = p3[k] - 3 * p2[k] + 3 * p1[k] - p0[k];
        }
        const off = std.math.hypot(c[0], c[1]) * (@sqrt(3.0) / 36.0);
        if (!std.math.isFinite(off)) return error.BadFont;
        const n = std.math.clamp(@ceil(std.math.cbrt(off / p.tol)), 1, 16);
        const h = 1 / n;
        var from = p0;
        var t: f32 = 0;
        for (0..@as(usize, @intFromFloat(n))) |i| {
            const last = @as(f32, @floatFromInt(i + 1)) == n;
            const u = if (last) 1 else @as(f32, @floatFromInt(i + 1)) * h;
            var to = p3;
            var mid: [2]f32 = undefined;
            for (0..2) |k| {
                if (!last) to[k] = p0[k] + u * (a[k] + u * (b[k] + u * c[k]));
                // The control points of the part are at h/3 along the
                // tangents of its ends. The quadratic curve has the point
                // (3 (q1 + q2) - q0 - q3) / 4.
                const s0 = a[k] + t * (2 * b[k] + t * 3 * c[k]);
                const s1 = a[k] + u * (2 * b[k] + u * 3 * c[k]);
                mid[k] = (from[k] + to[k]) / 2 + (s0 - s1) * h / 4;
            }
            try p.add(gpa, mid[0], mid[1], false);
            try p.add(gpa, to[0], to[1], true);
            from = to;
            t = u;
        }
    }
};

/// The stack machine of a Type 2 charstring.
const Machine = struct {
    gpa: std.mem.Allocator,
    global: *const Index,
    local: Index,
    pen: Pen = .{},
    stack: [max_stack]f32 = undefined,
    n: usize = 0,
    stems: usize = 0,
    /// The width can come before the arguments of the first operator that
    /// clears the stack.
    width_read: bool = false,
    done: bool = false,
    steps: u32 = 0,
    transient: [max_transient]f32 = @splat(0),

    fn push(m: *Machine, v: f32) Err!void {
        if (m.n == max_stack) return error.BadFont;
        m.stack[m.n] = v;
        m.n += 1;
    }

    fn pop(m: *Machine) Err!f32 {
        if (m.n == 0) return error.BadFont;
        m.n -= 1;
        return m.stack[m.n];
    }

    /// The arguments of an operator that clears the stack. With `extra`,
    /// the first number is the width of the glyph, at the first such
    /// operator only.
    fn take(m: *Machine, extra: bool) []const f32 {
        const skip: usize = if (!m.width_read and extra and m.n > 0) 1 else 0;
        m.width_read = true;
        const args = m.stack[skip..m.n];
        m.n = 0;
        return args;
    }

    fn stemArgs(m: *Machine) Err!void {
        const args = m.take(m.n % 2 == 1);
        m.stems += args.len / 2;
        if (m.stems > max_stems) return error.BadFont;
    }

    fn call(m: *Machine, subrs: *const Index, depth: usize) RunError!void {
        if (depth == max_calls) return error.BadFont;
        // The number of a subroutine has a bias, so that the short
        // encodings of a number reach more of them.
        const bias: f32 = if (subrs.count < 1240) 107 else if (subrs.count < 33900) 1131 else 32768;
        const v = try m.pop() + bias;
        if (!(v >= 0 and v < 65536)) return error.BadFont;
        try m.run(try subrs.get(@intFromFloat(v)), depth + 1);
    }

    fn run(m: *Machine, code: []const u8, depth: usize) RunError!void {
        const gpa = m.gpa;
        const pen = &m.pen;
        var i: usize = 0;
        while (i < code.len and !m.done) {
            m.steps += 1;
            if (m.steps > max_steps) return error.BadFont;
            const op = code[i];
            i += 1;
            switch (op) {
                1, 3, 18, 23 => try m.stemArgs(),
                19, 20 => {
                    // The numbers before a mask are vertical stems.
                    try m.stemArgs();
                    i += (m.stems + 7) / 8;
                    if (i > code.len) return error.BadFont;
                },
                21 => {
                    const a = m.take(m.n > 2);
                    if (a.len < 2) return error.BadFont;
                    try pen.move(gpa, a[0], a[1]);
                },
                22, 4 => {
                    const a = m.take(m.n > 1);
                    if (a.len < 1) return error.BadFont;
                    if (op == 22) try pen.move(gpa, a[0], 0) else try pen.move(gpa, 0, a[0]);
                },
                5 => {
                    const a = m.take(false);
                    var k: usize = 0;
                    while (k + 2 <= a.len) : (k += 2) try pen.line(gpa, a[k], a[k + 1]);
                },
                6, 7 => for (m.take(false), 0..) |v, k| {
                    if ((op == 6) == (k % 2 == 0)) try pen.line(gpa, v, 0) else try pen.line(gpa, 0, v);
                },
                8, 24, 25 => {
                    const a = m.take(false);
                    var k: usize = 0;
                    // rlinecurve: the lines before the last curve.
                    if (op == 25) while (k + 8 <= a.len) : (k += 2) try pen.line(gpa, a[k], a[k + 1]);
                    while (k + 6 <= a.len) : (k += 6) try pen.curve(gpa, a[k..][0..6].*);
                    // rcurveline: one line after the curves.
                    if (op == 24 and k + 2 <= a.len) try pen.line(gpa, a[k], a[k + 1]);
                },
                26, 27 => {
                    // Curves that start and end vertical (vvcurveto) or
                    // horizontal (hhcurveto). The first number of an odd
                    // count is the other axis of the first tangent.
                    const a = m.take(false);
                    var k: usize = 0;
                    var side: f32 = 0;
                    if (a.len % 4 == 1) {
                        side = a[0];
                        k = 1;
                    }
                    while (k + 4 <= a.len) : (k += 4) {
                        const c = a[k..][0..4];
                        try pen.curve(gpa, if (op == 26) .{ side, c[0], c[1], c[2], 0, c[3] } else .{ c[0], side, c[1], c[2], c[3], 0 });
                        side = 0;
                    }
                },
                30, 31 => {
                    // Curves whose first tangent is vertical and horizontal
                    // in turn. The last curve can have a fifth number.
                    const a = m.take(false);
                    var level = op == 31;
                    var k: usize = 0;
                    while (k + 4 <= a.len) : (k += 4) {
                        const c = a[k..][0..4];
                        const end: f32 = if (a.len - k == 5) a[k + 4] else 0;
                        try pen.curve(gpa, if (level) .{ c[0], 0, c[1], c[2], end, c[3] } else .{ 0, c[0], c[1], c[2], c[3], end });
                        level = !level;
                    }
                },
                10 => try m.call(&m.local, depth),
                29 => try m.call(m.global, depth),
                11 => return,
                14 => {
                    // 4 arguments ask for two glyphs of the standard
                    // encoding, one on the other.
                    const a = m.take(m.n == 1 or m.n == 5);
                    if (a.len >= 4) return error.BadFont;
                    m.done = true;
                },
                12 => {
                    const sub = try u8at(code, i);
                    i += 1;
                    try m.escape(sub);
                },
                28 => {
                    const v: i16 = @bitCast(try be16(code, i));
                    i += 2;
                    try m.push(@floatFromInt(v));
                },
                32...246 => try m.push(@floatFromInt(@as(i32, op) - 139)),
                247...250 => {
                    try m.push(@floatFromInt((@as(i32, op) - 247) * 256 + try u8at(code, i) + 108));
                    i += 1;
                },
                251...254 => {
                    try m.push(@floatFromInt(-(@as(i32, op) - 251) * 256 - @as(i32, try u8at(code, i)) - 108));
                    i += 1;
                },
                255 => {
                    // 16 bits, and 16 bits of a fraction.
                    const hi: u32 = try be16(code, i);
                    const lo: u32 = try be16(code, i + 2);
                    i += 4;
                    try m.push(@as(f32, @floatFromInt(@as(i32, @bitCast(hi << 16 | lo)))) / 65536);
                },
                else => return error.BadFont,
            }
        }
    }

    /// The operators of two bytes: the flex curves and the arithmetic.
    fn escape(m: *Machine, op: u8) RunError!void {
        const gpa = m.gpa;
        const pen = &m.pen;
        switch (op) {
            34 => { // hflex
                const a = m.take(false);
                if (a.len < 7) return error.BadFont;
                try pen.curve(gpa, .{ a[0], 0, a[1], a[2], a[3], 0 });
                try pen.curve(gpa, .{ a[4], 0, a[5], -a[2], a[6], 0 });
            },
            35 => { // flex: the 13th number is the depth of the flex
                const a = m.take(false);
                if (a.len < 12) return error.BadFont;
                try pen.curve(gpa, a[0..6].*);
                try pen.curve(gpa, a[6..12].*);
            },
            36 => { // hflex1
                const a = m.take(false);
                if (a.len < 9) return error.BadFont;
                try pen.curve(gpa, .{ a[0], a[1], a[2], a[3], a[4], 0 });
                try pen.curve(gpa, .{ a[5], 0, a[6], a[7], a[8], -(a[1] + a[3] + a[7]) });
            },
            37 => { // flex1
                const a = m.take(false);
                if (a.len < 11) return error.BadFont;
                const dx = a[0] + a[2] + a[4] + a[6] + a[8];
                const dy = a[1] + a[3] + a[5] + a[7] + a[9];
                try pen.curve(gpa, a[0..6].*);
                const flat = @abs(dx) > @abs(dy);
                try pen.curve(gpa, .{ a[6], a[7], a[8], a[9], if (flat) a[10] else -dx, if (flat) -dy else a[10] });
            },
            3, 4, 10, 11, 12, 15, 24 => {
                const b = try m.pop();
                const a = try m.pop();
                const v: f32 = switch (op) {
                    3 => @floatFromInt(@intFromBool(a != 0 and b != 0)),
                    4 => @floatFromInt(@intFromBool(a != 0 or b != 0)),
                    10 => a + b,
                    11 => a - b,
                    12 => if (b == 0) return error.BadFont else a / b,
                    15 => @floatFromInt(@intFromBool(a == b)),
                    else => a * b,
                };
                if (!std.math.isFinite(v)) return error.BadFont;
                try m.push(v);
            },
            5 => try m.push(@floatFromInt(@intFromBool(try m.pop() == 0))),
            9 => try m.push(@abs(try m.pop())),
            14 => try m.push(-try m.pop()),
            18 => _ = try m.pop(),
            20 => {
                const at = try m.pop();
                const v = try m.pop();
                if (!(at >= 0 and at < max_transient)) return error.BadFont;
                m.transient[@intFromFloat(at)] = v;
            },
            21 => {
                const at = try m.pop();
                if (!(at >= 0 and at < max_transient)) return error.BadFont;
                try m.push(m.transient[@intFromFloat(at)]);
            },
            22 => {
                const v2 = try m.pop();
                const v1 = try m.pop();
                const s2 = try m.pop();
                const s1 = try m.pop();
                try m.push(if (v1 <= v2) s1 else s2);
            },
            // A random number above 0. One value keeps the outline the same
            // in each run.
            23 => try m.push(0.5),
            26 => {
                const v = try m.pop();
                if (v < 0) return error.BadFont;
                try m.push(@sqrt(v));
            },
            27 => {
                const v = try m.pop();
                try m.push(v);
                try m.push(v);
            },
            28 => {
                const b = try m.pop();
                const a = try m.pop();
                try m.push(b);
                try m.push(a);
            },
            29 => {
                // A number below 0 copies the top of the stack.
                const v = @max(try m.pop(), 0);
                if (!(v < @as(f32, @floatFromInt(m.n)))) return error.BadFont;
                const k: usize = @intFromFloat(v);
                try m.push(m.stack[m.n - 1 - k]);
            },
            30 => {
                const j = try m.pop();
                const count = try m.pop();
                if (!(count >= 0 and count <= @as(f32, @floatFromInt(m.n))) or !(@abs(j) < 1e6)) return error.BadFont;
                const k: usize = @intFromFloat(count);
                if (k == 0) return;
                const by: usize = @intCast(@mod(@as(i32, @intFromFloat(j)), @as(i32, @intCast(k))));
                std.mem.rotate(f32, m.stack[m.n - k .. m.n], k - by);
            },
            // `dotsection` of Type 1 fonts, which has no effect.
            0 => m.n = 0,
            else => return error.BadFont,
        }
    }
};
