//! The names and numbers of key symbols. The numbers are the X11 key
//! symbol values. The table has printable ASCII, the editing and
//! navigation keys, the modifiers, F1 to F35, the keypad, and Latin-1. A Latin-1
//! character has its code point as the number. The table was made from
//! the output of `event generate -keysym` and `%N` in wish 8.6.16.
//! A name past the table comes from the full X11 table of `x11keysyms.zig`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const x11 = @import("x11keysyms.zig");

const Entry = struct { []const u8, u32 };

const table = [_]Entry{
    .{ "space", 0x20 },
    .{ "exclam", 0x21 },
    .{ "quotedbl", 0x22 },
    .{ "numbersign", 0x23 },
    .{ "dollar", 0x24 },
    .{ "percent", 0x25 },
    .{ "ampersand", 0x26 },
    .{ "apostrophe", 0x27 },
    .{ "parenleft", 0x28 },
    .{ "parenright", 0x29 },
    .{ "asterisk", 0x2a },
    .{ "plus", 0x2b },
    .{ "comma", 0x2c },
    .{ "minus", 0x2d },
    .{ "period", 0x2e },
    .{ "slash", 0x2f },
    .{ "0", 0x30 },
    .{ "1", 0x31 },
    .{ "2", 0x32 },
    .{ "3", 0x33 },
    .{ "4", 0x34 },
    .{ "5", 0x35 },
    .{ "6", 0x36 },
    .{ "7", 0x37 },
    .{ "8", 0x38 },
    .{ "9", 0x39 },
    .{ "colon", 0x3a },
    .{ "semicolon", 0x3b },
    .{ "less", 0x3c },
    .{ "equal", 0x3d },
    .{ "greater", 0x3e },
    .{ "question", 0x3f },
    .{ "at", 0x40 },
    .{ "A", 0x41 },
    .{ "B", 0x42 },
    .{ "C", 0x43 },
    .{ "D", 0x44 },
    .{ "E", 0x45 },
    .{ "F", 0x46 },
    .{ "G", 0x47 },
    .{ "H", 0x48 },
    .{ "I", 0x49 },
    .{ "J", 0x4a },
    .{ "K", 0x4b },
    .{ "L", 0x4c },
    .{ "M", 0x4d },
    .{ "N", 0x4e },
    .{ "O", 0x4f },
    .{ "P", 0x50 },
    .{ "Q", 0x51 },
    .{ "R", 0x52 },
    .{ "S", 0x53 },
    .{ "T", 0x54 },
    .{ "U", 0x55 },
    .{ "V", 0x56 },
    .{ "W", 0x57 },
    .{ "X", 0x58 },
    .{ "Y", 0x59 },
    .{ "Z", 0x5a },
    .{ "bracketleft", 0x5b },
    .{ "backslash", 0x5c },
    .{ "bracketright", 0x5d },
    .{ "asciicircum", 0x5e },
    .{ "underscore", 0x5f },
    .{ "grave", 0x60 },
    .{ "a", 0x61 },
    .{ "b", 0x62 },
    .{ "c", 0x63 },
    .{ "d", 0x64 },
    .{ "e", 0x65 },
    .{ "f", 0x66 },
    .{ "g", 0x67 },
    .{ "h", 0x68 },
    .{ "i", 0x69 },
    .{ "j", 0x6a },
    .{ "k", 0x6b },
    .{ "l", 0x6c },
    .{ "m", 0x6d },
    .{ "n", 0x6e },
    .{ "o", 0x6f },
    .{ "p", 0x70 },
    .{ "q", 0x71 },
    .{ "r", 0x72 },
    .{ "s", 0x73 },
    .{ "t", 0x74 },
    .{ "u", 0x75 },
    .{ "v", 0x76 },
    .{ "w", 0x77 },
    .{ "x", 0x78 },
    .{ "y", 0x79 },
    .{ "z", 0x7a },
    .{ "braceleft", 0x7b },
    .{ "bar", 0x7c },
    .{ "braceright", 0x7d },
    .{ "asciitilde", 0x7e },
    .{ "Return", 0xff0d },
    .{ "Tab", 0xff09 },
    .{ "ISO_Left_Tab", 0xfe20 },
    .{ "Escape", 0xff1b },
    .{ "BackSpace", 0xff08 },
    .{ "Delete", 0xffff },
    .{ "Left", 0xff51 },
    .{ "Right", 0xff53 },
    .{ "Up", 0xff52 },
    .{ "Down", 0xff54 },
    .{ "Home", 0xff50 },
    .{ "End", 0xff57 },
    .{ "Prior", 0xff55 },
    .{ "Next", 0xff56 },
    .{ "Select", 0xff60 },
    .{ "Shift_L", 0xffe1 },
    .{ "Shift_R", 0xffe2 },
    .{ "Control_L", 0xffe3 },
    .{ "Control_R", 0xffe4 },
    .{ "Alt_L", 0xffe9 },
    .{ "Alt_R", 0xffea },
    .{ "Super_L", 0xffeb },
    .{ "F1", 0xffbe },
    .{ "F2", 0xffbf },
    .{ "F3", 0xffc0 },
    .{ "F4", 0xffc1 },
    .{ "F5", 0xffc2 },
    .{ "F6", 0xffc3 },
    .{ "F7", 0xffc4 },
    .{ "F8", 0xffc5 },
    .{ "F9", 0xffc6 },
    .{ "F10", 0xffc7 },
    .{ "F11", 0xffc8 },
    .{ "F12", 0xffc9 },
    // The other keys of the X11 Miscellany and Latin-1 groups, from the
    // output of %K and %N in wish 8.6.16 for each name of keysymdef.h.
    .{ "Linefeed", 0xff0a },
    .{ "Clear", 0xff0b },
    .{ "Pause", 0xff13 },
    .{ "Scroll_Lock", 0xff14 },
    .{ "Print", 0xff61 },
    .{ "Multi_key", 0xff20 },
    .{ "Codeinput", 0xff37 },
    .{ "SingleCandidate", 0xff3c },
    .{ "MultipleCandidate", 0xff3d },
    .{ "PreviousCandidate", 0xff3e },
    .{ "Kanji", 0xff21 },
    .{ "Muhenkan", 0xff22 },
    .{ "Henkan_Mode", 0xff23 },
    .{ "Romaji", 0xff24 },
    .{ "Hiragana", 0xff25 },
    .{ "Katakana", 0xff26 },
    .{ "Hiragana_Katakana", 0xff27 },
    .{ "Zenkaku", 0xff28 },
    .{ "Hankaku", 0xff29 },
    .{ "Zenkaku_Hankaku", 0xff2a },
    .{ "Touroku", 0xff2b },
    .{ "Massyo", 0xff2c },
    .{ "Kana_Lock", 0xff2d },
    .{ "Kana_Shift", 0xff2e },
    .{ "Eisu_Shift", 0xff2f },
    .{ "Eisu_toggle", 0xff30 },
    .{ "Begin", 0xff58 },
    .{ "Execute", 0xff62 },
    .{ "Insert", 0xff63 },
    .{ "Undo", 0xff65 },
    .{ "Redo", 0xff66 },
    .{ "Menu", 0xff67 },
    .{ "Find", 0xff68 },
    .{ "Cancel", 0xff69 },
    .{ "Help", 0xff6a },
    .{ "ISO_Group_Shift", 0xff7e },
    .{ "Num_Lock", 0xff7f },
    .{ "KP_Space", 0xff80 },
    .{ "KP_Tab", 0xff89 },
    .{ "KP_Enter", 0xff8d },
    .{ "KP_F1", 0xff91 },
    .{ "KP_F2", 0xff92 },
    .{ "KP_F3", 0xff93 },
    .{ "KP_F4", 0xff94 },
    .{ "KP_Home", 0xff95 },
    .{ "KP_Left", 0xff96 },
    .{ "KP_Up", 0xff97 },
    .{ "KP_Right", 0xff98 },
    .{ "KP_Down", 0xff99 },
    .{ "KP_Prior", 0xff9a },
    .{ "KP_Next", 0xff9b },
    .{ "KP_End", 0xff9c },
    .{ "KP_Begin", 0xff9d },
    .{ "KP_Insert", 0xff9e },
    .{ "KP_Delete", 0xff9f },
    .{ "KP_Equal", 0xffbd },
    .{ "KP_Multiply", 0xffaa },
    .{ "KP_Add", 0xffab },
    .{ "KP_Separator", 0xffac },
    .{ "KP_Subtract", 0xffad },
    .{ "KP_Decimal", 0xffae },
    .{ "KP_Divide", 0xffaf },
    .{ "F13", 0xffca },
    .{ "F14", 0xffcb },
    .{ "F15", 0xffcc },
    .{ "F16", 0xffcd },
    .{ "F17", 0xffce },
    .{ "F18", 0xffcf },
    .{ "F19", 0xffd0 },
    .{ "F20", 0xffd1 },
    .{ "F21", 0xffd2 },
    .{ "F22", 0xffd3 },
    .{ "F23", 0xffd4 },
    .{ "F24", 0xffd5 },
    .{ "F25", 0xffd6 },
    .{ "F26", 0xffd7 },
    .{ "F27", 0xffd8 },
    .{ "F28", 0xffd9 },
    .{ "F29", 0xffda },
    .{ "F30", 0xffdb },
    .{ "F31", 0xffdc },
    .{ "F32", 0xffdd },
    .{ "F33", 0xffde },
    .{ "F34", 0xffdf },
    .{ "F35", 0xffe0 },
    .{ "Caps_Lock", 0xffe5 },
    .{ "Shift_Lock", 0xffe6 },
    .{ "Meta_L", 0xffe7 },
    .{ "Meta_R", 0xffe8 },
    .{ "Super_R", 0xffec },
    .{ "Hyper_L", 0xffed },
    .{ "Hyper_R", 0xffee },
    .{ "nobreakspace", 0xa0 },
    .{ "exclamdown", 0xa1 },
    .{ "cent", 0xa2 },
    .{ "sterling", 0xa3 },
    .{ "currency", 0xa4 },
    .{ "yen", 0xa5 },
    .{ "section", 0xa7 },
    .{ "diaeresis", 0xa8 },
    .{ "copyright", 0xa9 },
    .{ "ordfeminine", 0xaa },
    .{ "guillemotleft", 0xab },
    .{ "notsign", 0xac },
    .{ "hyphen", 0xad },
    .{ "registered", 0xae },
    .{ "macron", 0xaf },
    .{ "degree", 0xb0 },
    .{ "plusminus", 0xb1 },
    .{ "twosuperior", 0xb2 },
    .{ "threesuperior", 0xb3 },
    .{ "acute", 0xb4 },
    .{ "mu", 0xb5 },
    .{ "paragraph", 0xb6 },
    .{ "periodcentered", 0xb7 },
    .{ "cedilla", 0xb8 },
    .{ "onesuperior", 0xb9 },
    .{ "masculine", 0xba },
    .{ "guillemotright", 0xbb },
    .{ "onequarter", 0xbc },
    .{ "onehalf", 0xbd },
    .{ "threequarters", 0xbe },
    .{ "questiondown", 0xbf },
    .{ "Agrave", 0xc0 },
    .{ "Aacute", 0xc1 },
    .{ "Acircumflex", 0xc2 },
    .{ "Atilde", 0xc3 },
    .{ "Adiaeresis", 0xc4 },
    .{ "Aring", 0xc5 },
    .{ "AE", 0xc6 },
    .{ "Ccedilla", 0xc7 },
    .{ "Egrave", 0xc8 },
    .{ "Eacute", 0xc9 },
    .{ "Ecircumflex", 0xca },
    .{ "Ediaeresis", 0xcb },
    .{ "Igrave", 0xcc },
    .{ "Iacute", 0xcd },
    .{ "Icircumflex", 0xce },
    .{ "Idiaeresis", 0xcf },
    .{ "ETH", 0xd0 },
    .{ "Ntilde", 0xd1 },
    .{ "Ograve", 0xd2 },
    .{ "Oacute", 0xd3 },
    .{ "Ocircumflex", 0xd4 },
    .{ "Otilde", 0xd5 },
    .{ "Odiaeresis", 0xd6 },
    .{ "multiply", 0xd7 },
    .{ "Oslash", 0xd8 },
    .{ "Ugrave", 0xd9 },
    .{ "Uacute", 0xda },
    .{ "Ucircumflex", 0xdb },
    .{ "Udiaeresis", 0xdc },
    .{ "Yacute", 0xdd },
    .{ "THORN", 0xde },
    .{ "ssharp", 0xdf },
    .{ "agrave", 0xe0 },
    .{ "aacute", 0xe1 },
    .{ "acircumflex", 0xe2 },
    .{ "atilde", 0xe3 },
    .{ "adiaeresis", 0xe4 },
    .{ "aring", 0xe5 },
    .{ "ae", 0xe6 },
    .{ "ccedilla", 0xe7 },
    .{ "egrave", 0xe8 },
    .{ "eacute", 0xe9 },
    .{ "ecircumflex", 0xea },
    .{ "ediaeresis", 0xeb },
    .{ "igrave", 0xec },
    .{ "iacute", 0xed },
    .{ "icircumflex", 0xee },
    .{ "idiaeresis", 0xef },
    .{ "eth", 0xf0 },
    .{ "ntilde", 0xf1 },
    .{ "ograve", 0xf2 },
    .{ "oacute", 0xf3 },
    .{ "ocircumflex", 0xf4 },
    .{ "otilde", 0xf5 },
    .{ "odiaeresis", 0xf6 },
    .{ "division", 0xf7 },
    .{ "oslash", 0xf8 },
    .{ "ugrave", 0xf9 },
    .{ "uacute", 0xfa },
    .{ "ucircumflex", 0xfb },
    .{ "udiaeresis", 0xfc },
    .{ "yacute", 0xfd },
    .{ "thorn", 0xfe },
    .{ "ydiaeresis", 0xff },
    .{ "Hangul", 0xff31 },
    .{ "Hangul_Start", 0xff32 },
    .{ "Hangul_End", 0xff33 },
    .{ "Hangul_Hanja", 0xff34 },
    .{ "Hangul_Jamo", 0xff35 },
    .{ "Hangul_Romaja", 0xff36 },
    .{ "Hangul_Jeonja", 0xff38 },
    .{ "Hangul_Banja", 0xff39 },
    .{ "Hangul_PreHanja", 0xff3a },
    .{ "Hangul_PostHanja", 0xff3b },
    .{ "Hangul_Special", 0xff3f },
    .{ "braille_dot_1", 0xfff1 },
    .{ "braille_dot_2", 0xfff2 },
    .{ "braille_dot_3", 0xfff3 },
    .{ "braille_dot_4", 0xfff4 },
    .{ "braille_dot_5", 0xfff5 },
    .{ "braille_dot_6", 0xfff6 },
    .{ "braille_dot_7", 0xfff7 },
    .{ "braille_dot_8", 0xfff8 },
    .{ "braille_dot_9", 0xfff9 },
    .{ "braille_dot_10", 0xfffa },
};

