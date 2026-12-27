//! The class `text`: lines of text with marks. The buffer and the marks
//! are in `src/text_widget/buffer.zig`, and the index forms of `text.n`
//! are in `src/text_widget/index.zig`.
//!
//! This file has the options of `wish` 8.6.16 and the subcommands for
//! the buffer: `compare`, `count`, `delete`, `get`, `index`, `insert`,
//! `mark`, and `replace`. An insert at `end` goes before the last
//! newline, and a delete keeps the last newline: a range to `end` ends
//! at the last newline and starts one character earlier when it starts
//! a line, as `text.n` gives.
//!
//! The peers of `peer create` share a `Shared`: the buffer, the undo
//! stack, the flag of `edit modified`, and the embeds. Each peer has its
//! own `insert`, `current`, and `sel`, as in Tk. The buffer holds those
//! of one peer, the active one; `data` makes a peer the active one when
//! it is not, and parks the state of the last one (`buffer.Parked`), so
//! the code of the widget reads `insert` and `sel` from the buffer as
//! with one widget.
//!
//! The paint draws the lines from the top line of the view in the font
//! of the widget, with no wrap, and the caret at the mark `insert` while
//! the widget has the focus. `@x,y` maps a point to the line that
//! covers its y and to the character that covers its x.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const spell_mod = @import("../spell.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const App = @import("../app.zig").App;
const buffer = @import("../text_widget/buffer.zig");
const index = @import("../text_widget/index.zig");
const tags_mod = @import("../text_widget/tags.zig");
const texttag = @import("texttag.zig");
const textview = @import("textview.zig");
const textbind = @import("textbind.zig");
const textsearch = @import("textsearch.zig");
const textembed = @import("textembed.zig");
const textsync = @import("textsync.zig");
const textdebug = @import("textdebug.zig");
const undo_mod = @import("../text_widget/undo.zig");
const scroll = @import("../scroll.zig");
const bind = @import("../bind.zig");
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

const state_words = [_][]const u8{ "disabled", "normal" };
const wrap_words = [_][]const u8{ "char", "none", "word" };
const tabstyle_words = [_][]const u8{ "tabular", "wordprocessor" };
pub const direction_words = [_][]const u8{ "auto", "ltr", "rtl" };
const unfocussed_words = [_][]const u8{ "hollow", "none", "solid" };

