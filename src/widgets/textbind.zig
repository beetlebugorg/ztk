//! The class bindings of `Text`, the caret blink, and the input method.
//!
//! The bindings call `::ztk::priv::text action window ?args?`. Each
//! action follows the bindings of `text.tcl` of Tk 8.6 as the manual
//! page `text.n` gives them: a click puts the mark `insert` at the
//! place between two characters that is nearest to the pointer and sets the mark `tk::anchor1`, a drag
//! and a click with Shift select from the anchor, a double click selects
//! a word segment of UAX #29, and a triple click selects a line. After a
//! double or a triple click, a drag selects whole words or lines from the
//! anchor, which is a mark: an edit during the press moves it.
//! Backspace and Delete remove one grapheme cluster. The arrow keys move by
//! grapheme clusters (UAX #29) and by display lines, Home and End go to the ends of the
//! display line, and Control with Up and Down goes by paragraphs. Prior and
//! Next scroll by a page, and the caret keeps its place in the window, as
//! in Tk: in a text that fits in its window it does not move. Shift
//! with a move selects from the anchor. A typed character replaces the
//! selection when the mark `insert` is in it.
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
const text = @import("text.zig");
const textview = @import("textview.zig");
const textwords = @import("textwords.zig");
const index = @import("../text_widget/index.zig");
const spell = @import("../spell.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

const anchor_mark = "tk::anchor1";

const Action = enum { press, drag, shift, control, double, triple, word, line, move, moveto, insert, backspace, delete, copy, cut, paste, clear, selectall, selectnone, undo, redo, focusin, focusout, separator, wordindex };

const Move = enum { left, right, up, down, home, end, wordleft, wordright, docstart, docend };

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

/// Queues `<<Selection>>` for a change of the selection. As in Tk, the
/// event of `w` comes before the event of the text that loses PRIMARY.
pub fn selectionChanged(w: *Widget) void {
    selectionEvent(w);
    exportSel(w);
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
    if (v == .boolean and v.boolean) text.data(w).undo.separator(w.app.gpa) catch {};
}

/// Sets the anchor of the selection. A null `gravity` keeps the one that
/// the last click gave it.
fn setAnchor(w: *Widget, p: Pos, gravity: ?buffer.Gravity) void {
    text.data(w).buf.setMark(anchor_mark, p, gravity) catch {};
}

/// The goal x of Up and Down: it stays while the keys repeat, so while
/// the insert cursor is at the place of the last one.
var goal_widget: ?*Widget = null;
var goal_x: i32 = 0;
var goal_pos: Pos = .{};

fn moved(w: *Widget, p: Pos, select: bool) void {
    if (select) {
        // With no selection, it starts at the insert cursor (TextKeySelect).
        const anchor = text.data(w).buf.getMark(anchor_mark);
        const from = if (selTag(w).ranges.items.len > 0 and anchor != null) anchor.?.pos else insertPos(w);
        setAnchor(w, from, null);
        setSel(w, from, p);
    } else if (selTag(w).ranges.items.len > 0) setSel(w, p, p);
    setInsert(w, p);
    textview.see(w, insertPos(w));
}

fn doMove(w: *Widget, how: Move, select: bool) void {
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
        .right => blk: {
            const q = buf.nextCluster(p);
            // A selection takes the last newline too, as in Tk.
            break :blk if (q.line >= buf.lineCount() and !select) buf.last() else q;
        },
        .home => textview.displayEdge(w, p, false),
        .end => textview.displayEdge(w, p, true),
        .wordleft => textwords.left(w, p) catch p,
        .wordright => textwords.right(w, p, select) catch p,
        .docstart => .{},
        .docend => buf.last(),
        .up, .down => blk: {
            if (goal_widget != w or !goal_pos.eql(p)) {
                goal_widget = w;
                goal_x = textview.xOf(w, p);
            }
            const n: i32 = if (how == .up) -1 else 1;
            var np = textview.moveLines(w, p, n, goal_x);
            // A move up from the first display line goes to its start, and a
            // move down from the last one to its end, as
            // tk::TextUpDownLine does (textMark-6.6, in a peer with
            // -endline). The next move keeps the column of that place, and
            // of the end of the text.
            if (std.meta.eql(textview.displayEdge(w, np, false), textview.displayEdge(w, p, false))) {
                np = textview.displayEdge(w, p, n > 0);
                goal_x = textview.xOf(w, np);
            } else if (np.eql(buf.last())) goal_x = textview.xOf(w, np);
            // From the left edge of the last line, the move goes past its
            // newline: a selection takes it, and the cursor stays before it.
            goal_pos = if (np.line >= buf.lineCount()) buf.last() else np;
            break :blk np;
        },
    };
    separator(w);
    moved(w, np, select);
}

