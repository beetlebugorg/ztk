//! Tests of `ztk::debug` on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "debug: the source of a configure call in a proc" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::debug sources on
        \\button .b -text Save
        \\proc lock {w} {
        \\    $w configure -state disabled
        \\}
        \\proc init {} { lock .b }
        \\init
    );
    try t.expectEqualStrings("configure {$w configure -state disabled} {.b configure -state disabled} 2 lock normal {{lock .b} init}", try h.eval("set d [ztk::debug why .b -state]; dict with d {list $source $code $call $line $proc $prev $stack}"));
    try t.expectEqualStrings("create 1", try h.eval("set d [ztk::debug why .b -text]; dict with d {list $source $count}"));
    // A second write replaces the record and counts up.
    _ = try h.eval(".b configure -state normal");
    try t.expectEqualStrings("2 disabled {}", try h.eval("set d [ztk::debug why .b -state]; dict with d {list $count $prev $stack}"));
    // A synonym gives its target.
    try t.expectEqualStrings("-borderwidth", try h.eval("dict get [ztk::debug why .b -bd] option"));
}

test "debug: the line in the file of a configure call in a proc" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.it.script_name = "app.tcl";
    try h.app.runScript(
        \\ztk::debug sources on
        \\button .b -text Save
        \\namespace eval ui {
        \\    proc lock {w} {
        \\        if {1} {
        \\            $w configure -state disabled
        \\        }
        \\    }
        \\}
        \\ui::lock .b
    );
    try t.expectEqualStrings("6 app.tcl 2", try h.eval("set d [ztk::debug why .b -state]; dict with d {list $fileline $file $line}"));
    try t.expectEqualStrings(".b -state is \"disabled\": set by $w configure -state disabled at line 6 in app.tcl, in proc ui::lock.", try h.eval("lindex [split [ztk::debug explain .b -state] \\n] 0"));
    // A call from a string that ztk did not keep has no line in the file.
    _ = try h.eval(".b configure -text Open");
    try t.expectEqualStrings("0", try h.eval("dict get [ztk::debug why .b -text] fileline"));
}

test "debug: no record while off, default, style, and variable sources" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0", try h.eval("ztk::debug sources"));
    _ = try h.eval("set v hi; label .l -textvariable v -foreground red; button .b");
    try t.expectEqualStrings("call", try h.eval("dict get [ztk::debug why .l -foreground] source"));
    try t.expectEqualStrings("variable v", try h.eval("set d [ztk::debug why .l -text]; dict with d {list $source $variable}"));
    try t.expectEqualStrings("default", try h.eval("dict get [ztk::debug why .b -state] source"));
    try t.expectEqualStrings("style theme", try h.eval("set d [ztk::debug why .b -background]; list [dict get $d source] [dict get $d style origin]"));
    // A rule of the app wins over the theme, with its line.
    _ = try h.eval("ztk::style add {\nButton {\n  background-color: #123456;\n}\n}; update");
    try t.expectEqualStrings("app 3 {background-color: #123456}", try h.eval("set s [dict get [ztk::debug why .b -background] style]; list [dict get $s origin] [dict get $s line] [dict get $s decl]"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::debug why .nope"));
}

test "debug: the geometry chain" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 30 -height 20; pack propagate .f 0; pack .f; label .f.l -text {a long label}; pack .f.l; label .lost -text x");
    try t.expectEqualStrings(".f.l pack 0 .f", try h.eval("lassign [ztk::debug geometry .f.l] a b; list [dict get $a widget] [dict get $a manager] [dict get $b propagate] [dict get $b widget]"));
    try t.expectEqualStrings("1", try h.eval("string match {narrower than requested*} [lindex [dict get [lindex [ztk::debug geometry .f.l] 0] notes] 0]"));
    try t.expectEqualStrings("{not mapped: no geometry manager (pack, grid, or place)}", try h.eval("dict get [lindex [ztk::debug geometry .lost] 0] notes"));
}

