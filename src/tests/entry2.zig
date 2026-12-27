//! Tests of the entry additions of the widget stage: the new options,
//! the validation modes and the `%` fields, `validate`, `bbox`, `scan`,
//! `selection adjust`, `from`, and `to`, the `clipboard` command and the
//! virtual events of the clipboard, undo, the placeholder and its fade,
//! and the clear button of the search style. The expected texts are from
//! `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const entry = @import("../widgets/entry.zig");
const paint = @import("../paint.zig");
const t = std.testing;

test "entry2: the new options and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e");
    const cases = [_][2][]const u8{
        .{ ".e configure -disabledbackground", "-disabledbackground disabledBackground DisabledBackground #d9d9d9 #d9d9d9" },
        // The default is the 1 of wish; the value is the width of the focus ring of the modern look (ztk#1091).
        .{ ".e configure -highlightthickness", "-highlightthickness highlightThickness HighlightThickness 1 2" },
        .{ ".e configure -invcmd", "-invalidcommand invalidCommand InvalidCommand {} {}" },
        .{ ".e configure -readonlybackground", "-readonlybackground readonlyBackground ReadonlyBackground #d9d9d9 #d9d9d9" },
        .{ ".e configure -validate", "-validate validate Validate none none" },
        .{ ".e configure -placeholder", "-placeholder placeHolder PlaceHolder {} {}" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
    const errors = [_][2][]const u8{
        .{ ".e selection bogus", "bad selection option \"bogus\": must be adjust, clear, from, present, range, or to" },
        .{ ".e scan", "wrong # args: should be \".e scan mark|dragto x\"" },
        .{ ".e scan bogus 1", "bad scan option \"bogus\": must be mark or dragto" },
        .{ ".e bbox", "wrong # args: should be \".e bbox index\"" },
        .{ ".e validate 1", "wrong # args: should be \".e validate\"" },
        .{ ".e configure -from 1", "unknown option \"-from\"" },
        .{ ".e configure -validate bogus", "bad validate \"bogus\": must be all, key, focus, focusin, focusout, or none" },
    };
    for (errors) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
}

test "entry2: validation modes and the % fields" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\entry .v -validate key -vcmd {lappend log [list V %d %i %P %s %S %v %V %W]; string is digit %P} -invcmd {lappend log [list INV %P]}
        \\.v insert 0 12; .v insert end x; .v delete 0
    );
    try t.expectEqualStrings("{V 1 0 12 {} 12 key key .v} {V 1 2 12x 12 x key key .v} {INV 12x} {V 0 0 2 12 1 key key .v}", try h.eval("set log"));
    try t.expectEqualStrings("2", try h.eval(".v get"));
    // `validate` runs in the mode all and gives the mode back.
    try t.expectEqualStrings("1 {V -1 -1 2 2 {} all forced .v} key", try h.eval("set log {}; list [.v validate] [lindex $log 0] [.v cget -validate]"));
    // A result that is not a boolean, and an error, turn the validation off and keep the text.
    _ = try h.eval("proc bgerror {m} {lappend ::bg $m}");
    try t.expectEqualStrings("2 none", try h.eval(".v configure -vcmd {return bogus}; .v insert end 3; update; list [.v get] [.v cget -validate]"));
    try t.expectEqualStrings("{} none", try h.eval("entry .x -validate key -vcmd {error boom}; .x insert 0 a; update; list [.x get] [.x cget -validate]"));
    try t.expectEqualStrings("{expected boolean value but got \"bogus\"} boom", try h.eval("set bg"));
    // A variable gives a forced validation, and a set value stays when it is not valid.
    _ = try h.eval("set log {}; entry .w -validate all -vcmd {lappend log %V; return 1}; .w insert 0 a; set tv hi; .w configure -textvariable tv; set tv there");
    try t.expectEqualStrings("key forced forced", try h.eval("set log"));
    try t.expectEqualStrings("abc none", try h.eval("entry .q -textvariable qv -validate key -vcmd {string is digit %P}; set qv abc; list [.q get] [.q cget -validate]"));
    // The fields are quoted with backslashes.
    try t.expectEqualStrings("{a\\ b\\{c} {a\\ b\\{c}", try h.eval("set log {}; entry .k -validate key -vcmd {lappend log {%P} {%S}; return 1}; .k insert 0 \"a b\\{c\"; set log"));
    // Focus validation.
    _ = try h.eval("set log {}; entry .f -validate focus -vcmd {lappend log %V; return 1}; pack .f; update; focus .f; update; focus .; update");
    try t.expectEqualStrings("focusin focusout", try h.eval("set log"));
}

test "entry2: selection from, to, and adjust, bbox, and scan" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .y; .y insert 0 {hello world}");
    try t.expectEqualStrings("2,5", try h.eval(".y selection from 2; .y selection to 5; return [.y index sel.first],[.y index sel.last]"));
    try t.expectEqualStrings("2,8", try h.eval(".y selection adjust 8; return [.y index sel.first],[.y index sel.last]"));
    try t.expectEqualStrings("1,8", try h.eval(".y selection adjust 1; return [.y index sel.first],[.y index sel.last]"));
    try t.expectEqualStrings("1,4", try h.eval(".y selection from 4; .y selection to 1; return [.y index sel.first],[.y index sel.last]"));
    // A disabled entry keeps its selection.
    try t.expectEqualStrings("1", try h.eval(".y configure -state disabled; .y selection clear; .y selection present"));
    _ = try h.eval(".y configure -state normal; pack .y; update");
    // bbox: the box of a character, and of the last character for end.
    try t.expectEqualStrings("1", try h.eval("lassign [.y bbox 0] x0 y0 w0 h0; lassign [.y bbox 1] x1; expr {$x1 == $x0 + $w0 && $w0 > 0 && $h0 > 0}"));
    try t.expectEqualStrings("1", try h.eval("expr {[.y bbox end] eq [.y bbox 10]}"));
    // scan: the view moves 10 times the drag, within the text.
    _ = try h.eval(".y configure -width 4; .y insert end [string repeat x 80]; update; .y xview moveto 0; update");
    _ = try h.eval(".y scan mark 50; .y scan dragto 48");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.y xview] 0] > 0}"));
}

