//! `ttk::combobox`: a `ttk::entry` with a drop-down list of `-values`.
//! The entry code (`widgets/entry.zig`) has the text, the editing, and
//! an arrow on the right (the flag `combo` of its data). This file has
//! `current` and `set`, and the drop-down list.
//!
//! The list is a popover that the toplevel paints over its widgets after
//! them (part `::popdown`, with the rows in parts `::item` and
//! `::item-active`). It shows below the combobox, or above it when the
//! window has no room below. The list is as wide as its widest row, and at
//! least as wide as the field. It moves to the left at the right edge of
//! the window, and a row that is wider than the window ends with an
//! ellipsis. The rows are measured one time when the list opens
//! (`listwidth.zig`), and again after a change of `-values` or of the font
//! of the rows. While the list is open, the combobox holds
//! the grab, so each pointer event of the window goes to its bindings.
//! During the grab the coordinates of a pointer event are those of the
//! combobox, and `::ztk::priv::combo` finds the row under the pointer. The list opens and closes with a fade and
//! a slide of 6 logical pixels. The two paints at the ends of the move go
//! to the render thread as a frame animation. A close keeps the list in
//! the frame until the end of its move, and a native timer removes it.
//! Only one list is open in the program at a time.
//!
//! On a phone (`ztk::platform form` gives `phone`) the list is a sheet:
//! it rises from the bottom edge of the window at the full width of the
//! window (part `::sheet`), over a scrim that dims the window (part
//! `::scrim`), with rows of the height of `::item`, `min-height`
//! included. A tap on a row selects it, and a tap on the scrim closes the
//! sheet, as a press outside the list closes it on a desktop. The sheet
//! takes at most 60 percent of the window and scrolls as the list does
//! (docs/dev/mobile-widgets.md). When the sheet would cover the combobox,
//! the widgets of the window move up with the sheet (`lift`), so the
//! field stays in view above it, and move back down when it closes. The
//! sheet, the scrim, and the widgets paint at each frame of the move from
//! one clock, so they move together.
//!
//! In the themes of Tk, or with the style option `-popdown window`, the
//! list is the popdown window of Tk in place of the drawn list: the
//! toplevel `CB.popdown` with a listbox, from `library/combobox.tcl`.
//!
//! With `Platform.hasNativeLists` (Android) the list is a native menu in
//! place of the popover: `::ztk::priv::combo_list` makes the menu
//! `.ztk_combo_list` with a radio entry for each value, the current one
//! selected, and posts it below the combobox with `tk_popup`. A tap on an
//! entry selects its row as a click on a drawn row does.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const path = @import("../path.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const loop_mod = @import("../loop.zig");
const style_mod = @import("../style.zig");
const ttk = @import("widgets.zig");
const entry = @import("../widgets/entry.zig");
const App = @import("../app.zig").App;
const Detail = @import("../a11y.zig").Detail;
const popover = @import("../popover.zig");
const listwidth = @import("listwidth.zig");
const font_mod = @import("../text/font.zig");
const ttk_style = @import("style.zig");
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const s = ttk.s;

/// The open list of the program.
pub const Popdown = struct {
    widget: ?*Widget = null,
    /// The highlighted row, or -1.
    active: i32 = -1,
    /// The first row that shows.
    top: i32 = 0,
    /// The start of the open or the close move.
    move_us: i64 = 0,
    closing: bool = false,
    timer: ?loop_mod.TimerId = null,
    /// A press opened the list and the button is still down.
    drag: bool = false,
    /// The list or a readonly field used the last press. The drag and the
    /// release after it are no drag of the entry, also when the press
    /// closed the list.
    held: bool = false,
    /// The width of the widest row. Null: not measured yet.
    fit: ?Fit = null,
};

/// The width of the widest row of the open list, in logical pixels, and
/// what it depends on: the fonts of a row and of the active row, and the
/// width where the measure stopped.
const Fit = struct {
    width: i32,
    font: ?*const font_mod.Font,
    active_font: ?*const font_mod.Font,
    limit: i32,
};

const move_dur_us: i64 = 150_000;
const slide: f32 = 6;

const specs = options.withHidden(&([_]Spec{
    s("-height", "height", "Height", .string, "10"),
    s("-postcommand", "postCommand", "PostCommand", .script, ""),
    .{ .name = "-values", .db_name = "values", .db_class = "Values", .type = .string, .default = "", .check = checkValues },
} ++ ttk.entry_common ++ entry.ttk_addition_specs), &entry.specs);

const subs = [_][]const u8{ "bbox", "cget", "configure", "current", "delete", "get", "icursor", "identify", "index", "insert", "instate", "selection", "state", "set", "validate", "xview" };

const base: widget.Class = blk: {
    var c = entry.class;
    c.role = "combo box";
    c.access = access;
    c.init = init;
    c.teardown = teardown;
    c.configured = configured;
    c.subcommand = subcommand;
    c.idle_wheel = idleWheel;
    break :blk c;
};

pub const class = ttk.ordered9(ttk.derive(base, "ttk::combobox", "TCombobox", specs, &subs, ""), &.{ "-height", "-postcommand", "-values", "-exportselection", "-font", "-invalidcommand", "-justify", "-locale", "-placeholder", "-show", "-state", "-textvariable", "-validate", "-validatecommand", "-width", "-xscrollcommand", "-background", "-foreground", "-placeholderforeground", "-takefocus", "-cursor", "-style", "-class" });

