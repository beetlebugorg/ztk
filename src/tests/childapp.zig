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

test "child: the end of a child app gives free memory back after the collection (ztk#2449)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid; load {} Tk kid; kid eval {label .l -text hi; pack .l}; update");
    _ = try h.eval("interp delete kid");
    try t.expect(h.app.hub.collect_due);
    try t.expect(h.app.hub.trim_due);
    h.app.collectIfDue();
    try t.expect(!h.app.hub.collect_due);
    try t.expect(!h.app.hub.trim_due);
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
}

test "child: the apps share the class bindings, and a change stays in its app (ztk#2449)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    const shared = h.app.hub.binds orelse return error.TestUnexpectedResult;
    try t.expect(shared.tags.contains("Button"));
    try t.expect(!h.app.bindings.tags.contains("Button"));
    _ = try h.eval("interp create a; load {} Tk a; interp create b; load {} Tk b");
    const kid = @import("../app.zig").App.of(h.it.children.get("a").?.it);
    try t.expect(!kid.bindings.tags.contains("Button"));
    const before = try h.it.alloc().dupe(u8, try h.eval("bind Button <Enter>"));
    try t.expectEqualStrings(before, try h.eval("a eval {bind Button <Enter>}"));
    // A change in a copies the tag into a, and only a sees it.
    _ = try h.eval("a eval {bind Button <Enter> {set ::hit 1}; bind Button <Leave> {}}");
    try t.expectEqualStrings("set ::hit 1", try h.eval("a eval {bind Button <Enter>}"));
    try t.expectEqualStrings("", try h.eval("a eval {bind Button <Leave>}"));
    try t.expectEqualStrings(before, try h.eval("b eval {bind Button <Enter>}"));
    try t.expectEqualStrings(before, try h.eval("bind Button <Enter>"));
    try t.expect((try h.eval("b eval {bind Button <Leave>}")).len > 0);
    // The binding of a runs on an event in a.
    _ = try h.eval("a eval {button .x; pack .x; update; event generate .x <Enter>; update}");
    try t.expectEqualStrings("1", try h.eval("a eval {set ::hit}"));
    try t.expectEqualStrings("0", try h.eval("b eval {info exists ::hit}"));
    // A change in the first app stays there too.
    _ = try h.eval("bind Button <Enter> {set ::own 1}");
    try t.expectEqualStrings(before, try h.eval("b eval {bind Button <Enter>}"));
    _ = try h.eval("interp delete a; interp delete b");
}

test "child: the app of a child keeps no draw times and no spare render thread (ztk#2449)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    try t.expect(h.app.render.samples != null);
    _ = try h.eval("interp create kid; load {} Tk kid; kid eval {label .l -text hi; pack .l; update}");
    const kid = @import("../app.zig").App.of(h.it.children.get("kid").?.it);
    try t.expect(kid.render.samples == null);
    try t.expectEqual(@as(usize, 0), kid.render_pool.items.len);
    try t.expect(kid.render.draw_count > 0);
    // A new window of the child gets a render thread of its own.
    _ = try h.eval("kid eval {toplevel .t; label .t.l -text two; pack .t.l; update}");
    try t.expectEqualStrings("1", try h.eval("kid eval {winfo ismapped .t}"));
    _ = try h.eval("interp delete kid");
}

test "child: the event work of a child app counts against the memory limit of the child (ztk#2449)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("interp create kid; load {} Tk kid; kid eval {label .l -text hi; pack .l}; update");
    const kid = h.it.children.get("kid").?.it;
    // The child gets 2 MB more than it has, and its timer, which the loop
    // of the first app runs, asks for 4 MB.
    var buf: [128]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, "interp limit kid memory -value {d}", .{kid.mem_own.?.bytes + (2 << 20)}));
    _ = try h.eval("kid eval {set ::done 0; after 0 {set ::s [string repeat x 4000000]; set ::done 1}}");
    h.it.collect();
    const parent0 = h.it.heap.bytes -| kid.mem_own.?.bytes;
    _ = try h.eval("update");
    const parent1 = h.it.heap.bytes -| kid.mem_own.?.bytes;
    h.it.collect();
    _ = try h.eval("interp limit kid memory -value 1000000000");
    try t.expectEqualStrings("0", try h.eval("kid eval {set ::done}"));
    // The parent pays for none of the 4 MB.
    try t.expect(parent1 < parent0 + (1 << 20));
    _ = try h.eval("interp delete kid");
}

test "child: a handler of a background error can delete its own interpreter" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("set log {}; proc kill {m o} {lappend ::log $m; interp delete c}");
    // The results of wish 8.6.16 and 9.1.0.
    for ([_][2][]const u8{
        .{ "button .b; pack .b; update; bind .b <<A>> {error cb%d}; event generate .b <<A>> -data 1", "cb1" },
        .{ "after 0 {error ct}", "ct" },
        .{ "after 0 {error one}; after 0 {error two}", "one" },
        .{ "after idle {error ci}; after idle {kill late {}}", "late" },
    }) |c| {
        _ = try h.eval("set log {}; interp create c; load {} Tk c; interp alias c kill {} kill; c eval {interp bgerror {} kill}");
        _ = try h.it.setVar("::script", .{ .str = c[0] });
        _ = try h.eval("c eval $script; update; update");
        t.expectEqualStrings(c[1], try h.eval("set log")) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
        try t.expectEqualStrings("0", try h.eval("interp exists c"));
        try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    }
}