test "entry2: a selection with -exportselection owns PRIMARY, and the loss clears it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The loss clears it on X11; Tk on macOS and Windows keeps it.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    _ = try h.eval("entry .e; .e insert end {This is a test string}; .e select from 1; .e select to 18");
    try t.expectEqualStrings(".e", try h.eval("selection own"));
    try t.expectEqualStrings("his is a test str", try h.eval("selection get"));
    // A hidden text gives the show character for each character.
    _ = try h.eval(".e configure -show *");
    try t.expectEqualStrings("*****************", try h.eval("selection get"));
    // A second entry gets PRIMARY, and the first one loses its selection.
    _ = try h.eval("entry .f; .f insert end abc; .f selection range 0 2");
    try t.expectEqualStrings(".f ab 0", try h.eval("list [selection own] [selection get] [.e selection present]"));
    // With -exportselection 0 the entry gets no PRIMARY; the option set to 1 gets it.
    _ = try h.eval(".e configure -exportselection 0; .e selection range 0 4");
    try t.expectEqualStrings(".f", try h.eval("selection own"));
    try t.expectEqualStrings("**** 0", try h.eval(".e configure -exportselection 1; list [selection get] [.f selection present]"));
    // A spinbox exports its selection too.
    _ = try h.eval("spinbox .s; .s insert end 12345; .s selection range 1 3");
    try t.expectEqualStrings("23", try h.eval("selection get"));
}

test "entry2: the clipboard and its virtual events, and undo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("CLIPBOARD selection doesn't exist or form \"STRING\" not defined", try h.evalError("clipboard get"));
    try t.expectEqualStrings("abc-def", try h.eval("clipboard clear; clipboard append abc; clipboard append -- -def; clipboard get"));
    const errors = [_][2][]const u8{
        .{ "clipboard bogus", "bad option \"bogus\": must be append, clear, or get" },
        .{ "clipboard append", "wrong # args: should be \"clipboard append ?-option value ...? data\"" },
        .{ "clipboard get -type", "value for \"-type\" missing" },
        .{ "clipboard get -bogus 1", "bad option \"-bogus\": must be -displayof or -type" },
        .{ "clipboard clear -displayof .nope", "bad window path name \".nope\"" },
        .{ "clipboard get -type UTF8", "CLIPBOARD selection doesn't exist or form \"UTF8\" not defined" },
    };
    for (errors) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    _ = try h.eval("entry .y; .y insert 0 {hello world}; pack .y; update");
    try t.expectEqualStrings("hello", try h.eval(".y selection range 0 5; event generate .y <<Copy>>; clipboard get"));
    // A paste replaces the selection, as Tk does on a windowing system other than x11.
    try t.expectEqualStrings(" worldhello", try h.eval("event generate .y <<Paste>>; .y get"));
    try t.expectEqualStrings("hello worldhello", try h.eval(".y icursor 0; event generate .y <<Paste>>; .y get"));
    try t.expectEqualStrings("{llo worldhello} he", try h.eval(".y selection range 0 2; event generate .y <<Cut>>; list [.y get] [clipboard get]"));
    try t.expectEqualStrings("1", try h.eval("event generate .y <<SelectAll>>; .y selection present"));
    try t.expectEqualStrings("llo worldhello", try h.eval(".y selection clear; .y configure -state readonly; event generate .y <<Paste>>; .y get"));
    // A hidden text copies as the show character.
    try t.expectEqualStrings("***", try h.eval(".y configure -state normal -show *; .y selection range 0 3; event generate .y <<Copy>>; clipboard get"));
    // Undo and redo of typed text (a run of typed text is one step) and of a cut.
    _ = try h.eval("entry .u; pack .u; focus .u; update");
    try h.head.typeText(h.win, "abc");
    try h.update();
    _ = try h.eval(".u selection range 0 1; event generate .u <<Cut>>");
    try t.expectEqualStrings("bc", try h.eval(".u get"));
    try t.expectEqualStrings("abc", try h.eval("event generate .u <<Undo>>; .u get"));
    try t.expectEqualStrings("", try h.eval("event generate .u <<Undo>>; .u get"));
    try t.expectEqualStrings("abc", try h.eval("event generate .u <<Redo>>; .u get"));
    // A change by a script ends the history.
    try t.expectEqualStrings("xabc", try h.eval(".u insert 0 x; event generate .u <<Undo>>; .u get"));
}

