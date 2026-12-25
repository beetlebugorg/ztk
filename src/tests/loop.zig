//! Tests of the event loop adapter. The tests use a manual clock, so no
//! test sleeps, except the tests of a message of another thread, which
//! run on the clock of the system. Each expected message is the text of
//! `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "loop: the pinned ztcl has no after command" {
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    try t.expect(it.findCommand("after") == null);
    try t.expect(it.findCommand("vwait") == null);
    try t.expect(it.findCommand("update") == null);
}

test "loop: a timer runs when its time has come" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 100 {set x 1}");
    _ = try h.eval("update");
    try t.expectEqualStrings("0", try h.eval("info exists x"));
    h.head.advance(100);
    _ = try h.eval("update");
    try t.expectEqualStrings("1", try h.eval("set x"));
}

test "loop: timers run in the order of their time" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set l {}; after 30 {lappend l 30}; after 10 {lappend l 10}; after 20 {lappend l 20}");
    h.head.advance(50);
    _ = try h.eval("update");
    try t.expectEqualStrings("10 20 30", try h.eval("set l"));
}

test "loop: equal times run in the order of creation" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set l {}; after 5 {lappend l a}; after 5 {lappend l b}; after 5 {lappend l c}");
    h.head.advance(5);
    _ = try h.eval("update");
    try t.expectEqualStrings("a b c", try h.eval("set l"));
}

test "loop: after cancel by id and by script" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set id [after 10 {set a 1}]; after 10 {set b 2}; after 10 set c 3");
    _ = try h.eval("after cancel $id");
    _ = try h.eval("after cancel set c 3");
    _ = try h.eval("after cancel after#99");
    h.head.advance(10);
    _ = try h.eval("update");
    try t.expectEqualStrings("0 1 0", try h.eval("list [info exists a] [info exists b] [info exists c]"));
}

test "loop: after info" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("after#0", try h.eval("after 10 {set x 1}"));
    try t.expectEqualStrings("after#1", try h.eval("after idle {set y 1}"));
    try t.expectEqualStrings("after#1 after#0", try h.eval("after info"));
    try t.expectEqualStrings("{set x 1} timer", try h.eval("after info after#0"));
    try t.expectEqualStrings("{set y 1} idle", try h.eval("after info after#1"));
    try t.expectEqualStrings("event \"after#99\" doesn't exist", try h.evalError("after info after#99"));
}

test "loop: idle entries run after the timers of the pass" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set l {}; after idle {lappend l i}; after 0 {lappend l t}");
    _ = try h.eval("update");
    try t.expectEqualStrings("t i", try h.eval("set l"));
}

test "loop: update geometry gives the sizes and no picture, and update idletasks gives both" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 40 -height 30; pack .f; update");
    const before = h.app.frames;
    // A script that asks for a size three times in a row, as a layout does.
    try t.expectEqualStrings("50 60 70", try h.eval("lmap w {50 60 70} {.f configure -width $w; update geometry; winfo width .f}"));
    try t.expectEqual(before, h.app.frames);
    // The picture comes with the next frame of the loop.
    _ = try h.eval("update");
    try t.expectEqual(before + 1, h.app.frames);
    // A script that says "Working" and then blocks needs its picture at
    // once, as in Tk: `update idletasks` draws each time.
    _ = try h.eval(".f configure -width 80; update idletasks");
    try t.expectEqual(before + 2, h.app.frames);
    _ = try h.eval(".f configure -width 90; update idletasks");
    try t.expectEqual(before + 3, h.app.frames);
    // The scroll command of a redisplay runs in `update geometry` too.
    _ = try h.eval("text .t -width 10 -height 2 -yscrollcommand {apply {{a b} {set ::seen 1}}}; pack .t; .t insert end [string repeat \"a\\n\" 20]; update geometry");
    try t.expectEqualStrings("1", try h.eval("info exists ::seen"));
    // A second `update geometry` with no change between paints nothing,
    // and the picture still comes with the next frame of the loop.
    _ = try h.eval("update; .f configure -width 85; update geometry");
    const painted = h.app.paint_count;
    const shown = h.app.frames;
    _ = try h.eval("update geometry; update geometry; winfo width .f");
    try t.expectEqual(painted, h.app.paint_count);
    try t.expectEqual(shown, h.app.frames);
    _ = try h.eval("update");
    try t.expectEqual(shown + 1, h.app.frames);
    // Otis found this one: a binding of an `update idletasks` calls
    // `update geometry`. The `update idletasks` still shows its picture.
    _ = try h.eval("update; bind .f <Configure> {update geometry}");
    const outer = h.app.frames;
    _ = try h.eval(".f configure -width 97; update idletasks");
    try t.expectEqual(outer + 1, h.app.frames);
    _ = try h.eval("bind .f <Configure> {}; update");
    // A script that runs inside `update geometry` has its picture: an
    // idle entry that says "Working ..." and then blocks is seen.
    _ = try h.eval("update");
    const inside = h.app.frames;
    _ = try h.eval("after idle {.f configure -width 95; update idletasks}; update geometry");
    try t.expectEqual(inside + 1, h.app.frames);
    // And so has the loop that a script of the redisplay runs, as a
    // dialog does: the scroll command of a text with `update` in it.
    _ = try h.eval("update; .t configure -yscrollcommand {apply {{a b} {if {![info exists ::once]} {set ::once 1; update}}}}");
    const within = h.app.frames;
    _ = try h.eval(".t insert end [string repeat \"b\\n\" 30]; update geometry");
    try t.expectEqualStrings("1", try h.eval("info exists ::once"));
    try t.expect(h.app.frames > within);
    try t.expectEqualStrings("wrong # args: should be \"update ?idletasks?\"", try h.eval("catch {update geometry now} m; set m"));
}

