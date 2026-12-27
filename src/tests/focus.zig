//! Tests of the keyboard focus and the traversal. The expected texts
//! are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("foreach n {a b c} { frame .$n -takefocus 1 -width 10 -height 10 }; frame .n -takefocus 0 -width 10 -height 10; grid .a .n .b .c; set log {}; update");
}

fn log(h: *Harness) ![]const u8 {
    return h.eval("set log");
}

test "focus: set, read, and errors" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .a");
    try t.expectEqualStrings(".a", try h.eval("focus"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("focus .zz"));
    try t.expectEqualStrings("bad option \"-foo\": must be -displayof, -force, or -lastfor", try h.evalError("focus -foo .a"));
    try t.expectEqualStrings("wrong # args: should be \"focus -force window\"", try h.evalError("focus -force"));
    _ = try h.eval("focus -force .b");
    try t.expectEqualStrings(".b", try h.eval("focus -displayof .a"));
    try t.expectEqualStrings(".b", try h.eval("focus -lastfor .a"));
}

test "focus: events and the state bit" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .a <FocusOut> {lappend log out-a}; bind .a <FocusIn> {lappend log in-a}; bind .b <FocusIn> {lappend log in-b}");
    // The events go at the next pass of the loop, as in Tk.
    _ = try h.eval("focus .a; focus .b; update");
    try t.expectEqualStrings("in-a out-a in-b", try log(&h));
    _ = try h.eval("ztk::style add {Frame:focus { background-color: #123456 }}");
    var buf: [7]u8 = undefined;
    h.app.ensureStyle(h.app.find(".b").?);
    try t.expectEqualStrings("#123456", h.app.find(".b").?.style.background.formatTk(&buf));
    try t.expect(!h.app.find(".a").?.state.focus);
}

test "focus: the events of a move carry the detail of X, up and down the tree (ztk#1851)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // The sequences of the Tk 8.6.16 test binary for the same moves.
    _ = try h.eval("frame .f; frame .f.g; frame .g -takefocus 1; grid .f .g; pack .f.g; toplevel .t; frame .t.e; pack .t.e; bind all <FocusIn> {lappend log [list in %W %d]}; bind all <FocusOut> {lappend log [list out %W %d]}; focus .a; update; set log {}");
    _ = try h.eval("focus .f.g; update");
    try t.expectEqualStrings("{out .a NotifyNonlinear} {in .f NotifyNonlinearVirtual} {in .f.g NotifyNonlinear}", try log(&h));
    _ = try h.eval("set log {}; focus .f; update");
    try t.expectEqualStrings("{out .f.g NotifyAncestor} {in .f NotifyInferior}", try log(&h));
    _ = try h.eval("set log {}; focus .f.g; update");
    try t.expectEqualStrings("{out .f NotifyInferior} {in .f.g NotifyAncestor}", try log(&h));
    _ = try h.eval("set log {}; focus .; update");
    try t.expectEqualStrings("{out .f.g NotifyAncestor} {out .f NotifyVirtual} {in . NotifyInferior}", try log(&h));
    _ = try h.eval("focus .f.g; update; set log {}; focus -force .t.e; update");
    try t.expectEqualStrings("{out .f.g NotifyNonlinear} {out .f NotifyNonlinearVirtual} {out . NotifyNonlinearVirtual} {in .t NotifyNonlinearVirtual} {in .t.e NotifyNonlinear}", try log(&h));
    // A deleted focus window gives the focus to its toplevel.
    _ = try h.eval("focus -force .f.g; update; set log {}; destroy .f.g; update");
    try t.expectEqualStrings("{out .f NotifyVirtual} {in . NotifyInferior}", try log(&h));
}

test "focus: key events go to the focus widget, or to the toplevel" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .a <Key> {lappend log a:%K:%A}; bind . <Key> {lappend log top:%K}");
    try h.head.press(h.win, "x");
    try h.update();
    try t.expectEqualStrings("top:x", try log(&h));
    _ = try h.eval("set log {}; focus .a");
    try h.head.press(h.win, "x");
    try h.update();
    // The widget binding runs first, then the toplevel tag.
    try t.expectEqualStrings("a:x:x top:x", try log(&h));
}

