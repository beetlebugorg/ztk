//! The locale of the system for `msgcat`, as Tcl takes it at its start.
//!
//! The environment comes first: `LC_ALL`, then `LC_MESSAGES`, then
//! `LANG`, the first that is not empty. With none (an app that the
//! Finder or Explorer starts has no `LANG`), the language of the system:
//! the first of `NSLocale.preferredLanguages` on macOS and iOS with the
//! backend of AppKit or UIKit, and `GetUserDefaultLocaleName` on Windows.
//! Their form `en-US` becomes `en_US`, so `msgcat::ConvertLocale` gives
//! `en_us` and the preferences `en_us en {}`. Else the locale is `C`.
//!
//! The `ztk` program is the embedder that gives the locale: it reads
//! its own environment, and the script gets no `env` capability from it.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const objc = @import("objc.zig");

const apple = (builtin.os.tag == .macos or builtin.os.tag == .ios) and (build_options.appkit or build_options.uikit);

extern "kernel32" fn GetUserDefaultLocaleName(name: [*]u16, len: c_int) callconv(.winapi) c_int;

/// The locale in the form of the environment, in `buf`.
pub fn system(env: *const fn ([]const u8) ?[]const u8, buf: []u8) []const u8 {
    for ([_][]const u8{ "LC_ALL", "LC_MESSAGES", "LANG" }) |name| {
        if (env(name)) |v| if (v.len > 0) return v;
    }
    if (comptime apple) {
        const langs = objc.call(fn (objc.Class, objc.Sel) callconv(.c) ?objc.Id, objc.class("NSLocale").?, "preferredLanguages", .{});
        if (langs) |l| {
            if (objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, l, "firstObject", .{})) |first| {
                if (objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?[*:0]const u8, first, "UTF8String", .{})) |s| {
                    return fromTag(std.mem.span(s), buf);
                }
            }
        }
    }
    if (comptime builtin.os.tag == .windows) {
        var w: [85]u16 = undefined;
        const n = GetUserDefaultLocaleName(&w, w.len);
        if (n > 1) {
            var tmp: [256]u8 = undefined;
            const len = std.unicode.utf16LeToUtf8(&tmp, w[0..@intCast(n - 1)]) catch return "C";
            return fromTag(tmp[0..len], buf);
        }
    }
    return "C";
}

/// The script that sets the locale of msgcat to `loc`, in `buf`, or
/// null for a locale with a character that a brace word cannot hold.
/// It does nothing in an interpreter with no msgcat.
pub fn script(loc: []const u8, buf: []u8) ?[]const u8 {
    if (std.mem.indexOfAny(u8, loc, "{}\\\n") != null) return null;
    return std.fmt.bufPrint(buf, "if {{[namespace exists ::msgcat]}} {{::msgcat::mclocale [::msgcat::ConvertLocale {{{s}}}]}}", .{loc}) catch null;
}

/// A language tag such as `en-US` in the form `en_US`, in `buf`.
pub fn fromTag(tag: []const u8, buf: []u8) []const u8 {
    const n = @min(tag.len, buf.len);
    for (tag[0..n], buf[0..n]) |c, *o| o.* = if (c == '-') '_' else c;
    return buf[0..n];
}

test "locale: a language tag becomes the form of the environment" {
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("en_US", fromTag("en-US", &buf));
    try std.testing.expectEqualStrings("zh_Hans_CN", fromTag("zh-Hans-CN", &buf));
}

test "locale: the script quotes the locale, and refuses a brace" {
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("if {[namespace exists ::msgcat]} {::msgcat::mclocale [::msgcat::ConvertLocale {en_US.UTF-8}]}", script("en_US.UTF-8", &buf).?);
    try std.testing.expect(script("en}x", &buf) == null);
}

fn envOf(name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "LC_MESSAGES")) return "de_CH.UTF-8";
    if (std.mem.eql(u8, name, "LANG")) return "en_US.UTF-8";
    return null;
}

fn envNone(name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "LC_ALL")) return "";
    return null;
}

test "locale: the environment comes first, in the order of Tcl" {
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("de_CH.UTF-8", system(envOf, &buf));
    if (comptime !apple and builtin.os.tag != .windows) try std.testing.expectEqualStrings("C", system(envNone, &buf));
}
