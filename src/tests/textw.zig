//! Tests of the `text` widget: the options, the indexes, `insert`,
//! `delete`, `get`, `compare`, `count`, `replace`, and the marks with
//! their gravity. The expected texts are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const Harness = @import("../testing.zig").Harness;
const Watchdog = @import("../testing.zig").Watchdog;
const t = std.testing;

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("{s}: {}\n", .{ c[0], e });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = try h.evalError(c[0]);
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

test "textw: options and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t");
    try expectEvals(&h, &.{
        .{ ".t configure -wrap", "-wrap wrap Wrap char char" },
        .{ ".t configure -font", "-font font Font TkFixedFont TkFixedFont" },
        .{ ".t configure -height", "-height height Height 24 24" },
        .{ ".t configure -width", "-width width Width 80 80" },
        .{ ".t configure -cursor", "-cursor cursor Cursor xterm xterm" },
        .{ ".t configure -startline", "-startline {} {} {} {}" },
        .{ ".t configure -insertunfocussed", "-insertunfocussed insertUnfocussed InsertUnfocussed none none" },
        .{ ".t configure -tabstyle", "-tabstyle tabStyle TabStyle tabular tabular" },
        .{ ".t configure -autoseparators", "-autoseparators autoSeparators AutoSeparators 1 1" },
        .{ "llength [.t configure]", "44" },
        .{ "llength [.t configure -all]", "48" },
        .{ ".t index end", "2.0" },
        .{ ".t index end-1c", "1.0" },
        .{ ".t get 1.0 end", "\n" },
    });
    try expectErrors(&h, &.{
        .{ ".t configure -wrap foo", "bad wrap \"foo\": must be char, none, or word" },
        .{ ".t configure -state foo", "bad state \"foo\": must be disabled or normal" },
        .{ ".t configure -tabstyle x", "bad tabstyle \"x\": must be tabular or wordprocessor" },
        .{ ".t configure -insertunfocussed x", "bad insertunfocussed \"x\": must be hollow, none, or solid" },
        .{ ".t configure -maxundo x", "expected integer but got \"x\"" },
        .{ ".t bogus", "bad option \"bogus\": must be bbox, cget, compare, configure, count, debug, delete, dlineinfo, dump, edit, get, image, index, insert, mark, peer, pendingsync, replace, scan, search, see, sync, tag, window, xview, or yview" },
        .{ ".t index", "wrong # args: should be \".t index index\"" },
        .{ ".t index 1.0 2.0", "wrong # args: should be \".t index index\"" },
        .{ ".t index foo", "bad text index \"foo\"" },
        .{ ".t index sel.first", "text doesn't contain any characters tagged with \"sel\"" },
        .{ ".t compare 1.0", "wrong # args: should be \".t compare index1 op index2\"" },
        .{ ".t compare 1.0 foo 2.0", "bad comparison operator \"foo\": must be <, <=, ==, >=, >, or !=" },
        .{ ".t compare 1.0 = 1.0", "bad comparison operator \"=\": must be <, <=, ==, >=, >, or !=" },
        .{ ".t compare foo < 1.0", "bad text index \"foo\"" },
        .{ ".t count 1.0", "wrong # args: should be \".t count ?-option value ...? index1 index2\"" },
        .{ ".t count -bogus 1.0 2.0", "bad option \"-bogus\" must be -chars, -displaychars, -displayindices, -displaylines, -indices, -lines, -update, -xpixels, or -ypixels" },
        .{ ".t count -d 1.0 2.0", "bad option \"-d\" must be -chars, -displaychars, -displayindices, -displaylines, -indices, -lines, -update, -xpixels, or -ypixels" },
        .{ ".t get", "wrong # args: should be \".t get ?-displaychars? ?--? index1 ?index2 ...?\"" },
        .{ ".t get 1.0 foo", "bad text index \"foo\"" },
        .{ ".t get -bogus 1.0 1.1", "bad text index \"-bogus\"" },
        .{ ".t get -displaychars", "bad text index \"-displaychars\"" },
        .{ ".t delete", "wrong # args: should be \".t delete index1 ?index2 ...?\"" },
        .{ ".t delete foo", "bad text index \"foo\"" },
        .{ ".t insert 1.0", "wrong # args: should be \".t insert index chars ?tagList chars tagList ...?\"" },
        .{ ".t replace 1.0", "wrong # args: should be \".t replace index1 index2 chars ?tagList chars tagList ...?\"" },
        .{ ".t mark", "wrong # args: should be \".t mark option ?arg ...?\"" },
        .{ ".t mark bogus", "bad mark option \"bogus\": must be gravity, names, next, previous, set, or unset" },
        .{ ".t mark set", "wrong # args: should be \".t mark set markName index\"" },
        .{ ".t mark set insert foo", "bad text index \"foo\"" },
        .{ ".t mark next", "wrong # args: should be \".t mark next index\"" },
        .{ ".t mark next foo", "bad text index \"foo\"" },
        .{ ".t mark names x", "wrong # args: should be \".t mark names\"" },
        .{ ".t mark gravity", "wrong # args: should be \".t mark gravity markName ?gravity?\"" },
        .{ ".t mark gravity zz", "there is no mark named \"zz\"" },
        .{ ".t mark gravity insert up", "bad mark gravity \"up\": must be left or right" },
    });
}

test "textw: insert, delete, get, count, and replace" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end \"hello world\\nsecond line\\nthird\"");
    try expectEvals(&h, &.{
        .{ ".t index end", "4.0" },
        .{ ".t index insert", "3.5" },
        .{ ".t index {end - 1 c}", "3.5" },
        .{ ".t index 2.3-10c", "1.5" },
        .{ ".t index 3.end-1lines", "2.5" },
        .{ ".t index {insert wordend}", "4.0" },
        .{ ".t index @0,0", "1.0" },
        .{ ".t compare 1.0 < 2.0", "1" },
        .{ ".t count 1.0 end", "30" },
        .{ ".t count -lines 1.0 end", "3" },
        .{ ".t count -chars -lines 1.0 3.2", "26 2" },
        .{ ".t count 3.0 1.0", "-24" },
        .{ ".t count -c 1.0 2.0", "12" },
        .{ ".t count -update 1.0 2.0", "12" },
        .{ ".t get 1.0 1.5 2.0 2.3", "hello sec" },
        .{ ".t get -displaychars 1.0 1.5", "hello" },
        .{ ".t get -- 1.0 1.1", "h" },
        .{ ".t get 2.0 1.0", "" },
        .{ ".t delete 1.0 1.6; .t get 1.0 end", "world\nsecond line\nthird\n" },
        .{ ".t delete end; .t delete 1.0 1.1 2.0 2.1; .t get 1.0 end", "orld\necond line\nthird\n" },
        .{ ".t delete 3.0 1.0; .t insert 1.0 a {} b {x y}; .t get 1.0 1.10", "aborld" },
        .{ ".t replace 1.0 1.2 ZZ; .t get 1.0 1.end", "ZZorld" },
        .{ ".t delete 1.0 end; .t index end", "2.0" },
        .{ ".t get 1.0 end", "\n" },
        .{ ".t insert end abc; .t get 1.0 1.1 1.2", "a c" },
        .{ ".t delete 1.0 1.1 1.2; .t get 1.0 end", "b\n" },
        .{ ".t insert 1.0 a tag b; .t get 1.0 end", "abb\n" },
        .{ ".t replace 1.0 0.0 x; .t get 1.0 end", "xabb\n" },
        .{ ".t delete 1.0 end; .t insert end \"a\\nb\"; .t delete 2.0 end; .t get 1.0 end", "a\n" },
        .{ ".t insert end \"\\nb\"; .t delete end-1c; .t get 1.0 end", "a\nb\n" },
        .{ ".t configure -state disabled; .t insert end zz; .t get 1.0 end", "a\nb\n" },
    });
    try expectErrors(&h, &.{
        .{ ".t replace 1.1 1.0 x", "index \"1.0\" before \"1.1\" in the text" },
    });
}

test "textw: marks and their gravity" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end \"ab\\ncd\\n\"");
    try expectEvals(&h, &.{
        .{ ".t mark names", "insert current" },
        .{ ".t mark set a 1.1; .t mark set b 1.1; .t mark gravity b", "right" },
        .{ ".t mark gravity b left; .t mark gravity b", "left" },
        .{ ".t insert 1.1 X; list [.t index a] [.t index b]", "1.2 1.1" },
        .{ ".t mark next 1.0", "b" },
        .{ ".t mark next b", "a" },
        .{ ".t mark previous a", "b" },
        .{ ".t mark previous 1.1", "" },
        .{ ".t mark set c 2.1; .t delete 1.0 2.2; list [.t index a] [.t index b] [.t index c]", "1.0 1.0 1.0" },
        .{ ".t mark next 3.0", "" },
        .{ ".t mark unset a zz insert; .t mark names", "insert current b c" },
        .{ ".t mark set m end; .t index m", "3.0" },
        .{ ".t mark set insert end; .t index insert", "2.0" },
        .{ ".t mark set end 1.0; .t index end", "1.0" },
    });
}

test "textw: tags, their ranges, and their options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The relief of sel is the one of Tk on X11; Windows has its own.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    _ = try h.eval("text .t; .t insert end \"hello world\\nsecond line\\nthird\"");
    try expectEvals(&h, &.{
        .{ "set ::ztk::priv::windowingsystem win32; text .w; .w tag configure sel -relief", "-relief {} {} {} flat" },
        .{ "destroy .w; set ::ztk::priv::windowingsystem x11", "x11" },
        .{ ".t tag names", "sel" },
        .{ ".t tag configure sel -background", "-background {} {} {} #c3c3c3" },
        .{ ".t tag configure sel -relief", "-relief {} {} {} raised" },
        .{ ".t tag add a 1.0 1.5 2.0 2.3; .t tag add b 1.3; .t tag ranges a", "1.0 1.5 2.0 2.3" },
        .{ ".t tag names", "sel a b" },
        .{ ".t tag names 1.3", "a b" },
        .{ ".t tag add a 1.4 1.8; .t tag ranges a", "1.0 1.8 2.0 2.3" },
        .{ ".t tag remove a 1.2 1.3; .t tag ranges a", "1.0 1.2 1.3 1.8 2.0 2.3" },
        .{ ".t insert 1.1 XY; .t tag ranges a", "1.0 1.4 1.5 1.10 2.0 2.3" },
        .{ ".t insert 1.0 ZZ; .t tag ranges a", "1.2 1.6 1.7 1.12 2.0 2.3" },
        .{ ".t insert 1.4 QQ b; list [.t tag ranges a] [.t tag ranges b]", "{1.2 1.4 1.6 1.8 1.9 1.14 2.0 2.3} {1.4 1.6 1.9 1.10}" },
        .{ "list [.t index a.first] [.t index a.last]", "1.2 2.3" },
        .{ ".t tag nextrange a 1.0", "1.2 1.4" },
        .{ ".t tag nextrange a 1.3 2.0", "1.6 1.8" },
        .{ ".t tag nextrange a 2.1", "" },
        .{ ".t tag prevrange a end", "2.0 2.3" },
        .{ ".t tag prevrange a 2.1", "2.0 2.3" },
        .{ ".t tag prevrange a 1.0", "" },
        .{ ".t tag configure a -foreground red; .t tag configure a -foreground", "-foreground {} {} {} red" },
        .{ ".t tag cget a -fg", "" },
        .{ ".t tag configure zz -background blue; .t tag raise a; .t tag names", "sel b zz a" },
        .{ ".t tag lower a b; .t tag names", "sel a b zz" },
        .{ ".t tag raise a b; .t tag names", "sel b a zz" },
        .{ ".t tag delete b zz nonesuch sel; .t tag names", "sel a" },
        .{ ".t tag bind a <1> {puts hi}; .t tag bind a <Motion> {puts m}; .t tag bind a", "<Motion> <Button-1>" },
        .{ ".t tag bind a <1>", "puts hi" },
        .{ ".t tag add a 3.0 end; .t tag ranges a", "1.2 1.4 1.6 1.8 1.9 1.14 2.0 2.3 3.0 4.0" },
        .{ ".t delete 1.0 2.0; .t tag ranges a", "1.0 1.3 2.0 3.0" },
        .{ ".t tag configure a -font {Courier 12} -lmargin1 1c; .t tag cget a -lmargin1", "1c" },
        .{ ".t tag configure a -elide 1; .t tag cget a -elide", "1" },
        .{ ".t tag configure a -elide {}; .t tag cget a -elide", "" },
        .{ ".t tag remove a 1.0 end; .t tag ranges a", "" },
    });
    try expectErrors(&h, &.{
        .{ ".t index a.first", "text doesn't contain any characters tagged with \"a\"" },
        .{ ".t index c.first", "bad text index \"c.first\"" },
        .{ ".t tag configure a -bogus 1", "unknown option \"-bogus\"" },
        .{ ".t tag configure a -fo", "unknown option \"-fo\"" },
        .{ ".t tag configure a -wrap foo", "bad wrap \"foo\": must be char, none, word, or " },
        .{ ".t tag configure a -elide foo", "expected boolean value but got \"foo\"" },
        .{ ".t tag configure a -justify foo", "bad justification \"foo\": must be left, right, or center" },
        .{ ".t tag configure a -offset foo", "bad screen distance \"foo\"" },
        .{ ".t tag configure a -tabs {1c foo}", "bad tab alignment \"foo\": must be left, right, center, or numeric" },
        .{ ".t tag configure a -tabstyle foo", "bad tabstyle \"foo\": must be tabular, wordprocessor, or " },
        .{ ".t tag raise nonesuch", "tag \"nonesuch\" isn't defined in text widget" },
        .{ ".t tag cget nonesuch -fg", "tag \"nonesuch\" isn't defined in text widget" },
        .{ ".t tag bind a <Foo> x", "bad event type or keysym \"Foo\"" },
        .{ ".t tag bind a <Configure> x", "requested illegal events; only key, button, motion, enter, leave, and virtual events may be used" },
        .{ ".t tag", "wrong # args: should be \".t tag option ?arg ...?\"" },
        .{ ".t tag bogus", "bad tag option \"bogus\": must be add, bind, cget, configure, delete, lower, names, nextrange, prevrange, raise, ranges, or remove" },
        .{ ".t tag add a", "wrong # args: should be \".t tag add tagName index1 ?index2 index1 index2 ...?\"" },
        .{ ".t tag remove a", "wrong # args: should be \".t tag remove tagName index1 ?index2 index1 index2 ...?\"" },
        .{ ".t tag ranges", "wrong # args: should be \".t tag ranges tagName\"" },
        .{ ".t tag nextrange a", "wrong # args: should be \".t tag nextrange tagName index1 ?index2?\"" },
        .{ ".t tag cget a", "wrong # args: should be \".t tag cget tagName option\"" },
        .{ ".t tag names 1.0 2.0", "wrong # args: should be \".t tag names ?index?\"" },
        .{ ".t tag delete", "wrong # args: should be \".t tag delete tagName ?tagName ...?\"" },
        .{ ".t tag raise", "wrong # args: should be \".t tag raise tagName ?aboveThis?\"" },
    });
}

