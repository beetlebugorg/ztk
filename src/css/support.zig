//! The check of the values that ztk does not support, at the parse of a
//! sheet. The parser keeps each declaration and adds the message of the
//! check to the diagnostics of the sheet, so a value that ztk reads in
//! another way (`display: none` gives the normal layout) keeps the
//! result of the cascade. A value with a function (`var()`, `calc()`)
//! is not checked: the cascade resolves it. The check looks at each
//! token of the value once: a percentage in a length property, a word
//! that is not a keyword of the property, or a `linear-gradient` with
//! more than two stops or with stop positions.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const parse = @import("parse.zig");
const Token = @import("token.zig").Token;

/// The keywords that a length property takes, other than `inherit` and
/// `initial`. Null when the property is no length property.
fn lengthKeywords(prop: parse.Prop) ?[]const []const u8 {
    return switch (prop) {
        .width, .height, .flex_basis, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left => &.{"auto"},
        .max_width, .max_height => &.{"none"},
        .row_gap, .column_gap, .gap => &.{"normal"},
        .min_width, .min_height, .padding, .padding_top, .padding_right, .padding_bottom, .padding_left, .border_width, .outline_offset => &.{},
        else => null,
    };
}

/// The message of a value that ztk does not support, written into `buf`,
/// or null. `name` is the name of the property in the sheet.
pub fn check(buf: []u8, name: []const u8, prop: parse.Prop, value: []const Token) ?[]const u8 {
    if (prop == .background) {
        for (value) |t| if (t == .function and std.ascii.eqlIgnoreCase(t.function, "var")) return null;
        return gradient(value);
    }
    for (value) |t| if (t == .function) return null;
    if (prop == .display) {
        var word: ?[]const u8 = null;
        for (value) |t| switch (t) {
            .whitespace => {},
            .ident => |n| word = n,
            else => return null,
        };
        const w = word orelse return null;
        for ([_][]const u8{ "flex", "block", "inherit", "initial" }) |k| if (std.ascii.eqlIgnoreCase(w, k)) return null;
        const see = if (std.ascii.eqlIgnoreCase(w, "none")) " (see #626)" else "";
        return std.fmt.bufPrint(buf, "display: {s} is not supported{s}", .{ w, see }) catch null;
    }
    const kws = lengthKeywords(prop) orelse return null;
    for (value) |t| switch (t) {
        .percentage => return std.fmt.bufPrint(buf, "{s}: a percentage is not supported", .{name}) catch null,
        .dimension => |d| if (std.mem.eql(u8, d.unit, "%")) {
            return std.fmt.bufPrint(buf, "{s}: a percentage is not supported", .{name}) catch null;
        },
        .ident => |n| {
            var ok = std.ascii.eqlIgnoreCase(n, "inherit") or std.ascii.eqlIgnoreCase(n, "initial");
            for (kws) |k| ok = ok or std.ascii.eqlIgnoreCase(n, k);
            if (!ok) return std.fmt.bufPrint(buf, "{s}: {s} is not a length", .{ name, n }) catch null;
        },
        else => {},
    };
    return null;
}

/// A `linear-gradient` with more than two stops, or with a position other
/// than 0% on the first stop or 100% on the last: ztk draws the first and
/// the last color at the two ends (#753).
fn gradient(value: []const Token) ?[]const u8 {
    if (value.len < 2 or value[0] != .function or !std.ascii.eqlIgnoreCase(value[0].function, "linear-gradient")) return null;
    // The parts between the commas at the top level of the function.
    var parts: [64][]const Token = undefined;
    var n: usize = 0;
    var depth: usize = 0;
    var start: usize = 1;
    for (value[1..], 1..) |t, i| switch (t) {
        .function, .lparen => depth += 1,
        .rparen => {
            if (depth == 0) {
                if (n < parts.len) parts[n] = value[start..i];
                n += 1;
                break;
            }
            depth -= 1;
        },
        .comma => if (depth == 0) {
            if (n < parts.len) parts[n] = value[start..i];
            n += 1;
            start = i + 1;
        },
        else => {},
    };
    if (n < 2 or n > parts.len) return null;
    // The first part is a direction when it is an angle or starts with `to`.
    const head = trim(parts[0]);
    const first: usize = if (head.len > 0 and ((head[0] == .dimension and std.ascii.eqlIgnoreCase(head[0].dimension.unit, "deg")) or (head[0] == .ident and std.ascii.eqlIgnoreCase(head[0].ident, "to")))) 1 else 0;
    const stops = parts[first..n];
    if (stops.len > 2) return "linear-gradient: only 2 colors are supported; ztk draws the first and the last";
    for (stops, 0..) |p, k| {
        const want: f32 = if (k == 0) 0 else 100;
        var count: usize = 0;
        var t = trim(p);
        while (t.len > 1) {
            const last = t[t.len - 1];
            const ok = switch (last) {
                .percentage => |v| v == want,
                .dimension => false,
                .number => |v| v == 0 and want == 0,
                else => break,
            };
            if (!ok) return "linear-gradient: color stop positions are not supported";
            count += 1;
            t = trim(t[0 .. t.len - 1]);
            if (count == 2) break;
        }
    }
    return null;
}

fn trim(t: []const Token) []const Token {
    var a: usize = 0;
    var b = t.len;
    while (a < b and t[a] == .whitespace) a += 1;
    while (b > a and t[b - 1] == .whitespace) b -= 1;
    return t[a..b];
}
