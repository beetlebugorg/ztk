//! The parsers of the font render settings of an X11 desktop (ztk#2170):
//! the `Xft` lines of the X resources and the `Xft/` settings of
//! XSETTINGS. Each gives a `fontrender.Settings` record with the fields
//! that its source sets.
//!
//! The X resources are the text of the property `RESOURCE_MANAGER` of the
//! root window: one `name: value` line for each resource. A line of
//! `Xft.NAME` or `Xft*NAME` sets `dpi`, `antialias`, `hinting`,
//! `hintstyle`, `rgba`, `lcdfilter`, or `autohint`. A value is a name of
//! fontconfig (`hintslight`, `rgb`, `lcddefault`) or its number.
//!
//! XSETTINGS is the property `_XSETTINGS_SETTINGS` of the owner of the
//! selection `_XSETTINGS_S0`. Its bytes are: the byte order (0 for
//! least significant byte first), 3 bytes of padding, a serial, the
//! count of settings, and then each setting: its type (0 integer, 1
//! string, 2 color), 1 byte of padding, the length of the name, the name
//! padded to 4 bytes, a serial, and the value. An integer is 4 bytes. A
//! string is its length and its bytes padded to 4 bytes. A color is 8
//! bytes. `Xft/DPI` is the dpi times 1024; -1 is the default of the
//! desktop. `Gtk/EnableAnimations` 0 asks for less motion.
//!
//! The source of the formats is the XSETTINGS specification of
//! freedesktop.org and the documentation of Xft (docs/references/x11.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const fr = @import("../../text/fontrender.zig");
const Settings = fr.Settings;

/// The `Xft` settings in the text of the X resources.
pub fn fromResources(text: []const u8) Settings {
    var s: Settings = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const key = std.mem.trim(u8, line[0..colon], " \t");
        if (key.len < 5 or !std.mem.startsWith(u8, key, "Xft") or (key[3] != '.' and key[3] != '*')) continue;
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t\r");
        set(&s, key[4..], value);
    }
    return s;
}

/// Sets the field of the setting `name` (with no prefix) from its value
/// as text. A bad value leaves the field as it is.
fn set(s: *Settings, name: []const u8, value: []const u8) void {
    const eq = std.ascii.eqlIgnoreCase;
    if (eq(name, "dpi")) {
        const v = std.fmt.parseFloat(f32, value) catch return;
        if (v >= 24 and v <= 960) s.dpi = v;
    } else if (eq(name, "antialias")) {
        s.antialias = boolean(value) orelse return;
    } else if (eq(name, "hinting")) {
        s.hinting = boolean(value) orelse return;
    } else if (eq(name, "autohint")) {
        s.autohint = boolean(value) orelse return;
    } else if (eq(name, "hintstyle")) {
        s.hintstyle = named(fr.HintStyle, value, &.{ "hintnone", "hintslight", "hintmedium", "hintfull" }, &.{ .none, .slight, .medium, .full }) orelse return;
    } else if (eq(name, "rgba")) {
        // The numbers of fontconfig: 0 unknown, 1 rgb, 2 bgr, 3 vrgb,
        // 4 vbgr, 5 none.
        if (std.fmt.parseInt(u8, value, 10)) |n| {
            s.rgba = switch (n) {
                1 => .rgb,
                2 => .bgr,
                3 => .vrgb,
                4 => .vbgr,
                5 => .none,
                else => return,
            };
            return;
        } else |_| {}
        s.rgba = named(fr.Rgba, value, &.{ "none", "rgb", "bgr", "vrgb", "vbgr" }, &.{ .none, .rgb, .bgr, .vrgb, .vbgr }) orelse return;
    } else if (eq(name, "lcdfilter")) {
        s.lcdfilter = named(fr.LcdFilter, value, &.{ "lcdnone", "lcddefault", "lcdlight", "lcdlegacy" }, &.{ .none, .default, .light, .legacy }) orelse return;
    }
}

