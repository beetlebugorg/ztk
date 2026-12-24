//! Tests of the `menu` widget: the entries, the indexes, `invoke` with
//! the variables, the messages of `wish` 8.6.16, and the native menus of
//! the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const setup =
    \\menu .m
    \\.m add command -label Open -accelerator Ctrl+O -command {lappend ::log open; return open}
    \\.m add separator
    \\.m add checkbutton -label Bold
    \\.m add radiobutton -label A -value a -variable r
    \\.m add radiobutton -label B
    \\.m add cascade -label More -menu .m.c
    \\menu .m.c -tearoff 0
;

fn expectEval(h: *Harness, script: []const u8, want: []const u8) !void {
    const got = try h.eval(script);
    if (!std.mem.eql(u8, got, want)) {
        std.debug.print("script: {s}\n", .{script});
        try t.expectEqualStrings(want, got);
    }
}

fn expectError(h: *Harness, script: []const u8, want: []const u8) !void {
    const got = try h.evalError(script);
    if (!std.mem.eql(u8, got, want)) {
        std.debug.print("script: {s}\n", .{script});
        try t.expectEqualStrings(want, got);
    }
}

test "menu: the indexes give the values of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    const cases = [_][2][]const u8{
        .{ ".m index end", "6" },                .{ ".m index last", "6" },                                 .{ ".m index active", "none" },
        .{ ".m index none", "none" },            .{ ".m index 0", "0" },                                    .{ ".m index Bold", "3" },
        .{ ".m index B*", "3" },                 .{ ".m index 99", "6" },                                   .{ ".m index {}", "none" },
        .{ ".m index @1000000", "none" },        .{ ".m type 0", "tearoff" },                               .{ ".m type 1", "command" },
        .{ ".m type end", "cascade" },           .{ ".m type none", "" },                                   .{ ".m entrycget 99 -label", "More" },
        .{ ".m entrycget 3 -variable", "Bold" }, .{ ".m entrycget 5 -variable", "selectedButton" },         .{ ".m entrycget 5 -value", "B" },
        .{ ".m entrycget 4 -value", "a" },       .{ ".m entryconfigure 1 -label", "-label {} {} {} Open" }, .{ ".m entryconfigure 2", "{-background {} {} {} {}}" },
    };
    for (cases) |c| try expectEval(&h, c[0], c[1]);
}

test "menu: the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    const cases = [_][2][]const u8{
        .{ ".m bogus", "bad option \"bogus\": must be activate, add, cget, clone, configure, delete, entrycget, entryconfigure, index, insert, invoke, post, postcascade, type, unpost, xposition, or yposition" },
        .{ ".m add", "wrong # args: should be \".m add type ?-option value ...?\"" },
        .{ ".m add bogus", "bad menu entry type \"bogus\": must be cascade, checkbutton, command, radiobutton, or separator" },
        .{ ".m index bogus", "bad menu entry index \"bogus\"" },
        .{ ".m index -1", "bad menu entry index \"-1\"" },
        .{ ".m type", "wrong # args: should be \".m type index\"" },
        .{ ".m invoke", "wrong # args: should be \".m invoke index\"" },
        .{ ".m post", "wrong # args: should be \".m post x y ?index?\"" },
        .{ ".m post a b", "expected integer but got \"a\"" },
        .{ ".m delete", "wrong # args: should be \".m delete first ?last?\"" },
        .{ ".m insert", "wrong # args: should be \".m insert index type ?-option value ...?\"" },
        .{ ".m activate", "wrong # args: should be \".m activate index\"" },
        .{ ".m xposition", "wrong # args: should be \".m xposition index\"" },
        .{ ".m entryconfigure", "wrong # args: should be \".m entryconfigure index ?-option value ...?\"" },
        .{ ".m index", "wrong # args: should be \".m index string\"" },
        .{ ".m entryconfigure 1 -state bogus", "bad state \"bogus\": must be active, normal, or disabled" },
        .{ ".m entryconfigure 1 -underline x", "expected integer but got \"x\"" },
        .{ ".m entryconfigure 1 -columnbreak x", "expected boolean value but got \"x\"" },
        .{ ".m entryconfigure 1 -compound x", "bad compound \"x\": must be bottom, center, left, none, right, or top" },
        .{ ".m entryconfigure 1 -bogus 1", "unknown option \"-bogus\"" },
        .{ ".m entryconfigure 2 -label x", "unknown option \"-label\"" },
        .{ ".m entryconfigure 1 -image bogus", "image \"bogus\" doesn't exist" },
        .{ ".m configure -type bogus", "bad type \"bogus\": must be normal, tearoff, or menubar" },
        .{ ".m configure -tearoff x", "expected boolean value but got \"x\"" },
        .{ ".m add command -label X -bogus 1", "unknown option \"-bogus\"" },
    };
    for (cases) |c| try expectError(&h, c[0], c[1]);
    try expectEval(&h, ".m index end", "6");
    try expectError(&h, "tk_popup", "wrong # args: should be \"tk_popup menu x y ?entry?\"");
    // With an entry, tk_popup makes it the active entry.
    try expectEval(&h, "menu .pp -tearoff 0; .pp add command -label a; .pp add command -label b; tk_popup .pp 10 10 1; update; list [.pp index active] [winfo ismapped .pp]", "1 1");
    try expectEval(&h, ".pp unpost; tk_popup .pp 10 10; update; .pp index active", "none");
}

test "menu: invoke sets the variables and gives the result of the command" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectEval(&h, ".m invoke 3; set Bold", "1");
    try expectEval(&h, ".m invoke 3; set Bold", "0");
    try expectEval(&h, ".m invoke 4; set r", "a");
    try expectEval(&h, ".m invoke 5; list $r $selectedButton", "a B");
    try expectEval(&h, ".m invoke 1", "open");
    try expectEval(&h, "set log", "open");
    try expectEval(&h, ".m add command -label D -command {error boom}; list [catch {.m invoke D} e] $e", "1 boom");
    try expectEval(&h, ".m entryconfigure 1 -state disabled; .m invoke 1; set log", "open");
    _ = try h.eval("menu .m3 -tearoff 0; .m3 add checkbutton -label C -variable cv -onvalue yes -offvalue no");
    try expectEval(&h, ".m3 invoke 0; set cv", "yes");
    try expectEval(&h, ".m3 invoke 0; set cv", "no");
}

test "menu: activate, insert, delete, and the tearoff entry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectEval(&h, ".m activate 1; list [.m index active] [.m entrycget active -state] [.m entrycget 3 -state]", "1 active normal");
    try expectEval(&h, ".m activate 2; .m index active", "none");
    try expectEval(&h, ".m activate 1; .m entryconfigure 1 -state normal; .m index active", "none");
    try expectEval(&h, ".m entryconfigure 1 -state disabled; .m activate 1; .m index active", "none");
    try expectEval(&h, ".m insert 1 command -label Ins; .m entrycget 1 -label", "Ins");
    try expectEval(&h, ".m delete 1; .m entrycget 1 -label", "Open");
    try expectEval(&h, ".m delete 99; .m delete none; .m delete 2 1; .m index end", "6");
    try expectEval(&h, ".m delete 0; .m type 0", "tearoff");
    try expectEval(&h, ".m configure -tearoff 0; list [.m type 0] [.m index end]", "command 5");
    try expectEval(&h, "menu .m3 -tearoff 0; .m3 index end", "none");
    try expectEval(&h, ".m3 add command; list [.m3 index end] [.m3 entrycget 0 -label]", "0 {}");
    try expectEval(&h, ".m clone .m2; list [.m2 index end] [winfo class .m2]", "5 Menu");
}

