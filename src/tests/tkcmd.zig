//! Tests of the command `tk` (`src/library/tk.tcl` and `cmdTk` of
//! `src/wm.zig`): the namespace ensemble, a subcommand that a script adds
//! to its map, and the messages and error codes of `wish` 8.6.16.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("{s}: {}\n", .{ c[0], e });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

test "tk: an ensemble whose map a script extends, as tkchat does for Tk 8.6" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "namespace ensemble exists ::tk", "1" },
        .{ "lrange [namespace ensemble configure ::tk -map] 0 15", "appname ::tk::appname busy ::tk::busy caret ::tk::caret inactive ::tk::inactive scaling ::tk::scaling useinputmethods ::tk::useinputmethods windowingsystem ::tk::windowingsystem fontchooser ::tk::fontchooser" },
        .{ "tk appname app; list [tk appn] [::tk::appname]", "app app" },
        // The code of tkchat 1.600 (bin/tkchat_compat86.tcl).
        .{
            \\namespace eval ::compat86 {proc noop {args} {return}}
            \\namespace ensemble configure ::tk -map [dict merge \
            \\    [namespace ensemble configure ::tk -map] \
            \\    [dict create systray ::compat86::noop sysnotify ::compat86::noop]]
            \\list [tk systray create -image x] [tk sysnotify Title Message]
            ,
            "{} {}",
        },
    });
}

