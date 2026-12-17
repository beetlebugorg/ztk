//! The tests of the on-screen keyboard (ztk#717): `keyboard.tcl` taps
//! each key of each shipped layout at its position with `ztk::inject`,
//! and checks the text of a focused entry, a long press, a dead key, and
//! the show and the hide on a change of the focus. `keyboard_emoji.tcl`
//! checks the emoji picker (ztk#2430), and `keyboard_feedback.tcl` the
//! answers to a press (ztk#2432).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;

test "keyboard: each key of each layout types its text in an entry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const failed = try h.eval(@embedFile("keyboard.tcl"));
    try std.testing.expectEqualStrings("0", failed);
}

test "keyboard: the emoji picker types, scrolls, searches, and gives the tones" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const failed = try h.eval(@embedFile("keyboard_emoji.tcl"));
    try std.testing.expectEqualStrings("0", failed);
}

test "keyboard: the answers to a press: popup, slide, strip, hit areas, cursor, backspace" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const failed = try h.eval(@embedFile("keyboard_feedback.tcl"));
    try std.testing.expectEqualStrings("0", failed);
}

test "keyboard: -maxwidth and -anchor keep the keys, the touches, and the popups in a span (ztk#2444)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const failed = try h.eval(@embedFile("keyboard_width.tcl"));
    try std.testing.expectEqualStrings("0", failed);
}