test "focus: traversal" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings(".b", try h.eval("tk_focusNext .a"));
    try t.expectEqualStrings(".a", try h.eval("tk_focusNext .c"));
    try t.expectEqualStrings(".c", try h.eval("tk_focusPrev .a"));
    try t.expectEqualStrings(".a", try h.eval("tk_focusPrev .b"));
    try t.expectEqualStrings("wrong # args: should be \"tk_focusNext w\"", try h.evalError("tk_focusNext"));
    _ = try h.eval("focus .a");
    try h.head.press(h.win, "Tab");
    try h.update();
    try t.expectEqualStrings(".b", try h.eval("focus"));
    h.head.setMods(.{ .shift = true });
    try h.head.press(h.win, "Tab");
    try h.update();
    h.head.setMods(.{});
    try t.expectEqualStrings(".a", try h.eval("focus"));
    _ = try h.eval("bind .a <Key-Tab> {break}");
    try h.head.press(h.win, "Tab");
    try h.update();
    try t.expectEqualStrings(".a", try h.eval("focus"));
    // A disabled widget and an unmapped widget are not results.
    _ = try h.eval("frame .d -takefocus 1; grid .d; update");
    try t.expectEqualStrings(".d", try h.eval("tk_focusNext .c"));
    _ = try h.eval("grid forget .d; update");
    try t.expectEqualStrings(".a", try h.eval("tk_focusNext .c"));
    _ = try h.eval("label .l -takefocus 1 -state disabled; grid .l; update");
    try t.expectEqualStrings(".a", try h.eval("tk_focusNext .c"));
    _ = try h.eval(".l configure -state normal");
    try t.expectEqualStrings(".l", try h.eval("tk_focusNext .c"));
}

test "focus: the window loses and gets the keyboard" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .b; update; bind .b <FocusIn> {lappend log in}");
    h.head.setFocused(h.win, false);
    try h.update();
    try t.expectEqualStrings("", try h.eval("focus"));
    try t.expectEqualStrings(".b", try h.eval("focus -lastfor ."));
    try t.expect(h.app.root.?.state.background);
    h.head.setFocused(h.win, true);
    try h.update();
    try t.expectEqualStrings(".b", try h.eval("focus"));
    try t.expectEqualStrings("in", try log(&h));
    try t.expect(!h.app.root.?.state.background);
}

test "focus: a deleted focus widget leaves no pointer" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("focus .b; destroy .b");
    try t.expectEqualStrings(".", try h.eval("focus -lastfor ."));
    _ = try h.eval("bind . <Key> {lappend log top}");
    try h.head.press(h.win, "x");
    try h.update();
    try t.expectEqualStrings("top", try log(&h));
}

/// The RGB of a pixel of the image of the window of the harness.
fn rgb(h: *Harness, x: i32, y: i32) [3]u8 {
    const img = h.head.image(h.win).?;
    const i = (@as(usize, @intCast(y)) * img.width + @as(usize, @intCast(x))) * 4;
    return .{ img.pixels[i], img.pixels[i + 1], img.pixels[i + 2] };
}

fn num(h: *Harness, script: []const u8) !i32 {
    return std.fmt.parseInt(i32, try h.eval(script), 10);
}

test "focus: a label made after its entry, flush in a grid row, leaves the outline of the entry visible" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The rows of the helper of the sites (ztk#737): the entry exists
    // before its label, so the label paints after it, and the two cells
    // touch with no -padx.
    // A theme can draw the outline outside of the entry.
    _ = try h.eval("ztk::style add {Entry:focus { outline: 2px solid #ff0000; outline-offset: 0px; transition: none; }}");
    _ = try h.eval(
        \\wm geometry . 300x80
        \\ttk::frame .f -padding 10
        \\pack .f -fill both -expand 1
        \\ttk::entry .f.t
        \\ttk::label .f.l -text Target -width 8
        \\grid .f.l .f.t -sticky ew
        \\grid columnconfigure .f 1 -weight 1
        \\update
    );
    try h.update();
    const x = try num(&h, "winfo rootx .f.t");
    const mid = try num(&h, "winfo rooty .f.t") + @divTrunc(try num(&h, "winfo height .f.t"), 2);
    const lx = try num(&h, "winfo rootx .f.l");
    // The label meets the entry, and its background is the pixel left of
    // the entry with no focus.
    try t.expectEqual(x, lx + try num(&h, "winfo width .f.l"));
    const plain = rgb(&h, x - 1, mid);
    _ = try h.eval("focus -force .f.t; update");
    try h.update();
    // The outline left of the entry shows over the label.
    try t.expect(!std.mem.eql(u8, &rgb(&h, x - 1, mid), &plain));
    try t.expectEqualSlices(u8, &rgb(&h, x + try num(&h, "winfo width .f.t"), mid), &rgb(&h, x - 1, mid));
}