test "menu: <<MenuSelect>> goes to the bindings of the menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectEval(&h, "set log {}; bind .m <<MenuSelect>> {lappend ::log sel[%W index active]}; .m post 10 10; update; set log {}; .m activate 1; event generate .m <<MenuSelect>>; .m unpost; set log", "sel1");
}

test "menu: the native menus get the entries, the posts, and the events" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.native_menus = true;
    h.app.platform.native_menus = true;
    _ = try h.eval(setup);
    _ = try h.eval(".m.c add command -label Deep; set Bold 1; .m configure -postcommand {lappend ::log post}");
    try expectEval(&h, "set log {}; .m post 10 20 1; set log", "post");
    try t.expectEqualStrings(
        \\set 2 "More" [command Deep]
        \\set 1 [command Open Ctrl+O] [separator] [checkbutton Bold on] [radiobutton A] [radiobutton B] [cascade More ->2]
        \\post 0 1 10 20 0
        \\
    , h.head.menu_log.items);
    // The native index 2 is the Tk index 3: the check entry.
    h.head.menuEvent(h.win, 1, 2, .invoke);
    try h.update();
    try expectEval(&h, "set Bold", "0");
    _ = try h.eval("bind .m <<MenuSelect>> {lappend ::log sel[%W index active]}");
    h.head.menuAction(h.win, 1, 0, .select);
    try expectEval(&h, "set log", "post sel1");
    h.head.menu_log.clearRetainingCapacity();
    _ = try h.eval("tk_popup .m 5 6 Bold");
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "post 0 1 5 6 2") != null);
    h.head.menuEvent(h.win, 1, -1, .closed);
    try h.update();
    h.head.menu_log.clearRetainingCapacity();
    _ = try h.eval("menu .bar -tearoff 0; .bar add cascade -label Help -menu .bar.help; menu .bar.help -tearoff 0; toplevel .t -menu .bar");
    // The bar goes to the backend in the next frame, as Tk builds it at idle.
    try h.update();
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "\"Help\" role=help") != null);
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "bar 1 ") != null);
    h.head.menu_log.clearRetainingCapacity();
    _ = try h.eval(". configure -menu .bar");
    try h.update();
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "bar 0 ") != null);
    try expectEval(&h, ". cget -menu", ".bar");
    _ = try h.eval("destroy .m");
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "drop 1") != null);
}

test "menu: with native menus and no native bar, the bar is drawn and opens a native cascade" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.native_menus = true;
    h.app.platform.native_menus = true;
    // The table of Android: the native menus with no setMenuBar.
    var vt = h.app.platform.vtable.*;
    vt.setMenuBar = null;
    h.app.platform.vtable = &vt;
    try t.expect(h.app.platform.hasNativeMenus() and !h.app.platform.hasNativeMenuBar());
    _ = try h.eval("wm geometry . 400x300; menu .bar -tearoff 0; .bar add cascade -label File -menu .bar.file; menu .bar.file -tearoff 0 -postcommand {lappend ::log post}; .bar.file add command -label Quit -command {lappend ::log quit}; frame .f; pack .f -fill both -expand 1; set log {}");
    _ = try h.eval(". configure -menu .bar");
    try h.update();
    try t.expect(std.mem.indexOf(u8, h.head.menu_log.items, "bar ") == null);
    // The drawn bar is at the top of the window.
    try expectEval(&h, "expr {[winfo y .f] > 0}", "1");
    h.head.menu_log.clearRetainingCapacity();
    h.head.click(h.win, 12, 6);
    try h.update();
    try expectEval(&h, "set log", "post");
    const line = h.head.menu_log.items;
    try t.expect(std.mem.startsWith(u8, line, "set "));
    const at = std.mem.indexOf(u8, line, "post 0 ") orelse return error.TestUnexpectedResult;
    var parts = std.mem.tokenizeAny(u8, line[at..], " \n");
    _ = parts.next();
    _ = parts.next();
    const id = try std.fmt.parseInt(u32, parts.next().?, 10);
    // The cascade opens below its entry, at the left of the bar.
    _ = try std.fmt.parseInt(i32, parts.next().?, 10);
    const y = try std.fmt.parseInt(i32, parts.next().?, 10);
    var buf: [16]u8 = undefined;
    try expectEval(&h, "winfo y .f", try std.fmt.bufPrint(&buf, "{d}", .{y}));
    h.head.menuEvent(h.win, id, 0, .invoke);
    try h.update();
    try expectEval(&h, "set log", "post quit");
    try t.expect(h.app.menu_root == null);
}

test "menu: a drawn menu posts, follows the pointer, and invokes on a release" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; .m.c add command -label Deep -command {lappend ::log deep}; set log {}; bind .m <<MenuSelect>> {lappend ::log sel[%W index active]}");
    try h.update();
    _ = try h.eval(".m post 20 30");
    try h.update();
    // Entry 1 (Open) is below the tearoff entry.
    const y1 = try h.eval(".m yposition 1");
    const y = 30 + try std.fmt.parseInt(i32, y1, 10) + 4;
    h.head.pointerMove(h.win, 40, @floatFromInt(y));
    try h.update();
    try expectEval(&h, "list [.m index active] $log", "1 sel1");
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try expectEval(&h, "set log", "sel1 open");
    try t.expect(h.app.menu_root == null);
    try t.expect(h.app.grab.widget == null);
    // A press outside the menu unposts it.
    _ = try h.eval(".m post 20 30");
    h.head.click(h.win, 390, 290);
    try h.update();
    try t.expect(h.app.menu_root == null);
}

test "menu: the keys of a drawn menu move, open a cascade, and invoke" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; .m.c add command -label Deep -command {lappend ::log deep}; .m entryconfigure Bold -underline 0; set log {}");
    try h.update();
    _ = try h.eval(".m post 20 30");
    try h.update();
    try h.head.press(h.win, "Down");
    try h.update();
    try expectEval(&h, ".m index active", "1");
    try h.head.press(h.win, "Down");
    try h.update();
    // The separator is skipped.
    try expectEval(&h, ".m index active", "3");
    try h.head.press(h.win, "Up");
    try h.head.press(h.win, "Up");
    try h.update();
    // The wrap goes to the last entry, the cascade.
    try expectEval(&h, ".m index active", "6");
    try h.head.press(h.win, "Right");
    try h.update();
    try expectEval(&h, "list [.m.c index active] [winfo exists .m.c]", "0 1");
    try t.expect(h.app.menu_root != null);
    try h.head.press(h.win, "Left");
    try h.update();
    try expectEval(&h, ".m.c index active", "none");
    try h.head.press(h.win, "Right");
    try h.head.press(h.win, "Return");
    try h.update();
    try expectEval(&h, "set log", "deep");
    try t.expect(h.app.menu_root == null);
    _ = try h.eval(".m post 20 30");
    try h.head.press(h.win, "b");
    try h.update();
    try expectEval(&h, "set Bold", "1");
    _ = try h.eval(".m post 20 30");
    try h.head.press(h.win, "Escape");
    try h.update();
    try t.expect(h.app.menu_root == null);
}

