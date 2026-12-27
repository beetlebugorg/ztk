//! Regression tests of the fourth review of the code. Each test runs the
//! exact input of its finding where a script can give it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const Watchdog = @import("../testing.zig").Watchdog;
const t = std.testing;

// After the enter traces, Tcl 8.6 looks the command up again by its name:
// here the name is the widget command of .w, which runs with no crash and
// makes no .x.
test "r4 class: an enter trace that puts a widget command under the class name" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .w; namespace ensemble create -command ::en -map {f frame}; trace add execution frame enter {apply {{a b} {rename frame {}; rename .w frame}}}; catch {en f .x} e");
    try t.expectEqualStrings("0 Frame", try h.eval("list [winfo exists .x] [winfo class .w]"));
}

// A command that an enter trace deletes fails as "invalid command name",
// as in Tcl 8.6, and makes no widget.
test "r4 class: an enter trace that deletes each class command" {
    for ([_][]const u8{ "frame", "label", "button", "entry" }) |class| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        var buf: [320]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "namespace ensemble create -command ::en -map {{f {s}}}; trace add execution {s} enter {{apply {{{{a b}} {{rename {s} {{}}}}}}}}; catch {{en f .x}} e; set l {{{s} .y}}", .{ class, class, class, class }));
        try t.expect(h.app.find(".x") == null);
        try t.expect(std.mem.startsWith(u8, try h.eval("set e"), "invalid command name"));
    }
}

test "r4 class: a wrong call names its own class" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("wrong # args: should be \"button pathName ?-option value ...?\"", try h.evalError("button"));
    try t.expectEqualStrings("wrong # args: should be \"entry pathName ?-option value ...?\"", try h.evalError("entry"));
}

test "r4 compact: a trace on an element link stops the compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("set n 0; array set a {k 1}; upvar #0 a(k) e; trace add variable e write {apply {{x y z} {incr ::n}}}");
    try t.expect(!h.app.maybeCompact());
    _ = try h.eval("set e 3");
    try t.expectEqualStrings("1", try h.eval("set n"));
}

test "r4 compact: a link to a variable of a widget still compacts" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const label = @import("../widgets/label.zig");
    h.app.compact_threshold = 0;
    _ = try h.eval("set x 1; upvar #0 x y; label .l -textvariable x");
    try t.expect(h.app.maybeCompact());
    _ = try h.eval("set x 2");
    try t.expectEqualStrings("2", label.text(h.app.find(".l").?));
}

test "r4 trace: a renamed trace command does not stop a new wait or a text variable" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const label = @import("../widgets/label.zig");
    _ = try h.eval("rename trace x; proc trace {args} {error replaced}; label .l -textvariable v; set v 5; after 0 {set ::w 1}; vwait ::w");
    try t.expectEqualStrings("5", label.text(h.app.find(".l").?));
    _ = try h.eval("destroy .l; update");
    try t.expectEqualStrings("", try h.eval("x info variable v"));
}

test "r4 text: cget of -text follows the text variable, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set v hi; label .l -textvariable v -text x; button .b -textvariable v");
    try t.expectEqualStrings("hi", try h.eval(".l cget -text"));
    _ = try h.eval("set v two");
    try t.expectEqualStrings("two", try h.eval(".l cget -text"));
    try t.expectEqualStrings("two", try h.eval(".b cget -text"));
    _ = try h.eval(".l configure -textvariable {}");
    try t.expectEqualStrings("x", try h.eval(".l cget -text"));
}

test "r4 style: a failed allocation in each step of a style compute" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Frame { font-family: Inter, sans-serif; background: linear-gradient(90deg, red, blue) }}; frame .f");
    const w = h.app.find(".f").?;
    const saved = h.app.styles.gpa;
    defer h.app.styles.gpa = saved;
    var index: usize = 0;
    while (index < 200) : (index += 1) {
        var failing = t.FailingAllocator.init(saved, .{ .fail_index = index });
        h.app.styles.gpa = failing.allocator();
        h.app.styles.clearCache();
        _ = h.app.styles.compute(w, null, null, h.app.env);
        h.app.styles.gpa = saved;
    }
}

test "send: an unknown option is an error at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("tk appname sendtest");
    // send-8.4 of send.test of Tk 9.1.
    try t.expectEqualStrings("1 {bad option \"-gorp\": must be -async, -displayof, or --}", try h.eval("list [catch {send -gorp foo bar baz} m] $m"));
    try t.expectEqualStrings("0 3", try h.eval("list [catch {send -- sendtest expr 1 + 2} m] $m"));
}