test "textw: tag bindings with Enter and Leave, and the paint of tags" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\text .t -width 20 -height 4 -bd 0 -highlightthickness 0 -padx 0 -pady 0; place .t -x 0 -y 0
        \\.t insert end "link here\nplain"
        \\.t tag add link 1.0 1.4
        \\.t tag configure link -foreground blue -underline 1 -background yellow
        \\.t tag bind link <Enter> {lappend log enter}
        \\.t tag bind link <Leave> {lappend log leave}
        \\.t tag bind link <Button-1> {lappend log click}
        \\bind .t <Button-1> {lappend log widget}
        \\update
    );
    h.head.pointerMove(h.win, 3, 3);
    try h.update();
    try t.expectEqualStrings("enter", try h.eval("set log"));
    try t.expectEqualStrings("1.0", try h.eval(".t index current"));
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("enter click widget", try h.eval("set log"));
    h.head.pointerMove(h.win, 3, 40);
    try h.update();
    try t.expectEqualStrings("enter click widget leave", try h.eval("set log"));
    try t.expectEqualStrings("2.0", try h.eval(".t index current"));
    // An elided range has no width, so the text after it moves left.
    const x0 = try h.eval("lindex [.t count -xpixels 1.0 1.6] 0");
    _ = try h.eval(".t tag configure link -elide 1");
    const x1 = try h.eval(".t count -xpixels 1.0 1.6");
    try t.expect(!std.mem.eql(u8, x0, x1));
}

test "textw: a right-to-left paragraph goes to the right edge" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 40 -height 4; pack .t
        \\.t insert end "\u05e9\u05dc\u05d5\u05dd \u05e2\u05d5\u05dc\u05dd\nhello\n12 \u05e9\u05dc\u05d5\u05dd\n"
        \\update
    );
    // The end of the Hebrew line is at the right edge, within the
    // border, the highlight, and the padding of the widget.
    try expectEvals(&h, &.{
        .{ "lassign [.t dlineinfo 1.0] x - w; expr {[winfo width .t] - ($x + $w) < 12}", "1" },
        .{ "expr {[lindex [.t dlineinfo 3.0] 0] > 100}", "1" },
        .{ "expr {[lindex [.t dlineinfo 2.0] 0] < 12}", "1" },
    });
    // A tag with -justify keeps its place.
    _ = try h.eval(".t tag configure l -justify left; .t tag add l 1.0; update");
    try expectEvals(&h, &.{
        .{ "expr {[lindex [.t dlineinfo 1.0] 0] < 12}", "1" },
    });
}

test "textw: the boxes of right-to-left characters follow the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 40 -height 4; pack .t
        \\.t insert end "abc \u05e9\u05dc\u05d5\u05dd def\n"
        \\update
        \\proc x {i} { lindex [.t bbox $i] 0 }
    );
    try expectEvals(&h, &.{
        // The first Hebrew letter is at the right end of its word, and
        // the word sits between the two Latin words.
        .{ "expr {[x 1.4] > [x 1.5] && [x 1.5] > [x 1.6] && [x 1.6] > [x 1.7]}", "1" },
        .{ "expr {[x 1.3] < [x 1.7] && [x 1.4] < [x 1.8]}", "1" },
        .{ "expr {[lindex [.t bbox 1.4] 2] > 0}", "1" },
        // A point in the box of a letter gives that letter.
        .{ "lassign [.t bbox 1.4] x y; .t index @[expr {$x + 2}],[expr {$y + 2}]", "1.4" },
        .{ "lassign [.t bbox 1.6] x y; .t index @[expr {$x + 2}],[expr {$y + 2}]", "1.6" },
    });
    // A selection inside the word splits it into pieces; each letter
    // keeps its place.
    const before = try h.eval("lmap i {1.4 1.5 1.6 1.7 1.8} {x $i}");
    const kept = try std.testing.allocator.dupe(u8, before);
    defer std.testing.allocator.free(kept);
    _ = try h.eval(".t tag add sel 1.4 1.6; update");
    try std.testing.expectEqualStrings(kept, try h.eval("lmap i {1.4 1.5 1.6 1.7 1.8} {x $i}"));
}

test "textw: the view, wrap, see, bbox, and dlineinfo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -height 5 -width 20; pack .t
        \\for {set i 1} {$i <= 100} {incr i} { .t insert end "Line $i\n" }
        \\update
    );
    try expectEvals(&h, &.{
        .{ ".t xview", "0.0 1.0" },
        .{ ".t yview 10; .t index @0,0", "11.0" },
        .{ ".t see 1.0; .t index @0,0", "1.0" },
        .{ ".t bbox 90.0", "" },
        .{ "llength [.t bbox 1.0]", "4" },
        .{ "llength [.t dlineinfo 1.0]", "5" },
        .{ ".t count -displaylines 1.0 10.0", "9" },
        .{ ".t yview scroll 2 units; .t index @0,0", "3.0" },
        .{ ".t see 90.0; expr {[.t bbox 90.0] ne {}}", "1" },
        .{ ".t yview moveto 0; .t yview -pickplace 1.0; .t index @0,0", "1.0" },
        .{ "lindex [.t yview] 0", "0.0" },
        // A long line wraps at the width of the window. The fonts of ztk
        // differ from those of wish, so the count of display lines differs.
        .{ ".t delete 1.0 end; .t insert end [string repeat {word } 40]; expr {[.t count -displaylines 1.0 1.end] > 4}", "1" },
        .{ ".t configure -wrap none; update; .t count -displaylines 1.0 1.end", "0" },
        .{ "expr {[lindex [.t xview] 1] < 1.0}", "1" },
        .{ ".t xview moveto 1.0; expr {[lindex [.t xview] 0] > 0}", "1" },
    });
    try expectErrors(&h, &.{
        .{ ".t see", "wrong # args: should be \".t see index\"" },
        .{ ".t bbox", "wrong # args: should be \".t bbox index\"" },
        .{ ".t dlineinfo", "wrong # args: should be \".t dlineinfo index\"" },
        .{ ".t yview foo", "bad text index \"foo\"" },
        .{ ".t yview -pickplace", "wrong # args: should be \".t yview -pickplace lineNum|index\"" },
        .{ ".t xview foo", "bad option \"foo\": must be moveto or scroll" },
        .{ ".t yview moveto", "bad text index \"moveto\"" },
        .{ ".t yview scroll 1", "wrong # args: should be \".t yview scroll number units|pages|pixels\"" },
        .{ ".t yview scroll 1 foo", "bad argument \"foo\": must be units, pages, or pixels" },
    });
}

test "textw: undo, redo, edit, and the flag of edit modified" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t");
    // The expected texts are from wish 8.6.16.
    try expectEvals(&h, &.{
        .{ ".t edit undo", "" },
        .{ ".t edit modified", "0" },
        .{ ".t edit canundo", "0" },
        .{ ".t configure -undo 1; .t insert end abc; .t insert end def; .t edit canundo", "1" },
        .{ ".t edit undo; .t get 1.0 end-1c", "" },
        .{ ".t edit canredo", "1" },
        .{ ".t edit redo; .t get 1.0 end-1c", "abcdef" },
        .{ ".t edit separator; .t delete 1.0 1.2; .t insert 1.0 XY; .t edit undo; .t get 1.0 end-1c", "cdef" },
        .{ ".t index insert", "1.0" },
        .{ ".t edit undo; .t get 1.0 end-1c", "abcdef" },
        .{ ".t edit undo; .t get 1.0 end-1c", "" },
        .{ ".t edit redo; .t get 1.0 end-1c", "abcdef" },
        .{ ".t edit reset; .t edit canundo", "0" },
        .{ ".t edit modified", "1" },
        .{ ".t configure -autoseparators 0; .t edit reset; .t insert end 1; .t insert end 2; .t delete 1.0; .t edit undo; .t get 1.0 end-1c", "abcdef" },
        .{ ".t configure -autoseparators 1 -maxundo 2; .t edit reset; .t delete 1.0 end; foreach c {a b c d} {.t insert end $c; .t edit separator}; .t edit undo; .t edit undo; catch {.t edit undo} r; list $r [.t get 1.0 end-1c]", "{nothing to undo} ab" },
        .{ "update; set n 0; bind .t <<Modified>> {incr n}; .t edit modified 0; update; .t insert end x; update; list $n [.t edit modified]", "2 1" },
    });
    try expectErrors(&h, &.{
        .{ ".t edit", "wrong # args: should be \".t edit option ?arg ...?\"" },
        .{ ".t edit bogus", "bad edit option \"bogus\": must be canundo, canredo, modified, redo, reset, separator, or undo" },
        .{ ".t edit modified 1 2", "wrong # args: should be \".t edit modified ?boolean?\"" },
        .{ ".t edit modified foo", "expected boolean value but got \"foo\"" },
        .{ ".t edit undo 1", "wrong # args: should be \".t edit undo\"" },
        .{ ".t edit reset; .t edit redo", "nothing to redo" },
    });
}

test "textw: a redo of a group of inserts runs them in their first order" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The second insert is on a line that the first one makes. A redo of
    // the group in the wrong order inserted on a line that did not exist
    // and stopped the program (text-27.24 of Tk 8.6.16).
    _ = try h.eval("text .t -undo 1 -autoseparators 0; .t insert end \"A\\n\"; .t insert end \"B\\n\"; .t insert 1.0 X");
    try expectEvals(&h, &.{
        .{ ".t edit undo; .t get 1.0 end-1c", "" },
        .{ ".t edit redo; .t get 1.0 end-1c", "XA\nB\n" },
        .{ ".t edit undo; .t edit redo; .t get 1.0 end-1c", "XA\nB\n" },
        .{ ".t edit separator; .t delete 2.0 3.0; .t delete 1.0; .t edit undo; .t get 1.0 end-1c", "XA\nB\n" },
        .{ ".t edit redo; .t get 1.0 end-1c", "A\n" },
        // With -undo 0, canundo and canredo give 0, and the stacks stay.
        .{ ".t edit undo; list [.t edit canundo] [.t edit canredo]", "1 1" },
        .{ ".t configure -undo 0; list [.t edit canundo] [.t edit canredo]", "0 0" },
        .{ ".t configure -undo 1; list [.t edit canundo] [.t edit canredo]", "1 1" },
    });
}

test "textw: the class bindings for keys, clicks, and the selection" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 30 -height 5 -undo 1 -bd 0 -highlightthickness 0 -padx 0 -pady 0
        \\place .t -x 0 -y 0
        \\focus .t
        \\set sels 0
        \\bind .t <<Selection>> {incr sels}
        \\update
    );
    try h.head.typeText(h.win, "hello world");
    try h.head.press(h.win, "Return");
    try h.head.typeText(h.win, "two");
    try h.update();
    try t.expectEqualStrings("hello world\ntwo\n", try h.eval(".t get 1.0 end"));
    try t.expectEqualStrings("2.3", try h.eval(".t index insert"));
    try h.head.press(h.win, "Up");
    try h.head.press(h.win, "Home");
    try h.head.press(h.win, "Right");
    try h.head.press(h.win, "BackSpace");
    try h.update();
    try t.expectEqualStrings("ello world", try h.eval(".t get 1.0 1.end"));
    try h.head.press(h.win, "End");
    h.head.setMods(.{ .shift = true });
    try h.head.press(h.win, "Left");
    try h.head.press(h.win, "Left");
    h.head.setMods(.{});
    try h.update();
    try t.expectEqualStrings("1.8 1.10", try h.eval(".t tag ranges sel"));
    // A typed character replaces the selection.
    try h.head.typeText(h.win, "X");
    try h.update();
    try t.expectEqualStrings("ello worX", try h.eval(".t get 1.0 1.end"));
    try t.expectEqualStrings("1", try h.eval("expr {$sels > 0}"));
    // Control-z undoes the typed text and the delete of the selection.
    h.head.setMods(.{ .control = true });
    try h.head.press(h.win, "z");
    h.head.setMods(.{});
    try h.update();
    try t.expectEqualStrings("ello world", try h.eval(".t get 1.0 1.end"));
    // A double click selects a word.
    _ = try h.eval(".t tag remove sel 1.0 end; update");
    const box = try h.eval("lrange [.t bbox 1.1] 0 1");
    var it = std.mem.tokenizeScalar(u8, box, ' ');
    const bx = try std.fmt.parseFloat(f32, it.next().?);
    const by = try std.fmt.parseFloat(f32, it.next().?);
    h.head.pointerMove(h.win, bx + 1, by + 2);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("1.0 1.4", try h.eval(".t tag ranges sel"));
    try t.expectEqualStrings("1", try h.eval("expr {[lsearch [.t mark names] tk::anchor1] >= 0}"));
    // The disabled state blocks the keys.
    _ = try h.eval(".t configure -state disabled");
    try h.head.typeText(h.win, "q");
    try h.update();
    try t.expectEqualStrings("ello world", try h.eval(".t get 1.0 1.end"));
}

