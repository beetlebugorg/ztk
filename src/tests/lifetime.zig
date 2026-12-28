//! Tests of the widget life states. Each test runs a script that enters
//! widget code from a callback. The testing allocator reports a use of
//! freed memory in Debug, a double free, and a leak. The expected texts
//! are the output of `wish` 8.6.16 for the same script.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const Watchdog = @import("../testing.zig").Watchdog;
const t = std.testing;

test "life B-A: a Destroy binding of a child that deletes its parent ends" {
    var dog: Watchdog = undefined;
    try dog.start(10_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .p; frame .p.c; bind .p.c <Destroy> {destroy .p}; destroy .p.c");
    try t.expectEqualStrings("0", try h.eval("winfo exists .p"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .p.c"));
    try t.expectEqualStrings("1", try h.eval("winfo exists ."));
    try h.update();
}

test "life B-A: a Destroy binding that deletes the root during a parent delete ends" {
    var dog: Watchdog = undefined;
    try dog.start(10_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .p; frame .p.c; bind .p.c <Destroy> {destroy .}; destroy .p");
    // winfo fails once . is gone, as in Tk.
    try t.expect(h.app.find(".p") == null);
    try t.expect(h.app.root == null);
}

test "life B-A: the order of nested Destroy bindings is the order of wish" {
    var dog: Watchdog = undefined;
    try dog.start(10_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; frame .p; frame .p.c; bind .p <Destroy> {lappend log p}; bind .p.c <Destroy> {lappend log in; destroy .p; lappend log out}; destroy .p.c");
    try t.expectEqualStrings("in p out", try h.eval("set log"));
}

test "life: a child loses its parent when an inner delete removes the parent" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .p; frame .p.c; bind .p.c <Destroy> {destroy .p; set ::r [list <[winfo parent .p.c]> <[winfo toplevel .p.c]> <[winfo children .]>]}; destroy .p.c");
    try t.expectEqualStrings("<> <> <>", try h.eval("set r"));
}

test "life B-B: a child of a parent that is being deleted gives the error of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .p; bind .p <Destroy> {catch {frame .p.n} ::m}; destroy .p; update; frame .z");
    try t.expectEqualStrings("can't create window: parent has been destroyed", try h.eval("set m"));
    try t.expectEqualStrings("bad window path name \".p.n\"", try h.evalError("winfo parent .p.n"));
    _ = try h.eval("destroy .p.n");
}

test "life: a widget that is being deleted answers as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set r {}
        \\frame .a; frame .a.b
        \\bind .a.b <<X>> {lappend r gotX}
        \\bind .a.b <Destroy> {
        \\  lappend r [winfo exists .a.b] [winfo exists .a] [winfo class .a.b] [winfo parent .a.b]
        \\  catch {.a.b cget -width} m; lappend r $m
        \\  catch {frame .a.b.n} m; lappend r $m
        \\  catch {frame .a.b} m; lappend r $m
        \\  catch {event generate .a.b <<X>>} m; lappend r <$m>
        \\  catch {focus .a.b} m; lappend r <$m>
        \\}
        \\destroy .a
    );
    try t.expectEqualStrings("0 0 Frame .a {invalid command name \".a.b\"} {can't create window: parent has been destroyed} {can't create window: parent has been destroyed} <> <>", try h.eval("set r"));
}

test "life: a new parent with the old path during a Destroy binding" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .q; frame .q.r; bind .q.r <Destroy> {destroy .q; frame .q; catch {frame .q.r} ::m}; destroy .q.r");
    try t.expectEqualStrings("window name \"r\" already exists in parent", try h.eval("set m"));
    try t.expectEqualStrings("1", try h.eval("winfo exists .q"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .q.r"));
    _ = try h.eval("frame .q.r");
    try t.expectEqualStrings(".q.r", try h.eval("winfo children .q"));
}

test "life: a widget made again with the same path in one callback keeps its trace" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const label = @import("../widgets/label.zig");
    _ = try h.eval("set v one; label .l -textvariable v; after 0 {destroy .l; label .l -textvariable v}; update; set v two");
    try t.expectEqualStrings("two", label.text(h.app.find(".l").?));
    try t.expectEqual(@as(usize, 1), (try h.it.list(try h.it.eval("trace info variable v"))).len);
}

