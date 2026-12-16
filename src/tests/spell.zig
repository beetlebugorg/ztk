//! The spell check of entry, ttk::entry, and text (ztk#1080): the
//! option, the cache, the underline, and the menu of the Windows look,
//! with a fake spell check in a copy of the vtable of the platform.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const plat = @import("../platform/platform.zig");

/// A fake spell check: "helo" and "wrld" are misspelled, and "helo" has
/// the suggestions "hello" and "help". A word that the user added or
/// ignored is right.
const Fake = struct {
    var learned: [8][16]u8 = undefined;
    var learned_len: [8]usize = undefined;
    var count: usize = 0;
    var adds: usize = 0;

    fn reset() void {
        count = 0;
        adds = 0;
    }

    fn known(word: []const u8) bool {
        for (0..count) |i| if (std.mem.eql(u8, learned[i][0..learned_len[i]], word)) return true;
        return false;
    }

    fn wrong(word: []const u8) bool {
        if (known(word)) return false;
        return std.mem.eql(u8, word, "helo") or std.mem.eql(u8, word, "wrld");
    }

    fn check(_: *anyopaque, _: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(plat.SpellRange)) void {
        var i: usize = 0;
        while (i < text.len) {
            while (i < text.len and !std.ascii.isAlphabetic(text[i])) i += 1;
            const s = i;
            while (i < text.len and std.ascii.isAlphabetic(text[i])) i += 1;
            if (i > s and wrong(text[s..i])) out.append(t.allocator, .{ .start = @intCast(s), .len = @intCast(i - s) }) catch {};
        }
    }

    fn suggest(_: *anyopaque, _: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
        if (!std.mem.eql(u8, word, "helo")) return &.{};
        const list = gpa.alloc([]u8, 2) catch return &.{};
        list[0] = gpa.dupe(u8, "hello") catch unreachable;
        list[1] = gpa.dupe(u8, "help") catch unreachable;
        return list;
    }

    fn correct(_: *anyopaque, _: []const u8, word: []const u8, gpa: std.mem.Allocator) ?[]u8 {
        if (!std.mem.eql(u8, word, "helo")) return null;
        return gpa.dupe(u8, "hello") catch null;
    }

    fn learn(_: *anyopaque, _: []const u8, word: []const u8, add: bool) void {
        if (count == learned.len or word.len > 16) return;
        @memcpy(learned[count][0..word.len], word);
        learned_len[count] = word.len;
        count += 1;
        if (add) adds += 1;
    }
};

/// The harness of the Windows look with the fake spell check.
fn start(h: *Harness, vt: *plat.Platform.VTable) !void {
    try h.initFull(null, "windows", null);
    vt.* = h.app.platform.vtable.*;
    vt.spellCheck = Fake.check;
    vt.spellSuggest = Fake.suggest;
    vt.spellCorrect = Fake.correct;
    vt.spellLearn = Fake.learn;
    h.app.platform.vtable = vt;
    Fake.reset();
}

/// The labels of the items of the text menu, up to the first separator.
fn spellItems(h: *Harness) ![]const u8 {
    return h.eval("set out {}; for {set i 0} {$i <= [.__ztk_textmenu index end]} {incr i} { if {[.__ztk_textmenu type $i] eq \"separator\"} break; lappend out [.__ztk_textmenu entrycget $i -label] }; set out");
}

test "spell: -spellcheck is 0 by default, and the option database turns it on" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    try t.expectEqualStrings("0 0 0", try h.eval("entry .e; ttk::entry .t; text .x; list [.e cget -spellcheck] [.t cget -spellcheck] [.x cget -spellcheck]"));
    try t.expectEqualStrings("", try h.eval("::ztk::priv::spell word .e {helo wrld} 1"));
    _ = try h.eval("option add *Entry.spellCheck 1; option add *Text.spellCheck 1; entry .e2; text .x2");
    try t.expectEqualStrings("1 1", try h.eval("list [.e2 cget -spellcheck] [.x2 cget -spellcheck]"));
    try t.expectEqualStrings("0 4", try h.eval("::ztk::priv::spell word .e2 {helo wrld} 2"));
    try t.expectEqualStrings("5 9", try h.eval("::ztk::priv::spell word .x2 {helo wrld} 9"));
    try t.expectEqualStrings("", try h.eval("::ztk::priv::spell word .e2 {helo good} 7"));
}