test "send: send and winfo interps stay with win32, where wish has no send (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; tk appname sendtest");
    try t.expectEqualStrings("1", try h.eval("expr {\"sendtest\" in [winfo interps]}"));
    try t.expectEqualStrings("3", try h.eval("send sendtest expr 1 + 2"));
}

test "send: a script runs in the application of the caller, with the results of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\tk appname sendtest
        \\proc t {script} { set r [list [catch $script m] $m $::errorCode]; set ::errorCode NONE; return $r }
        \\set errorCode NONE
    );
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "t {send}", "1 {wrong # args: should be \"send ?-option value ...? interpName arg ?arg ...?\"} {TCL WRONGARGS}" },
        .{ "t {send sendtest}", "1 {wrong # args: should be \"send ?-option value ...? interpName arg ?arg ...?\"} {TCL WRONGARGS}" },
        .{ "t {send sendtest set x 5}", "0 5 NONE" },
        .{ "t {send sendtest {expr {1 + 2}}}", "0 3 NONE" },
        .{ "t {send sendtest expr 1 + 2}", "0 3 NONE" },
        .{ "t {send -async sendtest set y 7}", "0 7 NONE" },
        .{ "t {send -displayof . sendtest set z 1}", "0 1 NONE" },
        .{ "t {send -displayof .nope sendtest set z 1}", "1 {bad window path name \".nope\"} {TK LOOKUP WINDOW .nope}" },
        .{ "t {send -- sendtest set z 2}", "0 2 NONE" },
        .{ "t {send -bogus sendtest set z 2}", "1 {no application named \"-bogus\"} {TK LOOKUP APPLICATION -bogus}" },
        .{ "t {send nosuchapp set z 2}", "1 {no application named \"nosuchapp\"} {TK LOOKUP APPLICATION nosuchapp}" },
        .{ "t {send sendtest error boom}", "1 boom NONE" },
        .{ "t {send sendtest {error boom info CODE}}", "1 boom CODE" },
        .{ "t {send -async sendtest error boom}", "1 boom NONE" },
        .{ "t {send sendtest {return -code 3 x}}", "2 x NONE" },
        .{ "t {send sendtest break}", "3 {} NONE" },
        .{ "t {proc p {} {send sendtest {set local 1; info level}}; p}", "0 0 NONE" },
        .{ "t {send sendtest {list a {b c}} d}", "0 {a {b c} d} NONE" },
        .{ "t {send -async}", "1 {wrong # args: should be \"send ?-option value ...? interpName arg ?arg ...?\"} {TCL WRONGARGS}" },
        .{ "t {send -a sendtest set q 1}", "0 1 NONE" },
        .{ "t {send -d . sendtest set q 2}", "0 2 NONE" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
    try t.expectEqualStrings("5 7 2", try h.eval("list $x $y $z"));
}

test "tk is a namespace ensemble: a script adds a subcommand to its map (#1066)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("1", try h.eval("namespace ensemble exists ::tk"));
    try t.expectEqualStrings("on", try h.eval("proc noop args {return on}; namespace ensemble configure ::tk -map [dict merge [namespace ensemble configure ::tk -map] [dict create systray ::noop sysnotify ::noop]]; tk systray create"));
    try t.expectEqualStrings("1 {unknown or ambiguous subcommand \"nope\": must be appname, busy, caret, fontchooser, inactive, scaling, sysnotify, systray, useinputmethods, or windowingsystem}", try h.eval("list [catch {tk nope} e] $e"));
}

