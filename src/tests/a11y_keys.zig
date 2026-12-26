//! The keyboard test of the widgets and the dialogs (ztk#1227): Tab
//! reaches each widget that takes the focus, the widget with the focus
//! draws a ring on each side, and no widget and no dialog keeps the focus.
//! Each control has a name for a screen reader.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const a11y = @import("../a11y.zig");
const App = @import("../app.zig").App;
const Harness = @import("../testing.zig").Harness;
const testing = @import("../testing.zig");
const Widget = @import("../widget.zig").Widget;
const t = std.testing;

/// The widgets that Tab reaches. A menubutton and a scrollbar of Tk have
/// `-takefocus 0`, or take the focus only from a click, as in Tk.
const focusable = [_][]const u8{
    "button .w -text T",
    "checkbutton .w -text T",
    "radiobutton .w -text T -value 1",
    "entry .w",
    "spinbox .w",
    "scale .w -orient horizontal",
    "listbox .w -height 3",
    "text .w -width 20 -height 3",
    "menubutton .w -text T -takefocus 1",
    "ttk::button .w -text T",
    "ttk::checkbutton .w -text T",
    "ttk::radiobutton .w -text T -value 1",
    "ttk::menubutton .w -text T",
    "ttk::entry .w",
    "ttk::spinbox .w",
    "ttk::combobox .w",
    "ttk::scale .w",
    "ttk::treeview .w -height 3",
    "ttk::notebook .w -width 80 -height 40; ttk::frame .w.p; .w add .w.p -text T",
    "ttk::toggleswitch .w",
};

/// The pixels that differ in the box, from two images of one size.
fn differs(a: []const u8, b: []const u8, width: usize, height: usize, x0: i64, y0: i64, x1: i64, y1: i64) u32 {
    var n: u32 = 0;
    var y: usize = @intCast(std.math.clamp(y0, 0, @as(i64, @intCast(height))));
    const ye: usize = @intCast(std.math.clamp(y1, 0, @as(i64, @intCast(height))));
    const xs: usize = @intCast(std.math.clamp(x0, 0, @as(i64, @intCast(width))));
    const xe: usize = @intCast(std.math.clamp(x1, 0, @as(i64, @intCast(width))));
    while (y < ye) : (y += 1) {
        var x = xs;
        while (x < xe) : (x += 1) {
            const i = (y * width + x) * 4;
            n += @intFromBool(!std.mem.eql(u8, a[i..][0..3], b[i..][0..3]));
        }
    }
    return n;
}

fn walkWidgets(ember: bool) !void {
    var bad: u32 = 0;
    for (focusable) |script| {
        var h: Harness = .unset;
        testing.next_ember = ember;
        try h.init();
        defer h.deinit();
        const look = if (ember) "ember" else "modern";
        _ = try h.eval("button .a -text A; pack .a -padx 20 -pady 12");
        _ = try h.eval(script);
        _ = try h.eval("pack .w -padx 20 -pady 12; button .z -text Z; pack .z -padx 20 -pady 12; update; focus -force .a; update");
        const img = h.head.image(h.win).?;
        const before = try t.allocator.dupe(u8, img.pixels);
        defer t.allocator.free(before);
        const width: usize = img.width;
        const height: usize = img.height;
        _ = try h.eval("event generate [focus] <Key-Tab>; update");
        if (!std.mem.eql(u8, try h.eval("focus"), ".w")) {
            std.debug.print("{s}: Tab does not reach: {s}\n", .{ look, script });
            bad += 1;
            continue;
        }
        // The ring: a change along each side of the box of the widget.
        const after = h.head.image(h.win).?;
        const w = h.app.find(".w").?;
        const x: i64 = w.geom.x;
        const y: i64 = w.geom.y;
        const x1 = x + w.geom.w;
        const y1 = y + w.geom.h;
        const band = 5;
        const sides = [_][4]i64{ .{ x - band, y - band, x1 + band, y + band }, .{ x - band, y1 - band, x1 + band, y1 + band }, .{ x - band, y - band, x + band, y1 + band }, .{ x1 - band, y - band, x1 + band, y1 + band } };
        // The ring of a notebook is on its selected tab.
        const tab = std.mem.startsWith(u8, script, "ttk::notebook");
        if (tab) {
            if (differs(before, after.pixels, width, height, x, y, x1, y1) < 40) {
                std.debug.print("{s}: no focus ring: {s}\n", .{ look, script });
                bad += 1;
            }
        } else for (sides, [_][]const u8{ "top", "bottom", "left", "right" }) |s, name| {
            if (differs(before, after.pixels, width, height, s[0], s[1], s[2], s[3]) >= 6) continue;
            std.debug.print("{s}: no focus ring at the {s}: {s}\n", .{ look, name, script });
            bad += 1;
        }
        // Tab goes on. A text types a tab, and Control-Tab leaves it, as in Tk.
        const next = if (std.mem.startsWith(u8, script, "text ")) "<Control-Key-Tab>" else "<Key-Tab>";
        var buf: [96]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "event generate [focus] {s}; update", .{next}));
        if (!std.mem.eql(u8, try h.eval("focus"), ".z")) {
            std.debug.print("{s}: Tab does not leave: {s}\n", .{ look, script });
            bad += 1;
        }
        _ = try h.eval("event generate [focus] <Shift-Key-Tab>; update");
        const back = try t.allocator.dupe(u8, try h.eval("focus"));
        defer t.allocator.free(back);
        _ = try h.eval("event generate [focus] <Shift-Key-Tab>; update");
        if (!std.mem.eql(u8, back, ".w") or !std.mem.eql(u8, try h.eval("focus"), ".a")) {
            std.debug.print("{s}: Shift-Tab does not go back: {s}\n", .{ look, script });
            bad += 1;
        }
    }
    try t.expectEqual(@as(u32, 0), bad);
}