test "menu: a drawn menu stays in the window and a cascade opens on its right" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; .m.c add command -label Deep");
    try h.update();
    _ = try h.eval(".m post 390 290");
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const m = h.app.find(".m").?;
    const r = md.rect(m);
    try t.expect(r.x + r.w <= 400 and r.y + r.h <= 300 and r.x >= 0 and r.y >= 0);
    _ = try h.eval(".m post 10 10; .m postcascade 6");
    const c = h.app.find(".m.c").?;
    const rc = md.rect(c);
    try t.expect(rc.x >= md.rect(m).x + md.rect(m).w - 4);
    _ = try h.eval(".m postcascade none");
    try t.expect(md.cascadeOf(m) == null);
    _ = try h.eval("destroy .m");
    try t.expect(h.app.menu_root == null);
}

test "menu: the tap that opens a cascade over its parent picks no entry of it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\menu .m -tearoff 0; menu .m.c -tearoff 0; set log {}
        \\.m add cascade -label "A cascade with a long name" -menu .m.c
        \\.m.c add command -label "The first entry of the cascade" -command {lappend log first}
        \\.m.c add command -label Second -command {lappend log second}
        \\wm geometry . 260x300; update; tk_popup .m 0 20
    );
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const c = h.app.find(".m.c").?;
    const tap = "ztk::inject . touch down 1 130 32; ztk::inject . touch up 1 130 32";
    _ = try h.eval(tap);
    try h.update();
    try t.expect(md.cascadeOf(h.app.find(".m").?) == c);
    const r = md.rect(c);
    try t.expect(r.x < 130 and r.x + r.w > 130 and r.y < 32);
    try t.expectEqualStrings("", try h.eval("set log"));
    // The next tap is of an entry that the person saw.
    _ = try h.eval(tap);
    try t.expectEqualStrings("first", try h.eval("set log"));

    // A finger that stays for a while presses only when it lifts.
    _ = try h.eval("set log {}; tk_popup .m 0 20; update; ztk::inject . touch down 1 130 32; after 300; update; ztk::inject . touch up 1 130 32");
    try t.expect(md.cascadeOf(h.app.find(".m").?) == c);
    try t.expectEqualStrings("", try h.eval("set log"));
}

test "menu: a drawn menu fades in" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; update; .m post 20 30");
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const m = h.app.find(".m").?;
    h.head.advance(75);
    try h.update();
    const mid = md.openness(@import("../widgets/menu.zig").data(m), h.app.platform.nowUs());
    try t.expect(mid > 0.3 and mid < 0.99);
    h.head.advance(400);
    try h.update();
    try t.expectEqual(@as(f32, 1), md.openness(@import("../widgets/menu.zig").data(m), h.app.platform.nowUs()));
}

const bar_setup =
    \\wm geometry . 400x300
    \\menu .bar -tearoff 0
    \\. configure -menu .bar
    \\foreach {m l} {file File edit Edit help Help} {
    \\    .bar add cascade -label $l -menu .bar.$m -underline 0
    \\    menu .bar.$m -tearoff 0
    \\    .bar.$m add command -label ${l}1 -command [list lappend ::log ${l}1]
    \\}
    \\frame .f; pack .f -fill both -expand 1
    \\set log {}
;

test "menu: a drawn menu bar is a row above the content" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(bar_setup);
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const bar = h.app.find(".bar").?;
    const bh = md.barHeight(bar);
    try t.expect(bh > 10);
    const f = h.app.find(".f").?;
    try t.expectEqual(bh, f.geom.y);
    try t.expectEqual(@as(i32, 300) - bh, f.geom.h);
    // A press on the second entry opens its cascade below it.
    h.head.pointerMove(h.win, @floatFromInt(md.barX(bar, 1) + 4), 5);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expect(h.app.menu_root == bar);
    const edit = h.app.find(".bar.edit").?;
    try t.expect(md.cascadeOf(bar) == edit);
    try t.expectEqual(bh, md.rect(edit).y);
    // Motion to the first entry moves the open cascade.
    h.head.pointerMove(h.win, @floatFromInt(md.barX(bar, 0) + 4), 5);
    try h.update();
    try t.expect(md.cascadeOf(bar) == h.app.find(".bar.file").?);
    // A release on an entry of the cascade invokes it.
    const r = md.rect(h.app.find(".bar.file").?);
    h.head.pointerMove(h.win, @floatFromInt(r.x + 10), @floatFromInt(r.y + 10));
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try expectEval(&h, "set log", "File1");
    try t.expect(h.app.menu_root == null);
}

test "menu: F10, Alt with a letter, and the arrows move on the menu bar" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(bar_setup);
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const bar = h.app.find(".bar").?;
    _ = try h.eval("focus .f; event generate . <Key-F10>");
    try t.expect(md.cascadeOf(bar) == h.app.find(".bar.file").?);
    try h.head.press(h.win, "Right");
    try h.update();
    try t.expect(md.cascadeOf(bar) == h.app.find(".bar.edit").?);
    try h.head.press(h.win, "Left");
    try h.head.press(h.win, "Left");
    try h.update();
    // The wrap goes to the last entry.
    try t.expect(md.cascadeOf(bar) == h.app.find(".bar.help").?);
    try h.head.press(h.win, "Return");
    try h.update();
    try expectEval(&h, "set log", "Help1");
    try t.expect(h.app.menu_root == null);
    _ = try h.eval("event generate . <Alt-KeyPress-e>");
    try t.expect(md.cascadeOf(bar) == h.app.find(".bar.edit").?);
    try h.head.press(h.win, "Escape");
    try h.update();
    try t.expect(h.app.menu_root == null);
    try t.expect(h.app.grab.widget == null);
}

test "menu: menubutton and ttk::menubutton have the options of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menubutton .mb; ttk::menubutton .tb");
    try expectEval(&h, "lmap c [.mb configure] {lindex $c 0}", "-activebackground -activeforeground -anchor -background -bd -bg -bitmap -borderwidth -cursor -direction -disabledforeground -fg -font -foreground -height -highlightbackground -highlightcolor -highlightthickness -image -indicatoron -justify -menu -padx -pady -relief -compound -state -takefocus -text -textvariable -underline -width -wraplength");
    try expectEval(&h, "lmap c [.tb configure] {lindex $c 0}", "-menu -direction -takefocus -text -textvariable -underline -width -image -compound -padding -state -cursor -style -class");
    try expectEval(&h, "list [winfo class .mb] [winfo class .tb] [.mb cget -direction] [.tb cget -direction]", "Menubutton TMenubutton below below");
    try expectError(&h, ".mb configure -direction up", "bad direction \"up\": must be above, below, flush, left, or right");
}

