//! Tests of the `ttk` range widgets: `ttk::combobox`, `ttk::spinbox`,
//! `ttk::scale`, `ttk::scrollbar`, and `ttk::progressbar`. The expected
//! texts are from `wish` 8.6.16. The tests open the list of a combobox
//! with the keys and the pointer, check `<<ComboboxSelected>>`, and
//! check the moves of the list and of the bar at fixed times.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const combobox = @import("../ttk/combobox.zig");
const t = std.testing;

fn expectAll(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.evalError(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

test "ttk2: the options and the messages of each widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::scale .sc; .sc configure", "{-command command Command {} {}} {-variable variable Variable {} {}} {-orient orient Orient horizontal horizontal} {-from from From 0 0} {-to to To 1.0 1.0} {-value value Value 0 0} {-length length Length 100 100} {-state state State normal normal} {-takefocus takeFocus TakeFocus ttk::takefocus ttk::takefocus} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "ttk::scrollbar .sb; .sb configure", "{-command command Command {} {}} {-orient orient Orient vertical vertical} {-takefocus takeFocus TakeFocus {} {}} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "ttk::progressbar .pb; .pb configure", "{-orient orient Orient horizontal horizontal} {-length length Length 100 100} {-mode mode ProgressMode determinate determinate} {-maximum maximum Maximum 100 100} {-variable variable Variable {} {}} {-value value Value 0.0 0.0} {-phase phase Phase 0 0} {-takefocus takeFocus TakeFocus {} {}} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "ttk::combobox .cb; lrange [.cb configure] 0 2", "{-height height Height 10 10} {-postcommand postCommand PostCommand {} {}} {-values values Values {} {}}" },
        .{ "ttk::spinbox .sp; lrange [.sp configure] 0 6", "{-values values Values {} {}} {-from from From 0 0} {-to to To 0 0} {-increment increment Increment 1 1} {-format format Format {} {}} {-command command Command {} {}} {-wrap wrap Wrap 0 0}" },
        .{ "list [winfo class .cb] [winfo class .sp] [winfo class .sc] [winfo class .sb] [winfo class .pb]", "TCombobox TSpinbox TScale TScrollbar TProgressbar" },
        .{ ".cb configure -height x; .cb cget -height", "x" },
    });
    try expectErrors(&h, &.{
        .{ ".cb bogus", "bad command \"bogus\": must be bbox, cget, configure, current, delete, get, icursor, identify, index, insert, instate, selection, state, set, validate, or xview" },
        .{ ".sp bogus", "bad command \"bogus\": must be bbox, cget, configure, delete, get, icursor, identify, index, insert, instate, selection, state, set, validate, or xview" },
        .{ ".sc bogus", "bad command \"bogus\": must be configure, cget, state, instate, identify, set, get, or coords" },
        .{ ".sb bogus", "bad command \"bogus\": must be configure, cget, delta, fraction, get, identify, instate, set, or state" },
        .{ ".pb bogus", "bad command \"bogus\": must be configure, cget, identify, instate, start, state, step, or stop" },
        .{ ".cb current 0", "Index 0 out of range" },
        .{ ".cb current x", "Incorrect index x" },
        .{ ".cb set", "wrong # args: should be \".cb set value\"" },
        .{ ".cb current 1 2", "wrong # args: should be \".cb current ?newIndex?\"" },
        .{ ".pb step x", "expected floating-point number but got \"x\"" },
        .{ ".pb configure -mode bogus", "bad mode \"bogus\": must be determinate or indeterminate" },
        .{ ".pb configure -length x", "bad screen distance \"x\"" },
        .{ ".sc set", "wrong # args: should be \".sc set value\"" },
        .{ ".sc get 1", "wrong # args: should be \".sc get ?x y?\"" },
        .{ ".sc configure -orient bogus", "bad orient \"bogus\": must be horizontal or vertical" },
        .{ ".sc configure -value abc", "expected floating-point number but got \"abc\"" },
        .{ ".sb set 1", "wrong # args: should be \".sb set first last\"" },
        .{ ".sb get 1", "wrong # args: should be \".sb get \"" },
        .{ ".sb delta", "wrong # args: should be \".sb delta dx dy\"" },
        .{ ".sb set a b", "expected floating-point number but got \"a\"" },
        .{ ".sp set", "wrong # args: should be \".sp set value\"" },
        .{ ".pb identify", "wrong # args: should be \".pb identify ?what? x y\"" },
    });
}

test "ttk2: values of the scale, the scrollbar, the spin box, and the progress bar" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::scale .sc; .sc get", "0" },
        .{ ".sc set 0.5; .sc get", "0.5" },
        .{ ".sc set 5; list [.sc get] [.sc cget -value]", "1.0 1.0" },
        .{ ".sc set -2; .sc get", "0.0" },
        .{ ".sc configure -value 0.25; .sc get", "0.25" },
        .{ ".sc configure -variable sv; info exists sv", "0" },
        .{ "set sv 0.75; list [.sc get] [.sc cget -value]", "0.75 0.75" },
        .{ ".sc set 0.1; set sv", "0.1" },
        .{ ".sc configure -command {lappend ::cmds} -to 10; .sc set 3; list $::cmds [.sc get]", "3.0 3.0" },
        .{ ".sc state disabled; .sc set 0.5; .sc get", "3.0" },
        .{ "ttk::scrollbar .sb; .sb get", "0.0 1.0" },
        .{ ".sb set 0.2 0.4; .sb get", "0.2 0.4" },
        .{ "ttk::spinbox .sp -values {a b c}; pack .sp; update; .sp get", "" },
        .{ ".sp set b; event generate .sp <<Increment>>; .sp get", "c" },
        .{ ".sp configure -values {} -from 0 -to 5 -format %.2f; .sp set 2; event generate .sp <<Increment>>; .sp get", "3.00" },
        .{ ".sp configure -wrap 1; .sp set 5; event generate .sp <<Increment>>; .sp get", "0.00" },
        .{ "ttk::progressbar .pb; .pb step; .pb cget -value", "1.0" },
        .{ ".pb step 150; .pb cget -value", "51.0" },
        .{ ".pb configure -value 120; .pb cget -value", "120" },
        .{ ".pb step; .pb cget -value", "21.0" },
        .{ ".pb configure -variable pv; info exists pv", "0" },
        .{ "set pv 40; .pb cget -value", "40" },
        .{ ".pb configure -maximum 50; .pb step 20; list [.pb cget -value] $pv", "10.0 10.0" },
        .{ "set pv abc; list [.pb cget -value] [.pb state]", "10.0 invalid" },
        .{ "set pv 5; .pb state", "" },
        .{ ".pb start; list [info exists ::ttk::progressbar::Timers(.pb)] [.pb cget -value]", "1 6.0" },
        .{ ".pb stop; info exists ::ttk::progressbar::Timers(.pb)", "0" },
    });
}