test "loop: an idle entry that adds an idle entry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set n 0; after idle {incr n; after idle {incr n}}");
    _ = try h.eval("update idletasks");
    try t.expectEqualStrings("2", try h.eval("set n"));
    _ = try h.eval("set m 0; after idle {incr m; after idle {incr m}}");
    _ = try h.eval("update");
    try t.expectEqualStrings("2", try h.eval("set m"));
    try t.expectEqualStrings("", try h.eval("after info"));
}

test "loop: a timer that makes a timer does not run it in the same pass" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 10 {after 0 {set y 1}}");
    h.head.advance(10);
    try t.expect(try h.app.doOneEvent(false));
    try t.expectEqualStrings("0", try h.eval("info exists y"));
    try t.expect(try h.app.doOneEvent(false));
    try t.expectEqualStrings("1", try h.eval("set y"));
}

test "loop: vwait runs timers until the variable is written" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 50 {set done 1}; vwait done");
    try t.expect(h.head.now_us >= 50_000);
    try t.expectEqualStrings("1", try h.eval("set done"));
    // The trace is gone.
    try t.expectEqualStrings("", try h.eval("trace info variable done"));
}

// Each result is the output of wish 9.1 on Windows for the same procs.
test "loop: vwait and tkwait variable in a proc wait on the global variable, as in Tcl (ztk#2519)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // vwait -variable is Tcl 9.1; the other forms are the same in 8.6.
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(
        \\proc a {} { after 50 {set ::d1 1}; vwait d1; return ok }
        \\proc b {} { after 50 {set ::d2 1}; vwait -variable d2; return ok }
        \\proc c {} { after 50 {set ::d3 1}; tkwait variable d3; return ok }
        \\proc d {} { after 50 {set ::arr(x) 1}; vwait arr(x); return ok }
        \\proc e {} { set ::d5 0; after 50 {set ::d5 1}; vwait d5; return [list ok [info exists d5]] }
        \\namespace eval ns { proc f {} { after 50 {set ::d6 1}; vwait d6; return ok } }
        \\proc p {} { set d 0; after 20 {set ::d 1}; vwait d; return $d }
        \\proc g {} { global g; after 20 {set ::g 1}; vwait g; return ok }
        \\namespace eval a { proc w {} { after 20 {set ::a::b 1}; vwait a::b; return ok } }
        \\proc u {} { upvar #0 real L; after 20 {set ::L 1}; vwait L; return [info exists ::real] }
        \\namespace eval n { proc v {} { variable v; after 20 {set ::v 1}; vwait v; return [info exists ::n::v] } }
        \\proc c1 {} { after 20 {set :x 1}; vwait :x; return ok }
    );
    for ([_][2][]const u8{ .{ "a", "ok" }, .{ "b", "ok" }, .{ "c", "ok" }, .{ "d", "ok" }, .{ "e", "ok 0" }, .{ "ns::f", "ok" }, .{ "p", "0" }, .{ "g", "ok" }, .{ "a::w", "ok" }, .{ "u", "0" }, .{ "n::v", "0" }, .{ "c1", "ok" } }) |c| {
        try t.expectEqualStrings(c[1], try h.eval(c[0]));
    }
    try t.expectEqualStrings("can't trace \"s(x)\": variable isn't array", try h.evalError("set s 1; vwait s(x)"));
    _ = try h.eval("after 20 {set :x 2}");
    try t.expectEqualStrings("2", try h.eval("vwait :x; set :x"));
    // The traces are gone.
    try t.expectEqualStrings("", try h.eval("trace info variable ::d1"));
    try t.expectEqualStrings("", try h.eval("trace info variable ::d3"));
}