/// The wheel over a closed combobox does nothing, except with the popdown
/// window of Tk, where it steps the value.
fn idleWheel(w: *Widget, script: []const u8) bool {
    // The binding that `register` makes, not one of the app.
    if (!std.mem.startsWith(u8, script, "if {![::ztk::priv::combo wheel %W %D]} {")) return false;
    const pd = &w.app.popdown;
    return !(pd.widget == w and !pd.closing) and !tkPopdown(w);
}

fn init(w: *Widget) anyerror!void {
    try entry.init(w);
    entry.dataOf(w).combo = true;
}

/// A `-values` text that is not a list is an error. The check runs in the
/// parse step, so a bad text never reaches the slot. Tk does the same:
/// ttkEntry.c, ComboboxCurrentCommand and the option table of the widget
/// read `-values` with Tcl_ListObjLength, which sets TCL VALUE LIST.
fn checkValues(_: *const Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    _ = try it.list(.{ .str = text });
}

fn teardown(w: *Widget) void {
    const pd = &w.app.popdown;
    if (pd.widget == w) clear(w.app);
    entry.teardown(w);
}

/// New values of the open list have a new width.
fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const pd = &w.app.popdown;
    if (pd.widget == w) for (changed) |i| {
        if (std.mem.eql(u8, w.class.specs[i].name, "-values")) pd.fit = null;
    };
    return entry.configured(w, changed);
}

fn values(w: *Widget) ztcl.Error![]const Value {
    const t = options.get(w, "-values").text;
    if (t.len == 0) return &.{};
    return w.app.it.list(.{ .str = t });
}

/// `entry.Data.e_index` of a combobox whose text is not in `-values`.
const no_index = std.math.maxInt(usize);

/// The index of the text in `-values`, or -1. The last index stays while
/// its value is the text, so two equal values keep their own index. Else
/// the first equal value counts, and it is the new last index, as in wish.
fn currentIndex(w: *Widget) ztcl.Error!i64 {
    const it = w.app.it;
    const d = entry.dataOf(w);
    const text = d.edit.text();
    const list = try values(w);
    if (d.e_index < list.len and std.mem.eql(u8, try it.str(list[d.e_index]), text)) return @intCast(d.e_index);
    d.e_index = no_index;
    for (list, 0..) |v, i| if (std.mem.eql(u8, try it.str(v), text)) {
        d.e_index = i;
        return @intCast(i);
    };
    return -1;
}

fn access(w: *Widget, a: std.mem.Allocator, d: *Detail) anyerror!void {
    try entry.access(w, a, d);
    d.popup = "listbox";
    const pd = &w.app.popdown;
    d.expanded = pd.widget == w and !pd.closing;
    // The popdown window of the themes of Tk is a toplevel with a listbox.
    for (w.children.items) |c| {
        if (c.alive() and c.isToplevel() and std.mem.eql(u8, c.name(), "popdown") and !w.app.wmOf(c).withdrawn) d.expanded = true;
    }
}

/// The rows in view of the open list, and its box in the coordinates of
/// the combobox.
pub fn accessList(w: *Widget, a: std.mem.Allocator, d: *Detail) !geom.Rect {
    const pd = &w.app.popdown;
    const list = try values(w);
    const cur = try currentIndex(w);
    const g = geo(w, list);
    var i: i32 = pd.top;
    while (i < pd.top + g.rows and i < list.len) : (i += 1) {
        if (i == pd.active) d.active = d.items.items.len;
        try d.items.append(a, .{
            .key = try std.fmt.allocPrint(a, "{d}", .{i}),
            .role = "option",
            .name = try w.app.it.str(list[@intCast(i)]),
            .rect = .{ .x = 0, .y = g.pad + (i - pd.top) * g.row_h, .w = g.box.w, .h = g.row_h },
            .selected = i == cur,
            .pos = @intCast(i + 1),
            .size = list.len,
        });
    }
    return g.box;
}

