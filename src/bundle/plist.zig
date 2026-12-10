//! Property lists in XML for the apps of `ztk bundle`: the escape of a
//! text, a key with a string, and the parts of a plist of another tool or
//! of the user.
//!
//! `keys` gives the inside of the top dictionary of a plist, to put into
//! the `Info.plist` of an app. `topKeys` lists the names of the keys of
//! that inside, at the top level only: a scan counts the depth of the
//! `<dict>` and `<array>` elements, so a key of a nested dictionary does
//! not count.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;

/// Writes `s` with `<`, `>`, and `&` escaped.
pub fn xmlText(w: *Io.Writer, s: []const u8) !void {
    for (s) |c| switch (c) {
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '&' => try w.writeAll("&amp;"),
        else => try w.writeByte(c),
    };
}

/// Writes a key with a string value.
pub fn key(w: *Io.Writer, k: []const u8, v: []const u8) !void {
    try w.print("\t<key>{s}</key>\n\t<string>", .{k});
    try xmlText(w, v);
    try w.writeAll("</string>\n");
}

/// The inside of the top dictionary of a plist in XML: the text between
/// its first `<dict>` and its last `</dict>`.
pub fn keys(text: []const u8) ?[]const u8 {
    const start = std.mem.indexOf(u8, text, "<dict>") orelse return null;
    const end = std.mem.lastIndexOf(u8, text, "</dict>") orelse return null;
    if (end < start + 6) return null;
    return text[start + 6 .. end];
}

/// Calls `f(ctx, name)` for each key at the top level of the inside of a
/// dictionary, as `keys` gives it.
pub fn topKeys(inside: []const u8, ctx: anytype, comptime f: fn (@TypeOf(ctx), []const u8) bool) bool {
    var depth: usize = 0;
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, inside, i, '<')) |lt| {
        const gt = std.mem.indexOfScalarPos(u8, inside, lt, '>') orelse return true;
        const tag = inside[lt + 1 .. gt];
        i = gt + 1;
        if (std.mem.eql(u8, tag, "dict") or std.mem.eql(u8, tag, "array")) {
            depth += 1;
        } else if (std.mem.eql(u8, tag, "/dict") or std.mem.eql(u8, tag, "/array")) {
            depth -|= 1;
        } else if (std.mem.eql(u8, tag, "key") and depth == 0) {
            const close = std.mem.indexOfPos(u8, inside, i, "</key>") orelse return true;
            if (!f(ctx, inside[i..close])) return false;
            i = close + 6;
        }
    }
    return true;
}

test "plist: keys gives the inside of the top dictionary" {
    const text = "<?xml?>\n<plist>\n<dict>\n\t<key>CFBundleIcons</key>\n\t<dict><key>A</key></dict>\n</dict>\n</plist>\n";
    try std.testing.expectEqualStrings("\n\t<key>CFBundleIcons</key>\n\t<dict><key>A</key></dict>\n", keys(text).?);
}

test "plist: topKeys skips the keys of a nested dictionary" {
    const inside = "<key>A</key><dict><key>B</key><array><dict><key>C</key></dict></array></dict><key>D</key><string>x</string>";
    var seen: std.ArrayList(u8) = .empty;
    defer seen.deinit(std.testing.allocator);
    const Ctx = *std.ArrayList(u8);
    _ = topKeys(inside, @as(Ctx, &seen), struct {
        fn f(s: Ctx, name: []const u8) bool {
            s.appendSlice(std.testing.allocator, name) catch return false;
            return true;
        }
    }.f);
    try std.testing.expectEqualStrings("AD", seen.items);
}