test "spell: a disabled or readonly field has no spell check" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    _ = try h.eval("entry .e -spellcheck 1; ttk::entry .t -spellcheck 1; text .x -spellcheck 1");
    try t.expectEqualStrings("0 4", try h.eval("::ztk::priv::spell word .e {helo} 0"));
    _ = try h.eval(".e configure -state readonly; .t state readonly; .x configure -state disabled");
    try t.expectEqualStrings("{} {} {}", try h.eval("lmap w {.e .t .x} { ::ztk::priv::spell word $w {helo} 0 }"));
    _ = try h.eval(".e configure -state disabled");
    try t.expectEqualStrings("", try h.eval("::ztk::priv::spell word .e {helo} 0"));
}

test "spell: the menu of a misspelled word replaces it in one undo step" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    _ = try h.eval("entry .e -spellcheck 1; pack .e; .e insert end {say helo now}; update; .e icursor 6");
    _ = try h.eval("::ztk::priv::wintextmenukey .e");
    try t.expectEqualStrings("hello help {Add to dictionary} Ignore", try spellItems(&h));
    _ = try h.eval(".__ztk_textmenu invoke 0");
    try t.expectEqualStrings("{say hello now} 9", try h.eval("list [.e get] [.e index insert]"));
    _ = try h.eval("event generate .e <<Undo>>");
    try t.expectEqualStrings("say helo now", try h.eval(".e get"));
    // A right word has no spell items: Undo comes first.
    _ = try h.eval(".e icursor 1; ::ztk::priv::wintextmenukey .e");
    try t.expectEqualStrings("Undo", try spellItems(&h));
    // The text: the word at the insert cursor, and one undo step.
    _ = try h.eval("text .x -spellcheck 1 -undo 1; pack .x; .x insert end \"one\\nsay helo now\"; .x edit separator; .x mark set insert 2.6; update");
    _ = try h.eval("::ztk::priv::wintextmenukey .x");
    try t.expectEqualStrings("hello help {Add to dictionary} Ignore", try spellItems(&h));
    _ = try h.eval(".__ztk_textmenu invoke 1");
    try t.expectEqualStrings("{say help now} 2.8", try h.eval("list [.x get 2.0 2.end] [.x index insert]"));
    _ = try h.eval(".x edit undo");
    try t.expectEqualStrings("say helo now", try h.eval(".x get 2.0 2.end"));
}

test "spell: Ignore and Add to dictionary make the word right" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    _ = try h.eval("entry .e -spellcheck 1; pack .e; .e insert end {helo wrld}; update; .e icursor 1");
    _ = try h.eval("::ztk::priv::wintextmenukey .e; .__ztk_textmenu invoke Ignore");
    try t.expectEqualStrings("", try h.eval("::ztk::priv::spell word .e [.e get] 1"));
    _ = try h.eval(".e icursor 7; ::ztk::priv::wintextmenukey .e");
    try t.expectEqualStrings("{No suggestions} {Add to dictionary} Ignore", try spellItems(&h));
    _ = try h.eval(".__ztk_textmenu invoke {Add to dictionary}");
    try t.expectEqual(@as(usize, 1), Fake.adds);
    try t.expectEqualStrings("", try h.eval("::ztk::priv::spell word .e [.e get] 7"));
}

/// The count of the quads of the last scene in the color of the
/// spelling errors of the Windows look in the light scheme (#c42b1c).
fn redQuads(h: *Harness) usize {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        const c = q.fill;
        if (c[0] > 0.6 and c[1] < 0.3 and c[2] < 0.25 and c[3] > 0) n += 1;
    }
    return n;
}

