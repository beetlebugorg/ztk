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
//! key with the table of its record. A record lists the variants and the
//! dead keys of its small letters, and `all` adds those of the capitals.
//! `dir` is the order of the keys of a row: a right-to-left record lists
//! them from right to left.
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
    /// The letters most likely after each letter `a` to `z`, and in the
    /// last entry at the start of a word, the most likely first. The hit
    /// area of a likely key grows (`keyboard.zig`). Null: no key grows.
    pairs: ?*const [27][]const u8 = null,
    /// The keys compose: `hangul` joins the jamo of Korean into syllables
    /// (`hangul.zig`), and `pinyin` gives the Chinese characters of a
    /// reading as candidates over the keys (`pinyin.zig`), and `kana` the
    /// hiragana of romaji with its words as candidates (`kana.zig`).
    compose: Compose = .none,
};

pub const Compose = enum { none, hangul, pinyin, kana };

/// The letter pairs of English: for each letter, the letters that often
/// follow it, and the common first letters of a word. The lists are a
/// choice by hand from common English bigrams. No count of a text in
/// this repository measured them.
pub const en_pairs = [27][]const u8{
    "ntslr", "eloua", "ohetk", "eiosa", "rsndal", "oirea", "ehroa", "eaiot", "ntscol",
    "uoae",  "eins",  "eilay", "eaopi", "dgtes",  "nrufm", "reoal", "u",     "eoias",
    "tehis", "heior", "rsntl", "eia",   "ahieo",  "ptc",   "oesa",  "eaz",   "tasoiwh",
};

/// The letters likely after the text `before` in the layout `l`: the
/// entry of its last letter, else the start of a word after a space, a
/// mark, or no text. Empty for a layout with no table, or after a
/// character that is no ASCII letter.
pub fn likely(l: *const Layout, before: []const u8) []const u8 {
    const t = l.pairs orelse return "";
    if (before.len == 0) return t[26];
    const c = before[before.len - 1];
    if (std.ascii.isAlphabetic(c)) return t[std.ascii.toLower(c) - 'a'];
    if (c < 0x80 and !std.ascii.isAlphanumeric(c)) return t[26];
    return "";
}

/// The bottom row of each letters layout.
pub const bottom = "{symbols} {globe} {emoji} {space} {return}";
/// The bottom rows of the letters of a field for an email address and
/// for a URL (`ztk::keyboard field W -inputtype email|url`).
pub const bottom_email = "{symbols} @ {space} . {return}";
pub const bottom_url = "{symbols} / . .com {return}";

/// The number row on top of the letters of the tablet form, at each level.
pub const number_row = "1 2 3 4 5 6 7 8 9 0";
pub const number_row_shift = "! @ # $ % ^ & * ( )";

/// The pages `123` and `#+=`, the same for each language, and the bottom
/// row of the two. `{more}` goes to `#+=`, `{numbers}` back to `123`, and
/// `{abc}` to the letters.
pub const numbers = [_][]const u8{ "1 2 3 4 5 6 7 8 9 0", "- / : ; ( ) $ & @ \"", "{more} . , ? ! ' {backspace}" };
pub const symbols = [_][]const u8{ "[ ] { } # % ^ * + =", "_ \\ | ~ < > € £ ¥ •", "{numbers} . , ? ! ' {backspace}" };
pub const bottom_pages = "{abc} {globe} {space} {return}";

/// The page of a field for a number: digits only.
pub const digits = [_][]const u8{ "1 2 3", "4 5 6", "7 8 9", "- 0 . {backspace}" };
pub const bottom_digits = "{return}";

/// The page of a field for a position on the earth, such as
/// `38°58.3'N, 76°27.7'W`: the digits, the four directions, the marks,
/// and the space bar. Three rows, so the keys are high.
pub const position = [_][]const u8{ "1 2 3 4 5 6 7 8 9 0", "N S E W ° ' \" - {backspace}" };
pub const bottom_position = "{abc} . {space} , {return}";
/// The bottom row of the letters of that field. `{symbols}` goes back to
/// the page of the position.
pub const bottom_position_letters = "{symbols} {globe} {space} {return}";