// ztk#1459: a -textvariable that does not exist gets the text of -text.
// The variable kept the memory of the option, so after a destroy of the
// widget a read of the variable read freed memory.
test "life: the -text that a missing -textvariable gets lives after the widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A `ttk::label` leaves a missing variable missing and shows empty text:
    // TextVariableChanged in ttkButton.c.
    for ([_][]const u8{ "label", "radiobutton" }) |class| {
        var buf: [300]u8 = undefined;
        const script = try std.fmt.bufPrint(&buf, "unset -nocomplain tv; {s} .x -text {{Review saved}} -textvariable tv; destroy .x; button .y -text {{other text here}}; destroy .y; {s} .x -textvariable tv; set r [.x cget -textvariable]; destroy .x; set tv", .{ class, class });
        const v = try h.it.eval(script);
        try t.expectEqualStrings("Review saved", try h.it.str(v));
    }
}

test "life: a read trace does not run while the write trace of a label runs" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const label = @import("../widgets/label.zig");
    _ = try h.eval("set v 1; label .l -textvariable v; trace add variable v read {destroy .l ;#}; set v 2; update");
    try t.expectEqualStrings("1", try h.eval("winfo exists .l"));
    try t.expectEqualStrings("2", label.text(h.app.find(".l").?));
}

test "life: a read trace that deletes the widget in the second read of configure" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // An entry reads its variable once, as wish does, so only a label has
    // a second read. The next test deletes an entry in its first read.
    for ([_][]const u8{"label"}) |class| {
        var buf: [256]u8 = undefined;
        const script = try std.fmt.bufPrint(&buf, "unset -nocomplain v; set v 1; set n 0; {s} .x; trace add variable v read {{if {{[incr ::n] == 2}} {{destroy .x}} ;#}}; .x configure -textvariable v; update", .{class});
        _ = try h.eval(script);
        try t.expectEqualStrings("0", try h.eval("winfo exists .x"));
        // Only the trace of the script stays on the variable.
        try t.expectEqual(@as(usize, 1), (try h.it.list(try h.it.eval("trace info variable v"))).len);
        // The dead widget has no variable name, so a late add goes to the empty name.
        try t.expectEqualStrings("", try h.eval("trace info variable {}"));
    }
}

test "life: a trace that deletes the widget during configure -textvariable" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l; entry .e; set a 1; set b 2; trace add variable a read {destroy .l ;#}; trace add variable b read {destroy .e ;#}");
    _ = try h.eval(".l configure -textvariable a -text x; .e configure -textvariable b -width 4; update");
    try t.expectEqualStrings("0 0", try h.eval("list [winfo exists .l] [winfo exists .e]"));
    // No trace of a dead widget stays on the variables.
    try t.expectEqual(@as(usize, 1), (try h.it.list(try h.it.eval("trace info variable a"))).len);
    try t.expectEqual(@as(usize, 1), (try h.it.list(try h.it.eval("trace info variable b"))).len);
}

test "life: an entry deleted by its write trace starts no caret timer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e -textvariable v; grid .e; focus .e; update; trace add variable v write {destroy .e ;#}; .e insert 0 x");
    try t.expectEqualStrings("0", try h.eval("winfo exists .e"));
    try t.expectEqualStrings("", try h.eval("after info"));
    h.head.advance(5000);
    try h.update();
    try t.expectEqual(@as(usize, 0), h.app.loop.timers.items.len);
}

test "life: an error in a binding and in a command frees the deleted widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; bind .f <<X>> {destroy .f; error boom}; event generate .f <<X>>");
    try t.expectEqual(@as(u32, 0), h.app.callback_depth);
    try t.expectEqual(@as(usize, 0), h.app.dead.len);
    _ = try h.evalError("button .b -command {destroy .b; error boom}; .b invoke");
    try t.expectEqual(@as(u32, 0), h.app.callback_depth);
    try t.expectEqual(@as(usize, 0), h.app.dead.len);
}

test "life: a Configure binding that deletes the root ends the frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const before = h.app.frames;
    _ = try h.eval("frame .f -width 10 -height 10; grid .f; bind .f <Configure> {destroy .}; update");
    try t.expect(h.app.root == null);
    // The frame stops at the deleted root and draws nothing.
    try t.expectEqual(before, h.app.frames);
}

test "life: grid on a widget in its own Destroy binding leaks no container" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .p; frame .p.a; frame .p.b; grid .p.a; bind .p.b <Destroy> {catch {grid .p.a -row 1}}; destroy .p; update");
    try t.expectEqualStrings("0", try h.eval("winfo exists .p"));
}

// ---- Event delivery ----

test "events M-B: a nested update delivers the queued keys in order" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set k {}; bind . <KeyPress> {lappend ::k %K; update}");
    try h.head.press(h.win, "a");
    try h.head.press(h.win, "b");
    try h.head.press(h.win, "c");
    try h.update();
    try t.expectEqualStrings("a b c", try h.eval("set k"));
}