test "loop: vwait ends at an unset of the variable, as in Tcl" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0", try h.eval("set w(1) 1; after 20 {unset w(1)}; vwait w(1); info exists w(1)"));
}

test "loop: a wait ends when a script in a frame ends it (ztk#2575)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 50 -height 50; frame .g; frame .h; pack .f; update
        \\bind .f <Configure> {if {$left} {set left 0; eval $do}}
        \\proc go {script wait} {
        \\    update
        \\    set ::do $script; set ::left 1
        \\    .f configure -width [expr {[.f cget -width] + 10}]
        \\    eval $wait
        \\}
    );
    // The binding writes the variable, or a timer does in its `update`.
    _ = try h.eval("go {set x 1} {vwait ::x}");
    _ = try h.eval("go {after 0 {set x 2}; update} {vwait ::x}");
    try t.expectEqualStrings("2", try h.eval("set x"));
    // The wait of ztcl (TIP 455), and a wait for a window.
    _ = try h.eval("go {after 0 {set x 3}; update} {vwait -variable ::x}");
    try t.expectEqualStrings("3", try h.eval("set x"));
    _ = try h.eval("go {destroy .g} {tkwait window .g}");
    _ = try h.eval("go {after 0 {destroy .h}; update} {tkwait window .h}");
    // A script that does not end the wait: nothing can come any more.
    try t.expectEqualStrings("can't wait for variable \"::never\": would wait forever", try h.evalError("go {set y 1} {vwait ::never}"));
}

test "loop: vwait with nothing to wait for" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("can't wait for variable \"nosuch\": would wait forever", try h.evalError("vwait nosuch"));
    try t.expectEqualStrings("", try h.eval("trace info variable nosuch"));
}

test "loop: after ms waits on the clock" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 40");
    try t.expectEqual(@as(i64, 40_000), h.head.now_us);
}

test "loop: an error in a timer calls bgerror" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc bgerror {m} {set ::got $m}; after 0 {error boom}");
    _ = try h.eval("update");
    try t.expectEqualStrings("boom", try h.eval("set got"));
    try t.expectEqualStrings("", h.err.items);
}

test "loop: interp bgerror handler gets the message and the options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::got {}; interp bgerror {} [list apply {{m o} {set ::got [list $m [dict get $o -code] [dict get $o -errorcode]]}}]; after 0 {error boom}");
    _ = try h.eval("update");
    try t.expectEqualStrings("boom 1 NONE", try h.eval("set ::got"));
    try t.expectEqualStrings("", h.err.items);
}

test "loop: the error of a timer keeps its trace in -errorinfo and errorInfo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc go {} {\n    set x 1\n    error boom\n}\nset ::got {}; interp bgerror {} [list apply {{m o} {set ::got [list [dict get $o -errorinfo] $::errorInfo]}}]; after 0 go");
    _ = try h.eval("update");
    const want = "boom\n    while executing\n\"error boom\"\n    (procedure \"go\" line 3)\n    invoked from within\n\"go\"";
    try t.expectEqualStrings(want, try h.eval("lindex $::got 0"));
    try t.expectEqualStrings(want, try h.eval("lindex $::got 1"));
}

test "loop: interp bgerror handler is first before proc bgerror" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc bgerror {m} {set ::old 1}; interp bgerror {} [list apply {{m o} {set ::got $m}}]; after 0 {error boom}");
    _ = try h.eval("update");
    try t.expectEqualStrings("0", try h.eval("info exists ::old"));
    try t.expectEqualStrings("boom", try h.eval("set ::got"));
    try t.expectEqualStrings("", h.err.items);
}

test "loop: an error in the interp bgerror handler goes to the error output" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("interp bgerror {} [list apply {{m o} {error inner}}]; after 0 {error boom}");
    _ = try h.eval("update");
    try t.expect(std.mem.startsWith(u8, h.err.items, "error in background error handler:\ninner\n    while executing"));
}