const records = [_]Layout{
    .{
        .name = "en-US",
        .label = "EN",
        .pairs = &en_pairs,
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
        },
    },
    .{
        .name = "zh",
        .label = "中",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .compose = .pinyin,
    },
    .{
        .name = "ja",
        .label = "あ",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .compose = .kana,
    },
    .{
        .name = "ko",
        .label = "한",
        .base = &.{ "ㅂ ㅈ ㄷ ㄱ ㅅ ㅛ ㅕ ㅑ ㅐ ㅔ", "ㅁ ㄴ ㅇ ㄹ ㅎ ㅗ ㅓ ㅏ ㅣ", "{shift} ㅋ ㅌ ㅊ ㅍ ㅠ ㅜ ㅡ {backspace}" },
        .shift = &.{ "ㅃ ㅉ ㄸ ㄲ ㅆ ㅛ ㅕ ㅑ ㅒ ㅖ", "ㅁ ㄴ ㅇ ㄹ ㅎ ㅗ ㅓ ㅏ ㅣ", "{shift} ㅋ ㅌ ㅊ ㅍ ㅠ ㅜ ㅡ {backspace}" },
        .compose = .hangul,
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
    .{
        .name = "en-GB",
        .label = "EN",
        .pairs = &en_pairs,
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
        },
    },
    .{
        .name = "it",
        .label = "IT",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "è é ê" },
            .{ .key = "a", .list = "à á" },
            .{ .key = "i", .list = "ì í" },
            .{ .key = "o", .list = "ò ó" },
            .{ .key = "u", .list = "ù ú" },
        },
    },
    .{
        .name = "pt",
        .label = "PT",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á à â ã ä" },
            .{ .key = "e", .list = "é ê" },
            .{ .key = "i", .list = "í" },
            .{ .key = "o", .list = "ó ô õ" },
            .{ .key = "u", .list = "ú ü" },
            .{ .key = "c", .list = "ç" },
        },
    },
    .{
        .name = "pt-BR",
        .label = "BR",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á à â ã ä" },
            .{ .key = "e", .list = "é ê" },
            .{ .key = "i", .list = "í" },
            .{ .key = "o", .list = "ó ô õ" },
            .{ .key = "u", .list = "ú ü" },
            .{ .key = "c", .list = "ç" },
        },
    },
    .{
        .name = "nl",
        .label = "NL",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "e", .list = "é è ê ë" },
            .{ .key = "a", .list = "á à ä" },
            .{ .key = "i", .list = "ï í ĳ" },
            .{ .key = "o", .list = "ó ö" },
            .{ .key = "u", .list = "ú ü" },
            .{ .key = "c", .list = "ç" },
            .{ .key = "n", .list = "ñ" },
        },
    },
    .{
        .name = "da",
        .label = "DA",
        .base = &.{ "q w e r t y u i o p å", "a s d f g h j k l æ ø", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Å", "A S D F G H J K L Æ Ø", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "ä" },
            .{ .key = "e", .list = "é" },
            .{ .key = "o", .list = "ö" },
            .{ .key = "u", .list = "ü" },
            .{ .key = "y", .list = "ý" },
        },
    },
    .{
        .name = "nb",
        .label = "NB",
        .base = &.{ "q w e r t y u i o p å", "a s d f g h j k l ø æ", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Å", "A S D F G H J K L Ø Æ", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "ä" },
            .{ .key = "e", .list = "é è ê" },
            .{ .key = "o", .list = "ó ò ô ö" },
            .{ .key = "u", .list = "ü" },
            .{ .key = "n", .list = "ñ" },
        },
    },
    .{
        .name = "fi",
        .label = "FI",
        .base = &.{ "q w e r t y u i o p å", "a s d f g h j k l ö ä", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Å", "A S D F G H J K L Ö Ä", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "s", .list = "š" },
            .{ .key = "z", .list = "ž" },
            .{ .key = "a", .list = "æ" },
            .{ .key = "o", .list = "ø" },
            .{ .key = "e", .list = "é" },
        },
    },
    .{
        .name = "pl",
        .label = "PL",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "ą" },
            .{ .key = "c", .list = "ć" },
            .{ .key = "e", .list = "ę" },
            .{ .key = "l", .list = "ł" },
            .{ .key = "n", .list = "ń" },
            .{ .key = "o", .list = "ó" },
            .{ .key = "s", .list = "ś" },
            .{ .key = "z", .list = "ź ż" },
        },
    },
    .{
        .name = "cs",
        .label = "CS",
        .base = &.{ "q w e r t z u i o p", "a s d f g h j k l", "{shift} y x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Z U I O P", "A S D F G H J K L", "{shift} Y X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á" },
            .{ .key = "c", .list = "č" },
            .{ .key = "d", .list = "ď" },
            .{ .key = "e", .list = "é ě" },
            .{ .key = "i", .list = "í" },
            .{ .key = "n", .list = "ň" },
            .{ .key = "o", .list = "ó" },
            .{ .key = "r", .list = "ř" },
            .{ .key = "s", .list = "š" },
            .{ .key = "t", .list = "ť" },
            .{ .key = "u", .list = "ú ů" },
            .{ .key = "y", .list = "ý" },
            .{ .key = "z", .list = "ž" },
        },
    },
    .{
        .name = "sk",
        .label = "SK",
        .base = &.{ "q w e r t z u i o p", "a s d f g h j k l", "{shift} y x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Z U I O P", "A S D F G H J K L", "{shift} Y X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á ä" },
            .{ .key = "c", .list = "č" },
            .{ .key = "d", .list = "ď" },
            .{ .key = "e", .list = "é" },
            .{ .key = "i", .list = "í" },
            .{ .key = "l", .list = "ĺ ľ" },
            .{ .key = "n", .list = "ň" },
            .{ .key = "o", .list = "ó ô" },
            .{ .key = "r", .list = "ŕ" },
            .{ .key = "s", .list = "š" },
            .{ .key = "t", .list = "ť" },
            .{ .key = "u", .list = "ú" },
            .{ .key = "y", .list = "ý" },
            .{ .key = "z", .list = "ž" },
        },
    },
    .{
        .name = "hu",
        .label = "HU",
        .base = &.{ "q w e r t z u i o p", "a s d f g h j k l", "{shift} y x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Z U I O P", "A S D F G H J K L", "{shift} Y X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á" },
            .{ .key = "e", .list = "é" },
            .{ .key = "i", .list = "í" },
            .{ .key = "o", .list = "ó ö ő" },
            .{ .key = "u", .list = "ú ü ű" },
        },
    },
    .{
        .name = "ro",
        .label = "RO",
        .base = &.{ "q w e r t y u i o p", "a s d f g h j k l", "{shift} z x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P", "A S D F G H J K L", "{shift} Z X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "ă â" },
            .{ .key = "i", .list = "î" },
            .{ .key = "s", .list = "ș" },
            .{ .key = "t", .list = "ț" },
        },
    },
    .{
        .name = "tr",
        .label = "TR",
        .base = &.{ "q w e r t y u ı o p ğ ü", "a s d f g h j k l ş i", "{shift} z x c v b n m ö ç {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Ğ Ü", "A S D F G H J K L Ş İ", "{shift} Z X C V B N M Ö Ç {backspace}" },
        .variants = &.{
            .{ .key = "c", .list = "ç" },
            .{ .key = "g", .list = "ğ" },
            .{ .key = "s", .list = "ş" },
            .{ .key = "i", .list = "ı" },
            .{ .key = "o", .list = "ö" },
            .{ .key = "u", .list = "ü" },
        },
    },
    .{
        .name = "is",
        .label = "IS",
        .base = &.{ "q w e r t y u i o p ð", "a s d f g h j k l æ ö", "{shift} z x c v b n m þ {backspace}" },
        .shift = &.{ "Q W E R T Y U I O P Ð", "A S D F G H J K L Æ Ö", "{shift} Z X C V B N M Þ {backspace}" },
        .variants = &.{
            .{ .key = "a", .list = "á" },
            .{ .key = "e", .list = "é" },
            .{ .key = "i", .list = "í" },
            .{ .key = "o", .list = "ó" },
            .{ .key = "u", .list = "ú" },
            .{ .key = "y", .list = "ý" },
        },
    },
    .{
        .name = "uk",
        .label = "УК",
        .base = &.{ "й ц у к е н г ш щ з х ї", "ф і в а п р о л д ж є", "{shift} я ч с м и т ь б ю {backspace}" },
        .shift = &.{ "Й Ц У К Е Н Г Ш Щ З Х Ї", "Ф І В А П Р О Л Д Ж Є", "{shift} Я Ч С М И Т Ь Б Ю {backspace}" },
        .variants = &.{
            .{ .key = "г", .list = "ґ" },
            .{ .key = "и", .list = "ї" },
            .{ .key = "е", .list = "є" },
            .{ .key = "ь", .list = "ъ" },
        },
    },
    .{
        .name = "bg",
        .label = "БГ",
        .base = &.{ "я в е р т ъ у и о п ч", "а с д ф г х й к л ш щ", "{shift} з ь ц ж б н м ю {backspace}" },
        .shift = &.{ "Я В Е Р Т Ъ У И О П Ч", "А С Д Ф Г Х Й К Л Ш Щ", "{shift} З Ь Ц Ж Б Н М Ю {backspace}" },
        .variants = &.{
            .{ .key = "и", .list = "ѝ" },
        },
    },
    .{
        .name = "sr",
        .label = "СР",
        .base = &.{ "љ њ е р т з у и о п ш ђ", "а с д ф г х ј к л ч ћ ж", "{shift} џ ц в б н м {backspace}" },
        .shift = &.{ "Љ Њ Е Р Т З У И О П Ш Ђ", "А С Д Ф Г Х Ј К Л Ч Ћ Ж", "{shift} Џ Ц В Б Н М {backspace}" },
    },
    .{
        .name = "hr",
        .label = "HR",
        .base = &.{ "q w e r t z u i o p š đ", "a s d f g h j k l č ć ž", "{shift} y x c v b n m {backspace}" },
        .shift = &.{ "Q W E R T Z U I O P Š Đ", "A S D F G H J K L Č Ć Ž", "{shift} Y X C V B N M {backspace}" },
        .variants = &.{
            .{ .key = "c", .list = "č ć" },
            .{ .key = "s", .list = "š" },
            .{ .key = "z", .list = "ž" },
            .{ .key = "d", .list = "đ" },
        },
    },
    .{
        .name = "he",
        .label = "עב",
        .dir = .rtl,
        .base = &.{ "פ ם ן ו ט א ר ק", "ף ך ל ח י ע כ ג ד ש", "{backspace} ץ ת צ מ נ ה ב ס ז" },
        .shift = &.{ "פ ם ן ו ט א ר ק", "ף ך ל ח י ע כ ג ד ש", "{backspace} ץ ת צ מ נ ה ב ס ז" },
    },
    .{
        .name = "ar",
        .label = "ع",
        .dir = .rtl,
        .base = &.{ "ج ح خ ه ع غ ف ق ث ص ض", "ط ك م ن ت ا ل ب ي س ش", "{backspace} د ظ ز و ة ى ر ؤ ء ئ" },
        .shift = &.{ "ج ح خ ه ع غ ف ق ث ص ض", "ط ك م ن ت ا ل ب ي س ش", "{backspace} د ظ ز و ة ى ر ؤ ء ئ" },
        .variants = &.{
            .{ .key = "ا", .list = "أ إ آ" },
            .{ .key = "ي", .list = "ى ئ" },
            .{ .key = "و", .list = "ؤ" },
            .{ .key = "ه", .list = "ة" },
            .{ .key = "ل", .list = "لا" },
        },
    },
    .{
        .name = "hi",
        .label = "हि",
        .base = &.{ "ौ ै ा ी ू ब ह ग द ज ड", "ो े ् ि ु प र क त च ट", "{shift} ं म न व ल स य {backspace}" },
        .shift = &.{ "औ ऐ आ ई ऊ भ ङ घ ध झ ढ", "ओ ए अ इ उ फ ऱ ख थ छ ठ", "{shift} ँ ण ञ ऋ ळ श ष {backspace}" },
        .variants = &.{
            .{ .key = "क", .list = "क़" },
            .{ .key = "ज", .list = "ज़" },
            .{ .key = "ड", .list = "ड़" },
            .{ .key = "ढ", .list = "ढ़" },
            .{ .key = "फ", .list = "फ़" },
            .{ .key = "ख", .list = "ख़" },
            .{ .key = "ग", .list = "ग़" },
            .{ .key = "ं", .list = "ः ँ" },
            .{ .key = "र", .list = "ृ ॄ" },
        },
    },
};

