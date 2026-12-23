//! The messages of the `ztk` program for a flag or a capability that it
//! does not know: the word, and the name that is nearest to it.
//!
//! The flags come from the usage text, so a new flag needs no second list.
//! The file is part of the module `ztk` and not of `main.zig`, because
//! the unit tests compile only this module.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Io = std.Io;
const Capability = ztcl.interp.Capability;

/// The words of `--allow` that ztk adds to the capabilities of ztcl.
const ztk_grants = [_][]const u8{ "hotkey", "webview", "chromium" };

/// Writes the message for `word`, a flag that is not in `usage`: the
/// word, the nearest flag, and the command that prints each flag.
pub fn unknownFlag(w: *Io.Writer, usage: []const u8, word: []const u8) Io.Writer.Error!void {
    // `--scale=2` is the flag --scale with its value.
    const eq = std.mem.indexOfScalar(u8, word, '=');
    const name = word[0 .. eq orelse word.len];
    var near: Nearest = .{ .word = name };
    var it: Flags = .{ .text = usage };
    while (it.next()) |f| near.add(f);
    try w.writeAll("ztk: unknown flag ");
    try ztcl.scriptallow.clean(w, word);
    if (near.best) |f| {
        try w.print(": did you mean {s}", .{f});
        if (eq) |i| if (takesValue(usage, f)) {
            try w.writeAll(" ");
            try ztcl.scriptallow.clean(w, word[i + 1 ..]);
        };
        try w.writeAll("?");
    }
    try w.writeAll("\nztk --help prints each flag\n");
}

/// Writes the message for `word`, a word of `--allow` that is no
/// capability: the word, the nearest name, and all names.
pub fn unknownCapability(w: *Io.Writer, word: []const u8) Io.Writer.Error!void {
    var near: Nearest = .{ .word = word };
    inline for (names) |n| near.add(n);
    try w.writeAll("ztk: unknown capability \"");
    try ztcl.scriptallow.clean(w, word);
    try w.writeAll("\"");
    if (near.best) |n| try w.print(": did you mean {s}?", .{n});
    try w.writeAll("\nThe names are:");
    var col: usize = 80;
    inline for (names) |n| {
        if (col + 1 + n.len > 76) {
            try w.writeAll("\n ");
            col = 1;
        }
        try w.print(" {s}", .{n});
        col += 1 + n.len;
    }
    try w.writeAll("\n");
}

const names = @typeInfo(Capability).@"enum".field_names ++ ztk_grants;

/// Each word of a usage text that starts with two dashes and a letter. A
/// flag can come more than one time.
const Flags = struct {
    text: []const u8,
    at: usize = 0,

    fn next(self: *Flags) ?[]const u8 {
        while (std.mem.indexOfPos(u8, self.text, self.at, "--")) |i| {
            var end = i + 2;
            while (end < self.text.len and (std.ascii.isAlphanumeric(self.text[end]) or self.text[end] == '-')) end += 1;
            self.at = end;
            if (end > i + 2) return self.text[i..end];
        }
        return null;
    }
};

/// True when the line of `flag` in `usage` has a value after one space,
/// such as `  --scale N`. Two spaces start the description.
fn takesValue(usage: []const u8, flag: []const u8) bool {
    var it = std.mem.splitScalar(u8, usage, '\n');
    while (it.next()) |line| {
        if (!std.mem.startsWith(u8, line, "  ")) continue;
        if (!std.mem.startsWith(u8, line[2..], flag)) continue;
        const rest = line[2 + flag.len ..];
        if (rest.len >= 2 and rest[0] == ' ') return rest[1] != ' ';
    }
    return false;
}

/// Keeps the name with the least distance to `word`. A name counts with
/// one mistake, or with two when it has 6 letters or more. The dashes at
/// the start of a flag are the same in each one, so they do not count.
const Nearest = struct {
    word: []const u8,
    best: ?[]const u8 = null,
    least: usize = 3,

    fn add(self: *Nearest, name: []const u8) void {
        const letters = std.mem.trimStart(u8, name, "-").len;
        const d = distance(self.word, name);
        if (d < self.least and d <= @as(usize, if (letters >= 6) 2 else 1)) {
            self.least = d;
            self.best = name;
        }
    }
};