/// The options of `wish` 8.6.16 for `text`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-autoseparators", .db_name = "autoSeparators", .db_class = "AutoSeparators", .type = .boolean, .default = "1" },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#ffffff", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-blockcursor", .db_name = "blockCursor", .db_class = "BlockCursor", .type = .boolean, .default = "0" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1", .from_style = true, .style_prop = .border_width },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .default = "xterm", .allow_empty = true },
    .{ .name = "-endline", .type = .int, .allow_empty = true },
    .{ .name = "-exportselection", .db_name = "exportSelection", .db_class = "ExportSelection", .type = .boolean, .default = "1" },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkFixedFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "24" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "1" },
    .{ .name = "-inactiveselectbackground", .db_name = "inactiveSelectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3", .allow_empty = true },
    .{ .name = "-insertbackground", .db_name = "insertBackground", .db_class = "Foreground", .type = .color, .default = "#000000" },
    .{ .name = "-insertborderwidth", .db_name = "insertBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-insertofftime", .db_name = "insertOffTime", .db_class = "OffTime", .type = .int, .default = "300" },
    .{ .name = "-insertontime", .db_name = "insertOnTime", .db_class = "OnTime", .type = .int, .default = "600" },
    .{ .name = "-insertunfocussed", .db_name = "insertUnfocussed", .db_class = "InsertUnfocussed", .type = .word, .default = "none", .words = &unfocussed_words },
    .{ .name = "-insertwidth", .db_name = "insertWidth", .db_class = "InsertWidth", .type = .pixels, .default = "2" },
    .{ .name = "-locale", .db_name = "locale", .db_class = "Locale", .type = .locale, .default = "C", .tk9 = true },
    .{ .name = "-maxundo", .db_name = "maxUndo", .db_class = "MaxUndo", .type = .int, .default = "0" },
    .{ .name = "-padx", .db_name = "padX", .db_class = "Pad", .type = .pixels, .default = "1" },
    .{ .name = "-pady", .db_name = "padY", .db_class = "Pad", .type = .pixels, .default = "1" },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "sunken", .from_style = true },
    .{ .name = "-selectbackground", .db_name = "selectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3" },
    .{ .name = "-selectborderwidth", .db_name = "selectBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .allow_empty = true, .empty8 = true },
    .{ .name = "-selectforeground", .db_name = "selectForeground", .db_class = "Background", .type = .color, .default = "#000000", .allow_empty = true },
    .{ .name = "-setgrid", .db_name = "setGrid", .db_class = "SetGrid", .type = .boolean, .default = "0" },
    // The direction of each paragraph: from its first strong letter, or
    // left to right, or right to left (UAX #9, ztk#1036). Tk has no such
    // option.
    .{ .name = "-direction", .db_name = "direction", .db_class = "Direction", .type = .word, .default = "auto", .words = &direction_words, .extra = true },
    .{ .name = "-spacing1", .db_name = "spacing1", .db_class = "Spacing", .type = .pixels, .default = "0" },
    .{ .name = "-spacing2", .db_name = "spacing2", .db_class = "Spacing", .type = .pixels, .default = "0" },
    .{ .name = "-spacing3", .db_name = "spacing3", .db_class = "Spacing", .type = .pixels, .default = "0" },
    .{ .name = "-startline", .type = .int, .allow_empty = true },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .state, .default = "normal", .words = &state_words },
    .{ .name = "-tabs", .db_name = "tabs", .db_class = "Tabs", .type = .string, .allow_empty = true, .check = @import("texttag.zig").checkWidgetTabs },
    .{ .name = "-tabstyle", .db_name = "tabStyle", .db_class = "TabStyle", .type = .word, .default = "tabular", .words = &tabstyle_words },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-undo", .db_name = "undo", .db_class = "Undo", .type = .boolean, .default = "0" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .int, .default = "80" },
    .{ .name = "-wrap", .db_name = "wrap", .db_class = "Wrap", .type = .word, .default = "char", .words = &wrap_words },
    .{ .name = "-xscrollcommand", .db_name = "xScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
    .{ .name = "-yscrollcommand", .db_name = "yScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
} ++ @import("entry.zig").spell_specs;

/// True when `w` is a text widget. In a build with `-Ddrop=text` it is
/// false at comptime, so `class` with each of its methods stays out of
/// the program (ztk#2565).
pub inline fn isText(w: *const Widget) bool {
    if (comptime !@import("../features.zig").on("text")) return false;
    return w.class == &class;
}

pub const class: widget.Class = .{
    .drag_items = @import("../dragimage.zig").text,
    .command = "text",
    .tk_class = "Text",
    .clips_children = true,
    .extra_insets = padInsets,
    .role = "text area",
    .access = access,
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .teardown = textbind.teardown,
    .measure = measure,
    .paint = textview.paintText,
    .pan = pan,
    .event = texttag.tagEvent,
    .subcommand = subcommand,
    .bad_option_list = "bbox, cget, compare, configure, count, debug, delete, dlineinfo, dump, edit, get, image, index, insert, mark, peer, pendingsync, replace, scan, search, see, sync, tag, window, xview, or yview",
    .bad_option_list9 = "bbox, cget, compare, configure, count, debug, delete, dlineinfo, dump, edit, get, image, index, insert, locale, mark, peer, pendingsync, replace, scan, search, see, sync, tag, window, xview, or yview",
};

/// The state that the peers of a text share.
pub const Shared = struct {
    buf: buffer.Buffer,
    undo: undo_mod.Stack = .{},
    /// The count of edits since `edit modified 0`: an undo takes its edits
    /// off. The text is modified when it is not 0.
    dirty: i64 = 0,
    /// The text stays modified until `edit modified 0`: after `edit
    /// modified 1`, and after a new edit of a text that an undo took back
    /// past the last `edit modified 0`.
    dirty_fixed: bool = false,
    /// The `-undo` of the peer that set it last: Tk records the edits of
    /// each peer by it, and `cget` gives the option of each peer.
    undo_on: bool = false,
    /// `edit canundo` and `edit canredo` (bit 1) when `<<UndoStack>>` was
    /// last sent.
    undo_state: u2 = 0,
    embeds: std.ArrayListUnmanaged(*textembed.Embed) = .empty,
    /// The peers, in the order of their creation, and the one whose
    /// marks and `sel` are in the buffer.
    peers: std.ArrayListUnmanaged(*Widget) = .empty,
    active: ?*Widget = null,

    fn modified(sh: *const Shared) bool {
        return sh.dirty_fixed or sh.dirty != 0;
    }
};

pub const Data = struct {
    /// The `content_serial` of the text at its last report on the screen.
    shown_serial: u32 = 0,
    sh: *Shared,
    buf: *buffer.Buffer,
    /// The `insert`, `current`, and `sel` of the widget while another
    /// peer is the active one.
    parked: buffer.Parked = .{},
    bindings: bind.Table,
    /// The line at the top of the view.
    top: u32 = 0,
    /// The pointer is in the widget, and the tags of `current`.
    pointer_in: bool = false,
    cur_tags: std.ArrayListUnmanaged([]u8) = .empty,
    /// The last place of the pointer, a button down there, and the idle
    /// call that picks `current` again after a change.
    pick_xy: [2]i32 = .{ 0, 0 },
    pick_buttons: bool = false,
    pick_idle: ?u64 = null,
    sel_anim: paint.PartAnim = .{},
    /// The heights of the lines, and the views.
    view: textview.Heights = .{},
    vx: scroll.View = .{},
    vy: scroll.View = .{ .elastic = true },
    caret_on: bool = true,
    /// The caret timer: its id and the time that the next blink is due.
    timer: ?u64 = null,
    due_us: i64 = 0,
    /// The undo stacks, the flag of `edit modified`, and a flag that is
    /// true while an undo or a redo edits the text.
    undo: *undo_mod.Stack,
    replaying: bool = false,
    replay_redo: bool = false,
    /// True while a typed text replaces the selection, so the delete and
    /// the insert are one compound action.
    compound: bool = false,
    /// The trace of `debug`, and the point and the offsets of `scan mark`.
    trace: textdebug.Trace = .{},
    scan_xy: [2]i64 = .{ 0, 0 },
    scan_pos: [2]f64 = .{ 0, 0 },
    /// The display line at the top of the view at `scan mark`, and the y of
    /// the view from its top.
    scan_top: Pos = .{ .line = 0, .ch = 0 },
    scan_off: f64 = 0,
    /// The embedded windows and images, and the idle call of `-create`.
    embeds: *std.ArrayListUnmanaged(*textembed.Embed),
    create_idle: ?u64 = null,
    /// The state of `sync` and `pendingsync`.
    sync: textsync.State = .{},
    /// The idle calls that send `<<Modified>>` and `<<UndoStack>>`, in
    /// their order.
    idle_events: std.ArrayListUnmanaged(QueuedEvent) = .empty,
    /// The index of the first event of `idle_events` that is not sent.
    idle_sent: usize = 0,
    /// The script gave a line to `-startline` and to `-endline`, and the
    /// lines of the view when the options last showed them.
    lines_set: [2]bool = .{ false, false },
    synced: Lines = .{ .first = 0, .stop = null },
    /// The misspelled words, with `-spellcheck 1` (`spell.zig`).
    spell: ?*spell_mod.State = null,
};

/// The data of a text, with its `insert`, `current`, and `sel` in the
/// buffer.
pub fn data(w: *const Widget) *Data {
    const d = rawData(w);
    if (d.sh.active != w) activate(@constCast(w), d);
    return d;
}

/// The data of a text, with no change of the active peer.
fn rawData(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

/// Parks the marks and `sel` of the active peer, and puts those of `w`
/// into the buffer. It allocates nothing: the lists of ranges trade places.
fn activate(w: *Widget, d: *Data) void {
    const sh = d.sh;
    const sel = sh.buf.tags.find("sel").?;
    const ins = sh.buf.marks.getPtr("insert").?;
    const cur = sh.buf.marks.getPtr("current").?;
    if (sh.active) |o| {
        const od = rawData(o);
        od.parked.insert = ins.*;
        od.parked.current = cur.*;
        od.parked.first = sh.buf.first;
        od.parked.stop = sh.buf.stop;
        std.mem.swap(std.ArrayListUnmanaged(tags_mod.Range), &od.parked.sel, &sel.ranges);
    }
    ins.* = d.parked.insert;
    cur.* = d.parked.current;
    sh.buf.first = d.parked.first;
    sh.buf.stop = d.parked.stop;
    std.mem.swap(std.ArrayListUnmanaged(tags_mod.Range), &d.parked.sel, &sel.ranges);
    d.parked.sel.clearRetainingCapacity();
    sh.active = w;
}

/// The shared state of the text of `peer create`, for the next `init`,
/// and the peer that runs it.
threadlocal var peer_of: ?*Shared = null;
threadlocal var peer_from: ?*Widget = null;

const Lines = struct { first: u32, stop: ?u32 };

/// The lines of the view of a peer: `first`, and `stop`, the line after
/// the last one, or null for all lines.
fn viewLines(w: *const Widget) Lines {
    const d = rawData(w);
    if (d.sh.active == w) return .{ .first = d.buf.first, .stop = d.buf.stop };
    return .{ .first = d.parked.first, .stop = d.parked.stop };
}

fn setViewLines(w: *Widget, l: Lines) void {
    const d = rawData(w);
    if (d.sh.active == w) {
        d.buf.first = l.first;
        d.buf.stop = l.stop;
    } else {
        d.parked.first = l.first;
        d.parked.stop = l.stop;
    }
}

/// Shows the lines of the view in `-startline` and `-endline` after an
/// edit moves them, so `cget` gives the line where they are (text.test
/// 32.4). A value that no edit moved stays as the script gave it.
fn syncLineOpts(w: *Widget) !void {
    const l = viewLines(w);
    const s = rawData(w).synced;
    if (l.first == s.first and std.meta.eql(l.stop, s.stop)) return;
    try storeLineOpts(w);
}

fn storeLineOpts(w: *Widget) !void {
    const d = rawData(w);
    const l = viewLines(w);
    d.synced = l;
    const vals = [2]?u32{ if (d.lines_set[0]) l.first else null, if (d.lines_set[1]) l.stop else null };
    inline for (.{ "-startline", "-endline" }, 0..) |name, k| {
        const i = options.index(w, name);
        var b: [16]u8 = undefined;
        const s = if (vals[k]) |v| std.fmt.bufPrint(&b, "{d}", .{v + 1}) catch unreachable else "";
        if (!std.mem.eql(u8, w.opts[i].text, s)) {
            try options.store(w, i, s, if (vals[k]) |v| .{ .int = v + 1 } else .{ .text = "" });
        }
    }
}

/// Applies `-startline` and `-endline`. A start after the end is an
/// error, and the options keep the lines of the view.
fn setLines(w: *Widget) ztcl.Error!void {
    const d = rawData(w);
    const n = d.buf.total();
    const sv = options.get(w, "-startline").value;
    const ev = options.get(w, "-endline").value;
    const lineOf = struct {
        fn f(v: i64, total: u32) u32 {
            return @intCast(std.math.clamp(v, 1, @as(i64, total) + 1) - 1);
        }
    }.f;
    // A line before the first line, or past the line after the last
    // newline, is no line: Tk drops the value, and `cget` gives an empty
    // string (ztk#1461, ztk#2516).
    const s_on = sv == .int and sv.int >= 1 and sv.int <= @as(i64, n) + 1;
    const e_on = ev == .int and ev.int >= 1 and ev.int <= @as(i64, n) + 1;
    const l: Lines = .{
        .first = if (s_on) lineOf(sv.int, n) else 0,
        .stop = if (e_on) lineOf(ev.int, n) else null,
    };
    if (l.stop) |s| if (l.first > s) {
        storeLineOpts(w) catch return error.OutOfMemory;
        return w.app.it.fail("-startline must be less than or equal to -endline", .{});
    };
    d.lines_set = .{ s_on, e_on };
    setViewLines(w, l);
    d.synced = l;
    if (s_on != (sv == .int) or e_on != (ev == .int)) storeLineOpts(w) catch return error.OutOfMemory;
    // `insert` and `current` of the peer come into the view.
    const dd = data(w);
    for ([_][]const u8{ "insert", "current" }, [_]bool{ true, false }) |name, ins| {
        const m = dd.buf.getMark(name).?.pos;
        const n_ = dd.buf.lineCount();
        // `insert` stays before the last newline, as in `mark set`.
        const after = if (ins) m.line >= n_ else m.line > n_ or (m.line == n_ and m.ch > 0);
        if (m.line < l.first) {
            dd.buf.setMark(name, dd.buf.start(), null) catch {};
        } else if (after) {
            dd.buf.setMark(name, dd.buf.last(), null) catch {};
        }
    }
    dd.top = l.first;
    dd.view.dirty = true;
    dd.view.h.clearRetainingCapacity();
    syncSel(w) catch return error.OutOfMemory;
    repaint(w);
}

fn init(w: *Widget) anyerror!void {
    const gpa = w.app.gpa;
    const sh = peer_of orelse blk: {
        const n = try gpa.create(Shared);
        errdefer gpa.destroy(n);
        n.* = .{ .buf = try buffer.Buffer.init(gpa) };
        errdefer n.buf.deinit();
        _ = try n.buf.tags.ensure(gpa, "sel");
        break :blk n;
    };
    errdefer if (peer_of == null) {
        sh.buf.deinit();
        gpa.destroy(sh);
    };
    const d = try gpa.create(Data);
    errdefer gpa.destroy(d);
    d.* = .{ .sh = sh, .buf = &sh.buf, .undo = &sh.undo, .embeds = &sh.embeds, .bindings = bind.Table.init(gpa) };
    try sh.peers.ensureUnusedCapacity(gpa, 1);
    try sh.buf.parked.ensureUnusedCapacity(gpa, 1);
    sh.peers.appendAssumeCapacity(w);
    sh.buf.parked.appendAssumeCapacity(&d.parked);
    w.data = d;
    // A new peer starts with `insert` and `current` at 1.0 and no `sel`,
    // with new sequence numbers, so `insert` comes first in `dump`.
    if (sh.active == null) {
        sh.active = w;
    } else {
        sh.buf.seq -= 2;
        d.parked.insert.seq = sh.buf.seq;
        d.parked.current.seq = sh.buf.seq + 1;
        // A peer shows the lines of the text that made it, until its own
        // `-startline` and `-endline` (text.test 31.5).
        if (peer_from) |o| {
            const l = viewLines(o);
            d.parked.first = l.first;
            d.parked.stop = l.stop;
            d.parked.insert.pos = .{ .line = l.first };
            d.parked.current.pos = .{ .line = l.first };
            d.lines_set = rawData(o).lines_set;
            storeLineOpts(w) catch {};
        }
        // The embeds with `-create` get a window in the new peer too.
        textembed.initPeer(w);
    }
    try syncSel(w);
}

/// Shows the selection options of the widget in the options of `sel`.
fn syncSel(w: *Widget) !void {
    const d = data(w);
    const sel = d.buf.tags.find("sel").?;
    const T = tags_mod.Opt;
    const pairs = [_]struct { T, []const u8 }{
        .{ .background, "-selectbackground" },
        .{ .foreground, "-selectforeground" },
        .{ .borderwidth, "-selectborderwidth" },
    };
    inline for (pairs) |pr| {
        const slot = options.get(w, pr[1]);
        if (slot.set) {
            const gpa = w.app.gpa;
            const i = @backingInt(selPeer(sel, pr[0]));
            gpa.free(sel.text[i]);
            sel.text[i] = try gpa.dupe(u8, slot.text);
            sel.value[i] = switch (slot.value) {
                .color => |c| .{ .color = c },
                .pixels => |x| .{ .pixels = x },
                else => .none,
            };
        } else if (!sel.isSet(pr[0])) {
            const spec = specs[options.index(w, pr[1])];
            try texttag.showOnly(w, sel, pr[0], spec.default);
        }
    }
    // The tag sel of Tk on Windows has a flat relief (text-2.7).
    if (sel.text[@backingInt(T.relief)].len == 0) {
        const win = std.mem.eql(u8, @import("../wm.zig").windowingOf(w.app), "win32");
        try texttag.showOnly(w, sel, .relief, if (win) "flat" else "raised");
    }
}

/// The option of `sel` that shows a selection option of the widget: the
/// `-background` and the `-foreground` of the tag, or its
/// `-selectbackground` and `-selectforeground` when they have a value.
fn selPeer(sel: *const tags_mod.Tag, o: tags_mod.Opt) tags_mod.Opt {
    const T = tags_mod.Opt;
    return switch (o) {
        .background => if (sel.text[@backingInt(T.selectbackground)].len > 0) .selectbackground else .background,
        .foreground => if (sel.text[@backingInt(T.selectforeground)].len > 0) .selectforeground else .foreground,
        else => o,
    };
}

/// Shows the options of `sel` in the selection options of the widget,
/// after a `tag configure sel`. A value that the option of the widget
/// does not take, as an empty color, leaves it. An empty border width
/// empties `-selectborderwidth` (textTag.test 5.22).
pub fn selToWidget(w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
    const sel = data(w).buf.tags.find("sel") orelse return;
    const T = tags_mod.Opt;
    const pairs = [_]struct { T, []const u8 }{
        .{ .background, "-selectbackground" },
        .{ .foreground, "-selectforeground" },
        .{ .borderwidth, "-selectborderwidth" },
    };
    inline for (pairs) |pr| {
        const o = selPeer(sel, pr[0]);
        {
            const i = options.index(w, pr[1]);
            const t = sel.text[@backingInt(o)];
            var norm: []const u8 = t;
            // An empty border width of `sel` empties the option, also in
            // Tk 9, where a script cannot set it empty.
            if (pr[0] == .borderwidth and t.len == 0) {
                try options.store(w, i, t, .{ .text = t });
            } else if (options.parseValue(w, it, specs[i], t, &norm)) |v| {
                try options.store(w, i, norm, v);
            } else |e| switch (e) {
                error.OutOfMemory => return e,
                else => {},
            }
        }
    }
}

/// The options that the peers of a text share.
const shared_opts = [_][]const u8{ "-undo", "-autoseparators", "-maxundo" };

fn configured(w: *Widget, changed_opts: []const usize) ztcl.Error!void {
    @import("../wm.zig").gridConfigured(w);
    textdebug.relayoutAll(w);
    // The state gives `:disabled` to the styles and to the accessible node.
    w.state.disabled = disabled(w);
    // A new scroll command gets the view at the next redisplay, as in Tk.
    if (std.mem.indexOfScalar(usize, changed_opts, options.index(w, "-yscrollcommand")) != null) data(w).vy.reported = .{ -1, -1 };
    if (std.mem.indexOfScalar(usize, changed_opts, options.index(w, "-xscrollcommand")) != null) data(w).vx.reported = .{ -1, -1 };
    const undo_i = options.index(w, "-undo");
    if (std.mem.indexOfScalar(usize, changed_opts, undo_i) != null) {
        const v = options.get(w, "-undo").value;
        rawData(w).sh.undo_on = v == .boolean and v.boolean;
    }
    // The undo options are of the shared text, as in Tk: a change goes to
    // each peer.
    inline for (shared_opts) |name| {
        const i = options.index(w, name);
        if (std.mem.indexOfScalar(usize, changed_opts, i) != null) {
            const s = options.get(w, name);
            for (peers(w)) |p| if (p != w) options.store(p, i, s.text, s.value) catch return error.OutOfMemory;
        }
    }
    const max = maxUndo(w);
    if (max > 0) rawData(w).undo.trim(w.app.gpa, max);
    // A negative space of `-spacing1`, `-spacing2`, or `-spacing3` is 0,
    // as in Tk.
    inline for (.{ "-spacing1", "-spacing2", "-spacing3" }) |name| {
        const i = options.index(w, name);
        if (std.mem.indexOfScalar(usize, changed_opts, i) != null) {
            const v = options.get(w, name).value;
            if (v == .pixels and v.pixels < 0) options.store(w, i, "0", .{ .pixels = 0 }) catch return error.OutOfMemory;
        }
    }
    // A size below 1 is 1, as in Tk. At the level 9.1, `-height` keeps 0.
    inline for (.{ "-width", "-height" }) |name| {
        const i = options.index(w, name);
        if (std.mem.indexOfScalar(usize, changed_opts, i) != null) switch (options.get(w, name).value) {
            .int => |v| if (v < 1) options.store(w, i, "1", .{ .int = 1 }) catch return error.OutOfMemory,
            .pixels => |v| if (v < 1 and !w.app.it.tcl9()) options.store(w, i, "1", .{ .pixels = 1 }) catch return error.OutOfMemory,
            else => {},
        };
    }
    // `-exportselection 1` with a selection makes the text the owner of
    // PRIMARY (text.test 14.15).
    if (std.mem.indexOfScalar(usize, changed_opts, options.index(w, "-exportselection")) != null) {
        @import("textbind.zig").exportSel(w);
    }
    for (changed_opts) |i| {
        const n = w.class.specs[i].name;
        if (std.mem.eql(u8, n, "-spellcheck") or std.mem.eql(u8, n, "-spelllanguage")) {
            const d = rawData(w);
            const v = options.get(w, "-spellcheck").value;
            spell_mod.set(w, &d.spell, v == .boolean and v.boolean);
            if (d.spell) |s| s.clear(w.app.gpa);
            repaint(w);
        }
    }
    for (changed_opts) |i| {
        const n = w.class.specs[i].name;
        if (std.mem.eql(u8, n, "-startline") or std.mem.eql(u8, n, "-endline")) {
            try setLines(w);
            break;
        }
    }
    // An option of the layout gives each line a new height: the lines
    // out of the window get estimates and the idle measure, as after a
    // change of the tags, so a `see` or a `yview` reads no old height.
    for (changed_opts) |i| {
        const n = w.class.specs[i].name;
        inline for (.{ "-wrap", "-font", "-spacing1", "-spacing2", "-spacing3", "-tabs", "-tabstyle", "-direction" }) |name| {
            if (std.mem.eql(u8, n, name)) {
                data(w).view.width = -1;
                break;
            }
        }
    }
    syncSel(w) catch return error.OutOfMemory;
}

fn deinit(w: *Widget) void {
    const d = rawData(w);
    const sh = d.sh;
    const gpa = w.app.gpa;
    spell_mod.set(w, &d.spell, false);
    d.trace.deinit(w);
    textembed.deinit(w, sh.peers.items.len == 1);
    textsync.deinit(w);
    for (d.idle_events.items[d.idle_sent..]) |q| _ = w.app.loop.cancel(q.id);
    d.idle_events.deinit(gpa);
    d.idle_events = .empty;
    d.idle_sent = 0;
    if (d.pick_idle) |id| _ = w.app.loop.cancel(id);
    d.pick_idle = null;
    if (std.mem.indexOfScalar(*Widget, sh.peers.items, w)) |i| _ = sh.peers.orderedRemove(i);
    if (std.mem.indexOfScalar(*buffer.Parked, sh.buf.parked.items, &d.parked)) |i| _ = sh.buf.parked.swapRemove(i);
    d.parked.sel.deinit(gpa);
    if (sh.peers.items.len == 0) {
        sh.buf.deinit();
        sh.undo.deinit(gpa);
        sh.peers.deinit(gpa);
        gpa.destroy(sh);
    } else if (sh.active == w) {
        // The next peer that runs puts its own state into the buffer.
        sh.active = null;
    }
    d.bindings.deinit();
    d.view.deinit(gpa);
    scroll.forget(w);
    for (d.cur_tags.items) |n| w.app.gpa.free(n);
    d.cur_tags.deinit(w.app.gpa);
    w.app.gpa.destroy(d);
    w.data = null;
}

pub fn int(w: *const Widget, comptime name: []const u8) i32 {
    const v = options.get(w, name).value;
    const x: i64 = if (v == .int) v.int else if (v == .pixels) v.pixels else 0;
    return @intCast(std.math.clamp(x, -(1 << 20), 1 << 20));
}

/// The most lines and characters of a text that a screen reader gets at
/// a time.
const access_lines = 200;
const access_chars = 32 * 1024;

/// The lines around the insert cursor, or from the top of the view for a
/// text without the focus. The start moves in steps of half of the part,
/// so most moves of the cursor keep the part. A part of a long line starts
/// inside the line, so the insert cursor is always in the part.
fn access(w: *Widget, a: std.mem.Allocator, out: *@import("../a11y.zig").Detail) anyerror!void {
    const d = data(w);
    const b = d.buf;
    const ins: Pos = b.clamp(if (b.getMark("insert")) |m| m.pos else b.start());
    const lines = access_lines / 2;
    const chars = access_chars / 2;
    const at: Pos = if (w.app.focus.current == w) ins else b.clamp(.{ .line = d.top, .ch = 0 });
    var from: Pos = .{ .line = b.first + (at.line - b.first -| lines / 2) / lines * lines, .ch = 0 };
    if (b.charsBetween(from, at) > chars) from = .{ .line = at.line, .ch = (at.ch -| chars / 2) / chars * chars };
    var text: std.ArrayList(u8) = .empty;
    var line = from.line;
    var room: u32 = access_chars;
    while (line < b.lineCount() and line - from.line < access_lines and room > 0) : (line += 1) {
        const first = if (line == from.line) from.ch else 0;
        const n = @min(b.lineChars(line) - first, room);
        const t = b.lineText(line);
        try text.appendSlice(a, t[b.byteAt(.{ .line = line, .ch = first })..b.byteAt(.{ .line = line, .ch = first + n })]);
        room -= n;
        // The newline after the last line is not part of the text.
        if (room > 0 and line + 1 < b.lineCount()) {
            try text.append(a, '\n');
            room -= 1;
        }
    }
    const len: u64 = access_chars - room;
    const Off = struct {
        fn of(bf: *const buffer.Buffer, a0: Pos, p: Pos, n: u64) usize {
            return if (p.lt(a0)) 0 else @intCast(@min(bf.charsBetween(a0, p), n));
        }
    };
    var t: @import("../a11y.zig").Text = .{ .text = text.items, .caret = Off.of(b, from, ins, len), .from = b.charsBetween(b.start(), from) };
    t.first = t.caret;
    t.last = t.caret;
    if (b.tags.find("sel")) |sel| if (sel.ranges.items.len > 0) {
        t.first = Off.of(b, from, sel.ranges.items[0].a, len);
        t.last = Off.of(b, from, sel.ranges.items[sel.ranges.items.len - 1].z, len);
    };
    out.text = t;
    out.readonly = w.state.readonly;
}

/// The index of the character `n` of the text, as `line.char`, in memory
/// of `a`.
pub fn indexOf(w: *Widget, a: std.mem.Allocator, n: u64) ![]const u8 {
    const b = data(w).buf;
    const p = b.forward(b.start(), n);
    return std.fmt.allocPrint(a, "{d}.{d}", .{ p.line - b.first + 1, p.ch });
}

/// The text from the character `first` to `last`, in memory of `a`.
pub fn part(w: *Widget, a: std.mem.Allocator, first: u64, last: u64) ![]const u8 {
    const b = data(w).buf;
    var out: std.ArrayList(u8) = .empty;
    const p = b.forward(b.start(), first);
    try b.get(p, b.forward(p, last - first), &out, a);
    return out.items;
}

pub fn disabled(w: *const Widget) bool {
    const v = options.get(w, "-state").value;
    return v == .word and v.word == 0;
}

fn repaint(w: *Widget) void {
    // The peers share the text, the tags, and the embeds: a change through
    // one of them changes the paint of each (the picture of each peer,
    // docs/dev/widget-recording.md).
    for (rawData(w).sh.peers.items) |p| if (p != w) repaintOne(p);
    repaintOne(w);
}

fn repaintOne(w: *Widget) void {
    // The embedded windows move with an edit.
    const lay = rawData(w).embeds.items.len > 0 and textembed.windowCount(w) > 0;
    w.invalidate(.{ .style = false, .measure = false, .layout = lay, .paint = true });
}

// ---- Geometry ----

/// The rectangle of the text inside the borders and the padding. As in
/// Tk, it is 1 pixel wide and high at least, so a window too small for
/// its borders still shows a part of the first character.
pub fn content(w: *Widget) geom.Rect {
    const ins = paint.insets(&w.style);
    // The style has a -padx or a -pady of the script in its padding.
    const px = if (options.get(w, "-padx").set) 0 else int(w, "-padx");
    const py = if (options.get(w, "-pady").set) 0 else int(w, "-pady");
    return .{ .x = ins.left + px, .y = ins.top + py, .w = @max(w.geom.w - ins.horizontal() - 2 * px, 1), .h = @max(w.geom.h - ins.vertical() - 2 * py, 1) };
}

/// The -padx and -pady that are not in the padding of the style: Tk
/// counts them in the internal border of a text, so a window that
/// `place -in` puts in it starts inside them (textWind-7.1).
fn padInsets(w: *Widget) geom.Insets {
    const c = content(w);
    const ins = paint.insets(&w.style);
    const px = c.x - ins.left;
    const py = c.y - ins.top;
    return .{ .top = py, .right = px, .bottom = py, .left = px };
}

pub fn lineH(w: *Widget) i32 {
    return @max(paint.lineHeight(w.app, w.style.font), 1);
}

fn measure(w: *Widget) geom.Size {
    w.app.ensureStyle(w);
    const ins = paint.insets(&w.style);
    const cw = std.math.clamp(int(w, "-width"), 0, 1 << 14) * paint.zeroWidth(w.app, w.style.font);
    const ch = std.math.clamp(int(w, "-height"), 0, 1 << 14) * lineH(w);
    const c = content(w);
    const px = c.x - ins.left;
    const py = c.y - ins.top;
    return .{ .w = num.add(cw, ins.horizontal() + 2 * px), .h = num.add(ch, ins.vertical() + 2 * py) };
}

/// The position that covers a point of the widget.
pub fn nearestChar(w: *Widget, x: i64, y: i64) Pos {
    return textview.nearest(w, x, y);
}

/// The tags or their options changed: the heights of the lines can
/// change.
pub fn tagsChanged(w: *Widget) void {
    data(w).view.width = -1;
    repaint(w);
    texttag.queuePick(w);
}

/// The tag `tag` changed on the lines from `first` to `last`. Only a tag
/// with an option of the layout changes their heights: the other lines
/// keep their heights, and a tag of colors keeps each height, so the
/// lines in the window stay where they are.
pub fn tagLinesChanged(w: *Widget, tag: *const tags_mod.Tag, first: u32, last: u32) void {
    if (tag.affectsLayout() and last >= first) textview.noteEdit(w, first, last - first + 1, last - first + 1);
    if (!tag.affectsLayout() and last >= first) textdebug.redrawRange(w, .{ .line = first, .ch = 0 }, .{ .line = last + 1, .ch = 0 });
    repaint(w);
    texttag.queuePick(w);
}

/// `tagLinesChanged` for each range of `tag`. With `force`, the lines get
/// estimates also for a tag of no option of the layout, for a change of
/// such an option.
pub fn tagRangesChanged(w: *Widget, tag: *const tags_mod.Tag, force: bool) void {
    if (force or tag.affectsLayout()) {
        for (tag.ranges.items) |r| textview.noteEdit(w, r.a.line, r.z.line - r.a.line + 1, r.z.line - r.a.line + 1);
    } else for (tag.ranges.items) |r| textdebug.redrawRange(w, r.a, r.z);
    repaint(w);
    texttag.queuePick(w);
}

pub fn repaintView(w: *Widget) void {
    repaint(w);
}

/// Removes a deleted tag from the tags of `current`.
pub fn forgetTag(w: *Widget, name: []const u8) void {
    const d = data(w);
    var k: usize = 0;
    while (k < d.cur_tags.items.len) {
        if (std.mem.eql(u8, d.cur_tags.items[k], name)) {
            w.app.gpa.free(d.cur_tags.orderedRemove(k));
        } else k += 1;
    }
}

// ---- Indexes ----

const Lookup = struct {
    w: *Widget,
    /// The tag of the last `tag.first` or `tag.last` with no characters.
    tag: []const u8 = "",
};

fn named(ptr: *anyopaque, name: []const u8) index.Error!?Pos {
    const lk: *Lookup = @ptrCast(@alignCast(ptr));
    const d = data(lk.w);
    const b = d.buf;
    if (b.getMark(name)) |m| {
        if (b.inView(m.pos) and (m.pos.line < b.lineCount() or m.pos.ch == 0)) return m.pos;
        // A mark out of the view of the peer is no index, but `insert`
        // and `current` go to its edge (textMark.test 6.2 and 6.3).
        if (!std.mem.eql(u8, name, "insert") and !std.mem.eql(u8, name, "current")) return error.BadIndex;
        return if (m.pos.line < b.first) b.start() else b.last();
    }
    if (textembed.named(lk.w, name)) |p| return if (b.inView(p)) p else error.BadIndex;
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return null;
    const tail = name[dot + 1 ..];
    if (!std.mem.eql(u8, tail, "first") and !std.mem.eql(u8, tail, "last")) return null;
    const tag = b.tags.find(name[0..dot]) orelse return null;
    // The first or the last range in the view, cut to it.
    var found: ?Pos = null;
    for (tag.ranges.items) |r| {
        const a = if (r.a.lt(b.start())) b.start() else r.a;
        const z = if (b.end().lt(r.z)) b.end() else r.z;
        if (!a.lt(z)) continue;
        if (tail[0] == 'f') return a;
        found = z;
    }
    if (found) |z| return z;
    lk.tag = tag.name;
    return error.NoTag;
}

fn atPoint(ptr: *anyopaque, x: i64, y: i64) Pos {
    const lk: *Lookup = @ptrCast(@alignCast(ptr));
    return nearestChar(lk.w, x, y);
}

fn hiddenAt(ptr: *anyopaque, p: Pos, skip: index.Skip) bool {
    const lk: *Lookup = @ptrCast(@alignCast(ptr));
    return hidden(lk.w, p, skip);
}

/// True when a move or a count by `skip` leaves out the character at `p`:
/// an embed for `any chars`, an elided character for `display indices`.
pub fn hidden(w: *Widget, p: Pos, skip: index.Skip) bool {
    if (skip != .elided and textembed.isEmbed(w, p)) return true;
    return skip != .embeds and data(w).buf.tags.elided(p);
}

fn displayMove(ptr: *anyopaque, op: index.Display, p: Pos, n: i64) Pos {
    const lk: *Lookup = @ptrCast(@alignCast(ptr));
    const w = lk.w;
    w.app.ensureStyle(w);
    const d = data(w);
    return switch (op) {
        .linestart => textview.displayEdge(w, p, false),
        // `end` is on the last display line, as in Tk.
        .lineend => if (p.line >= d.buf.lineCount()) d.buf.last() else textview.displayEdge(w, p, true),
        .lines => blk: {
            if (n == 0) break :blk p;
            // A view with no line has only its start.
            if (d.buf.lineCount() <= d.buf.first) break :blk d.buf.start();
            const m: i32 = @intCast(std.math.clamp(n, -(1 << 30), 1 << 30));
            // `end` is at x 0 of a display line after the last one.
            if (p.line >= d.buf.lineCount()) {
                if (m > 0) break :blk p;
                const start = textview.displayEdge(w, d.buf.last(), false);
                break :blk if (m == -1) start else clampMove(w, start, m + 1, 0);
            }
            break :blk clampMove(w, p, m, textview.xOf(w, p));
        },
    };
}

/// A move by `m` display lines at the x offset `goal`. A move past the
/// first display line gives 1.0, and a move past the last one gives the
/// end of the last line, as in `wish`.
fn clampMove(w: *Widget, p: Pos, m: i32, goal: i32) Pos {
    const r = textview.moveLines(w, p, m, goal);
    const moved = @abs(textview.displayLines(w, p, r));
    if (moved >= @abs(m)) return r;
    // moveLines gives `end` past the last display line at the left edge.
    if (m > 0 and r.eql(data(w).buf.end())) return r;
    return if (m < 0) data(w).buf.start() else data(w).buf.last();
}

/// The position of an index, or the message of `wish`.
pub fn getIndex(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!Pos {
    const s = try it.str(v);
    var lk: Lookup = .{ .w = w };
    const c: index.Ctx = .{ .buf = data(w).buf, .ptr = &lk, .named = named, .at = atPoint, .display = displayMove, .hidden = hiddenAt, .embeds = data(w).embeds.items.len > 0 };
    return index.parse(c, s) catch |e| switch (e) {
        error.BadIndex => it.failCode("TK TEXT BAD_INDEX", "bad text index \"{s}\"", .{s}),
        error.NoTag => it.fail("text doesn't contain any characters tagged with \"{s}\"", .{lk.tag}),
    };
}

fn posValue(w: *Widget, it: *ztcl.Interp, p: Pos) ztcl.Error!Value {
    var b: [32]u8 = undefined;
    return .{ .str = try it.alloc().dupe(u8, index.format(&b, data(w).buf, p)) };
}

// ---- Edits ----

/// Inserts the chars arguments of `insert` and `replace` at a position,
/// and gives the end of the new text.
fn insertChars(w: *Widget, at: Pos, args: []const Value, it: *ztcl.Interp) ztcl.Error!Pos {
    const d = data(w);
    var p = at;
    if (p.line >= d.buf.lineCount()) p = d.buf.last();
    const gpa = w.app.gpa;
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const s = try it.str(args[i]);
        const from = p;
        // An empty text in a selection sends `<<Selection>>` too, as in Tk.
        if (s.len > 0) p = try insertText(w, p, s) else insertedInSel(w, p);
        // With a tag list, the new text has the tags of the list only: it
        // is in the selection of no other peer.
        if (i + 1 < args.len) {
            const names = try it.list(args[i + 1]);
            for (d.buf.tags.order.items) |tag| try tag.remove(gpa, from, p);
            for (peers(w)) |o| if (o != w) try tags_mod.rangesRemove(&rawData(o).parked.sel, gpa, from, p);
            for (names) |n| {
                const tag = try d.buf.tags.ensure(gpa, try it.str(n));
                try tag.add(gpa, from, p);
            }
        }
    }
    changed(w);
    return p;
}

/// Deletes a range with the rule of `text.n` for the last newline.
fn deleteRange(w: *Widget, a0: Pos, z0: Pos) void {
    const d = data(w);
    // The Destroy binding of a window that an earlier range deleted can
    // make the text shorter.
    var a = d.buf.clamp(a0);
    var z = d.buf.clamp(z0);
    if (!a.lt(z)) return;
    if (z.line >= d.buf.lineCount()) {
        z = d.buf.last();
        if (a.ch == 0 and a.line > d.buf.first and a.line < d.buf.lineCount()) a = d.buf.backward(a, 1);
        if (a.line >= d.buf.lineCount()) a = z;
        // A delete to the end removes the tags of the last newline. The
        // newline stays.
        for (d.buf.tags.order.items) |t| t.remove(w.app.gpa, z, d.buf.end()) catch {};
    }
    if (!a.lt(z)) return;
    // Tk also sends the event when the selection starts at the end of the
    // range. The event goes to `w`, also for the selection of another peer.
    for (peers(w)) |o| if (selAt(o, a, z)) {
        textbind.selectionEvent(w);
        break;
    };
    if (recording(w)) {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(w.app.gpa);
        textembed.getText(w, a, z, &out, w.app.gpa) catch {};
        d.undo.record(w.app.gpa, .delete, a, z, out.items, autoSep(w), maxUndo(w)) catch {};
        w.app.historyChanged(w);
        undoStackChanged(w);
    }
    // Each view keeps the text at its top: a top in the range goes to the
    // start of the range, and a top after it moves with the text.
    const ps = peers(w);
    var none = [0]?Pos{};
    const tops: []?Pos = w.app.gpa.alloc(?Pos, ps.len) catch none[0..];
    defer w.app.gpa.free(tops);
    for (tops, ps[0..tops.len]) |*t, p| {
        t.* = textview.topIndex(p, a.line);
        if (t.*) |tp| {
            if (!tp.lt(z)) t.* = if (tp.line == z.line) .{ .line = a.line, .ch = a.ch + tp.ch - z.ch } else .{ .line = tp.line - (z.line - a.line), .ch = tp.ch } else if (!tp.lt(a)) t.* = a;
        }
    }
    _ = data(w);
    const app = w.app;
    var gone: std.ArrayList(*Widget) = .empty;
    defer gone.deinit(app.gpa);
    textembed.deleteIn(w, a, z, &gone);
    d.buf.delete(a, z);
    textembed.shiftDelete(w, a, z);
    textview.noteTextEdit(w, a.line, z.line - a.line + 1, 1);
    for (tops, ps[0..tops.len]) |t, p| if (t) |tp| textview.setTop(p, tp);
    _ = data(w);
    countEdit(w);
    // The windows go last: a Destroy binding can change the text, or
    // destroy the next window, so each one is found by its path first.
    const paths = app.gpa.alloc([]const u8, gone.items.len) catch return;
    defer app.gpa.free(paths);
    var n: usize = 0;
    defer for (paths[0..n]) |x| app.gpa.free(x);
    for (paths, gone.items) |*x, c| {
        x.* = app.gpa.dupe(u8, c.path) catch return;
        n += 1;
    }
    for (paths, gone.items) |x, c| if (app.find(x) == c) widget.destroy(c);
}

/// Inserts one text at a position before `end`, with the undo record
/// and the flag of `edit modified`, and gives the end of the new text.
pub fn insertText(w: *Widget, p: Pos, s: []const u8) ztcl.Error!Pos {
    const d = data(w);
    if (recording(w)) {
        d.undo.record(w.app.gpa, .insert, p, textEnd(p, s), s, autoSep(w), maxUndo(w)) catch return error.OutOfMemory;
        w.app.historyChanged(w);
        undoStackChanged(w);
    }
    const gen = d.buf.gen;
    const e = try insertRaw(w, p, s);
    if (d.buf.gen == gen) return e;
    // As in Tk, the undo of a delete that had only embeds inserts an
    // empty text, which is no edit.
    if (s.len > 0) countEdit(w);
    insertedInSel(w, p);
    return e;
}

/// Sends `<<Selection>>` to each peer, the newest first, whose selection
/// has the text that an insert at `p` made: the selection is longer.
fn insertedInSel(w: *Widget, p: Pos) void {
    const ps = peers(w);
    for (0..ps.len) |i| {
        const o = ps[ps.len - 1 - i];
        if (o == w) {
            if (selAt(o, p, p)) textbind.selectionChanged(w);
        } else if (selAt(o, p, p)) textbind.selectionEvent(o);
    }
}

/// True when the selection of a peer has a character from `a` to `z`, with
/// the one at `z`.
fn selAt(o: *Widget, a: Pos, z: Pos) bool {
    const d = rawData(o);
    const sel = if (d.sh.active == o) d.buf.tags.find("sel").?.ranges.items else d.parked.sel.items;
    for (sel) |r| if (!z.lt(r.a) and a.lt(r.z)) return true;
    return false;
}

/// The position after a text at `p`.
fn textEnd(p: Pos, s: []const u8) Pos {
    const nl = std.mem.lastIndexOfScalar(u8, s, '\n') orelse return .{ .line = p.line, .ch = p.ch + buffer.countChars(s) };
    return .{ .line = p.line + @as(u32, @intCast(std.mem.count(u8, s, "\n"))), .ch = buffer.countChars(s[nl + 1 ..]) };
}

/// Inserts a text with no undo record: the edit, the move of the embeds,
/// and the heights. As in Tk, the character of an embed does not change
/// the flag of `edit modified`.
pub fn insertRaw(w: *Widget, at: Pos, s: []const u8) ztcl.Error!Pos {
    const d = data(w);
    // A position past the last line inserts before the last newline, as
    // `insert end` does: the buffer has no line there.
    // A view with no line (`-startline` on the line after the last
    // newline) is the empty last line of Tk. A text with no newline goes
    // into that line, which no view shows. A text with newlines makes new
    // lines after the buffer, up to its last newline, and the view starts
    // at the first of them, as in wish 8.6.
    if (d.buf.lineCount() <= d.buf.first) {
        const k = std.mem.lastIndexOfScalar(u8, s, '\n') orelse return d.buf.start();
        if (d.buf.stop != null) return d.buf.start();
        const keep = viewLines(w);
        const t = std.mem.concat(w.app.gpa, u8, &.{ "\n", s[0..k] }) catch return error.OutOfMemory;
        defer w.app.gpa.free(t);
        const n = d.buf.total();
        setViewLines(w, .{ .first = 0, .stop = null });
        _ = insertRaw(w, .{ .line = n - 1, .ch = d.buf.lineChars(n - 1) }, t) catch |e| {
            setViewLines(w, keep);
            return e;
        };
        setViewLines(w, keep);
        d.view.dirty = true;
        return d.buf.end();
    }
    const p = if (at.line >= d.buf.lineCount()) d.buf.last() else at;
    // Each view keeps the text at its top: a top after the insert moves
    // with the text, and a top at the insert stays (text.test 18.4, 18.6).
    const ps = peers(w);
    var none = [0]?Pos{};
    const tops: []?Pos = w.app.gpa.alloc(?Pos, ps.len) catch none[0..];
    defer w.app.gpa.free(tops);
    for (tops, ps[0..tops.len]) |*t, v| {
        t.* = textview.topIndex(v, p.line);
        if (t.*) |tp| if (tp.lt(p)) {
            t.* = null;
        };
    }
    _ = data(w);
    const e = d.buf.insert(p, s) catch return error.OutOfMemory;
    textembed.shiftInsert(w, p, e);
    textview.noteTextEdit(w, p.line, 1, e.line - p.line + 1);
    for (tops, ps[0..tops.len]) |t, v| if (t) |tp| {
        const n: Pos = if (tp.eql(p)) tp else if (tp.line == p.line) .{ .line = e.line, .ch = e.ch + tp.ch - p.ch } else .{ .line = tp.line + (e.line - p.line), .ch = tp.ch };
        textview.setTop(v, n);
    };
    _ = data(w);
    return e;
}

/// Deletes from `a` to `z` with the rule for the last newline.
pub fn deleteText(w: *Widget, a: Pos, z: Pos) void {
    deleteRange(w, a, z);
    changed(w);
}

fn recording(w: *Widget) bool {
    const d = data(w);
    const v = options.get(w, "-undo").value;
    return !d.replaying and v == .boolean and v.boolean;
}

fn autoSep(w: *Widget) bool {
    if (data(w).compound) return false;
    const v = options.get(w, "-autoseparators").value;
    return v == .boolean and v.boolean;
}

fn maxUndo(w: *Widget) i64 {
    const v = options.get(w, "-maxundo").value;
    return if (v == .int) v.int else 0;
}

/// Sets the flag of `edit modified`. A change sends `<<Modified>>` as
/// an idle callback.
fn setModified(w: *Widget, on: bool) void {
    const sh = data(w).sh;
    const was = sh.modified();
    sh.dirty = 0;
    sh.dirty_fixed = on;
    if (was != on) idleEvent(w, .modified);
}

/// Counts one insert or delete of text for `edit modified`.
fn countEdit(w: *Widget) void {
    const d = data(w);
    const sh = d.sh;
    if (sh.dirty_fixed) return;
    const was = sh.modified();
    if (d.replaying) {
        sh.dirty += if (d.replay_redo) 1 else -1;
    } else if (sh.dirty < 0) {
        // No undo or redo gives the text of the last save again.
        sh.dirty_fixed = true;
    } else sh.dirty += 1;
    if (was != sh.modified()) idleEvent(w, .modified);
}

const IdleEvent = enum { modified, undo_stack };
const QueuedEvent = struct { id: u64, ev: IdleEvent };

/// Sends `<<Modified>>` or `<<UndoStack>>` to each peer of `w`, the
/// newest first as in Tk, from an idle call of the peer, which its destroy
/// cancels.
fn idleEvent(w: *Widget, ev: IdleEvent) void {
    const ps = peers(w);
    for (0..ps.len) |i| {
        const p = ps[ps.len - 1 - i];
        // Tk makes the window of each peer before it sends <<Modified>>
        // or <<UndoStack>> (generic/tkText.c of Tk 8.6.16, #1105).
        p.has_window = true;
        const d = rawData(p);
        d.idle_events.ensureUnusedCapacity(w.app.gpa, 1) catch return;
        const id = w.app.loop.addNativeIdle(sendIdleEvent, p) catch return;
        d.idle_events.appendAssumeCapacity(.{ .id = id, .ev = ev });
    }
}

/// Sends the first event of the queue: the idle calls run in the order
/// in which they were added.
fn sendIdleEvent(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = rawData(w);
    const list = &d.idle_events;
    if (d.idle_sent == list.items.len) return;
    const q = list.items[d.idle_sent];
    d.idle_sent += 1;
    // The sent events go when they are half of the list, so a queue of
    // many events costs no move of the list for each one.
    if (d.idle_sent * 2 >= list.items.len) {
        list.replaceRangeAssumeCapacity(0, d.idle_sent, &.{});
        d.idle_sent = 0;
    }
    w.app.virtualEvent(w, if (q.ev == .modified) "Modified" else "UndoStack");
}

/// The position of the undo stack of `w`, for a document (undo.zig).
pub fn historyPosition(w: *Widget) u64 {
    return data(w).undo.position();
}

/// Sends `<<UndoStack>>` when the undo stack or the redo stack gets its
/// first step or loses its last one. As in Tk, a change of `-undo` sends
/// no event.
pub fn undoStackChanged(w: *Widget) void {
    const d = data(w);
    const now: u2 = @as(u2, @intFromBool(d.undo.canUndo())) | (@as(u2, @intFromBool(d.undo.canRedo())) << 1);
    if (now == d.sh.undo_state) return;
    d.sh.undo_state = now;
    idleEvent(w, .undo_stack);
}

/// Applies the last compound action of the undo stack (`redo` false) or
/// of the redo stack, and moves it to the other stack.
pub fn undoStep(w: *Widget, redo: bool) ztcl.Error!bool {
    const gpa = w.app.gpa;
    const u = data(w).undo;
    const from = if (redo) &u.redo else &u.undo;
    const to = if (redo) &u.undo else &u.redo;
    const has = if (redo) u.canRedo() else u.canUndo();
    if (!has) {
        // As in Tk, a redo with no step ends the compound action.
        if (redo and recordingOn(w)) u.separator(gpa) catch return error.OutOfMemory;
        return false;
    }
    const group = undo_mod.Stack.pop(from, gpa) catch return error.OutOfMemory;
    var moved = false;
    defer {
        if (!moved) for (group) |act| gpa.free(act.text);
        gpa.free(group);
    }
    var at = try replay(w, group, redo) orelse return true;
    // A wrapped command can change the text and run another peer.
    const d = data(w);
    // `pop` gives the last action first, and the group goes on the other
    // stack in that order, so the next `pop` gives it in the order of
    // its first run: a redo inserts "A\n" before the "B\n" after it.
    if (to.items.len > 0 and to.items[to.items.len - 1].kind != .sep) to.append(gpa, .{ .kind = .sep }) catch {};
    moved = true;
    for (group) |act| to.append(gpa, act) catch gpa.free(act.text);
    to.append(gpa, .{ .kind = .sep }) catch {};
    if (!redo and autoSep(w)) d.undo.separator(gpa) catch {};
    if (at.line < d.buf.first) at = d.buf.start();
    if (at.line >= d.buf.lineCount()) at = d.buf.last();
    at.ch = @min(at.ch, d.buf.lineChars(at.line));
    d.buf.setMark("insert", at, null) catch {};
    changed(w);
    textview.see(w, at);
    undoStackChanged(w);
    w.app.historyChanged(w);
    return true;
}

/// Edits the text with the actions of a compound action. Gives the place
/// after the last edit, or null when a wrapped command destroyed `w`.
///
/// A delete goes from the start to the end that the action had when it
/// was made, as in Tk, also when an edit with no undo record, such as
/// `window create`, changed the text after it.
///
/// The undo edits the whole text, also out of the view of the peer
/// (text.test 8.25). The view waits in `keep`, a parked state on the
/// stack that the edits move, and each way out of the function takes it
/// out of the buffer by its address: a wrapped command can add or remove
/// peers, so it is not always the last one.
fn replay(w: *Widget, group: []const undo_mod.Action, redo: bool) ztcl.Error!?Pos {
    const d = data(w);
    const was = d.replaying;
    d.replaying = true;
    d.replay_redo = redo;
    const view = viewLines(w);
    var keep: buffer.Parked = .{ .first = view.first, .stop = view.stop };
    d.buf.parked.append(w.app.gpa, &keep) catch {
        d.replaying = was;
        return error.OutOfMemory;
    };
    // The data of a destroyed widget, and the buffer with it, stay until
    // the outermost `App.leave`, and the caller is inside it.
    defer {
        const parked = &rawData(w).buf.parked;
        _ = parked.swapRemove(std.mem.indexOfScalar(*buffer.Parked, parked.items, &keep).?);
        setViewLines(w, .{ .first = keep.first, .stop = keep.stop });
        rawData(w).replaying = was;
    }
    setViewLines(w, .{ .first = 0, .stop = null });
    var at: Pos = .{};
    for (group) |act| {
        // The inverse of an insert is a delete, and the inverse of a
        // delete is an insert. A redo applies the action itself.
        const ins = (act.kind == .delete) != redo;
        if (widget.commandWrapped(w)) {
            // A wrapped command sees each edit of the undo, with the move
            // of the insert cursor and `see`, as in Tk (text.test 8.22).
            at = try replayVia(w, ins, act);
            if (!w.live()) return null;
        } else {
            // A wrapped command can make the text shorter and end its
            // own wrapping.
            const p = data(w).buf.clamp(act.pos);
            if (disabled(w)) {
                // Tk moves the step to the other stack and keeps the text.
                at = if (ins) act.end else p;
            } else if (ins) {
                _ = try insertText(w, p, act.text);
                at = act.end;
            } else {
                deleteRange(w, p, act.end);
                at = p;
            }
        }
        if (w.app.it.tcl9()) {
            try undoMarks(w, act);
            if (!w.live()) return null;
        }
    }
    return at;
}

/// Sets the marks tk::undoMarkL<id> and tk::undoMarkR<id> of a step of an
/// undo or a redo with Tcl 9: at the indices of the edit when it was
/// made, with gravity left and right (TextPushUndoAction of tkText.c).
/// `::tk::TextUndoRedoProcessMarks` makes the ranges of the result from
/// them.
fn undoMarks(w: *Widget, act: undo_mod.Action) ztcl.Error!void {
    const it = w.app.it;
    const a = it.alloc();
    const d = data(w);
    const first: i64 = d.buf.first;
    const idx = [2][]const u8{
        try std.fmt.allocPrint(a, "{d}.{d}", .{ @as(i64, act.pos.line) - first + 1, act.pos.ch }),
        try std.fmt.allocPrint(a, "{d}.{d}", .{ @as(i64, act.end.line) - first + 1, act.end.ch }),
    };
    const names = [2][]const u8{
        try std.fmt.allocPrint(a, "tk::undoMarkL{d}", .{act.id}),
        try std.fmt.allocPrint(a, "tk::undoMarkR{d}", .{act.id}),
    };
    const sides = [2][]const u8{ "left", "right" };
    if (widget.commandWrapped(w)) {
        for (0..2) |i| {
            _ = try it.eval(try it.str(try ztcl.value.newList(a, &.{ .{ .str = w.path }, .{ .str = "mark" }, .{ .str = "set" }, .{ .str = names[i] }, .{ .str = idx[i] } })));
            if (!w.alive()) return;
        }
        for (0..2) |i| {
            _ = try it.eval(try it.str(try ztcl.value.newList(a, &.{ .{ .str = w.path }, .{ .str = "mark" }, .{ .str = "gravity" }, .{ .str = names[i] }, .{ .str = sides[i] } })));
            if (!w.alive()) return;
        }
        return;
    }
    for (0..2) |i| {
        const at = try getIndex(w, it, .{ .str = idx[i] });
        d.buf.setMark(names[i], at, if (i == 0) .left else .right) catch return it.memError();
    }
}

/// The ranges of the last undo or redo with Tcl 9, from its marks.
pub fn undoRanges(w: *Widget) ztcl.Error!Value {
    const it = w.app.it;
    return it.evalTopWords(&.{ .{ .str = "::tk::TextUndoRedoProcessMarks" }, .{ .str = w.path } }) catch Value.empty;
}

/// Runs one edit of an undo through the command of the widget: `insert`
/// or `delete`, then `mark set insert` and `see insert`. Gives the place
/// of the insert cursor.
fn replayVia(w: *Widget, ins: bool, act: undo_mod.Action) ztcl.Error!Pos {
    const p = act.pos;
    const s = act.text;
    const it = w.app.it;
    const a = it.alloc();
    const d = data(w);
    var b1: [48]u8 = undefined;
    var b2: [48]u8 = undefined;
    const at = try a.dupe(u8, index.format(&b1, d.buf, p));
    const words: []const Value = if (ins)
        &.{ .{ .str = w.path }, .{ .str = "insert" }, .{ .str = at }, .{ .str = s } }
    else
        &.{ .{ .str = w.path }, .{ .str = "delete" }, .{ .str = at }, .{ .str = try a.dupe(u8, index.format(&b2, d.buf, act.end)) } };
    _ = try it.eval(try it.str(try ztcl.value.newList(a, words)));
    if (!w.alive()) return p;
    const to = if (ins) act.end else p;
    const mark: []const Value = &.{ .{ .str = w.path }, .{ .str = "mark" }, .{ .str = "set" }, .{ .str = "insert" }, .{ .str = try a.dupe(u8, index.format(&b1, data(w).buf, to)) } };
    _ = try it.eval(try it.str(try ztcl.value.newList(a, mark)));
    if (!w.alive()) return to;
    const see: []const Value = &.{ .{ .str = w.path }, .{ .str = "see" }, .{ .str = "insert" } };
    _ = try it.eval(try it.str(try ztcl.value.newList(a, see)));
    return to;
}

fn changed(w: *Widget) void {
    const d = data(w);
    // An edit through one peer changes the text of each peer.
    for (d.sh.peers.items) |p| {
        const pd = rawData(p);
        const l = viewLines(p);
        const stop = l.stop orelse d.buf.total();
        pd.top = std.math.clamp(pd.top, l.first, @max(stop, l.first + 1) - 1);
        pd.view.dirty = true;
        textsync.outOfDate(p);
        syncLineOpts(p) catch {};
        repaint(p);
    }
    texttag.queuePick(w);
}

/// The peers of the text of `w`, with `w`.
pub fn peers(w: *const Widget) []const *Widget {
    return rawData(w).sh.peers.items;
}

/// The data of a peer, for the state of its own view.
pub fn viewData(w: *const Widget) *Data {
    return rawData(w);
}

const Range = struct { a: Pos, z: Pos };

fn rangeLess(_: void, x: Range, y: Range) bool {
    return x.a.lt(y.a);
}

fn cmdDelete(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} delete index1 ?index2 ...?\"", .{w.path});
    // As in Tk, a disabled text reads no index.
    if (disabled(w)) return Value.empty;
    const d = data(w);
    const a = it.alloc();
    var ranges: std.ArrayList(Range) = .empty;
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const p = try getIndex(w, it, argv[i]);
        const z = if (i + 1 < argv.len) try getIndex(w, it, argv[i + 1]) else d.buf.forward(p, 1);
        if (p.lt(z)) try ranges.append(a, .{ .a = p, .z = z });
    }
    sort.stable(Range, ranges.items, {}, rangeLess);
    // Merge the ranges that overlap, then delete from the last range, so
    // that the positions of the earlier ranges stay valid.
    var merged: std.ArrayList(Range) = .empty;
    for (ranges.items) |r| {
        if (merged.items.len > 0 and !merged.items[merged.items.len - 1].z.lt(r.a)) {
            const m = &merged.items[merged.items.len - 1];
            if (m.z.lt(r.z)) m.z = r.z;
        } else try merged.append(a, r);
    }
    var k = merged.items.len;
    while (k > 0) {
        k -= 1;
        deleteRange(w, merged.items[k].a, merged.items[k].z);
    }
    changed(w);
    return Value.empty;
}