test "a11y keys: Tab reaches and leaves each widget, with a ring, in the look Ember (ztk#1227)" {
    try walkWidgets(true);
}

test "a11y keys: Tab reaches and leaves each widget, with a ring, in the modern look (ztk#1227)" {
    try walkWidgets(false);
}

/// The roles of a control: each needs a name.
fn isControl(role: []const u8) bool {
    for ([_][]const u8{ "button", "check box", "radio button", "switch", "text field", "text area", "spin button", "combo box", "slider", "listbox", "tree" }) |r| {
        if (std.mem.eql(u8, r, role)) return true;
    }
    return false;
}

fn listNameless(w: *Widget, out: *std.ArrayList(u8), a: std.mem.Allocator) !void {
    if (!w.mapped) return;
    if (isControl(w.class.role) and a11y.nameOf(w).len == 0) {
        if (out.items.len > 0) try out.append(a, ' ');
        try out.appendSlice(a, w.path);
    }
    for (w.children.items) |c| try listNameless(c, out, a);
}

/// `nameless WINDOW`: the paths of the controls with no name.
fn cmdNameless(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const w = App.of(it).find(try it.str(argv[1])) orelse return it.fail("no window", .{});
    var out: std.ArrayList(u8) = .empty;
    listNameless(w, &out, it.alloc()) catch return error.OutOfMemory;
    return .{ .str = out.items };
}