/// The other names of numbers of the table, which `fromName` accepts and
/// `toName` does not give, as in wish.
const aliases = [_]Entry{
    .{ "Sys_Req", 0xff61 },
    .{ "Henkan", 0xff23 },
    .{ "Kanji_Bangou", 0xff37 },
    .{ "Zen_Koho", 0xff3d },
    .{ "Mae_Koho", 0xff3e },
    .{ "Page_Up", 0xff55 },
    .{ "Page_Down", 0xff56 },
    .{ "Break", 0xff13 },
    .{ "Mode_switch", 0xff7e },
    .{ "script_switch", 0xff7e },
    .{ "KP_Page_Up", 0xff9a },
    .{ "KP_Page_Down", 0xff9b },
    .{ "KP_0", 0xff9e },
    .{ "KP_1", 0xff9c },
    .{ "KP_2", 0xff99 },
    .{ "KP_3", 0xff9b },
    .{ "KP_4", 0xff96 },
    .{ "KP_5", 0xff9d },
    .{ "KP_6", 0xff98 },
    .{ "KP_7", 0xff95 },
    .{ "KP_8", 0xff97 },
    .{ "KP_9", 0xff9a },
    .{ "L1", 0xffc8 },
    .{ "L2", 0xffc9 },
    .{ "L3", 0xffca },
    .{ "L4", 0xffcb },
    .{ "L5", 0xffcc },
    .{ "L6", 0xffcd },
    .{ "L7", 0xffce },
    .{ "L8", 0xffcf },
    .{ "L9", 0xffd0 },
    .{ "L10", 0xffd1 },
    .{ "R1", 0xffd2 },
    .{ "R2", 0xffd3 },
    .{ "R3", 0xffd4 },
    .{ "R4", 0xffd5 },
    .{ "R5", 0xffd6 },
    .{ "R6", 0xffd7 },
    .{ "R7", 0xffd8 },
    .{ "R8", 0xffd9 },
    .{ "R9", 0xffda },
    .{ "R10", 0xffdb },
    .{ "R11", 0xffdc },
    .{ "R12", 0xffdd },
    .{ "R13", 0xffde },
    .{ "R14", 0xffdf },
    .{ "R15", 0xffe0 },
    .{ "quoteright", 0x27 },
    .{ "quoteleft", 0x60 },
    .{ "brokenbar", 0x3c },
    .{ "guillemetleft", 0xab },
    .{ "ordmasculine", 0xba },
    .{ "guillemetright", 0xbb },
    .{ "Eth", 0xd0 },
    .{ "Ooblique", 0xd8 },
    .{ "Thorn", 0xde },
    .{ "ooblique", 0xf8 },
    .{ "kana_switch", 0xff7e },
    .{ "Arabic_switch", 0xff7e },
    .{ "Greek_switch", 0xff7e },
    .{ "Hebrew_switch", 0xff7e },
    .{ "Hangul_Codeinput", 0xff37 },
    .{ "Hangul_SingleCandidate", 0xff3c },
    .{ "Hangul_MultipleCandidate", 0xff3d },
    .{ "Hangul_PreviousCandidate", 0xff3e },
    .{ "Hangul_switch", 0xff7e },
};