test "entry: -justify moves the text in a wide field" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var setup_buf: [512]u8 = undefined;
    var cmd_buf: [128]u8 = undefined;
    for ([_][]const u8{ "entry", "ttk::entry", "spinbox", "ttk::spinbox", "ttk::combobox" }) |cl| {
        const setup = try std.fmt.bufPrint(&setup_buf,
            \\{s} .l -width 24 -justify left
            \\{s} .c -width 24 -justify center
            \\{s} .r -width 24 -justify right
            \\.l insert 0 Ada
            \\.c insert 0 Ada
            \\.r insert 0 Ada
            \\pack .l .c .r
            \\update
        , .{ cl, cl, cl });
        _ = try h.eval(setup);
        const l = try std.fmt.parseInt(i32, try h.eval("lindex [.l bbox 0] 0"), 10);
        const c = try std.fmt.parseInt(i32, try h.eval("lindex [.c bbox 0] 0"), 10);
        const r = try std.fmt.parseInt(i32, try h.eval("lindex [.r bbox 0] 0"), 10);
        try t.expect(c > l + 50);
        try t.expect(r > c + 50);
        const w = try std.fmt.parseInt(i32, try h.eval("winfo width .r"), 10);
        try t.expect(r + 26 <= w);
        try t.expectEqualStrings("0", try h.eval(try std.fmt.bufPrint(&cmd_buf, ".c index @{d}", .{c + 1})));
        try t.expectEqualStrings("0", try h.eval(try std.fmt.bufPrint(&cmd_buf, ".r index @{d}", .{r + 1})));
        try t.expectEqualStrings("0", try h.eval(try std.fmt.bufPrint(&cmd_buf, ".r index @{d}", .{l + 1})));
        _ = try h.eval("destroy .l .c .r");
    }
    // A text wider than the field scrolls the same for each justification.
    _ = try h.eval("entry .o -width 5 -justify right; .o insert 0 [string repeat W 40]; pack .o; update");
    const right = try std.fmt.parseInt(i32, try h.eval("lindex [.o bbox 0] 0"), 10);
    _ = try h.eval(".o configure -justify left; update");
    const left = try std.fmt.parseInt(i32, try h.eval("lindex [.o bbox 0] 0"), 10);
    try t.expectEqual(left, right);
}

test "entry2: the placeholder fades, and the clear button of the search style" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("entry .e -placeholder Find; pack .e -padx 10 -pady 10; update");
    const w = h.app.find(".e").?;
    const d = entry.dataOf(w);
    try t.expect(w.state.placeholder);
    // The end state at once: the placeholder shows.
    try t.expectEqual(@as(f32, 1), paint.partStyle(w, "placeholder", &d.ph).style.opacity);
    _ = try h.eval(".e insert 0 x; update");
    try t.expect(!w.state.placeholder);
    h.head.advance(80);
    const mid = paint.partStyle(w, "placeholder", &d.ph).style.opacity;
    try t.expect(mid > 0 and mid < 1);
    // A replace during the fade starts from the shown opacity.
    _ = try h.eval(".e delete 0 end; update");
    try t.expectEqual(mid, paint.partStyle(w, "placeholder", &d.ph).style.opacity);
    h.head.advance(300);
    try t.expectEqual(@as(f32, 1), paint.partStyle(w, "placeholder", &d.ph).style.opacity);
    // The search style: a click on the clear button empties the field.
    _ = try h.eval("set q {}; entry .s -textvariable q; ztk::class .s add search; pack .s -padx 10 -pady 10; .s insert 0 wheel; update");
    const r = try h.eval("list [expr {[winfo x .s] + [winfo width .s] - 14}] [expr {[winfo y .s] + [winfo height .s] / 2}]");
    var it = std.mem.splitScalar(u8, r, ' ');
    const x = try std.fmt.parseFloat(f32, it.next().?);
    const y = try std.fmt.parseFloat(f32, it.next().?);
    h.head.pointerMove(h.win, x, y);
    try h.update();
    try t.expect(entry.dataOf(h.app.find(".s").?).hover_clear);
    h.head.click(h.win, x, y);
    try h.update();
    try t.expectEqualStrings(" ", try h.eval("return \"[.s get] $q\""));
    try t.expectEqualStrings("wheel", try h.eval("event generate .s <<Undo>>; .s get"));
}

