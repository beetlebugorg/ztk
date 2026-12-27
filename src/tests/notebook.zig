//! Tests of `ttk::notebook`: the options, the subcommands and their
//! messages, `<<NotebookTabChanged>>`, the hide and the forget of the
//! selected tab, tab changes with the pointer and the keys, the traversal
//! of `ttk::notebook::enableTraversal`, the slide of the indicator, and
//! the sides and the ends of `-tabposition`.
//! The expected texts are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const notebook = @import("../ttk/notebook.zig");
const t = std.testing;

fn expectCases(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.evalError(c[0])) catch |e| {
        std.debug.print("case: {s}\n", .{c[0]});
        return e;
    };
}

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("case: {s}\n", .{c[0]});
        return e;
    };
}

test "notebook: the options, the subcommands, and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::notebook .n; ttk::frame .n.a -width 100 -height 60; ttk::frame .n.b; ttk::frame .n.c; .n add .n.a -text One; .n add .n.b -text Two -underline 0");
    try expectEvals(&h, &.{
        .{ ".n configure -padding", "-padding padding Padding {} {}" },
        .{ ".n configure -takefocus", "-takefocus takeFocus TakeFocus ttk::takefocus ttk::takefocus" },
        .{ ".n tab .n.a", "-padding 0 -sticky nsew -state normal -text One -image {} -compound {} -underline -1" },
        .{ ".n tab 0 -text", "One" },
        .{ ".n index end", "2" },
        .{ ".n index current", "0" },
        .{ ".n index .n.b", "1" },
        .{ ".n index @5,5", "" },
        .{ ".n select", ".n.a" },
        .{ ".n tabs", ".n.a .n.b" },
        .{ "winfo manager .n.a", "notebook" },
        .{ "bindtags .n", ".n TNotebook . all" },
    });
    try expectCases(&h, &.{
        .{ ".n bogus", "bad command \"bogus\": must be add, configure, cget, forget, hide, identify, index, insert, instate, select, state, tab, or tabs" },
        .{ ".n add", "wrong # args: should be \".n add window ?-option value ...?\"" },
        .{ ".n add .n.c -bogus 1", "unknown option \"-bogus\"" },
        .{ ".n add .n.c -state x", "bad state \"x\": must be normal, disabled, or hidden" },
        .{ ".n add .n.c -sticky q", "Bad -sticky specification q" },
        .{ ".n forget", "wrong # args: should be \".n forget tab\"" },
        .{ ".n forget 9", "Slave index 9 out of bounds" },
        .{ ".n forget .x", "Invalid slave specification .x" },
        .{ ".n hide", "wrong # args: should be \".n hide tab\"" },
        .{ ".n index", "wrong # args: should be \".n index tab\"" },
        .{ ".n index 9", "Slave index 9 out of bounds" },
        .{ ".n index x", "Invalid slave specification x" },
        .{ ".n insert", "wrong # args: should be \".n insert index slave ?-option value ...?\"" },
        .{ ".n insert 9 .n.c", "Slave index 9 out of bounds" },
        .{ ".n select 9", "Slave index 9 out of bounds" },
        .{ ".n insert 2 .n.c", "Slave index 2 out of bounds" },
        .{ ".n insert 0 2", "Slave index 2 out of bounds" },
        .{ ".n select @6000,6000", "tab '@6000,6000' not found" },
        .{ ".n tab", "wrong # args: should be \".n tab tab ?-option ?value??...\"" },
        .{ ".n tab 0 -bogus", "unknown option \"-bogus\"" },
        .{ ".n tabs x", "wrong # args: should be \".n tabs \"" },
        .{ ".n identify", "wrong # args: should be \".n identify ?what? x y\"" },
        .{ ".n identify bogus 1 1", "bad option \"bogus\": must be element or tab" },
        .{ ".n add .", "can't add . as slave of .n" },
        .{ ".n add .n", "can't add .n as slave of .n" },
        .{ ".n tab .n.c", ".n.c is not managed by .n" },
    });
    // A failed add leaves no tab.
    try t.expectEqualStrings(".n.a .n.b", try h.eval(".n tabs"));
}