fn deleteSel(w: *Widget) bool {
    const r = selRange(w) orelse return false;
    text.deleteText(w, r[0], r[1]);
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

/// The state of a click and its drag, as `Priv(selectMode)`,
/// `Priv(mouseMoved)`, and `Priv(pressX)` of text.tcl.
var drag: struct {
    mode: enum { char, word, line } = .char,
    moved: bool = false,
    press_x: i64 = 0,
} = .{};

fn blank(buf: *const buffer.Buffer, p: Pos) bool {
    if (p.line >= buf.lineCount()) return true;
    return switch (buf.charAt(p)) {
        ' ', '\t', '\n' => true,
        else => false,
    };
}

/// The start (`end` false) or the end of the word at `p`: a word segment of
/// UAX #29, or a run of spaces, tabs, and newlines, which goes over the
/// ends of lines, as in Tk.
fn wordEdge(buf: *const buffer.Buffer, p0: Pos, end: bool) Pos {
    var p = buf.clamp(p0);
    if (!blank(buf, p)) return buf.wordSegment(p)[@intFromBool(end)];
    if (end) {
        while (p.lt(buf.end()) and blank(buf, p)) p = buf.forward(p, 1);
    } else while (buf.start().lt(p)) {
        const q = buf.backward(p, 1);
        if (!blank(buf, q)) break;
        p = q;
    }
    return p;
}

/// Selects from the anchor to a point, by characters, words, or lines, and
/// puts the insert cursor at the point (TextSelectTo of text.tcl).
fn selectTo(w: *Widget, x: i64, y: i64) void {
    const buf = text.data(w).buf;
    const cur = textview.closestGap(w, x, y, true).pos;
    if (buf.getMark(anchor_mark) == null) setAnchor(w, cur, null);
    const mark = buf.getMark(anchor_mark).?;
    const anchor = mark.pos;
    if (!cur.eql(anchor) or @abs(drag.press_x - x) >= 3) drag.moved = true;
    switch (drag.mode) {
        .char => {
            if (!drag.moved) return;
            setSel(w, anchor, cur);
        },
        .word => {
            // The character of the click is at the right or at the left of
            // the anchor, which is between two characters.
            var first = if (mark.gravity == .right) anchor else buf.backward(anchor, 1);
            var last = if (mark.gravity == .right) buf.forward(anchor, 1) else anchor;
            if (cur.lt(first)) first = cur else if (last.lt(cur)) last = cur;
            setSel(w, wordEdge(buf, first, false), wordEdge(buf, buf.backward(last, 1), true));
        },
        .line => {
            var first: Pos = .{ .line = anchor.line, .ch = 0 };
            var last = lineEnd(buf, anchor.line);
            if (cur.lt(first)) first = .{ .line = cur.line, .ch = 0 } else if (last.lt(cur)) last = lineEnd(buf, cur.line);
            setSel(w, first, buf.forward(last, 1));
        },
    }
    setInsert(w, cur);
}

/// The end of a line, before its newline.
fn lineEnd(buf: *const buffer.Buffer, line: u32) Pos {
    if (line >= buf.lineCount()) return buf.end();
    return .{ .line = line, .ch = buf.lineChars(line) };
}

/// Puts the anchor at the end of the selection that is far from `p`, for a
/// click with Shift (TextResetAnchor of text.tcl).
fn resetAnchor(w: *Widget, p: Pos) void {
    const r = selRange(w) orelse return;
    const buf = text.data(w).buf;
    const far_end = if (p.lt(r[0])) true else if (r[1].lt(p)) false else if (r[0].line < r[1].line + 2) blk: {
        const total = buf.charsBetween(r[0], r[1]);
        if (total <= 2) return;
        break :blk buf.charsBetween(r[0], p) < total / 2;
    } else p.line - r[0].line < r[1].line - p.line;
    setAnchor(w, if (far_end) r[1] else r[0], null);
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
            const gap = textview.closestGap(w, xy[0], xy[1], false);
            const p = gap.pos;
            drag = .{ .press_x = xy[0] };
            separator(w);
            if (selTag(w).ranges.items.len > 0) setSel(w, p, p);
            setAnchor(w, p, if (gap.after) .left else .right);
            setInsert(w, p);
            _ = try it.eval(try std.fmt.allocPrint(a, "focus {{{s}}}", .{w.path}));
        },
        .drag => {
            selectTo(w, xy[0], xy[1]);
            textview.see(w, insertPos(w));
        },
        .shift => {
            resetAnchor(w, text.nearestChar(w, xy[0], xy[1]));
            drag.mode = .char;
            selectTo(w, xy[0], xy[1]);
            textview.see(w, insertPos(w));
        },
        // Control moves the insert cursor and keeps the selection.
        .control => {
            setInsert(w, text.nearestChar(w, xy[0], xy[1]));
            separator(w);
        },
        .double, .triple, .word, .line => {
            drag.mode = if (act == .double or act == .word) .word else .line;
            selectTo(w, xy[0], xy[1]);
            // The insert cursor goes to the start of the selection, but not
            // after a click with Shift, as in Tk.
            if (act == .double or act == .triple) if (selRange(w)) |r| setInsert(w, r[0]);
        },
        .move => {
            if (argv.len != 5) return it.wrongArgs("::ztk::priv::text move window how select");
            const how = std.meta.stringToEnum(Move, try it.str(argv[3])) orelse return Value.empty;
            doMove(w, how, std.mem.eql(u8, try it.str(argv[4]), "1"));
        },
        // A move to an index that a proc of ::tk gives.
        .moveto => {
            if (argv.len != 5) return it.wrongArgs("::ztk::priv::text moveto window index select");
            goal_widget = null;
            const p = try text.getIndex(w, it, argv[3]);
            const select = std.mem.eql(u8, try it.str(argv[4]), "1");
            if (!select) separator(w);
            moved(w, if (p.line >= d.buf.lineCount()) d.buf.last() else p, select);
        },
        .insert => {
            if (argv.len != 4) return it.wrongArgs("::ztk::priv::text insert window chars");
            try insertTyped(w, try it.str(argv[3]));
        },
        .backspace, .delete => if (normal(w)) {
            // Delete at the end keeps the last newline, as in Tk.
            if (act == .delete and !insideSel(w, insertPos(w)) and d.buf.nextCluster(insertPos(w)).line >= d.buf.lineCount()) return Value.empty;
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
                } else text.deleteText(w, p, d.buf.nextCluster(p));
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
        // On a disabled text the steps go to the other stack and the text
        // stays, as in Tk.
        .undo, .redo => {
            const v = options.get(w, "-undo").value;
            if (v == .boolean and v.boolean and try text.undoStep(w, act == .redo)) {
                // The marks of the ranges go, or the next `edit undo` gives
                // them again.
                if (it.tcl9() and w.live()) _ = try text.undoRanges(w);
            }
        },
        .separator => separator(w),
        // The stop of a word key, for a delete to it.
        .wordindex => {
            if (argv.len != 4) return it.wrongArgs("::ztk::priv::text wordindex window left|right");
            const p = insertPos(w);
            const q = if (std.mem.eql(u8, try it.str(argv[3]), "left")) try textwords.left(w, p) else try textwords.nextWord(w, p) orelse
                // With no word there, Tk gives `end`, and a delete to it takes
                // the end of the line before too.
                return .{ .str = "end" };
            var buf: [48]u8 = undefined;
            return .{ .str = try a.dupe(u8, index.format(&buf, d.buf, q)) };
        },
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
    if (goal_widget == w) goal_widget = null;
}

