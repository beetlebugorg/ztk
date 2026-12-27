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

test "keyboard: <<KeyboardShown>> and <<KeyboardHidden>> on the toplevel give the height in %d" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const r = try h.eval(
        \\set ::e {}
        \\bind . <<KeyboardShown>> {lappend ::e shown [expr {%d > 0 && %d == [dict get [ztk::keyboard state] height]}]}
        \\bind . <<KeyboardHidden>> {lappend ::e hidden %d}
        \\entry .e; pack .e; ztk::keyboard configure -mode on; focus .e; ztk::keyboard show; update
        \\ztk::keyboard show; ztk::keyboard hide; update
        \\set ::e
    );
    try std.testing.expectEqualStrings("shown 1 hidden 0", r);
}

/// The fonts of a system with no emoji.
const NoEmoji = struct {
    const fd = @import("../text/fontdir.zig");
    const vt: fd.Finder.VTable = .{ .find = find, .families = families, .cover = cover };
    fn find(_: *anyopaque, _: []const u8, _: u16, _: bool) ?fd.Found {
        return null;
    }
    fn families(_: *anyopaque) []const []const u8 {
        return &.{};
    }
    fn cover(_: *anyopaque, _: u21, _: bool) ?fd.Found {
        return null;
    }
};

test "keyboard: no emoji key when no font of the system has an emoji" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const count = "llength [lsearch -all -index 0 [ztk::keyboard keys] emoji]";
    _ = try h.eval("ztk::keyboard configure -mode on; pack [entry .e]; focus -force .e; update");
    try std.testing.expectEqualStrings("1", try h.eval(count));
    var none: u8 = 0;
    h.app.fonts.finder = .{ .ctx = &none, .vtable = &NoEmoji.vt };
    try std.testing.expectEqualStrings("0", try h.eval(count));
}