// ---- Subcommands ----

fn cmdScan(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    if (argv.len < 5 or argv.len > 6) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scan mark x y\" or \"{s} scan dragto x y ?gain?\"", .{ w.path, w.path });
    // As in Tk, the numbers come before the word.
    var xy: [2]i64 = undefined;
    for (0..2) |k| {
        const t = try it.str(argv[3 + k]);
        xy[k] = std.fmt.parseInt(i64, std.mem.trim(u8, t, " "), 0) catch return options.notInt(it, t);
    }
    var gain: i64 = 10;
    if (argv.len == 6) {
        const t = try it.str(argv[5]);
        gain = std.fmt.parseInt(i64, std.mem.trim(u8, t, " "), 0) catch return options.notInt(it, t);
    }
    const op = try it.str(argv[2]);
    const mark = prefix(op, "mark");
    if (!mark and !prefix(op, "dragto")) return it.fail("bad scan option \"{s}\": must be {s}", .{ op, if (it.tcl9()) "dragto or mark" else "mark or dragto" });
    if (mark and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scan mark x y\" or \"{s} scan dragto x y ?gain?\"", .{ w.path, w.path });
    if (mark) {
        d.scan_xy = xy;
        d.scan_pos = .{ d.vx.pos, d.vy.pos };
        textview.scanMark(w);
        return Value.empty;
    }
    // The view moves by the gain times the move of the pointer. At an
    // edge of the text the mark moves to the pointer, as in Tk, so a drag
    // back moves the view at once.
    textview.sync(w);
    const g: f64 = @floatFromInt(gain);
    for ([2]*scroll.View{ &d.vx, &d.vy }, 0..) |v, k| {
        const delta = g * @as(f64, @floatFromInt(xy[k] - d.scan_xy[k]));
        // The vertical move lays out the display lines that it crosses,
        // as Tk does, in place of their estimated heights.
        const want = if (k == 1) textview.scanY(w, delta) else d.scan_pos[k] - delta;
        const got = v.clampPos(want);
        v.jump(got);
        if (got != want) {
            d.scan_xy[k] = xy[k];
            d.scan_pos[k] = got;
            if (k == 1) textview.scanMark(w);
        }
    }
    repaint(w);
    return Value.empty;
}