test "ttk2: a drag after a press that the list used selects no part of the text (ztk#2513)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc sel {} {
        \\    if {![.c selection present]} {return none}
        \\    return "[.c index sel.first] [.c index sel.last]"
        \\}
        \\proc ev {event x y} {event generate .c $event -x $x -y $y; update}
        \\ttk::combobox .c -state readonly -width 12 -values {{1 conical (nun, ogival)} {2 can (cylindrical)}}
        \\pack .c
        \\update
        \\set mid [expr {[winfo height .c] / 2}]
        \\set row [expr {[winfo height .c] + 14}]
    );
    // The press on the row picks it, and the drag before the release changes nothing.
    _ = try h.eval("ev <Button-1> 20 $mid; ev <ButtonRelease-1> 20 $mid; ev <Button-1> 30 $row");
    try t.expectEqualStrings("1 conical (nun, ogival)", try h.eval(".c get"));
    try t.expectEqualStrings("0 23", try h.eval("sel"));
    _ = try h.eval("ev <B1-Motion> 60 $row");
    try t.expectEqualStrings("0 23", try h.eval("sel"));
    _ = try h.eval("ev <ButtonRelease-1> 60 $row");
    try t.expectEqualStrings("0 23", try h.eval("sel"));
    // A press, a drag, and a release from the field to a row pick it also.
    _ = try h.eval(".c set {2 can (cylindrical)}; ev <Button-1> 20 $mid; ev <B1-Motion> 60 $row; ev <ButtonRelease-1> 60 $row");
    try t.expectEqualStrings("0 23", try h.eval("sel"));
    // The press that closes the list keeps its drag.
    _ = try h.eval(".c selection clear; ev <Button-1> 20 $mid; ev <ButtonRelease-1> 20 $mid; ev <Button-1> 20 $mid; ev <B1-Motion> 70 $mid; ev <ButtonRelease-1> 70 $mid");
    try t.expectEqualStrings("none", try h.eval("sel"));
    // An editable combobox keeps the drag select of its text.
    _ = try h.eval(".c configure -state normal; ev <Button-1> 12 $mid; ev <B1-Motion> 60 $mid; ev <ButtonRelease-1> 60 $mid");
    try t.expectEqualStrings("1", try h.eval(".c selection present"));
    // A callback of the pick destroys the combobox before the release: the
    // next move with the button up goes to the entry of another combobox.
    _ = try h.eval("ttk::combobox .d; pack .d; .c configure -state readonly; update; bind .c <<ComboboxSelected>> {destroy .c}");
    _ = try h.eval("ev <Button-1> 20 $mid; ev <ButtonRelease-1> 20 $mid; ev <Button-1> 30 $row");
    try t.expectEqualStrings("0", try h.eval("winfo exists .c"));
    try t.expectEqualStrings("0", try h.eval("::ztk::priv::combo hover .d 5 5"));
    try t.expectEqualStrings("0", try h.eval("::ztk::priv::combo motion .d 5 5"));
}

test "ttk2: the combobox, its list with the keys and the pointer, and <<ComboboxSelected>>" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::combobox .cb -values {apple banana cherry}; .cb current", "-1" },
        .{ ".cb current 2; list [.cb get] [.cb current]", "cherry 2" },
        .{ ".cb set zz; .cb current", "-1" },
        .{ ".cb current end; .cb get", "cherry" },
        .{ ".cb configure -textvariable tv; info exists tv", "0" },
        .{ ".cb set apple; pack .cb; focus .cb; update; bind .cb <<ComboboxSelected>> {lappend ::sel [.cb get]}; .cb identify 2 2", "textarea" },
        .{ ".cb identify [expr {[winfo width .cb] - 6}] 6", "downarrow" },
        // The keys: Down opens the list on the current row, Down moves, Return selects.
        .{ "event generate .cb <Key-Down>; list [grab current] [.cb instate pressed]", ".cb 1" },
        .{ "event generate .cb <Key-Down>; event generate .cb <Key-Return>; list [.cb get] $::sel [grab current]", "banana banana {}" },
        .{ ".cb selection present", "1" },
        // Escape closes the list with no change.
        .{ "event generate .cb <Key-Down>; event generate .cb <Key-Up>; event generate .cb <Key-Escape>; list [.cb get] [grab current]", "banana {}" },
        // The pointer: a press on the arrow opens the list, and a press on a row selects it.
        .{ "set x [expr {[winfo width .cb] - 6}]; event generate .cb <Button-1> -x $x -y 6; event generate .cb <ButtonRelease-1> -x $x -y 6; grab current", ".cb" },
        .{ "event generate .cb <Motion> -x 10 -y [expr {[winfo height .cb] + 10}]; event generate .cb <Button-1> -x 10 -y [expr {[winfo height .cb] + 10}]; list [.cb get] $::sel", "apple {banana apple}" },
        // A press outside the list closes it.
        .{ "event generate .cb <Button-1> -x $x -y 6; event generate .cb <ButtonRelease-1> -x $x -y 6; event generate .cb <Button-1> -x 2 -y 400; list [grab current] [.cb get]", "{} apple" },
        // A readonly combobox opens on a press anywhere. -postcommand runs first.
        .{ ".cb configure -state readonly -postcommand {.cb configure -values {x y}}; event generate .cb <Button-1> -x 4 -y 4; list [grab current] [.cb cget -values]", ".cb {x y}" },
        .{ "destroy .cb; grab current", "" },
        .{ "ttk::combobox .e -state disabled -values {a}; pack .e; update; event generate .e <Key-Down>; grab current", "" },
    });
}

test "ttk2: the list fades in, a close starts from the shown point, and the bar eases" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ttk::combobox .cb -values {a b c}; ttk::progressbar .pb; pack .cb .pb; focus .cb; update");
    _ = try h.eval("event generate .cb <Key-Down>; update");
    const pd = &h.app.popdown;
    // A frame in the middle of the open move.
    h.head.advance(75);
    try h.update();
    const mid = combobox.openness(pd, h.app.platform.nowUs());
    try t.expect(mid > 0.3 and mid < 0.99);
    // A close during the move starts from the shown point.
    _ = try h.eval("event generate .cb <Key-Escape>");
    try t.expect(pd.closing);
    try t.expectApproxEqAbs(mid, combobox.openness(pd, h.app.platform.nowUs()), 0.01);
    // The end: the timer removes the list.
    h.head.advance(400);
    try h.update();
    try t.expect(pd.widget == null);
    // The determinate bar eases to a new value.
    _ = try h.eval(".pb configure -value 0; update; .pb step 50");
    const pb = h.app.find(".pb").?;
    h.head.advance(100);
    try h.update();
    const shown = @import("../ttk/range.zig").shownValue(pb);
    try t.expect(shown > 5 and shown < 50);
    h.head.advance(400);
    try h.update();
    try t.expectEqual(@as(f64, 50), @import("../ttk/range.zig").shownValue(pb));
}