// The results are the ones of wish 8.6.16 and 9.1.0.
test "loop: a handler of interp bgerror that runs the event loop is not entered again (ztk#2514)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_][2][]const u8{
        .{ "after idle [list error i$m]; update idletasks", "h c1 back c1 h c2 back c2 h ic1 back ic1 h ic2 h iic1" },
        .{ "after 0 [list error t$m]; update", "h c1 back c1 h c2 back c2 h tc1 back tc1 h tc2 h ttc1" },
        .{ "after 0 {set ::done$::k 1}; after 0 [list error v$m]; vwait ::done$::k", "h c1 back c1 h c2 back c2 h vc1 back vc1 h vc2 h vvc1" },
    }) |c| {
        _ = try h.it.setVar("::body", .{ .str = c[0] });
        _ = try h.eval("set L {}; set k 0; proc h {m o} {lappend ::L h $m; if {[incr ::k] < 4} {eval $::body; lappend ::L back $m}}; interp bgerror {} h; after 0 {error c1}; after 0 {error c2}; update; update; update; update; update");
        try t.expectEqualStrings(c[1], try h.eval("set L"));
    }
    // A break drops the errors that wait, and not a later one.
    try t.expectEqualStrings("a c", try h.eval("set L {}; proc h {m o} {lappend ::L $m; return -code break}; after 0 {error a}; after 0 {error b}; update; after 0 {error c}; update; set L"));
}

test "loop: interp bgerror reset to the default uses bgerror again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("interp bgerror {} ::tcl::Bgerror; proc bgerror {m} {set ::got $m}; after 0 {error boom}");
    _ = try h.eval("update");
    try t.expectEqualStrings("boom", try h.eval("set ::got"));
    try t.expectEqualStrings("", h.err.items);
}

test "loop: an error without bgerror goes to the error output" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 0 {error boom}");
    _ = try h.eval("update");
    try t.expect(std.mem.startsWith(u8, h.err.items, "boom"));
    try t.expect(std.mem.endsWith(u8, h.err.items, "\n"));
}

test "loop: callbacks run at the global level and restore the frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set g 1; proc p {} {set g 2; after 0 {set seen $g}; update; return $g}");
    try t.expectEqualStrings("2", try h.eval("p"));
    try t.expectEqualStrings("1", try h.eval("set seen"));
}

test "loop: tkwait window returns after a timer deletes the widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; after 20 {destroy .f}; tkwait window .f");
    try t.expectEqualStrings("0", try h.eval("winfo exists .f"));
    try t.expectEqualStrings("bad window path name \".nosuch\"", try h.evalError("tkwait window .nosuch"));
}

test "loop: tkwait variable and visibility" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("after 5 {set v 1}; tkwait variable v");
    try t.expectEqualStrings("1", try h.eval("set v"));
    try t.expectEqualStrings("", try h.eval("tkwait visibility ."));
}

test "loop: argument errors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("bad argument \"bogus\": must be cancel, idle, info, or an integer", try h.evalError("after bogus"));
    try t.expectEqualStrings("wrong # args: should be \"after option ?arg ...?\"", try h.evalError("after"));
    try t.expectEqualStrings("wrong # args: should be \"after cancel id|command\"", try h.evalError("after cancel"));
    try t.expectEqualStrings("wrong # args: should be \"after idle script ?script ...?\"", try h.evalError("after idle"));
    try t.expectEqualStrings("wrong # args: should be \"after info ?id?\"", try h.evalError("after info a b"));
    try t.expectEqualStrings("bad option \"bogus\": must be idletasks", try h.evalError("update bogus"));
    try t.expectEqualStrings("wrong # args: should be \"update ?idletasks?\"", try h.evalError("update a b"));
    try t.expectEqualStrings("wrong # args: should be \"vwait name\"", try h.evalError("vwait"));
    try t.expectEqualStrings("wrong # args: should be \"tkwait variable|visibility|window name\"", try h.evalError("tkwait"));
    try t.expectEqualStrings("wrong # args: should be \"tkwait variable|visibility|window name\"", try h.evalError("tkwait bogus x"));
}