test "focus: the outline of an entry flush with its frames shows on each side" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Entry:focus { outline: 2px solid #ff0000; outline-offset: 0px; transition: none; }}");
    // An entry flush in a frame flush in a frame, and an entry in a window
    // item at the left edge of a canvas.
    _ = try h.eval(
        \\wm geometry . 300x160
        \\ttk::frame .f -padding 10
        \\pack .f -fill both -expand 1
        \\ttk::frame .f.b
        \\ttk::frame .f.b.a
        \\ttk::entry .f.b.a.e
        \\pack .f.b.a.e -fill x
        \\pack .f.b.a -fill x
        \\pack .f.b -fill x
        \\canvas .f.c -height 60 -highlightthickness 0 -background #808080
        \\ttk::entry .f.c.e
        \\.f.c create window 0 10 -window .f.c.e -anchor nw -width 100
        \\pack .f.c -fill x -pady 20
        \\update
        \\focus -force .f.b.a.e
        \\update
    );
    try h.update();
    const x = try num(&h, "winfo rootx .f.b.a.e");
    const y = try num(&h, "winfo rooty .f.b.a.e");
    const w = try num(&h, "winfo width .f.b.a.e");
    const mid = y + @divTrunc(try num(&h, "winfo height .f.b.a.e"), 2);
    // The background of the frame, away from the entry.
    const bg = rgb(&h, 3, mid);
    // The outline is outside the box of the entry on the left and on the
    // right, where the frames end. Before the fix, the frames clipped it.
    try t.expect(!std.mem.eql(u8, &rgb(&h, x - 1, mid), &bg));
    try t.expect(!std.mem.eql(u8, &rgb(&h, x + w, mid), &bg));
    // A canvas keeps a window item inside its box: the outline of an entry
    // at the left edge of the canvas does not reach out of the canvas.
    _ = try h.eval("focus -force .f.c.e; update");
    try h.update();
    const cx = try num(&h, "winfo rootx .f.c");
    const cmid = try num(&h, "winfo rooty .f.c.e") + @divTrunc(try num(&h, "winfo height .f.c.e"), 2);
    try t.expectEqualSlices(u8, &rgb(&h, 3, cmid), &rgb(&h, cx - 1, cmid));
}

test "focus: an outline shows over a neighbor and stays below a widget that lies above (#2571)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const red = [3]u8{ 255, 0, 0 };
    const green = [3]u8{ 0, 255, 0 };
    const blue = [3]u8{ 0, 0, 255 };
    _ = try h.eval(
        \\ztk::style add {
        \\    Frame.ring { outline: 6px solid #ff0000; }
        \\    Frame.next { background: #00ff00; }
        \\    Frame.panel { background: #0000ff; }
        \\}
        \\wm geometry . 200x100
        \\foreach c {ring next panel} { frame .$c -width 40 -height 40; ztk::class .$c add $c }
        \\place .ring -x 40 -y 30 -width 40 -height 40
        \\place .next -x 80 -y 30 -width 40 -height 40
        \\place .panel -x 60 -y 0 -width 140 -height 50
        \\raise .panel; update
    );
    try h.update();
    // The panel covers the upper half of the ring at its right side, and
    // the neighbor does not cover the lower half.
    try t.expectEqualSlices(u8, &blue, &rgb(&h, 82, 40));
    try t.expectEqualSlices(u8, &red, &rgb(&h, 82, 60));
    try t.expectEqualSlices(u8, &green, &rgb(&h, 100, 60));
    try t.expectEqualSlices(u8, &red, &rgb(&h, 37, 40));
    // The ring lies above a panel below it.
    _ = try h.eval("lower .panel; update");
    try h.update();
    try t.expectEqualSlices(u8, &red, &rgb(&h, 82, 40));
    // A panel of `place` over widgets of another manager lies above them,
    // also where it covers the ring and not the box.
    _ = try h.eval("place forget .ring; place forget .next; grid .ring .next -pady 30; raise .panel; update; place .panel -x [expr {[winfo x .ring] + 42}] -y 0 -width 140 -height 50; update");
    try h.update();
    const edge = try num(&h, "expr {[winfo rootx .ring] + 43}");
    try t.expectEqualSlices(u8, &blue, &rgb(&h, edge, 40));
    try t.expectEqualSlices(u8, &red, &rgb(&h, edge, 60));
}

test "focus: the toplevel gets the focus of a destroyed widget, and an option can be short (#699)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; entry .f.e; pack .f .f.e; focus .f.e; update");
    try t.expectEqualStrings(".f.e", try h.eval("focus"));
    _ = try h.eval("destroy .f");
    try t.expectEqualStrings(".", try h.eval("focus"));
    try t.expectEqualStrings(".", try h.eval("focus -l ."));
    _ = try h.eval("toplevel .t; entry .t.e; pack .t.e; focus .t.e; update; destroy .t");
    try t.expectEqualStrings("", try h.eval("focus"));
}

