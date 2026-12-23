//! The class bindings of `Text`, the caret blink, and the input method.
//!
//! The bindings call `::ztk::priv::text action window ?args?`. Each
//! action follows the bindings of `text.tcl` of Tk 8.6 as the manual
//! page `text.n` gives them: a click puts the mark `insert` at the
//! gap between two characters nearest to the pointer and sets the mark `tk::anchor1`, a drag
//! and a click with Shift select from the anchor, a double click selects
//! a word segment of UAX #29, and a triple click selects a line. A drag
//! after them starts at the anchor, which moves with the edits of the
//! text. The gravity of the anchor says which character the click was on:
//! the one after it (right) or the one before it (left).
//! Backspace and Delete remove one grapheme cluster. The arrow keys move by
//! grapheme clusters (UAX #29) and by display lines, Home and End go to the ends of the
//! display line, and Prior and Next scroll by a page and keep the place of
//! the caret in the window. The moves by a page, a word, and a paragraph
//! call the procs of `text.tcl` (`::tk::TextScrollPages`, `TextPrevPos`,
//! `TextNextPos`, `TextPrevPara`, and `TextNextPara` of `tk.tcl`), which
//! pass over elided text and embedded windows as Tk does. Shift with a
//! move selects from the anchor, or from the caret when there is no
//! selection. A typed character replaces the selection when the mark
//! `insert` is in it.
//!
//! The selection is the tag `sel`. A change of it by the user sends
//! `<<Selection>>`. A `sel` with characters and `-exportselection` makes
//! the text the owner of PRIMARY, as in Tk, with
//! `::ztk::priv::sel::textFetch` as its handler and `textLost` (it removes
//! `sel`) as the command of the loss. With `-autoseparators`, a click and a move of the
//! caret by a key add a separator to the undo stack, so a run of typed
//! text at one place is one compound action.
//!
//! The caret blinks with `-insertontime` and `-insertofftime` while the
//! widget has the focus, and it shows at once after each key. The text
//! of an input method shows at the caret with an underline until the
//! method commits it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const clipboard = @import("../clipboard.zig");
const App = @import("../app.zig").App;
const buffer = @import("../text_widget/buffer.zig");
const index = @import("../text_widget/index.zig");
const text = @import("text.zig");
const textview = @import("textview.zig");
const spell = @import("../spell.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

const anchor_mark = "tk::anchor1";

const Action = enum { press, drag, shift, double, triple, move, insert, backspace, delete, copy, cut, paste, clear, selectall, selectnone, undo, redo, focusin, focusout, separator, emacs };

const Move = enum { left, right, up, down, home, end, wordleft, wordright, docstart, docend, pageup, pagedown, paraup, paradown };

fn normal(w: *const Widget) bool {
    return !text.disabled(w);
}

fn insertPos(w: *Widget) Pos {
    return text.data(w).buf.getMark("insert").?.pos;
}

fn setInsert(w: *Widget, p0: Pos) void {
    const d = text.data(w);
    var p = p0;
    if (p.line >= d.buf.lineCount()) p = d.buf.last();
    d.buf.setMark("insert", p, null) catch {};
}

fn selTag(w: *Widget) *@import("../text_widget/tags.zig").Tag {
    return text.data(w).buf.tags.find("sel").?;
}

fn selRange(w: *Widget) ?[2]Pos {
    const r = selTag(w).ranges.items;
    if (r.len == 0) return null;
    return .{ r[0].a, r[r.len - 1].z };
}

/// Sets the selection to the characters between two positions.
fn setSel(w: *Widget, a: Pos, z: Pos) void {
    const gpa = w.app.gpa;
    const tag = selTag(w);
    const had = tag.ranges.items.len > 0;
    tag.ranges.clearRetainingCapacity();
    text.data(w).buf.gen +%= 1;
    const lo = if (z.lt(a)) z else a;
    const hi = if (z.lt(a)) a else z;
    if (lo.lt(hi)) tag.add(gpa, lo, hi) catch {};
    if (had or tag.ranges.items.len > 0) selectionChanged(w);
    // A `sel` tag of colors changes no height.
    if (tag.affectsLayout()) text.tagsChanged(w) else text.repaintView(w);
}

/// Queues `<<Selection>>` for a change of the selection.
pub fn selectionChanged(w: *Widget) void {
    exportSel(w);
    selectionEvent(w);
}

/// Queues `<<Selection>>` with no claim of PRIMARY: a part of the
/// selection that goes does not take PRIMARY back (textTag.test 13.3).
pub fn selectionEvent(w: *Widget) void {
    const script = std.fmt.allocPrint(w.app.gpa, "if {{[winfo exists {{{s}}}]}} {{event generate {{{s}}} <<Selection>>}}", .{ w.path, w.path }) catch return;
    defer w.app.gpa.free(script);
    _ = w.app.loop.addIdle(script) catch {};
}

/// Makes the text the owner of PRIMARY when `sel` has characters and
/// `-exportselection` is on.
pub fn exportSel(w: *Widget) void {
    if (selTag(w).ranges.items.len == 0) return;
    const ex = options.get(w, "-exportselection").value;
    if (!(ex == .boolean and ex.boolean)) return;
    const it = w.app.it;
    if (@import("../clipboard.zig").ownsPrimary(w)) return;
    const a = w.app.gpa;
    const script = std.fmt.allocPrint(a, "selection own -command {{::ztk::priv::sel::textLost {{{s}}}}} {{{s}}}; selection handle {{{s}}} {{::ztk::priv::sel::textFetch {{{s}}}}}", .{ w.path, w.path, w.path, w.path }) catch return;
    defer a.free(script);
    _ = it.eval(script) catch {};
}

fn insideSel(w: *Widget, p: Pos) bool {
    const r = selRange(w) orelse return false;
    return !p.lt(r[0]) and !r[1].lt(p);
}

fn separator(w: *Widget) void {
    const v = options.get(w, "-autoseparators").value;
    if (v == .boolean and v.boolean) text.separate(w);
}

fn anchorPos(w: *Widget) Pos {
    const d = text.data(w);
    return if (d.buf.getMark(anchor_mark)) |m| m.pos else insertPos(w);
}

fn setMark(w: *Widget, p: Pos) void {
    text.data(w).buf.setMark(anchor_mark, p, null) catch {};
}

/// The goal x of Up and Down: it stays while the keys repeat, and until
/// the caret is at another place than the last of these keys left it.
var goal_widget: ?*Widget = null;
var goal_x: i32 = 0;
var goal_pos: Pos = .{};

fn moved(w: *Widget, p: Pos, select: bool) void {
    if (select) {
        // With no selection, it starts at the caret (tk::TextKeySelect).
        if (selRange(w) == null or text.data(w).buf.getMark(anchor_mark) == null) setMark(w, insertPos(w));
        setSel(w, anchorPos(w), p);
    } else if (selRange(w) != null) setSel(w, p, p);
    setInsert(w, p);
    textview.see(w, insertPos(w));
}

/// The place that a proc of `tk.tcl` gives, with the path of `w` as its
/// first argument.
fn placeOf(w: *Widget, proc: []const u8, args: []const []const u8) ztcl.Error!Pos {
    const it = w.app.it;
    const words = try it.alloc().alloc(Value, args.len + 2);
    words[0] = .{ .str = proc };
    words[1] = .{ .str = w.path };
    for (args, words[2..]) |x, *v| v.* = .{ .str = x };
    const r = try it.evalTopWords(words);
    if (!w.live()) return .{};
    // The place can be `end`: a selection then has the last newline too.
    return text.getIndex(w, it, r);
}

/// The end of the word at the caret or after it. Tk 9.1 moves to the start
/// of the next word, and a selection ends at the end of the word.
fn nextWord(w: *Widget, select: bool) ztcl.Error!Pos {
    const e = try placeOf(w, "::tk::TextNextPos", &.{ "insert", "tcl_endOfWord" });
    if (select or !w.app.it.tcl9()) return e;
    var b: [48]u8 = undefined;
    const at = try w.app.it.alloc().dupe(u8, index.format(&b, text.data(w).buf, e));
    return placeOf(w, "::tk::TextNextPos", &.{ at, "tcl_startOfNextWord" });
}

fn prevWord(w: *Widget) ztcl.Error!Pos {
    return placeOf(w, "::tk::TextPrevPos", &.{ "insert", "tcl_startOfPreviousWord" });
}

fn doMove(w: *Widget, how: Move, select: bool) ztcl.Error!void {
    const d = text.data(w);
    const p = insertPos(w);
    const buf = d.buf;
    if (how != .up and how != .down) goal_widget = null;
    // Left and Right go in the order of the screen: in a run from right
    // to left, Left goes on in the text and Right goes back.
    const flip = (how == .left or how == .right) and textview.rtlAt(w, p);
    const step: Move = if (!flip) how else if (how == .left) .right else .left;
    const np: Pos = switch (step) {
        .left => buf.prevCluster(p),
        // At the last newline the place is `end`: the caret stays, and a
        // selection gets the newline, as in Tk.
        .right => buf.nextCluster(p),
        .home => textview.displayEdge(w, p, false),
        .end => textview.displayEdge(w, p, true),
        .wordleft => try prevWord(w),
        .wordright => try nextWord(w, select),
        .pageup => try placeOf(w, "::tk::TextScrollPages", &.{"-1"}),
        .pagedown => try placeOf(w, "::tk::TextScrollPages", &.{"1"}),
        .paraup => try placeOf(w, "::tk::TextPrevPara", &.{"insert"}),
        .paradown => try placeOf(w, "::tk::TextNextPara", &.{"insert"}),
        .docstart => .{},
        .docend => buf.last(),
        .up, .down => blk: {
            if (goal_widget != w or !goal_pos.eql(p)) {
                goal_widget = w;
                goal_x = textview.xOf(w, p);
            }
            const n: i32 = if (how == .up) -1 else 1;
            const np = textview.moveLines(w, p, n, goal_x);
            // A move down from the last display line goes to its end, as
            // tk::TextUpDownLine does when the new index is `end`
            // (textMark-6.6, in a peer with -endline), and a move up from
            // the first one goes to its start.
            // The next key starts at that place.
            if (np.line >= buf.lineCount()) {
                goal_widget = null;
                break :blk if (select) np else buf.last();
            }
            if (std.meta.eql(textview.displayEdge(w, np, false), textview.displayEdge(w, p, false))) {
                goal_widget = null;
                break :blk textview.displayEdge(w, p, n > 0);
            }
            break :blk np;
        },
    };
    if (!w.live()) return;
    // A move that selects adds no separator, as in Tk.
    if (!select) separator(w);
    moved(w, np, select);
    if (how == .up or how == .down) goal_pos = insertPos(w);
}

fn deleteSel(w: *Widget) bool {
    const r = selRange(w) orelse return false;
    text.deleteText(w, r[0], r[1]);
    selectionChanged(w);
    return true;
}

/// Runs an edit through the command of the widget, for a widget whose
/// command an app wrapped: `path insert insert text` or `path delete`.
fn viaCommand(w: *Widget, words: []const Value) ztcl.Error!void {
    const it = w.app.it;
    const a = it.alloc();
    const all = try a.alloc(Value, words.len + 1);
    all[0] = .{ .str = try a.dupe(u8, w.path) };
    @memcpy(all[1..], words);
    _ = try it.eval(try it.str(try ztcl.value.newList(a, all)));
}

/// `-autocorrect 1`: replaces the word before the insert cursor with the
/// correction of the platform, in one compound action with the typed
/// separator (ztk#1075). True when it replaced the word.
fn autocorrect(w: *Widget) bool {
    const d = text.data(w);
    const gpa = w.app.gpa;
    const p = insertPos(w);
    if (p.line >= d.buf.lineCount()) return false;
    const line = d.buf.lineText(p.line);
    const word = spell.wordBefore(line[0..d.buf.byteAt(p)]);
    const fixed = spell.correction(w, word, gpa) orelse return false;
    defer gpa.free(fixed);
    const n = buffer.countChars(word);
    const first: Pos = .{ .line = p.line, .ch = p.ch - n };
    separator(w);
    d.compound = true;
    text.deleteText(w, first, p);
    const end = text.insertText(w, first, fixed) catch return true;
    setInsert(w, end);
    return true;
}

fn insertTyped(w: *Widget, s: []const u8) ztcl.Error!void {
    if (s.len == 0 or !normal(w)) return;
    // A control character of a key with Control has no text to insert.
    if (s.len == 1 and s[0] < 0x20 and s[0] != '\n' and s[0] != '\t') return;
    if (widget.commandWrapped(w)) {
        if (insideSel(w, insertPos(w))) try viaCommand(w, &.{ .{ .str = "delete" }, .{ .str = "sel.first" }, .{ .str = "sel.last" } });
        try viaCommand(w, &.{ .{ .str = "insert" }, .{ .str = "insert" }, .{ .str = s } });
        if (w.alive()) textview.see(w, insertPos(w));
        return;
    }
    const d = text.data(w);
    // A typed text that replaces the selection is one compound action
    // with the delete, as `tk::TextInsert` makes it.
    var compound = insideSel(w, insertPos(w));
    if (compound) {
        separator(w);
        d.compound = true;
        _ = deleteSel(w);
    } else if (spell.isSeparator(s) and autocorrect(w)) {
        compound = true;
    }
    defer if (compound) {
        d.compound = false;
        separator(w);
    };
    const p = insertPos(w);
    _ = try text.insertText(w, if (p.line >= d.buf.lineCount()) d.buf.last() else p, s);
    text.repaintView(w);
    textview.see(w, insertPos(w));
}

/// The state of a press and its drag: a double click selects by words,
/// and a triple click by lines. `moved`: the pointer went to another gap
/// or 3 pixels to the side, so a drag by characters selects.
var drag: struct {
    widget: ?*Widget = null,
    mode: enum { char, word, line } = .char,
    moved: bool = false,
    x: i64 = 0,
} = .{};

/// The gap between two characters that is nearest to a point: the one
/// after the character under the point, for a point on its second half
/// (tk::TextClosestGap). In right-to-left text the second half is left. A
/// point past the end of a line gives the end of the line, where Tk gives
/// the next line for a point in the right half of the free space.
fn gapAt(w: *Widget, x: i64, y: i64) ztcl.Error!Pos {
    const it = w.app.it;
    const p = text.nearestChar(w, x, y);
    const buf = text.data(w).buf;
    if (p.line >= buf.lineCount() or p.ch >= buf.lineChars(p.line)) return p;
    const box = try it.list(try textview.cmdBox(w, it, p, false));
    if (box.len != 4 or y < try it.int(box[1])) return p;
    const half = @divTrunc(try it.int(box[2]), 2);
    const second = x - try it.int(box[0]) >= half;
    if (second == textview.rtlAt(w, p)) return p;
    return buf.forward(p, 1);
}

/// Puts the caret and the anchor at the gap `p` for a click at `x`.
fn pressAt(w: *Widget, p: Pos, x: i64) void {
    const d = text.data(w);
    drag = .{ .widget = w, .x = x };
    setInsert(w, p);
    const right = x - text.content(w).x + @as(i64, @intFromFloat(@round(d.vx.pos))) > textview.xOf(w, p);
    d.buf.setMark(anchor_mark, p, if (right) .right else .left) catch {};
}

/// Selects from the anchor to the gap `p` in the mode of the drag, and
/// puts the caret there (tk::TextSelectTo).
fn selectTo(w: *Widget, p: Pos, x: i64) void {
    const buf = text.data(w).buf;
    const a = anchorPos(w);
    if (!p.eql(a) or @abs(x - drag.x) >= 3) drag.moved = true;
    const mode = if (drag.widget == w) drag.mode else .char;
    switch (mode) {
        .char => if (drag.moved) setSel(w, a, p) else return,
        .word => {
            const on_right = if (buf.getMark(anchor_mark)) |m| m.gravity == .right else true;
            var first = if (on_right) a else buf.backward(a, 1);
            var last = if (on_right) buf.forward(a, 1) else a;
            if (p.lt(first)) first = p else if (last.lt(p)) last = p;
            // The empty lines at an end are one word, as in Tk.
            var lo = buf.wordSegment(first)[0];
            var hi = buf.wordSegment(buf.backward(last, 1))[1];
            if (first.ch == buf.lineChars(@min(first.line, buf.lineCount() - 1))) {
                while (lo.ch == 0 and lo.line > buf.first) lo = buf.backward(lo, 1);
            }
            if (hi.ch == 0) while (hi.line < buf.lineCount() and buf.lineChars(hi.line) == 0) {
                hi = buf.forward(hi, 1);
            };
            setSel(w, lo, hi);
        },
        .line => {
            const d = text.data(w);
            const l0 = @min(a.line, p.line);
            const l1 = @min(@max(a.line, p.line), buf.lineCount() - 1);
            setSel(w, .{ .line = l0, .ch = 0 }, lineEnd(d, l1));
        },
    }
    setInsert(w, p);
}

/// The anchor for a click with Shift on the character `p`: the end of the selection
/// that is far from `p` (tk::TextResetAnchor).
fn resetAnchor(w: *Widget, p: Pos) void {
    const r = selRange(w) orelse return;
    const buf = text.data(w).buf;
    if (p.lt(r[0])) return setMark(w, r[1]);
    if (r[1].lt(p)) return setMark(w, r[0]);
    const near_first = if (r[0].line < r[1].line + 2) blk: {
        const total = buf.charsBetween(r[0], r[1]);
        if (total <= 2) return;
        break :blk buf.charsBetween(r[0], p) < total / 2;
    } else p.line - r[0].line < r[1].line - p.line;
    setMark(w, if (near_first) r[1] else r[0]);
}

/// The class of the text, whose bindings are not the ones of the app.
const class_tags = [_][]const u8{"Text"};

const Emacs = enum { b, f, n, p, h, d, k, o, t, @"M-b", @"M-f", @"M-less", @"M-greater", @"M-d", @"M-BackSpace", @"M-Delete" };

/// Runs a key of Emacs with the rules of the bindings of Tk on X11. The
/// keys that delete look at the caret, and leave the selection alone. The
/// edits go through the command of the widget, which an app can wrap.
fn emacs(w: *Widget, key: Emacs) ztcl.Error!void {
    if (@import("appkeys.zig").appHas(w, @tagName(key), &class_tags)) return;
    const how: Move = switch (key) {
        .b => .left,
        .f => .right,
        .n => .down,
        .p => .up,
        .@"M-b" => .wordleft,
        .@"M-f" => .wordright,
        .@"M-less" => .docstart,
        .@"M-greater" => .docend,
        else => return emacsEdit(w, key),
    };
    try doMove(w, how, false);
}

fn emacsEdit(w: *Widget, key: Emacs) ztcl.Error!void {
    if (!normal(w)) return;
    const it = w.app.it;
    const buf = text.data(w).buf;
    const at = insertPos(w);
    if (key == .t) {
        _ = try it.evalTopWords(&.{ .{ .str = "::tk::TextTranspose" }, .{ .str = w.path } });
        return;
    }
    if (key == .o) {
        try viaCommand(w, &.{ .{ .str = "insert" }, .{ .str = "insert" }, .{ .str = "\n" } });
        if (w.live()) try viaCommand(w, &.{ .{ .str = "mark" }, .{ .str = "set" }, .{ .str = "insert" }, .{ .str = "insert-1c" } });
        return;
    }
    const line_end: Pos = .{ .line = at.line, .ch = buf.lineChars(@min(at.line, buf.lineCount() - 1)) };
    const r: [2]Pos = switch (key) {
        .h => .{ buf.prevCluster(at), at },
        .d => .{ at, buf.nextCluster(at) },
        .k => .{ at, if (at.eql(line_end)) buf.forward(at, 1) else line_end },
        .@"M-d" => .{ at, try nextWord(w, false) },
        else => .{ try prevWord(w), at },
    };
    // The last newline stays.
    if (!w.live() or !r[0].lt(r[1]) or r[0].eql(buf.last())) return;
    var b: [2][48]u8 = undefined;
    const a = it.alloc();
    const words = [2][]const u8{ try a.dupe(u8, index.format(&b[0], buf, r[0])), try a.dupe(u8, index.format(&b[1], buf, r[1])) };
    try viaCommand(w, &.{ .{ .str = "delete" }, .{ .str = words[0] }, .{ .str = words[1] } });
    if (key == .h and w.live()) textview.see(w, insertPos(w));
}

/// The start of the line after `line`: the end of a selection of a line
/// with its newline.
fn lineEnd(d: anytype, line: u32) Pos {
    return d.buf.forward(.{ .line = line, .ch = d.buf.lineChars(line) }, 1);
}

fn cmdText(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::text action window ?arg ...?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action \"{s}\"", .{try it.str(argv[1])});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (w.class != &text.class) return Value.empty;
    const d = text.data(w);
    const a = it.alloc();
    const xy: [2]i64 = if (argv.len >= 5) .{
        std.fmt.parseInt(i64, try it.str(argv[3]), 10) catch 0,
        std.fmt.parseInt(i64, try it.str(argv[4]), 10) catch 0,
    } else .{ 0, 0 };
    switch (act) {
        .press => {
            const p = try gapAt(w, xy[0], xy[1]);
            separator(w);
            if (selRange(w) != null) setSel(w, p, p);
            pressAt(w, p, xy[0]);
            _ = try it.eval(try std.fmt.allocPrint(a, "focus {{{s}}}", .{w.path}));
        },
        .drag, .shift => {
            const p = try gapAt(w, xy[0], xy[1]);
            if (act == .shift) {
                resetAnchor(w, text.nearestChar(w, xy[0], xy[1]));
                drag.mode = .char;
            }
            selectTo(w, p, xy[0]);
            textview.see(w, p);
        },
        .double, .triple => {
            const p = try gapAt(w, xy[0], xy[1]);
            if (drag.widget != w) pressAt(w, p, xy[0]);
            drag.mode = if (act == .double) .word else .line;
            selectTo(w, p, xy[0]);
            // The caret goes to the start of the selection, as in Tk.
            if (selRange(w)) |r| setInsert(w, r[0]);
        },
        .emacs => {
            if (argv.len < 4) return it.wrongArgs("::ztk::priv::text emacs window key");
            try emacs(w, std.meta.stringToEnum(Emacs, try it.str(argv[3])) orelse return Value.empty);
        },
        .move => {
            if (argv.len != 5) return it.wrongArgs("::ztk::priv::text move window how select");
            const how = std.meta.stringToEnum(Move, try it.str(argv[3])) orelse return Value.empty;
            try doMove(w, how, std.mem.eql(u8, try it.str(argv[4]), "1"));
        },
        .insert => {
            if (argv.len != 4) return it.wrongArgs("::ztk::priv::text insert window chars");
            try insertTyped(w, try it.str(argv[3]));
        },
        .backspace, .delete => if (normal(w)) {
            if (widget.commandWrapped(w)) {
                if (insideSel(w, insertPos(w))) {
                    try viaCommand(w, &.{ .{ .str = "delete" }, .{ .str = "sel.first" }, .{ .str = "sel.last" } });
                } else if (act == .backspace) {
                    try viaCommand(w, &.{ .{ .str = "delete" }, .{ .str = "insert-1graphemes" }, .{ .str = "insert" } });
                } else try viaCommand(w, &.{ .{ .str = "delete" }, .{ .str = "insert" }, .{ .str = "insert+1graphemes" } });
                if (w.alive()) textview.see(w, insertPos(w));
                return Value.empty;
            }
            if (insideSel(w, insertPos(w)) and deleteSel(w)) {} else {
                const p = insertPos(w);
                if (act == .backspace) {
                    if (p.line != 0 or p.ch != 0) text.deleteText(w, d.buf.prevCluster(p), p);
                } else if (!p.eql(d.buf.last())) text.deleteText(w, p, d.buf.nextCluster(p));
            }
            textview.see(w, insertPos(w));
        },
        .copy, .cut => if (selRange(w)) |r| {
            var out: std.ArrayList(u8) = .empty;
            try d.buf.get(r[0], r[1], &out, a);
            clipboard.setText(app, out.items) catch return error.OutOfMemory;
            // A cut is one undo step of its own.
            if (act == .cut and normal(w)) {
                separator(w);
                _ = deleteSel(w);
                separator(w);
            }
        },
        .paste => if (normal(w)) {
            const s = (clipboard.read(app, a, "STRING") catch return error.OutOfMemory) orelse return Value.empty;
            separator(w);
            // The paste of Tk on a windowing system other than x11 replaces the selection.
            _ = deleteSel(w);
            try insertTyped(w, s);
            separator(w);
        },
        .clear => if (normal(w)) {
            separator(w);
            _ = deleteSel(w);
            separator(w);
        },
        .selectall => {
            setSel(w, d.buf.start(), d.buf.end());
        },
        .selectnone => {
            setSel(w, .{}, .{});
            // The next typed text does not join the edit before.
            separator(w);
        },
        // A disabled text keeps its characters, and the actions still go
        // to the other stack, as in Tk (ztk#2524).
        .undo, .redo => {
            const v = options.get(w, "-undo").value;
            if (v == .boolean and v.boolean) try text.undoKey(w, act == .redo);
        },
        .separator => separator(w),
        .focusin => restartCaret(w),
        .focusout => {
            cancelTimer(w);
            text.repaintView(w);
        },
    }
    if (act != .focusout and w.alive()) restartCaret(w);
    return Value.empty;
}