test "tk attribtable keeps attributes for each window, and the delete of a window or the table removes them (ztk#2418)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The library adds the subcommands of Tk 9 at the start in 9.1 mode.
    const lib = @embedFile("../library/tk.tcl");
    const start = std.mem.indexOf(u8, lib, "# `tk systray` and `tk sysnotify` of Tk 9").?;
    const end = std.mem.indexOfPos(u8, lib, start, "\n}\n").?;
    _ = try h.eval(lib[start .. end + 3]);
    try t.expectEqualStrings("::ns::tb", try h.eval("namespace eval ns {tk attribtable tb}"));
    try t.expectEqualStrings("::tb", try h.eval("tk attribtable tb"));
    _ = try h.eval("frame .f; frame .g; tb set .f a 1 b 2; tb set .f a 3; tb set .g c 4");
    try t.expectEqualStrings("a 3 b 2", try h.eval("tb get .f"));
    try t.expectEqualStrings("3 {} dflt", try h.eval("list [tb get .f a] [tb get .f z] [tb get .f z dflt]"));
    try t.expectEqualStrings("1 0 0", try h.eval("list [tb exists .f] [tb exists .f z] [tb exists .nope]"));
    try t.expectEqualStrings(".f .g", try h.eval("tb pathnames"));
    // An abbreviation of a subcommand works, as with Tcl_GetIndexFromObj.
    try t.expectEqualStrings("a b", try h.eval("tb na .f"));
    try t.expectEqualStrings("ambiguous subcommand \"\": must be set, get, unset, clear, exists, names, or pathnames", try h.eval("catch {tb {} .f} e; set e"));
    try t.expectEqualStrings("bad subcommand \"x\": must be set, get, unset, clear, exists, names, or pathnames", try h.eval("catch {tb x .f} e; set e"));
    _ = try h.eval("destroy .g; frame .g");
    try t.expectEqualStrings(".f", try h.eval("tb pathnames"));
    _ = try h.eval("tb unset .f a b");
    try t.expectEqualStrings("{} 0", try h.eval("list [tb pathnames] [tb exists .f]"));
    // A new table of the same name starts empty.
    _ = try h.eval("tb set .f a 1; tk attribtable tb");
    try t.expectEqualStrings("", try h.eval("tb pathnames"));
    _ = try h.eval("tb set .f a 1; rename tb {}");
    try t.expectEqualStrings("0", try h.eval("llength [info commands tb]"));
}

test "tk::pkgconfig of Tk 9.1 gives its keys, and Tk 8.6 has none (ztk#2418)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("", try h.eval("info commands ::tk::pkgconfig"));
    try h.it.setTclVersion(.v9_1);
    const lib = @embedFile("../library/tk.tcl");
    const start = std.mem.indexOf(u8, lib, "# `tk systray` and `tk sysnotify` of Tk 9").?;
    const end = std.mem.indexOfPos(u8, lib, start, "\n}\n").?;
    _ = try h.eval(lib[start .. end + 3]);
    try t.expectEqualStrings("13 ztk {}", try h.eval("list [llength [tk::pkgconfig list]] [tk::pkgconfig get fontsystem] [tk::pkgconfig g libdir,runtime]"));
    try t.expectEqualStrings("{key not known} {TCL LOOKUP CONFIG nope}", try h.eval("catch {tk::pkgconfig get nope} m o; list $m [dict get $o -errorcode]"));
    try t.expectEqualStrings("wrong # args: should be \"::tk::pkgconfig get key\"", try h.eval("catch {tk::pkgconfig get} m; set m"));
}

test "tk::ScaleNum and ::tk::scalingPct of the Tk 9 library (ztk#1064)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk 8.6 has no such helpers; the library of Tk 9.1 has them.
    try t.expectEqualStrings("", try h.eval("info commands ::tk::ScaleNum"));
    try h.it.setTclVersion(.v9_1);
    // The block of the helpers in src/library/tk.tcl, again in 9.1 mode.
    const lib = @embedFile("../library/tk.tcl");
    const a = std.mem.indexOf(u8, lib, "# The scaling helpers").?;
    const b = std.mem.indexOfPos(u8, lib, a, "\n}\n").?;
    _ = try h.eval(lib[a .. b + 3]);
    // At the default scaling, 100 percent and the number unchanged: ztk
    // applies the scale of the screen itself.
    try t.expectEqualStrings("100 20 100", try h.eval("list $::tk::scalingPct [tk::ScaleNum 20] [tk::ScalingPct]"));
    // At 200 percent, as in Tk.
    try t.expectEqualStrings("200 40", try h.eval("tk scaling [expr {2 * 96.0 / 72}]; list [tk::ScalingPct] [tk::ScaleNum 20]"));
    try t.expectEqualStrings("125 24", try h.eval("tk scaling 1.6; list [tk::ScalingPct] [tk::ScaleNum 20]"));
}