/// Each record with the variants and the dead keys of its capitals.
pub const all = blk: {
    @setEvalBranchQuota(400_000);
    var out = records;
    for (&out) |*l| {
        l.variants = l.variants ++ capitalVariants(l);
        l.dead = l.dead ++ capitalDead(l);
    }
    const done = out;
    break :blk done;
};

/// The variants of the capitals, from those of the small letters: the key
/// that stands in the same place of the shift level, and the capital of
/// each variant that has one. So a record lists its small letters only,
/// and no layout can forget its capitals (ztk#2579). A script with no
/// case gets none.
fn capitalVariants(comptime l: *const Layout) []const Variant {
    var out: []const Variant = &.{};
    for (l.variants) |v| {
        const key = shiftKey(l, v.key) orelse continue;
        var list: []const u8 = "";
        var it = std.mem.tokenizeScalar(u8, v.list, ' ');
        while (it.next()) |c| {
            const big = capital(c) orelse continue;
            list = list ++ (if (list.len > 0) " " else "") ++ big;
        }
        if (list.len > 0) out = out ++ &[_]Variant{.{ .key = key, .list = list }};
    }
    return out;
}

/// The pairs of a dead key and a capital, from those of the small letters.
fn capitalDead(comptime l: *const Layout) []const Dead {
    var out: []const Dead = &.{};
    for (l.dead) |d| {
        const base = capital(d.base) orelse continue;
        const big = capital(d.out) orelse continue;
        out = out ++ &[_]Dead{.{ .dead = d.dead, .base = base, .out = big }};
    }
    return out;
}

