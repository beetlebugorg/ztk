//! ztk::badge: the tone is a style class, the size is the text and the
//! padding, and the text comes from -text or -textvariable.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;

test "badge: the tone selects the style class" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Badge.warning { background-color: #ffcc00 } Badge { background-color: #eeeeee }}; ztk::badge .b -text New; pack .b; update");
    try t.expectEqualStrings("Badge", try h.eval("winfo class .b"));
    try t.expectEqualStrings("neutral", try h.eval(".b cget -tone"));
    try t.expectEqualStrings("#eeeeeeff", try h.eval("dict get [ztk::debug style .b] background"));
    _ = try h.eval(".b configure -tone warning; update");
    try t.expectEqualStrings("#ffcc00ff", try h.eval("dict get [ztk::debug style .b] background"));
    try t.expectEqualStrings("bad tone \"loud\": must be neutral, accent, warning, or danger", try h.evalError(".b configure -tone loud"));
}

test "badge: the size follows the text, and -textvariable sets the text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::badge .b -text A; pack .b; update; set w1 [winfo reqwidth .b]");
    _ = try h.eval("set ::msg {Restart to apply}; .b configure -textvariable ::msg; update");
    try t.expectEqualStrings("Restart to apply", try h.eval(".b cget -text"));
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .b] > $w1}"));
    try t.expectEqualStrings("0", try h.eval(".b cget -takefocus"));
}
