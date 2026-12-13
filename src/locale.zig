//! The locale of the system for msgcat (ztk#1068). Tcl gets the locale
//! from LC_ALL, LC_MESSAGES, and LANG, and on macOS and Windows from the
//! settings of the user when the environment has none: an app that the
//! Finder starts has no LANG. A web page gives `navigator.languages[0]`
//! (`ztk_locale` of web.zig). A script of ztk has no
//! array env without the capability env, so ztk gives msgcat the
//! locale at the start, as the embedder (rule 4 of ztcl).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");

/// The locale of the system, in the form of the environment (`de_DE`,
/// `en_US.UTF-8`), in `buf`. The environment comes first: LC_ALL,
/// LC_MESSAGES, then LANG, as in Tcl. Then, on Windows, the locale of
/// the user (`GetUserDefaultLocaleName`, `en-US` gives `en_US`), and on
/// macOS and iOS the first language of the user
/// (`CFLocaleCopyPreferredLanguages`, `en-GB` gives `en_GB`). Null: the
/// system gives none, and msgcat keeps the locale `c`.
pub fn ofSystem(buf: []u8, env: *const std.process.Environ.Map) ?[]const u8 {
    if (fromEnv(env)) |v| return v;
    if (comptime builtin.os.tag == .windows) return ofUser(buf);
    if (comptime builtin.os.tag.isDarwin()) return ofApple(buf);
    return null;
}

/// The first locale of LC_ALL, LC_MESSAGES, and LANG with a value.
pub fn fromEnv(env: *const std.process.Environ.Map) ?[]const u8 {
    for ([_][]const u8{ "LC_ALL", "LC_MESSAGES", "LANG" }) |name| {
        if (env.get(name)) |v| if (v.len > 0) return v;
    }
    return null;
}

/// A locale name of Windows (`en-US`, `sr-Latn-RS`), of Apple
/// (`zh-Hans-CN`), or of a browser (`pt-BR`) in the form of the
/// environment: each `-` becomes `_`.
pub fn fromWindowsName(buf: []u8, name: []const u8) ?[]const u8 {
    if (name.len == 0 or name.len > buf.len) return null;
    for (name, 0..) |c, i| buf[i] = if (c == '-') '_' else c;
    return buf[0..name.len];
}

extern "kernel32" fn GetUserDefaultLocaleName(name: [*]u16, len: c_int) callconv(.winapi) c_int;

/// The locale of the user on Windows, as `en_US`.
fn ofUser(buf: []u8) ?[]const u8 {
    // LOCALE_NAME_MAX_LENGTH
    var wide: [85]u16 = undefined;
    const n = GetUserDefaultLocaleName(&wide, wide.len);
    if (n <= 1) return null;
    var utf8: [85 * 3]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&utf8, wide[0..@intCast(n - 1)]) catch return null;
    return fromWindowsName(buf, utf8[0..len]);
}

const CFTypeRef = *const anyopaque;
extern fn CFLocaleCopyPreferredLanguages() ?CFTypeRef;
extern fn CFArrayGetCount(a: CFTypeRef) c_long;
extern fn CFArrayGetValueAtIndex(a: CFTypeRef, i: c_long) ?CFTypeRef;
extern fn CFStringGetCString(s: CFTypeRef, buf: [*]u8, len: c_long, encoding: u32) bool;
extern fn CFRelease(cf: CFTypeRef) void;
const kCFStringEncodingUTF8: u32 = 0x08000100;

/// The first preferred language of the user on macOS and iOS, as `en_US`.
fn ofApple(buf: []u8) ?[]const u8 {
    const langs = CFLocaleCopyPreferredLanguages() orelse return null;
    defer CFRelease(langs);
    if (CFArrayGetCount(langs) < 1) return null;
    const first = CFArrayGetValueAtIndex(langs, 0) orelse return null;
    var name: [96]u8 = undefined;
    if (!CFStringGetCString(first, &name, name.len, kCFStringEncodingUTF8)) return null;
    return fromWindowsName(buf, std.mem.sliceTo(&name, 0));
}

/// Sets the locale of msgcat, when the interpreter has msgcat (the
/// capability clock). `mcpreferences` follows it. msgcat loads at its
/// first public command, so `mclocale` comes first; an interpreter with
/// no msgcat gives an error there, and the error goes away.
pub fn apply(it: *ztcl.Interp, locale: []const u8) void {
    const load = [_]ztcl.Value{.{ .str = "::msgcat::mclocale" }};
    _ = it.evalWords(&load) catch return;
    const words = [_]ztcl.Value{ .{ .str = "::msgcat::ConvertLocale" }, .{ .str = locale } };
    const converted = it.evalWords(&words) catch return;
    const set = [_]ztcl.Value{ .{ .str = "::msgcat::mclocale" }, converted };
    _ = it.evalWords(&set) catch {};
}

// ---- The option -locale of Tk 9.1 ----

const scripts = [_]*const [4]u8{ "Arab", "Cakm", "Cans", "Cher", "Cyrl", "Deva", "Euro", "Hans", "Hant", "Latn", "Mong", "Ploc", "Tale", "Talu", "Ffng", "Trad" };
const variants = [_][]const u8{ "", "adlam", "cjknarrow", "cyrillic", "devangari", "euro", "iqtelif", "latin", "modern", "tradnl", "ploc", "ploca", "plocm", "posix", "preeuro", "valencia" };

/// The parts of a locale of the option `-locale` of Tk 9.1: the language
/// (2 or 3 letters, or C), the region (2 letters or 3 digits), the
/// script, and the variant.
const TkLocale = struct {
    lang: [3]u8 = .{ 0, 0, 0 },
    region: [3]u8 = .{ 0, 0, 0 },
    /// The index of the script, or null.
    script: ?usize = null,
    /// The index of the variant, 0 for none.
    variant: usize = 0,
};