test "entry: the variable and the validation, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each expected value is the output of wish 8.6.14.
    const cases = [_][2][]const u8{
        // A read trace that fails counts as a missing variable: the
        // widget is made with no error.
        .{ "set ::r {}; trace add variable ::r read nope; ttk::entry .t1 -textvariable ::r; entry .t2 -textvariable ::r; label .t3 -textvariable ::r", ".t3" },
        // The entry reads its variable once when it links it.
        .{ "set ::n 0; set ::x {}; trace add variable ::x read {apply {args {incr ::n; set ::x computed}}}; ttk::entry .e1 -textvariable ::x; list [.e1 get] $::n", "computed 1" },
        // A ttk entry does not validate a change of its variable.
        .{ "set ::log {}; set ::v {}; ttk::entry .e2 -textvariable ::v -validate all -validatecommand {lappend ::log %V; return 0}; set ::v hello; list $::log [.e2 get] [.e2 cget -validate]", "{} hello all" },
        // A classic entry does, and an invalid result sets -validate none.
        .{ "set ::log {}; set ::w {}; entry .e3 -textvariable ::w -validate all -validatecommand {lappend ::log %V; return 0}; set ::w hello; list $::log [.e3 get] [.e3 cget -validate]", "forced hello none" },
        // A write of the variable in the validation of a focus change
        // keeps -validate of a ttk entry and shows the new value.
        .{ "set ::f {}; ttk::entry .e4 -textvariable ::f -validate focus -validatecommand {if {{%V} eq {focusout}} {set ::f changed}; return 1}; ttk::entry .e5; pack .e4 .e5; update; focus -force .e4; update; focus -force .e5; update; list $::f [.e4 get] [.e4 cget -validate]", "changed changed focus" },
        // A classic entry sets -validate none and keeps its text.
        .{ "set ::g {}; entry .e6 -textvariable ::g -validate focus -validatecommand {if {{%V} eq {focusout}} {set ::g changed}; return 1}; pack .e6; update; focus -force .e6; update; focus -force .e5; update; list $::g [.e6 get] [.e6 cget -validate]", "changed {} none" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

fn hintShot(h: *Harness, dark: bool) !void {
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initWith(null);
    _ = try h.eval("wm geometry . 300x60; entry .e -show \u{2022} -placeholder Password; pack .e -padx 12 -pady 14 -fill x; focus .e");
    try h.update();
}

test "entry2: a placeholder is italic and muted, after the caret, in light and dark (ztk#1965)" {
    inline for (.{ false, true }) |dark| {
        var h: Harness = .unset;
        try hintShot(&h, dark);
        defer h.deinit();
        try @import("../testing.zig").expectGolden(if (dark) "entry-placeholder-dark" else "entry-placeholder-light", h.head.image(h.win).?, .{});
    }
}

test "entry2: font-style of ::placeholder sets the slant of the hint" {
    var h: Harness = .unset;
    try hintShot(&h, false);
    defer h.deinit();
    const img = h.head.image(h.win).?;
    const italic = try t.allocator.dupe(u8, img.pixels);
    defer t.allocator.free(italic);
    _ = try h.eval("ztk::style add {Entry::placeholder { font-style: normal }}");
    try h.update();
    try t.expect(!std.mem.eql(u8, italic, h.head.image(h.win).?.pixels));
    _ = try h.eval("ztk::style add {Entry::placeholder { font-style: italic }}");
    try h.update();
    try t.expectEqualSlices(u8, italic, h.head.image(h.win).?.pixels);
}

test "entry2: with the windowing system aqua, the loss of PRIMARY keeps the selection, as in Tk (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua; entry .e; .e insert end abcdef; .e select from 1; .e select to 4");
    _ = try h.eval("entry .f; .f insert end xyz; .f selection range 0 2");
    try t.expectEqualStrings(".f 1 1", try h.eval("list [selection own] [.e selection present] [.e index sel.first]"));
    // A ttk entry clears it, as in Tk on each platform.
    _ = try h.eval("ttk::entry .g; .g insert end abc; .g selection range 0 2; .f selection range 0 1");
    try t.expectEqualStrings("0", try h.eval(".g selection present"));
}

test "entry2: an edit key replaces the selection of a ttk entry, wherever the insert cursor is (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc key {c ins ev {v 1}} {
        \\    clipboard clear; clipboard append ZZ
        \\    $c .e; pack .e; .e insert 0 hello; focus .e; update
        \\    .e selection range 1 3; .e icursor $ins
        \\    .e configure -validate key -validatecommand $v
        \\    event generate .e $ev; update
        \\    set r [list [.e get] [.e index insert] [.e selection present]]
        \\    destroy .e
        \\    return $r
        \\}
    );
    for ([_][]const u8{ "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c| for ([_][]const u8{ "0", "2", "end" }) |ins| {
        for ([_][2][]const u8{
            .{ "<Key-X>", "hXlo 2 0" },
            .{ "<BackSpace>", "hlo 1 0" },
            .{ "<Delete>", "hlo 1 0" },
            .{ "<<Paste>>", "hZZlo 3 0" },
        }) |x| {
            var buf: [128]u8 = undefined;
            try t.expectEqualStrings(x[1], try h.eval(try std.fmt.bufPrint(&buf, "key {s} {s} {s} {{expr 1}}", .{ c, ins, x[0] })));
        }
    };
    // The validation can keep the selected text: the cursor still moves.
    try t.expectEqualStrings("hello 1 1", try h.eval("key ttk::entry end <BackSpace> {expr 0}"));
    try t.expectEqualStrings("hXello 2 1", try h.eval("key ttk::entry end <Key-X> {expr {%d != 0}}"));
    // A classic entry keeps a selection that does not hold the cursor.
    try t.expectEqualStrings("helloX 6 1", try h.eval("key entry end <Key-X> {expr 1}"));
}