test "notebook: the selection, the events, hide, forget, insert, and the pages" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set ::log {}
        \\ttk::notebook .n; pack .n
        \\ttk::frame .n.a; ttk::frame .n.b; ttk::label .n.c -text hi
        \\bind .n <<NotebookTabChanged>> {lappend ::log [.n select]}
        \\.n add .n.a -text One -padding {2 3} -sticky ns
        \\.n add .n.b -text Two -state disabled
        \\.n select 1
    );
    try expectEvals(&h, &.{
        .{ ".n select", ".n.a" },
        .{ "list [.n tab 0 -padding] [.n tab 0 -sticky]", "{2 3} ns" },
        .{ "set ::log", "" },
        .{ "update; set ::log", ".n.a" },
    });
    _ = try h.eval(".n insert 0 .n.c -text Lbl");
    try t.expectEqualStrings(".n.c .n.a .n.b 1 .n.a", try h.eval("list {*}[.n tabs] [.n index current] [.n select]"));
    _ = try h.eval(".n insert end .n.c; .n tab .n.c -state hidden; .n select .n.c");
    try t.expectEqualStrings(".n.c normal", try h.eval("list [.n select] [.n tab .n.c -state]"));
    _ = try h.eval("pack .n -fill both -expand 1; wm geometry . 300x200; update; set ::log {}");
    try t.expectEqualStrings("0 1", try h.eval("list [winfo ismapped .n.a] [winfo ismapped .n.c]"));
    // The hide of the selected tab selects the tab before it, here the only one left.
    _ = try h.eval(".n tab .n.b -state normal; .n select .n.b; .n hide .n.b; update");
    try t.expectEqualStrings(".n.c hidden", try h.eval("list [.n select] [.n tab .n.b -state]"));
    _ = try h.eval(".n forget .n.c; update");
    try t.expectEqualStrings(".n.a .n.a 1", try h.eval("list [.n select] [lindex $::log end] [winfo ismapped .n.a]"));
    _ = try h.eval(".n forget .n.a; .n forget .n.b; update");
    try t.expectEqualStrings("{} {} 0", try h.eval("list [.n select] [lindex $::log end] [.n index end]"));
}

/// The middle of tab `i` of `.n` in the window, from `identify`.
fn tabPoint(h: *Harness, i: usize) ![2]f32 {
    const n = h.app.find(".n").?;
    var buf: [64]u8 = undefined;
    var x: i32 = 0;
    while (x < n.geom.w) : (x += 2) {
        const r = try h.eval(try std.fmt.bufPrint(&buf, ".n identify tab {d} 10", .{x}));
        if (r.len > 0 and try std.fmt.parseInt(usize, r, 10) == i) return .{ @floatFromInt(n.geom.x + x + 8), @floatFromInt(n.geom.y + 10) };
    }
    return error.NoTab;
}

test "notebook: a click, the arrow keys, and the traversal keys change the tab" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::notebook .n
        \\foreach {p t} {a One b Two c Three} {ttk::frame .n.$p; .n add .n.$p -text $t -underline 0}
        \\.n tab .n.b -state disabled
        \\entry .n.c.e; pack .n.c.e
        \\pack .n -fill both -expand 1; wm geometry . 300x200; update
    );
    const p = try tabPoint(&h, 2);
    h.head.click(h.win, p[0], p[1]);
    try h.update();
    try t.expectEqualStrings(".n.c .n", try h.eval("list [.n select] [focus]"));
    // A click on a disabled tab keeps the selection, and Left skips the tab.
    const q = try tabPoint(&h, 1);
    h.head.click(h.win, q[0], q[1]);
    try h.update();
    try t.expectEqualStrings(".n.c", try h.eval(".n select"));
    try h.head.press(h.win, "Left");
    try h.update();
    try t.expectEqualStrings(".n.a", try h.eval(".n select"));
    try h.head.press(h.win, "Right");
    try h.update();
    try t.expectEqualStrings(".n.c", try h.eval(".n select"));
    // The traversal keys work from a widget in a page.
    _ = try h.eval("ttk::notebook::enableTraversal .n; focus .n.c.e; update");
    _ = try h.eval("event generate .n.c.e <Control-Key-Tab>; update");
    try t.expectEqualStrings(".n.a", try h.eval(".n select"));
    _ = try h.eval("event generate .n.c.e <Alt-Key> -keysym t; update");
    try t.expectEqualStrings(".n.c", try h.eval(".n select"));
}

test "notebook: the indicator slides, a frame in the middle, and a change during the slide" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::notebook .n
        \\foreach {p t} {a One b Two c Three} {ttk::frame .n.$p; .n add .n.$p -text $t}
        \\pack .n -fill both -expand 1; wm geometry . 300x200; update
    );
    const n = h.app.find(".n").?;
    const start = notebook.indicatorOf(n);
    _ = try h.eval(".n select 2; update");
    try t.expectApproxEqAbs(start[0], notebook.indicatorOf(n)[0], 0.5);
    h.head.advance(80);
    try h.update();
    const mid = notebook.indicatorOf(n)[0];
    try t.expect(mid > start[0]);
    // A change in the middle starts from the shown place.
    _ = try h.eval(".n select 1; update");
    try t.expectApproxEqAbs(mid, notebook.indicatorOf(n)[0], 0.5);
    h.head.advance(300);
    try h.update();
    const done = notebook.indicatorOf(n);
    try t.expect(done[0] > start[0] and done[0] < mid);
}

test "notebook: a page can be a sibling of the notebook, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; ttk::notebook .f.n; ttk::frame .x; .f.n add .x -text X; frame .f.z; frame .f.z.q; ttk::panedwindow .f.p; ttk::frame .y; .f.p add .y");
    try t.expectEqualStrings(".x .y", try h.eval("list {*}[.f.n tabs] {*}[.f.p panes]"));
    try t.expectEqualStrings("can't add .f.z.q as slave of .f.n", try h.evalError(".f.n add .f.z.q"));
}