test "wm iconbadge with --windowingsystem x11 needs the photo of base_icon, as in Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // tk.tcl made the namespace at the start of a run of Tk 9.1.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; namespace eval ::tk::icons {}");
    // wm-iconbadge-1.2 to 1.5 of wm.test of Tk 9.1.
    try t.expectEqualStrings("window \".f\" isn't a top-level window", try h.evalError("frame .f; set ::tk::icons::base_icon(.f) icon; wm iconbadge .f icon"));
    try t.expectEqualStrings("::tk::icons::base_icon(.) must be set on X11", try h.evalError("wm iconbadge . !"));
    try t.expectEqualStrings("can't use \"book\" as iconphoto: not a photo image", try h.evalError("set ::tk::icons::base_icon(.) book; wm iconbadge . 27"));
    try t.expectEqualStrings("can't use \"illegal\" as icon badge", try h.evalError("image create photo book -width 4 -height 4; wm iconbadge . illegal"));
    _ = try h.eval("wm iconbadge . 3");
}

/// The last notification that a test showed, as `title|body`.
const Shown = struct {
    buf: [8192]u8 = undefined,
    len: usize = 0,
    ok: bool = true,

    fn show(ctx: ?*anyopaque, note: *const ztcl.notify.Note) bool {
        const s: *Shown = @ptrCast(@alignCast(ctx.?));
        s.len = (std.fmt.bufPrint(&s.buf, "{s}|{s}", .{ note.title, note.body }) catch return false).len;
        return s.ok;
    }

    fn text(s: *const Shown) []const u8 {
        return s.buf[0..s.len];
    }
};

test "tk systray, tk sysnotify, and wm iconbadge of Tk 9 (ztk#1065)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk 8.6 has none of them.
    try t.expectEqualStrings("1", try h.eval("catch {tk systray exists}"));
    try t.expectEqualStrings("1", try h.eval("catch {wm iconbadge . 1}"));
    try h.it.setTclVersion(.v9_1);
    const lib = @embedFile("../library/tk.tcl");
    const a = std.mem.indexOf(u8, lib, "# `tk systray` and `tk sysnotify` of Tk 9").?;
    const b = std.mem.indexOfPos(u8, lib, a, "\n}\n").?;
    _ = try h.eval(lib[a .. b + 3]);
    _ = try h.eval("image create photo book -width 16 -height 16");
    try t.expectEqualStrings("0", try h.eval("tk systray exists"));
    try t.expectEqualStrings("missing required option \"-image\"", try h.eval("catch {tk systray create -text x} e; set e"));
    try t.expectEqualStrings("unknown option \"-foo\": must be -image, -text, -button1 or -button3", try h.eval("catch {tk systray create -image book -foo 1} e; set e"));
    // The icon goes to the tray of the system, and a click runs its script.
    _ = try h.eval("tk systray create -image book -text hi -button1 {lappend ::hits one} -button3 {lappend ::hits three}");
    try t.expectEqualStrings("hi", h.head.tray(1).?.tooltip.items);
    try t.expectEqual(@as(u32, 16), h.head.tray(1).?.width);
    // `double` is the middle button of Linux, and a second click of macOS.
    for ([_][2][]const u8{
        .{ "set ::ztk::priv::windowingsystem x11; set ::hits {}", "one three" },
        .{ "set ::ztk::priv::windowingsystem aqua; set ::hits {}", "one one three" },
    }) |system| {
        _ = try h.eval(system[0]);
        for ([_]@import("../base/event.zig").TrayAction{ .click, .double, .menu }) |act| h.head.trayAction(h.win, 1, act);
        try h.update();
        try t.expectEqualStrings(system[1], try h.eval("set ::hits"));
    }
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
    _ = try h.eval("tk systray configure -button1 {} -button3 {}");
    try t.expectEqualStrings("1 hi", try h.eval("list [tk systray exists] [tk systray configure -text]"));
    try t.expectEqualStrings("-image book -text new -button1 {} -button3 {}", try h.eval("tk systray configure -text new; tk systray configure"));
    try t.expectEqualStrings("new", h.head.tray(1).?.tooltip.items);
    try t.expectEqualStrings("only one system tray icon supported per interpeter", try h.eval("catch {tk systray create -image book} e; set e"));
    _ = try h.eval("tk systray destroy");
    try t.expect(h.head.tray(1) == null);
    try t.expectEqualStrings("systray not created", try h.eval("catch {tk systray destroy} e; set e"));
    // On Windows a notification needs the tray icon, as in wish 9.1.
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("must create a system tray icon with the \"tk systray\" command first", try h.eval("catch {tk sysnotify Title Message} e; set e"));
    _ = try h.eval("tk systray create -image book; tk sysnotify Title Message; tk systray destroy");
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("", try h.eval("tk sysnotify Title Message"));
    // With the capability, the notification shows: a title is a must of
    // the system, and a long message is cut. A refusal is no error.
    var got: Shown = .{};
    h.it.hosts.notify = .{ .ctx = &got, .show = Shown.show };
    try h.it.allow(@backingInt(ztcl.interp.Capability.notify));
    _ = try h.eval("tk sysnotify Done {The file is saved.}");
    try t.expectEqualStrings("Done|The file is saved.", got.text());
    _ = try h.eval("tk appname backup; tk sysnotify {} x");
    try t.expectEqualStrings("backup|x", got.text());
    _ = try h.eval("tk sysnotify Done [string repeat x 9000]");
    try t.expectEqual(@as(usize, 5 + 1024), got.text().len);
    got.ok = false;
    try t.expectEqualStrings("", try h.eval("tk sysnotify Done x"));
    // A variable that is set asks for the base icon of `wm iconbadge`.
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
    // The badge goes to the taskbar state of ztk::taskbar.
    _ = try h.eval("wm iconbadge . 7");
    try t.expectEqual(@as(u32, 7), h.head.taskbar.badge);
    _ = try h.eval("wm iconbadge . {}");
    try t.expectEqual(@as(u32, 0), h.head.taskbar.badge);
    try t.expectEqualStrings("can't use \"0\" as icon badge", try h.eval("catch {wm iconbadge . 0} e; set e"));
    try t.expectEqualStrings("", try h.eval("wm iconbadge . !"));
}