test "ttk2: a progress bar glides to a new -value from the place that it shows (ztk#2577)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    const shownValue = @import("../ttk/range.zig").shownValue;
    // A new bar shows its value at once.
    _ = try h.eval("ttk::progressbar .pb -value 20; ttk::progressbar .pv -variable ::v; pack .pb .pv; update");
    const pb = h.app.find(".pb").?;
    try t.expectEqual(@as(f64, 20), shownValue(pb));
    _ = try h.eval(".pb configure -value 60");
    try t.expectEqual(@as(f64, 20), shownValue(pb));
    h.head.advance(60);
    try h.update();
    const mid = shownValue(pb);
    try t.expect(mid > 25 and mid < 59);
    // A new value on the way starts at the place that shows, with no leap.
    _ = try h.eval(".pb configure -value 100");
    try t.expectApproxEqAbs(mid, shownValue(pb), 0.01);
    // The same value again does not start the glide again.
    h.head.advance(150);
    try h.update();
    _ = try h.eval(".pb configure -value 100");
    h.head.advance(60);
    try h.update();
    try t.expectEqual(@as(f64, 100), shownValue(pb));
    // The linked variable gives the same glide.
    _ = try h.eval("set ::v 50");
    const pv = h.app.find(".pv").?;
    h.head.advance(60);
    try h.update();
    try t.expect(shownValue(pv) > 5 and shownValue(pv) < 49);
}

test "ttk2: a running progress bar moves on after another widget changes (ztk#2576)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ttk::label .a -text one; ttk::progressbar .q -mode indeterminate -length 260; pack .a .q; update; .q start; update");
    for (0..3) |i| {
        h.head.advance(100);
        const one = try t.allocator.dupe(u8, try h.eval("ztk::snapshot .q"));
        defer t.allocator.free(one);
        h.head.advance(100);
        const two = try h.eval("ztk::snapshot .q");
        t.expect(!std.mem.eql(u8, one, two)) catch |e| {
            std.debug.print("the bar stands still after {d} changes of the label\n", .{i});
            return e;
        };
        _ = try h.eval(".a configure -text \"two[incr ::n]\"; update");
    }
}

// The shadow of the slider goes out of the box of the scale, so the paint
// clip of the scale takes it: the halo of a pressed slider is round, not
// cut at the top and the bottom of the box (ztk#1314).
test "ttk2: the shadow of the slider of a scale is not cut by the box" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Scale::slider { box-shadow: 0px 0px 0px 6px #ff0000; transition: none }}
        \\ttk::scale .s -from 0 -to 100 -length 120; .s set 50
        \\pack .s -padx 20 -pady 20; update
    );
    const s = h.app.find(".s").?;
    const c = try h.eval(".s coords");
    var it = std.mem.tokenizeScalar(u8, c, ' ');
    const cx = s.geom.x + try std.fmt.parseInt(i32, it.next().?, 10);
    const img = h.head.image(h.win).?;
    // Two pixels above the box of the scale, over the center of the slider.
    const x: usize = @intCast(cx);
    const y: usize = @intCast(s.geom.y - 2);
    const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
    try std.testing.expectEqual(@as(u8, 0xff), px[0]);
    try std.testing.expect(px[1] < 0x40);
}

// The clip that lets a shadow of a child go past the edge of its parent
// let the ground of the child, and of its own children, out too (ztk#2578).
test "ttk2: only the shadow of a child goes past the edge of its frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\ztk::style add {
        \\    Frame.room { background: white }
        \\    Frame.child { background: #ff0000; box-shadow: 0px 0px 0px 20px #0000ff }
        \\    Frame.inner { background: #00ff00 }
        \\}
        \\frame .room; ztk::class .room add room
        \\frame .room.c; ztk::class .room.c add child
        \\frame .room.c.i; ztk::class .room.c.i add inner
        \\place .room -x 40 -y 40 -width 100 -height 60
        \\place .room.c -x 0 -y 20 -width 160 -height 20
        \\place .room.c.i -x 0 -y 0 -width 160 -height 10
        \\wm geometry . 200x140
        \\update
    );
    const img = h.head.image(h.win).?;
    const at = struct {
        fn f(i: @TypeOf(img), x: usize, y: usize) [3]u8 {
            return i.pixels[(y * i.width + x) * 4 ..][0..3].*;
        }
    }.f;
    const red = [3]u8{ 0xff, 0, 0 };
    const green = [3]u8{ 0, 0xff, 0 };
    const blue = [3]u8{ 0, 0, 0xff };
    // Inside the frame, that ends at x = 140: the child and its child.
    try t.expectEqual(green, at(img, 135, 65));
    try t.expectEqual(red, at(img, 135, 75));
    // The child goes past the right edge, so nothing of it shows there,
    // also not the part of its shadow that lies under it. At the left
    // edge the shadow reaches 20 px out of the frame.
    const white = [3]u8{ 0xff, 0xff, 0xff };
    for ([_]usize{ 145, 155 }) |x| for ([_]usize{ 50, 65, 75, 90 }) |y| try t.expectEqual(white, at(img, x, y));
    try t.expectEqual(blue, at(img, 25, 75));
    // A child that `translate` moves over the edge ends there in the same
    // way: its box in the layout is inside the frame.
    _ = try h.eval(
        \\ztk::style add { Frame.child { translate: 60px 0px } }
        \\place configure .room.c -width 100; update
    );
    const moved = h.head.image(h.win).?;
    try t.expectEqual(red, at(moved, 135, 75));
    try t.expectEqual(blue, at(moved, 90, 75));
    for ([_]usize{ 145, 155 }) |x| for ([_]usize{ 50, 65, 75, 90 }) |y| try t.expectEqual(white, at(moved, x, y));
    // `scale` and `rotate` map the child, and its ground and its shadow
    // end at the edge that it grows past. Over the top edge, which it does
    // not reach, the shadow shows.
    for ([_][:0]const u8{ "scale: 1.5; rotate: 0deg", "scale: 1; rotate: 45deg" }, 0..) |css, k| {
        var buf: [512]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "ztk::style add {{ Frame.child {{ translate: 0px 0px; {s} }} }}; place configure .room.c -x {d} -width 100; update", .{ css, @as(i32, if (k == 0) 0 else 40) }));
        const grown = h.head.image(h.win).?;
        for ([_]usize{ 145, 155 }) |x| for ([_]usize{ 50, 65, 75, 90 }) |y| try t.expectEqual(white, at(grown, x, y));
        if (k == 0) {
            try t.expectEqual(red, at(grown, 135, 75));
            for ([_]usize{ 25, 35 }) |x| try t.expectEqual(white, at(grown, x, 75));
            try t.expectEqual(blue, at(grown, 90, 32));
        }
    }
    // A child that grows and stays inside keeps its shadow on each side.
    _ = try h.eval("ztk::style add { Frame.child { scale: 1.5; rotate: 0deg } }; place configure .room.c -x 20 -width 60; update");
    const inside = h.head.image(h.win).?;
    try t.expectEqual(red, at(inside, 90, 75));
    try t.expectEqual(blue, at(inside, 145, 75));
    try t.expectEqual(blue, at(inside, 35, 75));
}

