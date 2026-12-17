//! The themes of ztk that draw over the modern sheet. Each one is a
//! sheet of CSS in this folder that replaces the sheet of the platform:
//! Ember (the default) and the showcase themes. `modern` and `classic`
//! are the other two themes, outside this list. A theme can name the
//! font files of this list in its `@font-face` rules with a url
//! `ztk:NAME`, and a sheet of an app can name them in the same way.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// A theme over the modern sheet: its name for `ztk::style theme` and
/// `ttk::style theme use`, its label for a menu, and its sheet.
pub const Theme = struct {
    name: []const u8,
    label: []const u8,
    css: []const u8,
};

/// The themes, in the order of `ztk::style themes` after `ember`,
/// `modern`, and `classic`. The first one is Ember.
pub const list = [_]Theme{
    .{ .name = "ember", .label = "Ember", .css = @embedFile("ember.css") },
    .{ .name = "pixel", .label = "Pixel", .css = @embedFile("pixel.css") },
    .{ .name = "mono", .label = "Mono", .css = @embedFile("mono.css") },
    .{ .name = "phosphor", .label = "Phosphor", .css = @embedFile("phosphor.css") },
    .{ .name = "blueprint", .label = "Blueprint", .css = @embedFile("blueprint.css") },
    .{ .name = "deck", .label = "Deck", .css = @embedFile("deck.css") },
};

/// The name of each theme for `ztk::style themes`: Ember, modern,
/// classic, and then the others of `list`.
pub const names: []const u8 = blk: {
    var text: []const u8 = list[0].name ++ " modern classic";
    for (list[1..]) |th| text = text ++ " " ++ th.name;
    break :blk text;
};

/// The names for the message of a bad theme: "ember, modern, classic,
/// or pixel".
pub const choices: []const u8 = blk: {
    var text: []const u8 = "";
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, names, ' ');
    while (it.next()) |_| count += 1;
    it = std.mem.splitScalar(u8, names, ' ');
    var k: usize = 0;
    while (it.next()) |w| : (k += 1) {
        if (k > 0) text = text ++ (if (k == count - 1) (if (count > 2) ", or " else " or ") else ", ");
        text = text ++ w;
    }
    break :blk text;
};

/// The index of Ember in `list`.
pub const ember: u8 = 0;

/// The index of the theme `name` in `list`, or null.
pub fn find(name: []const u8) ?u8 {
    for (list, 0..) |th, i| if (std.mem.eql(u8, th.name, name)) return @intCast(i);
    return null;
}

/// True for each name that `ztk::style theme` takes.
pub fn valid(name: []const u8) bool {
    return std.mem.eql(u8, name, "modern") or std.mem.eql(u8, name, "classic") or find(name) != null;
}

/// A font file that ships with ztk for the themes: the NAME of a url
/// `ztk:NAME`, and its bytes.
pub const Font = struct { name: []const u8, data: []const u8 };

/// The font files of the themes.
pub const fonts = [_]Font{
    // Press Start 2P, a pixel font on a grid of 8 (assets/fonts/,
    // SIL Open Font License 1.1), for the theme Pixel.
    .{ .name = "PressStart2P-Regular.ttf", .data = @embedFile("pixel_font") },
};

/// The bytes of the font file of a url `ztk:NAME`, or null.
pub fn font(url: []const u8) ?[]const u8 {
    const prefix = "ztk:";
    if (!std.mem.startsWith(u8, url, prefix)) return null;
    for (fonts) |f| if (std.mem.eql(u8, f.name, url[prefix.len..])) return f.data;
    return null;
}