test "menu: a menubutton posts its menu below and a drag to an entry invokes it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\menubutton .mb -text Pick -menu .mb.m
        \\menu .mb.m -tearoff 0
        \\.mb.m add command -label One -command {lappend ::log one}
        \\.mb.m add command -label Two -command {lappend ::log two}
        \\ttk::menubutton .tb -text Up -menu .mb.m -direction above
        \\place .mb -x 20 -y 20
        \\place .tb -x 20 -y 250
        \\set log {}
    );
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const mb = h.app.find(".mb").?;
    const m = h.app.find(".mb.m").?;
    h.head.pointerMove(h.win, 25, 25);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    try t.expect(h.app.menu_root == m);
    try t.expect(h.app.menu_button == mb);
    const r = md.rect(m);
    try t.expect(r.y >= mb.geom.y + mb.geom.h);
    // The drag goes to the second entry, and the release invokes it.
    const y2 = r.y + @import("../widgets/menu.zig").yOf(m, 1) + 4;
    h.head.pointerMove(h.win, @floatFromInt(r.x + 10), @floatFromInt(y2));
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try expectEval(&h, "set log", "two");
    try t.expect(h.app.menu_root == null and h.app.menu_button == null);
    // The ttk button posts above, and space posts with the first entry active.
    _ = try h.eval("focus .tb; event generate .tb <Key-space>");
    const tb = h.app.find(".tb").?;
    try t.expect(md.rect(m).y + md.rect(m).h <= tb.geom.y);
    try expectEval(&h, ".mb.m index active", "0");
    try h.head.press(h.win, "Return");
    try h.update();
    try expectEval(&h, "set log", "two one");
}

test "menu: a closed menu fades out and a timer removes it" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; update; .m post 20 30");
    h.head.advance(400);
    try h.update();
    _ = try h.eval(".m unpost");
    try t.expect(h.app.menu_root == null);
    try t.expectEqual(@as(usize, 1), h.app.menu_fade.n);
    h.head.advance(75);
    try h.update();
    try t.expectEqual(@as(usize, 1), h.app.menu_fade.n);
    h.head.advance(400);
    try h.update();
    try t.expectEqual(@as(usize, 0), h.app.menu_fade.n);
    // A new post during a fade removes the fade at once.
    _ = try h.eval(".m post 20 30; .m unpost; .m post 20 30");
    try t.expectEqual(@as(usize, 0), h.app.menu_fade.n);
    _ = try h.eval(".m unpost; destroy .m");
    try t.expectEqual(@as(usize, 0), h.app.menu_fade.n);
}

test "menu: the highlight eases from one entry to the next" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; update; .m post 20 30");
    h.head.advance(400);
    try h.update();
    try h.head.press(h.win, "Down");
    try h.update();
    h.head.advance(400);
    try h.update();
    const m = h.app.find(".m").?;
    const d = @import("../widgets/menu.zig").data(m);
    try h.head.press(h.win, "Down");
    try h.update();
    try t.expect(d.hl_us != 0);
    try t.expectEqual(@import("../widgets/menu.zig").yOf(m, 1), d.hl_from);
    try expectEval(&h, ".m index active", "3");
}

test "menu: a posted menu and its cascade open in popup windows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; .m.c add command -label Deep");
    try h.update();
    const before = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(before);
    _ = try h.eval(".m post 20 30");
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const ps = &h.app.menu_pops;
    try t.expectEqual(@as(usize, 1), ps.n);
    const pw = ps.live[0].win;
    try t.expect(h.head.popupOf(pw).?.parent == h.win);
    const m = h.app.find(".m").?;
    const r = md.rect(m);
    try t.expectEqual(@as(i32, 20), r.x);
    try t.expectEqual(@as(i32, 30), r.y);
    // The window of "." has no part of the menu, and the popup has the box.
    try t.expectEqualSlices(u8, before, h.head.image(h.win).?.pixels);
    const img = h.head.image(pw).?;
    const s = pw.scale;
    const cx: usize = @intFromFloat(@as(f32, @floatFromInt(r.x - pw.pos.x + 10)) * s);
    const cy: usize = @intFromFloat(@as(f32, @floatFromInt(r.y - pw.pos.y + 10)) * s);
    try t.expectEqual(@as(u8, 255), img.pixels[(cy * img.width + cx) * 4 + 3]);
    try t.expectEqual(@as(u8, 0), img.pixels[3]);
    _ = try h.eval(".m postcascade 6");
    try h.update();
    try t.expectEqual(@as(usize, 2), ps.n);
    try t.expect(h.head.popupOf(ps.live[1].win).?.parent == pw);
    const rc = md.rect(h.app.find(".m.c").?);
    try t.expect(rc.x >= r.x + r.w - 4);
    try t.expectEqual(r.y + @import("../widgets/menu.zig").yOf(m, 6), rc.y + @import("../paint.zig").insets(&h.app.find(".m.c").?.style).top);
    _ = try h.eval(".m postcascade none");
    try h.update();
    try t.expectEqual(@as(usize, 1), ps.n);
    _ = try h.eval(".m unpost");
    try h.update();
    try t.expectEqual(@as(usize, 0), ps.n);
}

test "menu: the events of a popup window go to its menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; set log {}");
    try h.update();
    _ = try h.eval(".m post 20 30");
    try h.update();
    const pw = h.app.menu_pops.live[0].win;
    const r = @import("../widgets/menudraw.zig").rect(h.app.find(".m").?);
    const y1 = try std.fmt.parseInt(i32, try h.eval(".m yposition 1"), 10);
    // The point is in the coordinates of the popup.
    h.head.pointerMove(pw, @floatFromInt(r.x - pw.pos.x + 20), @floatFromInt(r.y - pw.pos.y + y1 + 4));
    try h.update();
    try expectEval(&h, ".m index active", "1");
    h.head.pointerButton(pw, 1, true);
    h.head.pointerButton(pw, 1, false);
    try h.update();
    try expectEval(&h, "set log", "open");
    try t.expect(h.app.menu_root == null);
    try t.expectEqual(@as(usize, 0), h.app.menu_pops.n);
    // A popup that the system dismissed unposts the chain.
    _ = try h.eval(".m post 20 30");
    try h.update();
    h.head.close(h.app.menu_pops.live[0].win);
    try h.update();
    try t.expect(h.app.menu_root == null);
    try t.expectEqual(@as(usize, 0), h.app.menu_pops.n);
}

// A popup gave the events of the mouse to its menu, and dropped those of a
// finger. So a tap on an entry did nothing on Wayland.
test "menu: a tap in the popup of a menu picks the entry under the finger" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300");
    try h.update();
    _ = try h.eval(".m post 20 30");
    try h.update();
    const pw = h.app.menu_pops.live[0].win;
    const r = @import("../widgets/menudraw.zig").rect(h.app.find(".m").?);
    const y1 = try std.fmt.parseInt(i32, try h.eval(".m yposition 1"), 10);
    const x: f32 = @floatFromInt(r.x - pw.pos.x + 20);
    const y: f32 = @floatFromInt(r.y - pw.pos.y + y1 + 4);
    h.head.touch(pw, 0, .began, x, y);
    h.head.touch(pw, 0, .ended, x, y);
    try h.update();
    try expectEval(&h, "set log", "open");
    try t.expect(h.app.menu_root == null);
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
}