test "debug: the computed style" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button.t { padding: 4px 12px; border: 1px solid #102030; border-radius: 3px; background-color: #ffffff; outline: 2px solid #e4d8cf; box-shadow: inset 0 -1px 4px 0 rgba(70,35,15,0.14); }}; button .b -text x; ztk::class .b add t; pack .b; update");
    try t.expectEqualStrings("{1.0 1.0 1.0 1.0} {4.0 12.0 4.0 12.0} {3.0 3.0 3.0 3.0}", try h.eval("set s [ztk::debug style .b]; list [dict get $s border] [dict get $s padding] [dict get $s radius]"));
    try t.expectEqualStrings("#ffffffff #102030ff 2.0 0.0 #e4d8cfff", try h.eval("join [concat [dict get $s background] [dict get $s border-color] [dict get $s outline]]"));
    try t.expectEqualStrings("0.0 -1.0 4.0 0.0 1", try h.eval("lassign [dict get $s shadow] dx dy b sp c in; list $dx $dy $b $sp $in"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::debug style .nope"));
}

/// The center of a widget in its toplevel, as "x y".
const center = "proc center {w} { lassign [lrange [lsearch -inline -index 0 [ztk::tree .] $w] 2 5] x y ww hh; list [expr {$x + $ww/2}] [expr {$y + $hh/2}] }";

test "debug: access gives the accessible nodes of a window (ztk#770)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc nodes {args} { lmap n [ztk::debug access {*}$args] {dict get $n path} }
        \\proc node {path args} { lmap k $args {dict get [lindex [ztk::debug access $path] 0] $k} }
        \\label .l -text Name
        \\entry .e
        \\.e insert 0 hello
        \\frame .f
        \\button .f.ok -text "Save all" -state disabled
        \\button .f2 -text Other
        \\button .gone -text Hidden
        \\pack .l .e -side left
        \\pack .f .f2
        \\pack .f.ok
        \\toplevel .t
        \\button .t.b -text Inner
        \\pack .t.b
    );
    // The window first, then its widgets with a role. A widget that is not
    // mapped and the widgets of another toplevel have no node.
    try t.expectEqualStrings(". .l .e .f .f.ok .f2", try h.eval("nodes"));
    try t.expectEqualStrings("1", try h.eval("expr {[ztk::debug access] eq [ztk::debug access .]}"));
    // A path gives its own part of the tree, and a toplevel its window.
    try t.expectEqualStrings(".f .f.ok", try h.eval("nodes .f"));
    try t.expectEqualStrings(".t .t.b", try h.eval("nodes .t"));
    try t.expectEqualStrings("", try h.eval("nodes .gone"));
    try t.expectEqualStrings("window {}", try h.eval("node . role parent"));
    try t.expectEqualStrings("button {Save all} .f 1 0 0 off", try h.eval("node .f.ok role name parent disabled selected focused live"));
    try t.expectEqualStrings("0", try h.eval("dict exists [lindex [ztk::debug access .f.ok] 0] value"));
    // An entry has the name of the label next to it and its text.
    try t.expectEqualStrings("{text field} Name hello 0", try h.eval("node .e role name value password"));
    // The box is in the coordinates of the window, as in `ztk::tree`.
    try t.expectEqualStrings("1", try h.eval("expr {[node .f.ok box] eq [list [lrange [lindex [ztk::tree .f.ok] 0] 2 5]]}"));
    // The states and the texts of `ztk::accessible` are in the next answer.
    try t.expectEqualStrings("status Saved polite", try h.eval("ztk::accessible .l -role status -name Saved; node .l role name live"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::debug access .nope"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::debug access ?pathName?\"", try h.evalError("ztk::debug access . .l"));
}

test "debug: access gives no text of a password field (ztk#770)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set ::pw hunter2
        \\entry .a -show *
        \\.a insert 0 hunter2
        \\ttk::entry .b -show \u2022 -textvariable ::pw
        \\ttk::spinbox .c
        \\.c insert 0 hunter2
        \\.c configure -show x
        \\ttk::combobox .d -show *
        \\.d insert 0 hunter2
        \\pack .a .b .c .d
    );
    inline for (.{ ".a", ".b", ".c", ".d" }) |p| {
        try t.expectEqualStrings("{} 1", try h.eval("set d [lindex [ztk::debug access " ++ p ++ "] 0]; list [dict get $d value] [dict get $d password]"));
    }
    try t.expectEqualStrings("-1", try h.eval("string first hunter2 [ztk::debug access]"));
    try t.expectEqualStrings("-1", try h.eval("ztk::debug explain .a; string first hunter2 [::ztk::priv::dbg::access .]"));
    try t.expectEqualStrings("1", try h.eval("string match {text field \"\" .a * password} [::ztk::priv::dbg::access .a]"));
}

