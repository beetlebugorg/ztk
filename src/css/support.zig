//! The check of the values that ztk does not support, at the parse of a
//! sheet. The parser keeps each declaration and adds the message of the
//! check to the diagnostics of the sheet, so a value that ztk reads in
//! another way (`display: grid` gives the normal layout) keeps the
//! result of the cascade. A value with a function (`var()`, `calc()`)
//! is not checked: the cascade resolves it. The check looks at each
//! token of the value once: a percentage in a length property, a word
//! that is not a keyword of the property, or a `linear-gradient` with
//! more than 8 colors or with stop positions in a unit other than
//! percent, a word of `overflow` that is not a keyword of it, and a
//! track of a grid template outside the subset of `grid_solve.zig`, and
//! a place of `grid-column` or `grid-row` outside the subset of
//! `value.zig`, such as the name of a line. A
//! length in percent is supported in the sizes, the margins, and the
//! gaps of the flex and the grid layout.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const parse = @import("parse.zig");
const Token = @import("token.zig").Token;
const value_mod = @import("value.zig");

/// The keywords that a length property takes, other than `inherit` and
/// `initial`. Null when the property is no length property.
fn lengthKeywords(prop: parse.Prop) ?[]const []const u8 {
    return switch (prop) {
        .width, .height, .flex_basis, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left => &.{"auto"},
        .max_width, .max_height => &.{"none"},
        .row_gap, .column_gap, .gap => &.{"normal"},
        .min_width, .min_height, .padding, .padding_top, .padding_right, .padding_bottom, .padding_left, .border_width, .outline_offset, .outline_width, .border_top_width, .border_right_width, .border_bottom_width, .border_left_width => &.{},
        else => null,
    };
}

/// `backdrop-filter`: `none`, or one `blur()`, which ztk draws with the
/// material `popover` of the system. Each value gives a note.
fn backdropFilter(value: []const Token) ?[]const u8 {
    var fns: usize = 0;
    var blur = false;
    for (value) |t| switch (t) {
        .function => |f| {
            fns += 1;
            blur = std.ascii.eqlIgnoreCase(f, "blur");
            if (std.ascii.eqlIgnoreCase(f, "var")) return null;
        },
        .ident => |n| if (fns == 0 and (std.ascii.eqlIgnoreCase(n, "none") or std.ascii.eqlIgnoreCase(n, "inherit") or std.ascii.eqlIgnoreCase(n, "initial"))) return null,
        else => {},
    };
    if (fns == 1 and blur) return "backdrop-filter: blur() is the material popover of the system (see backdrop); a backend with no materials draws the background";
    return "backdrop-filter: only blur() is supported";
}

/// True when the flex and grid layout take the property in percent of
/// the content box of the container.
fn percentOk(prop: parse.Prop) bool {
    return switch (prop) {
        .width, .height, .min_width, .min_height, .max_width, .max_height, .flex_basis, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left, .padding, .padding_top, .padding_right, .padding_bottom, .padding_left, .gap, .row_gap, .column_gap => true,
        else => false,
    };
}

/// The subset of `grid-template-columns`, `grid-template-rows`, and
/// `grid-auto-*`: lengths, percents, `fr`, `auto`, `minmax(MIN, MAX)`,
/// `fit-content(MAX)`,
/// and `repeat(N, ...)`.
fn tracks(buf: []u8, name: []const u8, value: []const Token) ?[]const u8 {
    for (value) |t| switch (t) {
        .whitespace, .comma, .rparen, .number, .percentage => {},
        .dimension => {},
        .function => |f| if (!std.ascii.eqlIgnoreCase(f, "repeat") and !std.ascii.eqlIgnoreCase(f, "minmax") and !std.ascii.eqlIgnoreCase(f, "fit-content") and !std.ascii.eqlIgnoreCase(f, "var") and !std.ascii.eqlIgnoreCase(f, "calc")) {
            return std.fmt.bufPrint(buf, "{s}: {s}() is not supported", .{ name, f }) catch null;
        },
        .ident => |n| {
            var ok = false;
            for ([_][]const u8{ "auto", "none", "min-content", "max-content", "inherit", "initial" }) |k| ok = ok or std.ascii.eqlIgnoreCase(n, k);
            // `subgrid` alone, in a template of a grid item.
            if (std.ascii.eqlIgnoreCase(n, "subgrid") and value.len == 1 and (std.mem.eql(u8, name, "grid-template-columns") or std.mem.eql(u8, name, "grid-template-rows"))) ok = true;
            if (!ok) return std.fmt.bufPrint(buf, "{s}: {s} is not supported", .{ name, n }) catch null;
        },
        else => return std.fmt.bufPrint(buf, "{s}: the value is not supported", .{name}) catch null,
    };
    return null;
}