// ztk#2412: the vwait of Tcl 9.1 takes the options of TIP 455, and its
// wait runs the timers of ztk.
test "loop: vwait of Tcl 9.1 with options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("", try h.eval("vwait"));
    try t.expectEqualStrings("-1", try h.eval("vwait -timeout 10"));
    try t.expectEqualStrings("timeleft -1", try h.eval("vwait -extended -timeout 10"));
    try t.expectEqualStrings("variable a", try h.eval("after 5 {set ::a 1}; vwait -extended a"));
    try t.expectEqualStrings("variable a variable b", try h.eval("after 5 {set ::a 1}; after 10 {set ::b 1}; vwait -all -extended a b"));
    try t.expectEqualStrings("1", try h.eval("after 5 {set ::c 1}; expr {[vwait -timeout 1000 c] > 0}"));
    try t.expectEqualStrings("readable r", try h.eval(
        \\lassign [chan pipe] r w; puts $w hi; flush $w
        \\string map [list $r r] [vwait -extended -readable $r]
    ));
    try t.expectEqualStrings("timeleft -1", try h.eval("lassign [chan pipe] r2 w2; vwait -extended -timeout 20 -readable $r2"));
    try t.expectEqualStrings("timeout must be positive", try h.evalError("vwait -timeout -5"));
    // Tcl 8.6 keeps the one form.
    try h.it.setTclVersion(.v8_6);
    try t.expectEqualStrings("wrong # args: should be \"vwait name\"", try h.evalError("vwait -timeout 10 x"));
}

test "loop: native timers and idle calls" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const S = struct {
        var n: u32 = 0;
        fn f(_: ?*anyopaque) void {
            n += 1;
        }
    };
    S.n = 0;
    const l = &h.app.loop;
    const id = try l.addNative(1000, S.f, null);
    _ = try l.addNativeIdle(S.f, null);
    try t.expectEqual(@as(?i64, 0), l.nextTimeoutUs());
    _ = try h.eval("update");
    try t.expectEqual(@as(u32, 1), S.n);
    try t.expectEqual(@as(?i64, 1000), l.nextTimeoutUs());
    try t.expect(l.cancel(id));
    try t.expectEqual(@as(?i64, null), l.nextTimeoutUs());
    try t.expect(!l.cancel(id));
}

test "loop: bgerror exists, writes the text of a direct call, and an event error still goes to the error output" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("bgerror", try h.eval("info commands bgerror"));
    try t.expectEqualStrings("wrong # args: should be \"bgerror message\"", try h.evalError("bgerror"));
    // A script calls it with its own text, as with Tk.
    _ = try h.eval("bgerror {no high score file}");
    try t.expectEqualStrings("no high score file\n", h.err.items);
    h.err.clearRetainingCapacity();
    // An error of a timer goes through it with the trace.
    _ = try h.eval("after 0 {error boom}; update");
    try t.expect(std.mem.startsWith(u8, h.err.items, "boom"));
    h.err.clearRetainingCapacity();
    // With no bgerror command, the trace still goes to the error output.
    _ = try h.eval("rename bgerror {}; after 0 {error gone}; update");
    try t.expect(std.mem.startsWith(u8, h.err.items, "gone"));
}

test "loop: the result of thread::send -async comes back to the main thread" {
    if (comptime !ztcl.thread.supported) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.thread));
    _ = try h.eval("set t [thread::create {thread::wait}]; thread::send -async $t {expr {6*7}} r");
    // The other thread runs on the clock of the system, so this test waits
    // up to 5 seconds for its message, with one pass of the loop each ms.
    var n: u32 = 0;
    while (n < 5000) : (n += 1) {
        _ = try h.app.doOneEvent(false);
        if (std.mem.eql(u8, try h.eval("info exists r"), "1")) break;
        @import("../sys/host.zig").sleepUs(1000);
    }
    try t.expectEqualStrings("42", try h.eval("set r"));
    _ = try h.eval("thread::release $t");
}