/// The number of a key symbol name ("Return", "a", "space"), or null. A
/// name past this table comes from the X11 table of `x11keysyms.zig`.
pub fn fromName(name: []const u8) ?u32 {
    for (table) |e| if (std.mem.eql(u8, e[0], name)) return e[1];
    for (aliases) |e| if (std.mem.eql(u8, e[0], name)) return e[1];
    var lo: usize = 0;
    var hi: usize = x11.names.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        switch (std.mem.order(u8, x11.names[mid].name, name)) {
            .eq => return x11.names[mid].sym,
            .lt => lo = mid + 1,
            .gt => hi = mid,
        }
    }
    return null;
}

/// The name of a number, or null. A number past this table gives the
/// last of its names in the X11 table, sorted by name: wish 8.6.16 gives
/// Greek_IOTAdieresis for 0x7a5, which has Greek_IOTAdiaeresis too.
pub fn toName(sym: u32) ?[]const u8 {
    for (table) |e| if (e[1] == sym) return e[0];
    var found: ?[]const u8 = null;
    for (x11.names) |e| if (e.sym == sym) {
        found = e.name;
    };
    return found;
}

/// The name of a number as Tk 9.1 gives it: a printable character from
/// U+0021 up is the character itself, and an other Unicode key symbol is
/// Uxxxx (TkKeysymToString of generic/tkBind.c). Other numbers have the
/// name of `toName`. The text of a character goes in `buf`.
pub fn toName9(sym: u32, buf: *[12]u8) ?[]const u8 {
    var s = sym;
    if ((s >= 0x21 and s <= 0x7e) or (s >= 0xa1 and s <= 0xff) or s == 0x20ac) s += 0x0100_0000;
    if (s >= 0x0100_0020 and s <= 0x0110_ffff and !(s >= 0x0100_007f and s <= 0x0100_009f)) {
        const cp: u21 = @intCast(s - 0x0100_0000);
        if (isPrint(cp)) {
            const n = std.unicode.utf8Encode(cp, buf) catch return null;
            return buf[0..n];
        }
        if (cp >= 0x10000) return std.fmt.bufPrint(buf, "U{X:0>8}", .{cp}) catch null;
        return std.fmt.bufPrint(buf, "U{X:0>4}", .{cp}) catch null;
    }
    return toName(sym);
}