test "entry2: a delete key in a readonly or disabled ttk entry moves the insert cursor, as in wish (#2503)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc keys {c st} {
        \\    $c .e; pack .e; .e insert 0 {ab cde}; focus .e; update
        \\    set r {}
        \\    foreach k $::keys {
        \\        .e configure -state normal; .e icursor 3; .e selection range 1 4; .e configure -state $st
        \\        event generate .e <$k>; update
        \\        lappend r [.e get] [.e index insert] [.e selection present]
        \\    }
        \\    destroy .e
        \\    return $r
        \\}
    );
    // Control-h and Control-d are bindings of X11, and only a ztk for Linux has them (`linux_bindings` of entry.zig).
    const linux = @import("builtin").os.tag == .linux;
    _ = try h.eval(if (linux) "set keys {BackSpace Delete Control-h Control-d}" else "set keys {BackSpace Delete}");
    for ([_][]const u8{ "readonly", "disabled" }) |st| {
        var buf: [64]u8 = undefined;
        for ([_][]const u8{ "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c|
            try t.expectEqualStrings(if (linux) "{ab cde} 1 1 {ab cde} 1 1 {ab cde} 1 1 {ab cde} 1 1" else "{ab cde} 1 1 {ab cde} 1 1", try h.eval(try std.fmt.bufPrint(&buf, "keys {s} {s}", .{ c, st })));
        for ([_][]const u8{ "entry", "spinbox" }) |c|
            try t.expectEqualStrings(if (linux) "{ab cde} 3 1 {ab cde} 3 1 {ab cde} 3 1 {ab cde} 3 1" else "{ab cde} 3 1 {ab cde} 3 1", try h.eval(try std.fmt.bufPrint(&buf, "keys {s} {s}", .{ c, st })));
    }
    // Tab into a combobox that does not take text keeps its cursor.
    try t.expectEqualStrings("0 1 0 1", try h.eval("ttk::combobox .c; button .b; pack .b .c; .c insert 0 abc; .c icursor 1; set r {}; foreach s {readonly disabled} {.c configure -state $s; event generate .c <<TraverseIn>>; lappend r [.c selection present] [.c index insert]}; set r"));
}

test "entry2: an error of the validation of a ttk entry is the error of the edit, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set bg {}; proc bgerror {m} {lappend ::bg $m}
        \\proc run {c v {i {}}} {
        \\    set ::bg {}
        \\    $c .e; pack .e; .e insert 0 abc; focus .e
        \\    set r {}
        \\    foreach cmd {{.e insert end d} {.e delete 0} {event generate .e <Key-x>}} {
        \\        .e configure -validate key -validatecommand $v -invalidcommand $i
        \\        lappend r [catch $cmd m] $m; update; lappend r [.e get] [.e cget -validate]
        \\    }
        \\    destroy .e
        \\    return "$r / $::bg"
        \\}
    );
    for ([_][]const u8{ "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c| {
        var buf: [128]u8 = undefined;
        const bad = "{expected boolean value but got \"no bool\"}";
        try t.expectEqualStrings("1 boom abc none 1 boom abc none 0 {} abc none / boom", try h.eval(try std.fmt.bufPrint(&buf, "run {s} {{error boom}}", .{c})));
        try t.expectEqualStrings("1 " ++ bad ++ " abc none 1 " ++ bad ++ " abc none 0 {} abc none / " ++ bad, try h.eval(try std.fmt.bufPrint(&buf, "run {s} {{set x {{no bool}}}}", .{c})));
        try t.expectEqualStrings("1 inv abc none 1 inv abc none 0 {} abc none / inv", try h.eval(try std.fmt.bufPrint(&buf, "run {s} {{expr 0}} {{error inv}}", .{c})));
    }
    // The error of an edit that the script catches is not the error of
    // the outer edit.
    try t.expectEqualStrings("0 1 q", try h.eval("ttk::entry .f -textvariable fv -validate key -validatecommand {catch {.f insert end q}; expr 1}; list [catch {.f insert 0 a} m] $m [.f get]"));
    // The error of a write trace of -textvariable comes from the key binding too.
    try t.expectEqualStrings("{can't set \"kv\": kam}", try h.eval("set bg {}; entry .k -textvariable kv; pack .k; trace add variable kv write {error kam; list}; focus .k; update; event generate .k <Key-a>; update; set bg"));
    // With a selection, a key of a classic entry inserts also when the
    // delete gives an error, and only the insert reports it. A ttk entry
    // stops after the delete.
    _ = try h.eval("proc sel {c ev} {set ::bg {}; set ::sv abcd; clipboard clear; clipboard append PP; $c .s -textvariable sv; pack .s; focus .s; update; trace add variable ::sv write {error nope; list}; .s selection range 0 2; .s icursor 1; event generate .s $ev; update; set r [list [.s get] [.s index insert] $::bg]; destroy .s; unset ::sv; return $r}");
    for ([_][3][]const u8{
        .{ "entry <Key-x>", "xcd 1", "sv" },
        .{ "spinbox <Key-x>", "xcd 1", "sv" },
        .{ "ttk::entry <Key-x>", "cd 0", "sv" },
        .{ "ttk::spinbox <Key-x>", "cd 0", "sv" },
        .{ "ttk::combobox <Key-x>", "cd 0", "sv" },
    }) |x| {
        var buf: [64]u8 = undefined;
        var want: [64]u8 = undefined;
        try t.expectEqualStrings(try std.fmt.bufPrint(&want, "{s} {{{{can't set \"{s}\": nope}}}}", .{ x[1], x[2] }), try h.eval(try std.fmt.bufPrint(&buf, "sel {s}", .{x[0]})));
    }
    // A paste, a clear, and a cut of a ttk entry report no error, and an
    // error of the delete ends the paste of a ttk entry.
    for ([_][2][]const u8{
        .{ "entry <<Paste>>", "PPcd 2 {}" },
        .{ "entry <<Clear>>", "cd 0 {}" },
        .{ "entry <<Cut>>", "cd 0 {{can't set \"sv\": nope}}" },
        .{ "ttk::entry <<Paste>>", "cd 0 {}" },
        .{ "ttk::entry <<Clear>>", "cd 0 {}" },
        .{ "ttk::entry <<Cut>>", "cd 0 {}" },
    }) |x| {
        var buf: [64]u8 = undefined;
        try t.expectEqualStrings(x[1], try h.eval(try std.fmt.bufPrint(&buf, "sel {s}", .{x[0]})));
    }
    // The error of `validate` is the error of the command, with no bgerror.
    try t.expectEqualStrings("1 fo3 {}", try h.eval("set bg {}; ttk::entry .v -validate focusout -validatecommand {error fo3}; set r [list [catch {.v validate} m] $m]; update; lappend r $bg"));
}