test "tk_library has the console of ztk, which a script makes as wish does (ztk#1063)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The capabilities that the ztk program turns on by default.
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setHost(&h.it);
    try t.expectEqualStrings("//zipfs:/lib/tk 1", try h.eval("list $tk_library [file readable [file join $tk_library console.tcl]]"));
    // The pattern of tkchat 1.600: a new interp with Tk, consoleinterp in
    // it, and console.tcl of tk_library.
    _ = try h.eval(
        \\set c [interp create]
        \\load {} Tk $c
        \\$c eval [list set tk_library $tk_library]
        \\proc ConsoleRun {sub script} {uplevel #0 $script}
        \\interp alias $c consoleinterp {} ConsoleRun
        \\proc console {sub args} {
        \\    switch -- $sub {
        \\        eval {$::c eval [lindex $args 0]}
        \\        title {$::c eval [list wm title . {*}$args]}
        \\    }
        \\}
        \\$c eval {source [file join $tk_library console.tcl]}
        \\console eval {bind .console <Map> {set ::mapped 1}}
        \\set x 41
        \\$c eval {.console insert end {incr x}; ::tk::ConsoleInvoke}
        \\$c eval {::tk::ConsoleOutput stdout "out\n"}
        \\$c eval {.console insert end {expr 1/0}; ::tk::ConsoleInvoke}
    );
    try t.expectEqualStrings("withdrawn Console 42", try h.eval("list [$c eval {wm state .}] [console title] $x"));
    try t.expectEqualStrings("% incr x\n42\nout\n% expr 1/0\ndivide by zero\n% ", try h.eval("$c eval {.console get 1.0 end-1c}"));
    try t.expectEqualStrings("5.0 6.0", try h.eval("$c eval {.console tag ranges stderr}"));
}

test "wm: the messages of transient, iconify, minsize, and maxsize at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk 8.6 keeps its own texts.
    try t.expectEqualStrings("wrong # args: should be \"wm transient window ?master?\"", try h.evalError("wm transient . a b"));
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError("wm minsize . x 1"));
    try h.it.setTclVersion(.v9_1);
    // wm-transient-1.1, 1.7, wm-minsize-1.4, and wm-maxsize-1.5 of wm.test of Tk 9.1.
    try t.expectEqualStrings("wrong # args: should be \"wm transient window ?window?\"", try h.evalError("wm transient . a b"));
    try t.expectEqualStrings("expected screen distance but got \"x\"", try h.evalError("wm minsize . x 1"));
    try t.expectEqualStrings("expected screen distance but got \"bogus\"", try h.evalError("wm maxsize . 1 bogus"));
    _ = try h.eval("toplevel .top; toplevel .t2; wm transient .t2 .top");
    try t.expectEqualStrings("can't set \".t2\" as container: would cause management loop", try h.evalError("wm transient .top .t2"));
}