test "events M-B: a button release after a nested update reaches the widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set r {}; frame .f -width 50 -height 50; grid .f; update; bind .f <ButtonPress-1> {lappend ::r down; update; lappend ::r up}; bind .f <ButtonRelease-1> {lappend ::r release}");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("down release up", try h.eval("set r"));
    try t.expect(h.app.dispatch.grab == null);
    try t.expect(!h.app.find(".f").?.state.pressed);
}

test "events: a motion with no button ends a hold whose release was lost" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 50 -height 50; frame .g -width 50 -height 50; grid .f .g; update");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    try t.expect(h.app.dispatch.grab == h.app.find(".f").?);
    // The backend reports no button, and no release event came.
    h.head.buttons = 0;
    h.head.pointerMove(h.win, 60, 10);
    try h.update();
    try t.expect(h.app.dispatch.grab == null);
    try t.expect(!h.app.find(".f").?.state.pressed);
    try t.expect(h.app.dispatch.hover == h.app.find(".g").?);
}

test "events: a release binding that deletes the root ends the hold" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 50 -height 50; grid .f; update; bind .f <ButtonRelease-1> {destroy .}");
    h.head.click(h.win, 10, 10);
    try h.update();
    try t.expect(h.app.root == null);
}

test "events: events that a nested update leaves are not delivered twice" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set n 0; bind . <KeyPress> {incr ::n; update; update}");
    for (0..20) |_| try h.head.press(h.win, "x");
    try h.update();
    try t.expectEqualStrings("20", try h.eval("set n"));
    try t.expectEqual(@as(usize, 0), h.app.events.items.len);
}

// ---- Compaction ----

const churn =
    \\proc churn {n} { global left; set left $n; after 0 step }
    \\proc step {} { global left blob; set blob [string repeat x 200000]; if {[incr left -1] > 0} { after 0 step } else { set ::done 1 } }
;

test "compact M-A: a script trace survives, because the compact does not run" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The collector of ztcl starts after 4 MiB (ztcl#1654), so the churn
    // stays under the default threshold: a threshold of 0 asks for a
    // compact at each pass, and the trace refuses each one.
    h.app.compact_threshold = 0;
    // The collector of ztcl runs at 4 MiB of new blocks, so with it on
    // the churn never reaches the threshold of the compact (ztk#2417).
    h.it.gc.on = false;
    _ = try h.eval("set w 1; set n 0; trace add variable w write {incr ::n ;#}");
    _ = try h.eval(churn ++ "\nchurn 60");
    while (h.app.loop.timers.items.len > 0) {
        try h.update();
        try t.expect(!h.app.maybeCompact());
    }
    try t.expectEqual(@as(u32, 0), h.app.script_gen);
    _ = try h.eval("set w 2");
    try t.expectEqualStrings("1", try h.eval("set n"));
}

test "compact: a command trace and an array search stop the compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("proc f {} {}; set c 0; trace add execution f enter {incr ::c ;#}");
    try t.expect(!h.app.maybeCompact());
    _ = try h.eval("f");
    try t.expectEqualStrings("1", try h.eval("set c"));
    _ = try h.eval("trace remove execution f enter {incr ::c ;#}");
    _ = try h.eval("array set a {x 1}; set id [array startsearch a]");
    h.app.compact_base = 0;
    try t.expect(!h.app.maybeCompact());
    try t.expectEqualStrings("x", try h.eval("array nextelement a $id"));
    _ = try h.eval("array donesearch a $id");
    h.app.compact_base = 0;
    try t.expect(h.app.maybeCompact());
}

// A compact copies the commands, and the widgets and the images kept the
// addresses of the old ones (#2502).
test "compact: a destroy and an image delete find their commands after a compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("frame .f; frame .g; rename .g gg; image create photo p; image create photo q; rename q qq");
    try t.expect(h.app.maybeCompact());
    _ = try h.eval("set log {}; foreach c {.f gg p qq} {trace add command $c delete {lappend log}}");
    try t.expectEqualStrings("::.f {} delete ::gg {} delete ::p {} delete ::qq {} delete", try h.eval("destroy .f .g; image delete p q; set log"));
    try t.expectEqualStrings("", try h.eval("concat [info commands .f] [info commands gg] [info commands p] [info commands qq]"));
}

test "compact: info script survives a compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("info script main.tcl");
    try t.expect(h.app.maybeCompact());
    try t.expectEqualStrings("main.tcl", try h.eval("info script"));
}

// ztk#2409: a compact dropped the probes of ztcl::probe (ztcl#2461).
test "compact: a probe and its records survive a compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("package require ztcl::probe; proc f {} {}; ztcl::probe add -proc f; f");
    try t.expect(h.app.maybeCompact());
    _ = try h.eval("f");
    try t.expectEqualStrings("1", try h.eval("llength [ztcl::probe list]"));
    try t.expectEqualStrings("2", try h.eval("llength [ztcl::probe records]"));
}