test "entry2: an error of validate of a ttk entry turns -validate off and keeps the state, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::entry .e; proc run {v i} {.e configure -validate focusout -validatecommand $v -invalidcommand $i; .e state !invalid; list [catch {.e validate} m] $m [.e cget -validate] [.e state]}");
    try t.expectEqualStrings("1 a none {}", try h.eval("run {error a} {}"));
    try t.expectEqualStrings("1 {expected boolean value but got \"no bool\"} none {}", try h.eval("run {set x {no bool}} {}"));
    try t.expectEqualStrings("1 iv none {}", try h.eval("run {expr 0} {error iv}"));
    // The state changes after -invalidcommand.
    try t.expectEqualStrings("0 0 focusout invalid {}", try h.eval("set r [run {expr 0} {set ::seen [.e state]}]; lappend r $seen"));
}

test "entry2: an error of a validation goes to bgerror after the edit, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}; proc bgerror {m} {lappend ::log $m $::errorInfo}
        \\proc run {c} {
        \\    set ::log {}
        \\    $c .a -validate key -validatecommand {error boom INFO}
        \\    $c .b -validate key -validatecommand {expr 0} -invalidcommand {error inv INFO2}
        \\    $c .c -validate key -validatecommand {set z notbool}
        \\    foreach w {.a .b .c} {lappend ::log [$w insert 0 x]}
        \\    lappend ::log idle; update idletasks
        \\    destroy .a .b .c
        \\    return [lmap x $::log {lindex [split $x \n] 0}]
        \\}
    );
    // The errors come in their order, each with its own trace.
    for ([_][]const u8{ "entry", "spinbox" }) |c| {
        var buf: [64]u8 = undefined;
        try t.expectEqualStrings("{} {} {} idle boom INFO inv INFO2 {expected boolean value but got \"notbool\"} {expected boolean value but got \"notbool\"}", try h.eval(try std.fmt.bufPrint(&buf, "run {s}", .{c})));
    }
    // The errors of bindings and of validations wait in one list.
    try t.expectEqualStrings("after bg:one bg:vc bg:two", try h.eval("proc bgerror m {lappend ::ord bg:$m}; frame .of; pack .of; entry .oe -validate all -validatecommand {error vc}; bind .of <<A>> {error one}; bind .of <<B>> {error two}; update; set ord {}; event generate .of <<A>>; .oe insert 0 x; event generate .of <<B>>; lappend ord after; update idletasks; destroy .of .oe; set ord"));
    // The options of the handler of `interp bgerror`.
    try t.expectEqualStrings("0 {boom {A B}}", try h.eval("proc hnd {m o} {lappend ::log [list $m [dict get $o -errorcode]]}; interp bgerror {} hnd; set log {}; entry .d -validate key -validatecommand {error boom {} {A B}}; .d insert 0 x; set n [llength $log]; update; list $n [lindex $log 0]"));
    // An error that waits at the end of the app leaks no memory.
    _ = try h.eval(".d configure -validate key; .d insert 0 x");
}

test "entry2: the names of an index, and selection of a disabled entry, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc run {c args} {$c .e; .e insert 0 hello; .e selection range 1 3; set r {}; foreach i $args {lappend r [catch {.e index $i} m] $m}; destroy .e; return $r}");
    const names = " a anchor anchorx i ins sel.f sel.last e en";
    try t.expectEqualStrings("0 0 0 0 1 {bad entry index \"anchorx\"} 0 5 0 5 0 1 0 3 0 5 0 5", try h.eval("run entry" ++ names));
    try t.expectEqualStrings("0 0 0 0 1 {bad spinbox index \"anchorx\"} 0 5 0 5 0 1 0 3 0 5 0 5", try h.eval("run spinbox" ++ names));
    const no_anchor = "1 {bad entry index \"a\"} 1 {bad entry index \"anchor\"} 1 {bad entry index \"anchorx\"} 0 5 0 5 0 1 0 3";
    for ([_][]const u8{ "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c| {
        var buf: [96]u8 = undefined;
        try t.expectEqualStrings(no_anchor ++ " 0 5 0 5", try h.eval(try std.fmt.bufPrint(&buf, "run {s}" ++ names, .{c})));
    }
    // A ttk entry takes `sel.` as sel.first, and a classic entry does not.
    try t.expectEqualStrings("1 {bad entry index \"sel.\"}", try h.eval("run entry sel."));
    try t.expectEqualStrings("0 1 1 {bad entry index \"sel\"} 1 {bad entry index \"sel.x\"}", try h.eval("run ttk::entry sel. sel sel.x"));
    try t.expectEqualStrings("selection isn't in widget .z", try h.evalError("ttk::entry .z; .z index sel."));
    // Tk 9.1 has no short `end`.
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("0 0 0 5 1 {bad entry index \"e\"} 0 5", try h.eval("run entry an in e end"));
    // The empty index: the start at 9.1; at 8.6 the end in a ttk entry,
    // and an error in a classic one.
    const all = "set r {}; foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {lappend r [run $c {}]}; set r";
    try t.expectEqualStrings("{0 0} {0 0} {0 0} {0 0} {0 0}", try h.eval(all));
    try h.it.setTclVersion(.v8_6);
    try t.expectEqualStrings("{1 {bad entry index {}}} {1 {bad spinbox index {}}} {0 5} {0 5} {0 5}", try h.eval("set r {}; foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {lappend r [string map {{\"\"} {{}}} [run $c {}]]}; set r"));
    // A disabled classic entry does not read the index.
    _ = try h.eval("proc dis {c} {$c .e; .e insert 0 abc; .e configure -state disabled; set r {}; foreach s {{from bogus} {to bogus} {adjust bogus} {range bogus end} {range 0 2} {to sel.first} present} {lappend r [catch [concat .e selection $s] m] $m}; destroy .e; return $r}");
    for ([_][]const u8{ "dis entry", "dis spinbox" }) |c| try t.expectEqualStrings("0 {} 0 {} 0 {} 0 {} 0 {} 0 {} 0 0", try h.eval(c));
    try t.expectEqualStrings("bad entry index \"bogus\"", try h.evalError("ttk::entry .t; .t state disabled; .t selection range bogus end"));
}