/// Selects a row of the open list, as a click on it does.
pub fn pickRow(w: *Widget, row: i32) ztcl.Error!void {
    try select(w, row);
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "current")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} current ?newIndex?\"", .{w.path});
        if (argv.len == 2) {
            const i = try currentIndex(w);
            // Tk 9.1 gives the empty string for no current value.
            if (i < 0 and it.tcl9()) return Value.empty;
            return .{ .int = i };
        }
        const list = try values(w);
        const t = try it.str(argv[2]);
        // ttkEntry.c, ComboboxCurrentCommand: the name `end` or a unique
        // prefix of it (Tcl_GetIndexFromObj) is the last index; an empty
        // list gives the message of INDEX_END and the code IDX_RANGE.
        const is_end = t.len > 0 and std.mem.startsWith(u8, "end", t);
        // Tk 9.1 reads the empty index as before the first value.
        // Tk 9.1 reads an index as TkGetIntForIndex does: `end-1` and an
        // integer too big for 64 bits are out of range, not bad.
        const last = @as(i64, @intCast(list.len)) - 1;
        const i: i64 = if (is_end) last else if (it.tcl9()) options.managedIndex9(t, last) orelse
            return it.failCode("TTK COMBOBOX IDX_VALUE", "bad index \"{s}\"", .{t}) else std.fmt.parseInt(i64, std.mem.trim(u8, t, " "), 0) catch
            return it.failCode("TTK COMBOBOX IDX_VALUE", "Incorrect index {s}", .{t});
        if (i < 0 or i >= list.len) {
            if (is_end) return it.failCode("TTK COMBOBOX IDX_RANGE", "index \"end\" out of range", .{});
            // Tk 9 puts the index in quotes, as for `end`.
            if (it.tcl9()) return it.failCode("TTK COMBOBOX IDX_RANGE", "index \"{s}\" out of range", .{t});
            return it.failCode("TTK COMBOBOX IDX_RANGE", "Index {s} out of range", .{t});
        }
        const d = entry.dataOf(w);
        d.e_index = @intCast(i);
        d.var_failed = false;
        entry.valueChanged(w, try it.alloc().dupe(u8, try it.str(list[@intCast(i)])));
        // An error of a trace of -textvariable is the error of `current`,
        // as in wish. The value stays.
        try entry.checkEdit(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "set")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set value\"", .{w.path});
        entry.valueChanged(w, try it.alloc().dupe(u8, try it.str(argv[2])));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "identify")) {
        const x = try it.int(argv[2]);
        const y = try it.int(argv[3]);
        w.app.ensureStyle(w);
        // The margin around the field has no element.
        const f = entry.frameRect(w);
        if (x < f.x or y < f.y or x >= f.x + f.w or y >= f.y + f.h) return Value.empty;
        const ar = entry.areas(w, &w.style);
        if (ar.arrow) |r| if (x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h) return .{ .str = "downarrow" };
        return .{ .str = "textarea" };
    }
    return entry.subcommand(w, it, argv);
}

// ---- The arrow ----

/// Paints the arrow of a combobox: a chevron that points down, or up
/// while the list is open.
pub fn paintArrow(w: *Widget, b: *scene.Builder, r: geom.Rect, slot: *paint.PartAnim) !void {
    const d = entry.dataOf(w);
    const open = w.app.popdown.widget == w and !w.app.popdown.closing;
    const st = entry.partStyleAs(w, "arrow", slot, d.hover == .buttondown, open);
    const inner: geom.Rect = .{ .x = r.x + 2, .y = r.y + 2, .w = @max(r.w - 4, 0), .h = @max(r.h - 4, 0) };
    try paint.styledBox(b, inner, &st);
    const cx = @as(f32, @floatFromInt(r.x)) + @as(f32, @floatFromInt(r.w)) / 2;
    const cy = @as(f32, @floatFromInt(r.y)) + @as(f32, @floatFromInt(r.h)) / 2;
    const k = std.math.clamp(@as(f32, @floatFromInt(@min(r.w, r.h))) * 0.16, 2.5, 5);
    const dy: f32 = if (open) -k / 2 else k / 2;
    var sh: path.Shape = .{};
    defer sh.deinit(w.app.gpa);
    try sh.stroke(w.app.gpa, &.{ .{ .x = cx - k, .y = cy - dy }, .{ .x = cx, .y = cy + dy }, .{ .x = cx + k, .y = cy - dy } }, 1.5, true);
    try paint.fillShape(b, &sh, st.color, st.opacity);
}

// ---- The list ----

const Geo = struct {
    /// The box of the list, in the coordinates of the combobox.
    box: geom.Rect,
    row_h: i32,
    rows: i32,
    pad: i32,
    above: bool,
    /// The move of the text of a row to the right, so that it starts at
    /// the x of the text of the field. Below 0: to the left, by at most
    /// half of the padding of the row.
    lead: i32 = 0,
    /// The list is the sheet of a phone.
    sheet: bool = false,
};

/// True when the list opens as a sheet: on a phone.
fn sheetMode(app: *App) bool {
    return std.mem.eql(u8, @import("../wm.zig").formName(app), "phone");
}

/// The offset of a widget in its toplevel.
fn offsetIn(w: *Widget) geom.Point {
    var p: geom.Point = .{};
    var n: ?*Widget = w;
    while (n) |x| : (n = x.parent) {
        if (x.isToplevel()) break;
        p.x +|= x.geom.x;
        p.y +|= x.geom.y;
    }
    return p;
}

fn rowsWanted(w: *Widget, count: usize) i32 {
    const h = std.fmt.parseInt(i32, options.get(w, "-height").text, 0) catch 10;
    const limit: i32 = if (h > 0) h else 10;
    return @min(limit, @as(i32, @intCast(@min(count, max_rows))));
}

/// The most rows that the list shows and measures.
const max_rows = 10000;

/// The width of the widest row, at most `limit`: from the last measure
/// when the list, the fonts, and the limit are the same.
fn rowsWidth(w: *Widget, list: []const Value, item: *const style_mod.Style, active: *const style_mod.Style, limit: i32) i32 {
    const app = w.app;
    const pd = &app.popdown;
    const font = paint.measureFont(app, item.font);
    const active_font = paint.measureFont(app, active.font);
    if (pd.widget == w) if (pd.fit) |f| if (f.font == font and f.active_font == active_font and f.limit == limit) return f.width;
    const rows = list[0..@min(list.len, max_rows)];
    var width = listwidth.widest(app, item.font, rows, limit) catch return 0;
    if (active_font != font) width = @max(width, listwidth.widest(app, active.font, rows, limit) catch return 0);
    if (pd.widget == w) pd.fit = .{ .width = width, .font = font, .active_font = active_font, .limit = limit };
    return width;
}