test "textw: search and dump" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t
        \\.t insert end "hello world\nHello again\nfoo bar foo"
        \\.t tag add b 1.2 1.4
        \\.t mark set m 2.3
    );
    // The expected texts are from wish 8.6.16.
    try expectEvals(&h, &.{
        .{ ".t search hello 1.0", "1.0" },
        .{ ".t search hello 1.1", "1.0" },
        .{ ".t search -nocase hello 1.1", "2.0" },
        .{ ".t search -backwards hello end", "1.0" },
        .{ ".t search -backwards hello 1.3", "1.0" },
        .{ ".t search -regexp {o+ [a-z]} 1.0", "1.4" },
        .{ ".t search -count n -regexp {f.o} 1.0; set n", "3" },
        .{ ".t search -all foo 1.0", "3.0 3.8" },
        .{ ".t search -all -count c o 1.0 2.0; set c", "1 1" },
        .{ ".t search xyz 1.0", "" },
        .{ ".t search hello 1.1 2.0", "" },
        .{ ".t search \"world\\nHe\" 1.0", "1.6" },
        .{ ".t search -regexp -nocase {^hello} 2.0", "2.0" },
        .{ ".t search -- -x 1.0", "" },
        .{ ".t search {} 1.0", "1.0" },
        .{ ".t dump 1.0 end", "text he 1.0 tagon b 1.2 text ll 1.2 tagoff b 1.4 text {o world\n} 1.4 text Hel 2.0 mark m 2.3 text {lo again\n} 2.3 text {foo bar foo} 3.0 mark insert 3.11 mark current 3.11 text {\n} 3.11" },
        .{ ".t dump -text 1.0 2.0", "text he 1.0 text ll 1.2 text {o world\n} 1.4" },
        .{ ".t dump -mark 1.0 end", "mark m 2.3 mark insert 3.11 mark current 3.11" },
        .{ ".t dump -tag 1.0 end", "tagon b 1.2 tagoff b 1.4" },
        .{ ".t dump 1.3", "text l 1.3" },
        .{ "set r {}; .t dump -command {lappend ::r} 1.0 1.5; set r", "text he 1.0 tagon b 1.2 text ll 1.2 tagoff b 1.4 text o 1.4" },
        .{ ".t dump -all 1.0 1.3", "text he 1.0 tagon b 1.2 text l 1.2" },
    });
    try expectErrors(&h, &.{
        .{ ".t search", "wrong # args: should be \".t search ?switches? pattern index ?stopIndex?\"" },
        .{ ".t search -bogus x 1.0", "bad switch \"-bogus\": must be --, -all, -backwards, -count, -elide, -exact, -forwards, -nocase, -nolinestop, -overlap, -regexp, or -strictlimits" },
        .{ ".t search x", "wrong # args: should be \".t search ?switches? pattern index ?stopIndex?\"" },
        .{ ".t search -regexp {(} 1.0", "couldn't compile regular expression pattern: parentheses () not balanced" },
        .{ ".t dump", "Usage: .t dump ?-all -image -text -mark -tag -window? ?-command script? index ?index2?" },
        .{ ".t dump -bogus 1.0", "bad option \"-bogus\": must be -all, -command, -image, -mark, -tag, -text, or -window" },
    });
}

test "textw: search of elided text, embeds, overlaps, and a backward search" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t
        \\.t insert end "foobar\nfoobar\nfoar"
        \\.t tag configure e -elide 1
        \\.t tag add e 1.2 1.4
        \\text .u
        \\.u insert end "foo\u30c9"
        \\frame .u.f
        \\.u window create end -window .u.f
        \\.u insert end "\u30cabar"
        \\text .v
        \\.v insert end "foobarfoobaaaaaaaaaaarfoo abcde abcde"
    );
    // The expected texts are from the tests of Tk 8.6.16 (text-22).
    try expectEvals(&h, &.{
        .{ "list [.t search -all -count c foar 1.3] $c", "{3.0 1.0} {4 6}" },
        .{ "list [.t search -strict -all -count c foar 1.3] $c", "3.0 4" },
        .{ ".t search -elide foar 1.0", "3.0" },
        .{ "list [.u search -count n \\u30c9\\u30ca 1.0] $n", "1.3 3" },
        .{ ".v search -backwards -regexp {fooba+rfoo} end", "1.6" },
        .{ ".v search -backwards -all -regexp {fooba+rfoo} end", "1.6" },
        .{ "list [.v search -regexp -all -overlap -count c {\\w+} 1.26] $c", "{1.26 1.32 1.0} {5 5 25}" },
        .{ ".v search -backwards -all {abcde} end 1.20", "1.32 1.26" },
        .{ "list [.v search -all -count c {} 1.2 1.5] $c", "{1.2 1.3 1.4} {0 0 0}" },
        .{ "list [.v search -regexp -all -count c {.*} 1.0] $c", "1.0 37" },
    });
    try expectErrors(&h, &.{
        .{ ".t search -", "ambiguous switch \"-\": must be --, -all, -backwards, -count, -elide, -exact, -forwards, -nocase, -nolinestop, -overlap, -regexp, or -strictlimits" },
        .{ ".t search -count", "no value given for \"-count\" option" },
        .{ ".t search -nolinestop x 1.0", "the \"-nolinestop\" option requires the \"-regexp\" option to be present" },
    });
}

test "textw: display counts and moves skip elided text, and sync" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t
        \\.t insert end "hello"
        \\.t tag configure e1 -elide 0
        \\.t tag configure e2 -elide 1
        \\.t tag add e1 1.0 1.5
        \\.t tag add e2 1.2 1.4
        \\text .u
        \\.u tag configure w -elide 1
        \\.u tag configure s -elide 0
        \\.u tag configure f -elide 1
        \\.u insert end "\n" {s f}
        \\.u insert end "\n" w
    );
    // The expected texts are from the tests of Tk 8.6.16 (text-11).
    try expectEvals(&h, &.{
        .{ ".t count -displaychars 1.0 1.5", "3" },
        .{ ".t count -displayindices 1.1 1.5", "2" },
        .{ ".t count -chars 1.0 1.5", "5" },
        .{ ".u count -displaychars 1.0 end", "1" },
        .{ ".u index {1.0 +1 display indices}", "4.0" },
        .{ ".u index {end -1 display chars}", "3.0" },
        .{ ".u index {end -2 display chars}", "1.0" },
        .{ ".u index {end -2 indices}", "2.0" },
        .{ ".t pendingsync", "1" },
        .{ ".t sync; .t pendingsync", "0" },
        .{ "set x 0; .t sync -command {set x 1}; set x", "0" },
        .{ "update; set x", "1" },
    });
    try expectErrors(&h, &.{
        .{ ".t pendingsync x", "wrong # args: should be \".t pendingsync\"" },
        .{ ".t sync x", "wrong # args: should be \".t sync ?-command command?\"" },
        .{ ".t sync -comx foo", "wrong option \"-comx\": should be \"-command\"" },
    });
}

test "textw: debug and scan" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -height 5; pack .t; for {set i 1} {$i <= 50} {incr i} {.t insert end \"line $i\\n\"}; update");
    // The expected texts are from wish 8.6.16.
    try expectEvals(&h, &.{
        .{ ".t debug", "0" },
        .{ ".t debug 1; .t debug", "1" },
        .{ ".t scan mark 0 100; .t scan dragto 0 90; expr {[lindex [.t yview] 0] > 0}", "1" },
    });
    try expectErrors(&h, &.{
        .{ ".t debug foo", "expected boolean value but got \"foo\"" },
        .{ ".t debug 0 1", "wrong # args: should be \".t debug boolean\"" },
        .{ ".t scan", "wrong # args: should be \".t scan mark x y\" or \".t scan dragto x y ?gain?\"" },
        .{ ".t scan foo 1 2", "bad scan option \"foo\": must be mark or dragto" },
        .{ ".t scan mark x 2", "expected integer but got \"x\"" },
        .{ ".t scan dragto 1 2 3 4", "wrong # args: should be \".t scan mark x y\" or \".t scan dragto x y ?gain?\"" },
    });
}

test "textw: embedded windows and images" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -width 30 -height 5; pack .t; .t insert end \"ab\\ncd\"; button .t.b; frame .f; button .f.b");
    try expectEvals(&h, &.{
        .{ ".t window create 1.1 -window .t.b", "" },
        .{ ".t window create 1.2 -create {frame %W.c -width 20 -height 30}", "" },
        .{ ".t window names", ".t.b" },
        .{ ".t index .t.b", "1.1" },
        .{ ".t get 1.0 end", "ab\ncd\n" },
        .{ ".t count -chars 1.0 end", "6" },
        .{ ".t count -indices 1.0 end", "8" },
        .{ ".t dump -window 1.0 end", "window .t.b 1.1 window {} 1.2" },
        .{ ".t window configure .t.b", "{-align {} {} center center} {-create {} {} {} {}} {-padx {} {} 0 0} {-pady {} {} 0 0} {-stretch {} {} 0 0} {-window {} {} {} .t.b}" },
        .{ ".t window configure .t.b -align top -stretch yes; .t window cget .t.b -align", "top" },
        .{ ".t window cget .t.b -stretch", "1" },
        .{ "winfo manager .t.b", "text" },
        .{ "update; lsort [.t window names]", ".t.b .t.c" },
        .{ "winfo ismapped .t.c", "1" },
        .{ "expr {[lindex [.t dlineinfo 1.0] 3] >= 30}", "1" },
        .{ ".t insert 1.0 xy; .t index .t.b", "1.3" },
        .{ ".t delete 1.0 1.4; winfo exists .t.b", "0" },
        .{ ".t window names", ".t.c" },
        .{ "destroy .t.c; .t window names", "" },
        .{ ".t dump -window 1.0 end", "window {} 1.0" },
        .{ "image create photo p1 -width 4 -height 4; .t image create 2.0 -image p1", "p1" },
        .{ ".t image create 2.0 -image p1", "p1#1" },
        .{ ".t image create 2.0 -image p1 -name p1", "p1#2" },
        .{ ".t image names", "p1 p1#1 p1#2" },
        .{ ".t index p1", "2.2" },
        .{ ".t image cget p1#1 -name", "" },
        .{ ".t image configure p1", "{-align {} {} center center} {-padx {} {} 0 0} {-pady {} {} 0 0} {-image {} {} {} p1} {-name {} {} {} {}}" },
        .{ ".t dump -image 2.0 2.end", "image p1#2 2.0 image p1#1 2.1 image p1 2.2" },
        .{ ".t peer names", "" },
    });
    try expectErrors(&h, &.{
        .{ ".t window", "wrong # args: should be \".t window option ?arg ...?\"" },
        .{ ".t window foo", "bad window option \"foo\": must be cget, configure, create, or names" },
        .{ ".t window create", "wrong # args: should be \".t window create index ?-option value ...?\"" },
        .{ ".t window create 1.0 -window .x", "bad window path name \".x\"" },
        .{ ".t window create 1.0 -window .f.b", "can't embed .f.b in .t" },
        .{ ".t window create 1.0 -bogus 1", "unknown option \"-bogus\"" },
        .{ ".t window create 1.0 -padx x", "bad screen distance \"x\"" },
        .{ ".t window create 1.0 -align x", "bad align \"x\": must be baseline, bottom, center, or top" },
        .{ ".t window create 1.0 -window", "value for \"-window\" missing" },
        .{ ".t window cget 1.1 -window", "no embedded window at index \"1.1\"" },
        .{ ".t window names x", "wrong # args: should be \".t window names\"" },
        .{ ".t image create 2.0", "Either a \"-name\" or a \"-image\" argument must be provided to the \"image create\" subcommand" },
        .{ ".t image create 2.0 -image nope", "image \"nope\" doesn't exist" },
        .{ ".t image foo", "bad option \"foo\": must be cget, configure, create, or names" },
        .{ ".t image cget 1.1 -align", "no embedded image at index \"1.1\"" },
        .{ ".t peer foo", "bad peer option \"foo\": must be create or names" },
        .{ ".t peer create", "wrong # args: should be \".t peer create pathName ?-option value ...?\"" },
    });
}

test "textw: the display forms of the index modifiers" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -width 10 -height 5 -wrap char; pack .t; .t insert end \"0123456789abcdefghij0123456789\\nxyz\\nlast line here\"; update");
    _ = try h.eval("set e [lindex [split [.t index {1.0 display lineend}] .] 1]");
    try expectEvals(&h, &.{
        .{ "expr {$e > 3 && $e < 29}", "1" },
        .{ "expr {[.t index {1.0 + 1 display lines}] eq \"1.[expr {$e + 1}]\"}", "1" },
        .{ ".t index {1.2 display linestart}", "1.0" },
        .{ ".t compare {1.2 +1 display lines} == {1.2 + 1 displaylines}", "1" },
        .{ ".t index {1.3 - 1 display lines}", "1.0" },
        .{ ".t index {3.4 + 5 display lines}", "3.14" },
        .{ ".t index {end + 1 display lines}", "4.0" },
        .{ ".t compare {end - 1 display lines} == {3.end display linestart}", "1" },
        .{ ".t index {1.0 + 1 lines}", "2.0" },
        .{ ".t index {2.1 + 1 display lines}", "3.1" },
    });
}