// The down and the up of a tap can come in one batch. When the menu closes at
// the down, the up is for a window that is gone, or for the picture that fades.
test "menu: a menu that closes at the down of a finger lets the next tap work" {
    for ([_]bool{ false, true }) |fades| for ([_]bool{ false, true }) |late| {
        var h: Harness = undefined;
        if (fades) try h.initAnimated() else try h.init();
        defer h.deinit();
        _ = try h.eval(setup);
        _ = try h.eval("wm geometry . 400x300; set log {}; button .hit -command {lappend log hit}; place .hit -x 200 -y 200 -width 100 -height 50");
        _ = try h.eval("bind all <<TouchBegan>> {.m unpost}; .m post 20 30");
        h.head.advance(400);
        try h.update();
        const pw = h.app.menu_pops.live[0].win;
        h.head.touch(pw, 0, .began, 30, 30);
        if (late and fades) {
            try h.update();
            h.head.advance(20);
        }
        h.head.touch(pw, 0, .ended, 30, 30);
        try h.update();
        try t.expect(h.app.menu_root == null);
        try t.expectEqual(.none, h.app.dispatch.gesture.mode);
        h.head.touch(h.win, 1, .began, 250, 225);
        h.head.touch(h.win, 1, .ended, 250, 225);
        try h.update();
        try expectEval(&h, "set log", "hit");
    };
}

test "menu: a menu bar cascade opens in a popup below its entry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(bar_setup);
    try h.update();
    const md = @import("../widgets/menudraw.zig");
    const bar = h.app.find(".bar").?;
    h.head.click(h.win, @floatFromInt(md.barX(bar, 1) + 4), 5);
    try h.update();
    try t.expectEqual(@as(usize, 1), h.app.menu_pops.n);
    try t.expect(h.head.popupOf(h.app.menu_pops.live[0].win).?.parent == h.win);
    const r = md.rect(h.app.find(".bar.edit").?);
    try t.expectEqual(md.barX(bar, 1), r.x);
    try t.expectEqual(md.barHeight(bar), r.y);
}

test "menu: the popups of a closed menu fade out and then go away" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; update; .m post 20 30");
    h.head.advance(400);
    try h.update();
    _ = try h.eval(".m unpost");
    try h.update();
    try t.expectEqual(@as(usize, 0), h.app.menu_pops.n);
    try t.expectEqual(@as(usize, 1), h.app.menu_pops.ng);
    h.head.advance(400);
    try h.update();
    try t.expectEqual(@as(usize, 0), h.app.menu_pops.ng);
}

test "menu: ztk::snapshot shows a posted menu over its window, at the end of its fade" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300; update");
    _ = try h.eval(".m post 20 30");
    h.head.advance(400);
    try h.update();
    const box = @import("../widgets/menupop.zig").boxOf(h.app, h.app.find(".m").?).?;
    var buf: [128]u8 = undefined;
    // A pixel of the box in the window, before and after the post.
    const x = box.x + @divTrunc(box.w, 2);
    const y = box.y + @divTrunc(box.h, 2);
    const get = try std.fmt.bufPrint(&buf, "image create photo s1 -data [ztk::snapshot .]; s1 get {d} {d}", .{ x, y });
    const with = try h.app.gpa.dupe(u8, try h.eval(get));
    defer h.app.gpa.free(with);
    // The picture of the menu is its box.
    try expectEval(&h, "image create photo s2 -data [ztk::snapshot .m]; list [image width s2] [image height s2]", try std.fmt.bufPrint(&buf, "{d} {d}", .{ box.w, box.h }));
    _ = try h.eval(".m unpost");
    h.head.advance(400);
    try h.update();
    const get2 = try std.fmt.bufPrint(&buf, "image create photo s3 -data [ztk::snapshot .]; s3 get {d} {d}", .{ x, y });
    try t.expect(!std.mem.eql(u8, with, try h.eval(get2)));
}

test "menu: a popup extends past the window when the screen has room" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 400x300");
    try h.update();
    h.head.screen = .{ .x = -100, .y = -100, .w = 1000, .h = 1000 };
    _ = try h.eval(".m post 390 290");
    try h.update();
    const r = @import("../widgets/menudraw.zig").rect(h.app.find(".m").?);
    try t.expectEqual(@as(i32, 390), r.x);
    try t.expectEqual(@as(i32, 290), r.y);
}

/// True when the image of the popup of the menu has a pixel of the color `rgb`.
fn popupHas(h: *Harness, rgb: [3]u8) bool {
    const img = h.head.image(h.app.menu_pops.live[0].win).?;
    var i: usize = 0;
    while (i + 3 < img.pixels.len) : (i += 4) {
        if (img.pixels[i] == rgb[0] and img.pixels[i + 1] == rgb[1] and img.pixels[i + 2] == rgb[2] and img.pixels[i + 3] == 255) return true;
    }
    return false;
}

test "menu: the text color of the entries follows the highlight in its move" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Menu::item { color: #000000; }
        \\  Menu::item-active { color: #0000ff; background-color: #ff0000; }
        \\}
        \\wm geometry . 400x300
        \\menu .m -tearoff 0
        \\.m add command -label HHHHHH
        \\.m add command -label HHHHHH
        \\.m add command -label HHHHHH
        \\update; .m post 20 30
    );
    h.head.advance(400);
    try h.update();
    _ = try h.eval("ztk::inject . key Down; update");
    h.head.advance(400);
    try h.update();
    try expectEval(&h, ".m index active", "0");
    try t.expect(popupHas(&h, .{ 0, 0, 255 }));
    // In the move to the next entry, no text has the full active color.
    _ = try h.eval("ztk::inject . key Down; update");
    h.head.advance(30);
    try h.update();
    try expectEval(&h, ".m index active", "1");
    try t.expect(!popupHas(&h, .{ 0, 0, 255 }));
    // At the end of the move, the text of the active entry has the active color.
    h.head.advance(400);
    try h.update();
    try t.expect(popupHas(&h, .{ 0, 0, 255 }));
}

test "menu: with native lists, a combobox posts a native menu of its values" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.native_menus = true;
    h.app.platform.native_menus = true;
    h.app.platform.native_lists = true;
    try t.expect(h.app.platform.hasNativeLists());
    _ = try h.eval("wm geometry . 400x300; ttk::combobox .c -state readonly -values {Apples Pears Plums} -postcommand {lappend ::log post}; .c current 1; pack .c -fill x; set log {}; bind .c <<ComboboxSelected>> {lappend ::log [.c get]}");
    try h.update();
    h.head.menu_log.clearRetainingCapacity();
    h.head.click(h.win, 200, 8);
    try h.update();
    try expectEval(&h, "set log", "post");
    const line = h.head.menu_log.items;
    // A radio entry for each value, with the current value selected.
    try t.expect(std.mem.indexOf(u8, line, "[radiobutton Apples] [radiobutton Pears on] [radiobutton Plums]") != null);
    const at = std.mem.indexOf(u8, line, "post 0 ") orelse return error.TestUnexpectedResult;
    var parts = std.mem.tokenizeAny(u8, line[at..], " \n");
    _ = parts.next();
    _ = parts.next();
    const id = try std.fmt.parseInt(u32, parts.next().?, 10);
    // The menu opens below the combobox.
    _ = try std.fmt.parseInt(i32, parts.next().?, 10);
    const y = try std.fmt.parseInt(i32, parts.next().?, 10);
    var buf: [16]u8 = undefined;
    try expectEval(&h, "winfo height .c", try std.fmt.bufPrint(&buf, "{d}", .{y}));
    // The drawn list stays closed.
    try t.expect(h.app.popdown.widget == null);
    h.head.menuEvent(h.win, id, 2, .invoke);
    try h.update();
    try expectEval(&h, "list $log [.c get] [.c current]", "{post Plums} Plums 2");
}