test "notebook: end is a place for insert and index, and no tab for the other subcommands" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // `select end` read the tab after the last one and ended the program
    // (ztk#405). A notebook with no tab had the same read.
    _ = try h.eval("ttk::notebook .empty; ttk::notebook .nb; frame .f; frame .g; .nb add .f -text one");
    try expectCases(&h, &.{
        .{ ".nb select end", "Invalid slave specification end" },
        .{ ".empty select end", "Invalid slave specification end" },
        .{ ".nb tab end", "Invalid slave specification end" },
        .{ ".nb forget end", "Invalid slave specification end" },
        .{ ".nb hide end", "Invalid slave specification end" },
    });
    try expectEvals(&h, &.{
        .{ ".nb index end", "1" },
        .{ ".empty index end", "0" },
        .{ ".nb insert end .g -text two; .nb tabs", ".f .g" },
        .{ ".nb select 1; .nb select", ".g" },
    });
}

test "notebook: the Login dialog of tkchat has room at each edge (ztk#1070)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The layout of the Login dialog of tkchat 1.600: its own -padx and
    // -pady are 2 and 3 pixels, so the room comes from the theme.
    _ = try h.eval(
        \\set t [toplevel .l]
        \\set nb [ttk::notebook $t.nb]
        \\set a [ttk::frame $nb.a]
        \\$nb add $a -text Account
        \\ttk::label $a.lnm -text Name:; ttk::entry $a.enm
        \\ttk::label $a.lpw -text Password:; ttk::entry $a.epw -show *
        \\ttk::checkbutton $a.save -text Remember
        \\grid $a.lnm $a.enm -sticky w -padx 2 -pady 2
        \\grid $a.lpw $a.epw -sticky w -padx 2 -pady 2
        \\grid $a.save - -sticky w -padx 2 -pady 2
        \\set bf [ttk::frame $t.bf]
        \\ttk::button $bf.ok -text Login; ttk::button $bf.cancel -text Cancel
        \\pack $bf.cancel $bf.ok -side right -padx 3 -pady 3
        \\pack $bf -side bottom -fill x
        \\pack $nb -side top -fill both
        \\update
        \\proc room {w in} {
        \\    set x [expr {[winfo rootx $w] - [winfo rootx $in]}]
        \\    set y [expr {[winfo rooty $w] - [winfo rooty $in]}]
        \\    list $x $y [expr {[winfo width $in] - $x - [winfo width $w]}] [expr {[winfo height $in] - $y - [winfo height $w]}]
        \\}
    );
    const cases = [_][2][]const u8{
        // The page: the outer padding of the notebook (8), the border of
        // the client area (1), and its padding (8).
        .{ "lrange [room .l.nb.a .l] 0 0", "17" },
        .{ "lindex [room .l.nb.a .l.nb] 2", "17" },
        // The label in the page: the -padx of the script and the padding of TLabel.
        .{ "lindex [room .l.nb.a.lnm .l.nb.a] 0", "2" },
        // The button: the -padx of the script, and the margin of TButton inside its window.
        .{ "lrange [room .l.bf.cancel .l.bf] 2 3", "3 3" },
        .{ "winfo reqheight .l.bf.ok", "31" },
        // lookup gives the values of the theme.
        .{ "ttk::style lookup TNotebook -padding", "8 4 8 8" },
        .{ "ttk::style lookup TNotebook -tabmargins", "4 0" },
        .{ "ttk::style lookup TButton -margin", "4 2" },
        .{ "ttk::style lookup TCheckbutton -margin", "2" },
        .{ "ttk::style lookup TLabelframe -padding", "8" },
        // configure changes them, and lookup gives the new value.
        .{ "ttk::style configure TNotebook -padding 0; update; lrange [room .l.nb.a .l] 0 0", "9" },
        .{ "ttk::style lookup TNotebook -padding", "0" },
        .{ "ttk::style configure TButton -margin 0; update; winfo reqheight .l.bf.ok", "27" },
        // The classic theme keeps the values of wish.
        .{ "ttk::style theme use classic; ttk::style lookup TButton -padding", "3m 1m" },
    };
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("case: {s}\n", .{c[0]});
        return e;
    };
}

test "notebook: insert moves a tab by index, select maps its page at once, and destroy goes in order" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk's ttk/notebook.test, series 6, 7, and 1343984.
    try expectEvals(&h, &.{
        .{ "pack [ttk::notebook .n]; update; foreach i {0 1 2 3} {.n add [ttk::frame .n.f$i]}; .n select 2; list [winfo ismapped .n.f2] [winfo ismapped .n.f0]", "1 0" },
        .{ ".n insert 1 3; list [.n index current] [.n tabs]", "3 {.n.f0 .n.f3 .n.f1 .n.f2}" },
        .{ ".n insert end 0; .n tabs", ".n.f3 .n.f1 .n.f2 .n.f0" },
        .{ "set ::h {}; foreach i {0 1 2 3} {bind .n.f$i <Destroy> {lappend ::h %W}}; destroy .n; set ::h", ".n.f0 .n.f1 .n.f2 .n.f3" },
    });
}

