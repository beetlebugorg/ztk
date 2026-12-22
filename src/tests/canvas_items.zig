//! Tests of the canvas items against `wish`: the item bindings, the
//! indices of a polygon and a line, and the messages and the error codes.
//! The expected values come from Tk 8.6.16 and Tk 9.1.0 under `xvfb-run`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// Each script gives the text after it, with the level of Tk 8.6 and 9.1.
fn expectBoth(h: *Harness, cases: []const [2][]const u8) !void {
    for ([_]bool{ false, true }) |nine| {
        if (nine) try h.it.setTclVersion(.v9_1) else try h.it.setTclVersion(.v8_6);
        try expectNow(h, cases);
    }
}

fn expectNow(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        errdefer std.debug.print("script {s}\n", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(c[0]));
    }
}

/// `err SCRIPT` gives the message and the error code.
const err_proc = "proc err s {catch {uplevel #0 $s} m o; list $m [expr {[dict exists $o -errorcode] ? [dict get $o -errorcode] : {NONE}}]}; canvas .c -width 200 -height 200 -bd 0 -highlightthickness 0; pack .c; update";

test "canvas items: a binding of a tag expression runs for each item that matches" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval(
        \\.c create rectangle 0 0 50 50 -fill red -tags {a b}
        \\.c create rectangle 100 0 150 50 -fill red -tags c
        \\foreach tag {{a||b} {a || b} all a {!c} {a&&b} {z||a} {current||z} {!current} {a||c} {all&&a} {"a"||z} 1} {
        \\    .c bind $tag <Button-1> [list lappend ::w $tag]
        \\}
        \\proc press x {
        \\    set ::w {}
        \\    event generate .c <Motion> -x $x -y 20
        \\    event generate .c <ButtonPress-1> -x $x -y 20
        \\    event generate .c <ButtonRelease-1> -x $x -y 20 -state 256
        \\    update
        \\    set ::w
        \\}
    );
    try expectBoth(&h, &.{
        .{ "press 20", "all a 1 a||b {a || b} !c a&&b z||a current||z a||c {\"a\"||z}" },
        .{ "press 120", "all current||z a||c" },
    });
    // An empty script takes the binding away; `break` ends the run.
    try expectNow(&h, &.{
        .{ ".c bind a||b <Button-1> {}; .c bind a&&b <Button-1> {lappend ::w stop; break}; press 20", "all a 1 {a || b} !c stop" },
        .{ ".c bind a||b", "" },
        .{ ".c bind a||c", "<Button-1>" },
    });
    try expectBoth(&h, &.{.{ "err {.c bind {a||} <Button-1> x}", "{missing tag in tag search expression} {TK CANVAS SEARCH NO_TAG}" }});
}

test "canvas items: a drag out of the current item gives Leave, and Enter when it comes back" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval(
        \\.c create rectangle 0 0 50 50 -fill red -tags a
        \\.c create rectangle 100 0 150 50 -fill red -tags c
        \\foreach {tag} {a c} {foreach {e l} {Enter E Leave L Motion M ButtonPress P ButtonRelease R} {.c bind $tag <$e> "append w $tag$l"}}
        \\proc g {e x {state 0}} {
        \\    set ::w {}
        \\    event generate .c <$e> -x $x -y 20 -state $state
        \\    update
        \\    list $::w [.c find withtag current]
        \\}
    );
    try expectBoth(&h, &.{
        .{ "g Motion 190; g Motion 20", "aEaM 1" },
        .{ "g ButtonPress-1 20", "aP 1" },
        .{ "g Motion 80 256", "aLaM 1" },
        .{ "g Motion 120 256", "aM 1" },
        .{ "g Motion 21 256", "aEaM 1" },
        .{ "g Motion 120 256", "aLaM 1" },
        // The release gives the item its Leave again, as in Tk.
        .{ "g ButtonRelease-1 120 256", "aRaLcE 2" },
        // A release over the item, with no motion before it.
        .{ "g Motion 20; g ButtonPress-1 20; g Motion 80 256", "aLaM 1" },
        .{ "g ButtonRelease-1 20 256", "aRaE 1" },
        // A second button in the drag keeps the item.
        .{ "g ButtonPress-1 20; g Motion 120 256; g ButtonPress-2 120 256", "aP 1" },
        .{ "g ButtonRelease-2 121 768", "aR 1" },
        .{ "g Motion 20 256", "aEaM 1" },
        .{ "g ButtonRelease-1 20 256", "aR 1" },
        // The pointer leaves the window.
        .{ "g ButtonPress-1 20; g Leave 300 256", "aL 1" },
        .{ "g Enter 20 256", "aE 1" },
        .{ "g ButtonRelease-1 20 256", "aR 1" },
    });
}