fn at(s: []const u8, i: usize) u8 {
    return if (i < s.len) s[i] else 0;
}

fn isSep(c: u8) bool {
    return c == 0 or c == '.' or c == '@' or c == '-' or c == '_';
}

/// The canonical form of a value of `-locale`, in `buf`, or null for a
/// value that is not a locale ("Invalid locale"). `AB_cd.utf8` gives
/// `ab_CD`, `ca_es_valencia` gives `ca_ES@valencia`, and `POSIX` gives
/// `C`. The rules follow SetLocale and GetLocale of
/// generic/tkTextDisp.c at core-9-1-0.
pub fn normalizeTk(text: []const u8, buf: *[24]u8) ?[]const u8 {
    if (std.ascii.eqlIgnoreCase(text, "TCL8")) return "tcl8";
    const l = parseTk(text) orelse return null;
    var w: std.Io.Writer = .fixed(buf);
    if (l.lang[0] == 'C' and l.lang[1] == 0) return "C";
    for (l.lang) |c| if (c != 0) w.writeByte(c) catch return null;
    if (l.script) |k| w.print("_{s}", .{scripts[k]}) catch return null;
    if (l.region[0] != 0) w.print("_{s}", .{l.region[0..if (l.region[2] != 0) 3 else 2]}) catch return null;
    if (l.variant != 0) w.print("@{s}", .{variants[l.variant]}) catch return null;
    return w.buffered();
}

fn parseTk(s: []const u8) ?TkLocale {
    var l: TkLocale = .{};
    const lower = std.ascii.toLower;
    const upper = std.ascii.toUpper;
    const alpha = std.ascii.isAlphabetic;
    const digit = std.ascii.isDigit;
    if (s.len == 1 and upper(s[0]) == 'C') {
        l.lang[0] = 'C';
        return l;
    }
    if (!(alpha(at(s, 0)) and alpha(at(s, 1)))) return null;
    if (std.ascii.eqlIgnoreCase(s, "POSIX")) {
        l.lang[0] = 'C';
        return l;
    }
    if (std.ascii.eqlIgnoreCase(s, "TCL8")) {
        l.lang = .{ 't', 'c', 'l' };
        l.region[0] = '8';
        return l;
    }
    l.lang[0] = lower(s[0]);
    l.lang[1] = lower(s[1]);
    var i: usize = 2;
    if (isSep(at(s, 2))) {} else if (alpha(at(s, 2)) and isSep(at(s, 3))) {
        l.lang[2] = lower(s[2]);
        i = 3;
    } else return null;
    // A script of 4 letters after the first `_` or `-`.
    const c = at(s, i);
    if ((c == '_' or c == '-') and alpha(at(s, i + 1)) and alpha(at(s, i + 2)) and alpha(at(s, i + 3)) and alpha(at(s, i + 4)) and isSep(at(s, i + 5))) {
        const name = s[i + 1 .. i + 5];
        l.script = for (scripts, 0..) |sc, k| {
            if (std.ascii.eqlIgnoreCase(sc, name)) break k;
        } else return null;
        i += 5;
    }
    const r = at(s, i);
    if ((r == '_' or r == '-') and alpha(at(s, i + 1)) and alpha(at(s, i + 2)) and !alpha(at(s, i + 3))) {
        l.region = .{ upper(s[i + 1]), upper(s[i + 2]), 0 };
        i += 3;
    } else if ((r == '_' or r == '-') and digit(at(s, i + 1)) and digit(at(s, i + 2)) and digit(at(s, i + 3))) {
        l.region = .{ s[i + 1], s[i + 2], s[i + 3] };
        i += 4;
    }
    // A code set, such as `.utf8`, goes away up to `@`, or up to a `-` or
    // `_` before a letter.
    if (at(s, i) == '.') {
        while (at(s, i) != 0 and at(s, i) != '@') {
            i += 1;
            const d = at(s, i);
            if ((d == '-' or d == '_') and !digit(at(s, i + 1))) break;
        }
    }
    const v = at(s, i);
    if (l.script == null and (v == '@' or v == '_' or v == '-')) {
        const name = s[i + 1 ..];
        l.variant = for (variants[1..], 1..) |vn, k| {
            if (std.ascii.eqlIgnoreCase(vn, name)) break k;
        } else return null;
    } else if (i < s.len) return null;
    // With no region, a script of Euro or Ploc is the variant of that name.
    if (l.region[0] == 0) if (l.script) |k| {
        if (k == 6) {
            l.script = null;
            l.variant = 5;
        } else if (k == 11) {
            l.script = null;
            l.variant = 10;
        }
    };
    return l;
}

test "locale: the -locale values of Tk 9.1" {
    var buf: [24]u8 = undefined;
    const cases = [_][2][]const u8{
        .{ "AB", "ab" },                         .{ "AB_cd.utf8", "ab_CD" },
        .{ "ABC_de", "abc_DE" },                 .{ "AB_Trad_de", "ab_Trad_DE" },
        .{ "ca_es_valencia", "ca_ES@valencia" }, .{ "qps-Ploc", "qps@ploc" },
        .{ "qps-Ploca", "qps@ploca" },           .{ "PRG_001", "prg_001" },
        .{ "c", "C" },                           .{ "posix", "C" },
        .{ "Tcl8", "tcl8" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], normalizeTk(c[0], &buf).?);
    try std.testing.expectEqual(@as(?[]const u8, null), normalizeTk("", &buf));
    try std.testing.expectEqual(@as(?[]const u8, null), normalizeTk("x", &buf));
}