test "a11y keys: Tab goes around each dialog and reaches each control, and each has a name (ztk#1227)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    const root = try std.fmt.allocPrint(t.allocator, "{s}/examples", .{@import("build_options").repo_root});
    defer t.allocator.free(root);
    try ztcl.fsroot.setRoot(&h.it, root);
    try h.it.register("nameless", cmdNameless);
    _ = try h.eval(
        \\proc controls {w} {
        \\    set out {}
        \\    foreach c [winfo children $w] {
        \\        if {![winfo ismapped $c]} continue
        \\        if {[winfo class $c] in {Button TButton Entry TEntry Text Treeview Listbox Checkbutton TCheckbutton Radiobutton TRadiobutton TCombobox Spinbox TSpinbox Scale TScale}} {
        \\            if {!([catch {$c cget -state} s] ? [$c instate disabled] : $s eq "disabled") && [$c cget -takefocus] ne "0"} { lappend out $c }
        \\        }
        \\        lappend out {*}[controls $c]
        \\    }
        \\    return $out
        \\}
        \\# Walks the dialog with Tab, and then ends it.
        \\proc walk {kind} {
        \\    set d [focus]
        \\    while {[string first .__tk [winfo name [winfo parent $d]]] < 0 && [string first .__tk .[winfo name $d]] < 0 && [winfo parent $d] ne "."} { set d [winfo parent $d] }
        \\    if {[string first .__tk .[winfo name $d]] < 0 && [winfo parent $d] ne "."} { set d [winfo parent $d] }
        \\    set seen {}
        \\    foreach dir {<Key-Tab> <Shift-Key-Tab>} {
        \\        set seen {}
        \\        for {set i 0} {$i < 60} {incr i} {
        \\            set f [focus]
        \\            if {$f in $seen} break
        \\            lappend seen $f
        \\            event generate $f $dir
        \\            update idletasks
        \\        }
        \\        foreach c [controls $d] { if {$c ni $seen} { lappend ::bad "$kind: $dir does not reach $c" } }
        \\        foreach c $seen { if {$c ne $d && [string first $d. $c] != 0} { lappend ::bad "$kind: $dir leaves the dialog to $c" } }
        \\    }
        \\    if {[llength $seen] < 1} { lappend ::bad "$kind: no focus" }
        \\    set n [nameless $d]
        \\    if {$n ne ""} { lappend ::bad "$kind: no name: $n" }
        \\    lappend ::done [list $kind [llength $seen]]
        \\    # tk_dialog has no key to cancel, as in Tk.
        \\    event generate [focus] [expr {$kind eq "dialog" ? "<Key-Return>" : "<Key-Escape>"}]
        \\}
        \\set bad {}; set done {}
        \\button .main -text Main; pack .main; update; focus -force .main
        \\foreach {kind script} {
        \\    message {tk_messageBox -message Sure? -type yesnocancel}
        \\    dialog {tk_dialog .__tk_ask Title Text {} 0 One Two}
        \\    color {tk_chooseColor -initialcolor #336699}
        \\    open {::ztk::dialog::FileDialog open -initialdir / -filetypes {{Tcl .tcl} {All *}}}
        \\    save {::ztk::dialog::FileDialog save -initialdir /}
        \\    dir {::ztk::dialog::FileDialog dir -initialdir /}
        \\} {
        \\    after 30 [list walk $kind]
        \\    set guard [after 3000 {lappend bad "$kind: the key does not end the dialog"; destroy {*}[winfo children .]}]
        \\    eval $script
        \\    after cancel $guard
        \\    update
        \\}
    );
    try t.expectEqualStrings("", try h.eval("join $bad \\n"));
    try t.expectEqualStrings("6", try h.eval("llength $done"));
    try t.expectEqualStrings(".main", try h.eval("focus"));
}

test "a11y keys: Tab stays in its toplevel, and Shift-Tab leaves a text, as in Tk (ztk#1227)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\button .m1 -text M; button .m2 -text 2; pack .m1 .m2
        \\toplevel .d; button .d.a -text a; text .d.b -width 9 -height 2; button .d.c -text c; pack .d.a .d.b .d.c; update
        \\proc go {w k} { focus -force $w; update; event generate $w $k; update; focus }
    );
    try t.expectEqualStrings(".d.a .d.c .m1 .m2", try h.eval("list [go .d.c <Key-Tab>] [go .d.a <Shift-Key-Tab>] [go .m2 <Key-Tab>] [go .m1 <Shift-Key-Tab>]"));
    try t.expectEqualStrings(".d.a {}", try h.eval("list [go .d.b <Shift-Key-Tab>] [.d.b get 1.0 end-1c]"));
    // A disabled text types no tab: the focus goes on.
    try t.expectEqualStrings(".d.c {}", try h.eval(".d.b configure -state disabled; list [go .d.b <Key-Tab>] [.d.b get 1.0 end-1c]"));
}