test "text: the default font is monospace" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // TkFixedFont gives i and m one width. A proportional -font does not.
    _ = try h.eval("text .t -width 10 -height 2; pack .t; .t insert end im; update");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t bbox 1.0] 2] == [lindex [.t bbox 1.1] 2]}"));
    _ = try h.eval(".t configure -font {Helvetica 12}; update");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t bbox 1.0] 2] < [lindex [.t bbox 1.1] 2]}"));
}

test "textw: a tag of colors keeps the heights of the lines, so <Enter> sets current on the line under the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The lines above the window have tags of the layout, so their
    // estimates differ from their heights. The <Enter> binding adds a
    // tag of colors, as the widget demo of Tk does (ztk#350).
    _ = try h.eval(
        \\text .t -height 12 -width 40 -wrap word; pack .t
        \\.t tag configure title -spacing1 20 -lmargin1 1c
        \\.t tag configure demo -lmargin1 1c -lmargin2 1c -foreground blue
        \\.t tag configure hot -foreground red -underline 1
        \\for {set i 1} {$i <= 80} {incr i} {
        \\    if {$i % 10 == 1} { .t insert end "Title $i\n" title } else { .t insert end "$i. [string repeat {Some demo text } 4]\n" demo }
        \\}
        \\.t tag bind demo <Enter> { set l [.t index {@%x,%y linestart}]; .t tag add hot "$l +1 chars" "$l lineend -1 chars" }
        \\update
        \\.t see {56.0 + 2 chars}; update
        \\set ::box [.t bbox 56.2]; set ::view [.t yview]
        \\lassign $::box cx cy cw ch
        \\foreach row [ztk::tree .] { lassign $row path class x y; if {$path eq ".t"} { set wx $x; set wy $y } }
        \\ztk::inject . motion [expr {$wx + $cx + $cw / 2}] [expr {$wy + $cy + $ch / 2}]
        \\update
    );
    try expectEvals(&h, &.{
        .{ ".t index current", "56.2" },
        .{ ".t tag ranges hot", "56.1 56.63" },
        // The view eases after `see`: the checks below come after it ends.
        // They compare the y of the box and the view: the paint of a tag
        // can change the width of a character.
        .{ "after 500 {set ::done 1}; vwait ::done; update; set ::y [lindex [.t bbox 56.2] 1]; set ::view [.t yview]; .t tag add hot 50.0 60.0; update; expr {[lindex [.t bbox 56.2] 1] == $::y && [.t yview] eq $::view}", "1" },
        .{ ".t tag remove hot 1.0 end; .t tag raise hot; .t tag delete hot; .t tag add sel 56.0 56.end; update; expr {[lindex [.t bbox 56.2] 1] == $::y && [.t yview] eq $::view}", "1" },
        // A tag of a wider margin changes the height of its line.
        .{ "set n [.t count -displaylines 56.0 57.0]; .t tag configure wide -lmargin1 150 -lmargin2 150; .t tag add wide 56.0 56.end; update; expr {[.t count -displaylines 56.0 57.0] > $n}", "1" },
    });
}

test "text: an index with a count at the edge of 64 bits ends at the start or the end" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -width 20 -height 4; pack .t; .t insert end \"one\ntwo words here\nthree\"; update");
    const big = "9223372036854775807";
    const cases = [_][2][]const u8{
        .{ "2.3 + " ++ big ++ " lines", "4.0" },
        .{ "2.3 - " ++ big ++ " lines", "1.3" },
        .{ "2.3 + " ++ big ++ " chars", "4.0" },
        .{ "2.3 - " ++ big ++ " chars", "1.0" },
        .{ "2.3 + " ++ big ++ " indices", "4.0" },
        .{ "2.3 - " ++ big ++ " indices", "1.0" },
        .{ "2.3 + " ++ big ++ " display lines", "3.5" },
        .{ "2.3 - " ++ big ++ " display lines", "1.0" },
        .{ "2.3 + " ++ big ++ " display chars", "4.0" },
        .{ "2.3 + " ++ big ++ " graphemes", "4.0" },
        .{ "2.3 - " ++ big ++ " graphemes", "1.0" },
        .{ "end + " ++ big ++ " lines", "4.0" },
        .{ "2.3 +-" ++ big ++ " lines", "1.3" },
    };
    for (cases) |c| {
        errdefer std.debug.print("index: {s}\n", .{c[0]});
        const got = try h.eval(try std.fmt.allocPrint(h.it.alloc(), ".t index {{{s}}}", .{c[0]}));
        try t.expectEqualStrings(c[1], got);
    }
    try t.expectEqualStrings("", h.err.items);
}

test "text: a focused text does not keep a headless run alive" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; focus .t");
    try h.app.run();
    try t.expect(h.app.frames >= 1);
}

test "textw: peers share the text, the tags, and the marks, and each has its own insert, current, and sel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end \"hello world\\nline two\"; .t peer create .p; .t mark set insert 1.3; .t tag add sel 1.0 1.5; .t mark set m1 2.1; .t tag add red 1.0 1.2");
    try t.expectEqualStrings("1.0 {} 2.1 {1.0 1.2}", try h.eval("list [.p index insert] [.p tag ranges sel] [.p index m1] [.p tag ranges red]"));
    // An edit through the peer moves the marks and the selection of .t.
    _ = try h.eval(".p insert 1.0 AB");
    try t.expectEqualStrings("1.5 {1.2 1.7} 1.2", try h.eval("list [.t index insert] [.t tag ranges sel] [.p index insert]"));
    try t.expectEqualStrings("mark insert 1.2 mark current 1.2", try h.eval(".p dump -mark 1.0 1.end"));
    try t.expectEqualStrings(".p .t", try h.eval("list [.t peer names] [.p peer names]"));
    // The undo stack, the flag of `edit modified`, and the undo options
    // are shared, as in Tk (text.test 27.16a).
    _ = try h.eval(".t configure -undo 1; .t insert end x");
    try t.expectEqualStrings("1 1 1", try h.eval("list [.p cget -undo] [.p edit canundo] [.p edit modified]"));
    // The text stays with the last peer.
    _ = try h.eval("destroy .t");
    try t.expectEqualStrings("{ABhello world} {}", try h.eval("list [.p get 1.0 1.end] [.p peer names]"));
    // A peer that fails its options goes away, and the text stays.
    try t.expectEqualStrings("unknown option \"-bogus\"", try h.evalError(".p peer create .q -bogus 1"));
    try t.expectEqualStrings("0 {} {ABhello world}", try h.eval("list [winfo exists .q] [.p peer names] [.p get 1.0 1.end]"));
}

test "textw: an edit through a peer re-measures the lines of each peer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t peer create .p; pack .t .p; .t insert end [string repeat \"line\\n\" 50]; update");
    _ = try h.eval(".p see end; update; .t delete 1.0 end; update");
    try t.expectEqualStrings("1.0 1.0", try h.eval("list [.p index @0,0] [.t index @0,0]"));
}

// ztk#1205: -startline and -endline give a peer a part of the lines,
// numbered from 1.0, and an edit moves them, as in text.test 31 to 34.
test "textw: -startline and -endline show a part of the lines in a peer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; for {set i 1} {$i < 20} {incr i} {.t insert end \"Line $i\n\"}; .t peer create .p -startline 5 -endline 11; .p peer create .q");
    // The lines 5 to 10 are 1.0 to 6.end of .p, and a peer of .p gets them.
    try t.expectEqualStrings("7.0 7.0 {Line 5} 21.0", try h.eval("list [.p index end] [.q index end] [.p get 1.0 1.end] [.t index end]"));
    // A move past the last line of the view gives its end.
    try t.expectEqualStrings("7.0", try h.eval(".p index {1.0 + 9 lines}"));
    // A delete through .t moves the lines of .p; cget gives where they are.
    _ = try h.eval(".t delete 3.0 6.0");
    try t.expectEqualStrings("6.0 3 8 {Line 6}", try h.eval("list [.p index end] [.p cget -startline] [.p cget -endline] [.p get 1.0 1.end]"));
    // A range of a tag is cut to the lines of the view.
    _ = try h.eval(".t tag add red 1.0 4.0 6.0 7.0 12.0 13.0");
    try t.expectEqualStrings("{1.0 2.0 4.0 5.0} {4.0 5.0} {1.0 2.0} 1.0 5.0", try h.eval("list [.p tag ranges red] [.p tag nextrange red 2.0] [.p tag prevrange red 2.0] [.p index red.first] [.p index red.last]"));
    // A mark out of the view is no index, and insert goes to its edge.
    _ = try h.eval(".t mark set m 1.0; .t mark set insert 1.0");
    try t.expectEqualStrings("bad text index \"m\"", try h.evalError(".p index m"));
    try t.expectEqualStrings("1.0", try h.eval(".p index insert"));
    // A start after the end is an error, and the view stays.
    try t.expectEqualStrings("-startline must be less than or equal to -endline", try h.evalError(".p configure -startline 9 -endline 4"));
    try t.expectEqualStrings("3 8 6.0", try h.eval("list [.p cget -startline] [.p cget -endline] [.p index end]"));
    // An empty value shows each line again.
    _ = try h.eval(".p configure -startline {} -endline {}");
    try t.expectEqualStrings("18.0", try h.eval(".p index end"));
}

// text.test 8.25: an undo through a peer edits out of its view.
test "textw: replace is one undo action, also out of the view of the peer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; .t insert 1.0 \"Line 1\nabcdef\n12345\"; .t edit separator; .t peer create .p -undo 1; .p replace 2.1 2.3 foo");
    try t.expectEqualStrings("afoodef", try h.eval(".t get 2.0 2.end"));
    _ = try h.eval(".t configure -startline 3 -endline 4; .t edit undo; .t configure -startline {} -endline {}");
    try t.expectEqualStrings("abcdef 1", try h.eval("list [.t get 2.0 2.end] [.t edit canredo]"));
    // The view of the peer is back before the undo shows its lines: an
    // undo before the view moves the lines, as in Tk.
    _ = try h.eval("destroy .t; text .t -undo 1; .t insert end \"l1\nl2\nl3\nl4\nl5\nl6\n\"; .t edit separator; .t insert 1.0 \"Y\n\"; .t edit separator; .t configure -startline 4 -endline 6; .t edit undo");
    try t.expectEqualStrings("3 5 l3", try h.eval("list [.t cget -startline] [.t cget -endline] [.t get 1.0 1.end]"));
}

test "textw: -window belongs to one peer, and -create runs in each peer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end abcdef; .t peer create .p; pack .t .p");
    // A window set through .t shows in .t only.
    _ = try h.eval(".t window create 1.1 -window [frame .t.f]; update");
    try t.expectEqualStrings(".t.f {}", try h.eval("list [.t window cget 1.1 -window] [.p window cget 1.1 -window]"));
    try t.expectEqualStrings(".t.f {}", try h.eval("list [.t window names] [.p window names]"));
    // -create runs in each peer with no window, with %W the peer, also in
    // a peer made later.
    _ = try h.eval(".t window create 1.3 -create {frame %W.g}; update; .t peer create .q; update");
    try t.expectEqualStrings(".t.g .p.g .q.g", try h.eval("list [.t window cget 1.3 -window] [.p window cget 1.3 -window] [.q window cget 1.3 -window]"));
    // The delete of the range destroys the window of each peer.
    _ = try h.eval(".t delete 1.3; update");
    try t.expectEqualStrings("0 0 0", try h.eval("list [winfo exists .t.g] [winfo exists .p.g] [winfo exists .q.g]"));
    // The destroy of a peer destroys its windows that are not inside it,
    // and the embed stays.
    _ = try h.eval("frame .o; .p window configure 1.1 -window .o; update; destroy .p");
    try t.expectEqualStrings("0 .t.f", try h.eval("list [winfo exists .o] [.t window cget 1.1 -window]"));
}

// ztk#1461: a -startline past the end gave an integer overflow at the
// next insert. The results are those of wish 8.6.
test "textw: a -startline or -endline past the end" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("{} 2.0 {hi\n}", try h.eval("text .a -startline 5; .a insert end hi; list [.a cget -startline] [.a index end] [.a get 1.0 end]"));
    try t.expectEqualStrings("2 1.0 {}", try h.eval("text .b -startline 2; .b insert end hi; list [.b cget -startline] [.b index end] [.b get 1.0 end]"));
    try t.expectEqualStrings("4 1.0 {}", try h.eval("text .c; .c insert end x\\ny\\n; .c configure -startline 4; .c insert end hi; list [.c cget -startline] [.c index end] [.c get 1.0 end]"));
    try t.expectEqualStrings("{} 4.0", try h.eval("text .d; .d insert end x\\ny\\n; .d configure -endline 9; list [.d cget -endline] [.d index end]"));
    _ = try h.eval("catch {text .e -startline -9223372036854775808}; catch {.e insert end hi}");
}