// A heading of a treeview draws a divider between two columns, and none
// after the last column (ztk#1317).
test "ttk2: the headings of a treeview have no divider after the last column" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Treeview::separator { background-color: #ff0000 }}
        \\ttk::treeview .t -columns {a b} -show headings -height 2
        \\.t column a -width 80 -stretch 0; .t column b -width 80 -stretch 0
        \\.t heading a -text A; .t heading b -text B
        \\pack .t -padx 20 -pady 20 -ipadx 60; update
    );
    const tv = h.app.find(".t").?;
    const img = h.head.image(h.win).?;
    // The most red runs on one line of the heading row, above its bottom line.
    var most: u32 = 0;
    var y: usize = @intCast(tv.geom.y + 2);
    while (y < @as(usize, @intCast(tv.geom.y + 18))) : (y += 1) {
        var runs: u32 = 0;
        var in = false;
        var x: usize = @intCast(tv.geom.x);
        while (x < @as(usize, @intCast(tv.geom.x + tv.geom.w))) : (x += 1) {
            const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
            const red = px[0] > 0xc0 and px[1] < 0x40 and px[2] < 0x40;
            if (red and !in) runs += 1;
            in = red;
        }
        most = @max(most, runs);
    }
    try std.testing.expectEqual(@as(u32, 1), most);
}

test "ttk: style gives the style of a widget in Tcl 9, and a pane at end is out of bounds" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::scale .h; ttk::scale .v -orient vertical -style my.Vertical.TScale; ttk::button .b; ttk::button .c -style Big.TButton; ttk::progressbar .p -orient vertical");
    try t.expectEqualStrings("Horizontal.TScale Vertical.my.Vertical.TScale TButton Big.TButton Vertical.TProgressbar", try h.eval("list [.h style] [.v style] [.b style] [.c style] [.p style]"));
    try t.expectEqualStrings("wrong # args: should be \".b style \"", try h.evalError(".b style x"));
    _ = try h.eval("ttk::panedwindow .pw");
    try t.expectEqualStrings("Managed window index \"end\" out of bounds", try h.evalError(".pw pane end"));
    try t.expectEqualStrings("Managed window index \"0\" out of bounds", try h.evalError(".pw forget 0"));
    try h.it.setTclVersion(.v8_6);
    try t.expectEqualStrings("Slave index end out of bounds", try h.evalError(".pw pane end"));
}

test "ttk: a tree view keeps the slack of Tk: the first layout keeps the widths, and 8.6 refits after a column change (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The columns ask for 600 pixels; the first layout has less. The
    // missing width goes to the slack, and the tree scrolls.
    _ = try h.eval("ttk::treeview .t -columns {a b}; pack .t -fill both -expand 1; wm geometry . 300x200; update");
    try t.expectEqualStrings("200 200 200", try h.eval("lmap c {#0 a b} {.t column $c -width}"));
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t xview] 1] < 1.0}"));
    // A drop empties the slack, so the next layout fits the columns.
    _ = try h.eval(".t drop; event generate .t <Configure>; wm geometry . 301x200; update");
    try t.expectEqualStrings("1", try h.eval("expr {[tcl::mathop::+ {*}[lmap c {#0 a b} {.t column $c -width}]] < 600}"));
    _ = try h.eval("destroy .t");
    // In Tk 8.6 a change of a column of a mapped tree empties the slack.
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval("ttk::treeview .t -columns {a b}; pack .t -fill both -expand 1; update");
    try t.expectEqualStrings("200 200 200", try h.eval("lmap c {#0 a b} {.t column $c -width}"));
    _ = try h.eval(".t column a -width 200; update");
    try t.expectEqualStrings("1", try h.eval("expr {[tcl::mathop::+ {*}[lmap c {#0 a b} {.t column $c -width}]] < 600}"));
}

test "ttk: the title rows and columns of a tree view stay in place, and see scrolls the others (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(
        \\ttk::treeview .t -columns {a b c} -height 5 -rowheight 20 -titleitems 1 -titlecolumns 1
        \\foreach c {#0 a b c} {.t column $c -width 200 -stretch 0}
        \\for {set i 0} {$i < 30} {incr i} {.t insert {} end -id r$i -text r$i -values {x y z}}
        \\pack .t; wm geometry . 300x160; update
        \\.t configure -rowheight 20; update
        \\set y0 [lindex [.t bbox r0] 1]; set x0 [lindex [.t bbox r0 #0] 0]
        \\.t yview moveto 1.0; .t xview moveto 1.0; update
    );
    // The title row and the title column keep their place.
    try t.expectEqualStrings("1 1", try h.eval("list [expr {[lindex [.t bbox r0] 1] == $y0}] [expr {[lindex [.t bbox r0 #0] 0] == $x0}]"));
    // see of a title row or column does not scroll.
    try t.expectEqualStrings("1 1", try h.eval("set v [.t yview]; set u [.t xview]; .t see r0 #0; update; list [expr {[.t yview] eq $v}] [expr {[.t xview] eq $u}]"));
    // see of another row puts it under the title row, and see of another
    // column puts it right of the title column.
    _ = try h.eval(".t see r1 a; update");
    try t.expectEqualStrings("1 1", try h.eval("list [expr {[lindex [.t bbox r1] 1] == $y0 + 20}] [expr {[lindex [.t bbox r1 a] 0] == $x0 + 200}]"));
    // A point in the band of the title row finds the title row.
    try t.expectEqualStrings("r0", try h.eval(".t identify item [expr {$x0 + 5}] [expr {$y0 + 5}]"));
}

test "ttk: a tree view takes the options of Tk 9.1 and checks the select mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -rowheight 40 -headingheight 30 -selecttype cell -striped 1 -titlecolumns 1 -titleitems 2 -selectmode multiple");
    try t.expectEqualStrings("40 30 cell 1 1 2 multiple", try h.eval("lmap o {-rowheight -headingheight -selecttype -striped -titlecolumns -titleitems -selectmode} {.t cget $o}"));
    try t.expectEqualStrings("bad selectmode \"x\": must be none, single, browse, extended, or multiple", try h.evalError(".t configure -selectmode x"));
    try t.expectEqualStrings("\"-1\" is out of range", try h.evalError(".t configure -titleitems -1"));
    try t.expectEqualStrings("Invalid column index \"zz\"", try h.evalError(".t column zz"));
    _ = try h.eval(".t configure -selectmode extended");
    try h.it.setTclVersion(.v8_6);
    try t.expectEqualStrings("bad selectmode \"x\": must be none, browse, or extended", try h.evalError(".t configure -selectmode x"));
    try t.expectEqualStrings("TCL LOOKUP INDEX selectmode x", try h.eval("catch {.t configure -selectmode x} m o; dict get $o -errorcode"));
}