test "a11y keys: the keys change the value that a screen reader reads (ztk#1227)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\checkbutton .c -text c -variable c; set c 0
        \\ttk::toggleswitch .s -variable s; set s 0
        \\ttk::scale .v -from 0 -to 10 -value 5
        \\ttk::spinbox .n -from 0 -to 9; .n set 4
        \\listbox .l; .l insert end a b c; .l activate 0
        \\ttk::treeview .t; .t insert {} end -id x -text x; .t insert {} end -id y -text y; .t focus x; .t selection set x
        \\ttk::notebook .nb; ttk::frame .nb.a; ttk::frame .nb.b; .nb add .nb.a -text A; .nb add .nb.b -text B
        \\pack .c .s .v .n .l .t .nb; update
        \\proc press {w key} { focus -force $w; update; event generate $w <Key-$key>; update }
        \\press .c space; press .s space; press .v Right; press .n Up; press .l Down; press .t Down; press .nb Right
    );
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const D = struct {
        fn of(x: *Harness, al: std.mem.Allocator, path: []const u8) !a11y.Detail {
            return a11y.detailOf(x.app.find(path).?, al);
        }
    };
    try t.expectEqual(a11y.Checked.true, (try D.of(&h, a, ".c")).checked.?);
    try t.expectEqual(a11y.Checked.true, (try D.of(&h, a, ".s")).checked.?);
    try t.expect((try D.of(&h, a, ".v")).now.? > 5);
    try t.expectEqual(@as(f64, 5), (try D.of(&h, a, ".n")).now.?);
    for ([_][2][]const u8{ .{ ".l", "b" }, .{ ".t", "y" }, .{ ".nb", "B" } }) |x| {
        const d = try D.of(&h, a, x[0]);
        const item = d.items.items[d.active.?];
        try t.expectEqualStrings(x[1], item.name);
        try t.expect(item.selected.?);
    }
}

test "a11y keys: Tab leaves the main window at its ends, for the page of an app (ztk#1224)" {
    const focus = @import("../focus.zig");
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\button .a -text a; entry .b; button .off -state disabled; text .t -height 2; pack .a .b .off .t
        \\toplevel .d; button .d.x -text x; pack .d.x; update; focus -force .a
    );
    try t.expect(focus.leaves(h.app, true) and !focus.leaves(h.app, false));
    _ = try h.eval("focus .b");
    try t.expect(!focus.leaves(h.app, true) and !focus.leaves(h.app, false));
    // A text types the tab, until it is disabled.
    _ = try h.eval("focus .t");
    try t.expect(!focus.leaves(h.app, false));
    _ = try h.eval(".t configure -state disabled; update; focus -force .t");
    try t.expect(focus.leaves(h.app, false));
    // The common binding for a text without tabs.
    _ = try h.eval(".t configure -state normal; bind .t <Tab> {focus [tk_focusNext %W]; break}; update; focus -force .t");
    try t.expect(focus.leaves(h.app, false));
    // A script that does more, or moves the other way, keeps the key.
    for ([_][]const u8{
        "if {[%W get 1.0 1.1] eq {}} {incr ::ran; break}; focus [tk_focusNext %W]; break",
        "incr ::ran; focus [tk_focusPrev %W]; break",
        "focus [tk_focusPrev %W]; break",
        "focus [tk_focusNext %W]; incr ::ran; break",
        "# tk_focusNext\nset x 1",
    }) |script| {
        _ = try h.it.setVar("own", .{ .str = script });
        _ = try h.eval("bind .t <Tab> $own");
        try t.expect(!focus.leaves(h.app, false));
    }
    _ = try h.eval("bind .t <Tab> \"\\n  focus \\[tk_focusNext %W\\]\\n  break\\n\"");
    try t.expect(focus.leaves(h.app, false));
    // The same for the binding of each widget.
    _ = try h.eval("bind .t <Tab> {}; .t configure -state disabled; set old [bind all <<NextWindow>>]; bind all <<NextWindow>> {+incr ::ran}; update");
    try t.expect(!focus.leaves(h.app, false));
    _ = try h.eval("bind all <<NextWindow>> $old; .t configure -state normal; update");
    try t.expect(!focus.leaves(h.app, false));
    // Another toplevel, a grab, and a binding of the script keep the key.
    _ = try h.eval("focus -force .d.x");
    try t.expect(!focus.leaves(h.app, false));
    _ = try h.eval("focus -force .a; grab .d");
    try t.expect(!focus.leaves(h.app, true));
    focus.enter(h.app, false);
    try t.expectEqualStrings(".a", try h.eval("focus"));
    _ = try h.eval("grab release .d; bind .a <Tab> {set x 1; break}");
    try t.expect(!focus.leaves(h.app, true));
    _ = try h.eval("bind .a <Tab> {}; pack forget .t; focus .b; update");
    try t.expect(focus.leaves(h.app, false));
    focus.enter(h.app, false);
    try t.expectEqualStrings(".a", try h.eval("focus"));
    focus.enter(h.app, true);
    try t.expectEqualStrings(".b", try h.eval("focus"));
}
