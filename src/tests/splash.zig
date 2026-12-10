//! Tests of the splash of `--direct` in the App (`src/splash.zig`): it
//! shows over the first frames, ends after its time, and takes a key
//! press to start its fade, with no key for the app. The jingle runs with
//! no error when the interpreter has no audio capability.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const testing = @import("../testing.zig");
const splash = @import("../splash.zig");

test "splash: shows over the first frames, then the app alone" {
    // The splash is only on Linux (`splash.make`).
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var h: testing.Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.splash_art = .lamplighter;
    _ = try h.eval("label .l -text hi; pack .l");
    try h.update();
    try std.testing.expect(h.app.splash != null);
    try std.testing.expectEqual(@as(usize, 0), h.err.items.len);
    h.head.advance(@divTrunc(splash.hold_us + splash.fade_us, 1000) + 50);
    try h.update();
    h.head.advance(20);
    try h.update();
    try std.testing.expect(h.app.splash == null);
    try std.testing.expect(h.app.splash_art == .none);
}

test "splash: a key starts the fade and does not reach the app" {
    // The splash is only on Linux (`splash.make`).
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var h: testing.Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.splash_art = .lamplighter;
    _ = try h.eval("set got 0; bind . <Key> {set got 1}; focus -force .");
    try h.update();
    try std.testing.expect(h.app.splash != null);
    try h.head.key(h.win, "a", true);
    try h.update();
    try std.testing.expectEqualStrings("0", try h.eval("set got"));
    try std.testing.expect(h.head.now_us - h.app.splash_t0 >= splash.hold_us);
}

test "splash: the jingle is silent with no audio capability" {
    var h: testing.Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(splash.jingle);
    try std.testing.expectEqualStrings("", try h.eval("info commands ztcl::audio"));
}