test "debug trace: what ran when a button was clicked" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(center);
    _ = try h.eval(
        \\button .save -text Save -command {.status configure -text {Saved the file}}
        \\label .status -text Ready
        \\pack .save .status
        \\update
        \\ztk::debug trace start
        \\lassign [center .save] cx cy
        \\ztk::inject . motion $cx $cy
        \\ztk::inject . press 1 $cx $cy
        \\ztk::inject . release 1 $cx $cy
        \\update
    );
    // Motion is off by default.
    try t.expectEqualStrings("", try h.eval("ztk::debug trace records -kind motion"));
    _ = try h.eval("set click [lindex [ztk::debug trace records -kind event -widget .save -match *ButtonRelease* -last 1] 0]");
    try t.expectEqualStrings("<ButtonRelease-1>", try h.eval("dict get $click event"));
    try t.expectEqualStrings("event:.save binding:.save command:.save option:.status dirty:.status", try h.eval(
        \\set out {}
        \\foreach r [ztk::debug trace records -cause [dict get $click seq]] { lappend out [dict get $r kind]:[dict get $r widget] }
        \\join $out
    ));
    // The dirty record names the option write.
    try t.expectEqualStrings("1", try h.eval(
        \\set o [lindex [ztk::debug trace records -kind option -last 1] 0]
        \\set d [lindex [ztk::debug trace records -kind dirty -widget .status -last 1] 0]
        \\expr {[dict get $d by] == [dict get $o seq] && [dict get $o prev] eq "Ready"}
    ));
    // A frame lists the dirty label, and a geometry pass moved it.
    try t.expectEqualStrings("1 1", try h.eval(
        \\set fs [ztk::debug trace records -kind frame]
        \\set gs [ztk::debug trace records -kind geometry]
        \\list [expr {[lsearch [lmap f $fs {expr {".status" in [dict get $f dirty]}}] 1] >= 0}] [expr {[lsearch [lmap g $gs {expr {".status" in [lmap c [dict get $g changed] {lindex $c 0}]}}] 1] >= 0}]
    ));
    // A click on a disabled button gives a command record that did not run.
    _ = try h.eval(".save configure -state disabled; ztk::inject . press 1 $cx $cy; ztk::inject . release 1 $cx $cy");
    try t.expectEqualStrings("0 {the widget is disabled}", try h.eval("set c [lindex [ztk::debug trace records -kind command -last 1] 0]; list [dict get $c ran] [dict get $c why]"));
}

test "debug trace: focus, grab, the ring, and stop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; update; ztk::debug trace start -kinds {focus grab} -size 3");
    _ = try h.eval("focus .e; update; grab .e; grab release .e");
    try t.expectEqualStrings("focus:.e grab:set grab:release", try h.eval("join [lmap r [ztk::debug trace records] {expr {[dict get $r kind] eq {focus} ? \"focus:[dict get $r to]\" : \"grab:[dict get $r action]\"}}]"));
    _ = try h.eval("grab .e; grab release .e");
    try t.expectEqualStrings("3 2", try h.eval("set s [ztk::debug trace status]; list [dict get $s count] [dict get $s dropped]"));
    try t.expectEqualStrings("1", try h.eval("llength [ztk::debug trace records -last 1]"));
    _ = try h.eval("ztk::debug trace stop; grab .e");
    try t.expectEqualStrings("0 3", try h.eval("set s [ztk::debug trace status]; list [dict get $s on] [dict get $s count]"));
    _ = try h.eval("ztk::debug trace clear");
    try t.expectEqualStrings("0", try h.eval("dict get [ztk::debug trace status] count"));
    try t.expectEqualStrings("bad kind in \"nope\": must be event, motion, binding, command, option, geometry, dirty, frame, focus, grab, or all", try h.evalError("ztk::debug trace start -kinds nope"));
}