// ztk#1462: the runner ran each top command with no scan range, so the
// collector never ran and a long script kept each value.
test "gc: a long loop at the top of a script file stays under a cap" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 300,000 strings of 200 bytes are 60 MB.
    try h.app.runScript("for {set i 0} {$i < 300000} {incr i} { set s [string repeat x 200] }\nset done 1");
    try t.expectEqualStrings("1", try h.eval("set done"));
    try t.expect(h.it.memUsed() < 16 << 20);
}

test "gc: a script that an event calls gives its memory back" {
    const ways = [_][]const u8{ "tail", "head", "mark", "motion", "key", "click", "button", "wheel", "parts", "focus", "configure" };
    for (ways) |way| {
        const is = struct {
            fn f(a: []const u8, b: []const u8) bool {
                return std.mem.eql(u8, a, b);
            }
        }.f;
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(
            \\proc W args { set s [string repeat x 200000]; incr ::n }
            \\frame .a -takefocus 1 -width 50 -height 50; frame .b -takefocus 1 -width 50 -height 50
            \\button .c -text c -command W; pack .a .b .c; focus -force .; update; set n 0
        );
        _ = try h.eval(if (is(way, "motion")) "bind . <Motion> W" else if (is(way, "key")) "bind . <Key> W" else if (is(way, "click")) "bind .a <Button-1> W" else if (is(way, "wheel")) "bind . <MouseWheel> W" else if (is(way, "parts")) "bind . <MouseWheel> +W; bind . <MouseWheel> {+W %D}" else if (is(way, "focus")) "bind .a <FocusIn> W; bind .b <FocusIn> W" else if (is(way, "configure")) "bind .a <Configure> W" else "bind . <<B>> W");
        const c = h.app.find(if (is(way, "button")) ".c" else ".a").?;
        const x: f32 = @floatFromInt(c.geom.x + 5);
        const y: f32 = @floatFromInt(c.geom.y + 5);
        // 300 texts of 200 kB are 60 MB. The events run from the loop: an
        // `update` in a script has a scan range around it.
        for (0..300) |i| {
            if (i % 2 == 0 and is(way, "motion")) h.head.pointerMove(h.win, x, y) else if (is(way, "motion")) h.head.pointerMove(h.win, x + 2, y);
            if (is(way, "key")) try h.head.press(h.win, "a");
            if (is(way, "click") or is(way, "button")) h.head.click(h.win, x, y);
            if (is(way, "wheel") or is(way, "parts")) h.head.pointerScroll(h.win, 0, 1);
            if (is(way, "focus")) _ = try h.eval(if (i % 2 == 0) "focus -force .a" else "focus -force .b");
            if (is(way, "configure")) _ = try h.eval(if (i % 2 == 0) ".a configure -width 60" else ".a configure -width 50");
            if (is(way, "tail")) _ = try h.eval("event generate . <<B>> -when tail");
            if (is(way, "head")) _ = try h.eval("event generate . <<B>> -when head");
            if (is(way, "mark")) _ = try h.eval("event generate . <<B>> -when mark");
            for (0..3) |_| _ = try h.app.doOneEvent(false);
        }
        const n = try std.fmt.parseInt(u32, try h.eval("set n"), 10);
        errdefer std.debug.print("{s}: {d} calls, {d} MB\n", .{ way, n, h.it.memUsed() >> 20 });
        try t.expect(n >= 300);
        try t.expect(h.it.memUsed() < 16 << 20);
    }
}

// A cancel in a binding ends that event, and the next one runs.
test "gc: a cancel in a binding does not hold for the next event" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set n 0; proc bgerror args {}; bind . <Key> { incr n; if {$n == 1} { interp cancel -unwind {}; after 0; set never 1 } }; focus -force .; update");
    for (0..3) |_| {
        try h.head.press(h.win, "a");
        for (0..4) |_| _ = try h.app.doOneEvent(false);
    }
    try t.expectEqualStrings("3", try h.eval("set n"));
}

test "compact M-F: a top-level vwait compacts, and its memory stays flat" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The collector of ztcl keeps the churn under 8 MB (ztcl#1654): a
    // threshold of 1 MB makes the wait compact.
    h.app.compact_threshold = 1 << 20;
    // With the collector of ztcl off, only the compacts free the blocks
    // (ztk#2417).
    h.it.gc.on = false;
    const script = churn ++ "\nset after_wait 0\nchurn 300\nvwait ::done\nset after_wait [expr {$done + 1}]\n";
    try h.app.runScript(script);
    try t.expectEqualStrings("2", try h.eval("set after_wait"));
    try t.expect(h.app.script_gen >= 3);
    // 300 steps of 200 kB are 60 MB.
    try t.expect(h.it.memUsed() < 12 << 20);
    try t.expectEqualStrings("", try h.eval("trace info variable ::done"));
}