test "focus: the fields that an event does not have give ??, and %i the window id (#699)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 10 -height 10; pack .f; update; bind .f <1> {set ::r [list %c %p %a %B %m %o [expr {%i == [winfo id %W]}]]}; event generate .f <1>");
    try t.expectEqualStrings("?? ?? ?? ?? ?? ?? 1", try h.eval("set ::r"));
}

test "focus: place takes an infinite -relx, and pack gives the code of a bad side (#699)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("inf", try h.eval("frame .a; place .a -relx inf; update; dict get [place info .a] -relx"));
    try t.expectEqualStrings("TCL LOOKUP INDEX side middle", try h.eval("frame .b; catch {pack .b -side middle} m o; dict get $o -errorcode"));
    try t.expectEqualStrings("TCL LOOKUP INDEX option bogus", try h.eval("catch {pack bogus .b} m o; dict get $o -errorcode"));
    try t.expectEqualStrings("expected boolean value but got \"x\"", try h.evalError("toplevel .t; wm attributes .t -zoomed x"));
}

test "focus: two widgets never share the id of winfo id (#2316)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("1", try h.eval("set ids {}; for {set i 0} {$i < 200} {incr i} { frame .f$i; lappend ids [winfo id .f$i]; destroy .f$i }; frame .last; expr {[llength [lsort -unique [lappend ids [winfo id .last]]]] == 201}"));
    // The error of Tk on X11: Windows has its own.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("window \".plain\" doesn't have -container option set", try h.evalError("frame .plain; toplevel .use4 -use [winfo id .plain]"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

test "focus: the errors of pack, grid, place, focus, grab, event, and wm have the codes of Tk (#699)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval("frame .w; pack .w; frame .w.g; grid .w.g; frame .p; toplevel .t; proc code {s} {catch {uplevel #0 $s} r o; dict get $o -errorcode}");
    const cases = [_][2][]const u8{
        .{ "grab current .nope", "TK LOOKUP WINDOW .nope" },
        .{ "grid .w.f.a 3", "TK LOOKUP WINDOW .w.f.a" },
        .{ "grid .w.g 3", "TK GRID SHORTCUT_USAGE" },
        .{ "grid slaves .w -row -1", "TK GRID NEG_INDEX" },
        .{ "grid .w.g -bogus 1", "TCL LOOKUP INDEX option -bogus" },
        .{ "grid .w.g -sticky q", "TK VALUE STICKY" },
        .{ "pack .w -fill sideways", "TK VALUE FILL" },
        .{ "pack .w -anchor zz", "TCL LOOKUP INDEX anchor zz" },
        .{ "pack .w -padx -1", "TK VALUE PADDING DIST" },
        .{ "pack .p; grid .p", "TK GEOMETRY FIGHT" },
        .{ "place .p -bordermode q", "TCL LOOKUP INDEX bordermode q" },
        .{ "focus -bogus .", "TCL LOOKUP INDEX option -bogus" },
        .{ "grab -bogus .", "TCL LOOKUP INDEX option -bogus" },
        .{ "bind . <Bogus> x", "TK EVENT KEYSYM" },
        .{ "event generate .p <Key> -keysym nosuch", "TK LOOKUP KEYSYM nosuch" },
        .{ "wm state . bogus", "TCL LOOKUP INDEX argument bogus" },
        .{ "wm positionfrom .t bad", "TCL LOOKUP INDEX argument bad" },
        .{ "wm transient .t .t", "TK WM TRANSIENT SELF" },
        .{ "wm bogus .", "TCL LOOKUP INDEX option bogus" },
    };
    for (cases) |c| {
        const s = try std.fmt.allocPrint(t.allocator, "code {{{s}}}", .{c[0]});
        defer t.allocator.free(s);
        const got = try h.eval(s);
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("{s}\n", .{c[0]});
            return e;
        };
    }
}

