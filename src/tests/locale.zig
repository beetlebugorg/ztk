//! Tests of the locale of the system for msgcat (`locale.zig`, ztk#1068).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const locale = @import("../locale.zig");
const t = std.testing;

test "locale: LC_ALL, then LC_MESSAGES, then LANG, and an empty value is no value" {
    var env = std.process.Environ.Map.init(t.allocator);
    defer env.deinit();
    try t.expectEqual(@as(?[]const u8, null), locale.fromEnv(&env));
    try env.put("LANG", "en_US.UTF-8");
    try t.expectEqualStrings("en_US.UTF-8", locale.fromEnv(&env).?);
    try env.put("LC_MESSAGES", "de_DE");
    try t.expectEqualStrings("de_DE", locale.fromEnv(&env).?);
    try env.put("LC_ALL", "");
    try t.expectEqualStrings("de_DE", locale.fromEnv(&env).?);
    try env.put("LC_ALL", "fr_FR");
    try t.expectEqualStrings("fr_FR", locale.fromEnv(&env).?);
    // The environment comes before the settings of the user.
    var buf: [96]u8 = undefined;
    try t.expectEqualStrings("fr_FR", locale.ofSystem(&buf, &env).?);
}

test "locale: a locale name of Windows gets the form of the environment" {
    var buf: [96]u8 = undefined;
    try t.expectEqualStrings("en_US", locale.fromWindowsName(&buf, "en-US").?);
    try t.expectEqualStrings("sr_Latn_RS", locale.fromWindowsName(&buf, "sr-Latn-RS").?);
    try t.expectEqual(@as(?[]const u8, null), locale.fromWindowsName(&buf, ""));
}

test "locale: Windows gives the locale of the user with no environment" {
    if (comptime builtin.os.tag != .windows) return;
    var env = std.process.Environ.Map.init(t.allocator);
    defer env.deinit();
    var buf: [96]u8 = undefined;
    const l = locale.ofSystem(&buf, &env) orelse return error.NoLocale;
    // A language of two or three letters, then the region: en_US.
    try t.expect(l.len >= 2);
    try t.expect(std.mem.indexOfScalar(u8, l, '-') == null);
}

test "locale: macOS gives the first language of the user with no environment" {
    if (comptime !builtin.os.tag.isDarwin()) return;
    var env = std.process.Environ.Map.init(t.allocator);
    defer env.deinit();
    var buf: [96]u8 = undefined;
    const l = locale.ofSystem(&buf, &env) orelse return error.NoLocale;
    // A language of two or three letters, then the script or the region.
    try t.expect(l.len >= 2);
    try t.expect(std.mem.indexOfScalar(u8, l, '-') == null);
}

test "locale: the locale goes to msgcat, and its catalog gives the messages" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // msgcat comes with the capability clock.
    try h.it.allow(@backingInt(ztcl.interp.Capability.clock));
    locale.apply(&h.it, "en_US.UTF-8");
    try t.expectEqualStrings("en_us", try h.eval("::msgcat::mclocale"));
    try t.expectEqualStrings("en_us en {}", try h.eval("::msgcat::mcpreferences"));
    // The catalog en of tkchat: &Login is &Connect.
    _ = try h.eval("namespace eval ::app {::msgcat::mcset en &Login &Connect}");
    try t.expectEqualStrings("&Connect", try h.eval("namespace eval ::app {::msgcat::mc &Login}"));
    locale.apply(&h.it, "de_DE");
    try t.expectEqualStrings("de_de", try h.eval("::msgcat::mclocale"));
    try t.expectEqualStrings("&Login", try h.eval("namespace eval ::app {::msgcat::mc &Login}"));
}

test "locale: an interpreter with no msgcat keeps no locale" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // ztcl turns clock on in a new interpreter, and msgcat with it
    // (ztcl#2556): with no clock there is no msgcat.
    try h.it.deny(@backingInt(ztcl.interp.Capability.clock));
    locale.apply(&h.it, "en_US");
    try t.expectEqualStrings("0", try h.eval("llength [info commands ::msgcat::mclocale]"));
}