// ztcl compiles a loop at the top of a script, and its body then has no level
// of its own. So a `vwait` in it passed for one of the script itself, which
// waits after its command: the loop went on, and the wait never came.
test "compact: vwait in a loop of a script waits in place" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.app.runScript(
        \\set log {}
        \\proc in {} { set ::v 0; after 5 {set ::v 1} }
        \\foreach i {1 2} { in; vwait ::v; lappend log foreach$v }
        \\for {set i 0} {$i < 1} {incr i} { in; vwait ::v; lappend log for$v }
        \\set i 1
        \\while {$i} { set i 0; in; vwait ::v; lappend log while$v }
        \\lmap i 1 { in; tkwait variable ::v; lappend log lmap$v }
        \\if 1 { in; vwait ::v; lappend log if$v }
        \\foreach i {1 2} { toplevel .d; after 5 {destroy .d}; tkwait window .d; lappend log window[winfo exists .d] }
        \\in; vwait ::v; lappend log top$v
    );
    try t.expectEqualStrings("foreach1 foreach1 for1 while1 lmap1 if1 window0 window0 top1", try h.eval("set log"));
}

// The main script does not run through `Interp.evalTop`, which sets the forms
// of the release. So 010 was eight there, and ten in each callback.
test "the main script reads a number as a callback does" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    try h.app.runScript(
        \\set log [list [expr {010 + 0}] [expr {08 + 1}]]
        \\after 0 {lappend log [expr {010 + 0}] [expr {08 + 1}]; set ::done 1}
        \\vwait ::done
    );
    try t.expectEqualStrings("10 9 10 9", try h.eval("set log"));
}

test "compact: vwait in a body or a proc still waits in place" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.app.runScript(
        \\set log {}
        \\proc w {} { vwait ::a; lappend ::log proc }
        \\after 0 {set ::a 1}
        \\w
        \\after 0 {set ::b 1}
        \\if 1 { vwait ::b; lappend ::log if$::b }
        \\after 0 {set ::c 1}
        \\catch { vwait ::c; lappend ::log catch$::c }
        \\after 0 {set ::d 1}
        \\vwait ::d
        \\lappend log top
    );
    try t.expectEqualStrings("proc if1 catch1 top", try h.eval("set log"));
}

test "compact: the main script keeps return, errors, and a window wait" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.app.runScript("set a 1; return; set a 2");
    try t.expectEqualStrings("1", try h.eval("set a"));
    try t.expectError(error.TclError, h.app.runScript("set b 1\nerror boom\nset b 2"));
    try t.expectEqualStrings("1", try h.eval("set b"));
    try h.app.runScript("frame .f; after 0 {destroy .f}; tkwait window .f; set c 3");
    try t.expectEqualStrings("3", try h.eval("set c"));
    try t.expectError(error.TclError, h.app.runScript("vwait ::never"));
    try t.expectEqualStrings("can't wait for variable \"::never\": would wait forever", try h.it.str(h.it.result));
    try t.expectEqualStrings("", try h.eval("trace info variable ::never"));
}

// ---- Numbers from outside ----

test "numbers M-C: CSS lengths of 1e30px reach no unchecked cast" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label { font-size: 1e30px; border-width: 1e30px; border-radius: 1e30px; outline: 1e30px solid red; outline-offset: 1e30px; box-shadow: 1e30px 1e30px 1e30px 1e30px red }}");
    _ = try h.eval("label .l -text x; grid .l; update");
    const w = h.app.find(".l").?;
    try t.expectEqual(@as(f32, 1024), w.style.font.size);
    try t.expectEqual(@as(f32, 1 << 24), w.style.border_width[0]);
    try t.expect(w.req.w <= 1 << 24 and w.req.h <= 1 << 24);
}

test "numbers M-C: a radius in percent and a negative size are safe" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Frame { border-radius: 1e30%; border-width: -1e30px; padding: 1e30px }}");
    _ = try h.eval("frame .f -width 20 -height 20; grid .f; update");
    try t.expectEqual(@as(f32, -(1 << 24)), h.app.find(".f").?.style.radius[0]);
    try t.expectEqual(@as(f32, 0), h.app.find(".f").?.style.border_width[0]);
}

test "numbers M-C: a Tk font size and a huge scaling stay in range" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("catch {tk scaling 1e300}; catch {tk scaling 100000}; label .l -text x -font {Helvetica 10000}; grid .l; update");
    try t.expect(h.app.find(".l").?.req.h <= 1 << 24);
}