test "font: the messages of actual and metrics at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("wrong # args: should be \"font metrics font ?-displayof window? ?option?\"", try h.evalError("font metrics"));
    try t.expectEqualStrings("bad metric \"abc\": must be -ascent, -descent, -linespace, or -fixed", try h.evalError("font metrics {Courier 12} abc"));
    try h.it.setTclVersion(.v9_1);
    // font-4.2, 10.3, and 10.5 of font.test of Tk 9.1.
    try t.expectEqualStrings("wrong # args: should be \"font actual font ?-displayof window? ?-option? ?--? ?char?\"", try h.evalError("font actual"));
    try t.expectEqualStrings("wrong # args: should be \"font metrics font ?-displayof window? ?-option?\"", try h.evalError("font metrics"));
    try t.expectEqualStrings("bad metric \"abc\": must be -ascent, -descent, -fixed, or -linespace", try h.evalError("font metrics {Courier 12} abc"));
}

test "menu: a bad -state of an entry lists the states in the order of Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("menu .m1; .m1 add command -label foo");
    try t.expectEqualStrings("bad state \"foo\": must be active, normal, or disabled", try h.evalError(".m1 entryconfigure 1 -state foo"));
    try h.it.setTclVersion(.v9_1);
    // menuDraw-6.6 of menuDraw.test of Tk 9.1.
    try t.expectEqualStrings("bad state \"foo\": must be active, disabled, or normal", try h.evalError(".m1 entryconfigure 1 -state foo"));
    _ = try h.eval(".m1 entryconfigure 1 -state disabled");
    try t.expectEqualStrings("disabled", try h.eval(".m1 entrycget 1 -state"));
}

test "menu: a cascade to its own menu fails at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // menuDraw-16.7 of menuDraw.test of Tk 9.1.
    // wish 9.1.0 gives the error at `add`, before a post.
    try t.expectEqualStrings("cannot add recursive cascade menu \".m1\"", try h.evalError("menu .m1; .m1 add cascade -label test -menu .m1"));
}

test "the messages of Tk 9.1 for a bitmap mask, a scale variable, a missing image, and a combobox index (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("can't have mask without bitmap", try h.evalError("image create bitmap i0 -maskdata {#define m_width 1\n#define m_height 1\nstatic char m_bits[] = {0x01};}"));
    try t.expectEqualStrings("Incorrect index x", try h.evalError("ttk::combobox .c0 -values {a b}; .c0 current x"));
    try h.it.setTclVersion(.v9_1);
    // imageBmap-3.4, scale-15.3, image-1.1 of ttk/image.test, and
    // combobox-2.6 and 2.7 of the Tk 9.1 suite.
    try t.expectEqualStrings("cannot have a mask without a bitmap", try h.evalError("image create bitmap i1 -maskdata {#define m_width 1\n#define m_height 1\nstatic char m_bits[] = {0x01};}"));
    _ = try h.eval("set y -130; scale .s -from -200 -to 0 -variable y -orient horizontal -length 150; pack .s; update");
    try t.expectEqualStrings("can't set \"y\": cannot assign a non-numeric value to a scale variable", try h.evalError("set y 40q"));
    try t.expectEqualStrings("image \"badimage\" does not exist", try h.evalError("ttk::style element create BadImage image badimage"));
    try t.expectEqualStrings("bad index \"notanindex\"", try h.evalError("ttk::combobox .cb; .cb current notanindex"));
    try t.expectEqualStrings("index \"0\" out of range", try h.evalError(".cb current 0"));
}

test "tk busy takes the cursor of the windowing system: watch on x11, wait on win32 (ztk#2418)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // busy-4.4 of busy.test of Tk 8.6.16, run with --windowingsystem x11
    // on each host.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; frame .f; tk busy hold .f");
    try t.expectEqualStrings("watch", try h.eval("tk busy cget .f -cursor"));
    _ = try h.eval("tk busy forget .f; set ::ztk::priv::windowingsystem win32; tk busy hold .f");
    try t.expectEqualStrings("wait", try h.eval("tk busy cget .f -cursor"));
}