// ---- The caret timer ----

fn cancelTimer(w: *Widget) void {
    const d = text.data(w);
    if (d.timer) |id| _ = w.app.loop.cancel(id);
    d.timer = null;
}

fn timeOption(w: *const Widget, comptime name: []const u8, default: i64) i64 {
    const v = options.get(w, name).value;
    return if (v == .int) v.int else default;
}

fn blink(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = text.data(w);
    d.timer = null;
    if (!w.state.focus or !normal(w)) return;
    d.caret_on = !d.caret_on;
    text.repaintView(w);
    // The next blink counts from the time that this one was due.
    armTimer(w, d.due_us);
}

fn armTimer(w: *Widget, from_us: ?i64) void {
    cancelTimer(w);
    const d = text.data(w);
    if (!w.alive() or !w.state.focus or !normal(w)) return;
    const off = timeOption(w, "-insertofftime", 300);
    if (off <= 0) return;
    const interval = (if (d.caret_on) timeOption(w, "-insertontime", 600) else off) *| 1000;
    const clock = w.app.loop.clock;
    const now = clock.now(clock.ctx);
    d.due_us = (from_us orelse now) +| interval;
    d.timer = w.app.loop.addNativeWeak(@max(d.due_us -| now, 0), blink, w) catch null;
}

