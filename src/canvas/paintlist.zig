//! The lists of `-fills` and `-strokes` of a canvas item (ticket C8 of
//! docs/dev/canvas-scene.md, ztk#1255).
//!
//! Each list has one dictionary for each layer, from the bottom: a fill
//! has `paint`, `opacity`, and `blend`; a stroke also has `width`,
//! `align`, `cap`, `join`, `miterlimit`, `dash`, and `dashoffset`. `paint`
//! is a color or the name of a paint of `CANVAS paint`. The text splits
//! by the rules of a Tcl list: words between white space, a word in
//! braces with nested braces, or a word in double quotes. The option
//! check reads each entry, and the painter reads the text again at each
//! paint of the item.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const items = @import("items.zig");

/// The blend modes of SVG and CSS. A layer draws with `normal` for now:
/// the blend of the layers is ticket B7.
pub const Blend = enum { normal, multiply, screen, overlay, darken, lighten, @"color-dodge", @"color-burn", @"hard-light", @"soft-light", difference, exclusion, hue, saturation, color, luminosity };

/// The place of a stroke; null in a layer is the `-strokealign` of the item.
pub const Align = items.Align;

pub const Layer = struct {
    paint: []const u8 = "",
    opacity: f64 = 1,
    blend: Blend = .normal,
    width: ?f64 = null,
    @"align": ?Align = null,
    cap: ?items.Cap = null,
    join: ?items.Join = null,
    miterlimit: ?f64 = null,
    dash: ?items.Dash = null,
    dashoffset: f64 = 0,
};

pub const Error = error{ BadList, OutOfMemory };

/// Splits a Tcl list into its words, in `a`.
pub fn split(a: std.mem.Allocator, text: []const u8) Error![][]const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    var i: usize = 0;
    while (true) {
        while (i < text.len and std.ascii.isWhitespace(text[i])) i += 1;
        if (i >= text.len) break;
        if (text[i] == '{') {
            var depth: usize = 1;
            const s = i + 1;
            i += 1;
            while (i < text.len and depth > 0) : (i += 1) {
                if (text[i] == '\\') {
                    i += 1;
                    continue;
                }
                if (text[i] == '{') depth += 1;
                if (text[i] == '}') depth -= 1;
            }
            if (depth != 0) return error.BadList;
            try out.append(a, text[s .. i - 1]);
            if (i < text.len and !std.ascii.isWhitespace(text[i])) return error.BadList;
        } else if (text[i] == '"') {
            const s = i + 1;
            i += 1;
            while (i < text.len and text[i] != '"') : (i += 1) {
                if (text[i] == '\\') i += 1;
            }
            if (i >= text.len) return error.BadList;
            try out.append(a, text[s..i]);
            i += 1;
            if (i < text.len and !std.ascii.isWhitespace(text[i])) return error.BadList;
        } else {
            const s = i;
            while (i < text.len and !std.ascii.isWhitespace(text[i])) i += 1;
            try out.append(a, text[s..i]);
        }
    }
    return out.toOwnedSlice(a);
}

/// Reads a list of layers. `stroke` allows the keys of a stroke. The
/// message of an error goes to `msg`.
pub fn parse(a: std.mem.Allocator, text: []const u8, stroke: bool, scaling: f64, msg: *[]const u8, buf: []u8) Error![]Layer {
    const words = split(a, text) catch |e| {
        msg.* = std.fmt.bufPrint(buf, "bad list \"{s}\"", .{text}) catch "bad list";
        return e;
    };
    const out = try a.alloc(Layer, words.len);
    for (words, out) |wd, *l| {
        l.* = .{};
        const kv = split(a, wd) catch |e| {
            msg.* = std.fmt.bufPrint(buf, "bad layer \"{s}\"", .{wd}) catch "bad layer";
            return e;
        };
        if (kv.len % 2 != 0) {
            msg.* = std.fmt.bufPrint(buf, "bad layer \"{s}\": must be a list of keys and values", .{wd}) catch "bad layer";
            return error.BadList;
        }
        var k: usize = 0;
        while (k < kv.len) : (k += 2) {
            const key = kv[k];
            const v = kv[k + 1];
            if (!setKey(l, key, v, stroke, scaling)) {
                const keys = if (stroke) "paint, opacity, blend, width, align, cap, join, miterlimit, dash, or dashoffset" else "paint, opacity, or blend";
                msg.* = std.fmt.bufPrint(buf, "bad layer key or value \"{s} {s}\": the keys are {s}", .{ key, v, keys }) catch "bad layer";
                return error.BadList;
            }
        }
    }
    return out;
}