test "child: an error that waits for a deleted interpreter goes to the error output, as in wish (ztk#2514)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval("proc kill {m o} {interp delete c}; interp create c; load {} Tk c; interp alias c kill {} kill; c eval {interp bgerror {} kill; button .b; pack .b; update; bind .b <<A>> {error cb%d}; event generate .b <<A>> -data 1; event generate .b <<A>> -data 2}; update");
    try t.expect(std.mem.startsWith(u8, h.err.items, "error in background error handler:\nattempt to call eval in deleted interpreter\n    while executing\n\"kill cb2 {-code 1"));
    try t.expectEqual(@as(usize, 1), std.mem.count(u8, h.err.items, "attempt to call"));
}

test "child: the pass of one app can delete the interpreter of the next one" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try allowInterp(&h);
    _ = try h.eval(
        \\set log {}
        \\proc kill {n} {interp delete $n; lappend ::log $n}
        \\foreach n {a b c d} {interp create $n; load {} Tk $n; interp alias $n kill {} kill; interp alias $n note {} lappend ::log}
        \\b eval {after 0 {kill a}}
        \\c eval {after 0 {kill d}}
        \\d eval {after 0 {note late}}
        \\update; update
    );
    try t.expectEqualStrings("a d", try h.eval("set log"));
    try t.expectEqual(@as(usize, 3), h.app.hub.apps.items.len);
    try t.expectEqualStrings("0 1 1 0", try h.eval("lmap n {a b c d} {interp exists $n}"));
}

/// Two apps on a backend with native menus, each with the menu `.m`. The
/// log `::log` of each app gets a word for each call of its own menu.
fn nativePair(h: *Harness) !void {
    try allowInterp(h);
    h.head.native_menus = true;
    h.app.platform.native_menus = true;
    const menus =
        \\set log {}
        \\menu .m -tearoff 0 -postcommand {lappend ::log post}
        \\.m add command -label One -command {lappend ::log invoke}
        \\bind .m <<MenuSelect>> {lappend ::log select}
        \\.m post 1 1
        \\set log {}
    ;
    _ = try h.eval(menus);
    _ = try h.eval("interp create kid; load {} Tk kid");
    _ = try h.eval("kid eval {" ++ menus ++ "}");
}

/// The id of the native menu of `.m` in the app `app`.
fn nativeIdOf(app: *@import("../app.zig").App) !u32 {
    const m = app.find(".m") orelse return error.TestUnexpectedResult;
    return @import("../widgets/menu.zig").nativeMenuOf(m) orelse error.TestUnexpectedResult;
}

fn kidApp(h: *Harness) !*@import("../app.zig").App {
    const kid = (try childapp.childOf(&h.it, &.{.{ .str = "kid" }})).?;
    return @ptrCast(@alignCast(kid.user.?));
}

test "child: the native menus of two apps have ids of their own" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try nativePair(&h);
    // The backend has one table of menus for the process.
    try t.expect(try nativeIdOf(h.app) != try nativeIdOf(try kidApp(&h)));
}

test "child: a call of a native menu goes to the app of the menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try nativePair(&h);
    const mine = try nativeIdOf(h.app);
    const its = try nativeIdOf(try kidApp(&h));
    h.head.menuAction(h.win, mine, -1, .opening);
    h.head.menuAction(h.win, mine, 0, .select);
    try t.expectEqualStrings("post select", try h.eval("set log"));
    try t.expectEqualStrings("", try h.eval("kid eval {set log}"));
    _ = try h.eval("set log {}");
    h.head.menuAction(h.win, its, -1, .opening);
    h.head.menuAction(h.win, its, 0, .select);
    try t.expectEqualStrings("", try h.eval("set log"));
    try t.expectEqualStrings("post select", try h.eval("kid eval {set log}"));
    // The window of a queued event is the key window, which can be one of
    // another app.
    _ = try h.eval("kid eval {set log {}}");
    h.head.menuEvent(h.win, its, 0, .invoke);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set log"));
    try t.expectEqualStrings("invoke", try h.eval("kid eval {set log}"));
}

test "child: a native menu opens after the app of a child ended" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try nativePair(&h);
    const mine = try nativeIdOf(h.app);
    const its = try nativeIdOf(try kidApp(&h));
    _ = try h.eval("interp delete kid; update");
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    h.head.menuAction(h.win, mine, -1, .opening);
    try t.expectEqualStrings("post", try h.eval("set log"));
    // A late call for a menu of the ended app does nothing.
    h.head.menuAction(h.win, its, -1, .opening);
    h.head.menuEvent(h.win, its, 0, .invoke);
    try h.update();
    try t.expectEqualStrings("post", try h.eval("set log"));
}

test "child: the postcommand of a native menu can delete its own interpreter" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try nativePair(&h);
    _ = try h.eval("proc endkid {} {interp delete kid}; interp alias kid endkid {} endkid; kid eval {.m configure -postcommand endkid}");
    h.head.menuAction(h.win, try nativeIdOf(try kidApp(&h)), -1, .opening);
    try h.update();
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
}