test "menu: winfo reqwidth gives the size of the drawn menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menu .m -tearoff 0; .m add command -label Open; .m add command -label {Save as}; update");
    try t.expectEqualStrings("1 1", try h.eval("list [expr {[winfo reqwidth .m] >= 80}] [expr {[winfo reqheight .m] > 20}]"));
}

test "menu: winfo ismapped and viewable follow post and unpost, as in Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menu .m -tearoff 0; .m add command -label Open; update");
    try t.expectEqualStrings("0 0", try h.eval("list [winfo ismapped .m] [winfo viewable .m]"));
    _ = try h.eval(".m post 20 20; update");
    try t.expectEqualStrings("1 1", try h.eval("list [winfo ismapped .m] [winfo viewable .m]"));
    _ = try h.eval(".m unpost; update");
    try t.expectEqualStrings("0 0", try h.eval("list [winfo ismapped .m] [winfo viewable .m]"));
}

test "menu: clones share add, delete, entryconfigure, and options, and leave at destroy" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The values are the ones of Tk 8.6.16.
    _ = try h.eval("menu .m -tearoff 0; .m clone .c");
    try expectEval(&h, ".m add command -label a; list [.m index end] [.c index end]", "0 0");
    try expectEval(&h, ".c add command -label b; list [.m index end] [.c index end]", "1 1");
    try expectEval(&h, ".m insert 1 command -label x; list [.m index end] [.c index end]", "2 2");
    try expectEval(&h, ".m entryconfigure 1 -label Z; .c entrycget 1 -label", "Z");
    try expectEval(&h, ".m delete 1; list [.m index end] [.c index end]", "1 1");
    try expectEval(&h, ".m configure -background red; .c cget -background", "red");
    try expectEval(&h, ".m clone .d; .c clone .e; .e add command; list [.m index end] [.d index end] [.e index end]", "2 2 2");
    try expectEval(&h, "bindtags .e", ".e .m Menu all");
    // A destroyed clone leaves the list of its master.
    _ = try h.eval("destroy .c; menu .c -tearoff 0");
    try expectEval(&h, ".m add command -label q; list [.m index end] [.c index end]", "3 none");
    try expectEval(&h, "destroy .m; list [winfo exists .c] [winfo exists .d] [winfo exists .e]", "1 0 0");
    // A menubar clone has no tearoff entry.
    _ = try h.eval("menu .t; .t clone .b menubar; .t add command -label a");
    try expectEval(&h, "list [.t index end] [.b index end]", "1 0");
    try expectEval(&h, ".t insert 1 command -label k; list [.t entrycget 1 -label] [.b entrycget 0 -label]", "k k");
}

test "menu: configure on a group of 10 menus runs one time for each menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menu .m -tearoff 0; for {set i 0} {$i < 9} {incr i} {.m clone .c$i}");
    try expectEval(&h, ".c4 configure -background red; list [.m cget -background] [.c0 cget -background] [.c8 cget -background]", "red red red");
    try expectError(&h, ".m configure -background red -bogus 1", "unknown option \"-bogus\"");
}

test "menu: the entry ids, the index of no entry, and the defaults of Tk 9.1 in Tcl 9.1 mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The expected texts are from wish 9.1.0 (menu.test, 41.x).
    try expectEval(&h, "menu .m; list [.m cget -tearoff] [.m index end]", "0 {}");
    try expectEval(&h, "list [.m add command e002 -label 1] [.m add command -label 2] [.m insert 0 command -label 3]", "e002 e001 e003");
    try expectEval(&h, "list [.m index e001] [.m id 0] [.m entrycget e002 -label]", "2 e003 1");
    try expectEval(&h, ".m clone .m2; .m2 index e002", "1");
    try expectEval(&h, ".m delete e003; .m id 0", "e002");
    try expectEval(&h, ".m entryconfigure 0 -underline end; .m cget -activerelief", "raised");
    try expectError(&h, ".m add command e001 -label x", "entry \"e001\" already exists");
    try expectError(&h, ".m entryconfigure 0 -underline 3p", "bad index \"3p\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"");
    try expectError(&h, ".m foo", "bad option \"foo\": must be activate, add, cget, clone, configure, delete, entrycget, entryconfigure, id, index, insert, invoke, post, postcascade, type, unpost, xposition, or yposition");
}

test "menu: a cascade of a clone to a menu above it is refused, not cloned without end" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // From menuDraw-16.8 of Tk 9.1.0, and wish 9.1.0.
    try expectEval(&h, "menu .mbar; menu .mbar.edit; .mbar.edit add cascade -label C -menu .foo; .mbar add cascade -label D -menu .mbar.edit; . configure -menu .mbar; update; winfo exists .#mbar.#mbar#edit", "1");
    try expectError(&h, ".#mbar.#mbar#edit entryconfigure last -menu .mbar", "cannot add recursive cascade menu \".mbar\"");
}

fn labels(h: *Harness, path: []const u8) ![]const u8 {
    var buf: [300]u8 = undefined;
    return h.eval(try std.fmt.bufPrint(&buf, "set o {{}}; for {{set i [{0s} cget -tearoff]}} {{$i <= [{0s} index last]}} {{incr i}} {{lappend o [{0s} entrycget $i -label]}}; set o", .{path}));
}

test "menu: insert past the end adds the entry last, and an index of no entry is an error (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        // The places of wish 8.6.16 and 9.1.0.
        const cases = [_][3][]const u8{
            .{ "0", "99", "a b X" }, .{ "0", "2", "a b X" }, .{ "0", "3", "a b X" }, .{ "0", "1", "a X b" }, .{ "0", "1 ", "a X b" }, .{ "0", "last", "a b X" },
            .{ "1", "99", "a b X" }, .{ "1", "0", "X a b" }, .{ "1", "1", "X a b" }, .{ "1", "2", "a X b" },
        };
        var buf: [200]u8 = undefined;
        const nines = [_][3][]const u8{
            .{ "0", "end-0", "a b X" }, .{ "0", "end-1", "a X b" }, .{ "0", "end-2", "X a b" }, .{ "1", "end-1", "a X b" }, .{ "0", " 1", "a X b" }, .{ "0", "+1", "a X b" },
        };
        for (cases ++ nines, 0..) |c, k| {
            if (k >= cases.len and !nine) {
                // A number after a space or a sign is no index in 8.6.
                _ = try h.eval("menu .m -tearoff 0; .m add command -label a");
                try expectError(&h, try std.fmt.bufPrint(&buf, ".m insert {{{s}}} command -label X", .{c[1]}), try std.fmt.bufPrint(buf[100..], "bad menu entry index \"{s}\"", .{c[1]}));
                _ = try h.eval("destroy .m");
                continue;
            }
            _ = try h.eval(try std.fmt.bufPrint(&buf, "menu .m -tearoff {s}; .m add command -label a; .m add command -label b; .m insert {{{s}}} command -label X", .{ c[0], c[1] }));
            t.expectEqualStrings(c[2], try labels(&h, ".m")) catch |e| {
                std.debug.print("tearoff {s} index {s}\n", .{ c[0], c[1] });
                return e;
            };
            _ = try h.eval("destroy .m");
        }
        _ = try h.eval("menu .m -tearoff 0; .m insert 99 command -label a");
        for ([_][]const u8{ "none", "active", "", "@9999" }) |x| {
            var want: [100]u8 = undefined;
            const head = if (nine) "bad menu entry index" else "bad index";
            try expectError(&h, try std.fmt.bufPrint(&buf, ".m insert {{{s}}} command -label X", .{x}), try std.fmt.bufPrint(&want, "{s} \"{s}\"", .{ head, x }));
        }
        try t.expectEqualStrings("a", try labels(&h, ".m"));
    }
}