test "textw: the private tk::Text procs of Tk 8.6, as apps call them (#1491)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1 -width 40 -height 10; pack .t; .t insert end \"hello world foo\\n  second line\\n\\nthird para here\\nmore\"");
    try h.update();
    // The expected texts are from wish 8.6.16.
    try expectEvals(&h, &.{
        .{ "::tk::TextSetCursor .t 1.3; list [.t index insert] [.t tag ranges sel]", "1.3 {}" },
        .{ "::tk::TextKeySelect .t 1.8; list [.t index insert] [.t tag ranges sel]", "1.8 {1.3 1.8}" },
        .{ "::tk::TextKeySelect .t 1.1; list [.t index insert] [.t tag ranges sel]", "1.1 {1.1 1.3}" },
        .{ "::tk::TextSetCursor .t end; .t index insert", "5.4" },
        // On win32, text.tcl of Tk 8.6 moves to the start of the next
        // word; elsewhere to the end of the word.
        .{ "::tk::TextNextWord .t 1.0", if (builtin.os.tag == .windows) "1.6" else "1.5" },
        .{ "::tk::TextNextPos .t 1.6 tcl_startOfNextWord", "1.12" },
        .{ "::tk::TextPrevPos .t 1.9 tcl_startOfPreviousWord", "1.6" },
        .{ "::tk::TextNextPara .t 1.0", "4.0" },
        .{ ".t mark set insert 4.5; ::tk::TextPrevPara .t 4.5", "4.0" },
        .{ ".t mark set insert 1.2; ::tk::TextTranspose .t; .t get 1.0 1.end", "hlelo world foo" },
        .{ ".t mark set insert 1.0; ::tk::TextUpDownLine .t 1", "2.0" },
        .{ ".t tag add sel 1.2 1.9; ::tk::TextCursorInSelection .t", "0" },
        .{ ".t mark set insert 1.4; ::tk::TextKeyExtend .t 2.3; .t tag ranges sel", "1.3 2.3" },
        .{ ".t tag remove sel 1.0 end; .t tag add sel 1.2 1.12; ::tk::TextResetAnchor .t 1.3; .t index [::tk::TextAnchor .t]", "1.12" },
        .{ "llength [info procs ::tk::Text*]", "22" },
    });
}

test "textw: tk::TextInsert and tk::GetSelection, as apps call them" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; .t insert end {hello world}; .t edit separator; .t mark set insert 1.5");
    // The expected texts are from wish 8.6.16.
    try expectEvals(&h, &.{
        .{ "::tk::TextInsert .t X; .t get 1.0 1.end", "helloX world" },
        .{ ".t tag add sel 1.0 1.3; .t mark set insert 1.1; ::tk::TextInsert .t Y; .t get 1.0 1.end", "YloX world" },
        .{ ".t edit undo; .t get 1.0 1.end", "helloX world" },
        .{ ".t tag add sel 1.0 1.2; .t mark set insert 1.6; ::tk::TextInsert .t Z; list [.t get 1.0 1.end] [.t index insert]", "{helloXZ world} 1.7" },
        .{ "::tk::TextInsert .t {}; .t configure -state disabled; ::tk::TextInsert .t Q; .t get 1.0 1.end", "helloXZ world" },
        .{ "clipboard clear; clipboard append clip; ::tk::GetSelection .t CLIPBOARD", "clip" },
    });
    try expectErrors(&h, &.{
        .{ "clipboard clear; ::tk::GetSelection .t CLIPBOARD", "could not find default selection" },
    });
}

/// The places of the glyph quads of the last scene, sorted.
fn glyphPlaces(h: *Harness) ![][2]f32 {
    var list: std.ArrayList([2]f32) = .empty;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(@import("../scene.zig").Kind.glyph)) continue;
        try list.append(t.allocator, .{ q.rect[0], q.rect[1] });
    }
    const items = try list.toOwnedSlice(t.allocator);
    std.mem.sort([2]f32, items, {}, struct {
        fn lt(_: void, x: [2]f32, y: [2]f32) bool {
            return x[1] < y[1] or (x[1] == y[1] and x[0] < y[0]);
        }
    }.lt);
    return items;
}

test "text: a selection leaves each glyph of its lines in its place" {
    // Q286: the edge of the selection split a line into pieces, each
    // piece started on a whole pixel and was shaped apart, so the glyphs
    // after the edge moved a pixel left or right as a drag went on.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 460x300
        \\text .t -font TkDefaultFont -wrap word -padx 12 -pady 8
        \\.t tag configure title -font {TkDefaultFont 14 bold} -spacing3 6
        \\.t tag configure link -foreground #3b82f6 -underline 1
        \\.t tag configure step -lmargin1 4 -lmargin2 22 -spacing1 2
        \\.t insert end "ztk 1.2\n" title
        \\.t insert end "This release makes text faster. Read the " {} "full changelog" link ".\n\n"
        \\.t insert end "1. Type here: Control-z undoes a change.\n" step
        \\.t insert end "2. A double click selects a word.\n" step
        \\.t insert end "3. The wheel scrolls by pixels, with momentum on a touchpad.\n" step
        \\pack .t -fill both -expand 1
        \\update
    );
    try h.update();
    const base = try glyphPlaces(&h);
    defer t.allocator.free(base);
    try t.expect(base.len > 100);
    for ([_][]const u8{ "2.24 2.30", "6.20 6.30", "6.20 7.0", "4.10 6.30", "2.10 6.30", "1.2 6.30" }) |r| {
        var cmd: [96]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&cmd, ".t tag remove sel 1.0 end; .t tag add sel {s}; update", .{r}));
        try h.update();
        const now = try glyphPlaces(&h);
        defer t.allocator.free(now);
        try t.expectEqualSlices([2]f32, base, now);
    }
}

test "textw: an -insertwidth of 0 draws no caret, as in Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 10 -height 2 -insertofftime 0 -insertwidth 0 -highlightthickness 0 -bd 0
        \\pack .t
        \\.t insert end "abcdef"
        \\.t mark set insert 1.3
        \\focus .
        \\update
        \\set off [ztk::snapshot .t]
        \\focus .t
        \\update
        \\set zero [ztk::snapshot .t]
        \\.t configure -insertwidth 2
        \\update
        \\set two [ztk::snapshot .t]
    );
    try t.expectEqualStrings("1", try h.eval("expr {$zero eq $off}"));
    try t.expectEqualStrings("1", try h.eval("expr {$two ne $off}"));
}

test "text: a wrapped text lays out no line for its width at a scroll (ztk#2321)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -wrap word -width 20 -height 5; pack .t; for {set i 0} {$i < 200} {incr i} {.t insert end \"line $i [string repeat {word } 12]\\n\"}; update");
    const d = @import("../widgets/text.zig").data(h.app.find(".t").?);
    d.view.width_layouts = 0;
    _ = try h.eval("foreach f {0.1 0.4 0.8 0.2} {.t yview moveto $f; update}");
    try t.expectEqual(@as(u32, 0), d.view.width_layouts);
    try t.expectEqualStrings("0.0 1.0", try h.eval(".t xview"));
    // A margin wider than the window makes a line wider than it: then the
    // lines in the window are laid out, and the view scrolls to them.
    _ = try h.eval(".t tag configure far -lmargin1 600; .t tag add far 1.0 end; .t yview moveto 0; update");
    try t.expect(d.view.width_layouts > 0);
    try t.expect(!std.mem.eql(u8, "0.0 1.0", try h.eval(".t xview")));
}

test "text: a scroll back to a view shapes no line again (ztk#2321)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -wrap word -width 30 -height 8; pack .t; update");
    const empty = h.app.fonts.runs.count();
    _ = try h.eval("for {set i 0} {$i < 300} {incr i} {.t insert end \"line $i [string repeat {word } 9]\\n\"}; update");
    _ = try h.eval(".t yview moveto 0.5; update; .t yview moveto 0; update");
    const runs = h.app.fonts.runs.count();
    try t.expect(runs > empty + 8);
    // The lines of both views are in the cache of shaped lines.
    _ = try h.eval(".t yview moveto 0.5; update; .t yview moveto 0; update");
    try t.expectEqual(runs, h.app.fonts.runs.count());
}

test "text: edit undo and edit redo give the ranges of Tk 9.1 in Tcl 9.1 mode (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try std.testing.expectEqualStrings("", try h.eval("text .t0 -undo 1; .t0 insert end x; .t0 edit undo"));
    try h.it.setTclVersion(.v9_1);
    const lib = @embedFile("../library/tk.tcl");
    const start = std.mem.indexOf(u8, lib, "# The ranges of an `edit undo`").?;
    const end = std.mem.indexOfPos(u8, lib, start, "\n}\n").?;
    _ = try h.eval(lib[start .. end + 3]);
    // The expected texts are from text.test 27.26 and 27.28 of Tk 9.1.
    try expectEvals(&h, &.{
        .{ "text .t -undo 1 -autoseparators 0; .t insert end {Hello }; .t edit separator; .t insert end \"World!\\n\"; .t insert 1.6 {GREAT }; .t insert end {Another edit here!!}; .t edit undo", "1.6 2.0" },
        .{ ".t edit redo", "1.6 2.19" },
        .{ ".t edit separator; .t delete 1.6; .t delete 1.9 1.10; .t insert 1.9 L; .t edit undo", "1.6 1.7 1.10 1.12" },
        .{ ".t edit redo", "1.6 1.7 1.9 1.11" },
        .{ "lsearch [.t mark names] tk::undoMark*", "-1" },
    });
}

test "textw: the arrow keys go in the order of the screen in right-to-left text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 40 -height 3; pack .t
        \\entry .e -width 30; pack .e
        \\.t insert end "abc שלום def"
        \\.e insert 0 "שלום עולם"
        \\update
        \\proc key {w k} { event generate $w <KeyPress-$k>; event generate $w <KeyRelease-$k>; update }
    );
    try expectEvals(&h, &.{
        // In the Hebrew word, Left goes on in the text and Right goes back.
        .{ "focus .t; .t mark set insert 1.5; key .t Left; .t index insert", "1.6" },
        .{ "key .t Right; key .t Right; .t index insert", "1.4" },
        // Latin text is as before.
        .{ ".t mark set insert 1.1; key .t Right; .t index insert", "1.2" },
        .{ "key .t Left; .t index insert", "1.1" },
        .{ "focus .e; .e icursor 2; key .e Left; .e index insert", "3" },
        .{ "key .e Right; key .e Right; .e index insert", "1" },
        // The boxes of the entry have a width, and the first letter is on
        // the right of the second.
        .{ "expr {[lindex [.e bbox 0] 2] > 0 && [lindex [.e bbox 0] 0] > [lindex [.e bbox 1] 0]}", "1" },
    });
}

test "text: a layout with no selection reads no style of the selection (ztk#2321)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -wrap word -width 20 -height 5; pack .t; update");
    const d = @import("../widgets/text.zig").data(h.app.find(".t").?);
    d.view.sel_styles = 0;
    _ = try h.eval("for {set i 0} {$i < 500} {incr i} {.t insert end \"line $i\\n\"}; update");
    try t.expectEqual(@as(u32, 0), d.view.sel_styles);
    // A selection gives its colors to the lines that it covers.
    _ = try h.eval(".t tag add sel 2.0 4.0; update");
    try t.expect(d.view.sel_styles > 0);
}

test "text: update after a large insert measures the rest of the lines from a timer (ztk#2321)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // `text debug` is global and lays out each changed line: an earlier
    // test can leave it on.
    _ = try h.eval("text .t -wrap word -width 20 -height 5; pack .t; .t debug 0; update");
    const d = @import("../widgets/text.zig").data(h.app.find(".t").?);
    _ = try h.eval(".t insert end [string repeat \"a line of text\\n\" 20000]; update");
    // One round of the measure: the lines past it wait for the timer, as
    // in Tk, so the update returns.
    try t.expect(unmeasured(d) > 0);
    _ = try h.eval(".t sync");
    try t.expectEqual(@as(usize, 0), unmeasured(d));
    try t.expectEqualStrings("1", try h.eval("expr {[.t count -update -ypixels 1.0 end] > 0}"));
}

/// The count of the lines of a text with no measured height.
fn unmeasured(d: anytype) usize {
    var n: usize = 0;
    for (d.view.h.items) |x| if (x < 0) {
        n += 1;
    };
    return n;
}

test "text: -direction sets the direction of each paragraph (ztk#1036)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -width 30 -height 3; pack .t; .t insert end \"abc\\n\\u05e9\\u05dc\\u05d5\\u05dd\"; update");
    try t.expectEqualStrings("auto", try h.eval(".t cget -direction"));
    // auto: the English line at the left edge, the Hebrew line at the right.
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t bbox 1.0] 0] < 20 && [lindex [.t bbox 2.0] 0] > 100}"));
    _ = try h.eval(".t configure -direction rtl; update");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t bbox 1.0] 0] > 100}"));
    _ = try h.eval(".t configure -direction ltr; update");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.t bbox 2.3] 0] < 20 && [lindex [.t bbox 2.3] 0] < [lindex [.t bbox 2.0] 0]}"));
    try t.expectEqualStrings("bad direction \"up\": must be auto, ltr, or rtl", try h.evalError(".t configure -direction up"));
    // A bare configure lists only the options of Tk.
    try t.expectEqualStrings("0", try h.eval("llength [lsearch -all -index 0 [.t configure] -direction]"));
}

/// The right edge of the rightmost glyph quad of the last scene.
fn glyphRight(h: *Harness) f32 {
    var r: f32 = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.glyph)) r = @max(r, q.rect[0] + q.rect[2]);
    }
    return r;
}

test "text: the text after the caret moves right by the width of a composition (ztk#1884)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -width 30 -height 3; pack .t; .t insert end {faster now.}; .t mark set insert 1.3; focus -force .t");
    try h.update();
    const before = glyphRight(&h);
    @import("../textinput.zig").setPreedit(h.app, "WW", 2);
    try h.update();
    const during = glyphRight(&h);
    // "r now." moves right by the width of "WW", so the line ends further right.
    try std.testing.expect(during > before + 10);
    @import("../textinput.zig").setPreedit(h.app, "", 0);
    try h.update();
    try std.testing.expectEqual(before, glyphRight(&h));
}