/// A value of `names` (the same order as `values`), or its index.
fn named(comptime T: type, value: []const u8, names: []const []const u8, values: []const T) ?T {
    for (names, values) |n, v| if (std.ascii.eqlIgnoreCase(value, n)) return v;
    const i = std.fmt.parseInt(usize, value, 10) catch return null;
    return if (i < values.len) values[i] else null;
}

fn boolean(value: []const u8) ?bool {
    const eq = std.ascii.eqlIgnoreCase;
    for ([_][]const u8{ "1", "true", "on", "yes" }) |t| if (eq(value, t)) return true;
    for ([_][]const u8{ "0", "false", "off", "no" }) |f| if (eq(value, f)) return false;
    return null;
}

/// The `Xft/` settings in the bytes of the property `_XSETTINGS_SETTINGS`.
/// Bad bytes end the read with the settings before them.
pub fn fromXsettings(b: []const u8) Settings {
    var s: Settings = .{};
    var it: Iter = .init(b);
    while (it.next()) |e| switch (e.value) {
        .int => |v| integer(&s, e.name, v),
        .string => |v| if (prefixed(e.name)) |k| set(&s, k, v),
        .color => {},
    };
    return s;
}

/// The integer setting `name` of the bytes of XSETTINGS, or null.
pub fn xsettingsInt(b: []const u8, name: []const u8) ?i32 {
    var it: Iter = .init(b);
    while (it.next()) |e| if (std.mem.eql(u8, e.name, name)) switch (e.value) {
        .int => |v| return v,
        else => return null,
    };
    return null;
}

/// Less motion from the bytes of XSETTINGS: `Gtk/EnableAnimations` 0
/// (GNOME writes it from `enable-animations`). Null: no such setting.
pub fn reducedMotion(b: []const u8) ?bool {
    const v = xsettingsInt(b, "Gtk/EnableAnimations") orelse return null;
    return v == 0;
}

/// One setting of XSETTINGS.
const Entry = struct {
    name: []const u8,
    value: union(enum) { int: i32, string: []const u8, color },
};

/// The settings of the bytes of XSETTINGS, in order. Bad bytes end it.
const Iter = struct {
    b: []const u8,
    order: std.builtin.Endian,
    left: u32,
    at: usize = 12,

    fn init(b: []const u8) Iter {
        if (b.len < 12) return .{ .b = b, .order = .little, .left = 0 };
        const order: std.builtin.Endian = if (b[0] == 1) .big else .little;
        return .{ .b = b, .order = order, .left = std.mem.readInt(u32, b[8..12], order) };
    }

    fn next(it: *Iter) ?Entry {
        if (it.left == 0) return null;
        it.left -= 1;
        const e = it.read();
        if (e == null) it.left = 0;
        return e;
    }

    fn read(it: *Iter) ?Entry {
        const b = it.b;
        var at = it.at;
        if (at + 4 > b.len) return null;
        const typ = b[at];
        const name_len: usize = std.mem.readInt(u16, b[at + 2 ..][0..2], it.order);
        at += 4;
        if (at + name_len > b.len) return null;
        const name = b[at..][0..name_len];
        // The name padded to 4 bytes, and the serial.
        at += pad4(name_len) + 4;
        if (at > b.len) return null;
        var e: Entry = .{ .name = name, .value = .color };
        switch (typ) {
            0 => {
                if (at + 4 > b.len) return null;
                e.value = .{ .int = std.mem.readInt(i32, b[at..][0..4], it.order) };
                at += 4;
            },
            1 => {
                if (at + 4 > b.len) return null;
                const n: usize = std.mem.readInt(u32, b[at..][0..4], it.order);
                at += 4;
                if (n > b.len or at + n > b.len) return null;
                e.value = .{ .string = b[at..][0..n] };
                at += pad4(n);
            },
            2 => {
                if (at + 8 > b.len) return null;
                at += 8;
            },
            else => return null,
        }
        it.at = at;
        return e;
    }
};

fn pad4(n: usize) usize {
    return (n + 3) & ~@as(usize, 3);
}