test "notebook: -tabposition puts the tabs on each side and at each end, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::style theme use default");
    // Each case: the value, the place of the page, and a point in each
    // tab. The sides and the ends are those of wish 8.6.16, where the
    // pixel sizes differ by the font.
    const cases = [_][4][]const u8{
        .{ "nw", "1 21", "1,1", "44,1" },
        .{ "n", "1 21", "60,1", "102,1" },
        .{ "ne", "1 21", "119,1", "200,1" },
        .{ "sw", "1 1", "1,103", "44,103" },
        .{ "se", "1 1", "119,103", "200,103" },
        .{ "wn", "44 1", "1,1", "2,21" },
        .{ "w", "44 1", "1,32", "2,52" },
        .{ "ws", "44 1", "1,63", "2,100" },
        .{ "en", "1 1", "203,1", "203,21" },
        .{ "es", "1 1", "203,63", "203,100" },
    };
    for (cases) |c| {
        const script = try std.fmt.allocPrint(t.allocator,
            \\ttk::style configure TNotebook -tabposition {s}
            \\destroy .nb
            \\ttk::notebook .nb -width 200 -height 100 -padding 0
            \\ttk::frame .nb.f1; ttk::frame .nb.f2
            \\.nb add .nb.f1 -text One; .nb add .nb.f2 -text Two
            \\pack .nb; update
            \\list [winfo x .nb.f1] [winfo y .nb.f1] [.nb index @{s}] [.nb index @{s}]
        , .{ c[0], c[2], c[3] });
        defer t.allocator.free(script);
        const want = try std.fmt.allocPrint(t.allocator, "{s} 0 1", .{c[1]});
        defer t.allocator.free(want);
        t.expectEqualStrings(want, try h.eval(script)) catch |e| {
            std.debug.print("case: -tabposition {s}\n", .{c[0]});
            return e;
        };
    }
    // A value with no side puts the tabs on top, as in wish.
    try t.expectEqualStrings("1 21", try h.eval("ttk::style configure TNotebook -tabposition x; update; list [winfo x .nb.f1] [winfo y .nb.f1]"));
}

test "notebook: an index past the last tab names the index in quotes at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // notebook-9.1 and 9.2 of notebook.test of Tk 9.1.
    _ = try h.eval("ttk::notebook .n; foreach n {a b c} {ttk::entry .n.$n; .n add .n.$n -text $n}; .n insert 0 2");
    try t.expectEqualStrings("Managed window index \"3\" out of bounds", try h.evalError(".n insert 0 3"));
    try t.expectEqualStrings("Managed window index \"3\" out of bounds", try h.evalError(".n insert 3 0"));
    try t.expectEqualStrings(".n.c .n.a .n.b", try h.eval(".n tabs"));
}

test "notebook: ttk::notebook::ActivateTab selects a tab and keeps the focus with -takefocus 0 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // notebook-10.1 of ttk/notebook.test of Tk 9.1.
    _ = try h.eval(
        \\pack [ttk::entry .e]
        \\pack [ttk::notebook .nb -takefocus 0 -width 100 -height 40]
        \\.nb add [frame .nb.f1] -text One
        \\.nb add [frame .nb.f2] -text Two
        \\update
        \\focus -force .e
        \\update
    );
    try t.expectEqualStrings("1 .e .e", try h.eval("ttk::notebook::ActivateTab .nb 1; set r [list [.nb index current] [focus]]; ttk::notebook::ActivateTab .nb 1; lappend r [focus]"));
    _ = try h.eval(".nb configure -takefocus 1; ttk::notebook::ActivateTab .nb 0");
    try t.expectEqualStrings("0 .nb", try h.eval("list [.nb index current] [focus]"));
}

test "notebook: with Tcl 9.1 a -textangle of the style of the tabs turns their labels (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::notebook .nb -style M.TNotebook; ttk::frame .nb.f; .nb add .nb.f -text One; pack .nb; update");
    const flat = try h.app.it.int(try h.app.it.eval("winfo height .nb"));
    _ = try h.eval("ttk::style configure M.TNotebook.Tab -textangle 90; update");
    const turned = try h.app.it.int(try h.app.it.eval("winfo height .nb"));
    try t.expect(turned > flat);
    _ = try h.eval("ttk::style configure M.TNotebook.Tab -textangle {}; update");
    try t.expectEqual(flat, try h.app.it.int(try h.app.it.eval("winfo height .nb")));
}