test "ttk: the tree view walks its rows with the subcommands of Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t; foreach {p c} {{} a a a1 a a2 {} b b b1 {} c} {.t insert $p end -id $c}");
    _ = try h.eval(".t expand -recurse {}");
    try t.expectEqualStrings("a a1 a2 b b1 c", try h.eval(".t range a c"));
    try t.expectEqualStrings("c b1 b a2 a1 a", try h.eval(".t range c a"));
    try t.expectEqualStrings("a1 b b1 a2", try h.eval("list [.t after a] [.t after a2] [.t before c] [.t before b]"));
    _ = try h.eval(".t collapse b; .t hide a1");
    try t.expectEqualStrings("a a2 b c", try h.eval(".t range a c"));
    try t.expectEqualStrings("a a1 a2 b b1 c", try h.eval(".t range -hidden a c"));
    try t.expectEqualStrings("3 6 0 1 2 1", try h.eval("list [.t size {}] [.t size -hidden -recurse {}] [.t visible a1] [.t visible a2] [.t depth a2] [.t haschildren b]"));
    _ = try h.eval(".t detach b");
    try t.expectEqualStrings("b {b b1} 1", try h.eval("list [.t detached] [lsort [.t detached -all]] [.t detached b1]"));
    try t.expectEqualStrings("c a 2 {}", try h.eval("list [.t identifier {} last] [.t identifier {} end-1] [.t index {} end] [.t index {} -1]"));
    _ = try h.eval(".t insert before c -id x; .t move a after c");
    try t.expectEqualStrings("x c a", try h.eval(".t children {}"));
    try t.expectEqualStrings("cannot move before detached item", try h.evalError(".t move a before b"));
    try t.expectEqualStrings("detached item", try h.evalError(".t focus b"));
    try t.expectEqualStrings("bad index \"en\": must be first, last, end, end-n, m+n, m-n, or an index number >= 0", try h.evalError(".t identifier {} en"));
    _ = try h.eval(".t configure -columns {v}; .t set x #0 X v 1");
    try t.expectEqualStrings("{#0} X v 1", try h.eval(".t set x"));
    try h.it.setTclVersion(.v8_6);
    try t.expectEqualStrings("Display column #0 cannot be set", try h.evalError(".t set x #0 Y"));
}

test "ttk: the tree view selects items and cells as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -columns {x y}; foreach {p c} {{} a a a1 {} b {} c} {.t insert $p end -id $c}");
    _ = try h.eval(".t selection set a c");
    try t.expectEqualStrings("a a1 b c", try h.eval(".t selection"));
    _ = try h.eval(".t selection set -nohidden a c");
    try t.expectEqualStrings("a b c 3 0", try h.eval("list {*}[.t selection] [.t selection size] [.t selection has {a a1}]"));
    try t.expectEqualStrings("cannot select root item", try h.evalError(".t selection add {} a"));
    _ = try h.eval(".t cellselection set {a #0} {b y}");
    try t.expectEqualStrings("{a #0} {a x} {a y} {a1 #0} {a1 x} {a1 y} {b #0} {b x} {b y}", try h.eval(".t cellselection"));
    _ = try h.eval(".t cellselection remove {{a1 #0} {a1 x} {a1 y}}; .t delete b");
    try t.expectEqualStrings("3", try h.eval(".t cellselection size"));
    _ = try h.eval(".t configure -columns {z}");
    try t.expectEqualStrings("0", try h.eval(".t cellselection present"));
    _ = try h.eval(".t cellfocus {c #0}");
    try t.expectEqualStrings("{c #0} {}", try h.eval("list [.t cellfocus] [.t focus]"));
    _ = try h.eval(".t focus a");
    try t.expectEqualStrings("", try h.eval(".t cellfocus"));
    try t.expectEqualStrings("Cell id must be a list of two elements", try h.evalError(".t cellfocus x"));
}

test "ttk: the tree view searches and sorts items as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -columns {n}; foreach {id t n} {a apple 3 b banana 5 c cherry 3 d {} {}} {.t insert {} end -id $id -text $t -values [list $n]}; .t insert a end -id a1 -text bean");
    try t.expectEqualStrings("b", try h.eval(".t search {} -glob b*"));
    try t.expectEqualStrings("a1 b", try h.eval(".t search {} -all -recurse -hidden -glob b*"));
    try t.expectEqualStrings("a c", try h.eval(".t search {} -all -columns n 3"));
    try t.expectEqualStrings("c", try h.eval(".t search {} -backwards -columns n 3"));
    try t.expectEqualStrings("c a", try h.eval(".t search {} -start c -wraparound -columns n -integer -all 3"));
    try t.expectEqualStrings("{b n}", try h.eval(".t search {} -cell -columns n -integer 5"));
    try t.expectEqualStrings("ambiguous option \"-r\": must be -all, -ascii, -backwards, -cell, -columns, -dictionary, -exact, -forwards, -glob, -hidden, -integer, -nocase, -not, -real, -recurse, -recursive, -regexp, -start, -stop, -unicode, or -wraparound", try h.evalError(".t search {} -r x"));
    try t.expectEqualStrings("cannot start with root item", try h.evalError(".t search {} -start {} x"));
    _ = try h.eval(".t sort {} -column n -integer -ignoreempty -decreasing");
    try t.expectEqualStrings("b a c d", try h.eval(".t children {}"));
    _ = try h.eval(".t sort {}");
    try t.expectEqualStrings("d a b c", try h.eval(".t children {}"));
    try t.expectEqualStrings("no column specified", try h.evalError(".t sort {} -column"));
}

test "ttk: the tree view tags cells as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -columns {x y}; foreach id {a b} {.t insert {} end -id $id}");
    _ = try h.eval(".t tag cell add hot {{b y} {a x} {a #0}}; .t tag add hot b");
    try t.expectEqualStrings("{a #0} {a x} {b y}", try h.eval(".t tag cell has hot"));
    try t.expectEqualStrings("1 0", try h.eval("list [.t tag cell has hot {a x}] [.t tag cell has hot {b x}]"));
    _ = try h.eval(".t tag cell remove hot {a x}");
    try t.expectEqualStrings("{a #0} {b y}", try h.eval(".t tag cell has hot"));
    _ = try h.eval(".t delete a");
    try t.expectEqualStrings("{b y}", try h.eval(".t tag cell has hot"));
    _ = try h.eval(".t tag bind hot <Enter> {}; .t tag delete hot");
    try t.expectEqualStrings("{} {} {} {}", try h.eval("list [.t tag cell has hot] [.t tag has hot] [.t tag names] [.t tag bind hot]"));
    try t.expectEqualStrings("cannot tag root item", try h.evalError(".t tag cell add hot {{} #0}"));
    try t.expectEqualStrings("ambiguous command \"\": must be add, bind, cell, configure, delete, has, names, or remove", try h.evalError(".t tag {}"));
    _ = try h.eval(".t tag configure c -stripedbackground blue -padding {1 2}");
    try t.expectEqualStrings("blue {1 2}", try h.eval("list [.t tag configure c -stripedbackground] [.t tag configure c -padding]"));
    try t.expectEqualStrings("#0", try h.eval(".t column #0 -id"));
}