fn geo(w: *Widget, list: []const Value) Geo {
    const app = w.app;
    app.ensureStyle(w);
    const sheet = sheetMode(app);
    const st = app.styles.compute(w, if (sheet) "sheet" else "popdown", &w.style, app.env);
    const item = app.styles.compute(w, "item", &w.style, app.env);
    const ins = paint.insets(&st);
    const item_ins = paint.insets(&item);
    // `min-height` of the rows: 44 on a touch screen.
    const row_h = @max(paint.lineHeight(app, item.font) + item_ins.vertical(), item.min_height, 1);
    var rows = rowsWanted(w, list.len);
    const top = w.toplevel();
    const off = offsetIn(w);
    if (sheet) {
        // The sheet: the full width of the window, on its bottom edge,
        // with at most 60 percent of its height.
        const most = @max(@divTrunc(@divTrunc(top.geom.h * 6, 10) - ins.vertical(), row_h), 1);
        rows = @min(rows, most);
        const sh = rows * row_h + ins.vertical();
        return .{ .box = .{ .x = -off.x, .y = top.geom.h - off.y - sh, .w = top.geom.w, .h = sh }, .row_h = row_h, .rows = rows, .pad = ins.top, .above = true, .sheet = true };
    }
    const h = rows * row_h + ins.vertical();
    const gap: i32 = 4;
    // The list goes under the field, inside the margin of the combobox.
    const f = entry.frameRect(w);
    const active = app.styles.compute(w, "item-active", &w.style, app.env);
    const lead = @max(entry.areas(w, &w.style).content.x - f.x - ins.left - item_ins.left, -@divTrunc(item_ins.left, 2));
    const around = ins.horizontal() + @max(item_ins.horizontal(), paint.insets(&active).horizontal()) + lead;
    const least = @max(f.w, 60);
    if (popover.active(app)) {
        // The list is a popup (`popover.zig`): the backend places it
        // below the field, or above it when the screen has no room below.
        const area: geom.Rect = blk: {
            const win = app.winOf(top) orelse break :blk .{ .w = top.geom.w };
            break :blk app.platform.popupArea(win, .{ .x = off.x + f.x, .y = off.y + f.y }) orelse .{ .w = top.geom.w };
        };
        const want = around +| rowsWidth(w, list, &item, &active, area.w - around);
        var box: geom.Rect = .{ .x = f.x, .y = f.y + f.h + gap, .w = @max(least, @min(want, area.w)), .h = h };
        var up = false;
        if (app.popdown.widget == w) if (popover.boxAt(app, .list, top, anchorOf(w))) |pb| {
            box.x = pb.x - off.x;
            box.y = pb.y - off.y;
            up = box.y < f.y;
            // The popup keeps its place when new values make it wider.
            box.w = @min(box.w, @max(area.x + area.w - pb.x, pb.w));
        };
        return .{ .box = box, .row_h = row_h, .rows = rows, .pad = ins.top, .above = up, .lead = lead };
    }
    var y = f.y + f.h + gap;
    var above = false;
    if (off.y + y + h > top.geom.h - gap and off.y - gap - h >= gap) {
        y = f.y - gap - h;
        above = true;
    }
    const room = top.geom.w - 2 * gap;
    const bw = @max(least, @min(around +| rowsWidth(w, list, &item, &active, room - around), room));
    const x = std.math.clamp(f.x, -off.x + gap, @max(top.geom.w - off.x - bw - gap, -off.x + gap));
    return .{ .box = .{ .x = x, .y = y, .w = bw, .h = h }, .row_h = row_h, .rows = rows, .pad = ins.top, .above = above, .lead = lead };
}

/// The row at a point in the coordinates of the combobox, or null.
fn rowAt(g: Geo, top: i32, count: usize, x: i32, y: i32) ?i32 {
    const r = g.box;
    if (x < r.x or x >= r.x + r.w or y < r.y + g.pad or g.row_h <= 0) return null;
    const k = @divFloor(y - r.y - g.pad, g.row_h);
    if (k < 0 or k >= g.rows) return null;
    const i = top + k;
    if (i >= count) return null;
    return i;
}

fn inBox(g: Geo, x: i32, y: i32) bool {
    const r = g.box;
    return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h;
}

fn repaint(w: *Widget) void {
    if (!w.alive()) return;
    w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    entry.changed(w);
}

/// Keeps the active row in the shown rows.
fn reveal(pd: *Popdown, rows: i32, count: usize) void {
    const n: i32 = @intCast(@min(count, max_rows));
    if (pd.active >= 0) {
        if (pd.active < pd.top) pd.top = pd.active;
        if (pd.active >= pd.top + rows) pd.top = pd.active - rows + 1;
    }
    pd.top = std.math.clamp(pd.top, 0, @max(n - rows, 0));
}