test "notebook: a disabled tab is not the current tab (#2503)" {
    // The steps of wish: the next normal tab, then the one before, else none.
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("proc nb args {destroy .n; ttk::notebook .n; pack .n; foreach i {a b c d} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update; foreach s $args {eval .n $s}; .n select}");
        try expectEvals(&h, &.{
            .{ "nb {select 1} {tab 1 -state disabled}", ".n.c" },
            // The new page is mapped after the command, as in wish.
            .{ "list [winfo ismapped .n.b] [winfo ismapped .n.c]", "0 0" },
            .{ "update; list [winfo ismapped .n.b] [winfo ismapped .n.c]", "0 1" },
            .{ "nb {select 3} {tab 3 -state disabled}", ".n.c" },
            .{ "nb {select 1} {tab 1 -state hidden}", ".n.c" },
            .{ "nb {select 1} {tab 2 -state disabled} {forget 1}", ".n.d" },
            .{ "nb {select 1} {tab 2 -state disabled} {hide 1}", ".n.d" },
            .{ "nb {select 3} {tab 2 -state disabled} {forget 3}", ".n.b" },
            .{ "nb {tab 1 -state disabled} {tab 2 -state disabled} {tab 3 -state disabled} {tab 0 -state disabled}", "" },
            .{ "winfo ismapped .n.a", "0" },
            // A tab that is normal again is not selected.
            .{ ".n tab 1 -state normal; .n select", "" },
            .{ "nb {select 1} {tab 1 -state disabled} {tab 1 -state normal}", ".n.c" },
            .{ "destroy .n; ttk::notebook .n; .n add [frame .n.a] -state disabled; .n select", "" },
            .{ ".n add [frame .n.b]; .n select", ".n.b" },
            // wish selects the first tab here, and its state is normal: a
            // difference in docs/differences.md.
            .{ "destroy .n; ttk::notebook .n; .n add [frame .n.a] -state hidden; list [.n select] [.n tab 0 -state]", "{} hidden" },
            .{ "destroy .n; ttk::notebook .n; .n add [frame .n.b] -state disabled; .n add [frame .n.a] -state hidden; list [.n select] [.n tab 1 -state]", "{} hidden" },
        });
    }
}

test "notebook: pack takes a page, and add takes it back (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("ttk::notebook .n; pack .n; foreach i {a b} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update");
        try expectEvals(&h, &.{
            .{ "pack .n.a; list [.n tabs] [winfo manager .n.a] [.n select]", ".n.b pack .n.b" },
            .{ "update; winfo ismapped .n.a", "1" },
            // An error of grid keeps the page in the notebook.
            .{ "list [catch {grid .n.b}] [.n tabs] [winfo manager .n.b] [.n select]", "1 .n.b notebook .n.b" },
            .{ "pack forget .n.a; .n add .n.a; list [.n tabs] [winfo manager .n.a]", "{.n.b .n.a} notebook" },
            .{ "grid .n.a; update; list [.n tabs] [winfo manager .n.a] [winfo ismapped .n.a]", ".n.b grid 1" },
            .{ "update; destroy .n; ttk::notebook .z; .z add [frame .z.a]; pack .z.a; .z add .z.a; list [.z tabs] [winfo manager .z.a]", ".z.a notebook" },
            .{ "frame .z.f; pack .z.f; .z forget 0; .z add .z.a; pack forget .z.f; grid .z.f; update; list [.z tabs] [grid slaves .z]", ".z.a .z.f" },
            .{ "destroy .z.f .z; update; winfo children .", "" },
        });
        _ = try h.eval("ttk::notebook .n; .n add [frame .n.a]; .n add [frame .n.b]; pack .n.a");
        try t.expectEqualStrings(if (nine)
            "cannot use geometry manager \"grid\" inside \".n\": pack is already managing its content windows"
        else
            "cannot use geometry manager grid inside .n which already has slaves managed by pack", try h.evalError("grid .n.b"));
    }
}

test "notebook: the indexes, the states, -compound, and -underline of wish 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("ttk::notebook .z; ttk::notebook .n; foreach i {a b} {.n add [frame .n.$i] -text word$i}; frame .z.a; frame .z.b; frame .n.c; frame .n.d");
    try expectEvals(&h, &.{
        .{ "lmap i {end end-1 end-2 0+1 2 2+0} {.n index $i}", "2 1 0 1 2 2" },
        .{ ".n tab end-1 -text", "wordb" },
        .{ ".n insert end-1 .n.a; .n tabs", ".n.a .n.b" },
        .{ ".n insert 0 end; .n tabs", ".n.b .n.a" },
        .{ ".n insert 2 .n.c; .n insert end-1 .n.d; .n tabs", ".n.b .n.a .n.d .n.c" },
        .{ ".z index 0", "0" },
        .{ ".z insert 0 .z.a; .z tabs", ".z.a" },
        .{ ".n tab 0 -underline", "" },
        .{ ".n tab 0 -underline end-1; .n tab 0 -underline", "end-1" },
        .{ ".n tab 0 -underline {}; .n tab 0 -underline", "" },
        .{ ".n tab 0 -underline 1; .n tab 0 -underline", "1" },
        .{ ".n tab 0 -compound te; .n tab 0 -compound", "text" },
        .{ ".n tab 0 -compound {}; .n tab 0 -compound", "" },
        .{ ".n tab 0 -state d; .n tab 0 -state", "disabled" },
        .{ "destroy .z; ttk::notebook .z; list [catch {.z tab end} m] $m $errorCode", "1 {Tab index \"end\" out of bounds} {TTK NOTEBOOK INDEX}" },
    });
    try expectCases(&h, &.{
        .{ ".n select 4", "Tab index \"4\" out of bounds" },
        .{ ".n forget 2+2", "Tab index \"2+2\" out of bounds" },
        .{ ".n hide 5", "Managed window index \"5\" out of bounds" },
        .{ ".n tab -1", "Managed window index \"-1\" out of bounds" },
        .{ ".n index 5", "Managed window index \"5\" out of bounds" },
        .{ ".n insert 4 .n.a", "Managed window index \"4\" out of bounds" },
        .{ ".n insert 0 4", "Managed window index \"4\" out of bounds" },
        .{ ".n insert 9 .nope", "bad window path name \".nope\"" },
        .{ ".n tab 0 -state bad", "bad state \"bad\": must be disabled, hidden, or normal" },
        .{ ".n tab 0 -state {}", "ambiguous state \"\": must be disabled, hidden, or normal" },
        .{ ".n tab 0 -compound q", "bad compound \"q\": must be none, text, image, center, top, bottom, left, right, or \"\"" },
        .{ ".n tab 0 -underline zz", "bad index \"zz\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"" },
    });
}

