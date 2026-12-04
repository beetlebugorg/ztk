//! Tests of the pages of `ztk serve` with no socket: the HTML of the
//! widgets and of pack and grid, the escapes, the ops of `diff` after a
//! change, and the checks of `event` (`src/library/serve.tcl`).
//! `tests/serve.sh` runs the server in a browser.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const serve = @import("../serve/server.zig");
const t = std.testing;

fn has(hay: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, hay, needle) == null) {
        std.debug.print("missing {s}\nin {s}\n", .{ needle, hay });
        return error.TestExpectedSubstring;
    }
}

test "serve: the page of the widgets, pack, and grid" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try serve.register(h.app);
    _ = try h.eval(
        \\wm title . {A <b> & "c"}
        \\set v 1
        \\button .b -text {<x> & y} -underline 1
        \\entry .e -show *
        \\checkbutton .c -text C -variable v
        \\frame .g
        \\label .g.a -text a
        \\label .g.b -text b
        \\grid .g.a -row 0 -column 0 -sticky ew
        \\grid .g.b -row 1 -column 1 -padx {2 3}
        \\grid columnconfigure .g 1 -weight 2
        \\pack .b -side left -expand 1 -fill y
        \\pack .e .c .g -side top -anchor w
        \\update
    );
    const page = try h.eval("::ztk::priv::serve::page");
    try has(page, "<title>A &lt;b&gt; &amp; &quot;c&quot;</title>");
    try has(page, "<button id=\".b\" class=\"tk-Button\" type=\"button\"");
    try has(page, "&lt;<u>x</u>&gt; &amp; y</button>");
    try has(page, "<input id=\".e\" class=\"tk-Entry\" type=\"password\"");
    try has(page, "<input id=\".c:in\" type=\"checkbox\" checked>");
    try has(page, "flex-direction:row;flex:1 1 auto");
    try has(page, "flex-direction:column");
    try has(page, "grid-template-columns:auto minmax(0px,2fr)");
    try has(page, "grid-row:2 / span 1;grid-column:2 / span 1;justify-self:center;align-self:center;margin:0px 3px 0px 2px");
    try has(page, "justify-self:stretch");
    try has(page, "<script src=\"/ztk-serve.js\"></script>");
}

test "serve: diff gives the ops of a change, and event checks the widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try serve.register(h.app);
    _ = try h.eval(
        \\set n 0
        \\set t ""
        \\button .b -text Go -command {incr n}
        \\button .d -text Off -state disabled -command {incr n}
        \\entry .e -textvariable t
        \\label .l -textvariable t
        \\pack .b .d .e .l
        \\update
    );
    _ = try h.eval("::ztk::priv::serve::page");
    try t.expectEqualStrings("", try h.eval("::ztk::priv::serve::diff"));
    _ = try h.eval("::ztk::priv::serve::event input .e {a\"<b>}");
    try t.expectEqualStrings("a\"<b>", try h.eval("set t"));
    const ops = try h.eval("::ztk::priv::serve::diff");
    try has(ops, "{\"op\":\"value\",\"id\":\".e\",\"v\":\"a\\\"<b>\"}");
    try has(ops, "{\"op\":\"inner\",\"id\":\".l\",\"v\":\"a&quot;&lt;b&gt;\"}");
    _ = try h.eval("::ztk::priv::serve::event click .b {}");
    _ = try h.eval("::ztk::priv::serve::event click .d {}");
    _ = try h.eval("::ztk::priv::serve::event click .l {}");
    _ = try h.eval("::ztk::priv::serve::event input .b x");
    _ = try h.eval("::ztk::priv::serve::event click .nope {}");
    _ = try h.eval("::ztk::priv::serve::event click {[exit]} {}");
    try t.expectEqualStrings("1", try h.eval("set n"));
    // A change of the layout replaces the whole tree.
    _ = try h.eval("pack forget .d; update");
    try has(try h.eval("::ztk::priv::serve::diff"), "{\"op\":\"html\",\"id\":\".\"");
}