test "ttk: the keys of the tree view move items and cells as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -columns {x y}; foreach {p c} {{} a a a1 a a2 a a3 {} b} {.t insert $p end -id $c -open 1}; pack .t; update");
    const key = "proc k {name {state 0}} {::ztk::priv::treeview key .t $name $state}";
    _ = try h.eval(key);
    // Home and End go to the first and the last sibling; Control-Home to the first row.
    _ = try h.eval(".t focus a2; k home");
    try t.expectEqualStrings("a1", try h.eval(".t focus"));
    _ = try h.eval("k end");
    try t.expectEqualStrings("a3 a3", try h.eval("list [.t focus] [.t selection]"));
    _ = try h.eval("k home 4");
    try t.expectEqualStrings("a", try h.eval(".t focus"));
    // With Shift the focus stays and the range grows from the anchor.
    _ = try h.eval(".t selection set a2; .t selection anchor a2; .t focus a2; k down 1");
    // The move goes on from a, the row of the last key, as in wish 9.1.0.
    try t.expectEqualStrings("a2 {a1 a2}", try h.eval("list [.t focus] [.t selection]"));
    _ = try h.eval("k end 1");
    // The end of the range is a3, the last sibling, as in wish 9.1.0.
    try t.expectEqualStrings("a2 {a2 a3}", try h.eval("list [.t focus] [.t selection]"));
    _ = try h.eval("k end 5");
    try t.expectEqualStrings("a2 {a2 a3 b}", try h.eval("list [.t focus] [.t selection]"));
    // The cells.
    _ = try h.eval(".t configure -selecttype cell; .t cellfocus {a1 x}; k right");
    try t.expectEqualStrings("{a1 y} {{a1 y}}", try h.eval("list [.t cellfocus] [.t cellselection]"));
    _ = try h.eval("k home 1");
    try t.expectEqualStrings("{a1 y} {{a1 #0} {a1 x} {a1 y}}", try h.eval("list [.t cellfocus] [.t cellselection]"));
    _ = try h.eval("k end 4");
    try t.expectEqualStrings("{b y} {{b y}}", try h.eval("list [.t cellfocus] [.t cellselection]"));
}

test "ttk: the columns and the heights of the tree view as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::treeview .t -columns {x}");
    _ = try h.eval(".t column x -separator 1 -width -5");
    try t.expectEqualStrings("1 -5", try h.eval("list [.t column x -separator] [.t column x -width]"));
    try t.expectEqualStrings("expected boolean value but got \"no-bool\"", try h.evalError(".t column x -separator no-bool"));
    try t.expectEqualStrings("Invalid state name bogus", try h.evalError(".t heading x state bogus"));
    _ = try h.eval(".t heading x -image nosuch");
    try t.expectEqualStrings("nosuch", try h.eval(".t heading x -image"));
    _ = try h.eval(".t configure -style CheckTreeview");
    try t.expectEqualStrings("CheckTreeview", try h.eval(".t style"));
    // The row height follows a named font of the style.
    _ = try h.eval(".t configure -style {}; font create TvF -family Courier -size 10; ttk::style configure Treeview -rowheight 0 -font TvF; .t insert {} end -id a; pack .t; update");
    const small = try h.it.int(try h.it.eval(".t bbox a; .t cget -rowheight"));
    _ = try h.eval("font configure TvF -size 30; update");
    const big = try h.it.int(try h.it.eval(".t bbox a; .t cget -rowheight"));
    try t.expect(big > small);
}

test "ttk: a toggleswitch, its switch state, its variable, and the style of its size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "pack [ttk::toggleswitch .sw -variable sw -command {lappend ::log [.sw switchstate]}]; update; list [.sw switchstate] [.sw instate invalid] [.sw cget -style] [winfo class .sw]", "0 1 Toggleswitch2 Toggleswitch" },
        .{ "list [.sw toggle] $sw [.sw instate selected] [expr {[.sw get] == [.sw get max]}]", "1 1 1 1" },
        .{ "set sw 0; list [.sw switchstate] [expr {[.sw get] == [.sw get min]}] $::log", "0 1 1" },
        .{ "list [.sw switchstate 0] $::log", "{} 1" },
        .{ ".sw configure -text Wi-Fi -size 3; list [.sw cget -style] [.sw cget -size]", "ToggleswitchEx3 3" },
        .{ ".sw configure -style My.Toggleswitch1; list [.sw cget -style] [.sw cget -size]", "My.ToggleswitchEx1 1" },
        .{ ".sw set 1000; list [expr {[.sw get] == [.sw get max]}] [expr {[.sw xcoord] == [.sw xcoord [.sw get max]]}]", "1 1" },
        .{ ".sw state disabled; list [.sw toggle] [.sw switchstate]", "{} 0" },
    });
    try expectErrors(&h, &.{
        .{ ".sw switchstate maybe", "expected boolean value but got \"maybe\"" },
        .{ ".sw configure -size 4", "bad size \"4\": must be 1, 2, or 3" },
    });
}

test "ttk::progressbar: the text options of Tk 9.1 in Tcl 9.1 mode (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("unknown option \"-text\"", try h.eval("catch {ttk::progressbar .p8 -text x} m; set m"));
    try h.it.setTclVersion(.v9_1);
    // The expected texts are from progressbar.test 3.1 and 3.2 of Tk 9.1.
    try t.expectEqualStrings("{} {} {} {} {} {} 75p 100.0", try h.eval("ttk::progressbar .d; lmap o {-anchor -foreground -justify -style -text -wraplength -length -maximum} {.d cget $o}"));
    _ = try h.eval("ttk::progressbar .p; set h0 [winfo reqheight .p]; .p configure -text Hello -font {Helvetica 24}");
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqheight .p] > $h0 && [winfo reqheight .p] >= [font metrics {Helvetica 24} -linespace]}"));
    _ = try h.eval(".p configure -orient vertical");
    try t.expectEqualStrings("Hello", try h.eval(".p cget -text"));
    try t.expectEqualStrings("bad anchor \"x\": must be n, ne, e, se, s, sw, w, nw, center, or \"\"", try h.eval("catch {.p configure -anchor x} m; set m"));
}

test "ttk entry, combobox, and spinbox: the indexes and errors of wish (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::entry .e; ttk::combobox .c; ttk::label .l; .e insert end abc");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    const c86 = [_][2][]const u8{
        .{ ".e index {}", "0 3" },
        .{ ".c selection", "1 {wrong # args: should be \".c selection option ?arg ...?\"} {TCL WRONGARGS}" },
        .{ ".e cget -justify", "0 left" },
    };
    for (c86) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
    try h.it.setTclVersion(.v9_1);
    const c91 = [_][2][]const u8{
        .{ ".e index 99999999999999999999", "0 3" },
        .{ ".c current", "0 {}" },
        .{ ".c current {}", "1 {index \"\" out of range} {TTK COMBOBOX IDX_RANGE}" },
        .{ ".l configure -justify x", "1 {bad justification \"x\": must be left, right, center, or \"\"} {TCL LOOKUP INDEX justification x}" },
    };
    for (c91) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
}