test "tk: the messages and the error codes of wish 8.6.16" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc err {s} {catch {uplevel #0 $s} m o; list $m [dict get $o -errorcode]}; frame .f");
    try expectEvals(&h, &.{
        .{ "err tk", "{wrong # args: should be \"tk subcommand ?arg ...?\"} {TCL WRONGARGS}" },
        .{ "err {tk bogus}", "{unknown or ambiguous subcommand \"bogus\": must be appdata, appname, busy, caret, fontchooser, inactive, insets, scaling, touchscreen, useinputmethods, or windowingsystem} {TCL LOOKUP SUBCOMMAND bogus}" },
        .{ "err {tk appname a b}", "{wrong # args: should be \"tk appname ?newName?\"} {TCL WRONGARGS}" },
        .{ "err {tk caret}", "{wrong # args: should be \"tk caret window ?-x x? ?-y y? ?-height height?\"} {TCL WRONGARGS}" },
        .{ "err {tk caret .nope}", "{bad window path name \".nope\"} {TK LOOKUP WINDOW .nope}" },
        .{ "err {tk caret . -bogus 1}", "{bad caret option \"-bogus\": must be -x, -y, or -height} {TCL LOOKUP INDEX {caret option} -bogus}" },
        .{ "err {tk caret . -x z}", "{expected integer but got \"z\"} {TCL VALUE INTEGER}" },
        .{ "tk caret . -x 5 -y 6; tk caret .", "-height 0 -x 5 -y 6" },
        .{ "err {tk scaling a b c}", "{wrong # args: should be \"tk scaling ?-displayof window? ?factor?\"} {TCL WRONGARGS}" },
        .{ "expr {[tk scaling -displayof .] == [tk scaling]}", "1" },
        .{ "err {tk busy}", "{wrong # args: should be \"tk busy options ?arg arg ...?\"} {TCL WRONGARGS}" },
        .{ "err {tk busy bogus .}", "{bad option \"bogus\": must be cget, configure, current, forget, hold, or status} {TCL LOOKUP INDEX option bogus}" },
        .{ "err {tk busy hold .nope}", "{bad window path name \".nope\"} {TK LOOKUP WINDOW .nope}" },
        .{ "err {tk busy forget .f}", "{can't find busy window \".f\"} {TK LOOKUP BUSY .f}" },
        .{ "tk busy .f; list [tk busy status .f] [tk busy status .nope] [tk busy current] [tk busy cget .f -cursor]", "1 0 .f watch" },
        .{ "tk busy configure .f -cursor hand2; tk busy configure .f", "{-cursor cursor Cursor watch hand2}" },
        .{ "err {tk busy cget .f -bogus}", "{unknown option \"-bogus\"} {TK LOOKUP OPTION -bogus}" },
        .{ "tk busy forget .f; tk busy current", "" },
        .{ "tk fontchooser configure -font", "TkDefaultFont" },
        .{ "err {tk fontchooser configure -parent .nope}", "{bad window path name \".nope\"} {TK LOOKUP WINDOW .nope}" },
        .{ "err {tk fontchooser bogus}", "{unknown or ambiguous subcommand \"bogus\": must be configure, hide, or show} {TCL LOOKUP SUBCOMMAND bogus}" },
        .{ "err {tk useinputmethods maybe}", "{expected boolean value but got \"maybe\"} {TCL VALUE NUMBER}" },
        .{ "err {tk inactive bogus}", "{bad option \"bogus\": must be reset} {TCL LOOKUP INDEX option bogus}" },
        .{ "err {tk inactive a b c}", "{wrong # args: should be \"tk inactive ?-displayof window? ?reset?\"} {TCL WRONGARGS}" },
    });
}

test "tk systray, tk sysnotify, and wm iconbadge of Tk 9 on the tray and the taskbar" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set tk_version", "9.1" },
        .{ "image create photo ic -width 16 -height 16; tk systray exists", "0" },
        .{ "tk systray create -image ic -text hello -button1 {set ::b 1} -button3 {set ::b 3}; tk systray exists", "1" },
        .{ "tk systray configure", "-image ic -text hello -button1 {set ::b 1} -button3 {set ::b 3}" },
        .{ "ztk::tray names", "tray1" },
    });
    try t.expectEqualStrings("hello", h.head.tray(1).?.tooltip.items);
    h.head.trayAction(h.win, 1, .click);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set ::b"));
    h.head.trayAction(h.win, 1, .menu);
    try h.update();
    try t.expectEqualStrings("3", try h.eval("set ::b"));
    _ = try h.eval("tk systray configure -text bye");
    try t.expectEqualStrings("bye", h.head.tray(1).?.tooltip.items);
    _ = try h.eval("proc err {s} {catch {uplevel #0 $s} m o; list $m [dict get $o -errorcode]}");
    try expectEvals(&h, &.{
        .{ "err {tk systray create -image ic}", "{only one system tray icon is supported for each interpreter} {TK SYSTRAY EXISTS}" },
        .{ "err {tk systray configure -bogus 1}", "{bad option \"-bogus\": must be -button1, -button3, -image, or -text} {TCL LOOKUP INDEX option -bogus}" },
        .{ "tk systray destroy; list [tk systray exists] [ztk::tray names]", "0 {}" },
        .{ "err {tk systray create -text x}", "{wrong # args: should be \"tk systray create -image image ?-text text? ?-button1 callback? ?-button3 callback?\"} {TCL WRONGARGS}" },
        .{ "tk sysnotify Title Message", "" },
        .{ "err {tk sysnotify Title}", "{wrong # args: should be \"tk sysnotify title message\"} {TCL WRONGARGS}" },
        .{ "wm iconbadge . 3; ztk::taskbar badge", "3" },
        .{ "wm iconbadge . {}; ztk::taskbar badge", "0" },
        .{ "err {wm iconbadge . x}", "{badge must be a positive integer, \"!\", or an empty string, not \"x\"} NONE" },
    });
    const attentions = h.head.attentions;
    _ = try h.eval("wm iconbadge . !");
    try t.expectEqual(attentions + 1, h.head.attentions);
}

test "tk systray and wm iconbadge are absent with Tcl 8.6, as in wish 8.6.16" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set tk_version", "8.6" },
        .{ "catch {tk systray exists} m; set m", "unknown or ambiguous subcommand \"systray\": must be appdata, appname, busy, caret, fontchooser, inactive, insets, scaling, touchscreen, useinputmethods, or windowingsystem" },
        .{ "catch {wm iconbadge . 1} m; string match {bad option \"iconbadge\"*} $m", "1" },
    });
}