const edit_names = [_][]const u8{ "canundo", "canredo", "modified", "redo", "reset", "separator", "undo" };

fn cmdEdit(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const gpa = w.app.gpa;
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} edit option ?arg ...?\"", .{w.path});
    const sub = try it.str(argv[2]);
    const which = unique(&edit_names, sub) orelse return badSub(it, &edit_names, "edit", sub, "canundo, canredo, modified, redo, reset, separator, or undo");
    if (which != 2 and argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} edit {s}\"", .{ w.path, edit_names[which] });
    switch (which) {
        // With -undo 0 the stacks stay, and Tk gives 0 for each.
        0 => return .{ .int = @intFromBool(recordingOn(w) and d.undo.canUndo()) },
        1 => return .{ .int = @intFromBool(recordingOn(w) and d.undo.canRedo()) },
        2 => {
            if (argv.len > 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} edit modified ?boolean?\"", .{w.path});
            if (argv.len == 3) return .{ .int = @intFromBool(d.sh.modified()) };
            const t = try it.str(argv[3]);
            const b = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
            // A set sends `<<Modified>>` only when the flag changes.
            setModified(w, b);
            return Value.empty;
        },
        3, 6 => {
            if (!recordingOn(w)) return Value.empty;
            if (!try undoStep(w, which == 3)) return it.fail("nothing to {s}", .{if (which == 3) "redo" else "undo"});
            if (it.tcl9() and w.alive()) return undoRanges(w);
            return Value.empty;
        },
        4 => {
            d.undo.reset(gpa);
            w.app.historyChanged(w);
            undoStackChanged(w);
            return Value.empty;
        },
        else => {
            d.undo.separator(gpa) catch return error.OutOfMemory;
            return Value.empty;
        },
    }
}