test "textw: with aqua, a text keeps sel when another widget takes the selection (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua; text .t2; .t2 insert 1.0 \"abc\\ndef\\nghijk\"; .t2 tag add sel 1.2 3.3; entry .e; .e insert end abcdefg; .e select from 0; .e select to 1");
    try t.expectEqualStrings("1.2 3.3", try h.eval(".t2 tag ranges sel"));
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; .t2 tag add sel 1.2 3.3; .e select from 0; .e select to 2");
    try t.expectEqualStrings("", try h.eval(".t2 tag ranges sel"));
}

test "text: before a map the text wraps in 1 pixel, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style theme classic; text .tx; .tx insert end \"abc def\\nb\\nc\"");
    try t.expectEqualStrings("1", try h.eval("winfo width .tx"));
    // wish 9.1.0: each character is a display line; the newline of a
    // line stays at its end, but the newline of the last line has a
    // display line of its own.
    try expectEvals(&h, &.{
        .{ ".tx count -displaylines 1.0 1.7", "6" },
        .{ ".tx count -displaylines 1.0 2.1", "7" },
        .{ ".tx count -displaylines 1.0 3.1", "9" },
        .{ ".tx count -displaylines 1.0 end", "10" },
        .{ ".tx configure -wrap word; .tx count -displaylines 1.0 end", "9" },
        .{ ".tx configure -wrap none; .tx count -displaylines 1.0 end", "3" },
    });
    // A character wider than the window keeps its width.
    _ = try h.eval(".tx configure -wrap char");
    try t.expectEqualStrings(try h.eval("font measure [.tx cget -font] a"), try h.eval("lindex [.tx dlineinfo 1.0] 2"));
}

test "textw: undo and redo after an embedded window use the range of the edit (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; frame .f; .t insert 1.0 ab\\ncd; .t window create 1.0 -window .f");
    try expectEvals(&h, &.{
        .{ ".t edit undo; .t get 1.0 end", "\n" },
        .{ ".t edit redo; .t get 1.0 end", "ab\ncd\n" },
        .{ ".t edit undo; .t get 1.0 end", "\n" },
        .{ "frame .g; .t window create 1.0 -window .g; .t insert end \\n\\n; .t delete 1.0 end; .t edit undo; .t edit undo; update; .t get 1.0 end", "\n" },
        .{ ".t insert 1.0 abcd; frame .h; .t window create 1.2 -window .h; .t edit reset; .t delete 1.0 1.4; .t edit undo; list [.t get 1.0 end-1c] [.t index insert]", "abcd 1.4" },
        .{ ".t edit redo; .t get 1.0 end", "\n" },
    });
}

test "textw: the wrap of the text after a tab keeps its words whole" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The display lines of a line of 24 or 12 characters, as wish 8.6 breaks them.
    _ = try h.eval(
        \\proc lines {width tabs txt} {
        \\    catch {destroy .t}
        \\    set cw [font measure {Courier 12} 0]
        \\    set stops [lmap t $tabs {expr {[string is integer $t] ? $t * $cw : $t}}]
        \\    text .t -wrap word -font {Courier 12} -width $width -tabs $stops -padx 0 -bd 0 -highlightthickness 0
        \\    place .t -x 0 -y 0 -width [expr {$width * $cw}] -height 200
        \\    .t insert end $txt; update
        \\    set out {}; set cur {}; set before 1.0
        \\    for {set i 0} {$i < [string length $txt]} {incr i} {
        \\        set at [.t index "1.$i display linestart"]
        \\        if {$at ne $before} {lappend out $cur; set cur {}}
        \\        set before $at; append cur [string map [list \t >] [string index $txt $i]]
        \\    }
        \\    lappend out $cur
        \\}
    );
    try expectEvals(&h, &.{
        .{ "lines 24 10 \"Category\\tport-hand lateral\"", "{Category>port-hand } lateral" },
        .{ "lines 24 {5 10} \"a\\tb\\tport-hand lateral\"", "{a>b>port-hand } lateral" },
        .{ "lines 24 {20 right} \"aa\\tport-hand lateral mark end\"", "{aa>port-hand lateral } {mark end}" },
        .{ "lines 12 10 \"Category\\tport-hand\"", "Category> port-hand" },
        .{ "lines 12 10 \"Category\\t  port hand\"", "{Category>  } {port hand}" },
        .{ "lines 12 30 \"Category\\tport hand\"", "Category> {port hand}" },
    });
}

test "textw: display lines of a view with no line (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t configure -endline 1; update");
    try expectEvals(&h, &.{
        .{ ".t index \"1.0 -6 display lines\"", "1.0" },
        .{ ".t index \"1.0 +2 display lines\"", "1.0" },
        .{ ".t configure -endline {}; .t insert end one\\ntwo\\nthree; .t configure -startline 2 -endline 2; .t index \"1.0 -2 display lines\"", "1.0" },
        .{ ".t configure -endline 3; .t index \"1.0 -2 display lines\"", "1.0" },
        .{ ".t configure -endline 2; focus -force .t; update; foreach k {Up Down Left Right Home End Prior Next Shift-Up} {event generate .t <$k>; update}; .t index insert", "1.0" },
    });
}

test "textw: a WidgetViewSync binding that inserts text does not keep update busy (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; set n 0; update; bind .t <<WidgetViewSync>> {if {%d} {if {[incr n] > 50} {error loop}; .t insert end \\n}}");
    try expectEvals(&h, &.{
        .{ ".t insert end x; update; expr {$n < 3}", "1" },
        .{ "set n 0; .t insert end x; after 20 {set go 1}; vwait go; expr {$n > 0}", "1" },
        .{ ".t pendingsync; bind .t <<WidgetViewSync>> {}; .t sync; .t pendingsync", "0" },
        // The wait of a script for the sync ends, also after a large insert.
        .{ "proc W {} {set k 0; while {[.t pendingsync] && [incr k] < 2000} {update; after 1}; .t pendingsync}; set n 0; bind .t <<WidgetViewSync>> {if {[incr n] < 3} {.t insert end x\\n}}; .t insert end x; update; W", "0" },
        .{ "bind .t <<WidgetViewSync>> {}; .t insert end [string repeat a\\n 5000]; W", "0" },
        // An `update` in the binding does not run the binding in itself.
        .{ "set n 0; set in 0; set deep 0; bind .t <<WidgetViewSync>> {if {%d && $n < 30} {incr n; incr in; set deep [expr {max($deep, $in)}]; .t insert end x\\n; after 2; update; incr in -1}}; .t insert end x; update; W; list $n $deep", "30 1" },
    });
}

test "textw: undo and redo keep a disabled text (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; .t insert 1.0 abc; .t configure -state disabled");
    try expectEvals(&h, &.{
        .{ ".t edit undo; list [.t get 1.0 end-1c] [.t edit canundo] [.t edit canredo]", "abc 0 1" },
        .{ ".t edit redo; list [.t get 1.0 end-1c] [.t edit canundo] [.t edit canredo]", "abc 1 0" },
        .{ ".t configure -state normal; .t edit undo; .t get 1.0 end-1c", "" },
    });
}

test "textw: the -create script runs at the global level (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; namespace eval q {proc fill {} {set n 5; .t window create end -create {set ::lev [list [info level] [namespace current] [info exists n]]; set n 7; frame .t.f}; update; return $n}}");
    try expectEvals(&h, &.{
        .{ "q::fill", "5" },
        .{ "list $lev [.t window cget 1.0 -window]", "{0 :: 0} .t.f" },
    });
}

test "textw: edit modified counts the edits of undo and redo (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; proc M {} {.t edit modified}; .t insert 1.0 abc");
    try expectEvals(&h, &.{
        .{ "list [M] [.t edit undo; M] [.t edit redo; M]", "1 0 1" },
        .{ ".t edit modified 0; .t insert end x; .t edit separator; .t insert end y; list [.t edit undo; M] [.t edit undo; M] [.t edit undo; M] [.t edit redo; M]", "1 0 1 0" },
        .{ ".t edit undo; .t insert end z; list [M] [.t edit undo; M]", "1 1" },
        .{ ".t edit modified 1; .t insert end q; .t edit undo; M", "1" },
        .{ ".t edit reset; .t edit modified 0; frame .f; .t window create 1.0 -window .f; image create photo im; .t image create 1.0 -image im; M", "0" },
        .{ ".t delete 1.0; M", "1" },
        // The delete had only an embed: its undo inserts an empty text.
        .{ ".t delete 1.0 end; .t insert end abc; .t edit reset; .t image create 1.0 -image im; .t edit modified 0; .t delete 1.0; list [M] [.t edit undo; M] [.t edit redo; M] [.t edit undo; M] [.t get 1.0 end-1c]", "1 1 1 1 bc" },
        .{ ".t edit reset; frame .f; .t window create 1.0 -window .f; .t edit modified 0; .t delete 1.0; list [M] [.t edit undo; M]", "1 1" },
    });
}

test "textw: the idle events of an edit come in the order of wish (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; update; set o {}; foreach e {Modified UndoStack} {bind .t <<$e>> [list lappend o $e]}");
    try expectEvals(&h, &.{
        .{ ".t insert end abc; update; set o", "UndoStack Modified" },
        .{ "set o {}; .t edit undo; update; set o", "Modified UndoStack" },
    });
    // Each change of the flag sends its event, also when a binding sends
    // more. An event of a dead text does not come.
    _ = try h.eval("proc C {} {incr ::n; if {$::n % 50 == 0} {.t edit modified [expr {![.t edit modified]}]}}; bind .t <<Modified>> C; bind .t <<UndoStack>> {}");
    try expectEvals(&h, &.{
        .{ ".t edit modified 0; update; set n 0; for {set i 0} {$i < 200} {incr i} {.t edit modified 1; .t edit modified 0}; update; update; set n", "408" },
        .{ "set n 0; bind .t <<Modified>> {if {[incr n] == 3} {destroy .t}}; foreach i {1 0 1 0 1 0} {.t edit modified $i}; after idle {set z 1}; update; list $n $z", "3 1" },
    });
}

test "textw: a change of -undo sends no UndoStack (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; update; set o {}; bind .t <<UndoStack>> {lappend o [.t edit canundo][.t edit canredo]}; proc E s {set ::o {}; uplevel #0 $s; update; set ::o}");
    try expectEvals(&h, &.{
        .{ "E {.t insert end a}", "10" },
        .{ "E {.t configure -undo 0}", "" },
        .{ "E {.t insert end b; .t configure -undo 1}", "" },
        .{ "E {.t edit undo}", "01" },
        .{ "E {.t configure -undo 0}; E {.t edit reset}", "00" },
    });
}

test "textw: the newest peer gets the events of an edit first (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; .t peer create .p; .p peer create .q; pack .t .p .q; update; set o {}; foreach w {.t .p .q} {foreach e {Modified UndoStack} {bind $w <<$e>> [list lappend o $w$e]}}");
    try expectEvals(&h, &.{
        .{ ".t insert end abc; update; set o", ".qUndoStack .pUndoStack .tUndoStack .qModified .pModified .tModified" },
        .{ "set o {}; destroy .p; .q edit modified 0; update; set o", ".qModified .tModified" },
    });
}

test "textw: a delete of selected text sends Selection (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert end abcdefgh; .t tag add sel 1.1 1.3; update; set o {}; foreach e {Modified Selection} {bind .t <<$e>> [list lappend o $e]}");
    try expectEvals(&h, &.{
        .{ ".t delete 1.4; update; set o", "" },
        .{ ".t delete 1.3 1.4; update; set o", "" },
        .{ ".t delete 1.0 1.2; update; set o", "Selection" },
        .{ "set o {}; .t tag remove sel 1.0 end; .t tag add sel 1.2 1.3; update; set o {}; .t delete 1.0 1.2; update; set o", "Selection" },
        .{ "set o {}; .t delete 1.0 end; update; set o", "Selection" },
        .{ ".t insert end abcd; .t tag add sel 1.0 1.3; .t edit modified 0; update; set o {}; .t insert 1.2 x; update; set o", "Modified Selection" },
    });
}

test "textw: an edit sends Selection for the selection of each peer (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -exportselection 0; .t peer create .q -exportselection 0; pack .t .q; foreach w {.t .q} {bind $w <<Selection>> [list lappend o $w]}; proc E s {.t delete 1.0 end; .t insert end abcdefgh; .q tag remove sel 1.0 end; .q tag add sel 1.1 1.4; update; set ::o {}; uplevel #0 $s; update; list $::o [.t tag ranges sel] [.q tag ranges sel]}");
    try expectEvals(&h, &.{
        .{ "E {.t insert 1.3 x}", ".q {} {1.1 1.5}" },
        .{ "E {.t insert 1.1 x}", "{} {} {1.2 1.5}" },
        .{ "E {.t insert 1.1 {}}", ".q {} {1.1 1.4}" },
        .{ "E {.q insert 1.1 {}}", ".q {} {1.1 1.4}" },
        .{ "E {.t insert 1.4 {}}", "{} {} {1.1 1.4}" },
        .{ "E {.t delete 1.3}", ".t {} {1.1 1.3}" },
        .{ "E {.t delete 1.7}", "{} {} {1.1 1.4}" },
        // The text of an insert with a tag list has only these tags.
        .{ "E {.t insert 1.3 x foo}", ".q {} {1.1 1.3 1.4 1.5}" },
        .{ "E {.t insert 1.3 x sel}", ".q {1.3 1.4} {1.1 1.3 1.4 1.5}" },
    });
}