fn num(v: []const u8) ?f64 {
    const x = std.fmt.parseFloat(f64, std.mem.trim(u8, v, " ")) catch return null;
    return if (std.math.isFinite(x)) x else null;
}

fn setKey(l: *Layer, key: []const u8, v: []const u8, stroke: bool, scaling: f64) bool {
    const eq = std.mem.eql;
    if (eq(u8, key, "paint")) {
        l.paint = v;
    } else if (eq(u8, key, "opacity")) {
        l.opacity = std.math.clamp(num(v) orelse return false, 0, 1);
    } else if (eq(u8, key, "blend")) {
        l.blend = std.meta.stringToEnum(Blend, v) orelse return false;
    } else if (!stroke) {
        return false;
    } else if (eq(u8, key, "width")) {
        const x = items.parseDist(v, scaling) orelse return false;
        if (x < 0) return false;
        l.width = x;
    } else if (eq(u8, key, "align")) {
        l.@"align" = std.meta.stringToEnum(Align, v) orelse return false;
    } else if (eq(u8, key, "cap")) {
        l.cap = std.meta.stringToEnum(items.Cap, v) orelse return false;
    } else if (eq(u8, key, "join")) {
        l.join = std.meta.stringToEnum(items.Join, v) orelse return false;
    } else if (eq(u8, key, "miterlimit")) {
        const x = num(v) orelse return false;
        if (x < 1) return false;
        l.miterlimit = x;
    } else if (eq(u8, key, "dash")) {
        var d: items.Dash = .{};
        if (!items.parseDash(v, &d)) return false;
        l.dash = d;
    } else if (eq(u8, key, "dashoffset")) {
        l.dashoffset = items.parseDist(v, scaling) orelse return false;
    } else return false;
    return true;
}

const testing = std.testing;

test "paintlist: split and parse" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const w = try split(a, " a {b {c d}} \"e f\" g ");
    try testing.expectEqual(@as(usize, 4), w.len);
    try testing.expectEqualStrings("b {c d}", w[1]);
    try testing.expectEqualStrings("e f", w[2]);
    try testing.expectError(error.BadList, split(a, "{a"));
    var msg: []const u8 = "";
    var buf: [200]u8 = undefined;
    const ls = try parse(a, "{paint red opacity 0.5} {paint g1 blend multiply}", false, 1, &msg, &buf);
    try testing.expectEqual(@as(usize, 2), ls.len);
    try testing.expectEqual(@as(f64, 0.5), ls[0].opacity);
    try testing.expectEqualStrings("g1", ls[1].paint);
    try testing.expectError(error.BadList, parse(a, "{paint red width 3}", false, 1, &msg, &buf));
    try testing.expectEqualStrings("bad layer key or value \"width 3\": the keys are paint, opacity, or blend", msg);
    const st = try parse(a, "{paint blue width 6 cap round dash {4 2}}", true, 1, &msg, &buf);
    try testing.expectEqual(@as(f64, 6), st[0].width.?);
    try testing.expectEqual(items.Cap.round, st[0].cap.?);
    try testing.expectEqual(@as(u8, 2), st[0].dash.?.n);
    try testing.expectError(error.BadList, parse(a, "{paint}", true, 1, &msg, &buf));
}