fn recordingOn(w: *Widget) bool {
    return rawData(w).sh.undo_on;
}

pub fn prefix(word: []const u8, full: []const u8) bool {
    return word.len > 0 and word.len <= full.len and std.mem.eql(u8, word, full[0..word.len]);
}

/// The unique entry of `names` that starts with `word`, or null.
/// The error of a word that is no subcommand of `WHAT`, as
/// Tcl_GetIndexFromObj gives it: "ambiguous" for an empty word or a
/// prefix of more than one name, and the code TCL LOOKUP INDEX.
pub fn badSub(it: *ztcl.Interp, names: []const []const u8, comptime what: []const u8, word: []const u8, comptime list: []const u8) ztcl.Error {
    var n: usize = 0;
    for (names) |name| {
        if (prefix(word, name)) n += 1;
    }
    const kind = if (word.len == 0 or n > 1) "ambiguous" else "bad";
    return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", what ++ " option", word }, "{s} " ++ what ++ " option \"{s}\": must be " ++ list, .{ kind, word });
}

pub fn unique(names: []const []const u8, word: []const u8) ?usize {
    var found: ?usize = null;
    for (names, 0..) |n, i| {
        if (std.mem.eql(u8, n, word)) return i;
        if (prefix(word, n)) {
            if (found != null) return null;
            found = i;
        }
    }
    return found;
}

