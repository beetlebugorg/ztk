//! Tests of Tk in a child interpreter (childapp.zig): the app of the
//! child, its end at `interp delete`, its capabilities, and its limits.
//! The testing allocator finds each leak of an app that ends.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const childapp = @import("../childapp.zig");
const t = std.testing;

fn allowInterp(h: *Harness) !void {
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp));
}

test "child: load {} Tk child makes an app of its own" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid; load {} Tk kid");
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    try t.expectEqualStrings("Kid", try h.eval("kid eval {winfo class .}"));
    _ = try h.eval("kid eval {button .b -text hi}");
    try t.expectEqualStrings("0", try h.eval("winfo exists .b"));
    try t.expectEqualStrings("1", try h.eval("kid eval {winfo exists .b}"));
}

test "child: load {} Tk in the child makes an app of its own" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    // As in unixWm-59.3: the child loads Tk itself, through its `load`.
    _ = try h.eval("interp create kid; kid eval {load {} Tk}");
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    try t.expectEqualStrings("Kid", try h.eval("kid eval {winfo class .}"));
    // A second load does nothing.
    _ = try h.eval("kid eval {load {} Tk; button .b}");
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    try t.expectEqualStrings("1", try h.eval("kid eval {winfo exists .b}"));
}

test "child: interp delete ends the app and its windows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval(
        \\interp create kid
        \\load {} Tk kid
        \\kid eval {toplevel .t; label .t.l -text x; pack .t.l; update}
        \\update
    );
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    _ = try h.eval("interp delete kid; update");
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    // The testing allocator of the harness reports a leak at deinit.
}

test "child: the end of the parent ends the app of a live child" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid; load {} Tk kid; kid eval {toplevel .t}; update");
}

test "child: a safe child gets no Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create -safe kid");
    try t.expectEqualStrings("1", try h.eval("catch {load {} Tk kid}"));
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    try t.expectEqualStrings("", try h.eval("kid eval {info commands button}"));
}

test "child: the app has no capability that its parent lacks" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid; load {} Tk kid");
    const kid = (try childapp.childOf(&h.it, &.{.{ .str = "kid" }})).?;
    const app: *@import("../app.zig").App = @ptrCast(@alignCast(kid.user.?));
    try t.expectEqual(h.app.hotkeys_allowed, app.hotkeys_allowed);
    try t.expectEqual(h.app.webview_allowed, app.webview_allowed);
    try t.expectEqual(h.app.chromium_allowed, app.chromium_allowed);
    // The child has no capability of ztcl that the parent lacks.
    try t.expectEqualStrings("", try h.eval("kid eval {info commands exec}"));
    try t.expectEqualStrings("", try h.eval("kid eval {info commands socket}"));
}

test "child: a memory limit of the child stops its app, not the parent" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid");
    const kid = (try childapp.childOf(&h.it, &.{.{ .str = "kid" }})).?;
    kid.mem_limit = kid.memUsed() + 64 * 1024;
    try t.expectEqualStrings("1", try h.eval("catch {load {} Tk kid}"));
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    _ = try h.eval("label .l -text ok; pack .l; update; interp delete kid");
    try t.expectEqualStrings("1", try h.eval("winfo exists .l"));
}

test "child: a compute limit of the child stops its script, not the parent" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval(
        \\interp create kid
        \\load {} Tk kid
        \\kid eval {bind . <<Spin>> {while 1 {}}}
        \\interp limit kid commands -value [expr {[kid eval {info cmdcount}] + 5000}]
    );
    // The error of the binding goes to bgerror of the child. The limit
    // stays exceeded, so the next script of the child fails too.
    _ = try h.eval("catch {kid eval {event generate . <<Spin>>}}");
    try t.expectEqualStrings("1", try h.eval("catch {kid eval {set a 1}}"));
    _ = try h.eval("label .l -text ok; pack .l; update");
    try t.expectEqualStrings("1", try h.eval("winfo exists .l"));
    _ = try h.eval("interp delete kid; update");
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
}