/// The name of an `Xft/` setting with no prefix, or null.
fn prefixed(name: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, name, "Xft/")) return null;
    return name[4..];
}

/// An integer setting of XSETTINGS. -1 is the default of the desktop.
fn integer(s: *Settings, name: []const u8, v: i32) void {
    const k = prefixed(name) orelse return;
    if (v < 0) return;
    const eq = std.ascii.eqlIgnoreCase;
    if (eq(k, "DPI")) {
        const dpi = @as(f32, @floatFromInt(v)) / 1024;
        if (dpi >= 24 and dpi <= 960) s.dpi = dpi;
    } else if (eq(k, "Antialias")) {
        s.antialias = v != 0;
    } else if (eq(k, "Hinting")) {
        s.hinting = v != 0;
    } else if (eq(k, "Autohint")) {
        s.autohint = v != 0;
    } else if (eq(k, "HintStyle")) {
        // A number of fontconfig, as some desktops write it.
        if (v <= 3) s.hintstyle = @fromBackingInt(@intCast(v));
    }
}

test "xft: the settings of the X resources" {
    const s = fromResources("*.foreground: black\nXft.antialias:\t0\nXft.dpi:\t144\nXft.hinting: true\n" ++
        "Xft.hintstyle: hintslight\nXft.rgba: bgr\nXft.lcdfilter:\tlcdlight\r\nXft*autohint: 1\n");
    try std.testing.expectEqual(@as(?f32, 144), s.dpi);
    try std.testing.expectEqual(@as(?bool, false), s.antialias);
    try std.testing.expectEqual(@as(?bool, true), s.hinting);
    try std.testing.expectEqual(@as(?fr.HintStyle, .slight), s.hintstyle);
    try std.testing.expectEqual(@as(?fr.Rgba, .bgr), s.rgba);
    try std.testing.expectEqual(@as(?fr.LcdFilter, .light), s.lcdfilter);
    try std.testing.expectEqual(@as(?bool, true), s.autohint);
}

test "xft: the numbers of fontconfig and the bad values" {
    const s = fromResources("Xft.hintstyle: 3\nXft.rgba: 1\nXft.lcdfilter: 0\nXft.antialias: maybe\nXft.dpi: big\n");
    try std.testing.expectEqual(@as(?fr.HintStyle, .full), s.hintstyle);
    try std.testing.expectEqual(@as(?fr.Rgba, .rgb), s.rgba);
    try std.testing.expectEqual(@as(?fr.LcdFilter, .none), s.lcdfilter);
    try std.testing.expectEqual(@as(?bool, null), s.antialias);
    try std.testing.expectEqual(@as(?f32, null), s.dpi);
}

test "xft: the dpi of the X resources" {
    try std.testing.expectEqual(@as(?f32, 192), fromResources("Xft.dpi: 192").dpi);
    try std.testing.expectEqual(@as(?f32, 120), fromResources("Xft.dpi:120.0\r\n").dpi);
    try std.testing.expectEqual(@as(?f32, null), fromResources("Xft.dpix: 144\n").dpi);
    try std.testing.expectEqual(@as(?f32, null), fromResources("Xft.dpi: 0\n").dpi);
    try std.testing.expectEqual(@as(?f32, null), fromResources("").dpi);
    try std.testing.expectEqual(Settings{}, fromResources("Xcursor.size: 24\n"));
}