test "canvas items: a Leave in a drag can destroy the canvas or its item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval(
        \\proc drag script {
        \\    catch {destroy .c}
        \\    canvas .c -width 200 -height 200; pack .c
        \\    .c create rectangle 0 0 50 50 -fill red -tags a
        \\    .c bind a <Leave> $script
        \\    update
        \\    event generate .c <Motion> -x 20 -y 20
        \\    event generate .c <ButtonPress-1> -x 20 -y 20
        \\    event generate .c <Motion> -x 120 -y 20 -state 256
        \\    update
        \\}
    );
    try expectNow(&h, &.{
        .{ "drag {destroy .c}; winfo exists .c", "0" },
        .{ "drag {.c delete a}; .c find all", "" },
    });
}

test "canvas items: moveto puts the box of the lowest item at the point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    try expectBoth(&h, &.{
        .{ ".c delete all; .c create line 0 0 50 50 -tags a; .c create rectangle -100 -100 0 0 -tags {a r}; .c moveto a 10 10; .c coords a", "12.0 12.0 62.0 62.0" },
        .{ ".c coords r", "-88.0 -88.0 12.0 12.0" },
        .{ ".c moveto a {} 40; .c coords a", "12.0 42.0 62.0 92.0" },
        .{ ".c lower r; .c moveto a 10 10; .c coords r", "11.0 11.0 111.0 111.0" },
        .{ ".c create polygon {} -tags z; .c create line 5 5 9 9 -tags {z l}; .c moveto z 20 20; .c coords l", "26.0 26.0 30.0 30.0" },
        .{ "lmap type {image bitmap window} {set i [.c create $type 50 50]; .c moveto $i 20 20; .c coords $i}", "{20.0 20.0} {20.0 20.0} {20.0 20.0}" },
        .{ ".c moveto nosuch {} {}", "" },
    });
    try expectNow(&h, &.{
        .{ "err {.c moveto nosuch x 1}", "{expected screen distance but got \"x\"} {TK VALUE PIXELS}" },
        .{ "err {.c moveto nosuch {} x}", "{expected screen distance but got \"x\"} {TK VALUE PIXELS}" },
    });
}

test "canvas items: the indices of a polygon wrap" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval("proc p args {.c delete all; .c create polygon 1 1 9 9 9 1 5 5 -tags p; set r [.c {*}$args]; if {[lindex $args 0] eq {index}} {return $r}; .c coords p}");
    try expectBoth(&h, &.{
        .{ "p index p 10", "2" },
        .{ "p index p 15", "6" },
        .{ "p index p end", "8" },
        .{ "p dchars p end", "9.0 9.0 9.0 1.0 5.0 5.0" },
        .{ "p dchars p 0 end", "9.0 9.0 9.0 1.0 5.0 5.0" },
        .{ "p dchars p end 2", "9.0 1.0 5.0 5.0" },
        .{ "p dchars p 2 6", "1.0 1.0" },
        .{ "p dchars p 2 0", "" },
        // Tk takes out two points here, but not the two of the range.
        .{ "p dchars p 6 0", "1.0 1.0 9.0 9.0" },
        .{ "p insert p 10 {20 21}", "1.0 1.0 20.0 21.0 9.0 9.0 9.0 1.0 5.0 5.0" },
        .{ "p insert p end {20 21}", "1.0 1.0 9.0 9.0 9.0 1.0 5.0 5.0 20.0 21.0" },
        .{ "p imove p 10 20 21", "1.0 1.0 20.0 21.0 9.0 1.0 5.0 5.0" },
        .{ "p imove p end 20 21", "9.0 9.0 20.0 21.0 9.0 1.0 5.0 5.0" },
        .{ ".c delete all; .c create polygon {} -tags p; list [.c index p 4] [.c dchars p 0] [.c insert p 2 {1 2}] [.c coords p]", "0 {} {} {1.0 2.0}" },
    });
    try expectNow(&h, &.{
        .{ "p index p 8", "0" },
        .{ "p index p -3", "0" },
        .{ "p index p end-1", "6" },
        .{ "p insert p 8 {20 21}", "20.0 21.0 1.0 1.0 9.0 9.0 9.0 1.0 5.0 5.0" },
        .{ "p dchars p -2", "9.0 9.0 9.0 1.0 5.0 5.0" },
    });
    try h.it.setTclVersion(.v8_6);
    try expectNow(&h, &.{
        .{ "p index p 8", "8" },
        .{ "p index p -3", "-4" },
        .{ "p insert p 8 {20 21}", "1.0 1.0 9.0 9.0 9.0 1.0 5.0 5.0 20.0 21.0" },
        .{ "p insert p -1 {20 21}", "1.0 1.0 9.0 9.0 9.0 1.0 20.0 21.0 5.0 5.0" },
        .{ "p dchars p -2", "1.0 1.0 9.0 9.0 9.0 1.0" },
    });
}

