//! The layouts of the on-screen keyboard (docs/dev/onscreen-keyboard.md,
//! ztk#717): one record for each language, all in one format, with no
//! special case for a language in the code.
//!
//! A record has the rows of each level (base and shift) as text: keys
//! are split by spaces, and a key is a character or the name of a special
//! key in braces, such as `{shift}`. The shift level of a record gives
//! the case of its script, so the case rules of each script are data:
//! `ß` and the final sigma `ς` of Greek have their own shift keys.
//! A long press gives the variants of a key; a dead key changes the next
//! key with the table of its record. `dir` is the order of the keys of a
//! row: a right-to-left record lists them from right to left.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Dir = enum { ltr, rtl };

pub const Variant = struct { key: []const u8, list: []const u8 };

pub const Dead = struct { dead: []const u8, base: []const u8, out: []const u8 };

pub const Layout = struct {
    name: []const u8,
    /// The text of the globe key.
    label: []const u8,
    dir: Dir = .ltr,
    base: []const []const u8,
    shift: []const []const u8,
    variants: []const Variant = &.{},
    dead: []const Dead = &.{},
};

/// The bottom row of each letters layout.
pub const bottom = "{symbols} {globe} {emoji} {space} {return}";

pub const all = [_]Layout{
    .{
        .name = "en-US",
        .label = "EN",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "é è ê ë" },
            .{ .key = "a", .list = "á à â ä" },
            .{ .key = "o", .list = "ó ò ô ö" },
            .{ .key = "u", .list = "ú ù û ü" },
            .{ .key = "i", .list = "í ì î ï" },
            .{ .key = "c", .list = "ç" },
            .{ .key = "n", .list = "ñ" },
            .{ .key = "E", .list = "É È Ê Ë" },
            .{ .key = "A", .list = "Á À Â Ä" },
        },
    },
    .{
        .name = "de",
        .label = "DE",
        .base = &.{ "q w e r t z u i o p ü", "a s d f g h j k l ö ä", "{shift} y x c v b n m ß {backspace}" },
        .shift = &.{ "Q W E R T Z U I O P Ü", "A S D F G H J K L Ö Ä", "{shift} Y X C V B N M ẞ {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "é è ê" },
            .{ .key = "a", .list = "à á â" },
            .{ .key = "s", .list = "ß" },
        },
    },
    .{
        .name = "fr",
        .label = "FR",
        .base = &.{ "a z e r t y u i o p {dead:^}", "q s d f g h j k l m ù", "{shift} w x c v b n é è ç {backspace}" },
        .shift = &.{ "A Z E R T Y U I O P {dead:¨}", "Q S D F G H J K L M Ù", "{shift} W X C V B N É È Ç {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "é è ê ë" },
            .{ .key = "a", .list = "à â æ" },
            .{ .key = "o", .list = "ô œ" },
            .{ .key = "u", .list = "ù û ü" },
            .{ .key = "i", .list = "î ï" },
            .{ .key = "c", .list = "ç" },
        },
        .dead = &.{
            .{ .dead = "^", .base = "a", .out = "â" },
            .{ .dead = "^", .base = "e", .out = "ê" },
            .{ .dead = "^", .base = "i", .out = "î" },
            .{ .dead = "^", .base = "o", .out = "ô" },
            .{ .dead = "^", .base = "u", .out = "û" },
            .{ .dead = "¨", .base = "e", .out = "ë" },
            .{ .dead = "¨", .base = "i", .out = "ï" },
            .{ .dead = "¨", .base = "u", .out = "ü" },
        },
    },
    .{
        .name = "es",
        .label = "ES",
        .base = &.{ "q w e r t y u i o p {dead:´}", "a s d f g h j k l ñ", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P {dead:¨}", "A S D F G H J K L Ñ", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "é" },
            .{ .key = "a", .list = "á" },
            .{ .key = "o", .list = "ó" },
            .{ .key = "u", .list = "ú ü" },
            .{ .key = "i", .list = "í" },
            .{ .key = "n", .list = "ñ" },
        },
        .dead = &.{
            .{ .dead = "´", .base = "a", .out = "á" },
            .{ .dead = "´", .base = "e", .out = "é" },
            .{ .dead = "´", .base = "i", .out = "í" },
            .{ .dead = "´", .base = "o", .out = "ó" },
            .{ .dead = "´", .base = "u", .out = "ú" },
            .{ .dead = "¨", .base = "u", .out = "ü" },
        },
    },
    .{
        .name = "sv",
        .label = "SV",
        .base = &.{ "q w e r t y u i o p å", "a s d f g h j k l ö ä", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Å", "A S D F G H J K L Ö Ä", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "æ" },
            .{ .key = "o", .list = "ø" },
            .{ .key = "e", .list = "é" },
        },
    },
    .{
        .name = "ru",
        .label = "RU",
        .base = &.{ "й ц у к е н г ш щ з х", "ф ы в а п р о л д ж э", "{shift} я ч с м и т ь б ю {backspace}" },
        .shift = &.{ "Й Ц У К Е Н Г Ш Щ З Х", "Ф Ы В А П Р О Л Д Ж Э", "{shift} Я Ч С М И Т Ь Б Ю {backspace}" },
        .variants = &.{
            .{ .key = "е", .list = "ё" },
            .{ .key = "ь", .list = "ъ" },
            .{ .key = "Е", .list = "Ё" },
            .{ .key = "Ь", .list = "Ъ" },
        },
    },
    .{
        .name = "el",
        .label = "ΕΛ",
        .base = &.{ "ς ε ρ τ υ θ ι ο π", "α σ δ φ γ η ξ κ λ", "{shift} ζ χ ψ ω β ν μ {backspace}" },
        .shift = &.{ "Σ Ε Ρ Τ Υ Θ Ι Ο Π", "Α Σ Δ Φ Γ Η Ξ Κ Λ", "{shift} Ζ Χ Ψ Ω Β Ν Μ {backspace}" },
        .variants = &.{
            .{ .key = "α", .list = "ά" },
            .{ .key = "ε", .list = "έ" },
            .{ .key = "η", .list = "ή" },
            .{ .key = "ι", .list = "ί ϊ ΐ" },
            .{ .key = "ο", .list = "ό" },
            .{ .key = "υ", .list = "ύ ϋ ΰ" },
            .{ .key = "ω", .list = "ώ" },
        },
    },
};