test "debug diff: the pixels and the widgets that changed" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 200 -height 100 -background white; place .f -x 0 -y 0; frame .f.a -width 20 -height 10 -background white; place .f.a -x 10 -y 20; label .f.l -text hi; update");
    try t.expectEqualStrings("before", try h.eval("ztk::debug mark before"));
    try t.expectEqualStrings("pixels 0", try h.eval("ztk::debug diff before"));
    _ = try h.eval(".f.a configure -background red; update");
    try t.expectEqualStrings("pixels 200 box {10 20 20 10} options {{.f.a -background white red}}", try h.eval("ztk::debug diff before"));
    _ = try h.eval("place .f.l -x 100 -y 50; frame .f.new; update");
    _ = try h.eval("set d [ztk::debug diff before -image]");
    try t.expectEqualStrings(".f.new", try h.eval("dict get $d added"));
    try t.expectEqualStrings("{.f.l 0 1}", try h.eval("dict get $d mapped"));
    try t.expectEqualStrings("{.f.a -background white red}", try h.eval("dict get $d options"));
    // The image: red where the pixels changed.
    try t.expectEqualStrings("255 0 0", try h.eval("image create photo d -data [dict get $d image]; d get 15 25"));
    try t.expectEqualStrings("before", try h.eval("ztk::debug marks"));
    _ = try h.eval("ztk::debug forget before");
    try t.expectEqualStrings("no mark \"before\"", try h.evalError("ztk::debug diff before"));
}

test "debug short answers: explain, click, ran, and changes" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::debug sources on
        \\button .save -text Save -command save
        \\label .status -text Ready
        \\pack .save .status
        \\proc save {} { .status configure -text Saved; lock .save }
        \\proc lock {w} { $w configure -state disabled }
        \\update
        \\ztk::debug mark a
    );
    const click = try h.eval("ztk::debug click .save");
    try t.expect(std.mem.indexOf(u8, click, "command .save: save") != null);
    try t.expect(std.mem.indexOf(u8, click, "option .status -text: \"Ready\" -> \"Saved\" (line 1 of proc save)") != null);
    try t.expectEqualStrings(
        \\.save -state is "disabled": set by $w configure -state disabled at line 1 of proc lock.
        \\Before: "normal". Writes: 1.
        \\Stack: lock .save < save
        \\A click on .save runs no -command while it is disabled.
    , try h.eval("ztk::debug explain .save -state"));
    // The trace was off, so the click stopped it again, and `ran` has the records.
    try t.expectEqualStrings("0", try h.eval("dict get [ztk::debug trace status] on"));
    try t.expect(std.mem.indexOf(u8, try h.eval("ztk::debug ran"), "<ButtonRelease-1> on .save") != null);
    try t.expect(std.mem.indexOf(u8, try h.eval("ztk::debug click .save"), "command .save did not run: the widget is disabled") != null);
    const changes = try h.eval("ztk::debug changes a");
    try t.expect(std.mem.indexOf(u8, changes, ".save -state: \"normal\" -> \"disabled\"") != null);
    try t.expect(std.mem.indexOf(u8, changes, ".status -text: \"Ready\" -> \"Saved\"") != null);
    try t.expectEqualStrings("wrong # args: should be \"ztk::debug explain pathName ?option?\"", try h.evalError("ztk::debug explain"));
}

test "debug mcp: initialize, tools/list, and a call" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text Hi; pack .b; update");
    try t.expectEqualStrings("", try h.eval("::ztk::priv::dbg::mcp {{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}}"));
    try t.expectEqualStrings("ztk", try h.eval("ztcl::json get [::ztk::priv::dbg::mcp {{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}}] result serverInfo name"));
    try t.expectEqualStrings("12", try h.eval("llength [ztcl::json get [::ztk::priv::dbg::mcp {{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}}] result tools]"));
    try t.expectEqualStrings("x", try h.eval("set r [::ztk::priv::dbg::mcp {{\"jsonrpc\":\"2.0\",\"id\":\"x\",\"method\":\"tools/call\",\"params\":{\"name\":\"ui_explain\",\"arguments\":{\"path\":\".b\",\"option\":\"-text\"}}}}]; ztcl::json get $r id"));
    try t.expectEqualStrings(".b -text is \"Hi\": a call set it while the record was off.", try h.eval("lindex [split [ztcl::json get $r result content 0 text] \\n] 0"));
    try t.expectEqualStrings("true", try h.eval("ztcl::json get [::ztk::priv::dbg::mcp {{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"ui_explain\",\"arguments\":{\"path\":\".nope\"}}}}] result isError"));
}