/// Shows the caret and starts the on time again.
pub fn restartCaret(w: *Widget) void {
    text.data(w).caret_on = true;
    armTimer(w, null);
    text.repaintView(w);
}

pub fn teardown(w: *Widget) void {
    cancelTimer(w);
    if (drag.widget == w) drag = .{};
    if (goal_widget == w) goal_widget = null;
}

const bindings =
    \\bind Text <Button-1> {::ztk::priv::text press %W %x %y}
    \\bind Text <B1-Motion> {::ztk::priv::text drag %W %x %y}
    \\bind Text <Shift-Button-1> {::ztk::priv::text shift %W %x %y}
    \\bind Text <Double-Button-1> {::ztk::priv::text double %W %x %y}
    \\bind Text <Triple-Button-1> {::ztk::priv::text triple %W %x %y}
    \\bind Text <MouseWheel> {%W yview scroll [expr {-%D / 40.0}] units}
    \\bind Text <TouchpadScroll> {lassign [tk::PreciseScrollDeltas %D] dx dy; if {$dx != 0} {%W xview scroll [expr {-$dx}] pixels}; if {$dy != 0} {%W yview scroll [expr {-$dy}] pixels}}
    \\bind Text <Shift-MouseWheel> {%W xview scroll [expr {-%D / 30.0}] units}
    \\bind Text <Key-Left> {::ztk::priv::text move %W left 0}
    \\bind Text <Key-Right> {::ztk::priv::text move %W right 0}
    \\bind Text <Key-Up> {::ztk::priv::text move %W up 0}
    \\bind Text <Key-Down> {::ztk::priv::text move %W down 0}
    \\bind Text <Shift-Key-Left> {::ztk::priv::text move %W left 1}
    \\bind Text <Shift-Key-Right> {::ztk::priv::text move %W right 1}
    \\bind Text <Shift-Key-Up> {::ztk::priv::text move %W up 1}
    \\bind Text <Shift-Key-Down> {::ztk::priv::text move %W down 1}
    \\bind Text <Control-Key-Left> {::ztk::priv::text move %W wordleft 0}
    \\bind Text <Control-Key-Right> {::ztk::priv::text move %W wordright 0}
    \\bind Text <Control-Shift-Key-Left> {::ztk::priv::text move %W wordleft 1}
    \\bind Text <Control-Shift-Key-Right> {::ztk::priv::text move %W wordright 1}
    \\bind Text <Key-Home> {::ztk::priv::text move %W home 0}
    \\bind Text <Key-End> {::ztk::priv::text move %W end 0}
    \\bind Text <Shift-Key-Home> {::ztk::priv::text move %W home 1}
    \\bind Text <Shift-Key-End> {::ztk::priv::text move %W end 1}
    \\bind Text <Control-Key-Home> {::ztk::priv::text move %W docstart 0}
    \\bind Text <Control-Key-End> {::ztk::priv::text move %W docend 0}
    \\bind Text <Control-Shift-Key-Home> {::ztk::priv::text move %W docstart 1}
    \\bind Text <Control-Shift-Key-End> {::ztk::priv::text move %W docend 1}
    \\bind Text <Key-Prior> {::ztk::priv::text move %W pageup 0}
    \\bind Text <Key-Next> {::ztk::priv::text move %W pagedown 0}
    \\bind Text <Shift-Key-Prior> {::ztk::priv::text move %W pageup 1}
    \\bind Text <Shift-Key-Next> {::ztk::priv::text move %W pagedown 1}
    \\bind Text <Control-Key-Prior> {%W xview scroll -1 page}
    \\bind Text <Control-Key-Next> {%W xview scroll 1 page}
    \\bind Text <Control-Key-Up> {::ztk::priv::text move %W paraup 0}
    \\bind Text <Control-Key-Down> {::ztk::priv::text move %W paradown 0}
    \\bind Text <Control-Shift-Key-Up> {::ztk::priv::text move %W paraup 1}
    \\bind Text <Control-Shift-Key-Down> {::ztk::priv::text move %W paradown 1}
    \\bind Text <Key-BackSpace> {::ztk::priv::text backspace %W}
    \\bind Text <Key-Delete> {::ztk::priv::text delete %W}
    \\bind Text <Key-Return> {::ztk::priv::text insert %W \n; ::ztk::priv::text separator %W}
    \\bind Text <Key-Tab> {::ztk::priv::text insert %W \t; break}
    \\bind Text <Shift-Key-Tab> {# no edit}
    \\bind Text <Control-Key-Tab> {focus [tk_focusNext %W]}
    \\bind Text <Control-Shift-Key-Tab> {focus [tk_focusPrev %W]}
    \\bind Text <Control-Key-x> {event generate %W <<Cut>>}
    \\bind Text <Control-Key-c> {event generate %W <<Copy>>}
    \\bind Text <Control-Key-v> {event generate %W <<Paste>>}
    \\bind Text <Control-Key-z> {event generate %W <<Undo>>}
    \\bind Text <Control-Key-Z> {event generate %W <<Redo>>}
    \\bind Text <Control-Key-y> {event generate %W <<Redo>>}
    \\bind Text <Control-Key-a> {::ztk::priv::text move %W home 0}
    \\bind Text <Control-Key-e> {::ztk::priv::text move %W end 0}
    \\bind Text <Control-Key-slash> {event generate %W <<SelectAll>>}
    \\bind Text <Control-Key-backslash> {event generate %W <<SelectNone>>}
    \\bind Text <<PrevChar>> {::ztk::priv::text move %W left 0}
    \\bind Text <<NextChar>> {::ztk::priv::text move %W right 0}
    \\bind Text <<SelectPrevChar>> {::ztk::priv::text move %W left 1}
    \\bind Text <<SelectNextChar>> {::ztk::priv::text move %W right 1}
    \\bind Text <<PrevWord>> {::ztk::priv::text move %W wordleft 0}
    \\bind Text <<NextWord>> {::ztk::priv::text move %W wordright 0}
    \\bind Text <<SelectPrevWord>> {::ztk::priv::text move %W wordleft 1}
    \\bind Text <<SelectNextWord>> {::ztk::priv::text move %W wordright 1}
    \\bind Text <<PrevLine>> {::ztk::priv::text move %W up 0}
    \\bind Text <<NextLine>> {::ztk::priv::text move %W down 0}
    \\bind Text <<SelectPrevLine>> {::ztk::priv::text move %W up 1}
    \\bind Text <<SelectNextLine>> {::ztk::priv::text move %W down 1}
    \\bind Text <<LineStart>> {::ztk::priv::text move %W home 0}
    \\bind Text <<LineEnd>> {::ztk::priv::text move %W end 0}
    \\bind Text <<SelectLineStart>> {::ztk::priv::text move %W home 1}
    \\bind Text <<SelectLineEnd>> {::ztk::priv::text move %W end 1}
    \\bind Text <<PrevPara>> {::ztk::priv::text move %W paraup 0}
    \\bind Text <<NextPara>> {::ztk::priv::text move %W paradown 0}
    \\bind Text <<SelectPrevPara>> {::ztk::priv::text move %W paraup 1}
    \\bind Text <<SelectNextPara>> {::ztk::priv::text move %W paradown 1}
    \\bind Text <<PasteSelection>> {::tk::TextPasteSelection %W %x %y}
    \\bind Text <<Cut>> {::ztk::priv::text cut %W}
    \\bind Text <<Copy>> {::ztk::priv::text copy %W}
    \\bind Text <<Paste>> {::ztk::priv::text paste %W}
    \\bind Text <<Clear>> {::ztk::priv::text clear %W}
    \\bind Text <<SelectAll>> {::ztk::priv::text selectall %W}
    \\bind Text <<SelectNone>> {::ztk::priv::text selectnone %W}
    \\bind Text <<Undo>> {::ztk::priv::text undo %W}
    \\bind Text <<Redo>> {::ztk::priv::text redo %W}
    \\bind Text <Key> {::ztk::priv::text insert %W %A}
    \\bind Text <Control-Key> {# no edit}
    \\bind Text <Alt-Key> {# no edit}
    \\bind Text <Key-Escape> {# no edit}
    \\bind Text <FocusIn> {::ztk::priv::text focusin %W}
    \\bind Text <FocusOut> {::ztk::priv::text focusout %W}
;

/// The keys of the text system of Cocoa, for the macOS look (ztk#1075):
/// Command is Mod1 and Option is Mod2. Command with Left and Right goes to
/// an end of the line, with Up and Down to an end of the text, Option with
/// an arrow by a word, and the keys of Emacs. A delete with Option or
/// Command selects from the insert cursor to the word or the line start
/// first, and a selection that is there goes alone. Control-k deletes to the end of the line, or
/// the newline at the end.
const mac_bindings =
    \\bind Text <Command-Key-x> {event generate %W <<Cut>>}
    \\bind Text <Command-Key-c> {event generate %W <<Copy>>}
    \\bind Text <Command-Key-v> {event generate %W <<Paste>>}
    \\bind Text <Command-Key-z> {event generate %W <<Undo>>}
    \\bind Text <Command-Key-Z> {event generate %W <<Redo>>}
    \\bind Text <Command-Key-a> {event generate %W <<SelectAll>>}
    \\bind Text <Command-Key-Left> {::ztk::priv::text move %W home 0}
    \\bind Text <Command-Key-Right> {::ztk::priv::text move %W end 0}
    \\bind Text <Command-Key-Up> {::ztk::priv::text move %W docstart 0}
    \\bind Text <Command-Key-Down> {::ztk::priv::text move %W docend 0}
    \\bind Text <Command-Shift-Key-Left> {::ztk::priv::text move %W home 1}
    \\bind Text <Command-Shift-Key-Right> {::ztk::priv::text move %W end 1}
    \\bind Text <Command-Shift-Key-Up> {::ztk::priv::text move %W docstart 1}
    \\bind Text <Command-Shift-Key-Down> {::ztk::priv::text move %W docend 1}
    \\bind Text <Option-Key-Left> {::ztk::priv::text move %W wordleft 0}
    \\bind Text <Option-Key-Right> {::ztk::priv::text move %W wordright 0}
    \\bind Text <Option-Shift-Key-Left> {::ztk::priv::text move %W wordleft 1}
    \\bind Text <Option-Shift-Key-Right> {::ztk::priv::text move %W wordright 1}
    \\bind Text <Option-Key-BackSpace> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordleft 1}; ::ztk::priv::text backspace %W}
    \\bind Text <Command-Key-BackSpace> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W home 1}; ::ztk::priv::text backspace %W}
    \\bind Text <Option-Key-Delete> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordright 1}; ::ztk::priv::text delete %W}
    \\bind Text <Control-Key-f> {::ztk::priv::text move %W right 0}
    \\bind Text <Control-Key-b> {::ztk::priv::text move %W left 0}
    \\bind Text <Control-Key-n> {::ztk::priv::text move %W down 0}
    \\bind Text <Control-Key-p> {::ztk::priv::text move %W up 0}
    \\bind Text <Control-Key-d> {::ztk::priv::text delete %W}
    \\bind Text <Control-Key-h> {::ztk::priv::text backspace %W}
    \\bind Text <Control-Key-k> {if {[%W tag ranges sel] eq "" && [%W compare insert != {insert lineend}]} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W end 1}; ::ztk::priv::text delete %W}