test "numbers M-C: 300 grid cells of 2^24 pixels" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("for {set i 0} {$i < 300} {incr i} {frame .f$i -width 16777216 -height 16777216; grid .f$i -row 0 -column $i; grid columnconfigure . $i -minsize 16777216 -pad 16777216 -weight 1048576}; update");
    try t.expect(h.app.root.?.req.w <= 1 << 24);
    _ = try h.eval("grid bbox .; grid location . 100 100");
}

test "numbers M-C: a span and uniform lines of 2^24 pixels" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("for {set i 0} {$i < 40} {incr i} {frame .f$i -width 16777216; grid .f$i -row $i -column 0 -columnspan 3 -ipadx 16777216 -padx 16777216; grid rowconfigure . $i -uniform u -weight 1048576}; update");
    try t.expect(h.app.root.?.req.h <= 1 << 24);
}

test "numbers M-C: a deep tree with large offsets gives no overflow" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const dispatch = @import("../dispatch.zig");
    _ = try h.eval("set p {}; for {set i 0} {$i < 200} {incr i} {append p .a; frame $p}");
    // Each level has the largest offset of the pixel range, so the sum is beyond `i32`.
    var iter = h.app.widgets.valueIterator();
    while (iter.next()) |w| {
        if (w.*.parent == null) continue;
        w.*.geom = .{ .x = -(1 << 24), .y = -(1 << 24), .w = std.math.maxInt(i32), .h = std.math.maxInt(i32) };
        w.*.mapped = true;
    }
    _ = dispatch.widgetAt(h.app.root.?, 0, 0);
    try t.expectEqualStrings(std.fmt.comptimePrint("{d}", .{std.math.minInt(i32)}), try h.eval("winfo rootx $p"));
}

test "numbers M-C: an entry index of the largest integer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; .e insert 0 abc; grid .e; update; .e index @2147483647; .e index @-2147483648");
}

test "compact: a script trace on a namespace variable stops the compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.compact_threshold = 0;
    _ = try h.eval("namespace eval ::n {variable x 1}; set c 0; trace add variable ::n::x write {incr ::c ;#}");
    try t.expect(!h.app.maybeCompact());
    _ = try h.eval("set ::n::x 2");
    try t.expectEqualStrings("1", try h.eval("set c"));
}

test "life: one call site with a variable command word reaches each widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .a -width 11; frame .b -width 22; proc w {p} {$p cget -width}; set r {}; foreach p {.a .b .a} {lappend r [w $p]}");
    try t.expectEqualStrings("11 22 11", try h.eval("set r"));
    _ = try h.eval("destroy .a; frame .a -width 33");
    try t.expectEqualStrings("33", try h.eval("w .a"));
}

test "lifetime: a release binding that destroys its toplevel ends the event" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\toplevel .t
        \\frame .t.f -width 120 -height 80
        \\pack .t.f
        \\update
        \\set log {}
        \\bind .t.f <ButtonRelease-1> {lappend log release; destroy .t}
        \\ztk::inject .t motion 30 30
        \\ztk::inject .t press 1 30 30
        \\ztk::inject .t release 1 30 30
        \\update
    );
    try t.expectEqualStrings("release 0", try h.eval("list $log [winfo exists .t]"));
    // The same for a widget of the main window that destroys a child
    // toplevel from its release, and for a press and a motion binding.
    _ = try h.eval(
        \\toplevel .u
        \\frame .u.f -width 120 -height 80
        \\pack .u.f
        \\update
        \\bind .u.f <ButtonPress-1> {lappend log press; destroy .u}
        \\ztk::inject .u motion 20 20
        \\ztk::inject .u press 1 20 20
        \\update
        \\toplevel .v
        \\frame .v.f -width 120 -height 80
        \\pack .v.f
        \\update
        \\bind .v.f <Motion> {lappend log motion; destroy .v}
        \\ztk::inject .v motion 20 20
        \\update
        \\toplevel .w
        \\frame .w.f -width 120 -height 80
        \\pack .w.f
        \\update
        \\bind .w.f <MouseWheel> {lappend log wheel; destroy .w}
        \\ztk::inject .w motion 20 20
        \\ztk::inject .w wheel 20 20 -120
        \\update
    );
    try t.expectEqualStrings("release press motion wheel", try h.eval("set log"));
    try t.expectEqualStrings("0 0 0", try h.eval("list [winfo exists .u] [winfo exists .v] [winfo exists .w]"));
    try t.expectEqualStrings("", h.err.items);
}

