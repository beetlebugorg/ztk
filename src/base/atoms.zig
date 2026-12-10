//! The atoms of `winfo atom` and `winfo atomname`. An atom is a number
//! for a name, as on an X server. The names of the predefined atoms of
//! the X11 protocol have the numbers 1 to 68 of the protocol. Each other
//! name gets the next number when a script asks for it first, and keeps
//! it while the table lives. The table owns a copy of each name.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The predefined atoms of the X11 protocol, in the order of their numbers.
pub const predefined = [_][]const u8{
    "PRIMARY",             "SECONDARY",           "ARC",              "ATOM",             "BITMAP",
    "CARDINAL",            "COLORMAP",            "CURSOR",           "CUT_BUFFER0",      "CUT_BUFFER1",
    "CUT_BUFFER2",         "CUT_BUFFER3",         "CUT_BUFFER4",      "CUT_BUFFER5",      "CUT_BUFFER6",
    "CUT_BUFFER7",         "DRAWABLE",            "FONT",             "INTEGER",          "PIXMAP",
    "POINT",               "RECTANGLE",           "RESOURCE_MANAGER", "RGB_COLOR_MAP",    "RGB_BEST_MAP",
    "RGB_BLUE_MAP",        "RGB_DEFAULT_MAP",     "RGB_GRAY_MAP",     "RGB_GREEN_MAP",    "RGB_RED_MAP",
    "STRING",              "VISUALID",            "WINDOW",           "WM_COMMAND",       "WM_HINTS",
    "WM_CLIENT_MACHINE",   "WM_ICON_NAME",        "WM_ICON_SIZE",     "WM_NAME",          "WM_NORMAL_HINTS",
    "WM_SIZE_HINTS",       "WM_ZOOM_HINTS",       "MIN_SPACE",        "NORM_SPACE",       "MAX_SPACE",
    "END_SPACE",           "SUPERSCRIPT_X",       "SUPERSCRIPT_Y",    "SUBSCRIPT_X",      "SUBSCRIPT_Y",
    "UNDERLINE_POSITION",  "UNDERLINE_THICKNESS", "STRIKEOUT_ASCENT", "STRIKEOUT_DESCENT", "ITALIC_ANGLE",
    "X_HEIGHT",            "QUAD_WIDTH",          "WEIGHT",           "POINT_SIZE",       "RESOLUTION",
    "COPYRIGHT",           "NOTICE",              "FONT_NAME",        "FAMILY_NAME",      "FULL_NAME",
    "CAP_HEIGHT",          "WM_CLASS",            "WM_TRANSIENT_FOR",
};

pub const Table = struct {
    /// The names after the predefined ones: name K has the number 69 + K.
    names: std.ArrayListUnmanaged([]u8) = .empty,

    pub fn deinit(t: *Table, gpa: std.mem.Allocator) void {
        for (t.names.items) |n| gpa.free(n);
        t.names.deinit(gpa);
    }

    /// The number of a name. A new name gets the next number.
    pub fn intern(t: *Table, gpa: std.mem.Allocator, text: []const u8) !u32 {
        for (predefined, 1..) |p, i| if (std.mem.eql(u8, p, text)) return @intCast(i);
        for (t.names.items, 0..) |n, i| if (std.mem.eql(u8, n, text)) return @intCast(predefined.len + 1 + i);
        const copy = try gpa.dupe(u8, text);
        errdefer gpa.free(copy);
        try t.names.append(gpa, copy);
        return @intCast(predefined.len + t.names.items.len);
    }

    /// The name of a number, or null when no atom has it.
    pub fn name(t: *const Table, id: i64) ?[]const u8 {
        if (id >= 1 and id <= predefined.len) return predefined[@intCast(id - 1)];
        const k = id - @as(i64, predefined.len) - 1;
        if (k < 0 or k >= t.names.items.len) return null;
        return t.names.items[@intCast(k)];
    }
};

test "atoms keep their numbers" {
    const gpa = std.testing.allocator;
    var t: Table = .{};
    defer t.deinit(gpa);
    try std.testing.expectEqual(@as(u32, 1), try t.intern(gpa, "PRIMARY"));
    try std.testing.expectEqual(@as(u32, 68), try t.intern(gpa, "WM_TRANSIENT_FOR"));
    const a = try t.intern(gpa, "foo");
    try std.testing.expectEqual(@as(u32, 69), a);
    try std.testing.expectEqual(a, try t.intern(gpa, "foo"));
    try std.testing.expectEqualStrings("foo", t.name(a).?);
    try std.testing.expectEqualStrings("SECONDARY", t.name(2).?);
    try std.testing.expect(t.name(0) == null);
    try std.testing.expect(t.name(70) == null);
}