test "child: safe::loadTk gives a safe child Tk with the commands of the Safe Base" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp) | @backingInt(ztcl.interp.Capability.package));
    _ = try h.eval("safe::interpCreate kid; safe::loadTk kid");
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    // The native dialogs of macOS (tk_chooseColor and the others) are
    // hidden too, as in Tk on aqua; on X11 they are procs. So the list
    // leaves out tk_*.
    try t.expectEqualStrings("bell clipboard exit grab load menu selection toplevel unload wm", try h.eval("lsort [lmap c [interp hidden kid] {if {$c eq {send} || [string match tk_* $c]} continue; set c}]"));
    try t.expectEqualStrings("1", try h.eval("kid eval {button .b; winfo exists .b}"));
    try t.expectEqualStrings("1", try h.eval("catch {kid eval {toplevel .t}}"));
    try t.expectEqualStrings("appname not accessible in a safe interpreter", try h.eval("catch {kid eval {tk appname}} m; set m"));
    try t.expectEqualStrings("setting the scaling not accessible in a safe interpreter", try h.eval("catch {kid eval {tk scaling 1}} m; set m"));
    try t.expectEqualStrings("", try h.eval("kid eval {info commands ztk::tray}"));
    // The parent can still call a hidden command.
    try t.expectEqualStrings("0", try h.eval("catch {interp invokehidden kid toplevel .t}"));
    _ = try h.eval("safe::interpDelete kid; update");
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
}

test "child: a safe child cannot load Tk by itself" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp) | @backingInt(ztcl.interp.Capability.package));
    _ = try h.eval("safe::interpCreate kid");
    try t.expectEqualStrings("1", try h.eval("string match {*not allowed} [catch {kid eval {load {} Tk}} m; set m]"));
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    _ = try h.eval("safe::interpDelete kid");
}

test "child: focus -force in one app takes the keyboard from the other apps of the process (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("toplevel .t; button .t.b; pack .t.b; update; focus -force .t.b; update");
    try t.expectEqualStrings(".t.b", try h.eval("focus"));
    _ = try h.eval("interp create kid; load {} Tk kid; kid eval {focus -force .; update}; update");
    try t.expectEqualStrings("{} .", try h.eval("list [focus] [kid eval focus]"));
    // A plain focus while another app has the keyboard only records the
    // widget; a force takes the keyboard back.
    _ = try h.eval("focus .t.b");
    try t.expectEqualStrings("", try h.eval("focus"));
    _ = try h.eval("focus -force .t.b; update");
    try t.expectEqualStrings(".t.b {}", try h.eval("list [focus] [kid eval focus]"));
}

test "child: the apps of the children share the atlas of the hub (#2449)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval(
        \\label .l -text root; pack .l; update
        \\foreach k {k1 k2 k3} {
        \\    interp create $k
        \\    load {} Tk $k
        \\    $k eval [list label .l -text "text of $k"]
        \\    $k eval {pack .l; update}
        \\}
        \\update
    );
    const apps = h.app.hub.apps.items;
    try t.expectEqual(@as(usize, 4), apps.len);
    for (apps) |a| try t.expect(a.atlas == &h.app.hub.atlas);
    // The glyphs of each app went to the one page.
    try t.expect(h.app.atlas.pixels.len == @import("../text/atlas.zig").Atlas.page_size * @import("../text/atlas.zig").Atlas.page_size);
    const glyphs = h.app.atlas.map.count();
    try t.expect(glyphs > 0);
    // A delete of a child keeps the atlas, and starts its pages again:
    // the keys hold the addresses of the fonts of the child.
    const epoch = h.app.atlas.epoch();
    _ = try h.eval("interp delete k2");
    try t.expectEqual(@as(usize, 3), h.app.hub.apps.items.len);
    try t.expect(h.app.atlas == &h.app.hub.atlas);
    try t.expect(h.app.atlas.epoch() != epoch);
    try t.expectEqual(@as(u32, 0), h.app.atlas.map.count());
    // The others draw on, with their glyphs again in the page.
    _ = try h.eval("update; k3 eval {.l configure -text {new text of k3}; update}; .l configure -text again; update");
    try t.expect(h.app.atlas.map.count() > 0);
    try t.expectEqualStrings("new text of k3", try h.eval("k3 eval {.l cget -text}"));
}