test "life: a value of info commands keeps the name after a destroy and an image delete" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The value of `info commands` keeps the text of the command name, so
    // the name must outlive the widget and the image (entry-2.3 of Tk).
    _ = try h.eval("proc f {} { entry .f; set r [info commands .f]; destroy .f; update; return $r }");
    try t.expectEqualStrings(".f", try h.eval("f"));
    _ = try h.eval("proc g {} { image create photo im1; set r [info commands im1]; image delete im1; update; return $r }");
    try t.expectEqualStrings("im1", try h.eval("g"));
}

// ztk#1851: the collector ran in a top command of the main script and
// freed the parsed script, so the next command read freed memory: on
// Windows each file of the Tk suite stopped with a panic.
test "gc: the parsed main script stays live while its commands run" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(t.allocator);
    try buf.appendSlice(t.allocator, "for {set i 0} {$i < 300000} {incr i} { set s [string repeat x 200] }\n");
    for (0..60) |k| try buf.print(t.allocator, "set v{d} {d}\n", .{ k, k });
    try h.app.runScript(buf.items);
    try t.expectEqualStrings("59", try h.eval("set v59"));
}

// ztk#1851: a menu had no wm state of its own, so `wm title` and `wm
// transient` of a menu changed "." (winMenu-14.2 on Windows).
test "wm: a menu keeps its own title and master" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm title . Main; menu .m; wm title .m Torn; wm transient .m .");
    try t.expectEqualStrings("Main|Torn|.|", try h.eval("return [wm title .]|[wm title .m]|[wm transient .m]|[wm transient .]"));
    _ = try h.eval("destroy .m; menu .m");
    try t.expectEqualStrings("", try h.eval("wm transient .m"));
}

test "destroy runs the delete traces of the widget command (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc log {args} { lappend ::log $args [winfo exists .f] [info commands .f] }
        \\proc new {script} { set ::log {}; frame .f; trace add command .f delete $script }
    );
    // The answers of wish 8.6.16 and 9.1.0.
    const cases = [_][2][]const u8{
        .{ "new log; bind .f <Destroy> {lappend log D}; destroy .f; set log", "{::.f {} delete} 0 .f D" },
        .{ "new log; frame .f.a; trace add command .f.a delete log; destroy .f; set log", "{::.f.a {} delete} 0 .f {::.f {} delete} 0 .f" },
        .{ "new log; rename .f g; destroy .f; list $log [info commands g]", "{{::g {} delete} 0 {}} {}" },
        .{ "new {destroy .f; list}; destroy .f; winfo exists .f", "0" },
        .{ "new {rename .f {}; list}; destroy .f; list [winfo exists .f] [info commands .f]", "0 {}" },
        .{ "new log; rename .f {}; llength $log", "3" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "destroy: a delete trace runs subcommands of the widget (#2502)" {
    for ([_][2][]const u8{
        .{ "canvas", ".w configure -width 9; .w create window 5 5 -window [frame .w.new]; .w create text 5 5 -text a; .w bbox all; .w configure -xscrollcommand list" },
        .{ "text", ".w insert end {a b}; .w tag add t 1.0 end; .w window create end -window [frame .w.new]; .w see end; .w configure -height 3" },
        .{ "menu", ".w add command -label a; .w add cascade -label b -menu [menu .w.new]; .w delete 0 end; .w post 1 1" },
        .{ "entry", ".w insert 0 abc; .w configure -textvariable v; set v 1; .w xview 1; focus .w; grab .w" },
        .{ "listbox", ".w insert end a b; .w selection set 0; .w configure -listvariable l; set l {x y}" },
        .{ "frame", "pack [frame .w.new]; .w configure -width 9; bind .w <Destroy> {lappend log d}; grid propagate .w 0; place .w -x 1" },
        .{ "ttk::treeview", ".w insert {} end -text a; .w configure -columns {a b}; .w see I001" },
        .{ "ttk::notebook", ".w add [frame .w.new]; .w select 0; .w configure -width 5" },
    }) |c| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        var buf: [500]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} .w; catch {{pack .w}}; update; set n 0; proc cb args {{incr ::n; foreach s [split {{{s}}} \";\"] {{catch {{uplevel #0 $s}}}}; catch {{update}}}}; trace add command .w delete cb", .{ c[0], c[1] }));
        _ = try h.eval("destroy .w; update; update");
        try t.expectEqualStrings("1 0 {}", try h.eval("list $n [winfo exists .w] [info commands .w]"));
        try h.update();
    }
}

/// The handles that the App has, with the ones that wait for a widget.
fn handleCount(h: *Harness) usize {
    var n: usize = 0;
    var at = h.app.handles;
    while (at) |x| : (at = x.next) n += 1;
    return n;
}

test "destroy: a new widget takes the memory of the handle of a gone one (#2532)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const before = handleCount(&h);
    for ([_][]const u8{ "destroy .f", "rename .f {}", "rename .f g; destroy .f", "interp hide {} .f; destroy .f" }) |end| {
        var buf: [160]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "for {{set i 0}} {{$i < 50}} {{incr i}} {{frame .f; pack .f; {s}}}; update", .{end}));
        try t.expectEqualStrings("0", try h.eval("winfo exists .f"));
        try t.expect(handleCount(&h) <= before + 1);
    }
}

