//! Tests of the canvas items against `wish`: the item bindings, the
//! indices of a polygon and a line, and the messages and the error codes.
//! The expected values come from Tk 8.6.16 and Tk 9.1.0 under `xvfb-run`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// Each script gives the text after it, with the level of Tk 8.6 and 9.1.
fn expectBoth(h: *Harness, cases: []const [2][]const u8) !void {
    for ([_]bool{ false, true }) |nine| {
        if (nine) try h.it.setTclVersion(.v9_1) else try h.it.setTclVersion(.v8_6);
        try expectNow(h, cases);
    }
}

fn expectNow(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        errdefer std.debug.print("script {s}\n", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(c[0]));
    }
}

/// `err SCRIPT` gives the message and the error code.
const err_proc = "proc err s {catch {uplevel #0 $s} m o; list $m [expr {[dict exists $o -errorcode] ? [dict get $o -errorcode] : {NONE}}]}; canvas .c -width 200 -height 200 -bd 0 -highlightthickness 0; pack .c; update";

test "canvas items: a binding of a tag expression runs for each item that matches" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval(
        \\.c create rectangle 0 0 50 50 -fill red -tags {a b}
        \\.c create rectangle 100 0 150 50 -fill red -tags c
        \\foreach tag {{a||b} {a || b} all a {!c} {a&&b} {z||a} {current||z} {!current} {a||c} {all&&a} {"a"||z} 1} {
        \\    .c bind $tag <Button-1> [list lappend ::w $tag]
        \\}
        \\proc press x {
        \\    set ::w {}
        \\    event generate .c <Motion> -x $x -y 20
        \\    event generate .c <ButtonPress-1> -x $x -y 20
        \\    event generate .c <ButtonRelease-1> -x $x -y 20 -state 256
        \\    update
        \\    set ::w
        \\}
    );
    try expectBoth(&h, &.{
        .{ "press 20", "all a 1 a||b {a || b} !c a&&b z||a current||z a||c {\"a\"||z}" },
        .{ "press 120", "all current||z a||c" },
    });
    // An empty script takes the binding away; `break` ends the run.
    try expectNow(&h, &.{
        .{ ".c bind a||b <Button-1> {}; .c bind a&&b <Button-1> {lappend ::w stop; break}; press 20", "all a 1 {a || b} !c stop" },
        .{ ".c bind a||b", "" },
        .{ ".c bind a||c", "<Button-1>" },
    });
    try expectBoth(&h, &.{.{ "err {.c bind {a||} <Button-1> x}", "{missing tag in tag search expression} {TK CANVAS SEARCH NO_TAG}" }});
}