test "loop: a message of another thread wakes the wait of the backend (#827)" {
    if (comptime !ztcl.thread.supported or !@import("../sys/wake.zig").supported) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.thread));
    _ = try h.eval("set t [thread::create {thread::wait}]");
    // A thread that waits idle in thread::wait asks for no wake of the
    // main thread (ztcl 2b96954f), so the loop sets no hook for it. The
    // new thread can be busy for a moment before it reaches thread::wait:
    // a sync send waits for it, and the loop gets up to 2 s to see it idle.
    // A hook set while it was busy goes away once it is idle (ztk#1431).
    _ = try h.eval("thread::send $t {}");
    var idle: u32 = 0;
    while (idle < 2000) : (idle += 1) {
        try t.expect(!try h.app.doOneEvent(true));
        if (h.app.hook_worker == null) break;
        @import("../sys/host.zig").sleepUs(1000);
    }
    try t.expect(h.app.hook_worker == null);
    const w = h.head.wake orelse return error.SkipZigTest;
    // A busy thread: a wait of the loop sets the message hook of the main
    // thread to the wake of the backend, and so sets no limit of 5 ms
    // for the threads.
    _ = try h.eval("thread::send -async $t {for {set i 0} {$i < 3000000} {incr i} {}; expr {6*7}} r");
    try t.expect(!try h.app.doOneEvent(true));
    try t.expect(h.app.hook_worker != null);
    w.drain();
    // The answer of the other thread wakes the backend.
    // 20 s: a loaded host can run the other thread late.
    try t.expect(w.wait(20000));
    var n: u32 = 0;
    while (n < 5000) : (n += 1) {
        _ = try h.app.doOneEvent(false);
        if (std.mem.eql(u8, try h.eval("info exists r"), "1")) break;
        @import("../sys/host.zig").sleepUs(1000);
    }
    try t.expectEqualStrings("42", try h.eval("set r"));
    _ = try h.eval("thread::release $t");
}

test "loop: the hook of a busy thread goes away when it is idle again (ztk#1431)" {
    if (comptime !ztcl.thread.supported or !@import("../sys/wake.zig").supported) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    if (h.head.wake == null) return error.SkipZigTest;
    try h.it.allow(@backingInt(ztcl.interp.Capability.thread));
    _ = try h.eval("set t [thread::create {thread::wait}]; thread::send $t {}");
    // A busy thread: the wait of the loop sets the hook.
    _ = try h.eval("thread::send -async $t {for {set i 0} {$i < 3000000} {incr i} {}; expr {6*7}} r");
    _ = try h.app.doOneEvent(true);
    try t.expect(h.app.hook_worker != null);
    var n: u32 = 0;
    while (n < 5000) : (n += 1) {
        _ = try h.app.doOneEvent(false);
        if (std.mem.eql(u8, try h.eval("info exists r"), "1")) break;
        @import("../sys/host.zig").sleepUs(1000);
    }
    try t.expectEqualStrings("42", try h.eval("set r"));
    // The thread is idle in thread::wait again: the next wait removes the
    // hook. Each pass waits at most 1 ms on a timer.
    _ = try h.eval("after 1 {}");
    n = 0;
    while (n < 5000 and h.app.hook_worker != null) : (n += 1) {
        _ = try h.eval("after 1 {}");
        _ = try h.app.doOneEvent(true);
    }
    try t.expect(h.app.hook_worker == null);
    _ = try h.eval("thread::release $t");
}

test "loop: a wake of another thread ends a wait of the headless backend (#827)" {
    if (comptime !@import("../sys/wake.zig").supported or @import("builtin").single_threaded) return error.SkipZigTest;
    const Headless = @import("../platform/headless.zig").Headless;
    const head = try Headless.init(std.testing.allocator);
    defer head.deinit();
    head.real_clock = true;
    const p = head.platform();
    try t.expect(p.canWake());
    // A wake before the wait: the wait returns at once.
    p.wake();
    const host = @import("../sys/host.zig");
    const t0 = host.nowUs();
    p.wait(5_000_000);
    try t.expect(host.nowUs() - t0 < 5_000);
}

test "loop: a script timer still keeps the run alive next to a caret" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; focus .e; after 5000 {set ::done 1}");
    try h.app.run();
    try t.expectEqualStrings("1", try h.eval("set ::done"));
}

// The results are the ones of wish 8.6.16 and 9.1.0.
test "loop: the errors of bindings and timers keep their order, and a break drops the rest" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc bgerror {m} { lappend ::log $m; if {$m eq "brk"} { return -code break } }
        \\frame .f; pack .f; update; bind .f <<A>> {error %d}
        \\proc ev {d} { event generate .f <<A>> -data $d }
    );
    const cases = [_][2][]const u8{
        .{ "set log {}; ev brk; after 0 {error timer}; update; set log", "brk" },
        .{ "set log {}; ev bind1; after 0 {error timer1}; update; set log", "bind1 timer1" },
        .{ "set log {}; after 0 {error brk}; after 0 {error timer2}; ev bind2; update; set log", "bind2 brk" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}