test "notebook: -state and -compound of a tab take the words of wish 8.6 (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::notebook .n; .n add [frame .n.a] -text a");
    try expectEvals(&h, &.{
        .{ ".n tab 0 -compound te; .n tab 0 -compound", "te" },
        .{ ".n tab 0 -state d; .n tab 0 -state", "disabled" },
        .{ ".n tab 0 -underline", "-1" },
    });
    try expectCases(&h, &.{
        .{ ".n tab 0 -compound q", "bad compound \"q\": must be none, text, image, center, top, bottom, left, or right" },
        .{ ".n tab 0 -state {}", "ambiguous state \"\": must be normal, disabled, or hidden" },
        .{ ".n tab 0 -underline end", "expected integer but got \"end\"" },
    });
}

test "notebook: the wheel changes the tab at 9.1 and not at 8.6 (#2503)" {
    const setup =
        \\ttk::notebook .n; pack .n
        \\foreach i {a b c d e f g} {.n add [frame .n.$i -width 90 -height 50] -text $i}
        \\.n tab 2 -state disabled; update
        \\proc w {from delta {ev MouseWheel}} {.n select $from; event generate .n <$ev> -delta $delta; update; string index [.n select] end}
    ;
    {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(setup);
        try expectEvals(&h, &.{ .{ "w 3 -120", "d" }, .{ "expr {{<MouseWheel>} in [bind TNotebook] || {<TouchpadScroll>} in [bind TNotebook]}", "0" } });
    }
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(setup);
    // The tabs that wish 9.1.0 selects. Tab c is disabled.
    try expectEvals(&h, &.{
        .{ "lmap x {-120 120 -30 30 -240 240} {w 3 $x Shift-MouseWheel}", "e b e b f b" },
        .{ "event generate .n <Enter>; lmap x {30 -30 120 -120 -180 240 -240 0} {w 3 $x}", "b e b e f b f d" },
        .{ "lmap x {120 -120 -240 -30} {w 0 $x}", "g b d b" },
        // After 10 events, the axis with fewer events has no effect.
        .{ "w 3 -120 Shift-MouseWheel", "d" },
        .{ "event generate .n <Enter>; w 3 -120 Shift-MouseWheel", "e" },
        .{ "lmap x {-12 -120} {w 3 $x Alt-Shift-MouseWheel}", "e g" },
        .{ "lmap x {120 -120 30 240} {w 3 $x Alt-MouseWheel}", "a g a e" },
        .{ ".n select 3; .n select", ".n.d" },
        .{ "event generate .n.d <MouseWheel> -delta -120; update; .n select", ".n.d" },
        .{ ".n state disabled; event generate .n <MouseWheel> -delta -120; update; .n select", ".n.d" },
    });
}

test "notebook: the wheel axis with the most events changes the tab at 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::notebook .n; pack .n
        \\foreach i {a b c d e f g} {.n add [frame .n.$i -width 90 -height 50] -text $i}
        \\update
        \\proc s keys {
        \\    event generate .n <Enter>; set o {}
        \\    foreach x [split $keys {}] {
        \\        if {$x eq "E"} {event generate .n <Enter>; append o E; continue}
        \\        .n select 3; event generate .n [dict get {P <MouseWheel> s <Shift-MouseWheel>} $x] -delta -120; update
        \\        append o [expr {[.n index current] == 3 ? "." : "T"}]
        \\    }
        \\    return $o
        \\}
    );
    // T is a change of the tab in wish 9.1.0.
    try expectEvals(&h, &.{
        .{ "s PPPPPPPPPPPPsssssssssssssssss", "TTTTTTTTTTTT...........TTTTTT" },
        .{ "s PPPPPPPPPsssssssssssssPPP", "TTTTTTTTTT.......TTTTT..." },
        .{ "s sssssssssssPPPPPPPPPPPPPPPP", "TTTTTTTTTTT..........TTTTTT" },
        .{ "s PPPPPPPPPPPPPsEssss", "TTTTTTTTTTTTT.ETTTT" },
        .{ "s PsPsPsPsPsPsPsPsPs", "TTTTTTTTTTTTTTTTTT" },
        .{ "s PPsPPsPPsPPsPPsPPs", "TTTTTTTTTTT.TT.TT." },
    });
}