const max_word = 40;

/// The count of mistakes between two words. A letter more, a letter less,
/// another letter, and two letters in the wrong order are one mistake
/// each. A word of more than `max_word` bytes is far from each name.
fn distance(a: []const u8, b: []const u8) usize {
    if (a.len > max_word or b.len > max_word) return 99;
    var rows: [3][max_word + 1]usize = undefined;
    for (&rows[0], 0..) |*r, j| r.* = j;
    for (a, 1..) |x, i| {
        const row = &rows[i % 3];
        const up = &rows[(i - 1) % 3];
        row[0] = i;
        for (b, 1..) |y, j| {
            const same = std.ascii.toLower(x) == std.ascii.toLower(y);
            row[j] = @min(@min(up[j], row[j - 1]) + 1, up[j - 1] + @intFromBool(!same));
            if (i > 1 and j > 1 and a[i - 2] == y and x == b[j - 2])
                row[j] = @min(row[j], rows[(i - 2) % 3][j - 2] + 1);
        }
    }
    return rows[a.len % 3][b.len];
}

const test_usage =
    \\usage: ztk [flags] script.tcl
    \\       ztk --android [--device SERIAL] main.tcl
    \\  --headless               no window
    \\  --observe[=ADDRESS]      a socket
    \\  --scale N                the scale
    \\  --cpu                    the CPU renderer
    \\  --help, -h               print this text
    \\
;

test "clihint: an unknown flag names the nearest flag, and no usage" {
    const cases = [_][2][]const u8{
        .{ "--headles", "ztk: unknown flag --headles: did you mean --headless?\n" },
        .{ "--haedless", "ztk: unknown flag --haedless: did you mean --headless?\n" },
        .{ "--Scale", "ztk: unknown flag --Scale: did you mean --scale?\n" },
        .{ "--androd", "ztk: unknown flag --androd: did you mean --android?\n" },
        .{ "--observ", "ztk: unknown flag --observ: did you mean --observe?\n" },
        .{ "--hlep", "ztk: unknown flag --hlep: did you mean --help?\n" },
        .{ "--scale=2", "ztk: unknown flag --scale=2: did you mean --scale 2?\n" },
        .{ "--headless=1", "ztk: unknown flag --headless=1: did you mean --headless?\n" },
        .{ "--nosuchflag", "ztk: unknown flag --nosuchflag\n" },
        .{ "--a", "ztk: unknown flag --a\n" },
        .{ "--\x1b[31m", "ztk: unknown flag --[31m\n" },
        .{ "--a-flag-that-is-longer-than-each-flag-of-ztk", "ztk: unknown flag --a-flag-that-is-longer-than-each-flag-of-ztk\n" },
    };
    for (cases) |c| {
        var buf: [256]u8 = undefined;
        var w: Io.Writer = .fixed(&buf);
        try unknownFlag(&w, test_usage, c[0]);
        const got = w.buffered();
        try std.testing.expectEqualStrings(c[1], got[0..@min(c[1].len, got.len)]);
        try std.testing.expectEqualStrings("ztk --help prints each flag\n", got[c[1].len..]);
    }
}

test "clihint: an unknown capability names the word, the nearest name, and all names" {
    const cases = [_][2][]const u8{
        .{ "files", "ztk: unknown capability \"files\": did you mean file?\n" },
        .{ "Channel", "ztk: unknown capability \"Channel\": did you mean channels?\n" },
        .{ "webveiw", "ztk: unknown capability \"webveiw\": did you mean webview?\n" },
        .{ "nonsense", "ztk: unknown capability \"nonsense\"\n" },
    };
    for (cases) |c| {
        var buf: [2048]u8 = undefined;
        var w: Io.Writer = .fixed(&buf);
        try unknownCapability(&w, c[0]);
        const got = w.buffered();
        try std.testing.expectEqualStrings(c[1], got[0..@min(c[1].len, got.len)]);
        inline for (names) |n| try std.testing.expect(std.mem.indexOf(u8, got[c[1].len..], " " ++ n) != null);
    }
}