/// The key of the shift level in the place of `key` of the base level,
/// or null when the key is the same in the two levels.
fn shiftKey(l: *const Layout, key: []const u8) ?[]const u8 {
    for (l.base, l.shift) |b, s| {
        var ib = std.mem.tokenizeScalar(u8, b, ' ');
        var is = std.mem.tokenizeScalar(u8, s, ' ');
        while (ib.next()) |kb| {
            const ks = is.next() orelse break;
            if (std.mem.eql(u8, kb, key)) return if (std.mem.eql(u8, ks, key)) null else ks;
        }
    }
    return null;
}

/// The capital of the small letter `text`, or null for a text that has no
/// capital of one character, such as `ΐ` or a letter of Hindi.
fn capital(comptime text: []const u8) ?[]const u8 {
    if (std.unicode.utf8CodepointSequenceLength(text[0]) catch unreachable != text.len) return null;
    const c = std.unicode.utf8Decode(text) catch unreachable;
    const big: u21 = switch (c) {
        'a'...'z', 0xe0...0xf6, 0xf8...0xfe => c - 32,
        // ß, ÿ, and the dotless i.
        0xdf => 0x1e9e,
        0xff => 0x178,
        0x131 => 'I',
        // Latin Extended-A and the comma letters of Romanian: a small
        // letter follows its capital.
        0x101...0x130, 0x132...0x137, 0x14a...0x177, 0x218...0x21b => if (c % 2 == 1) c - 1 else return null,
        0x139...0x148, 0x179...0x17e => if (c % 2 == 0) c - 1 else return null,
        // Greek.
        0x3ac => 0x386,
        0x3ad...0x3af => c - 37,
        0x3b1...0x3c1, 0x3c3...0x3cb => c - 32,
        0x3cc => 0x38c,
        0x3cd, 0x3ce => c - 63,
        // Cyrillic.
        0x430...0x44f => c - 32,
        0x450...0x45f => c - 80,
        0x491 => 0x490,
        else => return null,
    };
    return std.fmt.comptimePrint("{u}", .{big});
}