;

/// The keys of a text box of Windows, for the Windows look (ztk#1080):
/// Control-a selects all, Control-BackSpace and Control-Delete delete a
/// word, and the keys of the clipboard with Insert and Delete. A delete
/// of a word selects from the insert cursor to the word first, and a
/// selection that is there goes alone.
const win_bindings =
    \\bind Text <Control-Key-a> {event generate %W <<SelectAll>>}
    \\bind Text <Control-Key-BackSpace> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordleft 1}; ::ztk::priv::text backspace %W}
    \\bind Text <Control-Key-Delete> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordright 1}; ::ztk::priv::text delete %W}
    \\bind Text <Shift-Key-Delete> {event generate %W <<Cut>>}
    \\bind Text <Control-Key-Insert> {event generate %W <<Copy>>}
    \\bind Text <Shift-Key-Insert> {event generate %W <<Paste>>}
;

/// The keys of Tk on X11, for Linux (ztk#2524): the clipboard keys with
/// Insert and Delete, Insert for the PRIMARY selection, and the keys of
/// Emacs, which the app can have for itself (`appkeys.zig`).
const linux_bindings =
    \\bind Text <Shift-Key-Delete> {event generate %W <<Cut>>}
    \\bind Text <Control-Key-Insert> {event generate %W <<Copy>>}
    \\bind Text <Shift-Key-Insert> {event generate %W <<Paste>>}
    \\bind Text <Key-Insert> {catch {::ztk::priv::text insert %W [::tk::GetSelection %W PRIMARY]}}
    \\bind Text <Control-Key-b> {::ztk::priv::text emacs %W b}
    \\bind Text <Control-Key-f> {::ztk::priv::text emacs %W f}
    \\bind Text <Control-Key-n> {::ztk::priv::text emacs %W n}
    \\bind Text <Control-Key-p> {::ztk::priv::text emacs %W p}
    \\bind Text <Control-Key-h> {::ztk::priv::text emacs %W h}
    \\bind Text <Control-Key-d> {::ztk::priv::text emacs %W d}
    \\bind Text <Control-Key-k> {::ztk::priv::text emacs %W k}
    \\bind Text <Control-Key-o> {::ztk::priv::text emacs %W o}
    \\bind Text <Control-Key-t> {::ztk::priv::text emacs %W t}
    \\bind Text <Meta-Key-b> {::ztk::priv::text emacs %W M-b}
    \\bind Text <Meta-Key-f> {::ztk::priv::text emacs %W M-f}
    \\bind Text <Meta-Key-less> {::ztk::priv::text emacs %W M-less}
    \\bind Text <Meta-Key-greater> {::ztk::priv::text emacs %W M-greater}
    \\bind Text <Meta-Key-d> {::ztk::priv::text emacs %W M-d}
    \\bind Text <Meta-Key-BackSpace> {::ztk::priv::text emacs %W M-BackSpace}
    \\bind Text <Meta-Key-Delete> {::ztk::priv::text emacs %W M-Delete}
;

pub fn register(app: *App) !void {
    try app.it.register("ztk::priv::text", cmdText);
    _ = try app.it.eval(bindings);
    const look = app.platform.nativeLook() orelse "";
    const linux = comptime std.mem.eql(u8, @import("../wm.zig").osName(), "linux");
    if (std.mem.eql(u8, look, "macos") or app.host_mac) {
        _ = try app.it.eval(mac_bindings);
    } else if (std.mem.eql(u8, look, "windows")) {
        _ = try app.it.eval(win_bindings);
    } else if (linux) _ = try app.it.eval(linux_bindings);
}