test "canvas items: imove at the end of a line appends the point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval("proc l i {.c delete all; .c create line 1 1 9 9 5 5 -tags l; .c imove l $i 20 21; .c coords l}");
    try expectBoth(&h, &.{
        .{ "l end", "1.0 1.0 9.0 9.0 5.0 5.0 20.0 21.0" },
        .{ "l 6", "1.0 1.0 9.0 9.0 5.0 5.0 20.0 21.0" },
        .{ "l 99", "1.0 1.0 9.0 9.0 5.0 5.0 20.0 21.0" },
        .{ "l 5", "1.0 1.0 9.0 9.0 20.0 21.0" },
        .{ "l @8,8", "1.0 1.0 20.0 21.0 5.0 5.0" },
        .{ "l -1", "20.0 21.0 9.0 9.0 5.0 5.0" },
    });
}

test "canvas items: a scale factor of zero is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    try expectBoth(&h, &.{
        .{ ".c delete all; .c create line 1 1 9 9 -tags l; err {.c scale l 0 0 0 1}", "{scale factor cannot be zero} {TK CANVAS BAD_SCALE}" },
        .{ "err {.c scale nosuch 0 0 1 0.0}", "{scale factor cannot be zero} {TK CANVAS BAD_SCALE}" },
        .{ ".c coords l", "1.0 1.0 9.0 9.0" },
        .{ "err {.c scale l 0 0 0 x}", "{expected floating-point number but got \"x\"} {TCL VALUE NUMBER}" },
    });
}

test "canvas items: a canvas is no window item of itself" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval("toplevel .t; button .c.b; button .d");
    try expectBoth(&h, &.{
        .{ "err {.c create window 10 10 -window .c}", "{can't use .c in a window item of this canvas} {TK GEOMETRY HIERARCHY}" },
        .{ ".c delete all; .c create window 1 1 -tags w; err {.c itemconfigure w -window .c}", "{can't use .c in a window item of this canvas} {TK GEOMETRY HIERARCHY}" },
        .{ ".c itemcget w -window", "" },
        .{ "err {.c itemconfigure w -window .t}", "{can't use .t in a window item of this canvas} {TK GEOMETRY HIERARCHY}" },
        .{ "err {.c itemconfigure w -window .nosuch}", "{bad window path name \".nosuch\"} {TK LOOKUP WINDOW .nosuch}" },
        .{ ".c itemconfigure w -window .c.b; .c itemconfigure w -window .d; .c itemcget w -window", ".d" },
    });
}

test "canvas items: select with no text item is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    try expectBoth(&h, &.{
        .{ ".c delete all; .c create rectangle 0 0 9 9 -tags {r a}; .c create text 5 5 -text hello -tags {t a}; err {.c select from nosuch 0}", "{can't find an indexable and selectable item \"nosuch\"} {TK CANVAS SELECTABLE_ITEM}" },
        .{ "err {.c select to r 0}", "{can't find an indexable and selectable item \"r\"} {TK CANVAS SELECTABLE_ITEM}" },
        .{ "err {.c select adjust r bogus}", "{can't find an indexable and selectable item \"r\"} {TK CANVAS SELECTABLE_ITEM}" },
        .{ "err {.c select clear r}", "{can't find an indexable and selectable item \"r\"} {TK CANVAS SELECTABLE_ITEM}" },
        .{ "err {.c select clear t}", "{wrong # args: should be \".c select clear\"} {TCL WRONGARGS}" },
        .{ ".c select from a 1; .c select to a 2; expr {[.c select item] == [.c find withtag t]}", "1" },
    });
}

test "canvas items: the messages of a bad option, search, dash, and arrow shape" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    try expectBoth(&h, &.{
        .{ ".c delete all; .c create line 1 1 9 9 -tags r; err {.c itemconfigure r -s red}", "{ambiguous option \"-s\"} {TK LOOKUP OPTION -s}" },
        .{ "err {.c itemcget r -s}", "{ambiguous option \"-s\"} {TK LOOKUP OPTION -s}" },
        .{ "err {.c itemcget r -zz}", "{unknown option \"-zz\"} {TK LOOKUP OPTION -zz}" },
        .{ "err {.c itemcget r -}", "{unknown option \"-\"} {TK LOOKUP OPTION -}" },
        .{ "err {.c addtag q above a b}", "{wrong # args: should be \".c addtag q above tagOrId\"} {TCL WRONGARGS}" },
        .{ "err {.c find above a b}", "{wrong # args: should be \".c find above tagOrId\"} {TCL WRONGARGS}" },
        .{ "err {.c itemconfigure r -dash -1}", "{bad dash list \"-1\": must be a list of integers or a format like \"-..\"} {TK VALUE DASH}" },
        .{ "err {.c itemconfigure r -dash {. x}}", "{bad dash list \". x\": must be a list of integers or a format like \"-..\"} {TK VALUE DASH}" },
        .{ "err {.c itemconfigure r -dash {1 -1}}", "{expected integer in the range 1..255 but got \"-1\"} {TK VALUE DASH}" },
        .{ "err {.c itemconfigure r -arrowshape {1 2 x}}", "{bad arrow shape \"1 2 x\": must be list with three numbers} {TK CANVAS ARROW_SHAPE}" },
        .{ "err {.c itemconfigure r -arrowshape {1 2}}", "{bad arrow shape \"1 2\": must be list with three numbers} {TK CANVAS ARROW_SHAPE}" },
    });
}