fn post(w: *Widget) ztcl.Error!void {
    const app = w.app;
    if (w.state.disabled) return;
    const cmd = options.get(w, "-postcommand");
    if (cmd.text.len > 0) app.callbackWith(options.scriptOf(cmd), "");
    if (!w.alive()) return;
    const count = (try values(w)).len;
    if (count == 0) return;
    // A phone gets the sheet, also where the platform has native lists.
    if (app.platform.hasNativeLists() and !sheetMode(app)) {
        const script = try std.fmt.allocPrint(app.gpa, "::ztk::priv::combo_list {s}", .{w.path});
        defer app.gpa.free(script);
        app.callback(script);
        return;
    }
    const pd = &app.popdown;
    const now = app.platform.nowUs();
    // An open during a close of the same list starts from the shown point.
    var start = now;
    if (pd.widget == w and pd.closing) start = now - (move_dur_us - @min(now - pd.move_us, move_dur_us));
    clear(app);
    const cur = try currentIndex(w);
    pd.* = .{ .widget = w, .active = @intCast(@max(cur, 0)), .move_us = start };
    reveal(pd, rowsWanted(w, count), count);
    app.grab = .{ .widget = w, .global = false };
    w.state.pressed = true;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    repaint(w);
}

/// Starts the close move of the open list.
pub fn unpost(app: *App) void {
    const pd = &app.popdown;
    const w = pd.widget orelse return;
    if (pd.closing) return;
    if (app.grab.widget == w) app.grab.widget = null;
    w.state.pressed = false;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    if (anim.reduced(app)) {
        clear(app);
        repaint(w);
        return;
    }
    // A close that starts during the open move starts from the shown point.
    const now = app.platform.nowUs();
    const since = @min(now - pd.move_us, move_dur_us);
    pd.move_us = now - (move_dur_us - since);
    pd.closing = true;
    pd.drag = false;
    pd.timer = app.loop.addNative(move_dur_us - (now - pd.move_us), finish, app) catch null;
    repaint(w);
}

fn finish(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const pd = &app.popdown;
    pd.timer = null;
    if (!pd.closing) return;
    const w = pd.widget orelse return;
    clear(app);
    repaint(w);
}

/// Removes the list at once.
fn clear(app: *App) void {
    const pd = &app.popdown;
    if (pd.timer) |id| _ = app.loop.cancel(id);
    if (pd.widget) |w| {
        if (app.grab.widget == w) app.grab.widget = null;
        w.state.pressed = false;
        if (w.alive()) w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    }
    pd.* = .{ .held = pd.held };
}

/// Sets the text from a row, closes the list, and sends `<<ComboboxSelected>>`.
fn select(w: *Widget, row: i32) ztcl.Error!void {
    const it = w.app.it;
    const list = try values(w);
    if (row < 0 or row >= list.len) return;
    const d = entry.dataOf(w);
    d.e_index = @intCast(row);
    d.var_failed = false;
    entry.valueChanged(w, try it.alloc().dupe(u8, try it.str(list[@intCast(row)])));
    if (!w.alive()) return;
    unpost(w.app);
    try entry.checkEdit(w);
    const script = try std.fmt.allocPrint(w.app.gpa, "{s} selection range 0 end; {s} icursor end; event generate {s} <<ComboboxSelected>>", .{ w.path, w.path, w.path });
    defer w.app.gpa.free(script);
    w.app.callback(script);
    // `icursor end` shows the end of a long text. A readonly field shows
    // its start, with an ellipsis.
    if (w.alive() and w.state.readonly) entry.showStart(w);
}

/// The progress of the open move at a time: 0 is hidden and 1 is open.
pub fn openness(pd: *const Popdown, now: i64) f32 {
    const t = std.math.clamp(@as(f32, @floatFromInt(now - pd.move_us)) / @as(f32, @floatFromInt(move_dur_us)), 0, 1);
    // A close plays the open move backward, as the direction `reverse` of CSS.
    return easing.Timing.ease_out.eval(if (pd.closing) 1 - t else t);
}

/// The room between the field and the top of the sheet, in logical pixels.
const lift_gap: i32 = 8;

/// The openness of the open list now: of the time of the frame in a frame.
fn opennessNow(app: *App) f32 {
    const pd = &app.popdown;
    if (anim.reduced(app)) return if (pd.closing) 0 else 1;
    const now = if (app.anim_frame) |fr| fr.time_us else app.platform.nowUs();
    return openness(pd, now);
}

/// How far the widgets of the toplevel `top` move up, in logical pixels,
/// so that the open sheet leaves the field of its combobox in view: 0 when
/// the sheet does not cover it, and a part of it during the move.
pub fn lift(app: *App, top: *Widget) i32 {
    const w = app.popdown.widget orelse return 0;
    if (!w.alive() or w.toplevel() != top or !sheetMode(app)) return 0;
    const list = values(w) catch return 0;
    if (list.len == 0) return 0;
    const g = geo(w, list);
    const f = entry.frameRect(w);
    // Both in the coordinates of the combobox: the bottom of the field and
    // the top of the sheet.
    const need = f.y + f.h + lift_gap - g.box.y;
    if (need <= 0) return 0;
    // The top of the field stays in the window.
    const most = @max(offsetIn(w).y + f.y - lift_gap, 0);
    const full: f32 = @floatFromInt(@min(need, most));
    return @intFromFloat(@round(full * opennessNow(app)));
}