test "menu: the open submenu follows its entry, and closes with it (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\menu .m -tearoff 0; menu .m.s -tearoff 0; .m.s add command -label s
        \\foreach l {d c e} {.m add cascade -label $l}; .m entryconfigure 1 -menu .m.s
        \\proc open i {.m post 20 20; update; .m postcascade $i; update; winfo ismapped .m.s}
        \\proc ? {} {update; list [winfo ismapped .m.s] [winfo ismapped .m]}
    );
    // The steps of wish.
    try expectEval(&h, "open 1", "1");
    try expectEval(&h, ".m delete 0; ?", "1 1");
    try expectEval(&h, ".m unpost; ?", "0 0");
    try expectEval(&h, "open 0", "1");
    try expectEval(&h, ".m insert 0 command -label new; ?", "1 1");
    try expectEval(&h, ".m unpost; ?", "0 0");
    try expectEval(&h, "open 1", "1");
    try expectEval(&h, ".m delete 1; ?", "0 1");
    try expectEval(&h, ".m unpost; ?", "0 0");
}

test "menu: entryconfigure with a bad pair changes nothing (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menu .m -tearoff 0; .m add command -label x -command old");
    const bad = [_][2][]const u8{
        .{ "-underline zz", "expected integer but got \"zz\"" },
        .{ "-state bad", "bad state \"bad\": must be active, normal, or disabled" },
        .{ "-nosuch 1", "unknown option \"-nosuch\"" },
        .{ "-foreground nocolor", "unknown color name \"nocolor\"" },
        .{ "-foreground", "value for \"-foreground\" missing" },
    };
    var buf: [200]u8 = undefined;
    for (bad) |c| {
        try expectError(&h, try std.fmt.bufPrint(&buf, ".m entryconfigure 0 -label y -command new -state active {s}", .{c[0]}), c[1]);
        try expectEval(&h, "list [.m entrycget 0 -label] [.m entrycget 0 -command] [.m index active]", "x old none");
    }
}

test "menu: a radio entry and entryconfigure set an unset variable (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        // The values of wish 8.6.16 and 9.1.0.
        _ = try h.eval("menu .m -tearoff 0; .m add radiobutton -label r1 -variable r; .m add checkbutton -label c1 -variable c1");
        try expectEval(&h, "list $r $c1", "{} 0");
        try expectEval(&h, ".m entryconfigure 1 -offvalue zz -variable q; set q", "zz");
        try expectEval(&h, ".m entryconfigure 0 -variable r9; list [info exists r9] $r9", "1 {}");
        try expectEval(&h, "unset q; .m entryconfigure 1 -label other; set q", "zz");
        try expectEval(&h, "set k 5; .m entryconfigure 1 -variable k; set k", "5");
        try expectEval(&h, ".m add radiobutton -label R; list $selectedButton", "{}");
        try expectEval(&h, "unset k; info exists k", "0");
        // An error of a trace does not end the subcommand, and a trace can
        // delete the entry or the menu.
        _ = try h.eval("trace add variable t1 write {error boom; list}");
        try expectEval(&h, ".m entryconfigure 1 -variable t1; .m add radiobutton -label z -variable t1; .m index end", "3");
        _ = try h.eval("trace add variable t2 write {.m delete 0 end; list}; .m entryconfigure 1 -variable t2");
        _ = try h.eval(".m add checkbutton -label a; trace add variable t3 write {destroy .m; list}; .m entryconfigure 0 -variable t3");
        try expectEval(&h, "winfo exists .m", "0");
    }
}

test "menu: at 9.1 a cascade that leads back to its menu is an error (#2503)" {
    {
        // wish 8.6 takes each of them.
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try expectEval(&h, "menu .a -tearoff 0; menu .b -tearoff 0; .a add cascade -menu .b; .b add cascade -menu .a; .a add cascade -menu .a; .a index end", "1");
    }
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("foreach m {.a .b .c .d} {menu $m}; .a add cascade -menu .b; .b add cascade -menu .c; .d add cascade -menu .late");
    try expectError(&h, ".c add cascade -menu .a", "cannot add recursive cascade menu \".a\"");
    try expectError(&h, ".c insert 0 cascade -menu .b", "cannot add recursive cascade menu \".b\"");
    try expectError(&h, ".c add cascade -label x -menu .c", "cannot add recursive cascade menu \".c\"");
    try expectEval(&h, "set errorCode", "TK MENU RECURSION");
    try expectEval(&h, ".c index end", "");
    // A menu that comes later, and a clone.
    try expectError(&h, "menu .late; .late add cascade -menu .d", "cannot add recursive cascade menu \".d\"");
    try expectError(&h, ".a clone .k; .c add cascade -menu .k", "cannot add recursive cascade menu \".k\"");
    _ = try h.eval(".c add cascade -label old; .c add command -label ok");
    try expectError(&h, ".c entryconfigure 0 -label new -menu .a", "cannot add recursive cascade menu \".a\"");
    try expectEval(&h, "list [.c entrycget 0 -label] [.c entrycget 0 -menu]", "old {}");
    // Two entries with the same menu are no cycle.
    try expectEval(&h, ".a add cascade -menu .c; .a index end", "1");
}

test "menu: an index with a space or a sign (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval(
            \\menu .m -tearoff 0; foreach l {a b c} {.m add command -label $l}
            \\proc e {i} {
            \\    set bad "bad menu entry index \"$i\""
            \\    set o [list [catch {.m index $i} m] [expr {$m eq $bad ? "bad" : $m}]]
            \\    if {[catch {.m insert $i command -label X} m]} {lappend o [expr {$m eq $bad ? "bad" : $m}]} else {
            \\        foreach k {0 1 2 3} {if {[.m entrycget $k -label] eq "X"} {lappend o at$k; .m delete $k; break}}
            \\    }
            \\    return $o
            \\}
        );
        // Each index with the results of wish 8.6.16 and of wish 9.1.0:
        // `index`, and the place of `insert`.
        const cases = [_][3][]const u8{
            .{ "{ end}", "1 bad bad", "1 bad bad" },
            .{ "{end }", "1 bad bad", "1 bad bad" },
            .{ "{ end-1}", "1 bad bad", "1 bad bad" },
            .{ "{end-1 }", "1 bad bad", "0 1 at2" },
            .{ "{ 1}", "1 bad bad", "0 1 at1" },
            .{ "{1 }", "0 1 at1", "0 1 at1" },
            .{ "\"1\\t\"", "0 1 at1", "0 1 at1" },
            .{ "{ 1+1}", "1 bad bad", "0 2 at2" },
            .{ "{ }", "1 bad bad", "1 bad bad" },
            .{ "\"\\t\"", "1 bad bad", "1 bad bad" },
            .{ "-0", "1 bad bad", "0 0 at0" },
            .{ "+0", "1 bad bad", "0 0 at0" },
            .{ "-1", "1 bad bad", "1 bad bad" },
            .{ "-99999999999999999999", "1 bad bad", "1 bad bad" },
            .{ "{ -1}", "1 bad bad", "0 {} bad" },
        };
        var buf: [100]u8 = undefined;
        for (cases) |c| try expectEval(&h, try std.fmt.bufPrint(&buf, "e {s}", .{c[0]}), if (nine) c[2] else c[1]);
        // A minus sign can start a label pattern.
        try expectEval(&h, ".m add command -label -1; .m index -1", "3");
    }
}