const bindings =
    \\bind Text <Button-1> {::ztk::priv::text press %W %x %y}
    \\bind Text <B1-Motion> {::ztk::priv::text drag %W %x %y}
    \\bind Text <Shift-Button-1> {::ztk::priv::text shift %W %x %y}
    \\bind Text <Double-Button-1> {::ztk::priv::text double %W %x %y}
    \\bind Text <Triple-Button-1> {::ztk::priv::text triple %W %x %y}
    \\bind Text <Double-Shift-Button-1> {::ztk::priv::text word %W %x %y}
    \\bind Text <Triple-Shift-Button-1> {::ztk::priv::text line %W %x %y}
    \\bind Text <Control-Button-1> {::ztk::priv::text control %W %x %y}
    \\bind Text <Double-Control-Button-1> {# no word}
    \\bind Text <Control-B1-Motion> {# no drag}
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
    \\bind Text <Control-Key-Up> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 0}
    \\bind Text <Control-Key-Down> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 0}
    \\bind Text <Control-Shift-Key-Up> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 1}
    \\bind Text <Control-Shift-Key-Down> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 1}
    \\bind Text <Key-Prior> {::ztk::priv::text moveto %W [::tk::TextScrollPages %W -1] 0}
    \\bind Text <Key-Next> {::ztk::priv::text moveto %W [::tk::TextScrollPages %W 1] 0}
    \\bind Text <Shift-Key-Prior> {::ztk::priv::text moveto %W [::tk::TextScrollPages %W -1] 1}
    \\bind Text <Shift-Key-Next> {::ztk::priv::text moveto %W [::tk::TextScrollPages %W 1] 1}
    \\bind Text <Control-Key-Prior> {%W xview scroll -1 pages}
    \\bind Text <Control-Key-Next> {%W xview scroll 1 pages}
    \\bind Text <Key-BackSpace> {::ztk::priv::text backspace %W}
    \\bind Text <Key-Delete> {::ztk::priv::text delete %W}
    \\bind Text <Key-Return> {::ztk::priv::text insert %W \n; ::ztk::priv::text separator %W}
    \\bind Text <Key-Tab> {::ztk::priv::text insert %W \t; break}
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
    \\bind Text <<PrevPara>> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 0}
    \\bind Text <<NextPara>> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 0}
    \\bind Text <<SelectPrevPara>> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 1}
    \\bind Text <<SelectNextPara>> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 1}
    \\bind Text <<LineStart>> {::ztk::priv::text move %W home 0}
    \\bind Text <<LineEnd>> {::ztk::priv::text move %W end 0}
    \\bind Text <<SelectLineStart>> {::ztk::priv::text move %W home 1}
    \\bind Text <<SelectLineEnd>> {::ztk::priv::text move %W end 1}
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