/// Paints the list with the openness `p`.
fn paintList(w: *Widget, b: *scene.Builder, g: Geo, list: []const Value, p: f32) !void {
    const app = w.app;
    const pd = &app.popdown;
    const off = offsetIn(w);
    // A sheet slides its full height from below the window.
    const dist: f32 = if (g.sheet) @floatFromInt(g.box.h) else slide;
    const dy = num.pxRound(@as(f64, (1 - p) * dist * @as(f32, if (g.above) 1 else -1)));
    if (g.sheet) {
        var scrim = app.styles.compute(w, "scrim", &w.style, app.env);
        scrim.opacity *= p;
        const top = w.toplevel();
        try paint.styledBox(b, .{ .x = 0, .y = 0, .w = top.geom.w, .h = top.geom.h }, &scrim);
        // The combobox again over the scrim, at its lifted place: the
        // field of the choice stays bright.
        b.pushOffset(off.x - w.geom.x, off.y - w.geom.y - lift(app, top));
        defer b.popOffset();
        try app.paintNode(w, b);
    }
    var box = app.styles.compute(w, if (g.sheet) "sheet" else "popdown", &w.style, app.env);
    // The sheet moves and stays opaque; the popover fades.
    if (!g.sheet) box.opacity *= p;
    var r = g.box;
    r.x += off.x;
    r.y += off.y + dy;
    try paint.styledBox(b, r, &box);
    var item = app.styles.compute(w, "item", &w.style, app.env);
    var active = app.styles.compute(w, "item-active", &w.style, app.env);
    if (!g.sheet) {
        item.opacity *= p;
        active.opacity *= p;
    }
    // A row that is wider than the box ends with an ellipsis in it.
    item.text_overflow = .ellipsis;
    active.text_overflow = .ellipsis;
    const ins = paint.insets(&box);
    var k: i32 = 0;
    while (k < g.rows) : (k += 1) {
        const i = pd.top + k;
        if (i >= list.len) break;
        const row: geom.Rect = .{ .x = r.x + ins.left, .y = r.y + ins.top + k * g.row_h, .w = r.w - ins.horizontal(), .h = g.row_h };
        const st = if (i == pd.active) &active else &item;
        if (i == pd.active) try paint.styledBox(b, row, st);
        var text = row.inset(paint.insets(st));
        text.x += g.lead;
        text.w -= g.lead;
        // A value of two lines stays in its row.
        b.pushClip(row);
        defer b.popClip();
        try paint.label(w, b, text, try app.it.str(list[@intCast(i)]), st, .w, .left);
    }
}

/// Paints the open list of the toplevel `top`, over its widgets. With
/// `Platform.popovers` it asks for the popup of the list in its place.
pub fn paintPopdown(app: *App, top: *Widget, b: *scene.Builder) !void {
    const pd = &app.popdown;
    // A sheet paints in the window, never as a popup.
    if (popover.active(app) and !sheetMode(app)) return wantPopover(app, top);
    const w = pd.widget orelse return;
    if (!w.alive() or w.toplevel() != top) return;
    return paintBody(app, w, b);
}

/// The field of the combobox in its toplevel, the anchor of the popup.
fn anchorOf(w: *Widget) geom.Rect {
    const f = entry.frameRect(w);
    const off = offsetIn(w);
    return .{ .x = off.x + f.x, .y = off.y + f.y, .w = f.w, .h = f.h };
}

/// The popup of the open list: its anchor is the field of the combobox.
fn wantPopover(app: *App, top: *Widget) !void {
    const w = app.popdown.widget orelse return popover.want(app, .list, null);
    if (!w.alive()) return popover.want(app, .list, null);
    if (w.toplevel() != top) return;
    const list = try values(w);
    if (list.len == 0) return popover.want(app, .list, null);
    const g = geo(w, list);
    const st = app.styles.compute(w, "popdown", &w.style, app.env);
    const m = paint.overflow(&st);
    const sl: i32 = @intFromFloat(@ceil(slide));
    popover.want(app, .list, .{
        .top = top,
        .anchor = anchorOf(w),
        .offset = .{ .x = 0, .y = 4 },
        .margin = .{ .left = m, .right = m, .top = m + sl, .bottom = m + sl },
        .size = .{ .w = g.box.w, .h = g.box.h },
        .paint = paintPopover,
        .close = unpost,
    });
}

fn paintPopover(app: *App, b: *scene.Builder) anyerror!void {
    const w = app.popdown.widget orelse return;
    if (w.alive()) try paintBody(app, w, b);
}

fn paintBody(app: *App, w: *Widget, b: *scene.Builder) !void {
    const pd = &app.popdown;
    const list = try values(w);
    if (list.len == 0) return;
    const g = geo(w, list);
    const now = if (app.anim_frame) |fr| fr.time_us else app.platform.nowUs();
    const p = opennessNow(app);
    if (g.sheet) {
        // The sheet moves with the widgets that `lift` moves: both paint
        // at each frame of the move.
        try paintList(w, b, g, list, p);
        if (now - pd.move_us < move_dur_us and !anim.reduced(app)) app.anim_more = true;
        return;
    }
    const quads = &b.scene.quads;
    const at = quads.items.len;
    try paintList(w, b, g, list, p);
    const moving = now - pd.move_us < move_dur_us and !anim.reduced(app);
    if (!moving) return;
    const fr = app.anim_frame orelse {
        app.anim_more = true;
        return;
    };
    const n = quads.items.len - at;
    try paintList(w, b, g, list, 0);
    try paintList(w, b, g, list, 1);
    if (quads.items.len - at != 3 * n or n == 0) {
        quads.shrinkRetainingCapacity(at + n);
        app.anim_more = true;
        return;
    }
    const mark = fr.anim_quads.items.len;
    try fr.anim_quads.appendSlice(b.gpa, quads.items[at + n .. at + 3 * n]);
    quads.shrinkRetainingCapacity(at + n);
    const off_at = fr.anim_offsets.items.len;
    try fr.anim_offsets.appendSlice(b.gpa, &.{ 0, 1 });
    try fr.anims.append(b.gpa, .{ .first = @intCast(at), .count = @intCast(n), .from = @intCast(mark), .stops = 2, .offsets = @intCast(off_at), .start_us = pd.move_us, .delay_us = 0, .len_us = move_dur_us, .timing = easing.Timing.ease_out, .direction = if (pd.closing) .reverse else .normal });
}