/// The bytes of XSETTINGS with an integer and a string setting, in the
/// byte order `order`, for the tests.
fn testXsettings(buf: []u8, order: std.builtin.Endian) []u8 {
    var w: usize = 0;
    const put = struct {
        fn bytes(b: []u8, at: *usize, v: []const u8) void {
            @memcpy(b[at.*..][0..v.len], v);
            at.* += v.len;
        }
        fn int(b: []u8, at: *usize, comptime T: type, v: T, o: std.builtin.Endian) void {
            std.mem.writeInt(T, b[at.*..][0..@sizeOf(T)], v, o);
            at.* += @sizeOf(T);
        }
    };
    put.bytes(buf, &w, &.{ if (order == .big) 1 else 0, 0, 0, 0 });
    put.int(buf, &w, u32, 7, order);
    put.int(buf, &w, u32, 4, order);
    // Xft/DPI, 147456 (144 dpi).
    put.bytes(buf, &w, &.{ 0, 0 });
    put.int(buf, &w, u16, 7, order);
    put.bytes(buf, &w, "Xft/DPI\x00");
    put.int(buf, &w, u32, 0, order);
    put.int(buf, &w, i32, 144 * 1024, order);
    // A color: Gtk/Color.
    put.bytes(buf, &w, &.{ 2, 0 });
    put.int(buf, &w, u16, 9, order);
    put.bytes(buf, &w, "Gtk/Color\x00\x00\x00");
    put.int(buf, &w, u32, 0, order);
    put.bytes(buf, &w, &.{ 0, 0, 0, 0, 0, 0, 0, 0 });
    // Xft/HintStyle, "hintfull".
    put.bytes(buf, &w, &.{ 1, 0 });
    put.int(buf, &w, u16, 13, order);
    put.bytes(buf, &w, "Xft/HintStyle\x00\x00\x00");
    put.int(buf, &w, u32, 0, order);
    put.int(buf, &w, u32, 8, order);
    put.bytes(buf, &w, "hintfull");
    // Xft/Antialias, 0.
    put.bytes(buf, &w, &.{ 0, 0 });
    put.int(buf, &w, u16, 13, order);
    put.bytes(buf, &w, "Xft/Antialias\x00\x00\x00");
    put.int(buf, &w, u32, 0, order);
    put.int(buf, &w, i32, 0, order);
    return buf[0..w];
}

test "xft: the settings of XSETTINGS in both byte orders" {
    var buf: [256]u8 = undefined;
    for ([_]std.builtin.Endian{ .little, .big }) |o| {
        const s = fromXsettings(testXsettings(&buf, o));
        try std.testing.expectEqual(@as(?f32, 144), s.dpi);
        try std.testing.expectEqual(@as(?fr.HintStyle, .full), s.hintstyle);
        try std.testing.expectEqual(@as(?bool, false), s.antialias);
    }
}

test "xft: XSETTINGS with cut bytes keeps the settings before the cut" {
    var buf: [256]u8 = undefined;
    const b = testXsettings(&buf, .little);
    var n: usize = 0;
    while (n < b.len) : (n += 1) {
        const s = fromXsettings(b[0..n]);
        if (s.dpi) |d| try std.testing.expectEqual(@as(f32, 144), d);
    }
    try std.testing.expectEqual(Settings{}, fromXsettings(&.{ 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff }));
}

test "xft: less motion from Gtk/EnableAnimations of XSETTINGS" {
    var buf: [256]u8 = undefined;
    for ([_]std.builtin.Endian{ .little, .big }) |o| {
        for ([_]i32{ 0, 1 }) |v| {
            var w: usize = 0;
            const b = buf[0..];
            b[0] = if (o == .big) 1 else 0;
            @memset(b[1..4], 0);
            std.mem.writeInt(u32, b[4..8], 1, o);
            std.mem.writeInt(u32, b[8..12], 1, o);
            w = 12;
            b[w] = 0;
            b[w + 1] = 0;
            std.mem.writeInt(u16, b[w + 2 ..][0..2], 20, o);
            w += 4;
            @memcpy(b[w..][0..20], "Gtk/EnableAnimations");
            w += 20;
            std.mem.writeInt(u32, b[w..][0..4], 0, o);
            w += 4;
            std.mem.writeInt(i32, b[w..][0..4], v, o);
            w += 4;
            try std.testing.expectEqual(@as(?bool, v == 0), reducedMotion(b[0..w]));
            try std.testing.expectEqual(@as(?bool, null), reducedMotion(b[0 .. w - 1]));
        }
    }
    try std.testing.expectEqual(@as(?bool, null), reducedMotion(testXsettings(&buf, .little)));
}
