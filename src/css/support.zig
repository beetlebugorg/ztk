//! The check of the values that ztk does not support, at the parse of a
//! sheet. The parser keeps each declaration and adds the message of the
//! check to the diagnostics of the sheet, so a value that ztk reads in
//! another way (`display: none` gives the normal layout) keeps the
//! result of the cascade. A value with a function (`var()`, `calc()`)
//! is not checked: the cascade resolves it. The check looks at each
//! token of the value once: a percentage in a length property, or a word
//! that is not a keyword of the property.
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