// ---- Input ----

const Action = enum { press, motion, hover, release, wheel, down, up, @"return", escape, pick };

/// `::ztk::priv::combo action path ?X Y?`. It gives 1 when the list
/// used the event, so the binding of the entry does not run.
fn cmdCombo(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::combo action window ?x y?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action", .{});
    const w = app.find(try it.str(argv[2])) orelse return .{ .int = 0 };
    if (w.class != &class) return .{ .int = 0 };
    const used = if (act != .pick and tkPopdown(w)) try tkAction(w, act, argv) else try listAction(w, act, argv);
    const pd = &app.popdown;
    switch (act) {
        .press => pd.held = used.int != 0,
        .motion => if (pd.held) return .{ .int = 1 },
        // The button is up. A callback of the press can take the release
        // in a nested loop, or destroy the widget before the release.
        .hover => pd.held = false,
        .release => {
            defer pd.held = false;
            if (pd.held) return .{ .int = 1 };
        },
        else => {},
    }
    return used;
}

/// The actions of the drawn list, of the sheet, and of the native list.
fn listAction(w: *Widget, act: Action, argv: []const Value) ztcl.Error!Value {
    const app = w.app;
    const it = app.it;
    const pd = &app.popdown;
    const open = pd.widget == w and !pd.closing;
    const list = if (open or act == .press or act == .down) try values(w) else &.{};
    const count = list.len;
    switch (act) {
        // An entry of the native list: `pick PATH ROW`.
        .pick => {
            if (argv.len < 4) return it.wrongArgs("::ztk::priv::combo pick window row");
            const row: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1, 1 << 24));
            try select(w, row);
            return .{ .int = 1 };
        },
        .press, .motion, .hover, .release => {
            if (argv.len < 5) return .{ .int = 0 };
            const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24));
            const y: i32 = @intCast(std.math.clamp(try it.int(argv[4]), -1 << 24, 1 << 24));
            const in_widget = x >= 0 and y >= 0 and x < w.geom.w and y < w.geom.h;
            if (act == .press) {
                if (open) {
                    const g = geo(w, list);
                    if (rowAt(g, pd.top, count, x, y)) |row| {
                        try select(w, row);
                        return .{ .int = 1 };
                    }
                    if (inBox(g, x, y)) return .{ .int = 1 };
                    unpost(app);
                    // A press on the text of an editable combobox also places the caret.
                    return .{ .int = @intFromBool(!in_widget or onArrow(w, x, y) or w.state.readonly) };
                }
                if (w.state.disabled or !in_widget) return .{ .int = 0 };
                if (onArrow(w, x, y) or w.state.readonly) {
                    // The keys of the open list go to the widget with the
                    // focus, so the press takes it, as in Tk. The sheet of
                    // a phone needs no key, and the focus of an editable
                    // field would open the keyboard of the screen.
                    if (!sheetMode(app)) {
                        _ = try it.callWords(&.{ .{ .str = "focus" }, .{ .str = try it.alloc().dupe(u8, w.path) } });
                        if (!w.alive()) return .{ .int = 1 };
                    }
                    try post(w);
                    // A finger lifts where the sheet now shows: no drag select.
                    if (app.popdown.widget == w and !sheetMode(app)) app.popdown.drag = true;
                    return .{ .int = 1 };
                }
                return .{ .int = 0 };
            }
            if (!open) return .{ .int = 0 };
            const g = geo(w, list);
            const row = rowAt(g, pd.top, count, x, y);
            if (act == .motion or act == .hover) {
                if (row) |r| if (r != pd.active) {
                    pd.active = r;
                    repaint(w);
                };
                return .{ .int = 1 };
            }
            // A release on a row after a press that opened the list selects the row.
            const was_drag = pd.drag;
            pd.drag = false;
            if (was_drag) if (row) |r| try select(w, r);
            return .{ .int = 1 };
        },
        .wheel => {
            if (!open or argv.len < 4) return .{ .int = 0 };
            const delta = try it.int(argv[3]);
            const g = geo(w, list);
            const steps: i32 = @intCast(std.math.clamp(-@divTrunc(delta, 120), -100, 100));
            const n: i32 = @intCast(@min(count, max_rows));
            pd.top = std.math.clamp(pd.top + (if (steps == 0) (if (delta > 0) @as(i32, -1) else 1) else steps), 0, @max(n - g.rows, 0));
            repaint(w);
            return .{ .int = 1 };
        },
        .down, .up => {
            if (!open) {
                if (act == .down and !w.state.disabled) try post(w);
                return .{ .int = 1 };
            }
            const n: i32 = @intCast(@min(count, max_rows));
            pd.active = std.math.clamp(pd.active + (if (act == .down) @as(i32, 1) else -1), 0, n - 1);
            reveal(pd, rowsWanted(w, count), count);
            repaint(w);
            return .{ .int = 1 };
        },
        .@"return" => {
            if (!open) return .{ .int = 0 };
            if (pd.active >= 0) try select(w, pd.active) else unpost(app);
            return .{ .int = 1 };
        },
        .escape => {
            if (!open) return .{ .int = 0 };
            unpost(app);
            return .{ .int = 1 };
        },
    }
}