/// The layout of a language: an exact name, else the first record of the
/// same language (`de-AT` gives `de`, `sv_SE.UTF-8` gives `sv`), else null.
pub fn find(name: []const u8) ?*const Layout {
    for (&all) |*l| if (std.mem.eql(u8, l.name, name)) return l;
    const lang = name[0 .. std.mem.indexOfAny(u8, name, "-_.@") orelse name.len];
    for (&all) |*l| {
        const ll = l.name[0 .. std.mem.indexOfScalar(u8, l.name, '-') orelse l.name.len];
        if (std.ascii.eqlIgnoreCase(ll, lang)) return l;
    }
    return null;
}

pub const Key = union(enum) {
    text: []const u8,
    shift,
    backspace,
    symbols,
    globe,
    /// Opens the emoji picker (emoji.zig).
    emoji,
    space,
    @"return",
    dead: []const u8,
};

/// The key of one word of a row.
pub fn parse(word: []const u8) Key {
    if (word.len < 2 or word[0] != '{' or word[word.len - 1] != '}') return .{ .text = word };
    const n = word[1 .. word.len - 1];
    if (std.mem.startsWith(u8, n, "dead:")) return .{ .dead = n[5..] };
    inline for (.{ "shift", "backspace", "symbols", "globe", "emoji", "space", "return" }) |s|
        if (std.mem.eql(u8, n, s)) return @field(Key, s);
    return .{ .text = word };
}

/// The variants of a long press on `key`, or an empty text.
pub fn variants(l: *const Layout, key: []const u8) []const u8 {
    for (l.variants) |v| if (std.mem.eql(u8, v.key, key)) return v.list;
    return "";
}

/// The text of a dead key and the next key: the joined character, else
/// null, and the caller types the two.
pub fn compose(l: *const Layout, dead: []const u8, base: []const u8) ?[]const u8 {
    for (l.dead) |d| if (std.mem.eql(u8, d.dead, dead) and std.mem.eql(u8, d.base, base)) return d.out;
    return null;
}

test "each record has the same rows in its two levels" {
    for (all) |l| {
        try std.testing.expectEqual(l.base.len, l.shift.len);
        for (l.base, l.shift) |b, s| {
            var ib = std.mem.tokenizeScalar(u8, b, ' ');
            var is = std.mem.tokenizeScalar(u8, s, ' ');
            while (ib.next()) |kb| {
                const ks = is.next() orelse return error.ShortRow;
                try std.testing.expectEqual(std.meta.activeTag(parse(kb)), std.meta.activeTag(parse(ks)));
                try std.testing.expect(std.unicode.utf8ValidateSlice(kb));
            }
            try std.testing.expect(is.next() == null);
        }
    }
}

test "each variant and dead key is on its layout" {
    for (&all) |*l| {
        for (l.variants) |v| try std.testing.expect(std.mem.indexOf(u8, l.base[0], v.key) != null or
            std.mem.indexOf(u8, l.base[1], v.key) != null or std.mem.indexOf(u8, l.base[2], v.key) != null or
            std.mem.indexOf(u8, l.shift[0], v.key) != null or std.mem.indexOf(u8, l.shift[1], v.key) != null or
            std.mem.indexOf(u8, l.shift[2], v.key) != null);
    }
    const fr = find("fr").?;
    try std.testing.expectEqualStrings("ê", compose(fr, "^", "e").?);
    try std.testing.expect(compose(fr, "^", "z") == null);
}

test "a locale finds its layout" {
    try std.testing.expectEqualStrings("de", find("de_AT.UTF-8").?.name);
    try std.testing.expectEqualStrings("en-US", find("en_GB").?.name);
    try std.testing.expectEqualStrings("el", find("el").?.name);
    try std.testing.expect(find("ja") == null);
}

test "the case of a script is in its shift level" {
    const el = find("el").?;
    try std.testing.expectEqualStrings("ς", std.mem.sliceTo(el.base[0], ' '));
    try std.testing.expectEqualStrings("Σ", std.mem.sliceTo(el.shift[0], ' '));
    try std.testing.expect(std.mem.indexOf(u8, find("de").?.shift[2], "ẞ") != null);
}