test "textw: a text that loses PRIMARY gets Selection with an empty sel (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; text .u; .u insert end abcdefgh; entry .e; .e insert 0 hello; pack .u .e; bind .u <<Selection>> {lappend o .u}; proc L s {destroy .p .t; text .t; pack .t; .t insert end abcdefgh; bind .t <<Selection>> {lappend o .t}; .t tag add sel 1.1 1.3; .t tag remove sel 1.0 end; update; set ::o {}; uplevel #0 $s; update; list $::o [selection own]}");
    try expectEvals(&h, &.{
        .{ "L {.e selection range 0 3}", ".t .e" },
        .{ "L {selection own .}", ".t ." },
        .{ "L {selection clear}", ".t {}" },
        .{ "L {.t configure -state disabled; .e selection range 0 3}", ".t .e" },
        .{ "L {.t configure -exportselection 0; .e selection range 0 3}", "{} .e" },
        .{ "L {.t tag add sel 1.0 1.2; .e selection range 0 3}", "{.t .t} .e" },
        .{ "L {.e selection range 0 3; destroy .t}", "{} .e" },
        // The new owner gets its event before the text that loses PRIMARY.
        .{ "L {.u tag add sel 1.0 1.2}", "{.u .t} .u" },
        .{ "L {.u tag add sel 1.0 1.2; .t tag add sel 1.0 1.2; .u tag add sel 1.0 1.4}", "{.u .t .t .u .u .t} .u" },
    });
}

test "textw: replace keeps the insert cursor in the range (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; proc R {at a z s} {.t delete 1.0 end; .t insert 1.0 abcdefghij\\nklmnop\\nqrstuv; .t mark set insert $at; .t mark set m $at; .t replace $a $z $s; list [.t index insert] [.t index m]}");
    try expectEvals(&h, &.{
        .{ "R 1.3 1.2 1.5 LONGER", "1.3 1.8" },
        .{ "R 1.4 1.2 1.5 L", "1.3 1.3" },
        .{ "R 1.4 1.2 2.4 a\\nb", "2.0 2.1" },
        .{ "R 2.0 1.2 2.4 abcdefghijkl", "1.11 1.14" },
        .{ "R 1.2 1.2 1.5 LONGER", "1.8 1.8" },
        .{ "R 2.4 1.2 2.4 X", "1.3 1.3" },
        // A delete up to the end moves the new text one line up, and the
        // cursor counts from the index of the command.
        .{ "R 3.1 3.0 end XYZ", "3.0 2.9" },
        .{ "R 3.1 3.1 end XYZ", "3.4 3.4" },
        .{ "R 3.1 3.0 end p\\nq\\n", "3.1 4.0" },
        // An embed in the range does not count.
        .{ ".t delete 1.0 end; .t insert end 0123456789; .t window create 1.4 -window [frame .t.f]; .t mark set insert 1.5; .t replace 1.2 1.8 XYZ; .t index insert", "1.4" },
    });
}

test "textw: a word goes on over an embedded window (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert 1.0 {ab cd ef}; foreach {i w} {1.1 .f 1.4 .g} {frame $w; .t window create $i -window $w}; proc W i {list [.t index \"$i wordstart\"] [.t index \"$i wordend\"]}");
    try expectEvals(&h, &.{
        .{ "W 1.0", "1.0 1.3" },
        .{ "W 1.1", "1.0 1.3" },
        .{ "W 1.2", "1.0 1.3" },
        .{ "W 1.3", "1.3 1.4" },
        .{ "W 1.4", "1.3 1.7" },
        .{ "W 1.5", "1.4 1.7" },
        .{ "W 1.9", "1.8 1.10" },
        .{ ".t delete 1.0 end; .t insert 1.0 {a.- ef}; foreach {i w} {1.2 .h 1.0 .i} {frame $w; .t window create $i -window $w}; list [W 1.0] [W 1.1] [W 1.2] [W 1.3]", "{1.0 1.2} {1.0 1.2} {1.2 1.3} {1.2 1.5}" },
    });
}

test "textw: a redo with no step ends the compound action (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; .t insert 1.0 P; catch {.t edit redo}; .t insert end R");
    try expectEvals(&h, &.{
        .{ ".t edit undo; .t get 1.0 end-1c", "P" },
    });
}

test "textw: a new -maxundo drops the oldest steps (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; foreach c {a b c d} {.t insert end $c; .t edit separator}; .t configure -maxundo 2");
    try expectEvals(&h, &.{
        .{ "set n 0; while {![catch {.t edit undo}]} {incr n}; list $n [.t get 1.0 end-1c]", "2 ab" },
    });
}

test "textw: tag add and tag remove stop at an empty range (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abcdefghij; proc A args {.t tag delete a; .t tag add a {*}$args; .t tag ranges a}; proc D args {.t tag add a 1.0 end; .t tag remove a {*}$args; .t tag ranges a}");
    try expectEvals(&h, &.{
        .{ "A 1.4 1.2 1.0 1.1", "" },
        .{ "A 1.0 1.1 1.4 1.2 1.6 1.7", "1.0 1.1" },
        .{ "A 1.0 1.1 1.2 1.2 1.6 1.7", "1.0 1.1" },
        .{ "A 1.4 1.2 bad", "" },
        .{ "D 1.4 1.2 1.0 1.1", "1.0 2.0" },
        .{ "D 1.0 1.1 1.4 1.2 1.6 1.7", "1.1 2.0" },
    });
}

test "textw: tag remove sel with no selected character sends no Selection (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert 1.0 abcdef; set n 0; bind .t <<Selection>> {incr n}");
    try expectEvals(&h, &.{
        .{ ".t tag remove sel 1.0 end; update; set n", "0" },
        .{ ".t tag add sel 1.1 1.3; update; .t tag remove sel 1.4 end; update; set n", "1" },
        .{ ".t tag add sel 1.1 1.3; update; set n", "2" },
        .{ ".t tag add sel 1.3 1.1; update; set n", "2" },
        .{ ".t tag remove sel 1.0 end; update; set n", "3" },
    });
}

test "textw: insert of an empty text makes its tags (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; .t insert 1.0 \"\" z1 \"\" {z2 z3}");
    try expectEvals(&h, &.{
        .{ ".t tag names", "sel z1 z2 z3" },
        .{ "catch {.t insert 1.0 \"\" \"a \\{\"} m; set m", "unmatched open brace in list" },
        .{ ".t edit modified", "0" },
    });
}

test "textw: search -overlap needs -all (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 aaa");
    try expectErrors(&h, &.{
        .{ ".t search -overlap a bad", "the \"-overlap\" option requires the \"-all\" option to be present" },
        .{ ".t search -overlap a", "wrong # args: should be \".t search ?switches? pattern index ?stopIndex?\"" },
    });
    try t.expectEqualStrings("1.0 1.1", try h.eval(".t search -overlap -all aa 1.0"));
}

test "textw: a bad index with an unknown tag or a disabled text (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abc");
    try expectEvals(&h, &.{
        .{ ".t tag nextrange no bad", "" },
        .{ ".t tag prevrange no 1.0 bad", "" },
        .{ ".t configure -state disabled; .t delete bad", "" },
        .{ ".t delete 1.0 bad", "" },
        .{ "catch {.t delete} m; set m", "wrong # args: should be \".t delete index1 ?index2 ...?\"" },
        .{ "catch {.t tag nextrange sel bad} m; set m", "bad text index \"bad\"" },
    });
}

test "textw: display lineend of end is the end of the last line (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; pack .t; update");
    try expectEvals(&h, &.{
        .{ ".t index \"end display lineend\"", "1.0" },
        .{ ".t index \"end display linestart\"", "2.0" },
        .{ ".t index \"end lineend\"", "2.0" },
        .{ ".t insert end a\\nb; .t index \"3.0 display lineend\"", "2.1" },
        .{ ".t delete 1.0 end; .t insert end a\\nb\\nc; .t peer create .p -startline 2 -endline 3; .p index \"end display lineend\"", "2.0" },
        .{ ".t peer create .q -startline 2; .q index \"end display lineend\"", "2.1" },
    });
}

test "textw: tag delete sel keeps the selection (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abc; .t tag add sel 1.0 1.2; .t tag add x 1.0");
    try expectEvals(&h, &.{
        .{ ".t tag delete sel x; list [.t tag ranges sel] [.t tag names]", "{1.0 1.2} sel" },
    });
}

test "textw: mark set and mark gravity put the mark at the border of the gravities (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abcdef; foreach m {a b c d} {.t mark set $m 1.4}; proc M {} {set r {}; foreach {k m i} [.t dump -mark 1.4 1.5] {lappend r $m}; return $r}");
    try expectEvals(&h, &.{
        .{ "M", "d c b a" },
        .{ ".t mark gravity b left; M", "b d c a" },
        .{ ".t mark gravity c right; M", "b c d a" },
        .{ ".t mark gravity a right; M", "b a c d" },
        .{ ".t mark gravity d left; M", "b d a c" },
        .{ ".t mark gravity b left; M", "d b a c" },
        .{ ".t mark gravity c left; M", "d b c a" },
        .{ ".t mark set e 1.4; M", "d b c e a" },
        .{ ".t mark set a 1.4; M", "d b c a e" },
        .{ ".t mark set d 1.4; M", "b c d a e" },
        .{ ".t mark next 1.4", "b" },
        .{ ".t mark previous a", "d" },
    });
}

test "textw: a delete turns the order of the right-gravity marks around (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abcdef; proc M {} {set r {}; foreach {k m i} [.t dump -mark 1.0 end] {if {[string length $m] == 1} {lappend r $m}}; return $r}");
    _ = try h.eval("foreach {m i g} {a 1.1 right b 1.1 left c 1.2 right d 1.2 left e 1.3 right f 1.3 right g 1.3 left h 1.4 right} {.t mark set $m $i; .t mark gravity $m $g}");
    try expectEvals(&h, &.{
        .{ "M", "b a d c g f e h" },
        .{ ".t delete 1.1 1.3; M", "b d g c a f e h" },
    });
}

test "textw: search -regexp matches by lines as Tk does (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end \"xaab\\nab b\\nb\\nqb\"; proc Z args {.t search {*}[lrange $args 0 end-1] -count ::c -regexp -- [lindex $args end] 1.0}; proc S args {list [Z {*}$args] $::c}");
    try expectEvals(&h, &.{
        .{ "S (?s)a.*b", "1.1 3" },
        .{ "S -all (?s)a.*b", "{1.1 2.0} {3 4}" },
        .{ "S -backwards (?s)a.*b", "2.0 4" },
        .{ "S -nolinestop a.*b", "1.1 3" },
        .{ "S (?s)a.*q", "1.1 12" },
        .{ "S (?s)a.+", "1.1 14" },
        .{ "S -all -nolinestop {[^z]*b}", "{1.0 1.4} {4 10}" },
        .{ ".t delete 1.0 end; .t insert end x\\nb\\nb\\nb; S (?s)x.*b", "1.0 7" },
        .{ ".t delete 1.0 end; .t insert end xq\\nab\\nab\\n\\nab; S (?s)q.*b", "1.1 7" },
        .{ "S {(ab\\n)+}", "2.0 6" },
        .{ "S {b\\n\\n?}", "2.1 2" },
    });
    // One line more can make the match no longer when the match before
    // ended at the end of its last line. Two in a row end the search.
    _ = try h.eval(".t delete 1.0 end; .t insert end a\\nb\\nc\\nd\\ne\\nf\\ng\\nh\\ni\\nj");
    try expectEvals(&h, &.{
        .{ "S {a\\n(b\\n)?(c\\nd\\n)?}", "1.0 8" },
        .{ "S {a\\n(b\\nc\\n)?}", "1.0 6" },
        .{ "S {a\\n(b\\nc\\nd\\n)?}", "1.0 2" },
        .{ "S {a\\n(b\\n)?(c\\n)?(d\\n)?(e\\nf\\ng\\nh\\n)?}", "1.0 8" },
        .{ "S {a\\nb(\\nc\\nd)?}", "1.0 3" },
        .{ "S {(a\\n|a\\nb\\nc|a\\nb\\nc\\nd\\n)}", "1.0 8" },
    });
    // A match over many lines.
    _ = try h.eval(".t delete 1.0 end; .t insert end [string repeat ab\\n 3000]z");
    try expectEvals(&h, &.{
        .{ "S {(ab\\n)+}", "1.0 9000" },
        .{ "S {(?s)a.*z}", "1.0 9001" },
    });
    // Two lines with no match end the search, also after many lines.
    _ = try h.eval(".t delete 1.0 end; .t insert end x\\n[string repeat b\\n 100]c\\nc\\n[string repeat b\\n 100]z");
    try expectEvals(&h, &.{
        .{ "S {(?s)x\\n.*b\\n}", "1.0 202" },
        .{ "S {(?s)x\\n.*b}", "1.0 201" },
    });
}

test "textw: search -regexp starts the text at each line for \\A (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end \"ab ab\\nb\\n\\nabab x\\nba\"; proc S args {set ::c {}; list [.t search -count ::c -regexp {*}$args] $::c}");
    try expectEvals(&h, &.{
        .{ "S {\\Aab} 1.1", "4.0 2" },
        .{ "S -all {\\Aab} 1.0", "{1.0 4.0 4.2} {2 2 2}" },
        .{ "S {\\Aab} 1.1 4.0", "{} {}" },
    });
}

test "textw: search -all counts an empty match at the start of a line (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert end ab\\nc; proc S args {list [.t search -regexp -count ::c {*}$args 1.0] $::c}");
    try expectEvals(&h, &.{
        .{ "S -all {\\n*}", "{1.0 1.1 1.2 2.0 2.1} {0 0 1 0 1}" },
        .{ "S -all {(ab\\n)*}", "{1.0 2.0 2.1} {3 0 0}" },
        .{ "S -all b*", "{1.0 1.1 2.0 2.1} {0 1 0 0}" },
    });
}