const count_names = [_][]const u8{ "-chars", "-displaychars", "-displayindices", "-displaylines", "-indices", "-lines", "-update", "-xpixels", "-ypixels" };

fn countOne(w: *Widget, which: usize, p: Pos, z: Pos) i64 {
    const d = data(w);
    switch (which) {
        0, 1, 2, 4 => {
            const lo = if (z.lt(p)) z else p;
            const hi = if (z.lt(p)) p else z;
            var n: i64 = @intCast(d.buf.charsBetween(lo, hi));
            if ((which == 1 or which == 2) and d.buf.tags.anyElide()) {
                // The display counts leave out the elided characters, and
                // `-displaychars` the embeds.
                n = 0;
                var q = lo;
                while (q.lt(hi)) : (q = d.buf.forward(q, 1)) {
                    if (!hidden(w, q, if (which == 1) .both else .elided)) n += 1;
                }
            } else if (which < 2) for (d.embeds.items) |e| {
                // `-chars` and `-displaychars` leave out the embeds.
                if (!e.pos.lt(lo) and e.pos.lt(hi)) n -= 1;
            };
            return if (z.lt(p)) -n else n;
        },
        3 => return textview.displayLines(w, p, z),
        5 => return @as(i64, z.line) - @as(i64, p.line),
        7 => {
            w.app.ensureStyle(w);
            return @as(i64, textview.xOf(w, z)) - textview.xOf(w, p);
        },
        8 => {
            w.app.ensureStyle(w);
            return textview.yOf(w, z) - textview.yOf(w, p);
        },
        else => return 0,
    }
}

