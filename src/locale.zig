//! The locale of the system for msgcat (ztk#1068). Tcl gets the locale
//! from LC_ALL, LC_MESSAGES, and LANG, and on Windows from the settings
//! of the user when the environment has none. A script of ztk has no
//! array env without the capability env, so ztk gives msgcat the
//! locale at the start, as the embedder (rule 4 of ztcl).
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");

/// The locale of the system, in the form of the environment (`de_DE`,
/// `en_US.UTF-8`), in `buf`. The environment comes first: LC_ALL,
/// LC_MESSAGES, then LANG, as in Tcl. Then, on Windows, the locale of
/// the user (`GetUserDefaultLocaleName`, `en-US` gives `en_US`). Null:
/// the system gives none, and msgcat keeps the locale `c`.
pub fn ofSystem(buf: []u8, env: *const std.process.Environ.Map) ?[]const u8 {
    if (fromEnv(env)) |v| return v;
    if (comptime builtin.os.tag == .windows) return ofUser(buf);
    return null;
}

/// The first locale of LC_ALL, LC_MESSAGES, and LANG with a value.
pub fn fromEnv(env: *const std.process.Environ.Map) ?[]const u8 {
    for ([_][]const u8{ "LC_ALL", "LC_MESSAGES", "LANG" }) |name| {
        if (env.get(name)) |v| if (v.len > 0) return v;
    }
    return null;
}

/// A locale name of Windows (`en-US`, `sr-Latn-RS`) in the form of the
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