test "ttk notebook, progressbar, and scale: the errors of wish (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::notebook .n; ttk::progressbar .p; ttk::scale .s; frame .f");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    const c86 = [_][2][]const u8{
        .{ ".n index .f", "1 {.f is not managed by .n} {TTK SLAVE MANAGER}" },
        .{ ".p step x", "1 {expected floating-point number but got \"x\"} {TCL VALUE NUMBER}" },
        .{ ".s set x", "1 {expected floating-point number but got \"x\"} {TCL VALUE NUMBER}" },
        .{ ".s get", "0 0" },
    };
    for (c86) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
    try h.it.setTclVersion(.v9_1);
    const c91 = [_][2][]const u8{
        .{ ".n index .f", "1 {.f is not managed by .n} {TTK MANAGED MANAGER}" },
        .{ ".n index {}", "1 {Managed window index \"\" out of bounds} {TTK MANAGED INDEX}" },
        .{ ".n insert", "1 {wrong # args: should be \".n insert index window ?-option value ...?\"} {TCL WRONGARGS}" },
        .{ ".s get", "0 0.0" },
    };
    for (c91) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
}

test "spinbox and ttk::spinbox: the errors of wish (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("spinbox .s; ttk::spinbox .t; entry .e");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    const c86 = [_][2][]const u8{
        .{ ".s invoke {}", "1 {ambiguous element \"\": must be none, buttondown, or buttonup} {TCL LOOKUP INDEX element {}}" },
        .{ ".s selection element x", "1 {bad selection element \"x\": must be none, buttondown, or buttonup} {TCL LOOKUP INDEX {selection element} x}" },
        .{ ".e selection {}", "1 {ambiguous selection option \"\": must be adjust, clear, from, present, range, or to} {TCL LOOKUP INDEX {selection option} {}}" },
        .{ ".t selection {}", "1 {ambiguous command \"\": must be clear, present, or range} {TCL LOOKUP INDEX command {}}" },
        .{ ".s configure -format x", "1 {bad spinbox format specifier \"x\"} {TK SPINBOX FORMAT_SANITY}" },
        .{ ".s configure -from 2 -to 1", "1 {-to value must be greater than -from value} {TK SPINBOX RANGE_SANITY}" },
        .{ ".s configure -disabledbackground {}", "0 {}" },
        .{ ".e configure -readonlybackground {}", "0 {}" },
        .{ ".t configure -format x", "0 {}" },
        .{ ".t cget -from", "0 0" },
    };
    for (c86) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
    try h.it.setTclVersion(.v9_1);
    const c91 = [_][2][]const u8{
        .{ ".s invoke x", "1 {bad element \"x\": must be buttondown, buttonup, or none} {TCL LOOKUP INDEX element x}" },
        .{ "ttk::spinbox .t9; .t9 cget -increment", "0 1.0" },
    };
    for (c91) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
}

test "ttk: the list of a combobox with no current value opens in Tcl 9 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("pack [ttk::combobox .cb -values {a b c}]; update idletasks");
    try t.expectEqualStrings("", try h.eval(".cb current"));
    _ = try h.eval("ttk::combobox::Post .cb");
    try t.expectEqualStrings("0 1", try h.eval("list [.cb.popdown.f.l curselection] [winfo ismapped .cb.popdown]"));
    _ = try h.eval("ttk::combobox::Unpost .cb; ttk::combobox::Scroll .cb 1");
    try t.expectEqualStrings("a", try h.eval(".cb get"));
}

test "ttk: the answers of wish 8.6 for #691: stop, step, selection, scale get, unset, panes, styles, validation, xview" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "ttk::progressbar .o; .o step 10; .o stop; .o cget -value", "0 0" },
        .{ "ttk::progressbar .o; .o step 1 2", "1 {wrong # args: should be \".o step ?stepAmount?\"} {TCL WRONGARGS}" },
        .{ "ttk::treeview .t; .t selection bogus a", "1 {bad selection operation \"bogus\": must be set, add, remove, or toggle} {TCL LOOKUP INDEX {selection operation} bogus}" },
        .{ "ttk::entry .e; .e selection from 0", "1 {bad command \"from\": must be clear, present, or range} {TCL LOOKUP INDEX command from}" },
        .{ "ttk::spinbox .e; .e selection element", "1 {bad command \"element\": must be clear, present, or range} {TCL LOOKUP INDEX command element}" },
        .{ "ttk::scale .v -variable sv; set sv 7; list [.v get] [.v cget -value]", "0 {7.0 7.0}" },
        .{ "ttk::checkbutton .c -variable cv; set cv 1; unset cv; .c state", "0 {selected alternate}" },
        .{ "ttk::panedwindow .p; ttk::frame .p.f; .p add .p.f -weight -1", "1 {-weight must be nonnegative} {TTK PANE WEIGHT}" },
        .{ "ttk::panedwindow .p; .p configure -orient horizontal", "1 {attempt to change read-only option} NONE" },
        .{ "ttk::style element create X3 from nosuch", "1 {theme \"nosuch\" doesn't exist} {TTK LOOKUP THEME nosuch}" },
        .{ "expr {\"\" in [ttk::style element names]}", "0 0" },
        .{ "ttk::entry .e -validate key -validatecommand {error boom}; list [catch {.e insert 0 a} m] $m [.e cget -validate]", "0 {1 boom none}" },
        .{ "ttk::entry .e; .e insert 0 [string repeat x 30]; .e xview", "0 {0.0 0.0}" },
        .{ "ttk::treeview .t -columns {a b}; .t insert {} end -id I1 -text xyz -values {1 2}; pack .t; update; list [.t identify 30 30] [.t identify 300 30]", "0 {{item I1 text} {cell I1 #1}}" },
        .{ "ttk::treeview .t; .t focus a b", "1 {wrong # args: should be \".t focus ?newFocus?\"} {TCL WRONGARGS}" },
        .{ "ttk::treeview .t; .t tag configure", "1 {wrong # args: should be \".t tag configure tagName ?-option ?value ...??\"} {TCL WRONGARGS}" },
        .{ "ttk::labelframe .l -text Hello; pack .l; update; list [winfo reqwidth .l] [winfo reqheight .l]", "0 {1 1}" },
        .{ "labelframe .l -text Hello -width 30; pack .l; update; list [winfo reqwidth .l] [winfo reqheight .l]", "0 {30 1}" },
        .{ "ttk::notebook .n; .n add [ttk::frame .n.f]; .n tab 0 -state bogus", "1 {bad state \"bogus\": must be normal, disabled, or hidden} {TCL LOOKUP INDEX state bogus}" },
        .{ "ttk::style theme use nosuch", "1 {theme \"nosuch\" doesn't exist} {TTK LOOKUP THEME nosuch}" },
        // ttk::setTheme records the theme in ttk::currentTheme, which the
        // theme_use of Python's tkinter reads (ztk#885).
        .{ "set t0 [ttk::style theme use]; ttk::setTheme clam; set r [list $ttk::currentTheme [ttk::style theme use]]; ttk::setTheme $t0; set r", "0 {clam clam}" },
        .{ "entry .e; .e insert 0 abc; .e xview", "0 {0.0 0.3333333333333333}" },
    };
    for (cases) |c| {
        var buf: [512]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "foreach w [winfo children .] {{destroy $w}}; unset -nocomplain sv cv; set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try std.testing.expectEqualStrings(c[1], try h.eval(s));
    }
}