/// The message of a value that ztk does not support, written into `buf`,
/// or null. `name` is the name of the property in the sheet.
pub fn check(buf: []u8, name: []const u8, prop: parse.Prop, value: []const Token) ?[]const u8 {
    if (prop == .background) {
        for (value) |t| if (t == .function and std.ascii.eqlIgnoreCase(t.function, "var")) return null;
        return gradient(value);
    }
    if (prop == .grid_template_columns or prop == .grid_template_rows or prop == .grid_auto_columns or prop == .grid_auto_rows) return tracks(buf, name, value);
    if (prop == .backdrop_filter) return backdropFilter(value);
    switch (prop) {
        .grid_column, .grid_row => if (value_mod.parseGridPlace(value) == null) return gridPlace(buf, name, value),
        .grid_column_start, .grid_column_end, .grid_row_start, .grid_row_end => if (value_mod.parseGridEdge(value) == null) return gridPlace(buf, name, value),
        .grid_template_areas => if (value_mod.parseGridAreas(value) == null) return std.fmt.bufPrint(buf, "{s}: the areas must be rows of the same length, and each name a rectangle", .{name}) catch null,
        .grid_auto_flow => if (value_mod.parseGridFlow(value) == null) return std.fmt.bufPrint(buf, "{s}: must be row or column, and dense", .{name}) catch null,
        .grid_area => if (value_mod.parseGridArea(value) == null) return std.fmt.bufPrint(buf, "{s}: only the name of an area is supported", .{name}) catch null,
        .container_type, .container_name, .container => return container(buf, name, prop, value),
        .aspect_ratio => if (value_mod.parseRatio(value) == null) {
            for (value) |t| if (t == .function or (t == .ident and value.len == 1 and (std.ascii.eqlIgnoreCase(t.ident, "inherit") or std.ascii.eqlIgnoreCase(t.ident, "initial")))) return null;
            return std.fmt.bufPrint(buf, "{s}: must be auto, or a ratio such as 16 / 9", .{name}) catch null;
        },
        else => {},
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
        for ([_][]const u8{ "flex", "grid", "block", "none", "inherit", "initial" }) |k| if (std.ascii.eqlIgnoreCase(w, k)) return null;
        return std.fmt.bufPrint(buf, "display: {s} is not supported", .{w}) catch null;
    }
    if (prop == .overflow or prop == .overflow_x or prop == .overflow_y) {
        for (value) |t| switch (t) {
            .whitespace => {},
            .ident => |n| {
                var ok = false;
                for ([_][]const u8{ "visible", "hidden", "clip", "scroll", "auto", "inherit", "initial" }) |k| ok = ok or std.ascii.eqlIgnoreCase(n, k);
                if (!ok) return std.fmt.bufPrint(buf, "{s}: {s} is not supported", .{ name, n }) catch null;
            },
            else => return std.fmt.bufPrint(buf, "{s}: the value is not supported", .{name}) catch null,
        };
        return null;
    }
    const kws = lengthKeywords(prop) orelse return null;
    const pct_ok = percentOk(prop);
    for (value) |t| switch (t) {
        .percentage => if (!pct_ok) return std.fmt.bufPrint(buf, "{s}: a percentage is not supported", .{name}) catch null,
        .dimension => |d| if (std.mem.eql(u8, d.unit, "%") and !pct_ok) {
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

/// `container-type`, `container-name`, and `container: NAME / TYPE`.
fn container(buf: []u8, name: []const u8, prop: parse.Prop, value: []const Token) ?[]const u8 {
    var slash = value.len;
    for (value, 0..) |t, i| switch (t) {
        .function => return null,
        .ident => |w| if (value.len == 1 and (std.ascii.eqlIgnoreCase(w, "inherit") or std.ascii.eqlIgnoreCase(w, "initial"))) return null,
        .delim => |d| if (d == '/' and prop == .container and slash == value.len) {
            slash = i;
        },
        else => {},
    };
    const kind: ?[]const Token = if (prop == .container_type) value else if (slash < value.len) value[slash + 1 ..] else null;
    if (kind) |k| if (value_mod.parseContainerType(k) == null) return std.fmt.bufPrint(buf, "{s}: the type must be normal, size, or inline-size", .{name}) catch null;
    if (prop == .container_type) return null;
    var words: usize = 0;
    for (value[0..slash]) |t| switch (t) {
        .whitespace => {},
        .ident => |w| {
            words += 1;
            if (!parse.nameOk(w) and !(std.ascii.eqlIgnoreCase(w, "none") and trim(value[0..slash]).len == 1)) return std.fmt.bufPrint(buf, "{s}: {s} is not the name of a container", .{ name, w }) catch null;
        },
        else => words = 0,
    };
    if (words == 0) return std.fmt.bufPrint(buf, "{s}: the value is not supported", .{name}) catch null;
    return null;
}

/// A `linear-gradient` with more than 8 colors, or with a stop position
/// in a unit other than percent: ztk draws a part of it (#753).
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
    if (stops.len > 8) return "linear-gradient: at most 8 colors are supported; ztk draws the first and the last";
    for (stops) |p| {
        var count: usize = 0;
        var t = trim(p);
        while (t.len > 1 and count < 2) : (count += 1) {
            switch (t[t.len - 1]) {
                .percentage, .number => {},
                .dimension => return "linear-gradient: color stop positions are supported only in percent",
                else => break,
            }
            t = trim(t[0 .. t.len - 1]);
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

/// The message of a grid place outside the subset of `value.zig`: the
/// name of a line, or any other word.
fn gridPlace(buf: []u8, name: []const u8, value: []const Token) ?[]const u8 {
    for (value) |t| if (t == .function) return null;
    for (value) |t| if (t == .ident) {
        const w = t.ident;
        if (!std.ascii.eqlIgnoreCase(w, "span") and !std.ascii.eqlIgnoreCase(w, "auto") and !std.ascii.eqlIgnoreCase(w, "inherit") and !std.ascii.eqlIgnoreCase(w, "initial"))
            return std.fmt.bufPrint(buf, "{s}: named lines are not supported", .{name}) catch null;
    };
    for (value) |t| if (t == .ident and (std.ascii.eqlIgnoreCase(t.ident, "inherit") or std.ascii.eqlIgnoreCase(t.ident, "initial"))) return null;
    return std.fmt.bufPrint(buf, "{s}: this value is not supported", .{name}) catch null;
}