test "canvas items: the error codes of Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval("proc code s {lindex [err $s] 1}; .c create text 5 5 -text a -tags t; .c create polygon 1 1 9 9 5 1 -tags p; .c create line 1 1 9 9 -tags l");
    try expectBoth(&h, &.{
        .{ "err {.c index t sel.first}", "{selection isn't in item} {TK CANVAS UNSELECTED}" },
        .{ "code {.c bind t <Configure> x}", "TK CANVAS BAD_EVENTS" },
        .{ "err {.c bind t <Configure>}", "{} NONE" },
        .{ "code {.c find withtag {a&&\"\"}}", "TK CANVAS SEARCH EMPTY" },
        .{ "code {.c find withtag {a&&\"x}}", "TK CANVAS SEARCH ENDQUOTE" },
        .{ "code {.c find withtag {a&&\"x y\"z}}", "TK CANVAS SEARCH BAD_OP" },
        .{ "code {.c find withtag {!!a}}", "TK CANVAS SEARCH COMPLEXITY" },
        .{ "code {.c find withtag {a&&b&c}}", "TK CANVAS SEARCH INCOMPLETE_OP" },
        .{ "code {.c find withtag {a||b|c}}", "TK CANVAS SEARCH INCOMPLETE_OP" },
        .{ "code {.c find withtag {&&c}}", "TK CANVAS SEARCH UNEXPECTED" },
        .{ "code {.c find withtag {a&&}}", "TK CANVAS SEARCH NO_TAG" },
        .{ "code {.c index p bogus}", "TK CANVAS ITEM_INDEX POLY" },
        .{ "code {.c index l bogus}", "TK CANVAS ITEM_INDEX LINE" },
        .{ "code {.c create polygon 1 2 3}", "TK CANVAS COORDS POLYGON" },
        .{ "err {.c itemconfigure p -fill #12345}", "{invalid color name \"#12345\"} {TK VALUE COLOR}" },
        .{ "code {.c itemconfigure p -fill nocolor}", "TK LOOKUP COLOR nocolor" },
    });
}

test "canvas items: insert ignores a list of bad coordinates" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    _ = try h.eval("proc ins {type s} {.c delete all; .c create $type 1 1 9 9 5 1 -tags p; .c insert p 2 $s; .c coords p}");
    try expectBoth(&h, &.{
        .{ "ins line {1 Q}", "1.0 1.0 9.0 9.0 5.0 1.0" },
        .{ "ins line 1", "1.0 1.0 9.0 9.0 5.0 1.0" },
        .{ "ins line {1c 2}", "1.0 1.0 9.0 9.0 5.0 1.0" },
        .{ "ins line \"1 \\{\"", "1.0 1.0 9.0 9.0 5.0 1.0" },
        .{ "ins polygon {1 Q}", "1.0 1.0 9.0 9.0 5.0 1.0" },
        .{ "ins line {3 4}", "1.0 1.0 3.0 4.0 9.0 9.0 5.0 1.0" },
        .{ "err {.c insert p 2 {1 Q}}", "{} NONE" },
        .{ ".c rchars p 2 2 {1 Q}; .c coords p", "1.0 1.0 9.0 9.0 5.0 1.0" },
    });
}

test "canvas items: a default color reads #000000" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(err_proc);
    try expectBoth(&h, &.{
        .{ ".c delete all; .c create line 1 1 9 9 -tags l; .c itemcget l -fill", "#000000" },
        .{ ".c itemconfigure l -fill", "-fill {} {} #000000 #000000" },
        .{ ".c create rectangle 1 1 9 9 -tags r; list [.c itemcget r -outline] [.c itemcget r -fill]", "{#000000} {}" },
        .{ ".c create text 1 1 -tags t; .c itemcget t -fill", "#000000" },
        .{ ".c create bitmap 1 1 -tags b; .c itemcget b -foreground", "#000000" },
        .{ ".c itemconfigure l -fill black; .c itemcget l -fill", "black" },
    });
}