test "notebook: a binding of the script for the wheel keeps the flex container still at 9.1 (#2503)" {
    for ([_][]const u8{ "bind . <MouseWheel>", "bind .f.n <MouseWheel>", "bind all <MouseWheel>" }) |b| {
        var h: Harness = undefined;
        try h.initTcl9();
        defer h.deinit();
        _ = try h.eval(
            \\ztk::style add {#f { display: flex; flex-direction: column; overflow-y: scroll; }}
            \\frame .f; place .f -x 0 -y 0 -width 200 -height 200
            \\ttk::notebook .f.n -height 150; .f.n add [frame .f.n.a] -text aaa
            \\foreach i {1 2 3} {frame .f.c$i -height 150 -width 100}
            \\update; set n 0
            \\proc s args {flex scroll .f 0 0; update; ztk::inject . {*}$args; update; list [lindex [flex scroll .f] 1] $::n}
        );
        try expectEvals(&h, &.{.{ "s wheel 8 6 -120", "48 0" }});
        var buf: [100]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} {{incr n}}", .{b}));
        try expectEvals(&h, &.{.{ "s wheel 8 6 -120", "0 1" }});
        _ = try h.eval("bind . <TouchpadScroll> {incr n 10}");
        // A <MouseWheel> binding of the widget itself gets the touchpad.
        try expectEvals(&h, &.{.{ "s pan 8 6 0 20", if (std.mem.startsWith(u8, b, "bind .f")) "0 2" else "0 11" }});
    }
}

test "notebook: a tab option can be a prefix (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval("ttk::notebook .n; .n add [frame .n.a] -te abc -pad 1");
        try expectEvals(&h, &.{
            .{ ".n tab 0 -te", "abc" },
            .{ ".n tab 0 -p", "1" },
            .{ ".n tab 0 -und 1; .n tab 0 -underline", "1" },
            .{ "list [catch {.n tab 0 -st} m] $m $errorCode", "1 {unknown option \"-st\"} {TK LOOKUP OPTION -st}" },
            .{ "list [catch {.n tab 0 {}} m] $m $errorCode", "1 {unknown option \"\"} {TK LOOKUP OPTION {}}" },
            .{ "list [catch {.n tab 0 -underline zz}] $errorCode", if (nine) "1 NONE" else "1 {TCL VALUE INTEGER}" },
        });
    }
}

test "notebook: the small steps of a touchpad and a fine wheel add up to one tab at 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\proc bgerror m {lappend ::bg $m}; set ::bg {}
        \\ttk::notebook .n; pack .n
        \\foreach i {a b c d} {.n add [frame .n.$i -width 90 -height 50] -text $i}
        \\update
        \\proc s {n args} {set o {}; for {set i 0} {$i < $n} {incr i} {ztk::inject . {*}$args; update; append o [string index [.n select] end]}; return $o}
    );
    try expectEvals(&h, &.{
        // A scroll down changes no tab, as in wish 9.1.0.
        .{ "s 6 pan 8 6 0 4; s 6 pan 8 6 0 -40", "aaaaaa" },
        // A scroll across: one tab for each 100 pixels. The pixels of a
        // scroll toward the start are positive in %D, and wish 9.1.0
        // selects the next tab for them.
        .{ "after 400; s 6 pan 8 6 -40 0", "aabbcc" },
        .{ "s 3 pan 8 6 40 0", "ccb" },
        // Four steps of a quarter are one step.
        .{ ".n select 0; s 4 wheel 8 6 -30", "aaab" },
        .{ "s 2 wheel 8 6 -120", "cd" },
        .{ "s 1 wheel 8 6 120", "c" },
        // A binding of the widget gives the touchpad as <MouseWheel>, with
        // a fraction in %D.
        .{ "bind .n <MouseWheel> {lappend ::d %D}; .n select 0; s 3 pan 8 6 0 4", "aaa" },
        .{ "lindex $::d 0", "-4.8" },
        .{ "set ::bg", "" },
    });
}

test "notebook: a page keeps its manager when pack, grid, or add fails (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::notebook .n; pack .n; .n add [frame .n.a] -text a; .n add [frame .n.b] -text b; grid [frame .n.g]");
    try expectEvals(&h, &.{
        .{ "list [catch {pack .n.a}] [.n tabs] [winfo manager .n.a]", "1 {.n.a .n.b} notebook" },
        // The first window of grid is fine, and the page is the second one.
        .{ "destroy .n.g; pack [frame .n.p]; list [catch {grid .n.b}] [catch {grid .n.a .n.b}] [.n tabs]", "1 1 {.n.a .n.b}" },
        // Pack and grid both have content, so the notebook has no place.
        .{ "destroy .n; ttk::notebook .m; pack [frame .m.p]; pack propagate .m 0; grid [frame .m.g]; pack [frame .q]; list [catch {.m add .q}] [winfo manager .q] [.m tabs]", "1 pack {}" },
    });
}