test "textw: search -overlap drops an enclosed match before the last line of a match (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; proc S {s re} {.t delete 1.0 end; .t insert end $s; list [.t search -regexp -all -overlap -count ::c -- $re 1.0] $::c}");
    try expectEvals(&h, &.{
        .{ "S a\\na\\nq {(?s)a.*q}", "1.0 5" },
        .{ "S ab\\nab\\nab {(ab\\n)+}", "{1.0 3.0} {9 3}" },
        .{ "S b\\nb {\\n?b}", "{1.0 1.1 2.0} {1 2 1}" },
        .{ "S aa\\nb {(?s)a.*b}", "1.0 4" },
    });
}

test "textw: a drag after a double click, when the text got shorter (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 20 -height 3; pack .t; .t insert 1.0 "hello world foo"; focus -force .t; update
        \\proc E {e i} {lassign [.t bbox $i] x y w h; event generate .t $e -x [expr {$x+2}] -y [expr {$y+3}]}
        \\E <Button-1> 1.13; E <ButtonRelease-1> 1.13; E <Button-1> 1.13
    );
    try expectEvals(&h, &.{
        .{ ".t tag ranges sel", "1.12 1.15" },
        .{ ".t delete 1.3 end; E <B1-Motion> 1.1; list [.t tag ranges sel] [.t index insert]", "{1.0 2.0} 1.1" },
        // A part of the word of the click is left.
        .{ ".t delete 1.0 end; .t insert 1.0 {hello world foo}; event generate .t <ButtonRelease-1>; destroy .u; text .u -width 20 -height 3; pack .u; .u insert 1.0 {hello world foo}; focus -force .u; update; proc E {e i} {lassign [.u bbox $i] x y w h; event generate .u $e -x [expr {$x+2}] -y [expr {$y+3}]}; E <Button-1> 1.1; E <ButtonRelease-1> 1.1; E <Button-1> 1.1; .u delete 1.3 end; E <B1-Motion> 1.1; .u tag ranges sel", "1.0 1.3" },
    });
}

test "textw: the Redo key with no step ends the compound action (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t -undo 1; pack .t; .t insert 1.0 hello; .t edit reset; focus -force .t; update; event generate .t <Key-a>; event generate .t <<Redo>>; event generate .t <Key-b>; set a [.t get 1.0 end-1c]; .t edit undo; set b [.t get 1.0 end-1c]");
    try expectEvals(&h, &.{
        .{ "string equal [string map {b {}} $a] $b", "1" },
    });
}

test "textw: a delete with many marks at its start (ztk#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .t; .t insert 1.0 abcdef; for {set i 0} {$i < 2000} {incr i} {.t mark set m$i 1.2; .t mark gravity m$i left}");
    try expectEvals(&h, &.{
        .{ "for {set i 0} {$i < 30} {incr i} {.t delete 1.2 1.4; .t insert 1.2 xy}; set r {}; foreach {k m i} [.t dump -mark 1.0 end] {if {[string index $m 0] eq {m}} {lappend r $m}}; set w {}; for {set i 0} {$i < 2000} {incr i} {lappend w m$i}; expr {$r eq $w}", "1" },
    });
}

/// A text of 1 font with `P`, `D`, and `U` to press, drag, and release at
/// the character at an index, at its left edge or `dx` pixels right of it.
const drag_setup =
    \\text .t -width 40 -height 10 -undo 1; pack .t; focus -force .t; update; set c 1000
    \\proc E {e i {dx 1}} {lassign [.t bbox $i] x y w h; event generate .t $e -x [expr {$x+$dx}] -y [expr {$y+$h/2}] -time [incr ::c 50]}
    \\proc P {i {n 1} {m {}}} {incr ::c 2000; for {set k 1} {$k<=$n} {incr k} {E <${m}Button-1> $i; if {$k<$n} {E <ButtonRelease-1> $i}}}
    \\proc D i {E <B1-Motion> $i}
    \\proc N s {catch {E <ButtonRelease-1> 1.0}; .t configure -state normal; .t delete 1.0 end; .t insert 1.0 $s; .t edit reset; update}
    \\proc K k {event generate .t <$k>; update; S}
    \\proc S {} {list [.t index insert] [.t tag ranges sel]}
    \\proc G {} {list [.t get 1.0 end-1c] [.t index insert] [.t edit canundo] [.t edit canredo]}
;

test "textw: a drag after a double click keeps the place of the click (ztk#2524)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    try expectEvals(&h, &.{
        .{ "N {hello world foo}; P 1.8 2; .t delete 1.8 end; D 1.0; S", "1.0 {1.0 2.0}" },
        .{ "N \"hello world foo\\nsecond line here\"; P 1.8 2; .t delete 1.0 1.2; D 2.9; S", "2.9 {1.4 2.11}" },
        // The text before the word grows: the anchor moves with it.
        .{ "N {hello world foo}; P 1.8 2; .t insert 1.0 {abc }; D 1.0; S", "1.0 {1.0 1.15}" },
        // A drag to an empty line takes the blank lines, as in Tk.
        .{ "N \"one two\\n\\nthree\\n\\nfive\"; P 1.5 2; D 2.0; S", "2.0 {1.4 3.0}" },
        .{ "D 4.0; S", "4.0 {1.4 5.0}" },
        .{ "N \"one two\\n\\nthree\\n\\nfive\"; P 3.3 3; D 4.0; S", "4.0 {3.0 5.0}" },
        .{ "D 2.0; S", "2.0 {2.0 4.0}" },
    });
}

test "textw: a click goes to the nearest place between two characters (ztk#2524)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    _ = try h.eval("N \"abc def\\nghi\"; lassign [.t bbox 1.1] x y w ht; proc C dx {incr ::c 2000; E <Button-1> 1.1 $dx; .t index insert}");
    try expectEvals(&h, &.{
        .{ "C 1", "1.1" },
        .{ "C [expr {$w/2 - 1}]", "1.1" },
        .{ "C [expr {$w/2 + 1}]", "1.2" },
        .{ "C [expr {$w - 1}]", "1.2" },
        // Right of the text is the end of the line: Tk gives 2.0.
        .{ "C 200", "1.7" },
        // A double click on the right half takes the word of the letter.
        .{ "incr c 2000; lassign [.t bbox 1.2] x y w ht; foreach e {Button-1 ButtonRelease-1 Button-1} {E <$e> 1.2 [expr {$w-1}]}; S", "1.0 {1.0 1.3}" },
    });
}

test "textw: clicks with Shift and Control (ztk#2524)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    _ = try h.eval("N \"hello world foo bar\\nsecond line here\\nthird\"");
    try expectEvals(&h, &.{
        .{ ".t tag add sel 1.3 1.12; P 1.5 1 Shift-; S", "1.5 {1.5 1.12}" },
        .{ "P 2.4 1 Shift-; S", "2.4 {1.5 2.4}" },
        .{ "P 1.3; P 2.8 2 Shift-; S", "2.8 {1.0 2.11}" },
        .{ "P 2.8 3 Shift-; S", "2.8 {1.0 3.0}" },
        .{ "P 1.0; .t tag add sel 1.3 1.6; P 2.2 1 Control-; S", "2.2 {1.3 1.6}" },
        // A selection of the keys starts at the insert cursor.
        .{ "P 1.0; .t mark set insert 2.3; K Shift-Right", "2.4 {2.3 2.4}" },
        .{ "P 1.0; .t mark set insert end; K Shift-Right", "3.5 {3.5 4.0}" },
    });
}

test "textw: undo steps of replace, of -autoseparators 0, and of a disabled text (ztk#2524)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    try expectEvals(&h, &.{
        // Two `replace` in a row are one step.
        .{ "N {}; .t insert 1.0 {one two three}; .t replace 1.0 1.3 ONE; .t replace 1.4 1.7 TWO; .t edit undo; lindex [G] 0", "one two three" },
        .{ ".t edit undo; G", "{} 1.0 0 1" },
        .{ "N {}; .t replace 1.0 1.0 a; .t insert end b; .t replace 1.0 1.1 c; .t edit undo; .t get 1.0 end-1c", "ab" },
        // An edit after an undo joins the step before it.
        .{ ".t configure -autoseparators 0; N {}; .t insert end a; .t edit separator; .t insert end b; .t edit undo; .t insert end c; .t edit undo; G", "{} 1.0 0 1" },
        // The steps of a disabled text move and its text stays.
        .{ ".t configure -autoseparators 1; N {}; .t insert end abc; .t edit separator; .t insert end def; .t configure -state disabled; event generate .t <<Undo>>; G", "abcdef 1.3 1 1" },
        .{ "event generate .t <<Undo>>; G", "abcdef 1.0 0 1" },
        .{ "event generate .t <<Redo>>; G", "abcdef 1.3 1 1" },
    });
}

test "textw: edit undo after <<Undo>> gives only its own ranges at 9.1 (ztk#2524)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    try expectEvals(&h, &.{
        .{ "N {}; .t insert 1.0 abcd; .t edit separator; .t insert 1.2 XY; event generate .t <<Undo>>; lsearch -all -inline [.t mark names] tk::undoMark*", "" },
        .{ "event generate .t <<Redo>>; .t insert end Z; .t edit undo", "1.6 1.6" },
    });
}

test "textw: Prior, Next, the paragraph keys, and Shift-Delete (ztk#2524)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(drag_setup);
    _ = try h.eval("proc I {i k} {.t tag remove sel 1.0 end; .t mark set insert $i; K $k}; N \"four\\ntwo two\\n\\nthree\\n\\n\\n\\n   four\\n\"");
    try expectEvals(&h, &.{
        // The text fits in its window: the cursor stays.
        .{ "I 2.3 Next", "2.3 {}" },
        .{ "I 2.3 Prior", "2.3 {}" },
        .{ "I 2.3 Shift-Next", "2.3 {}" },
        .{ "I 1.2 Control-Down", "4.0 {}" },
        .{ "K Control-Down", "8.3 {}" },
        .{ "K Control-Down", "9.0 {}" },
        .{ "I 7.0 Control-Up", "4.0 {}" },
        .{ "I 4.0 Control-Up", "1.0 {}" },
        .{ "I 1.3 Control-Shift-Down", "4.0 {1.3 4.0}" },
        .{ "I 8.4 Control-Shift-Up", "8.3 {8.3 8.4}" },
        // Up from the first line goes to its start, and Down keeps that column.
        .{ "I 1.2 Up", "1.0 {}" },
        .{ "K Down", "2.0 {}" },
        // A new place of the cursor gives a new column.
        .{ "I 2.6 Up; I 1.1 Down", "2.1 {}" },
        // A selection of the last line takes its newline.
        .{ "I 9.0 Shift-Down", "9.0 {9.0 10.0}" },
        .{ "I 9.0 Delete; .t index end", "10.0" },
        .{ "I 1.1 Shift-Delete; .t get 1.0 1.end", "four" },
        .{ ".t tag add sel 1.1 1.2; K Shift-Delete; .t get 1.0 1.end", "fur" },
        .{ "K Shift-Insert; .t get 1.0 1.end", "four" },
        // In a long text the cursor keeps its place in the window.
        .{ "N [string repeat \"line of text\\n\" 40]; .t mark set insert 1.3; K Next; expr {[.t index insert] eq \"[lindex [split [.t index @0,0] .] 0].3\" && [.t compare insert > 5.0]}", "1" },
    });
}

test "textw: a drag takes the last letter of a line that wraps inside a word" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\pack [text .t -wrap char -width 10 -height 3 -font TkFixedFont]; .t insert end abcdefghijklmno; update
        \\proc to {part} {
        \\    lassign [.t bbox 1.2] x0 y; lassign [.t bbox "1.0 display lineend"] x - w; incr y 4
        \\    event generate .t <Button-1> -time [incr ::T 5000] -x [expr {$x0 + 1}] -y $y
        \\    event generate .t <B1-Motion> -time $::T -x [expr {int($x + $w * $part)}] -y $y
        \\    event generate .t <ButtonRelease-1> -time $::T
        \\    .t tag ranges sel
        \\}
    );
    try expectEvals(&h, &.{ .{ "to 0.2", "1.2 1.9" }, .{ "to 0.8", "1.2 1.10" } });
}

test "text: Control-d, h, k, o, and t edit at the insert cursor on Linux (#2542)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t; pack .t; update; focus -force .t; update
        \\proc k {key at} {.t delete 1.0 end; .t insert 1.0 "ab\ncd ef"; .t tag add sel 1.1 2.4; .t mark set insert $at; event generate .t <Control-$key>; update; list [string map {\n |} [.t get 1.0 end-1c]] [.t index insert] [.t tag ranges sel]}
    );
    // The results of wish 8.6.14 and 9.1.0. The selection stays.
    try expectEvals(&h, &.{
        .{ "k d 2.2", "ab|cdef 2.2 {1.1 2.3}" },
        .{ "k d 2.5", "{ab|cd ef} 2.5 {1.1 2.4}" },
        .{ "k h 2.2", "{ab|c ef} 2.1 {1.1 2.3}" },
        .{ "k h 1.0", "{ab|cd ef} 1.0 {1.1 2.4}" },
        .{ "k k 2.2", "ab|cd 2.2 {1.1 2.2}" },
        .{ "k k 1.2", "{abcd ef} 1.2 {1.1 1.6}" },
        .{ "k o 2.2", "{ab|cd| ef} 2.2 {1.1 3.2}" },
        .{ "k t 2.2", "{ab|c def} 2.3 {1.1 2.4}" },
        .{ "set tk_strictMotif 1; k d 2.2", "{ab|cd ef} 2.2 {1.1 2.4}" },
    });
}