fn cmdCount(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} count ?-option value ...? index1 index2\"", .{w.path});
    const a = it.alloc();
    const p = try getIndex(w, it, argv[argv.len - 2]);
    const z = try getIndex(w, it, argv[argv.len - 1]);
    var out: std.ArrayList(Value) = .empty;
    for (argv[2 .. argv.len - 2]) |o| {
        const s = try it.str(o);
        const which = unique(&count_names, s) orelse return it.fail("bad option \"{s}\"{s} must be -chars, -displaychars, -displayindices, -displaylines, -indices, -lines, -update, -xpixels, or -ypixels", .{ s, if (it.tcl9()) ":" else "" });
        if (which == 6) {
            // `-update` brings the heights of the range up to date first.
            textview.measureRange(w, @min(p.line, z.line), @max(p.line, z.line));
            continue;
        }
        try out.append(a, .{ .int = countOne(w, which, p, z) });
    }
    if (out.items.len == 0) return .{ .int = countOne(w, 0, p, z) };
    if (out.items.len == 1) return out.items[0];
    return try ztcl.value.newList(a, out.items);
}

fn cmdGet(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const a = it.alloc();
    var i: usize = 2;
    var disp = false;
    while (i + 1 < argv.len) {
        const s = try it.str(argv[i]);
        if (std.mem.eql(u8, s, "--")) {
            i += 1;
            break;
        }
        if (s.len > 1 and prefix(s, "-displaychars")) {
            disp = true;
            i += 1;
            continue;
        }
        break;
    }
    if (i >= argv.len) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} get ?-displaychars? ?--? index1 ?index2 ...?\"", .{w.path});
    var parts: std.ArrayList(Value) = .empty;
    while (i < argv.len) : (i += 2) {
        const p = try getIndex(w, it, argv[i]);
        const z = if (i + 1 < argv.len) try getIndex(w, it, argv[i + 1]) else d.buf.forward(p, 1);
        // A range that does not go forward gives no part.
        if (!p.lt(z)) continue;
        var out: std.ArrayList(u8) = .empty;
        if (disp and d.buf.tags.anyElide()) {
            // `-displaychars` leaves out the elided characters.
            var q = p;
            while (q.lt(z)) {
                const e = d.buf.forward(q, 1);
                if (!hidden(w, q, .both)) try d.buf.get(q, e, &out, a);
                q = e;
            }
        } else try textembed.getText(w, p, z, &out, a);
        try parts.append(a, .{ .str = out.items });
    }
    if (parts.items.len == 0) return Value.empty;
    if (parts.items.len == 1) return parts.items[0];
    return try ztcl.value.newList(a, parts.items);
}

const mark_names = [_][]const u8{ "gravity", "names", "next", "previous", "set", "unset" };