/// True when the list is the popdown window of Tk (`library/combobox.tcl`):
/// with the style option `-popdown window`, or in a theme of Tk when the
/// style does not set it. `-popdown drawn` keeps the drawn list.
fn tkPopdown(w: *Widget) bool {
    const app = w.app;
    const st_text = options.get(w, "-style").text;
    const st = if (st_text.len == 0) "TCombobox" else st_text;
    if (ttk_style.lookup(app, st, "-popdown", 0) catch null) |v| return std.mem.eql(u8, v, "window");
    return app.tk_look != null;
}

/// The bindings of Tk for a combobox with the popdown window: a press on
/// the arrow, or on a readonly field, and Down post the list, Escape
/// takes it away, and the wheel steps the value.
fn tkAction(w: *Widget, act: Action, argv: []const Value) ztcl.Error!Value {
    const it = w.app.it;
    const p: Value = .{ .str = w.path };
    switch (act) {
        .press => {
            if (argv.len < 5 or w.state.disabled) return .{ .int = 0 };
            const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24));
            const y: i32 = @intCast(std.math.clamp(try it.int(argv[4]), -1 << 24, 1 << 24));
            if (x < 0 or y < 0 or x >= w.geom.w or y >= w.geom.h) return .{ .int = 0 };
            if (!onArrow(w, x, y) and !w.state.readonly) return .{ .int = 0 };
            _ = try it.callWords(&.{ .{ .str = "focus" }, p });
            _ = try it.callWords(&.{ .{ .str = "ttk::combobox::Post" }, p });
            return .{ .int = 1 };
        },
        .down => _ = try it.callWords(&.{ .{ .str = "ttk::combobox::Post" }, p }),
        .escape => _ = try it.callWords(&.{ .{ .str = "ttk::combobox::Unpost" }, p }),
        .wheel => {
            if (argv.len < 4) return .{ .int = 0 };
            const dir: i64 = if (try it.int(argv[3]) > 0) -1 else 1;
            _ = try it.callWords(&.{ .{ .str = "ttk::combobox::Scroll" }, p, .{ .int = dir } });
        },
        else => return .{ .int = 0 },
    }
    return .{ .int = 1 };
}

/// The procs and the bindings of the popdown window of Tk. The startup
/// runs it after `library/tk.tcl`, when `option` and `bind` exist.
pub const library = @embedFile("../library/combobox.tcl");

fn onArrow(w: *Widget, x: i32, y: i32) bool {
    w.app.ensureStyle(w);
    const r = entry.areas(w, &w.style).arrow orelse return false;
    return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register(class.command, widget.classCommand(&class));
    try app.classes.put(app.gpa, class.command, &class);
    try it.register("ztk::priv::combo", cmdCombo);
    try entry.bindClass(app, "TCombobox");
    // The list goes first: the binding of the entry runs when the list did not use the event.
    _ = try it.eval(
        \\foreach {ttk_event ttk_act ttk_args} {<Button-1> press {%x %y} <Double-Button-1> press {%x %y} <Triple-Button-1> press {%x %y} <Shift-Button-1> press {%x %y} <B1-Motion> motion {%x %y} <Motion> hover {%x %y} <ButtonRelease-1> release {%x %y} <MouseWheel> wheel %D} {
        \\    bind TCombobox $ttk_event "if {!\[::ztk::priv::combo $ttk_act %W $ttk_args\]} {\n[bind TCombobox $ttk_event]\n}"
        \\}
        \\unset ttk_event ttk_act ttk_args
        \\bind TCombobox <<TraverseIn>> {if {[%W instate {!readonly !disabled}]} {%W selection range 0 end; %W icursor end}}
        \\bind TCombobox <Key-Down> {::ztk::priv::combo down %W}
        \\bind TCombobox <Key-Up> {::ztk::priv::combo up %W}
        \\bind TCombobox <Key-Return> {::ztk::priv::combo return %W}
        \\bind TCombobox <Key-Escape> {::ztk::priv::combo escape %W}
        \\proc ::ztk::priv::combo_list {w} {
        \\    ::destroy .ztk_combo_list
        \\    ::menu .ztk_combo_list -tearoff 0
        \\    set ::ztk::priv::combo_row [$w current]
        \\    set row 0
        \\    foreach v [$w cget -values] {
        \\        .ztk_combo_list add radiobutton -label $v -variable ::ztk::priv::combo_row -value $row -command [list ::ztk::priv::combo pick $w $row]
        \\        incr row
        \\    }
        \\    ::tk_popup .ztk_combo_list [::winfo rootx $w] [expr {[::winfo rooty $w] + [::winfo height $w]}]
        \\}
    );
}