test "spell: a misspelled word has a wavy underline after the pause, and none with -spellcheck 0" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    _ = try h.eval("entry .e -spellcheck 1; text .x -spellcheck 1 -height 3; pack .e .x; .e insert end {say helo}; .x insert end {wrld here}");
    // The edit waits for the pause, so no underline yet.
    try h.update();
    try t.expectEqual(@as(usize, 0), redQuads(&h));
    _ = try h.eval("after 400 {set ::done 1}; vwait ::done; update");
    try t.expect(redQuads(&h) > 0);
    _ = try h.eval(".e configure -spellcheck 0; .x configure -spellcheck 0; update");
    try t.expectEqual(@as(usize, 0), redQuads(&h));
}

test "spell: the menu of the macOS look puts the guesses, Ignore Spelling, and Learn Spelling before Look Up (ztk#1075)" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    vt = h.app.platform.vtable.*;
    vt.spellCheck = Fake.check;
    vt.spellSuggest = Fake.suggest;
    vt.spellLearn = Fake.learn;
    h.app.platform.vtable = &vt;
    Fake.reset();
    _ = try h.eval("entry .e -spellcheck 1; pack .e; .e insert end {say helo now}; update");
    _ = try h.eval("set x [lindex [.e bbox 5] 0]; ::ztk::priv::textmenu .e $x 5 0 0");
    try t.expectEqualStrings("hello help", try spellItems(&h));
    try t.expectEqualStrings("{Ignore Spelling} {Learn Spelling} {Look Up “helo”}", try h.eval("lmap i {3 4 6} {.__ztk_textmenu entrycget $i -label}"));
    _ = try h.eval(".__ztk_textmenu invoke 0");
    try t.expectEqualStrings("say hello now", try h.eval(".e get"));
    // Learn Spelling adds the word to the dictionary of the user.
    _ = try h.eval(".e delete 0 end; .e insert end {say wrld}; update; set x [lindex [.e bbox 6] 0]; ::ztk::priv::textmenu .e $x 5 0 0; .__ztk_textmenu invoke 3");
    try t.expectEqual(@as(usize, 1), Fake.adds);
    // A right word has no spell items: Look Up comes first.
    _ = try h.eval(".e selection clear; set x [lindex [.e bbox 1] 0]; ::ztk::priv::textmenu .e $x 5 0 0");
    try t.expectEqualStrings("{Look Up “say”}", try spellItems(&h));
}

test "spell: -autocorrect replaces a word when a separator ends it (ztk#1075)" {
    var h: Harness = undefined;
    var vt: plat.Platform.VTable = undefined;
    try start(&h, &vt);
    defer h.deinit();
    try t.expectEqualStrings("0 0 0", try h.eval("entry .e; ttk::entry .t; text .x; list [.e cget -autocorrect] [.t cget -autocorrect] [.x cget -autocorrect]"));
    _ = try h.eval("destroy .e .t .x; entry .e -autocorrect 1; text .x -autocorrect 1 -undo 1; pack .e .x");
    _ = try h.eval("focus .e");
    try h.head.typeText(h.win, "say helo ");
    try h.update();
    try t.expectEqualStrings("{say hello } 10", try h.eval("list [.e get] [.e index insert]"));
    _ = try h.eval("event generate .e <<Undo>>");
    // Observed: the typing and the correction are one undo step.
    try t.expectEqualStrings("", try h.eval(".e get"));
    _ = try h.eval("focus .x");
    try h.head.typeText(h.win, "say helo ");
    try h.update();
    try t.expectEqualStrings("{say hello } 1.10", try h.eval("list [.x get 1.0 1.end] [.x index insert]"));
    _ = try h.eval(".x edit undo");
    try t.expectEqualStrings("say helo", try h.eval(".x get 1.0 1.end"));
    // Off: no change.
    _ = try h.eval("destroy .e .x; entry .e; pack .e; focus .e");
    try h.head.typeText(h.win, "helo ");
    try h.update();
    try t.expectEqualStrings("{helo }", try h.eval("list [.e get]"));
    // -show: no correction.
    _ = try h.eval("destroy .e; entry .p -autocorrect 1 -show *; pack .p; focus .p");
    try h.head.typeText(h.win, "helo ");
    try h.update();
    try t.expectEqualStrings("{helo }", try h.eval("list [.p get]"));
}