test "ttk: -length and -padding ask for the sizes of Tk 8.6 (#691)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const a = try h.eval("ttk::scale .s -length 200; ttk::progressbar .p -length 150; ttk::treeview .t -height 2; pack .s .p .t; update; set w0 [winfo reqheight .t]; .t configure -padding 10; update; list [winfo reqwidth .s] [winfo reqwidth .p] [expr {[winfo reqheight .t] - $w0}]");
    try std.testing.expectEqualStrings("200 150 20", a);
}

const types_script =
    \\foreach {i st o} {1 Ring.TProgressbar horizontal 2 Spinner.TProgressbar horizontal 3 Segments.Horizontal.TProgressbar horizontal 4 Line.Horizontal.TProgressbar horizontal 5 Segments.Vertical.TProgressbar vertical} {
    \\  ttk::progressbar .d$i -style $st -orient $o -value 40 -length 80
    \\  ttk::progressbar .n$i -style $st -orient $o -mode indeterminate -value 30 -length 80
    \\  grid .d$i -row 0 -column $i -padx 6 -pady 6; grid .n$i -row 1 -column $i -padx 6 -pady 6
    \\}
    \\update
;

fn typesShot(dark: bool, name: []const u8) !void {
    var h: Harness = undefined;
    try h.initExamples(dark);
    defer h.deinit();
    _ = try h.eval(types_script);
    try h.update();
    try @import("../testing.zig").expectGolden(name, h.head.image(h.win).?, .{});
}

test "ttk::progressbar: the types ring, spinner, segments, and line (#2447)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const r = try h.eval(types_script ++ "\nlist [winfo reqwidth .d1] [winfo reqheight .d1] [winfo reqwidth .d2] [winfo class .d3] [ttk::style layout Horizontal.Ring.TProgressbar] [.d4 cget -style]");
    try std.testing.expectEqualStrings("80 80 80 TProgressbar {Ring.Progressbar.trough -sticky nswe -children {Ring.Progressbar.pbar -sticky nswe}} Line.Horizontal.TProgressbar", r);
    try typesShot(false, "progressbar-types-light");
    try typesShot(true, "progressbar-types-dark");
}

test "ttk::notebook: the -image and -compound of a tab set its size as in Tk 8.6 (#691)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // wish 8.6.16 gives "20 34 0": the compound left adds the image and a
    // gap of 4 pixels to the text, and the compound top the same in height.
    const r = try h.eval(
        \\image create photo im -width 16 -height 30
        \\set r {}
        \\foreach c {text image left top} {ttk::notebook .n; ttk::frame .n.a; .n add .n.a -text Tab -image im -compound $c; pack .n; update; lappend r [winfo reqwidth .n] [winfo reqheight .n]; destroy .n}
        \\lassign $r tw th iw ih lw lh pw ph
        \\list [expr {$lw - $tw}] [expr {$ph - $th}] [expr {$lh - $ih}]
    );
    try std.testing.expectEqualStrings("20 34 0", r);
}

test "scale and ttk::scale: a disabled scale is faded (#775)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const r = try h.eval(
        \\scale .a -orient horizontal -length 100; scale .b -orient horizontal -length 100 -state disabled
        \\ttk::scale .c -length 100; ttk::scale .d -length 100 -state disabled
        \\pack .a .b .c .d; update
        \\list [expr {[ztk::snapshot .a] eq [ztk::snapshot .b]}] [expr {[ztk::snapshot .c] eq [ztk::snapshot .d]}]
    );
    try std.testing.expectEqualStrings("0 0", r);
}

test "ttk2: the combobox keeps the index of one of two equal values, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::combobox .c -values {b b a}; pack .c; update");
    const cases = [_][2][]const u8{
        .{ ".c current 1; .c current", "1" },
        .{ ".c set b; .c current", "1" },
        .{ ".c current 0; .c current", "0" },
        .{ ".c current 1; .c set zz; .c current; .c set b; .c current", "0" },
        .{ ".c current 1; .c configure -values {q r b b}; .c current", "2" },
        .{ ".c current 3; .c delete 0 end; .c insert 0 b; .c current", "3" },
        .{ ".c configure -values {{} {} x}; .c current 1; .c current", "1" },
        // A list with fewer values does not forget the index.
        .{ ".c configure -values {b b a}; .c current 1; .c configure -values q; .c configure -values {b b}; .c current", "1" },
        // The list opens on the row, and Return selects the row.
        .{ ".c configure -values {b b a}; .c current 1; focus .c; update; event generate .c <Down>; event generate .c <Return>; update; .c current", "1" },
        .{ ".c current 0; event generate .c <Down>; event generate .c <Down>; event generate .c <Return>; update; .c current", "1" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "ttk2: an error of a trace of -textvariable is the error of current of a combobox (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::combobox .c -values {a b c} -textvariable v; pack .c; trace add variable v write {error boom; list}");
    try std.testing.expectEqualStrings("can't set \"v\": boom", try h.evalError(".c current 1"));
    try std.testing.expectEqualStrings("b b 1", try h.eval("list [.c get] $v [.c current]"));
    // `set` gives no error, as in wish.
    try std.testing.expectEqualStrings("0 c", try h.eval("list [catch {.c set c}] [.c get]"));
}

test "ttk2: the wheel steps a ttk::spinbox in the themes of Tk only (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::spinbox .s -from 0 -to 10; pack .s; update; proc wheel {args} {.s set 5; foreach d $args {event generate .s <MouseWheel> -delta $d -x 5 -y 5}; update; .s get}");
    // The modern look keeps the value.
    try std.testing.expectEqualStrings("5", try h.eval("wheel 120"));
    _ = try h.eval("ttk::style theme use clam; update");
    const cases = [_][3][]const u8{
        .{ "wheel 120", "6", "6" },
        .{ "wheel -120", "4", "4" },
        .{ "wheel 240", "6", "7" },
        .{ "wheel -360", "4", "2" },
        // The parts of a step add up, and a turn back starts again.
        .{ "wheel 60 40", "5", "5" },
        .{ "wheel 40", "6", "6" },
        .{ "wheel 80 -80", "5", "5" },
        .{ "wheel -60", "4", "4" },
        .{ ".s state disabled; set r [wheel 120]; .s state !disabled; set r", "5", "5" },
        .{ ".s state readonly; set r [wheel 120]; .s state !readonly; set r", "6", "6" },
        .{ ".s configure -values {a b c d}; .s set b; event generate .s <MouseWheel> -delta 120; set r [.s get]; .s configure -values {}; set r", "c", "c" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try h.eval(c[0]));
    try h.it.setTclVersion(.v9_1);
    for (cases) |c| try std.testing.expectEqualStrings(c[2], try h.eval(c[0]));
}