test "focus: -force brings the window to the front in the macOS look, as wish (ztk#699)" {
    var h: Harness = .unset;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("toplevel .g; entry .e; pack .e; update");
    try std.testing.expectEqualStrings("1", try h.eval("wm stackorder .g isabove ."));
    _ = try h.eval("focus -force .e; update");
    try std.testing.expectEqualStrings("0", try h.eval("wm stackorder .g isabove ."));
}

// ztk#2442: a click on a classic button keeps the focus on the entry, as
// in Tk, so the keyboard of the screen stays. The classic scale, check,
// and radio button do the same; a ttk::button takes the focus, as in
// wish 8.6.
test "focus: a click on a button keeps the focus of an entry, as in Tk (ztk#2442)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc click {w} {
        \\    set x [expr {[winfo rootx $w] - [winfo rootx .] + 5}]
        \\    set y [expr {[winfo rooty $w] - [winfo rooty .] + 5}]
        \\    ztk::inject . press 1 $x $y
        \\    ztk::inject . release 1 $x $y
        \\    update
        \\}
        \\proc try {kind} {
        \\    destroy .e .b
        \\    entry .e
        \\    if {$kind in {button checkbutton radiobutton ttk::button}} {
        \\        $kind .b -text Show -command {lappend ::in [focus]}
        \\    } else {$kind .b}
        \\    pack .e .b
        \\    update
        \\    focus -force .e
        \\    update
        \\    click .b
        \\    focus
        \\}
        \\set ::in {}
    );
    try t.expectEqualStrings(".e", try h.eval("try button"));
    // The command of the button sees the focus of the entry too.
    try t.expectEqualStrings(".e", try h.eval("set ::in"));
    try t.expectEqualStrings(".e", try h.eval("try checkbutton"));
    try t.expectEqualStrings(".e", try h.eval("try radiobutton"));
    try t.expectEqualStrings(".e", try h.eval("try scale"));
    try t.expectEqualStrings(".b", try h.eval("try ttk::button"));
    // -takefocus does not change it.
    try t.expectEqualStrings(".e", try h.eval("destroy .b; button .b -text Show -takefocus 1; pack .b; update; focus -force .e; update; click .b; focus"));
}

test "focus: Tab into an entry selects its text and sends the traversal events, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc run {c {opts {}}} {
        \\    button .b; $c .e {*}$opts; button .z
        \\    if {$opts eq {}} {.e insert 0 hello} else {.e set hello}
        \\    pack .b .e .z; .e icursor 2; focus .b; update
        \\    set r {}
        \\    foreach {w ev} {.b <Tab> .z <Shift-Tab>} {
        \\        event generate $w $ev; update
        \\        lappend r [focus] [.e selection present] [.e index insert]
        \\        .e selection clear; .e icursor 2; focus .z; update
        \\    }
        \\    focus .e; update; lappend r [.e selection present]
        \\    destroy .b .e .z
        \\    return $r
        \\}
    );
    for ([_][]const u8{ "entry", "spinbox", "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c| {
        var buf: [64]u8 = undefined;
        try t.expectEqualStrings(".e 1 5 .e 1 5 0", try h.eval(try std.fmt.bufPrint(&buf, "run {s}", .{c})));
    }
    // A readonly combobox gets no selection.
    try t.expectEqualStrings(".e 0 2 .e 0 2 0", try h.eval("run ttk::combobox {-state readonly}"));
    _ = try h.eval("button .b; ttk::entry .e; pack .b .e; set log {}; foreach w {.b .e} {bind $w <<TraverseIn>> {lappend log in%W [focus]}; bind $w <<TraverseOut>> {lappend log out%W [focus]}}; focus .b; update; event generate .b <Tab>; update");
    try t.expectEqualStrings("out.b .b in.e .e", try h.eval("set log"));
    // `break` in a binding of <<TraverseIn>> keeps the class binding away.
    try t.expectEqualStrings("0 1 2", try h.eval("focus .b; update; .e insert 0 ab; set old [bind .e <<TraverseIn>>]; bind .e <<TraverseIn>> break; event generate .b <Tab>; update; set r [.e selection present]; bind .e <<TraverseIn>> $old; focus .b; update; event generate .b <Tab>; update; lappend r [.e selection present] [.e index insert]"));
    // A handler can destroy the target.
    _ = try h.eval("focus .b; update; bind .b <<TraverseOut>> {destroy .e}; event generate .b <Tab>; update");
}