test "entry2: the keys of Emacs on Linux, as in wish (#2503)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc key {c k s i {sel {}} {opts {}}} {
        \\    destroy .e; $c .e; pack .e; .e insert 0 $s; .e configure {*}$opts; focus .e; update
        \\    if {$sel ne {}} {.e selection range {*}$sel}
        \\    .e icursor $i
        \\    event generate .e <$k>; update
        \\    return [list [.e get] [.e index insert] [.e selection present]]
        \\}
    );
    var buf: [160]u8 = undefined;
    for ([_][]const u8{ "entry", "spinbox", "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |c| {
        for ([_][2][]const u8{
            .{ "Control-b abcdef 3", "abcdef 2 0" },
            .{ "Control-f abcdef 3", "abcdef 4 0" },
            .{ "Control-h abcdef 3", "abdef 2 0" },
            .{ "Control-d abcdef 3", "abcef 3 0" },
            .{ "Control-k abcdef 3", "abc 3 0" },
            .{ "Control-k abcdef 3 {1 5}", "abc 3 1" },
            .{ "Control-h abcdef 3 {1 5}", "af 1 0" },
        }) |x| try t.expectEqualStrings(x[1], try h.eval(try std.fmt.bufPrint(&buf, "key {s} {s}", .{ c, x[0] })));
        const classic = c[0] != 't';
        try t.expectEqualStrings(if (classic) "abcef 3 1" else "af 1 0", try h.eval(try std.fmt.bufPrint(&buf, "key {s} Control-d abcdef 3 {{1 5}}", .{c})));
        try t.expectEqualStrings(if (classic) "abdcef 4 0" else "abcdef 3 0", try h.eval(try std.fmt.bufPrint(&buf, "key {s} Control-t abcdef 3", .{c})));
        try t.expectEqualStrings(if (classic) "{ab cd ef gh} 3 0" else "{ab cd ef gh} 5 0", try h.eval(try std.fmt.bufPrint(&buf, "key {s} Meta-b {{ab cd ef gh}} 5", .{c})));
    }
    const cases = [_][3][]const u8{
        .{ "Control-t abcdef 0", "abcdef 0 0", "" },
        .{ "Control-t abcdef 1", "bacdef 2 0", "" },
        .{ "Control-t abcdef 6", "abcdfe 6 0", "" },
        .{ "Control-t a 1", "a 1 0", "" },
        .{ "Meta-f {ab cd ef gh} 5", "{ab cd ef gh} 8 0", "{ab cd ef gh} 9 0" },
        .{ "Meta-d {ab cd ef gh} 5", "{ab cd gh} 5 0", "{ab cdgh} 5 0" },
        .{ "Meta-d {ab cd ef gh} 4 {1 7}", "{ab c ef gh} 4 1", "{ab cef gh} 4 1" },
        .{ "Meta-BackSpace {ab cd ef gh} 5", "{ab  ef gh} 3 0", "" },
        .{ "Meta-Delete {ab cd ef gh} 5", "{ab  ef gh} 3 0", "" },
        // A word of a masked entry is the whole text.
        .{ "Meta-d {ab cd ef} 4 {} {-show *}", "{ab c} 4 0", "" },
        .{ "Meta-BackSpace {ab cd ef} 4 {} {-show *}", "{d ef} 0 0", "" },
        // A readonly entry moves and does not edit.
        .{ "Control-k {ab cd ef} 4 {} {-state readonly}", "{ab cd ef} 4 0", "" },
        .{ "Control-t {ab cd ef} 4 {} {-state readonly}", "{ab cd ef} 4 0", "" },
        .{ "Meta-b {ab cd ef} 4 {} {-state readonly}", "{ab cd ef} 3 0", "" },
    };
    for ([_]bool{ false, true }) |nine| {
        try h.it.setTclVersion(if (nine) .v9_1 else .v8_6);
        for (cases) |x| try t.expectEqualStrings(if (nine and x[2].len > 0) x[2] else x[1], try h.eval(try std.fmt.bufPrint(&buf, "key entry {s}", .{x[0]})));
    }
    try h.it.setTclVersion(.v8_6);
    // Control-a stays, and an undo gives the text back.
    try t.expectEqualStrings("abcdef 0 0", try h.eval("key entry Control-a abcdef 3"));
    try t.expectEqualStrings("abcdef", try h.eval("key entry Control-t abcdef 3; event generate .e <<Undo>>; .e get"));
}