test "menu: insert at the active entry leaves no active entry (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        const none = if (nine) "" else "none";
        _ = try h.eval("proc i {at} {destroy .m; menu .m -tearoff 0; foreach l {a b c} {.m add command -label $l}; .m activate 1; .m insert $at command -label X; .m index active}");
        try expectEval(&h, "i active", none);
        try expectEval(&h, "i 1", none);
        try expectEval(&h, "i 2", "1");
        // The entry stays active. The index of wish names the entry before
        // it (docs/differences.md).
        try expectEval(&h, "i 0", "2");
        try expectEval(&h, ".m entrycget active -label", "b");
    }
}

test "menu: winfo gives the place of a posted menu, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300+100+80");
    _ = try h.eval(setup);
    _ = try h.eval(".m configure -tearoff 0; .m.c add command -label Deep; update");
    try expectEval(&h, "list [winfo rootx .m] [winfo rooty .m] [winfo geometry .m]", "0 0 1x1+0+0");
    // The post is at a point of the screen, and the window is at 100,80.
    _ = try h.eval(".m post 150 120; update");
    try expectEval(&h, "list [winfo rootx .m] [winfo rooty .m] [winfo x .m] [winfo y .m]", "150 120 150 120");
    try expectEval(&h, "expr {[winfo width .m] == [winfo reqwidth .m] && [winfo height .m] == [winfo reqheight .m]}", "1");
    try expectEval(&h, "string equal [winfo geometry .m] [winfo width .m]x[winfo height .m]+150+120", "1");
    try expectEval(&h, "list [winfo containing 155 125] [winfo containing 149 120]", ".m .");
    // The cascade is over the right edge of its parent, and its place is its own.
    _ = try h.eval(".m postcascade end; update");
    try expectEval(&h, "expr {[winfo rootx .m.c] > 150 && [winfo rooty .m.c] > 120}", "1");
    try expectEval(&h, "winfo containing [expr {[winfo rootx .m.c] + 1}] [expr {[winfo rooty .m.c] + 1}]", ".m.c");
    // A click at the place that winfo gives takes the entry.
    _ = try h.eval("set log {}; set x [expr {[winfo rootx .m] - 100 + 20}]; set y [expr {[winfo rooty .m] - 80 + [.m yposition 0] + 8}]");
    _ = try h.eval("ztk::inject . motion $x $y; ztk::inject . press 1 $x $y; ztk::inject . release 1 $x $y; update");
    try expectEval(&h, "set log", "open");
    // After the unpost it keeps its last box, and it covers nothing.
    try expectEval(&h, "list [winfo ismapped .m] [winfo rootx .m] [winfo rooty .m] [expr {[winfo rootx .m.c] > 150}]", "0 150 120 1");
    try expectEval(&h, "winfo containing 155 125", ".");
}

test "menu: winfo keeps the place of a menu that did not fit at its point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval("wm geometry . 200x200+100+80; update; .m post 5000 5000; update; set open [winfo geometry .m]");
    try expectEval(&h, "expr {[winfo rootx .m] < 5000 && [winfo rooty .m] < 5000}", "1");
    // The fade of the menu takes its popup window away.
    try expectEval(&h, ".m unpost; string equal $open [winfo geometry .m]", "1");
}

test "menu: with two toplevels, a click takes the entry under the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200+100+80; toplevel .t; wm geometry .t 200x200+420+330
        \\set log {}
        \\foreach m {.m .t.m} {
        \\    menu $m -tearoff 0
        \\    foreach e {one two three} { $m add command -label $e -command [list lappend log $m $e] }
        \\}
        \\update
        \\proc click {m top} {
        \\    set win [winfo toplevel $m]
        \\    $m post [expr {[winfo rootx $top] + 10}] [expr {[winfo rooty $top] + 10}]; update
        \\    set x [expr {[winfo rootx $m] - [winfo rootx $win] + 10}]
        \\    set y [expr {[winfo rooty $m] - [winfo rooty $win] + [$m yposition 1] + 8}]
        \\    ztk::inject $win motion $x $y; ztk::inject $win press 1 $x $y; ztk::inject $win release 1 $x $y; update
        \\}
    );
    // Each menu over each window.
    try expectEval(&h, "foreach m {.m .t.m} { foreach top {. .t} { click $m $top } }; set log", ".m two .m two .t.m two .t.m two");
    // The same place in the other window is not on the menu: no entry lights
    // up, and a click there closes the menu and runs nothing.
    try expectEval(&h, "set log {}; .m post 110 90; update; set y [expr {10 + [.m yposition 1] + 8}]; ztk::inject .t motion 20 $y; .m index active", "none");
    try expectEval(&h, "ztk::inject .t press 1 20 $y; ztk::inject .t release 1 20 $y; update; list $log [winfo ismapped .m]", "{} 0");
}

test "menu: an event that a grab takes from another toplevel has the place of the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200+100+80; toplevel .t; wm geometry .t 200x200+420+330
        \\frame .f -width 200 -height 200; pack .f; update
        \\set log {}; bind .f <Motion> {lappend log %x %y %X %Y}; grab .f
        \\ztk::inject .t motion 20 48
    );
    try expectEval(&h, "set log", "340 298 440 378");
    try expectEval(&h, "winfo pointerxy .", "440 378");
}

test "menu: a click picks the entry under the pointer when the window is not at 0,0" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300+100+80");
    _ = try h.eval(setup);
    _ = try h.eval(".m configure -tearoff 0; set log {}; update; .m post 150 120; update");
    const y: i32 = 40 + try std.fmt.parseInt(i32, try h.eval(".m yposition 0"), 10) + 8;
    h.head.pointerMove(h.win, 70, @floatFromInt(y));
    try h.update();
    try expectEval(&h, ".m index active", "0");
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try expectEval(&h, "set log", "open");
    // A click on the menu bar opens the menu under the pointer.
    _ = try h.eval("menu .bar -tearoff 0; .bar add cascade -label A -menu .m; .bar add cascade -label B -menu .m2; menu .m2 -tearoff 0; .m2 add command -label Two; . configure -menu .bar; update");
    const bar = h.app.find(".bar").?;
    h.head.click(h.win, @floatFromInt(@import("../widgets/menudraw.zig").barX(bar, 1) + 4), 5);
    try h.update();
    try expectEval(&h, "list [winfo ismapped .m] [winfo ismapped .m2]", "0 1");
}

test "menu: an item that a proc adds leaves its global variable (#2555)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\menu .m; set wrap 1; set color red; set size 12; set opt(grid) 1
        \\proc build {} {
        \\    # A variable of the proc with the name is another one.
        \\    set local 7
        \\    .m add checkbutton -variable wrap
        \\    .m add checkbutton -variable opt(grid)
        \\    .m add radiobutton -variable color -value red
        \\    .m add checkbutton -variable local -offvalue off
        \\    tk_optionMenu .size size 10 12 14
        \\    set local
        \\}
    );
    try expectEval(&h, "build", "7");
    try expectEval(&h, "list $wrap $opt(grid) $color $size $local", "1 1 red 12 off");
}
