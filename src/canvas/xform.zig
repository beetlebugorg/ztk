//! The affine transforms of canvas items (ticket B1 of
//! docs/dev/canvas-scene.md, ztk#1241).
//!
//! A matrix is six numbers {a b c d e f} in the order of SVG: a point
//! (x, y) goes to (a*x + c*y + e, b*x + d*y + f). `mul(m, n)` gives the
//! matrix that applies `n` first and then `m`. The inverse divides by the
//! determinant; a matrix with a determinant near 0 has no inverse, and an
//! item with it gets no hit. The box of a transformed box is the box of
//! its four mapped corners, rounded out to whole points.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Mat = [6]f64;

pub const identity: Mat = .{ 1, 0, 0, 1, 0, 0 };

/// The matrix of `n` and then `m`.
pub fn mul(m: Mat, n: Mat) Mat {
    return .{
        m[0] * n[0] + m[2] * n[1],
        m[1] * n[0] + m[3] * n[1],
        m[0] * n[2] + m[2] * n[3],
        m[1] * n[2] + m[3] * n[3],
        m[0] * n[4] + m[2] * n[5] + m[4],
        m[1] * n[4] + m[3] * n[5] + m[5],
    };
}

pub fn apply(m: Mat, x: f64, y: f64) [2]f64 {
    return .{ m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5] };
}

pub fn det(m: Mat) f64 {
    return m[0] * m[3] - m[1] * m[2];
}

pub fn invert(m: Mat) ?Mat {
    const dt = det(m);
    if (!std.math.isFinite(dt) or @abs(dt) < 1e-12) return null;
    return .{
        m[3] / dt,
        -m[1] / dt,
        -m[2] / dt,
        m[0] / dt,
        (m[2] * m[5] - m[3] * m[4]) / dt,
        (m[1] * m[4] - m[0] * m[5]) / dt,
    };
}

/// The factor of a length: the square root of the area factor.
pub fn scaleOf(m: Mat) f64 {
    return @sqrt(@abs(det(m)));
}

pub fn translate(dx: f64, dy: f64) Mat {
    return .{ 1, 0, 0, 1, dx, dy };
}

/// A matrix `m` that works around the point (x, y).
pub fn about(m: Mat, x: f64, y: f64) Mat {
    return mul(translate(x, y), mul(m, translate(-x, -y)));
}

/// A turn by `deg` degrees. A positive angle turns from the x axis to the
/// y axis: clockwise on the screen, as in SVG.
pub fn rotate(deg: f64) Mat {
    const r = std.math.degreesToRadians(deg);
    const c = @cos(r);
    const s = @sin(r);
    return .{ c, s, -s, c, 0, 0 };
}

pub fn scale(sx: f64, sy: f64) Mat {
    return .{ sx, 0, 0, sy, 0, 0 };
}

pub fn skew(ax: f64, ay: f64) Mat {
    return .{ 1, @tan(std.math.degreesToRadians(ay)), @tan(std.math.degreesToRadians(ax)), 1, 0, 0 };
}

/// The box of the four mapped corners of `b`, rounded out.
pub fn mapBox(m: Mat, b: [4]i32) [4]i32 {
    const xs = [2]f64{ @floatFromInt(b[0]), @floatFromInt(b[2]) };
    const ys = [2]f64{ @floatFromInt(b[1]), @floatFromInt(b[3]) };
    var lo: [2]f64 = .{ std.math.inf(f64), std.math.inf(f64) };
    var hi: [2]f64 = .{ -std.math.inf(f64), -std.math.inf(f64) };
    for (xs) |x| for (ys) |y| {
        const p = apply(m, x, y);
        lo = .{ @min(lo[0], p[0]), @min(lo[1], p[1]) };
        hi = .{ @max(hi[0], p[0]), @max(hi[1], p[1]) };
    };
    return .{ clampI(@floor(lo[0])), clampI(@floor(lo[1])), clampI(@ceil(hi[0])), clampI(@ceil(hi[1])) };
}

fn clampI(v: f64) i32 {
    if (std.math.isNan(v)) return 0;
    return @intFromFloat(std.math.clamp(v, -1e9, 1e9));
}

/// Reads a matrix from its text: six numbers, or nothing for none.
pub fn parse(text: []const u8) error{Bad}!?Mat {
    var m: Mat = undefined;
    var n: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t\r\n");
    while (words.next()) |word| {
        if (n == 6) return error.Bad;
        const v = std.fmt.parseFloat(f64, word) catch return error.Bad;
        if (!std.math.isFinite(v)) return error.Bad;
        m[n] = v;
        n += 1;
    }
    if (n == 0) return null;
    if (n != 6) return error.Bad;
    return m;
}

/// The text of a matrix, with the shortest form of each number.
pub fn format(buf: []u8, m: Mat) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    for (m, 0..) |v, i| {
        if (i > 0) w.writeByte(' ') catch break;
        // A value within 1e-12 of a whole number is that number, so a
        // turn by 90 degrees gives 0 and not 6.1e-17. -0 prints as 0.
        const r = @round(v);
        const x = if (@abs(v - r) < 1e-12) (if (r == 0) 0 else r) else v;
        if (x == @trunc(x) and @abs(x) < 1e15) w.print("{d}", .{@as(i64, @intFromFloat(x))}) catch break else w.print("{d}", .{x}) catch break;
    }
    return w.buffered();
}

const testing = std.testing;

test "xform: mul, invert, and the order of SVG" {
    const t = translate(10, 20);
    const r = rotate(90);
    const p = apply(mul(t, r), 1, 0);
    try testing.expectApproxEqAbs(@as(f64, 10), p[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 21), p[1], 1e-9);
    const m: Mat = .{ 2, 1, -1, 3, 5, 7 };
    const back = mul(invert(m).?, m);
    for (back, identity) |x, y| try testing.expectApproxEqAbs(y, x, 1e-12);
    try testing.expectEqual(@as(?Mat, null), invert(.{ 1, 2, 2, 4, 0, 0 }));
    const q = apply(about(scale(2, 2), 10, 10), 15, 10);
    try testing.expectApproxEqAbs(@as(f64, 20), q[0], 1e-9);
}

test "xform: parse and format" {
    try testing.expectEqual(@as(?Mat, null), try parse(""));
    try testing.expectEqual(@as(?Mat, null), try parse("  "));
    try testing.expectEqual(@as(?Mat, .{ 1, 0, 0, 1, 2.5, -3 }), try parse("1 0 0 1 2.5 -3"));
    try testing.expectError(error.Bad, parse("1 0 0 1 2"));
    try testing.expectError(error.Bad, parse("1 0 0 1 2 3 4"));
    try testing.expectError(error.Bad, parse("1 0 0 1 x 3"));
    try testing.expectError(error.Bad, parse("1 0 0 1 inf 3"));
    var buf: [200]u8 = undefined;
    try testing.expectEqualStrings("1 0 0 1 2.5 -3", format(&buf, .{ 1, -0.0, 0, 1, 2.5, -3 }));
    try testing.expectEqualStrings("0 1 -1 0 0 0", format(&buf, rotate(90)));
}

test "xform: the box of a turned box" {
    const b = mapBox(about(rotate(45), 0, 0), .{ -10, -10, 10, 10 });
    try testing.expectEqual([4]i32{ -15, -15, 15, 15 }, b);
}