/// The keys with Meta that a text of Tk has on X11 (ztk#2522), for Linux.
const linux_bindings =
    \\bind Text <Meta-Key-b> {::ztk::priv::text move %W wordleft 0}
    \\bind Text <Meta-Key-f> {::ztk::priv::text move %W wordright 0}
    \\bind Text <Meta-Key-less> {::ztk::priv::text move %W docstart 0}
    \\bind Text <Meta-Key-greater> {::ztk::priv::text move %W docend 0}
    \\bind Text <Meta-Key-d> {if {[%W compare end != insert+1c]} {%W delete insert [::ztk::priv::text wordindex %W right]}}
    \\bind Text <Meta-Key-BackSpace> {%W delete [::ztk::priv::text wordindex %W left] insert}
    \\bind Text <Meta-Key-Delete> {%W delete [::ztk::priv::text wordindex %W left] insert}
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
    \\bind Text <Option-Key-Up> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 0}
    \\bind Text <Option-Key-Down> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 0}
    \\bind Text <Option-Shift-Key-Up> {::ztk::priv::text moveto %W [::tk::TextPrevPara %W insert] 1}
    \\bind Text <Option-Shift-Key-Down> {::ztk::priv::text moveto %W [::tk::TextNextPara %W insert] 1}
    \\bind Text <Control-Key-Up> {::ztk::priv::text move %W up 0}
    \\bind Text <Control-Key-Down> {::ztk::priv::text move %W down 0}
    \\bind Text <Control-Shift-Key-Up> {::ztk::priv::text move %W up 1}
    \\bind Text <Control-Shift-Key-Down> {::ztk::priv::text move %W down 1}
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
/// word. A delete
/// of a word selects from the insert cursor to the word first, and a
/// selection that is there goes alone.
const win_bindings =
    \\bind Text <Control-Key-a> {event generate %W <<SelectAll>>}
    \\bind Text <Control-Key-BackSpace> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordleft 1}; ::ztk::priv::text backspace %W}
    \\bind Text <Control-Key-Delete> {if {[%W tag ranges sel] eq ""} {%W mark set tk::anchor1 insert; ::ztk::priv::text move %W wordright 1}; ::ztk::priv::text delete %W}
;

/// The keys of the clipboard with Insert and Delete, on Linux and Windows
/// (`event add <<Cut>>` of tk.tcl). With no selection, Shift-Delete does
/// nothing.
const pc_bindings =
    \\bind Text <Shift-Key-Delete> {event generate %W <<Cut>>}
    \\bind Text <Control-Key-Insert> {event generate %W <<Copy>>}
    \\bind Text <Shift-Key-Insert> {event generate %W <<Paste>>}
;

pub fn register(app: *App) !void {
    try app.it.register("ztk::priv::text", cmdText);
    _ = try app.it.eval(bindings);
    const look = app.platform.nativeLook() orelse "";
    const mac = std.mem.eql(u8, look, "macos") or app.host_mac;
    const windows = std.mem.eql(u8, look, "windows");
    if (mac) _ = try app.it.eval(mac_bindings);
    if (!mac or windows) _ = try app.it.eval(pc_bindings);
    if (windows) _ = try app.it.eval(win_bindings);
    if (comptime std.mem.eql(u8, @import("../wm.zig").osName(), "linux")) {
        if (!mac and !windows) _ = try app.it.eval(linux_bindings);
    }
}