test "notebook: the wheel follows the level of the app at the time of the event (#2503)" {
    const setup =
        \\ztk::style add {#f { display: flex; flex-direction: column; overflow-y: scroll; }}
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 200
        \\ttk::notebook .f.n -height 150; .f.n add [frame .f.n.a] -text aaa; .f.n add [frame .f.n.b] -text bbb
        \\foreach i {1 2 3} {frame .f.c$i -height 150 -width 100}
        \\update
        \\proc s args {flex scroll .f 0 0; .f.n select 0; update; ztk::inject . {*}$args; update; list [lindex [flex scroll .f] 1] [string index [.f.n select] end]}
        \\proc g {ev args} {.f.n select 0; event generate .f.n <$ev> {*}$args; update; string index [.f.n select] end}
    ;
    // The program starts at 9.1, and the app sets 8.6, as on the web.
    {
        var h: Harness = undefined;
        try h.initTcl9();
        defer h.deinit();
        try h.it.setTclVersion(.v8_6);
        _ = try h.eval(setup);
        try expectEvals(&h, &.{
            .{ "s wheel 8 6 -120", "48 a" },
            .{ "s pan 8 6 0 20", "20 a" },
            .{ "list [g MouseWheel -delta -120] [g Shift-MouseWheel -delta -120]", "a a" },
        });
        // A script for 8.6 sees no binding of 9.1, and its own works.
        _ = try h.eval("bind TNotebook <MouseWheel> {+incr n}; set n 0");
        try expectEvals(&h, &.{
            .{ "list [bind TNotebook <MouseWheel>] [expr {{<Shift-MouseWheel>} in [bind TNotebook]}]", "{incr n} 0" },
            .{ "list [g Shift-MouseWheel -delta -120] $n", "a 1" },
        });
    }
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(setup);
    try expectEvals(&h, &.{.{ "s wheel 8 6 -120", "0 b" }});
}

test "notebook: a wheel with no effect on the tabs scrolls the flex container (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval(
            \\ztk::style add {#f { display: flex; flex-direction: column; overflow-y: scroll; }}
            \\frame .f; place .f -x 0 -y 0 -width 200 -height 200
            \\ttk::notebook .f.n -height 150; .f.n add [frame .f.n.a] -text aaa; .f.n add [frame .f.n.b] -text bbb
            \\foreach i {1 2 3} {frame .f.c$i -height 150 -width 100}
            \\update
            \\proc s args {flex scroll .f 0 0; .f.n select 0; update; ztk::inject . {*}$args; update; list [lindex [flex scroll .f] 1] [string index [.f.n select] end]}
        );
        try expectEvals(&h, &.{
            .{ "s wheel 8 6 -120", if (nine) "0 b" else "48 a" },
            .{ "s pan 8 6 0 20", "20 a" },
            .{ ".f.n state disabled; s wheel 8 6 -120", "48 a" },
            .{ ".f.n state !disabled; .f.n hide 1; s wheel 8 6 -120", "48 a" },
        });
    }
}

test "notebook: a page or a notebook that its Unmap binding destroys in add -state hidden (#2542)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_][]const u8{ "destroy .n.a", "destroy .n", ".n forget .n.a", "destroy .n.a .n.b" }) |body| for ([_][]const u8{ ".n add .n.a -state hidden", ".n insert end .n.a -state hidden", ".n tab .n.a -state hidden", ".n hide .n.a" }) |cmd| {
        _ = try h.eval("catch {destroy .n}; ttk::notebook .n; pack .n; foreach p {a b} {frame .n.$p -width 50 -height 50; .n add .n.$p -text $p}; update");
        try h.app.it.setVar("body", .{ .str = body });
        try h.app.it.setVar("cmd", .{ .str = cmd });
        errdefer std.debug.print("case: {s} in {s}\n", .{ body, cmd });
        try t.expectEqualStrings("0 0", try h.eval("bind .n.a <Unmap> $body; set r [catch $cmd]; update; list $r [expr {[winfo exists .n] && \".n.a\" in [.n tabs]}]"));
    };
}

test "notebook: a page that goes away gets its Unmap before the command returns (#2542)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval(
            \\proc m {} {set r {}; foreach p {a b c} {append r [winfo ismapped .n.$p]}; return $r}
            \\proc go {idle script} {
            \\  catch {destroy .n}; ttk::notebook .n; pack .n
            \\  foreach p {a b c} {.n add [frame .n.$p -width 50 -height 50] -text $p}
            \\  update; set ::l {}
            \\  foreach p {a b c} {foreach e {Map Unmap} {bind .n.$p <$e> "lappend ::l $p$e \[m]"}}
            \\  bind .n <<NotebookTabChanged>> {lappend ::l changed [m]}
            \\  eval $script; lappend ::l done [m]
            \\  if {$idle} {update idletasks; lappend ::l idle}
            \\  update; set ::l
            \\}
        );
        // The order and the maps of wish 8.6.14 and 9.1.0.
        const away = "aUnmap 000 done 000 changed 000 bMap 010";
        try expectEvals(&h, &.{
            .{ "go 0 {.n forget 0}", away },
            .{ "go 0 {.n hide 0}", away },
            .{ "go 0 {.n tab 0 -state disabled}", away },
            .{ "go 1 {.n forget 0}", "aUnmap 000 done 000 bMap 010 idle changed 010" },
            .{ "go 0 {.n select 1}", "aUnmap 000 bMap 010 done 010 changed 010" },
            // A binding can destroy the notebook.
            .{ "go 0 {bind .n.a <Unmap> {destroy .n}; proc m {} {}; catch {.n hide 0}}; winfo exists .n", "0" },
        });
    }
}