fn cmdMark(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const a = it.alloc();
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} mark option ?arg ...?\"", .{w.path});
    const sub = try it.str(argv[2]);
    const which = unique(&mark_names, sub) orelse return badSub(it, &mark_names, "mark", sub, "gravity, names, next, previous, set, or unset");
    switch (which) {
        0 => {
            if (argv.len != 4 and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} mark gravity markName ?gravity?\"", .{w.path});
            const name = try it.str(argv[3]);
            const m = d.buf.marks.getPtr(name) orelse return it.fail("there is no mark named \"{s}\"", .{name});
            if (argv.len == 4) return .{ .str = if (m.gravity == .left) "left" else "right" };
            const g = try it.str(argv[4]);
            const gravity: buffer.Gravity = if (prefix(g, "left")) .left else if (prefix(g, "right")) .right else return it.fail("bad mark gravity \"{s}\": must be left or right", .{g});
            // As in Tk, the mark is set again: it goes before the other
            // marks at its index.
            d.buf.setMark(name, m.pos, gravity) catch return error.OutOfMemory;
            return Value.empty;
        },
        1 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} mark names\"", .{w.path});
            var out: std.ArrayList(Value) = .empty;
            for (d.buf.marks.keys()) |k| try out.append(a, .{ .str = try a.dupe(u8, k) });
            return try ztcl.value.newList(a, out.items);
        },
        2, 3 => {
            const word = if (which == 2) "next" else "previous";
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} mark {s} index\"", .{ w.path, word });
            const s = try it.str(argv[3]);
            const from = d.buf.getMark(s);
            const p = if (from) |m| m.pos else try getIndex(w, it, argv[3]);
            const found = if (which == 2) d.buf.nextMark(p, from) else d.buf.prevMark(p, from);
            return if (found) |n| .{ .str = try a.dupe(u8, n) } else Value.empty;
        },
        4 => {
            if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} mark set markName index\"", .{w.path});
            const name = try it.str(argv[3]);
            var p = try getIndex(w, it, argv[4]);
            // The mark `insert` stays before the last newline.
            if (std.mem.eql(u8, name, "insert") and p.line >= d.buf.lineCount()) p = d.buf.last();
            if (std.mem.eql(u8, name, "insert")) if (d.buf.getMark("insert")) |m| textdebug.insertMoved(w, m.pos, p);
            d.buf.setMark(name, p, null) catch return it.fail("out of memory", .{});
            if (std.mem.eql(u8, name, "insert")) repaint(w);
            return Value.empty;
        },
        else => {
            for (argv[3..]) |v| d.buf.unsetMark(try it.str(v));
            return Value.empty;
        },
    }
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const eq = std.mem.eql;
    if (eq(u8, sub, "index")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} index index\"", .{w.path});
        return try posValue(w, it, try getIndex(w, it, argv[2]));
    }
    if (eq(u8, sub, "compare")) {
        if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} compare index1 op index2\"", .{w.path});
        const p = try getIndex(w, it, argv[2]);
        const z = try getIndex(w, it, argv[4]);
        const op = try it.str(argv[3]);
        const o = p.order(z);
        const r = if (eq(u8, op, "<")) o == .lt else if (eq(u8, op, "<=")) o != .gt else if (eq(u8, op, "==")) o == .eq else if (eq(u8, op, ">=")) o != .lt else if (eq(u8, op, ">")) o == .gt else if (eq(u8, op, "!=")) o != .eq else return it.fail("bad comparison operator \"{s}\": must be <, <=, ==, >=, >, or !=", .{op});
        return .{ .int = @intFromBool(r) };
    }
    if (eq(u8, sub, "count")) return try cmdCount(w, it, argv);
    if (eq(u8, sub, "delete")) return try cmdDelete(w, it, argv);
    if (eq(u8, sub, "get")) return try cmdGet(w, it, argv);
    if (eq(u8, sub, "insert")) {
        if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} insert index chars ?tagList chars tagList ...?\"", .{w.path});
        const p = try getIndex(w, it, argv[2]);
        if (disabled(w)) return Value.empty;
        _ = try insertChars(w, p, argv[3..], it);
        return Value.empty;
    }
    if (eq(u8, sub, "mark")) return try cmdMark(w, it, argv);
    if (eq(u8, sub, "tag")) return try texttag.cmdTag(w, it, argv);
    if (eq(u8, sub, "replace")) {
        if (argv.len < 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} replace index1 index2 chars ?tagList chars tagList ...?\"", .{w.path});
        const p = try getIndex(w, it, argv[2]);
        const z = try getIndex(w, it, argv[3]);
        if (z.lt(p)) return it.fail("index \"{s}\" before \"{s}\" in the text", .{ try it.str(argv[3]), try it.str(argv[2]) });
        if (disabled(w)) return Value.empty;
        // The delete and the insert are one action of the undo stack, with
        // a separator before it (text.test 8.24). As in Tk, a `replace`
        // after a `replace` has no separator, so an undo takes both.
        const d = data(w);
        if (recording(w) and autoSep(w) and d.undo.last != .replace) d.undo.separator(w.app.gpa) catch {};
        const was = d.compound;
        d.compound = true;
        defer {
            d.compound = was;
            if (recording(w)) d.undo.last = .replace;
        }
        // An insert cursor inside the range keeps its count of characters
        // from the start, at most to the end of the new text, as in Tk.
        const ins = d.buf.getMark("insert").?.pos;
        // The characters of embeds do not count.
        const keep: ?u64 = if (p.lt(ins) and ins.lt(z)) @intCast(countOne(w, 0, p, ins)) else null;
        deleteRange(w, p, z);
        const c = d.buf.clamp(p);
        const from = if (c.line >= d.buf.lineCount()) d.buf.last() else c;
        const end = try insertChars(w, from, argv[4..], it);
        if (keep) |n| {
            // The count is from the index of the command, also when a
            // delete up to the end moved the new text one line up.
            const at = d.buf.forward(p, @min(n, d.buf.charsBetween(from, end)));
            d.buf.setMark("insert", at, null) catch return error.OutOfMemory;
        }
        return Value.empty;
    }
    if (eq(u8, sub, "xview") or eq(u8, sub, "yview")) return try textview.cmdView(w, it, argv, if (sub[0] == 'x') 0 else 1);
    if (eq(u8, sub, "see")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} see index\"", .{w.path});
        textview.see(w, try getIndex(w, it, argv[2]));
        return Value.empty;
    }
    if (eq(u8, sub, "bbox") or eq(u8, sub, "dlineinfo")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} index\"", .{ w.path, sub });
        return try textview.cmdBox(w, it, try getIndex(w, it, argv[2]), sub[0] == 'd');
    }
    if (eq(u8, sub, "sync")) return try textsync.cmdSync(w, it, argv);
    if (eq(u8, sub, "edit")) return try cmdEdit(w, it, argv);
    if (eq(u8, sub, "search")) {
        return try textsearch.cmdSearch(w, it, argv);
    }
    if (eq(u8, sub, "dump")) return try textsearch.cmdDump(w, it, argv);
    if (eq(u8, sub, "debug")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} debug boolean\"", .{w.path});
        // The flag is global, as in Tk: each text traces.
        if (argv.len == 2) return .{ .int = @intFromBool(textdebug.enabled) };
        const t = try it.str(argv[2]);
        // Tcl_GetBooleanFromObj takes a number too: 0 is false.
        const as_num = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " \t\n")) catch null;
        textdebug.enabled = options.parseBool(t) orelse if (as_num) |n| (n != 0) else return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        return Value.empty;
    }
    if (eq(u8, sub, "scan")) return try cmdScan(w, it, argv);
    if (eq(u8, sub, "pendingsync")) return try textsync.cmdPending(w, it, argv);
    // `locale index` of Tk 9.1: the -locale of the tag of the highest
    // priority at the index that has one, else the -locale of the widget.
    if (eq(u8, sub, "locale") and it.tcl9()) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} locale index\"", .{w.path});
        const p = try getIndex(w, it, argv[2]);
        const slot = options.get(w, "-locale");
        var loc: []const u8 = if (slot.value == .text) slot.value.text else slot.text;
        for (data(w).buf.tags.order.items) |t| {
            const i = @backingInt(tags_mod.Opt.locale);
            if (t.text[i].len > 0 and t.has(p)) loc = t.text[i];
        }
        return .{ .str = try it.alloc().dupe(u8, loc) };
    }
    if (eq(u8, sub, "window")) return try textembed.cmdEmbed(w, it, argv, .window);
    if (eq(u8, sub, "image")) return try textembed.cmdEmbed(w, it, argv, .image);
    if (eq(u8, sub, "peer")) return try cmdPeer(w, it, argv);
    return null;
}

/// `peer`: `names` gives an empty list, and `create` gives the message
/// of a limit, since ztk has no peers.
fn cmdPeer(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} peer option ?arg ...?\"", .{w.path});
    const sub = try it.str(argv[2]);
    const which = unique(&.{ "create", "names" }, sub) orelse return badSub(it, &.{ "create", "names" }, "peer", sub, "create or names");
    const sh = rawData(w).sh;
    if (which == 1) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} peer names\"", .{w.path});
        // The other peers, in the order of their creation.
        var names: std.ArrayList(Value) = .empty;
        for (sh.peers.items) |p| if (p != w) try names.append(it.alloc(), .{ .str = p.path });
        return try ztcl.value.newList(it.alloc(), names.items);
    }
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} peer create pathName ?-option value ...?\"", .{w.path});
    // `text pathName ?-option value ...?`, with the shared state of `w`.
    // The undo options are of the shared text: the new peer starts with
    // the values of `w`, before the options of the script.
    const args = try it.alloc().alloc(Value, argv.len - 2 + 2 * shared_opts.len);
    args[0] = .{ .str = "text" };
    args[1] = argv[3];
    var n: usize = 2;
    inline for (shared_opts) |name| {
        const s = options.get(w, name);
        if (s.set) {
            args[n] = .{ .str = name };
            args[n + 1] = .{ .str = s.text };
            n += 2;
        }
    }
    @memcpy(args[n..][0 .. argv.len - 4], argv[4..]);
    const words = args[0 .. n + argv.len - 4];
    peer_of = sh;
    peer_from = w;
    defer peer_of = null;
    defer peer_from = null;
    return try widget.classCommand(&class)(it, words, null);
}

pub fn register(app: *App) !void {
    try app.it.register("text", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::text`.
    try app.it.register("tk::text", widget.classCommand(&class));
    try app.classes.put(app.gpa, "text", &class);
    try textbind.register(app);
}

/// The views that a finger drags (`gesture.zig`).
fn pan(w: *Widget, _: i32, _: i32) ?scroll.Pan {
    textview.sync(w);
    const d = data(w);
    return .{ .x = &d.vx, .y = &d.vy, .layout = d.embeds.items.len > 0 and textembed.windowCount(w) > 0 };
}