/// A rough test of Tcl_UniCharIsPrint: no control, format, surrogate, or
/// noncharacter code point.
fn isPrint(cp: u21) bool {
    if (cp < 0x20 or (cp >= 0x7f and cp <= 0x9f)) return false;
    if (cp >= 0xd800 and cp <= 0xdfff) return false;
    if (cp & 0xfffe == 0xfffe or (cp >= 0xfdd0 and cp <= 0xfdef)) return false;
    return switch (cp) {
        0xad, 0x200b...0x200f, 0x2028...0x202e, 0x2060...0x2064, 0xfeff => false,
        else => true,
    };
}

/// The key symbol of a Unicode code point. A Latin-1 character has its
/// code point. Another character has 0x01000000 plus its code point.
pub fn fromCodepoint(cp: u21) u32 {
    if (cp < 0x100) return cp;
    return 0x0100_0000 + @as(u32, cp);
}

test "keysym: names and numbers" {
    try std.testing.expectEqual(@as(?u32, 0xff0d), fromName("Return"));
    try std.testing.expectEqual(@as(?u32, 0x61), fromName("a"));
    try std.testing.expectEqual(@as(?u32, 0x20), fromName("space"));
    try std.testing.expectEqual(@as(?u32, 0xffbe), fromName("F1"));
    try std.testing.expectEqual(@as(?u32, null), fromName("nosuch"));
    try std.testing.expectEqualStrings("a", toName(0x61).?);
    try std.testing.expectEqualStrings("Return", toName(0xff0d).?);
    try std.testing.expectEqual(@as(?[]const u8, null), toName(0x12345678));
    var buf: [12]u8 = undefined;
    try std.testing.expectEqualStrings(":", toName9(0x3a, &buf).?);
    try std.testing.expectEqualStrings("space", toName9(0x20, &buf).?);
    try std.testing.expectEqualStrings("\u{20ac}", toName9(0x20ac, &buf).?);
    try std.testing.expectEqualStrings("Return", toName9(0xff0d, &buf).?);
    // Names of the X11 table.
    try std.testing.expectEqual(@as(?u32, 0x3bb), fromName("gcedilla"));
    try std.testing.expectEqual(@as(?u32, 0x7a5), fromName("Greek_IOTAdiaeresis"));
    try std.testing.expectEqualStrings("Greek_IOTAdieresis", toName(0x7a5).?);
}

test "keysym: each name round-trips" {
    for (table) |e| {
        try std.testing.expectEqual(@as(?u32, e[1]), fromName(e[0]));
        try std.testing.expectEqualStrings(e[0], toName(e[1]).?);
    }
}

test "keysym: code points" {
    try std.testing.expectEqual(@as(u32, 0xe9), fromCodepoint(0xe9));
    try std.testing.expectEqual(@as(u32, 0x0100_20ac), fromCodepoint(0x20ac));
}