test "entry2: a binding or a menu letter of the app wins over a key of Emacs (#2503)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; entry .e; pack .e; focus .e; update; proc key {k} {set ::log {}; .e delete 0 end; .e insert 0 {ab cd ef}; .e icursor 4; event generate .e <$k>; update; list $::log [.e get] [.e index insert]}");
    // The toplevel, `all`, a virtual event, the widget, and a shortcut.
    try t.expectEqualStrings("find {ab cd ef} 4", try h.eval("bind . <Control-f> {lappend log find}; key Control-f"));
    try t.expectEqualStrings("{} {ab c} 4", try h.eval("key Control-k"));
    try t.expectEqualStrings("k {ab cd ef} 4", try h.eval("bind all <Control-Key-k> {lappend log k}; set r [key Control-k]; bind all <Control-Key-k> {}; set r"));
    try t.expectEqualStrings("dup {ab cd ef} 4", try h.eval("event add <<Dup>> <Control-d>; bind . <<Dup>> {lappend log dup}; key Control-d"));
    try t.expectEqualStrings("h {ab cd ef} 4", try h.eval("bind .e <Control-h> {lappend log h}; key Control-h"));
    try t.expectEqualStrings("go {ab cd ef} 4", try h.eval("ztk::shortcut add go Control+b -command {lappend log go}; ztk::shortcut bind .; key Control-b"));
    // A binding for each key is not one for this key.
    try t.expectEqualStrings("any {ba cd ef} 2", try h.eval("bind . <Key> {lappend log any}; .e icursor 1; set log {}; .e delete 0 end; .e insert 0 {ab cd ef}; .e icursor 1; event generate .e <Control-t>; update; list $log [.e get] [.e index insert]"));
    // A script can replace the class binding.
    try t.expectEqualStrings("mine {ab cd ef} 4", try h.eval("bind . <Key> {}; bind Entry <Control-k> {lappend log mine}; key Control-k"));
    // The letter of a menu of the menu bar.
    _ = try h.eval("menu .m; menu .m.f -tearoff 0; .m.f add command -label Open; .m add cascade -label File -underline 0 -menu .m.f; . configure -menu .m; update");
    try t.expectEqualStrings("{} {ab cd ef} 4", try h.eval("set r [key Meta-f]; event generate . <Key-Escape>; event generate . <Key-Escape>; update; set r"));
    try t.expectEqualStrings("{} {ab cd ef} 3", try h.eval("focus .e; update; key Meta-b"));
}

test "entry2: the keys that select and paste on Linux, and Shift after a selection of the script" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var buf: [256]u8 = undefined;
    _ = try h.eval(
        \\entry .entry; ttk::entry .ttk; pack .entry .ttk; update
        \\proc key {w k {sel {}}} {
        \\    clipboard clear; clipboard append ZZ
        \\    focus -force $w; update
        \\    $w delete 0 end; $w insert 0 "ab cd.ef gh"; $w selection clear; $w icursor 5
        \\    if {$sel ne ""} {$w selection range {*}$sel}
        \\    event generate $w <$k>
        \\    set r [list [$w get] [$w index insert]]
        \\    if {[$w selection present]} {lappend r [$w index sel.first] [$w index sel.last]}
        \\    set r
        \\}
    );
    // The key, the result in a classic entry, and in a ttk entry, or "" for the same.
    const cases = [_][3][]const u8{
        .{ "Control-Shift-Left", "{ab cd.ef gh} 3 3 5", "" },
        .{ "Control-Shift-Right", "{ab cd.ef gh} 8 5 8", "" },
        .{ "Control-A", "{ab cd.ef gh} 0 0 5", "" },
        .{ "Control-E", "{ab cd.ef gh} 11 5 11", "" },
        .{ "Control-B", "{ab cd.ef gh} 4 4 5", "" },
        .{ "Control-F", "{ab cd.ef gh} 6 5 6", "" },
        .{ "Shift-Insert", "{ab cdZZ.ef gh} 7", "" },
        .{ "Shift-Delete", "{ab cd.ef gh} 5", "" },
        .{ "Shift-Delete {3 7}", "{ab f gh} 3", "" },
        .{ "Control-slash", "{ab cd.ef gh} 5 0 11", "" },
        .{ "Shift-Left {3 7}", "{ab cd.ef gh} 4 4 7", "{ab cd.ef gh} 4 3 4" },
        .{ "Shift-Right {3 7}", "{ab cd.ef gh} 6 3 6", "" },
        .{ "Shift-Home {3 7}", "{ab cd.ef gh} 0 0 7", "" },
        .{ "Shift-End {3 7}", "{ab cd.ef gh} 11 3 11", "" },
    };
    for (cases) |c| {
        try t.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, "key .entry {s}", .{c[0]})));
        try t.expectEqualStrings(if (c[2].len > 0) c[2] else c[1], try h.eval(try std.fmt.bufPrint(&buf, "key .ttk {s}", .{c[0]})));
    }
    try t.expectEqualStrings("cd.e", try h.eval("key .entry Control-Insert {3 7}; clipboard get"));
}

test "entry2: insert and delete of a ttk entry give the answer of the validation (#2542)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The results of wish 8.6.14 and 9.1.0.
    for ([_][2][]const u8{
        .{ "ttk::entry .e -validate key -validatecommand {return yes}; list [.e insert end abc] [.e delete 0] [.e insert end {}] [.e delete 0 0] [.e get]", "yes yes {} {} bc" },
        .{ ".e configure -validatecommand {return false}; list [.e insert end x] [.e get]", "false bc" },
        .{ ".e configure -validatecommand {expr 0} -invalidcommand {set z inv}; .e insert end x", "inv" },
        .{ ".e configure -validate focus; .e insert end x", "" },
        .{ "entry .c -validate key -validatecommand {expr 1}; .c insert end x", "" },
    }) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "entry2: set of a combobox gives the text of a trace that fails, with no error (#2542)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set v {}; proc tr args {error boom}; trace add variable v write tr; ttk::combobox .c -textvariable v; ttk::spinbox .s -textvariable v");
    for ([_][2][]const u8{
        .{ "list [catch {.c set q} m] $m [.c get] $v", "0 {can't set \"v\": boom} q q" },
        .{ "list [catch {.s set r} m] $m [.s get] $v", "0 {can't set \"v\": boom} r r" },
        .{ "trace remove variable v write tr; list [.c set a] [.s set b] $v", "{} {} b" },
    }) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}