/// The layout of a language: an exact name, else the first record of the
/// same language (`de-AT` gives `de`, `sv_SE.UTF-8` gives `sv`), else null.
pub fn find(name: []const u8) ?*const Layout {
    const end = std.mem.indexOfAny(u8, name, ".@") orelse name.len;
    var buf: [16]u8 = undefined;
    const id = name[0..@min(end, buf.len)];
    for (id, 0..) |c, i| buf[i] = if (c == '_') '-' else c;
    for (&all) |*l| if (std.ascii.eqlIgnoreCase(l.name, buf[0..id.len])) return l;
    const lang = id[0 .. std.mem.indexOfAny(u8, id, "-_") orelse id.len];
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
    abc,
    more,
    numbers,
    dead: []const u8,
};

/// The key of one word of a row.
pub fn parse(word: []const u8) Key {
    if (word.len < 2 or word[0] != '{' or word[word.len - 1] != '}') return .{ .text = word };
    const n = word[1 .. word.len - 1];
    if (std.mem.startsWith(u8, n, "dead:")) return .{ .dead = n[5..] };
    inline for (.{ "shift", "backspace", "symbols", "globe", "emoji", "space", "return", "abc", "more", "numbers" }) |s|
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

test "the likely letters follow the last letter" {
    const en = find("en-US").?;
    try std.testing.expectEqualStrings("u", likely(en, "q"));
    try std.testing.expectEqualStrings("u", likely(en, "Q"));
    try std.testing.expectEqualStrings(en_pairs[26], likely(en, "hi "));
    try std.testing.expectEqualStrings(en_pairs[26], likely(en, ""));
    try std.testing.expectEqualStrings("", likely(find("de").?, "q"));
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
    try std.testing.expectEqualStrings("en-GB", find("en_GB").?.name);
    try std.testing.expectEqualStrings("en-US", find("en_AU").?.name);
    try std.testing.expectEqualStrings("pt-BR", find("pt_BR").?.name);
    try std.testing.expectEqualStrings("pt", find("pt_PT").?.name);
    try std.testing.expectEqualStrings("tr", find("tr").?.name);
    try std.testing.expectEqualStrings("el", find("el").?.name);
    try std.testing.expectEqualStrings("ja", find("ja_JP.UTF-8").?.name);
    try std.testing.expect(find("xx") == null);
}

test "the case of a script is in its shift level" {
    const el = find("el").?;
    try std.testing.expectEqualStrings("ς", std.mem.sliceTo(el.base[0], ' '));
    try std.testing.expectEqualStrings("Σ", std.mem.sliceTo(el.shift[0], ' '));
    try std.testing.expect(std.mem.indexOf(u8, find("de").?.shift[2], "ẞ") != null);
}

test "each added layout is found, and tr has the dotless i" {
    const names = [_][]const u8{ "en-GB", "it", "pt", "pt-BR", "nl", "da", "nb", "fi", "pl", "cs", "sk", "hu", "ro", "tr", "uk", "bg", "sr", "hr", "is" };
    for (names) |n| try std.testing.expectEqualStrings(n, find(n).?.name);
    const tr = find("tr").?;
    try std.testing.expect(std.mem.indexOf(u8, tr.base[0], "ı") != null);
    try std.testing.expect(std.mem.indexOf(u8, tr.shift[1], "İ") != null);
}

test "the pages 123 and #+= have the same keys in each row" {
    for (numbers, symbols) |a, b| {
        var ia = std.mem.tokenizeScalar(u8, a, ' ');
        var ib = std.mem.tokenizeScalar(u8, b, ' ');
        var na: usize = 0;
        var nb: usize = 0;
        while (ia.next()) |_| na += 1;
        while (ib.next()) |k| {
            nb += 1;
            try std.testing.expect(std.unicode.utf8ValidateSlice(k));
        }
        try std.testing.expectEqual(na, nb);
    }
    try std.testing.expectEqual(Key.more, parse("{more}"));
    try std.testing.expectEqualStrings("{", parse("{").text);
}

test "the layout hi has the vowel signs on its base level and the vowels on its shift level (ztk#2431)" {
    const hi = find("hi_IN.UTF-8").?;
    try std.testing.expectEqualStrings("hi", hi.name);
    // The vowel sign of i (ि) types after its consonant, and the text
    // shapes it before the consonant.
    try std.testing.expect(std.mem.indexOf(u8, hi.base[1], "ि") != null);
    try std.testing.expect(std.mem.indexOf(u8, hi.shift[1], "इ") != null);
    try std.testing.expect(std.mem.indexOf(u8, hi.base[1], "्") != null);
}

test "each capital has the variants and the dead keys of its small letter (ztk#2579)" {
    const t = std.testing;
    for ([_][3][]const u8{
        .{ "en-US", "O", "Ó Ò Ô Ö" },
        .{ "de", "E", "É È Ê" },
        .{ "de", "S", "ẞ" },
        .{ "fr", "O", "Ô Œ" },
        .{ "es", "U", "Ú Ü" },
        .{ "sv", "O", "Ø" },
        .{ "el", "Ι", "Ί Ϊ" },
        .{ "el", "Ω", "Ώ" },
        .{ "ru", "Е", "Ё" },
        .{ "uk", "Г", "Ґ" },
        .{ "bg", "И", "Ѝ" },
        .{ "sk", "L", "Ĺ Ľ" },
        .{ "hu", "O", "Ó Ö Ő" },
        .{ "ro", "S", "Ș" },
        .{ "nl", "I", "Ï Í Ĳ" },
        .{ "tr", "İ", "I" },
        .{ "hi", "ढ", "ढ़" },
        .{ "tr", "I", "" },
    }) |c| try t.expectEqualStrings(c[2], variants(find(c[0]).?, c[1]));
    for ([_][4][]const u8{
        .{ "es", "´", "E", "É" },
        .{ "es", "¨", "U", "Ü" },
        .{ "fr", "^", "A", "Â" },
        .{ "fr", "¨", "I", "Ï" },
    }) |c| try t.expectEqualStrings(c[3], compose(find(c[0]).?, c[1], c[2]).?);
    // No layout forgets one. The two levels of Hindi are no case.
    for (&all) |*l| {
        for (l.variants) |v| {
            const key = shiftKey(l, v.key) orelse continue;
            if (std.mem.eql(u8, l.name, "hi")) continue;
            try t.expect(variants(l, key).len > 0);
        }
    }
}