test "destroy: the command of a gone widget does not reach the widget with its handle (#2532)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The trace runs inside the call of .f, and .g takes the handle of .f.
    _ = try h.eval("frame .f -width 3; trace add execution .f enter {apply {{a b} {destroy .f; frame .g -width 7}}}");
    try t.expectEqualStrings("invalid command name \".f\"", try h.evalError(".f configure -width 5"));
    try t.expectEqualStrings("7", try h.eval(".g cget -width"));
    // The key of an import, with a new widget before the keys go away.
    _ = try h.eval("frame .k -width 3; namespace eval n {namespace export g}; rename .k ::n::g; namespace eval m {namespace import ::n::g}");
    _ = try h.eval("after 0 {destroy .k; frame .l -width 8; catch {::m::g configure -width 5} ::r}; update");
    try t.expectEqualStrings("{invalid command name \"::m::g\"} 8 {} {}", try h.eval("list $r [.l cget -width] [info commands ::m::g] [info commands ::n::g]"));
}

test "destroy: a handle of the C ABI does not reach a later widget (#2532)" {
    const abi = @import("../abi.zig");
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var c = abi.Ui.init(t.allocator, h.app);
    defer c.deinit();
    _ = try h.eval("frame .f");
    const old = try c.handle(".f");
    const memory = h.app.find(".f").?.handle;
    _ = try h.eval("destroy .f; frame .f");
    try t.expectEqual(memory, h.app.find(".f").?.handle);
    try t.expectError(error.Destroyed, c.widget(old));
    try t.expect(try c.handle(".f") != old);
}

/// The memory maps of this process.
fn mapCount(io: std.Io) !usize {
    const text = try std.Io.Dir.cwd().readFileAlloc(io, "/proc/self/maps", t.allocator, .limited(16 << 20));
    defer t.allocator.free(text);
    return std.mem.countScalar(u8, text, '\n');
}

test "destroy: 2,000 widgets leave the count of the memory maps flat (#2532)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cycle = "for {set i 0} {$i < 1000} {incr i} {[lindex {frame entry} [expr {$i % 2}]] .f; pack .f; update; destroy .f}";
    // The caches and the tables of the App fill first.
    _ = try h.eval(cycle);
    const before = try mapCount(t.io);
    _ = try h.eval(cycle);
    _ = try h.eval(cycle);
    try t.expect(try mapCount(t.io) < before + 200);
}

test "destroy: a Destroy binding can ask about its window (#2558)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each answer is the one of wish 8.6.14.
    _ = try h.eval(
        \\proc ask {w args} {foreach c $args {lappend ::got [catch [string map [list W $w] $c] r] $r}}
        \\frame .f -width 30 -height 20; frame .f.c -width 12 -height 10; pack .f; grid .f.c; update
        \\bind .f.c <Destroy> {ask %W {winfo manager W} {winfo ismapped W} {winfo viewable W}}
        \\bind .f <Destroy> {ask %W {winfo manager W} {winfo ismapped W} {winfo exists W} {grab W} {grab status W} {grab current W} {grab release W} {pack slaves W} {grid size W} {place slaves W} {pack forget W} {grid info W} {focus -lastfor W}}
        \\destroy .f
    );
    try t.expectEqualStrings("0 grid 0 1 0 1 0 pack 0 1 0 0 0 {} 0 local 0 .f 0 {} 0 {} 0 {0 0} 0 {} 0 {} 0 {} 0 .", try h.eval("set got"));
    // A grab that the binding makes goes with the window.
    try t.expectEqualStrings("", try h.eval("frame .g; bind .g <Destroy> {grab .g}; destroy .g; grab current"));
    _ = try h.eval(
        \\set got {}; toplevel .t; wm title .t Hello; update
        \\bind .t <Destroy> {ask %W {wm title W} {wm state W} {wm title W new} {wm title W} {winfo manager W} {wm withdraw W}}
        \\destroy .t
    );
    try t.expectEqualStrings("0 Hello 0 normal 0 {} 0 new 0 wm 1 {bad window path name \".t\"}", try h.eval("set got"));
}
