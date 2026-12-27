//! `ttk::treeview`: a tree of items with columns of values.
//!
//! The items form a tree under the root item, whose id is the empty
//! string. Each item has an id, a parent, a list of children, the item
//! options (`-text`, `-image`, `-values`, `-open`, and `-tags`), and a
//! selection flag. A map from the id to the item finds an item at once.
//! A detached item keeps its children and has no parent until `move`
//! puts it back.
//!
//! The rows are the items that show: the children of the root, and the
//! children of each open item that shows, in the order of the tree. Each
//! row has the height of the font of the widget with the padding of the
//! part `::item`. The tree column (`#0`) indents each level by `indent`
//! pixels and draws an arrow for an item with children. The heading row
//! goes above the rows when `-show` has `headings`.
//!
//! The columns are the tree column and the columns of `-columns`, and
//! `-displaycolumns` gives the data columns that show and their order.
//! When the columns are narrower than the widget, the columns with
//! `-stretch` grow to fill it, and the width of each one changes as in
//! `wish`. A drag of the border at the right of a heading changes the
//! width of its column.
//!
//! An item that opens or closes moves the rows below it: the block of
//! its children grows or shrinks in 200 ms, and its arrow turns. The
//! script sees the end state at once. The views of `scroll.zig` scroll
//! the rows by pixels.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const kinds = @import("../kinds.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const ttk_style = @import("style.zig");
const tree9 = @import("treeview_tree.zig");
const sel9 = @import("treeview_sel.zig");
const find9 = @import("treeview_find.zig");
const tag9 = @import("treeview_tag.zig");
const nav9 = @import("treeview_nav.zig");
const focus = @import("../focus.zig");
const bind = @import("../bind.zig");
const path = @import("../path.zig");
const scroll = @import("../scroll.zig");
const style_mod = @import("../style.zig");
const label = @import("../widgets/label.zig");
const font_mod = @import("../text/font.zig");
const ttk_widgets = @import("widgets.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const s = ttk_widgets.s;
const noEmpty = ttk_widgets.noEmpty;

/// The options of `ttk::treeview`, in the order of `wish`, then the
/// options of Tk 9 (ttk_treeview.n of Tk 9.1, with the names of the
/// database of its tests), then `-emptytext`.
const specs = [_]Spec{
    s("-columns", "columns", "Columns", .string, ""),
    s("-displaycolumns", "displayColumns", "DisplayColumns", .string, "#all"),
    s("-show", "show", "Show", .string, "tree headings"),
    .{ .name = "-selectmode", .db_name = "selectMode", .db_class = "SelectMode", .type = .string, .default = "extended" },
    noEmpty(s("-height", "height", "Height", .pixels, "10")),
    s("-padding", "padding", "Pad", .string, ""),
    s("-xscrollcommand", "xScrollCommand", "ScrollCommand", .string, ""),
    s("-yscrollcommand", "yScrollCommand", "ScrollCommand", .string, ""),
    ttk_widgets.takefocus,
    s("-cursor", "cursor", "Cursor", .cursor, ""),
    s("-style", "style", "Style", .string, ""),
    .{ .name = "-class", .type = .string, .allow_empty = true, .create_only = true },
    // Integers in Tk 9.1.
    listed9(noEmpty(s("-headingheight", "headingHeight", "Height", .int, "0"))),
    listed9(noEmpty(s("-rowheight", "rowHeight", "Height", .int, "0"))),
    .{ .name = "-selecttype", .db_name = "selectType", .db_class = "SelectType", .type = .word, .default = "item", .words = &select_types, .allow_empty = false, .extra = true, .listed9 = true },
    listed9(noEmpty(s("-striped", "striped", "Striped", .boolean, "0"))),
    listed9(noEmpty(s("-titlecolumns", "titlecolumns", "Titlecolumns", .int, "0"))),
    listed9(noEmpty(s("-titleitems", "titleitems", "Titleitems", .int, "0"))),
    // An addition of ztk: wish lacks it, so `configure` does not list it.
    .{ .name = "-emptytext", .db_name = "emptyText", .db_class = "EmptyText", .type = .string, .extra = true },
};

/// An option of Tk 9.1 that ztk takes at the level 8.6 too, where wish
/// lacks it: `configure` lists it only at 9.1.
fn listed9(comptime sp: Spec) Spec {
    var x = sp;
    x.extra = true;
    x.listed9 = true;
    return x;
}

/// The values of `-selectmode`: Tk 8.6 has the first three, and Tk 9
/// adds `single` and `multiple`.
const select_words = [_][]const u8{ "none", "browse", "extended", "single", "multiple" };
const select_types = [_][]const u8{ "item", "cell" };

/// The resize shape on the border of a heading and during a resize drag,
/// so that a person finds the border that resizes a column.
fn cursorAt(w: *const Widget) ?@import("../platform/platform.zig").Cursor {
    if (w.data == null) return null;
    const d = data(w);
    if (d.sep_hot or d.drag_col != null) return .ew_resize;
    return null;
}

const base: widget.Class = .{
    .drag_items = @import("../dragimage.zig").treeview,
    .cursor = cursorAt,
    .drop_line = @import("../dropline.zig").treeview,
    .command = "",
    .tk_class = "",
    .role = "tree",
    .access = access,
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .cget_value = cgetValue,
    .measure = measure,
    .paint = paintTree,
    .pan = pan,
    .event = tagEvent,
    .subcommand = subcommand,
};

const subs = [_][]const u8{ "bbox", "children", "cget", "column", "configure", "delete", "detach", "drag", "drop", "exists", "focus", "heading", "identify", "index", "instate", "insert", "item", "move", "next", "parent", "prev", "see", "selection", "set", "state", "tag", "xview", "yview" };
/// The subcommands of Tk 9.1, without `style`, which `widget.zig` runs.
const subs9 = [_][]const u8{ "after", "bbox", "before", "cellfocus", "cellselection", "cget", "children", "collapse", "column", "configure", "current", "delete", "depth", "detach", "detached", "drag", "drop", "exists", "expand", "focus", "haschildren", "heading", "hide", "identifier", "identify", "index", "insert", "instate", "item", "move", "next", "parent", "prev", "range", "search", "see", "selection", "set", "size", "sort", "state", "tag", "unhide", "visible", "xview", "yview" };
pub const class = ttk_widgets.ordered9(ttk_widgets.derive9(base, "ttk::treeview", "Treeview", &specs, &subs, &subs9, "*"), &.{ "-columns", "-displaycolumns", "-show", "-selectmode", "-selecttype", "-height", "-padding", "-titlecolumns", "-titleitems", "-striped", "-xscrollcommand", "-yscrollcommand", "-headingheight", "-rowheight", "-takefocus", "-cursor", "-style", "-class" });

/// The indent of a level of the tree when the style has no `-indent`.
const default_indent = 20;

/// The largest `-rowheight` or `-indent` of a style, in pixels.
const max_style_px = 1 << 14;
/// The size of the arrow.
const arrow_size = 9;
/// The half width of the area of a heading border that starts a resize:
/// 11 pixels in all, so a drag on a trackpad finds it.
const halo = 5;
/// The pixels past the right edge of a column that still hit the column.
const col_halo = 4;
const open_us: i64 = 200_000;

// ---- The data ----

/// The word that `-open` gives: the one of the script, as in wish, and at 8.6
/// `true` or `false` after a key or a click. `number` is 1 or 0, also for
/// each other word, such as `True`.
const OpenWord = enum(u8) { number, true, false, yes, no, on, off };

pub const Item = struct {
    id: []u8,
    parent: ?*Item = null,
    children: std.ArrayListUnmanaged(*Item) = .empty,
    text: []u8 = &.{},
    image: []u8 = &.{},
    /// The text of `-values` and of `-tags`. Owned.
    values: []u8 = &.{},
    tags: []u8 = &.{},
    /// The kinds of the id, of `-text`, and of `-values` (`kinds.zig`).
    /// Owned.
    id_kinds: []u8 = &.{},
    text_kinds: []u8 = &.{},
    values_kinds: []u8 = &.{},
    open: bool = false,
    open_word: OpenWord = .number,
    sel: bool = false,
    detached: bool = false,
    /// `-hidden` of Tk 9.1: the item and its children have no row.
    hidden: bool = false,
    /// `-height` of Tk 9.1, in rows. `-imageanchor` is owned.
    height: i32 = 1,
    imageanchor: []u8 = &.{},
    /// The state bits of `state`, in the order of `ttk_style.state_names`.
    state: u16 = 0,
    /// The open or close animation: the start time and the shown
    /// fraction of the children at the start.
    anim_start: i64 = 0,
    anim_from: f32 = 1,
    animating: bool = false,
};

const Column = struct {
    id: []u8,
    width: i32 = 200,
    /// The width of `-width`, which the stretch does not change: the
    /// requested width of the widget is the sum of these, as in Tk, so a
    /// stretch does not grow the widget at the next layout (ztk#2406).
    req: i32 = 200,
    minwidth: i32 = 20,
    stretch: bool = true,
    anchor: options.Anchor = .w,
    /// `-separator` of Tk 9.1.
    separator: bool = false,
    /// A negative `-width` or `-minwidth` that Tk 9.1 gives back as it
    /// was set; the column uses 0.
    width_given: ?i32 = null,
    minwidth_given: ?i32 = null,
    /// The heading.
    h_text: []u8 = &.{},
    /// The kinds of `h_text` and `h_command` (`kinds.zig`). Owned.
    h_text_kinds: []u8 = &.{},
    h_command_kinds: []u8 = &.{},
    h_image: []u8 = &.{},
    h_anchor: options.Anchor = .center,
    h_command: []u8 = &.{},
    h_state: []u8 = &.{},
};

const Tag = struct {
    name: []u8,
    text: []u8 = &.{},
    image: []u8 = &.{},
    anchor: []u8 = &.{},
    background: []u8 = &.{},
    foreground: []u8 = &.{},
    font: []u8 = &.{},
    imageanchor: []u8 = &.{},
    stripedbackground: []u8 = &.{},
    padding: []u8 = &.{},
};

pub const Cell = struct { item: *Item, col: usize };

pub const Data = struct {
    root: *Item,
    /// The root item counts as open for `see` and `expand`: a tree that was
    /// on the screen has an open root, also when its `-open` is 0.
    root_open: bool = false,
    /// The width of the tree area less the sum of the widths of the shown
    /// columns, as the slack of ttkTreeview.c: a change of the width of
    /// the widget fills or takes the slack first, and the columns change
    /// only for the rest. `tree_w` is the width of the last layout.
    slack: i32 = 0,
    tree_w: i32 = 0,
    slack_set: bool = false,
    items: std.StringHashMapUnmanaged(*Item) = .empty,
    serial: u32 = 0,
    /// The tree column at 0, then the columns of `-columns`.
    cols: std.ArrayListUnmanaged(*Column) = .empty,
    /// The indexes in `cols` of the data columns that show.
    display: std.ArrayListUnmanaged(usize) = .empty,
    tags: std.ArrayListUnmanaged(*Tag) = .empty,
    bindings: bind.Table,
    focus: ?*Item = null,
    /// The anchor of a range selection with Shift.
    anchor: ?*Item = null,
    /// The other end of the range, where the next move with Shift starts
    /// in Tcl 9.
    range_end: ?*Item = null,
    hover: ?*Item = null,
    /// The column under the pointer, for `current`.
    hover_col: ?usize = null,
    /// The cell selection, the cell focus, and the anchor of a cell range
    /// of Tk 9.1 (`treeview_sel.zig`). A column is an index in `cols`.
    cells: std.AutoArrayHashMapUnmanaged(Cell, void) = .empty,
    /// The tags of the cells (Tk 9.1): a list of names for each cell.
    cell_tags: std.AutoArrayHashMapUnmanaged(Cell, []u8) = .empty,
    /// The cell under the pointer that got the last `<Enter>` of the tags.
    enter_cell: ?Cell = null,
    cell_focus: ?Cell = null,
    cell_anchor: ?Cell = null,
    cell_range_end: ?Cell = null,
    /// A command of Tcl 9 changed the selection: `flushSelect` sends one
    /// `<<TreeviewSelect>>` for it.
    sel_dirty: bool = false,
    vx: scroll.View = .{},
    vy: scroll.View = .{ .elastic = true },
    /// A plain click on a row: the drag after it moves the selection (Tk 9.1).
    select_drag: bool = false,
    /// The column of a resize drag, and the heading of a press.
    drag_col: ?usize = null,
    /// The pointer is on the border of a heading, where a drag resizes
    /// the column: the pointer shows the resize shape.
    sep_hot: bool = false,
    /// The column of the border under the pointer.
    sep_col: usize = 0,
    pressed_heading: ?usize = null,
    sel_anim: paint.PartAnim = .{},
    select_pending: bool = false,
    stretch_pending: bool = false,
    /// The `-rowheight` and `-indent` of the style, read when the style
    /// changes: `dim_gen` is the generation of the style data at the read.
    /// Tk reads them in TreeviewGetLayout (ttkTreeview.c).
    dim_ok: bool = false,
    dim_gen: u32 = 0,
    style_rowheight: ?i32 = null,
    style_headingheight: ?i32 = null,
    /// The top and the bottom `-padding` of the style Cell (Tk 9.1).
    cell_pad_v: i32 = 0,
    /// The row and the heading heights of the last sync, which `cget`
    /// gives in Tk 9.1 until the next layout.
    synced_rowh: ?i32 = null,
    synced_headh: ?i32 = null,
    /// Tk 9.1: the `-rowheight` and `-headingheight` that `configure`
    /// set, which hold until the layout sees a change of the styles.
    fixed_rowh: ?i32 = null,
    fixed_headh: ?i32 = null,
    /// The generations of the styles at the last layout.
    synced_key: ?u64 = null,
    style_indent: ?i32 = null,
};

/// True when an item of the treeview `w` has the image `name`. Tk does not
/// count the image of a heading or a tag.
pub fn usesImage(w: *Widget, name: []const u8) bool {
    if (w.class != &class or w.data == null) return false;
    const listHas = @import("../image.zig").listHas;
    var vi = data(w).items.valueIterator();
    while (vi.next()) |item| if (listHas(w.app, item.*.image, name)) return true;
    return false;
}

pub fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const gpa = w.app.gpa;
    const d = try gpa.create(Data);
    errdefer gpa.destroy(d);
    const root = try gpa.create(Item);
    root.* = .{ .id = try gpa.dupe(u8, "") };
    d.* = .{ .root = root, .bindings = bind.Table.init(gpa) };
    try d.items.put(gpa, root.id, root);
    const tree = try gpa.create(Column);
    tree.* = .{ .id = try gpa.dupe(u8, "") };
    try d.cols.append(gpa, tree);
    w.data = d;
}

fn freeItem(gpa: std.mem.Allocator, it: *Item) void {
    gpa.free(it.id);
    gpa.free(it.text);
    gpa.free(it.image);
    gpa.free(it.values);
    gpa.free(it.tags);
    gpa.free(it.id_kinds);
    gpa.free(it.text_kinds);
    gpa.free(it.values_kinds);
    gpa.free(it.imageanchor);
    it.children.deinit(gpa);
    gpa.destroy(it);
}

fn freeColumn(gpa: std.mem.Allocator, c: *Column) void {
    gpa.free(c.id);
    gpa.free(c.h_text);
    gpa.free(c.h_image);
    gpa.free(c.h_command);
    gpa.free(c.h_text_kinds);
    gpa.free(c.h_command_kinds);
    gpa.free(c.h_state);
    gpa.destroy(c);
}

fn freeTag(gpa: std.mem.Allocator, t: *Tag) void {
    inline for (.{ "name", "text", "image", "anchor", "background", "foreground", "font", "imageanchor", "stripedbackground", "padding" }) |f| gpa.free(@field(t, f));
    gpa.destroy(t);
}

fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = data(w);
    d.cells.deinit(gpa);
    tag9.deinit(w);
    var iter = d.items.valueIterator();
    while (iter.next()) |v| freeItem(gpa, v.*);
    d.items.deinit(gpa);
    for (d.cols.items) |c| freeColumn(gpa, c);
    d.cols.deinit(gpa);
    d.display.deinit(gpa);
    for (d.tags.items) |t| freeTag(gpa, t);
    d.tags.deinit(gpa);
    d.bindings.deinit();
    scroll.forget(w);
    gpa.destroy(d);
    w.data = null;
}

pub fn setOwned(gpa: std.mem.Allocator, slot: *[]u8, text: []const u8) !void {
    const copy = try gpa.dupe(u8, text);
    gpa.free(slot.*);
    slot.* = copy;
}

/// Keeps the text and the kinds of a value, or of a list.
pub fn setKept(gpa: std.mem.Allocator, it: *ztcl.Interp, text: *[]u8, word: *[]u8, v: Value, comptime list: bool) !void {
    const k = if (list) try kinds.ofList(gpa, v) else try kinds.of(gpa, v);
    errdefer gpa.free(k);
    try setOwned(gpa, text, try it.str(v));
    gpa.free(word.*);
    word.* = k;
}

/// The id of an item, with the type that the script gave.
pub fn idValue(it: *ztcl.Interp, item: *const Item) ztcl.Error!Value {
    return kinds.restore(it, item.id, item.id_kinds);
}

/// The value of the tree column of an item, and the list of the others.
pub fn itemText(it: *ztcl.Interp, item: *const Item) ztcl.Error!Value {
    return kinds.restore(it, item.text, item.text_kinds);
}

pub fn itemValues(it: *ztcl.Interp, item: *const Item) ztcl.Error![]const Value {
    return it.list(try kinds.restoreList(it, item.values, item.values_kinds));
}

pub fn repaint(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

pub fn rowsChanged(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

// ---- The options of the widget ----

/// The text of an option, or its default when the script did not set it.
/// A distance option of the widget above 0, in pixels, or null.
fn optPx(w: *const Widget, comptime name: []const u8) ?i32 {
    const px = options.parsePixels(optText(w, name), w.app.scaling) orelse return null;
    if (px <= 0) return null;
    return @min(px, max_style_px);
}

pub fn optText(w: *const Widget, comptime name: []const u8) []const u8 {
    const slot = options.get(w, name);
    if (slot.set) return slot.text;
    inline for (specs) |sp| if (comptime std.mem.eql(u8, sp.name, name)) return sp.default;
    return "";
}

fn showTree(w: *const Widget) bool {
    return hasWord(optText(w, "-show"), "tree");
}

fn showHeadings(w: *const Widget) bool {
    return hasWord(optText(w, "-show"), "headings");
}

fn hasWord(list: []const u8, word: []const u8) bool {
    var words = std.mem.tokenizeAny(u8, list, " \t\n");
    while (words.next()) |x| if (std.mem.eql(u8, x, word)) return true;
    return false;
}

/// The mode of `-selectmode`: 0 none, 1 one item (browse and single), 2
/// more items (extended and multiple).
pub fn selectMode(w: *const Widget) u8 {
    const t = optText(w, "-selectmode");
    if (t.len == 0) return 2;
    // The words differ in the first letter, and Tk 8.6 can keep `b`.
    return switch (t[0]) {
        'n' => 0,
        'b', 's' => 1,
        else => 2,
    };
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const it = w.app.it;
    const gpa = w.app.gpa;
    const d = data(w);
    defer {
        var cols_changed = !d.slack_set;
        for (changed) |i| {
            const nm = specs[i].name;
            if (std.mem.eql(u8, nm, "-show") or std.mem.eql(u8, nm, "-columns") or std.mem.eql(u8, nm, "-displaycolumns")) cols_changed = true;
        }
        if (cols_changed) recomputeSlack(w);
        d.slack_set = true;
    }
    var new_cols = false;
    var new_display = false;
    for (changed) |i| {
        if (std.mem.eql(u8, specs[i].name, "-columns")) new_cols = true;
        if (std.mem.eql(u8, specs[i].name, "-displaycolumns")) new_display = true;
    }
    if (new_cols or new_display) try checkDisplay(w, it);
    for (changed) |i| {
        const name = specs[i].name;
        if (std.mem.eql(u8, name, "-selectmode")) {
            const t = optText(w, "-selectmode");
            const n: usize = if (it.tcl9()) 5 else 3;
            for (select_words[0..n]) |x| {
                if (t.len == 0 or !std.mem.startsWith(u8, x, t)) continue;
                // Tk 9.1 keeps the full word, and 8.6 the text of the script.
                if (it.tcl9() and x.len != t.len) options.store(w, i, x, .{ .text = x }) catch return error.OutOfMemory;
                break;
            } else {
                // An empty name is a prefix of each word (Tcl_GetIndexFromObj).
                const bad = if (t.len == 0) "ambiguous" else "bad";
                if (it.tcl9()) return options.failCode(it, "TCL LOOKUP INDEX selectmode", t, "{s} selectmode \"{s}\": must be none, single, browse, extended, or multiple", .{ bad, t });
                return options.failCode(it, "TCL LOOKUP INDEX selectmode", t, "{s} selectmode \"{s}\": must be none, browse, or extended", .{ bad, t });
            }
        } else if (it.tcl9() and (std.mem.eql(u8, name, "-rowheight") or std.mem.eql(u8, name, "-headingheight"))) {
            // A value over 0 holds until a change of the styles; 0 lets the
            // style or the font give the height.
            if (name[1] == 'r') d.fixed_rowh = optPx(w, "-rowheight") else d.fixed_headh = optPx(w, "-headingheight");
        } else if (std.mem.eql(u8, name, "-titlecolumns") or std.mem.eql(u8, name, "-titleitems")) {
            const v = w.opts[i].value;
            const n: i64 = if (v == .int) v.int else 0;
            if (n < 0) {
                if (name[6] == 'c') return it.failCode("TTK TREE TITLECOLUMNS", "\"#{d}\" is out of range", .{n});
                return it.failCode("TTK TREE TITLEITEMS", "\"{d}\" is out of range", .{n});
            }
        } else if (std.mem.eql(u8, name, "-show")) {
            const words = try it.list(.{ .str = optText(w, "-show") });
            for (words) |v| {
                const x = try it.str(v);
                if (!std.mem.eql(u8, x, "tree") and !std.mem.eql(u8, x, "headings")) return options.failCode(it, "TCL LOOKUP INDEX value", x, "bad value \"{s}\": must be tree or headings", .{x});
            }
        } else if (std.mem.eql(u8, name, "-columns")) {
            const words = try it.list(.{ .str = optText(w, "-columns") });
            // A change of the columns clears the cell selection (Tk 9.1).
            if (d.cells.count() > 0) {
                d.cells.clearRetainingCapacity();
                queueSelect(w);
            }
            d.cell_focus = null;
            d.cell_anchor = null;
            d.cell_range_end = null;
            tag9.clear(w);
            d.enter_cell = null;
            // The columns with the same id keep their options.
            var next: std.ArrayListUnmanaged(*Column) = .empty;
            defer next.deinit(gpa);
            try next.append(gpa, d.cols.items[0]);
            for (words) |v| {
                const id = try it.str(v);
                var found: ?*Column = null;
                for (d.cols.items[1..]) |c| if (std.mem.eql(u8, c.id, id)) {
                    found = c;
                };
                for (next.items[1..]) |c| if (found != null and c == found.?) {
                    found = null;
                };
                const col = found orelse blk: {
                    const c = try gpa.create(Column);
                    c.* = .{ .id = try gpa.dupe(u8, id) };
                    break :blk c;
                };
                try next.append(gpa, col);
            }
            for (d.cols.items[1..]) |c| {
                if (std.mem.indexOfScalar(*Column, next.items, c) == null) freeColumn(gpa, c);
            }
            d.cols.clearRetainingCapacity();
            try d.cols.appendSlice(gpa, next.items);
            try setDisplay(w, it, optText(w, "-displaycolumns"));
        } else if (std.mem.eql(u8, name, "-displaycolumns")) {
            // With a new -columns, its branch sets the display too.
            if (!new_cols) try setDisplay(w, it, optText(w, "-displaycolumns"));
        } else if (std.mem.eql(u8, name, "-style")) {
            d.dim_ok = false;
        } else if (std.mem.eql(u8, name, "-xscrollcommand") or std.mem.eql(u8, name, "-yscrollcommand")) {
            // A new command gets the fractions at once.
            d.vx.reported = .{ -1, -1 };
            d.vy.reported = .{ -1, -1 };
            sync(w);
            report(w);
        }
    }
    rowsChanged(w);
}

/// Checks that `-columns` has each column of `-displaycolumns`. It runs
/// before the columns change, so an error keeps them.
fn checkDisplay(w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
    const cols = try it.list(.{ .str = optText(w, "-columns") });
    const words = try it.list(.{ .str = optText(w, "-displaycolumns") });
    if (words.len == 1 and std.mem.eql(u8, try it.str(words[0]), "#all")) return;
    for (words) |v| {
        const t = try it.str(v);
        for (cols) |c| {
            if (std.mem.eql(u8, try it.str(c), t)) break;
        } else {
            const n = columnNumber(it, t, cols.len) orelse return badColumn(it, t);
            if (n < 0 or n >= cols.len) return badColumn(it, t);
        }
    }
}

/// Sets the data columns that show from the text of `-displaycolumns`,
/// which `checkDisplay` checked.
fn setDisplay(w: *Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    const d = data(w);
    const gpa = w.app.gpa;
    var list: std.ArrayListUnmanaged(usize) = .empty;
    errdefer list.deinit(gpa);
    const words = try it.list(.{ .str = text });
    if (words.len == 1 and std.mem.eql(u8, try it.str(words[0]), "#all")) {
        for (1..d.cols.items.len) |k| try list.append(gpa, k);
    } else for (words) |v| {
        const t = try it.str(v);
        try list.append(gpa, dataColumn(it, d, t) orelse return badColumn(it, t));
    }
    d.display.deinit(gpa);
    d.display = list;
}

/// A data column by its id or its number in `-columns`.
fn dataColumn(it: *const ztcl.Interp, d: *const Data, t: []const u8) ?usize {
    for (d.cols.items[1..], 1..) |c, k| if (std.mem.eql(u8, c.id, t)) return k;
    const count = d.cols.items.len - 1;
    const n = columnNumber(it, t, count) orelse return null;
    return if (n >= 0 and n < count) @as(usize, @intCast(n)) + 1 else null;
}

/// The number in a column word of a treeview with `count` data columns. At
/// 9.1 it is an index of `options.index9`, where `end` is `count`. At 8.6
/// it is an integer of Tcl 8.6 in 32 bits, where a zero first gives an
/// octal number. Null for another word.
fn columnNumber(it: *const ztcl.Interp, t: []const u8, count: usize) ?i64 {
    if (it.tcl9()) return options.index9(t, @intCast(count));
    const x = std.mem.trim(u8, t, " \t\n\r\x0b\x0c");
    if (std.mem.indexOfScalar(u8, x, '_') != null) return null;
    const digits = if (x.len > 0 and (x[0] == '-' or x[0] == '+')) x[1..] else x;
    const octal = digits.len > 1 and digits[0] == '0' and std.ascii.isDigit(digits[1]);
    const n = std.fmt.parseInt(i64, x, if (octal) 8 else 0) catch return null;
    return if (@abs(n) <= std.math.maxInt(u32)) n else null;
}

/// The error for a column name that no column has. A number gives the
/// message of GetColumn in generic/ttk/ttkTreeview.c: the index is out of
/// bounds. Any other word is an invalid column index.
/// A word of decimal digits, with a sign: an integer, maybe past 64 bits.
fn allDigits(t: []const u8) bool {
    const d = if (t.len > 0 and (t[0] == '-' or t[0] == '+')) t[1..] else t;
    if (d.len == 0) return false;
    for (d) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// The usage of a subcommand: `t8` in Tk 8.6 and `t9` in Tk 9.1, which
/// differ in the names of their words.
fn usage(it: *ztcl.Interp, w: *Widget, comptime t8: []const u8, comptime t9: []const u8) ztcl.Error {
    if (it.tcl9()) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} " ++ t9 ++ "\"", .{w.path});
    return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} " ++ t8 ++ "\"", .{w.path});
}

fn badColumn(it: *ztcl.Interp, t: []const u8) ztcl.Error {
    // Tk 9 quotes the index, and an empty index is out of bounds.
    if (it.tcl9()) {
        if (allDigits(t) or options.index9(t, 0) != null)
            return options.failCode(it, "TTK TREE COLBOUND", null, "Column index \"{s}\" out of bounds", .{t});
        return it.failCode("TTK TREE COLUMN", "Invalid column index \"{s}\"", .{t});
    }
    if (columnNumber(it, t, 0) != null) return options.failCode(it, "TTK TREE COLBOUND", null, "Column index {s} out of bounds", .{t});
    return it.failCode("TTK TREE COLUMN", "Invalid column index {s}", .{t});
}

fn parsePadding(w: *Widget, text: []const u8) ztcl.Error!geom.Insets {
    const it = w.app.it;
    var v: [4]i32 = .{ 0, 0, 0, 0 };
    var n: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t\n");
    while (words.next()) |word| {
        if (n == 4) return it.fail("Wrong #elements in padding spec", .{});
        v[n] = options.parsePixels(word, w.app.scaling) orelse return it.fail("bad screen distance \"{s}\"", .{word});
        n += 1;
    }
    return switch (n) {
        0 => .{},
        1 => .{ .left = v[0], .top = v[0], .right = v[0], .bottom = v[0] },
        2 => .{ .left = v[0], .top = v[1], .right = v[0], .bottom = v[1] },
        3 => .{ .left = v[0], .top = v[1], .right = v[2], .bottom = v[1] },
        else => .{ .left = v[0], .top = v[1], .right = v[2], .bottom = v[3] },
    };
}

// ---- The geometry ----

fn itemStyle(w: *Widget) style_mod.Style {
    return w.app.styles.compute(w, "item", &w.style, w.app.env);
}

fn headingStyle(w: *Widget) style_mod.Style {
    return w.app.styles.compute(w, "heading", &w.style, w.app.env);
}

/// A distance that the style of the widget gives for an option such as
/// `-rowheight`, or null.
fn styleDistance(w: *Widget, opt: []const u8) ?i32 {
    const given = optText(w, "-style");
    const name = if (given.len > 0) given else "Treeview";
    const v = (ttk_style.lookup(w.app, name, opt, 0) catch return null) orelse return null;
    // A huge distance would overflow the row arithmetic.
    const px = options.parsePixels(v, w.app.scaling) orelse return null;
    return std.math.clamp(px, -max_style_px, max_style_px);
}

/// The top and the bottom `-padding` of the style Cell in Tcl 9: one to
/// four distances, left top right bottom as in Tk.
fn cellPadV(w: *Widget) i32 {
    if (!w.app.it.tcl9()) return 0;
    return padV(w, "Cell", null);
}

/// The top and the bottom `-padding` of the style `name`, one to four
/// distances, left top right bottom as in Tk, or `none` with no setting.
fn padV(w: *Widget, name: []const u8, none: ?[]const u8) i32 {
    const v = (ttk_style.lookup(w.app, name, "-padding", 0) catch return 0) orelse (none orelse return 0);
    const it = w.app.it;
    const words = it.list(.{ .str = v }) catch return 0;
    var px: [4]i32 = .{ 0, 0, 0, 0 };
    for (words, 0..) |x, i| {
        if (i >= 4) break;
        px[i] = options.parsePixels(it.str(x) catch return 0, w.app.scaling) orelse return 0;
    }
    const top = switch (words.len) {
        0 => 0,
        1 => px[0],
        else => px[1],
    };
    const bottom = switch (words.len) {
        0 => 0,
        1 => px[0],
        2, 3 => px[1],
        else => px[3],
    };
    return std.math.clamp(top + bottom, 0, max_style_px);
}

/// Reads `-rowheight` and `-indent` of the style again when a setting,
/// the theme, or `-style` changed since the last read.
fn dims(w: *Widget) *const Data {
    const d = data(w);
    if (d.dim_ok and d.dim_gen == w.app.ttk.gen) return d;
    d.style_rowheight = styleDistance(w, "-rowheight");
    d.style_headingheight = styleDistance(w, "-headingheight");
    d.cell_pad_v = cellPadV(w);
    d.style_indent = styleDistance(w, "-indent");
    d.dim_gen = w.app.ttk.gen;
    d.dim_ok = true;
    return d;
}

/// The distance of `depth` levels of `indent`, clamped so that it cannot overflow.
fn levelPx(depth_: anytype, indent: i32) i32 {
    return @intCast(std.math.clamp(@as(i64, depth_) * indent, -@as(i64, num.max_px), @as(i64, num.max_px)));
}

fn indentOf(w: *Widget) i32 {
    return dims(w).style_indent orelse default_indent;
}

/// Drops the heights that `configure` set after a change of the styles
/// (Tk 9.1). A layout calls it, as the event of a theme change of Tk
/// comes at the next update: a `configure` after the change and before
/// the update does not hold.
fn checkStyles(w: *Widget) void {
    const d = data(w);
    const key = (@as(u64, w.app.ttk.gen) << 32) | w.app.styles.generation;
    if (d.synced_key != key) {
        d.fixed_rowh = null;
        d.fixed_headh = null;
        d.synced_key = key;
    }
}

pub fn rowH(w: *Widget) i32 {
    // In Tk 9.1 a `-rowheight` that `configure` set holds until a change
    // of the styles; the value of the creation does not count.
    if (w.app.it.tcl9()) {
        if (data(w).fixed_rowh) |h| return h;
    } else if (optPx(w, "-rowheight")) |h| return h;
    // Tk clamps a `-rowheight` under 1 to 1 (TreeviewInitialize and
    // TreeviewGetLayout of generic/ttk/ttkTreeview.c).
    // In Tk 9.1 a `-rowheight` of 0 in the style gives the height of the
    // font and the padding.
    if (dims(w).style_rowheight) |h| if (h > 0 or !w.app.it.tcl9()) return @max(h, 1);
    const st = itemStyle(w);
    const line = paint.lineHeight(w.app, w.style.font);
    // A theme of Tk in Tk 9.1: the line, 2 pixels, and the padding of the
    // styles Item and Cell, as wish 9.1 gives.
    if (w.app.it.tcl9() and ttk_style.tkLook(w.app) != null)
        return @max(line + 2 + padV(w, "Item", null) + dims(w).cell_pad_v, st.min_height, 1);
    // `min-height` of the part `item`: the rows of a touch screen. In Tk
    // 9.1 the padding of the style Cell can make a row higher.
    return @max(line + st.padding.top + st.padding.bottom, line + dims(w).cell_pad_v, st.min_height, 1);
}

/// In Tk 9.1 `cget -rowheight` and `cget -headingheight` give the
/// height in use, also when the font or the style sets it.
fn cgetValue(w: *Widget, name: []const u8) ?Value {
    if (!w.app.it.tcl9()) return null;
    if (std.mem.eql(u8, name, "-rowheight")) return .{ .int = rowH(w) };
    if (std.mem.eql(u8, name, "-headingheight")) return .{ .int = headHeight(w) };
    return null;
}

fn headH(w: *Widget) i32 {
    if (!showHeadings(w)) return 0;
    return headHeight(w);
}

/// The height of the heading row, also when it does not show. In Tk 9.1
/// a `-headingheight` of the style over 0 comes after the one of the
/// widget.
fn headHeight(w: *Widget) i32 {
    const st = headingStyle(w);
    const natural = paint.lineHeight(w.app, st.font) + st.padding.top + st.padding.bottom;
    // In Tk 9.1 a `-headingheight` that `configure` set holds until a
    // change of the styles, then the style or the font gives the height.
    if (w.app.it.tcl9()) {
        if (data(w).fixed_headh) |h| return h;
        if (dims(w).style_headingheight) |h| if (h > 0) return h;
        // The line, the padding (2.25 points with no setting), the border
        // on each side, and 2 pixels, as wish 9.1 gives.
        const bw_text = (ttk_style.lookup(w.app, "Heading", "-borderwidth", 0) catch null) orelse "1";
        const bw = options.parsePixels(bw_text, w.app.scaling) orelse 1;
        var font = st.font;
        if (ttk_style.lookup(w.app, "Heading", "-font", 0) catch null) |fname| font = font_mod.Fonts.parseTk(fname, st.font, w.app.scaling) orelse font;
        return paint.lineHeight(w.app, font) + padV(w, "Heading", "2.25p") + 2 * @max(bw, 0) + 2;
    }
    if (optPx(w, "-headingheight")) |h| return h;
    return natural;
}

/// The content of the widget: inside the border and `-padding`.
pub fn content(w: *Widget) geom.Rect {
    // Tk 9.1 draws the field of a treeview with no border: the tree area
    // starts at the edge of the widget.
    const ins: geom.Insets = if (w.app.it.tcl9()) .{} else paint.insets(&w.style);
    const pad = parsePadding(w, optText(w, "-padding")) catch geom.Insets{};
    const l = ins.left + pad.left;
    const t = ins.top + pad.top;
    // Before the first layout the widget has the size that it asks for.
    const sz: geom.Size = if (!w.laid) measure(w) else .{ .w = w.geom.w, .h = w.geom.h };
    return .{ .x = l, .y = t, .w = @max(sz.w - l - ins.right - pad.right, 0), .h = @max(sz.h - t - ins.bottom - pad.bottom, 0) };
}

/// The rows: the content under the heading row.
pub fn rowsRect(w: *Widget) geom.Rect {
    const c = content(w);
    const hh = headH(w);
    return .{ .x = c.x, .y = c.y + hh, .w = c.w, .h = @max(c.h - hh, 0) };
}

/// The columns that show, in order: the tree column first when it shows.
pub fn shownCols(w: *Widget, a: std.mem.Allocator) ![]usize {
    const d = data(w);
    var out: std.ArrayList(usize) = .empty;
    if (showTree(w)) try out.append(a, 0);
    try out.appendSlice(a, d.display.items);
    return out.items;
}

fn reqWidth(w: *Widget, cols: []const usize) i32 {
    const d = data(w);
    var t: i32 = 0;
    for (cols) |k| t += d.cols.items[k].req;
    return t;
}

fn totalWidth(w: *Widget, cols: []const usize) i32 {
    const d = data(w);
    var t: i32 = 0;
    for (cols) |k| t += d.cols.items[k].width;
    return t;
}

/// The width of the widget goes to the slack first, then evenly to the
/// columns with `-stretch`, then to the columns at the left of the last
/// one: ResizeColumns of ttkTreeview.c (Tk 8.6.16 and 9.1.0). A width
/// that a script sets stays, and the tree scrolls.
fn stretch(w: *Widget) void {
    const d = data(w);
    var buf: [256]usize = undefined;
    var fba = std.heap.FixedBufferAllocator.init(std.mem.sliceAsBytes(&buf));
    const cols = shownCols(w, fba.allocator()) catch return;
    const avail = rowsRect(w).w;
    // Tk lays out a mapped widget only (TreeviewDoLayout).
    if (!w.mapped or avail <= 1 or cols.len == 0) return;
    d.tree_w = avail;
    const delta = avail - (totalWidth(w, cols) + d.slack);
    if (delta == 0) return;
    const rest = distributeWidth(w, cols, pickupSlack(d, delta));
    d.slack += shoveLeft(w, cols, cols.len - 1, rest);
}

/// RecomputeSlack of ttkTreeview.c: after a change of the shown columns.
fn recomputeSlack(w: *Widget) void {
    const d = data(w);
    var buf: [256]usize = undefined;
    var fba = std.heap.FixedBufferAllocator.init(std.mem.sliceAsBytes(&buf));
    const cols = shownCols(w, fba.allocator()) catch return;
    d.slack = d.tree_w - totalWidth(w, cols);
}

/// PickupSlack of ttkTreeview.c: the slack takes `extra` until its sign
/// would change; gives the rest.
fn pickupSlack(d: *Data, extra: i32) i32 {
    const ns = d.slack + extra;
    if ((ns < 0 and 0 <= d.slack) or (ns > 0 and 0 >= d.slack)) {
        d.slack = 0;
        return ns;
    }
    d.slack = ns;
    return 0;
}

/// Changes the width of a column by `n`, down to its -minwidth, and
/// gives the change made.
fn stretchCol(c: *Column, n: i32) i32 {
    const nw = c.width + n;
    if (nw < c.minwidth) {
        const moved = c.minwidth - c.width;
        c.width = c.minwidth;
        return moved;
    }
    c.width = nw;
    return n;
}

/// ShoveLeft of ttkTreeview.c: the columns with -stretch from the shown
/// column `i` to the left take `n`; gives the rest.
fn shoveLeft(w: *Widget, cols: []const usize, i: usize, n_in: i32) i32 {
    const d = data(w);
    var n = n_in;
    var k = i + 1;
    while (n != 0 and k > 0) {
        k -= 1;
        const c = d.cols.items[cols[k]];
        if (c.stretch) n -= stretchCol(c, n);
    }
    return n;
}

/// ShoveRight of ttkTreeview.c.
fn shoveRight(w: *Widget, cols: []const usize, i: usize, n_in: i32) i32 {
    const d = data(w);
    var n = n_in;
    var k = i;
    while (n != 0 and k < cols.len) : (k += 1) {
        const c = d.cols.items[cols[k]];
        if (c.stretch) n -= stretchCol(c, n);
    }
    return n;
}

/// DistributeWidth of ttkTreeview.c: `n` in even shares to the columns
/// with -stretch, the remainder in turn; gives the rest.
fn distributeWidth(w: *Widget, cols: []const usize, n_in: i32) i32 {
    const d = data(w);
    var n = n_in;
    var m: i32 = 0;
    for (cols) |k| {
        if (d.cols.items[k].stretch) m += 1;
    }
    if (m == 0) return n;
    var share = @divTrunc(n, m);
    var r = @rem(n, m);
    if (r < 0) {
        r += m;
        share -= 1;
    }
    var tw = totalWidth(w, cols);
    for (cols) |k| {
        const c = d.cols.items[k];
        if (!c.stretch) continue;
        tw += 1;
        const one: i32 = if (@rem(tw, m) < r) 1 else 0;
        n -= stretchCol(c, share + one);
    }
    return n;
}

fn measure(w: *Widget) geom.Size {
    checkStyles(w);
    w.app.ensureStyle(w);
    var buf: [256]usize = undefined;
    var fba = std.heap.FixedBufferAllocator.init(std.mem.sliceAsBytes(&buf));
    const cols = shownCols(w, fba.allocator()) catch &.{};
    const ins = paint.insets(&w.style);
    const pad = parsePadding(w, optText(w, "-padding")) catch geom.Insets{};
    const hv = options.get(w, "-height").value;
    const nrows: i32 = if (hv == .pixels) @max(hv.pixels, 0) else 10;
    return .{
        .w = @max(reqWidth(w, cols), 1) + ins.horizontal() + pad.horizontal(),
        .h = @intCast(@min(@as(i64, nrows) * rowH(w) + headH(w) + ins.vertical() + pad.vertical(), num.max_px)),
    };
}

// ---- The rows ----

/// True when the item and each of its ancestors is attached and each
/// ancestor is open.
fn shows(d: *const Data, item: *const Item) bool {
    var x = item;
    while (x.parent) |p| : (x = p) {
        if (x.hidden or (!p.open and p.parent != null)) return false;
    }
    return x == d.root;
}

fn depth(item: *const Item) i32 {
    var n: i32 = 0;
    var x = item;
    while (x.parent) |p| : (x = p) n += 1;
    return n - 1;
}

/// The rows in the order of the tree, for the end state.
pub fn rows(w: *Widget, a: std.mem.Allocator) ![]*Item {
    var out: std.ArrayList(*Item) = .empty;
    try walk(a, data(w).root, &out);
    return out.items;
}

fn walk(a: std.mem.Allocator, item: *Item, out: *std.ArrayList(*Item)) !void {
    if (!item.open and item.parent != null) return;
    for (item.children.items) |c| {
        if (c.hidden) continue;
        try out.append(a, c);
        try walk(a, c, out);
    }
}

fn rowIndex(w: *Widget, item: *const Item, a: std.mem.Allocator) ?usize {
    const rs = rows(w, a) catch return null;
    for (rs, 0..) |r, k| if (r == item) return k;
    return null;
}

fn sync(w: *Widget) void {
    w.app.ensureStyle(w);
    checkStyles(w);
    const d = data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const all = rows(w, arena.allocator()) catch return;
    const n = all.len;
    const r = rowsRect(w);
    const rh = rowH(w);
    // As in Tk, the fractions of the view count only the rows and the
    // columns that scroll: the title rows and title columns are out of them.
    const tr: i64 = @intCast(titleRows(w, n));
    const band_y = @min(tr * rh, r.h);
    // In Tk 9.1 the view of rows counts only the rows that show whole.
    var view_y: i64 = r.h - band_y;
    if (w.app.it.tcl9() and rh > 0) view_y = @divFloor(view_y, rh) * rh;
    d.vy.setSize(@floatFromInt(@as(i64, @intCast(n)) * rh - tr * rh), @floatFromInt(view_y));
    d.synced_rowh = rh;
    d.synced_headh = headHeight(w);
    stretch(w);
    const cols = shownCols(w, arena.allocator()) catch &.{};
    const band_x = @min(columnX(w, cols, titleCols(w, cols)), r.w);
    d.vx.setSize(@floatFromInt(totalWidth(w, cols) - columnX(w, cols, titleCols(w, cols))), @floatFromInt(r.w - band_x));
}

pub fn report(w: *Widget) void {
    const d = data(w);
    scroll.report(w, &d.vx, "-xscrollcommand");
    scroll.report(w, &d.vy, "-yscrollcommand");
}

/// The x of the left edge of each shown column, from the left of the content.
pub fn columnX(w: *Widget, cols: []const usize, k: usize) i32 {
    const d = data(w);
    var x: i32 = 0;
    for (cols[0..k]) |c| x += d.cols.items[c].width;
    return x;
}

fn intOpt(w: *Widget, comptime name: []const u8) usize {
    const v = options.get(w, name).value;
    return if (v == .int and v.int > 0) @intCast(@min(v.int, std.math.maxInt(i32))) else 0;
}

/// The count of title rows (`-titleitems` of Tk 9): the first rows of
/// the tree, which stay at the top as the other rows scroll.
fn titleRows(w: *Widget, nrows: usize) usize {
    return @min(intOpt(w, "-titleitems"), nrows);
}

/// The count of title columns among the shown columns `cols`
/// (`-titlecolumns` of Tk 9): the columns before display column #N,
/// which stay at the left as the other columns scroll. The tree column
/// counts, even when it does not show.
pub fn titleCols(w: *Widget, cols: []const usize) usize {
    const n = intOpt(w, "-titlecolumns");
    const shown = if (showTree(w)) n else n -| 1;
    return @min(shown, cols.len);
}

// ---- Lookups ----

pub fn find(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!*Item {
    const id = try it.str(v);
    return data(w).items.get(id) orelse it.failCode("TTK TREE ITEM", "Item {s} not found", .{id});
}

pub fn findList(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]*Item {
    const words = try it.list(v);
    const out = try it.alloc().alloc(*Item, words.len);
    for (words, out) |x, *o| o.* = try find(w, it, x);
    return out;
}

/// A column by `#n` (a shown column), an id, or a number in `-columns`.
pub fn columnArg(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const d = data(w);
    const t = try it.str(v);
    if (t.len > 0 and t[0] == '#') {
        const n = std.fmt.parseInt(usize, t[1..], 10) catch return it.failCode("TTK TREE COLUMN", "Invalid column index {s}", .{t});
        if (n == 0) return 0;
        if (n > d.display.items.len) return it.fail("Column {s} out of range", .{t});
        return d.display.items[n - 1];
    }
    return dataColumn(it, d, t) orelse badColumn(it, t);
}

// ---- The item options ----

/// The item options of Tk 8.6, and of Tk 9.1 in its order of `item`.
const item_opts = [_][]const u8{ "-text", "-image", "-values", "-open", "-tags" };
const item_opts9 = [_][]const u8{ "-text", "-height", "-hidden", "-id", "-image", "-imageanchor", "-values", "-open", "-tags", "state" };

fn itemOpts(it: *ztcl.Interp) []const []const u8 {
    return if (it.tcl9()) &item_opts9 else &item_opts;
}

fn optIndex(it: *ztcl.Interp, names: []const []const u8, t: []const u8) ztcl.Error!usize {
    for (names, 0..) |n, k| if (std.mem.eql(u8, n, t)) return k;
    return it.fail("unknown option \"{s}\"", .{t});
}

fn itemValue(w: *Widget, it: *ztcl.Interp, item: *const Item, name: []const u8) ztcl.Error!Value {
    _ = w;
    const eq = std.mem.eql;
    if (eq(u8, name, "-text")) return itemText(it, item);
    if (eq(u8, name, "-image")) return kinds.restoreList(it, item.image, "");
    if (eq(u8, name, "-values")) return kinds.restoreList(it, item.values, item.values_kinds);
    if (eq(u8, name, "-open")) return if (item.open_word == .number) .{ .int = @intFromBool(item.open) } else .{ .str = @tagName(item.open_word) };
    if (eq(u8, name, "-tags")) return kinds.restoreList(it, item.tags, "");
    if (eq(u8, name, "-height")) return .{ .int = item.height };
    if (eq(u8, name, "-hidden")) return .{ .int = @intFromBool(item.hidden) };
    if (eq(u8, name, "-id")) return idValue(it, item);
    if (eq(u8, name, "-imageanchor")) return .{ .str = item.imageanchor };
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (ttk_style.state_names, 0..) |n, k| if (item.state & (@as(u16, 1) << @intCast(k)) != 0) try out.append(it.alloc(), .{ .str = n });
    return try ztcl.value.newList(it.alloc(), out.items);
}

pub fn itemList(w: *Widget, it: *ztcl.Interp, item: *const Item) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayList(Value) = .empty;
    for (itemOpts(it)) |n| try out.appendSlice(a, &.{ .{ .str = n }, try itemValue(w, it, item, n) });
    return try ztcl.value.newList(a, out.items);
}

const anchor_words = "n, ne, e, se, s, sw, w, nw, center, or \"\"";

/// Applies item options. Each value is checked before a change.
fn applyItem(w: *Widget, it: *ztcl.Interp, item: *Item, args: []const Value) ztcl.Error!void {
    const gpa = w.app.gpa;
    const names = itemOpts(it);
    const eq = std.mem.eql;
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const n = names[try optIndex(it, names, try it.str(args[i]))];
        if (i + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{n});
        const v = try it.str(args[i + 1]);
        if (eq(u8, n, "-image")) {
            if (v.len > 0) @import("../tkicons.zig").ensure(w.app, v);
            if (v.len > 0 and w.app.images.find(v) == null) return it.fail("image \"{s}\" {s}", .{ v, if (it.tcl9()) "does not exist" else "doesn't exist" });
        } else if (eq(u8, n, "-values") or eq(u8, n, "-tags")) {
            _ = try it.list(args[i + 1]);
        } else if (eq(u8, n, "-open") or eq(u8, n, "-hidden")) {
            _ = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
        } else if (eq(u8, n, "-height")) {
            const h = it.int(args[i + 1]) catch return options.notInt(it, v);
            if (h <= 0) return it.fail("Invalid item height {d}", .{h});
        } else if (eq(u8, n, "-imageanchor")) {
            if (v.len > 0 and std.meta.stringToEnum(options.Anchor, v) == null) return options.failCode(it, "TCL LOOKUP INDEX anchor", v, "bad anchor \"{s}\": must be " ++ anchor_words, .{v});
        } else if (eq(u8, n, "-id")) {
            if (!eq(u8, v, item.id)) return it.fail("Item id cannot be changed", .{});
        } else if (eq(u8, n, "state")) {
            _ = try ttk_style.parseSpec(it, args[i + 1]);
        }
    }
    i = 0;
    while (i < args.len) : (i += 2) {
        const n = names[optIndex(it, names, try it.str(args[i])) catch unreachable];
        const v = try it.str(args[i + 1]);
        if (eq(u8, n, "-text")) {
            setKept(gpa, it, &item.text, &item.text_kinds, args[i + 1], false) catch return error.OutOfMemory;
        } else if (eq(u8, n, "-image")) {
            setOwned(gpa, &item.image, v) catch return error.OutOfMemory;
        } else if (eq(u8, n, "-values")) {
            setKept(gpa, it, &item.values, &item.values_kinds, args[i + 1], true) catch return error.OutOfMemory;
        } else if (eq(u8, n, "-open")) {
            const on = options.parseBool(v).?;
            // A value that a script gives always goes to the root item.
            if (item == data(w).root) data(w).root_open = !on;
            setOpen(w, item, on);
            item.open_word = std.meta.stringToEnum(OpenWord, v) orelse .number;
        } else if (eq(u8, n, "-hidden")) {
            item.hidden = options.parseBool(v).?;
        } else if (eq(u8, n, "-height")) {
            item.height = @intCast(@min(it.int(args[i + 1]) catch unreachable, 1 << 16));
        } else if (eq(u8, n, "-imageanchor")) {
            setOwned(gpa, &item.imageanchor, v) catch return error.OutOfMemory;
        } else if (eq(u8, n, "state")) {
            const sp = ttk_style.parseSpec(it, args[i + 1]) catch unreachable;
            item.state = (item.state | sp.on) & ~sp.off;
        } else if (eq(u8, n, "-tags")) {
            setOwned(gpa, &item.tags, v) catch return error.OutOfMemory;
            for (try it.list(args[i + 1])) |t| _ = try ensureTag(w, try it.str(t));
        }
    }
    rowsChanged(w);
}

/// Opens or closes an item, with the move of the rows below it.
pub fn setOpen(w: *Widget, item: *Item, open: bool) void {
    const d = data(w);
    if (item == d.root) {
        if (d.root_open != open) item.open = open;
        d.root_open = open;
        return;
    }
    if (item.open == open) return;
    const shown = openShown(w, item);
    item.open = open;
    item.open_word = .number;
    if (item.children.items.len > 0 and !anim.reduced(w.app) and item.parent != null) {
        item.anim_from = shown;
        item.anim_start = w.app.platform.nowUs();
        item.animating = true;
    }
    rowsChanged(w);
}

/// The shown fraction of the children of an item: 0 closed, 1 open.
fn openShown(w: *Widget, item: *Item) f32 {
    const end: f32 = if (item.open) 1 else 0;
    if (!item.animating) return end;
    const app = w.app;
    const since = app.platform.nowUs() - item.anim_start;
    if (since >= open_us or app.part_end) {
        if (since >= open_us) item.animating = false;
        return end;
    }
    app.anim_more = true;
    const lin = @as(f32, @floatFromInt(@max(since, 0))) / @as(f32, @floatFromInt(open_us));
    app.notePartMove(item.anim_start, .{ .duration_ms = @intCast(@divTrunc(open_us, 1000)), .timing = easing.Timing.ease_out }, lin);
    const p = easing.Timing.ease_out.eval(lin);
    return item.anim_from + (end - item.anim_from) * p;
}

// ---- Tags ----

const tag_opts = [_][]const u8{ "-text", "-image", "-anchor", "-background", "-foreground", "-font" };

fn findTag(d: *const Data, name: []const u8) ?*Tag {
    for (d.tags.items) |t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

fn ensureTag(w: *Widget, name: []const u8) !*Tag {
    const d = data(w);
    if (findTag(d, name)) |t| return t;
    const gpa = w.app.gpa;
    const t = try gpa.create(Tag);
    t.* = .{ .name = try gpa.dupe(u8, name) };
    try d.tags.append(gpa, t);
    return t;
}

/// The slot of an option of `tag9.opts`.
fn tagSlot9(t: *Tag, k: usize) *[]u8 {
    return switch (k) {
        0 => &t.image,
        1 => &t.imageanchor,
        2 => &t.background,
        3 => &t.stripedbackground,
        4 => &t.foreground,
        5 => &t.font,
        else => &t.padding,
    };
}

/// A subcommand by its name or by a unique start, with the messages of
/// Tcl 9.
pub fn pickCommand(it: *ztcl.Interp, word: []const u8, list: []const []const u8) ztcl.Error!usize {
    for (list, 0..) |x, i| if (std.mem.eql(u8, x, word)) return i;
    var found: ?usize = null;
    var n: usize = 0;
    for (list, 0..) |x, i| if (std.mem.startsWith(u8, x, word)) {
        found = i;
        n += 1;
    };
    if (n == 1) return found.?;
    const words = try ttk_style.joinOr(it.alloc(), list);
    return options.failCode(it, "TCL LOOKUP INDEX command", word, "{s} command \"{s}\": must be {s}", .{ if (n > 1) "ambiguous" else "bad", word, words });
}

fn tagSlot(t: *Tag, k: usize) *[]u8 {
    return switch (k) {
        0 => &t.text,
        1 => &t.image,
        2 => &t.anchor,
        3 => &t.background,
        4 => &t.foreground,
        else => &t.font,
    };
}

fn hasTag(it: *ztcl.Interp, item: *const Item, name: []const u8) bool {
    const words = it.list(.{ .str = item.tags }) catch return false;
    for (words) |v| if (std.mem.eql(u8, it.str(v) catch continue, name)) return true;
    return false;
}

/// The colors and the font of the tags of an item: the first tag in the
/// list of the item that sets an option wins.
const Look = struct { bg: ?geom.Color = null, fg: ?geom.Color = null, font: ?[]const u8 = null };

fn lookOf(w: *Widget, item: *const Item) Look {
    const d = data(w);
    var l: Look = .{};
    if (item.tags.len == 0) return l;
    const it = w.app.it;
    const words = it.list(.{ .str = item.tags }) catch return l;
    for (words) |v| {
        const t = findTag(d, it.str(v) catch continue) orelse continue;
        if (l.bg == null and t.background.len > 0) l.bg = geom.Color.parseTk(t.background);
        if (l.fg == null and t.foreground.len > 0) l.fg = geom.Color.parseTk(t.foreground);
        if (l.font == null and t.font.len > 0) l.font = t.font;
    }
    return l;
}

// ---- Edits of the tree ----

pub fn isAncestor(a: *const Item, b: *const Item) bool {
    var x: ?*const Item = b;
    while (x) |y| : (x = y.parent) if (y == a) return true;
    return false;
}

pub fn unlink(item: *Item) void {
    const p = item.parent orelse return;
    if (std.mem.indexOfScalar(*Item, p.children.items, item)) |k| _ = p.children.orderedRemove(k);
    item.parent = null;
}

pub fn link(gpa: std.mem.Allocator, item: *Item, parent: *Item, at: usize) !void {
    try parent.children.insert(gpa, @min(at, parent.children.items.len), item);
    item.parent = parent;
    item.detached = false;
}

fn removeItem(w: *Widget, item: *Item) void {
    const d = data(w);
    for (item.children.items) |c| {
        c.parent = null;
        removeItem(w, c);
    }
    if (d.focus == item) d.focus = null;
    if (d.anchor == item) d.anchor = null;
    if (d.range_end == item) d.range_end = null;
    if (d.hover == item) d.hover = null;
    if (d.cell_focus) |c| if (c.item == item) {
        d.cell_focus = null;
    };
    if (d.cell_anchor) |c| if (c.item == item) {
        d.cell_anchor = null;
    };
    if (d.cell_range_end) |c| if (c.item == item) {
        d.cell_range_end = null;
    };
    var k: usize = 0;
    while (k < d.cells.count()) {
        if (d.cells.keys()[k].item == item) {
            d.cells.swapRemoveAt(k);
            queueSelect(w);
        } else k += 1;
    }
    tag9.dropItem(w, item);
    if (d.enter_cell) |c| if (c.item == item) {
        d.enter_cell = null;
    };
    if (item.sel) queueSelect(w);
    _ = d.items.remove(item.id);
    freeItem(w.app.gpa, item);
}

fn indexArg(it: *ztcl.Interp, v: Value, n: usize) ztcl.Error!usize {
    if (it.tcl9()) return tree9.clampIndex(it, v, n);
    const t = try it.str(v);
    if (std.mem.eql(u8, t, "end")) return n;
    const k = it.int(v) catch return options.notInt(it, t);
    return @intCast(std.math.clamp(k, 0, @as(i64, @intCast(n))));
}

// ---- The selection ----

pub fn queueSelect(w: *Widget) void {
    const d = data(w);
    d.sel_dirty = true;
    if (d.select_pending) return;
    d.select_pending = true;
    _ = w.app.loop.addNativeIdle(fireSelect, w) catch {
        d.select_pending = false;
    };
}

/// A change of `-stretch` lays out the columns again at idle time.
fn queueStretch(w: *Widget) void {
    const d = data(w);
    if (d.stretch_pending) return;
    d.stretch_pending = true;
    _ = w.app.loop.addNativeIdle(fireStretch, w) catch {
        d.stretch_pending = false;
    };
}

fn fireStretch(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    if (!w.alive() or w.data == null) return;
    data(w).stretch_pending = false;
    sync(w);
    repaint(w);
}

fn fireSelect(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    if (!w.alive() or w.data == null) return;
    data(w).select_pending = false;
    if (!data(w).sel_dirty) return;
    data(w).sel_dirty = false;
    const script = std.fmt.allocPrint(w.app.gpa, "event generate {{{s}}} <<TreeviewSelect>>", .{w.path}) catch return;
    defer w.app.gpa.free(script);
    _ = w.app.it.eval(script) catch |e| w.app.backgroundError(e);
}

/// Sends `<<TreeviewSelect>>` at the tail of the event queue for a
/// change of the selection by a command of Tcl 9, one for each command.
pub fn flushSelect(w: *Widget) void {
    const d = data(w);
    if (!d.sel_dirty) return;
    d.sel_dirty = false;
    const it = w.app.it;
    const script = std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewSelect>> -when tail", .{w.path}) catch return;
    _ = it.eval(script) catch |e| w.app.backgroundError(e);
}

pub fn setSel(w: *Widget, item: *Item, on: bool) void {
    if (item.sel == on or item == data(w).root) return;
    item.sel = on;
    queueSelect(w);
    repaint(w);
}

pub fn clearSel(w: *Widget) void {
    var iter = data(w).items.valueIterator();
    while (iter.next()) |v| setSel(w, v.*, false);
}

pub fn selection(w: *Widget, out: *std.ArrayList(Value), item: *Item, a: std.mem.Allocator) ztcl.Error!void {
    for (item.children.items) |c| {
        if (c.sel) try out.append(a, try idValue(w.app.it, c));
        try selection(w, out, c, a);
    }
}

/// `insert PARENT INDEX ?-id ID? ?-option value ...?`.
pub fn insertItem(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const gpa = w.app.gpa;
    const eq = std.mem.eql;
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} insert parent index ?-id id? -options...\"", .{w.path});
    const parent = try find(w, it, argv[2]);
    const at = try indexArg(it, argv[3], parent.children.items.len);
    var rest = argv[4..];
    var id_buf: ?[]u8 = null;
    var id_kinds: []u8 = &.{};
    if (rest.len >= 2 and eq(u8, try it.str(rest[0]), "-id")) {
        const id = try it.str(rest[1]);
        if (d.items.get(id) != null) return it.fail("Item {s} already exists", .{id});
        id_buf = try gpa.dupe(u8, id);
        // Tk 8.6 gives a text here.
        errdefer gpa.free(id_buf.?);
        if (it.tcl9()) id_kinds = try kinds.of(gpa, rest[1]);
        rest = rest[2..];
    }
    errdefer if (id_buf) |b| gpa.free(b);
    errdefer gpa.free(id_kinds);
    const id = id_buf orelse blk: {
        while (true) {
            d.serial += 1;
            const t = try std.fmt.allocPrint(gpa, "I{X:0>3}", .{d.serial});
            if (d.items.get(t) == null) break :blk t;
            gpa.free(t);
        }
    };
    const item = try gpa.create(Item);
    item.* = .{ .id = id, .id_kinds = id_kinds };
    id_buf = null;
    id_kinds = &.{};
    applyItem(w, it, item, rest) catch |e| {
        freeItem(gpa, item);
        return e;
    };
    item.animating = false;
    try d.items.put(gpa, item.id, item);
    try link(gpa, item, parent, at);
    rowsChanged(w);
    return idValue(it, item);
}

// ---- The subcommands ----

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    const app = w.app;
    const gpa = app.gpa;
    const a = it.alloc();
    const name = try it.str(argv[1]);
    const eq = std.mem.eql;
    if (it.tcl9()) if (try tree9.subcommand(w, it, argv, name)) |r| return r;
    if (eq(u8, name, "insert")) return try insertItem(w, it, argv);
    if (eq(u8, name, "item")) {
        if (argv.len < 3) return usage(it, w, "item item ?option ?value??...", "item item ?-option ?value??...");
        const item = try find(w, it, argv[2]);
        if (argv.len == 3) return try itemList(w, it, item);
        if (argv.len == 4) {
            const names = itemOpts(it);
            return try itemValue(w, it, item, names[try optIndex(it, names, try it.str(argv[3]))]);
        }
        try applyItem(w, it, item, argv[3..]);
        return Value.empty;
    }
    if (eq(u8, name, "children")) {
        if (argv.len != 3 and argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} children item ?newchildren?\"", .{w.path});
        const item = try find(w, it, argv[2]);
        if (argv.len == 3) {
            const out = try a.alloc(Value, item.children.items.len);
            for (item.children.items, out) |c, *o| o.* = try idValue(it, c);
            return try ztcl.value.newList(a, out);
        }
        const full = try findList(w, it, argv[3]);
        // An item that the list names twice stays at its first place.
        var uniq: std.ArrayList(*Item) = .empty;
        var seen = std.AutoHashMap(*Item, void).init(a);
        for (full) |c| {
            if ((try seen.getOrPut(c)).found_existing) continue;
            try uniq.append(a, c);
        }
        const list = uniq.items;
        if (it.tcl9()) for (list) |c| if (c == d.root) return it.fail("Cannot insert root as child item", .{});
        for (list) |c| if (isAncestor(c, item)) return it.fail("Cannot insert {s} as descendant of {s}", .{ c.id, item.id });
        for (item.children.items) |c| {
            c.parent = null;
            c.detached = true;
        }
        item.children.clearRetainingCapacity();
        for (list) |c| {
            unlink(c);
            try link(gpa, c, item, item.children.items.len);
        }
        rowsChanged(w);
        dropDetachedFocus(w);
        return Value.empty;
    }
    if (eq(u8, name, "parent") or eq(u8, name, "next") or eq(u8, name, "prev") or eq(u8, name, "index")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} item\"", .{ w.path, name });
        const item = try find(w, it, argv[2]);
        const p = item.parent orelse return if (name[0] == 'i') Value{ .int = 0 } else Value.empty;
        const k = std.mem.indexOfScalar(*Item, p.children.items, item).?;
        switch (name[0]) {
            'p' => if (name[1] == 'a') return try idValue(it, p) else return if (k > 0) try idValue(it, p.children.items[k - 1]) else Value.empty,
            'n' => return if (k + 1 < p.children.items.len) try idValue(it, p.children.items[k + 1]) else Value.empty,
            else => return .{ .int = @intCast(k) },
        }
    }
    if (eq(u8, name, "exists")) {
        if (argv.len != 3) return usage(it, w, "exists itemid", "exists item");
        return .{ .int = @intFromBool(d.items.get(try it.str(argv[2])) != null) };
    }
    if (eq(u8, name, "delete") or eq(u8, name, "detach")) {
        if (argv.len != 3) {
            // Tk 8.6 names the word of delete "items", and Tk 9.1 that of detach.
            if (eq(u8, name, "delete")) return usage(it, w, "delete items", "delete item");
            return usage(it, w, "detach item", "detach items");
        }
        const list = try findList(w, it, argv[2]);
        const is_delete = eq(u8, name, "delete");
        // TreeviewDeleteCommand and TreeviewDetachCommand of ttkTreeview.c
        // refuse the root item.
        for (list) |x| if (x == d.root) {
            return options.failCode(it, "TTK TREE ROOT", null, "Cannot {s} root item", .{name});
        };
        // The ids of the list, in memory of this command. A delete frees
        // its item and each item below it, and the list can name such an
        // item again: the same id twice, or an item under one that went
        // before. So each turn finds its item by the id, and reads no
        // item of the list.
        const ids = try it.alloc().alloc([]const u8, list.len);
        for (list, ids) |item, *id| id.* = try it.alloc().dupe(u8, item.id);
        for (ids) |id| {
            const item = d.items.get(id) orelse continue;
            if (item == d.root) continue;
            if (is_delete) {
                unlink(item);
                removeItem(w, item);
            } else {
                unlink(item);
                item.detached = true;
            }
        }
        rowsChanged(w);
        dropDetachedFocus(w);
        return Value.empty;
    }
    if (eq(u8, name, "move")) {
        if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} move item parent index\"", .{w.path});
        const item = try find(w, it, argv[2]);
        const parent = try find(w, it, argv[3]);
        if (isAncestor(item, parent)) return it.fail("Cannot insert {s} as descendant of {s}", .{ item.id, parent.id });
        var at = try indexArg(it, argv[4], parent.children.items.len);
        if (item.parent == parent) {
            const old = std.mem.indexOfScalar(*Item, parent.children.items, item).?;
            // 9.1 counts INDEX with the item in its old place, and 8.6
            // counts it in the list without the item.
            if (it.tcl9() and old < at) at -= 1;
            at = @min(at, parent.children.items.len - 1);
        }
        unlink(item);
        try link(gpa, item, parent, at);
        rowsChanged(w);
        return Value.empty;
    }
    if (eq(u8, name, "set")) {
        if (argv.len < 3 or argv.len > 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set item ?column ?value??\"", .{w.path});
        const item = try find(w, it, argv[2]);
        const vals = try itemValues(it, item);
        if (argv.len == 3) {
            var out: std.ArrayList(Value) = .empty;
            for (d.cols.items[1..], 0..) |c, k| if (k < vals.len) try out.appendSlice(a, &.{ .{ .str = c.id }, vals[k] });
            return try ztcl.value.newList(a, out.items);
        }
        const k = try columnArg(w, it, argv[3]);
        if (k == 0) return it.fail("Display column #0 cannot be set", .{});
        if (argv.len == 4) return if (k - 1 < vals.len) vals[k - 1] else Value.empty;
        var next: std.ArrayList(Value) = .empty;
        try next.appendSlice(a, vals);
        while (next.items.len < k) try next.append(a, Value.empty);
        next.items[k - 1] = argv[4];
        setKept(gpa, it, &item.values, &item.values_kinds, try ztcl.value.newList(a, next.items), true) catch return error.OutOfMemory;
        repaint(w);
        return Value.empty;
    }
    if (eq(u8, name, "column") or eq(u8, name, "heading")) return try cmdColumn(w, it, argv, name[0] == 'h');
    if (eq(u8, name, "selection") and it.tcl9()) return try sel9.selection(w, it, argv);
    if (eq(u8, name, "cellselection")) return try sel9.cellselection(w, it, argv);
    if (eq(u8, name, "search")) return try find9.search(w, it, argv);
    if (eq(u8, name, "sort")) return try find9.sort(w, it, argv);
    if (eq(u8, name, "cellfocus")) return try sel9.cellfocus(w, it, argv);
    if (eq(u8, name, "selection")) return try cmdSelection(w, it, argv);
    if (eq(u8, name, "focus")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} focus {s}\"", .{ w.path, if (it.tcl9()) "?item?" else "?newFocus?" });
        if (argv.len == 2) {
            // A focus cell is the answer of `cellfocus` only.
            const f = if (d.cell_focus == null) d.focus else null;
            return if (f) |x| try idValue(it, x) else Value.empty;
        }
        const t = try it.str(argv[2]);
        const item = if (t.len == 0) null else try find(w, it, argv[2]);
        if (it.tcl9()) if (item) |x| if (tree9.isDetached(d, x)) return it.fail("detached item", .{});
        setFocus(w, item);
        return Value.empty;
    }
    if (eq(u8, name, "see")) {
        if (argv.len != 3 and !(argv.len == 4 and it.tcl9())) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} see item\"", .{w.path});
        const item = try find(w, it, argv[2]);
        const col: ?usize = if (argv.len == 4) try columnArg(w, it, argv[3]) else null;
        // A detached item has no row, and its cell does not scroll.
        if (see(w, item)) if (col) |c| seeColumn(w, c);
        return Value.empty;
    }
    if (eq(u8, name, "bbox")) {
        if (argv.len != 3 and argv.len != 4) return usage(it, w, "bbox itemid ?column", "bbox item ?column?");
        const item = try find(w, it, argv[2]);
        const col: ?usize = if (argv.len == 4) try columnArg(w, it, argv[3]) else null;
        const r = itemBox(w, item, col) orelse return Value.empty;
        const vals = [_]Value{ .{ .int = r.x }, .{ .int = r.y }, .{ .int = r.w }, .{ .int = r.h } };
        return try ztcl.value.newList(a, &vals);
    }
    if (eq(u8, name, "identify")) return try cmdIdentify(w, it, argv);
    if (eq(u8, name, "tag")) return try cmdTag(w, it, argv);
    if (eq(u8, name, "xview") or eq(u8, name, "yview")) {
        sync(w);
        const y = name[0] == 'y';
        const v = if (y) &d.vy else &d.vx;
        const st: scroll.Steps = if (y) .{ .unit = @floatFromInt(rowH(w)), .page = @max(v.visible - @as(f64, @floatFromInt(rowH(w))), 1) } else .{ .unit = 10, .page = @max(v.visible - 10, 10) };
        const idx_unit: f64 = if (y) st.unit else 1;
        const r = try scroll.command(w, it, argv, v, st, true);
        if (r == null) {
            const n = it.int(argv[2]) catch {
                const t = try it.str(argv[2]);
                // Tcl_GetIntFromObj gives an overflow for a decimal integer past 64 bits.
                if (allDigits(t)) return it.failWords(&.{ "ARITH", "IOVERFLOW", "integer value too large to represent" }, "integer value too large to represent", .{});
                return options.notInt(it, t);
            };
            v.moveTo(w, @as(f64, @floatFromInt(@max(n, 0))) * idx_unit, scroll.step_us);
        }
        // In Tk 9.1 the view of rows starts at a whole row.
        if (y and argv.len > 2 and it.tcl9() and st.unit > 0) v.moveTo(w, @round(v.pos / st.unit) * st.unit, scroll.step_us);
        if (argv.len > 2) {
            report(w);
            repaint(w);
        }
        return r orelse Value.empty;
    }
    if (eq(u8, name, "drag")) {
        if (argv.len != 4) return usage(it, w, "drag column xposition", "drag column position");
        const k = try columnArg(w, it, argv[2]);
        const x = try it.int(argv[3]);
        try dragColumn(w, k, x);
        return Value.empty;
    }
    if (eq(u8, name, "drop")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} drop\"", .{w.path});
        dropColumn(w);
        return Value.empty;
    }
    return null;
}

fn cmdColumn(w: *Widget, it: *ztcl.Interp, argv: []const Value, heading: bool) ztcl.Error!Value {
    const word = if (heading) "heading" else "column";
    if (argv.len < 3) {
        if (it.tcl9()) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} column ?-option ?value??...\"", .{ w.path, word });
        return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} column -option value...\"", .{ w.path, word });
    }
    const d = data(w);
    const a = it.alloc();
    const k = try columnArg(w, it, argv[2]);
    const c = d.cols.items[k];
    // The values to read: the tree column has the id #0 in Tk 9.1.
    var cv: *const Column = c;
    if (k == 0 and it.tcl9()) {
        const copy = try a.create(Column);
        copy.* = c.*;
        copy.id = @constCast("#0");
        cv = copy;
    }
    const names: []const []const u8 = if (heading) &.{ "-text", "-image", "-anchor", "-command", "state" } else if (it.tcl9()) &.{ "-width", "-minwidth", "-stretch", "-anchor", "-id", "-separator" } else &.{ "-width", "-minwidth", "-stretch", "-anchor", "-id" };
    const valueOf = struct {
        fn f(ip: *ztcl.Interp, col: *const Column, h: bool, i: usize) ztcl.Error!Value {
            if (h) return switch (i) {
                0 => kinds.restore(ip, col.h_text, col.h_text_kinds),
                // Tk 9.1 gives a list, also for no image.
                1 => if (ip.tcl9() and col.h_image.len == 0) ztcl.value.newList(ip.alloc(), &.{}) else kinds.restoreList(ip, col.h_image, ""),
                2 => .{ .str = @tagName(col.h_anchor) },
                3 => kinds.restore(ip, col.h_command, col.h_command_kinds),
                else => .{ .str = col.h_state },
            };
            return switch (i) {
                0 => .{ .int = col.width_given orelse col.width },
                1 => .{ .int = col.minwidth_given orelse col.minwidth },
                2 => .{ .int = @intFromBool(col.stretch) },
                3 => .{ .str = @tagName(col.anchor) },
                4 => .{ .str = col.id },
                else => .{ .int = @intFromBool(col.separator) },
            };
        }
    }.f;
    if (argv.len == 3) {
        var out: std.ArrayList(Value) = .empty;
        for (names, 0..) |n, i| try out.appendSlice(a, &.{ .{ .str = n }, try valueOf(it, cv, heading, i) });
        return try ztcl.value.newList(a, out.items);
    }
    if (argv.len == 4) return try valueOf(it, cv, heading, try optIndex(it, names, try it.str(argv[3])));
    // Check each value, then apply.
    var pass: u8 = 0;
    while (pass < 2) : (pass += 1) {
        var i: usize = 3;
        while (i < argv.len) : (i += 2) {
            const n = try optIndex(it, names, try it.str(argv[i]));
            if (i + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{names[n]});
            const v = try it.str(argv[i + 1]);
            const apply = pass == 1;
            if (heading) switch (n) {
                0 => if (apply) setKept(w.app.gpa, it, &c.h_text, &c.h_text_kinds, argv[i + 1], false) catch return error.OutOfMemory,
                1 => {
                    // Tk 9.1 takes the name of any image here.
                    if (v.len > 0) @import("../tkicons.zig").ensure(w.app, v);
                    if (v.len > 0 and !it.tcl9() and w.app.images.find(v) == null) return it.fail("image \"{s}\" doesn't exist", .{v});
                    if (apply) setOwned(w.app.gpa, &c.h_image, v) catch return error.OutOfMemory;
                },
                2 => {
                    const an = try parseAnchor(it, v);
                    if (apply) c.h_anchor = an;
                },
                3 => if (apply) setKept(w.app.gpa, it, &c.h_command, &c.h_command_kinds, argv[i + 1], false) catch return error.OutOfMemory,
                else => {
                    // Tk 9.1 checks each name of the state.
                    if (it.tcl9()) for (try it.list(.{ .str = v })) |x| {
                        const sw = try it.str(x);
                        const bare = if (sw.len > 0 and sw[0] == '!') sw[1..] else sw;
                        for (ttk_style.state_names) |sn| {
                            if (std.mem.eql(u8, sn, bare)) break;
                        } else return it.fail("Invalid state name {s}", .{bare});
                    };
                    if (apply) setOwned(w.app.gpa, &c.h_state, v) catch return error.OutOfMemory;
                },
            } else switch (n) {
                0, 1 => {
                    const px = options.parsePixels(v, w.app.scaling) orelse return options.notInt(it, v);
                    if (apply) {
                        const given: ?i32 = if (px < 0 and it.tcl9()) @intCast(@max(px, std.math.minInt(i32))) else null;
                        if (n == 0) {
                            c.width = @max(px, 0);
                            c.req = c.width;
                            c.width_given = given;
                        } else {
                            c.minwidth = @max(px, 0);
                            c.minwidth_given = given;
                        }
                    }
                },
                2 => {
                    const b = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
                    if (apply) {
                        c.stretch = b;
                        queueStretch(w);
                    }
                },
                3 => {
                    const an = try parseAnchor(it, v);
                    if (apply) c.anchor = an;
                },
                4 => return it.fail("Attempt to change read-only option", .{}),
                else => {
                    const b = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
                    if (apply) c.separator = b;
                },
            }
        }
    }
    // ConfigureColumn of generic/ttk/ttkTreeview.c: a widget that is not
    // mapped yet sets the requested size again. In Tk 8.6.16 a mapped
    // widget keeps its size: RecomputeSlack and ResizeColumns(TreeWidth)
    // empty the slack, so the next layout gives the width of the widget,
    // or the lack, to the columns with `-stretch`. Tk 9.1 keeps the slack.
    if (!heading and w.laid and !it.tcl9()) data(w).slack = 0;
    if (!heading and w.laid) {
        w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
        queueStretch(w);
    } else rowsChanged(w);
    return Value.empty;
}

fn parseAnchor(it: *ztcl.Interp, v: []const u8) ztcl.Error!options.Anchor {
    return std.meta.stringToEnum(options.Anchor, v) orelse options.failAnchor(it, v);
}

fn cmdSelection(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const a = it.alloc();
    if (argv.len == 2) {
        var out: std.ArrayList(Value) = .empty;
        try selection(w, &out, d.root, a);
        return try ztcl.value.newList(a, out.items);
    }
    const ops = [_][]const u8{ "add", "remove", "set", "toggle" };
    const op = try it.str(argv[2]);
    var which: ?usize = null;
    for (ops, 0..) |o, i| if (std.mem.eql(u8, o, op)) {
        which = i;
    };
    // TreeviewSelectionCommand of ttkTreeview.c checks the count of words
    // first, then the operation (Tcl_GetIndexFromObjStruct).
    if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} selection ?add|remove|set|toggle items?\"", .{w.path});
    if (which == null) return options.failCode(it, "TCL LOOKUP INDEX {selection operation}", op, "bad selection operation \"{s}\": must be {s}", .{ op, if (it.tcl9()) "add, remove, set, or toggle" else "set, add, remove, or toggle" });
    const list = try findList(w, it, argv[3]);
    switch (which.?) {
        0 => for (list) |x| setSel(w, x, true),
        1 => for (list) |x| setSel(w, x, false),
        2 => {
            // A set with items sends the event, also when nothing changes.
            if (list.len > 0) queueSelect(w);
            var iter = d.items.valueIterator();
            while (iter.next()) |v| {
                const on = std.mem.indexOfScalar(*Item, list, v.*) != null;
                setSel(w, v.*, on);
            }
        },
        else => for (list) |x| setSel(w, x, !x.sel),
    }
    return Value.empty;
}

// ---- The places of the rows ----

/// The box of an item, or of one of its cells, in the window, with no
/// animation. An item that does not show, or a row outside the window,
/// gives null.
fn itemBox(w: *Widget, item: *Item, col: ?usize) ?geom.Rect {
    const d = data(w);
    sync(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const k = rowIndex(w, item, a) orelse return null;
    const r = rowsRect(w);
    const rh = rowH(w);
    const nrows = (rows(w, a) catch return null).len;
    // A title row does not scroll; a scrolled row under the band of the
    // title rows does not show.
    const nt = titleRows(w, nrows);
    const yoff: i64 = if (k < nt) 0 else num.pxRound(d.vy.pos);
    const y64 = @as(i64, r.y) + @as(i64, @intCast(k)) * rh - yoff;
    if (y64 > std.math.maxInt(i32) / 2) return null;
    const y: i32 = @intCast(y64);
    const top = if (k < nt) r.y else r.y + @as(i32, @intCast(nt)) * rh;
    if (y + rh <= top or y >= r.y + r.h) return null;
    const cols = shownCols(w, a) catch return null;
    if (col) |c| {
        const pos = std.mem.indexOfScalar(usize, cols, c) orelse return null;
        const xoff = if (pos < titleCols(w, cols)) 0 else num.pxRound(d.vx.pos);
        // The cell of the tree column starts after the indent of the level of the item.
        const ind = if (c == 0) levelPx(depth(item), indentOf(w)) else 0;
        return .{ .x = r.x + columnX(w, cols, pos) - xoff + ind, .y = y, .w = d.cols.items[c].width - ind, .h = rh };
    }
    const xoff = num.pxRound(d.vx.pos);
    return .{ .x = r.x - xoff, .y = y, .w = totalWidth(w, cols), .h = rh };
}

/// The rows in view and the row with the focus. The name of a row has the
/// text of each column that shows.
fn access(w: *Widget, a: std.mem.Allocator, d: *@import("../a11y.zig").Detail) anyerror!void {
    const t = data(w);
    d.multiselect = selectMode(w) == 2;
    sync(w);
    const rs = try rows(w, a);
    const cols = try shownCols(w, a);
    const r = rowsRect(w);
    const rh = @max(rowH(w), 1);
    const nt = titleRows(w, rs.len);
    const yoff: i64 = num.pxRound(t.vy.pos);
    var places: std.AutoHashMapUnmanaged(*const Item, Place) = .empty;
    for (rs, 0..) |item, k| {
        const y = @as(i64, r.y) + @as(i64, @intCast(k)) * rh - (if (k < nt) 0 else yoff);
        const top = if (k < nt) @as(i64, r.y) else @as(i64, r.y) + @as(i64, @intCast(nt)) * rh;
        const shown = y + rh > top and y < r.y + r.h;
        if (!shown and item != t.focus) continue;
        if (item == t.focus) d.active = d.items.items.len;
        var name: std.ArrayList(u8) = .empty;
        const vals = w.app.it.list(.{ .str = item.values }) catch &.{};
        for (cols) |c| {
            const cell = if (c == 0) item.text else if (c - 1 < vals.len) w.app.it.str(vals[c - 1]) catch "" else "";
            if (cell.len == 0) continue;
            if (name.items.len > 0) try name.appendSlice(a, ", ");
            try name.appendSlice(a, cell);
        }
        if (name.items.len == 0) try name.appendSlice(a, item.text);
        const place = try placeOf(a, &places, item);
        try d.items.append(a, .{
            .key = item.id,
            .role = "treeitem",
            .name = name.items,
            .rect = .{ .x = r.x, .y = @intCast(std.math.clamp(y, std.math.minInt(i32), std.math.maxInt(i32))), .w = r.w, .h = rh },
            .selected = item.sel,
            .expanded = if (item.children.items.len > 0) item.open else null,
            .level = @intCast(depth(item) + 1),
            .pos = place.pos,
            .size = place.size,
        });
    }
}

/// The place of a row among its siblings that show, from 1, and their
/// count. The page asks at each frame, so a parent keeps where the last
/// call stopped: the rows come in their order, and each list of siblings
/// is read one time.
const Place = struct { next: usize = 0, pos: usize = 0, size: usize = 0 };

fn placeOf(a: std.mem.Allocator, places: *std.AutoHashMapUnmanaged(*const Item, Place), item: *const Item) !Place {
    const parent = item.parent orelse return .{};
    const got = try places.getOrPut(a, parent);
    const p = got.value_ptr;
    const kids = parent.children.items;
    if (!got.found_existing) {
        p.* = .{};
        for (kids) |x| p.size += @intFromBool(!x.hidden);
    }
    while (p.next < kids.len) {
        const x = kids[p.next];
        p.next += 1;
        p.pos += @intFromBool(!x.hidden);
        if (x == item) break;
    }
    return p.*;
}

/// Gives false when the item has no row: detached, or under a hidden item.
pub fn see(w: *Widget, item: *Item) bool {
    const d = data(w);
    // `see` opens the ancestors of the item. In Tk 9.1 a detached item
    // keeps them as they are.
    if (w.app.it.tcl9() and tree9.isDetached(d, item)) return false;
    var p = item.parent;
    while (p) |x| : (p = x.parent) {
        setOpen(w, x, true);
    }
    sync(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const k = rowIndex(w, item, a) orelse return false;
    // A title row stays in place: only the other rows scroll, under
    // the band of the title rows.
    const rs = rows(w, a) catch return false;
    const nt = titleRows(w, rs.len);
    if (k < nt) return true;
    const rh: f64 = @floatFromInt(rowH(w));
    const band = @as(f64, @floatFromInt(nt)) * rh;
    const top = @as(f64, @floatFromInt(k)) * rh;
    const vis = d.vy.visible;
    if (top - band < d.vy.pos) {
        d.vy.moveTo(w, @max(top - band, 0), scroll.step_us);
    } else if (top + rh - band > d.vy.pos + vis) {
        d.vy.moveTo(w, top + rh - band - vis, scroll.step_us);
    }
    report(w);
    repaint(w);
    return true;
}

/// `see ITEM COLUMN` of Tk 9: scrolls the shown column `col` into view
/// when it is not a title column.
pub fn seeColumn(w: *Widget, col: usize) void {
    const d = data(w);
    sync(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const cols = shownCols(w, arena.allocator()) catch return;
    const i = std.mem.indexOfScalar(usize, cols, col) orelse return;
    const nt = titleCols(w, cols);
    if (i < nt) return;
    const band: f64 = @floatFromInt(columnX(w, cols, nt));
    const left: f64 = @floatFromInt(columnX(w, cols, i));
    const right = left + @as(f64, @floatFromInt(d.cols.items[col].width));
    if (left - band < d.vx.pos) {
        d.vx.moveTo(w, @max(left - band, 0), scroll.step_us);
    } else if (right - band > d.vx.pos + d.vx.visible) {
        // Tk puts the left edge of the column at the left of the view.
        d.vx.moveTo(w, std.math.clamp(left - band, 0, @max(d.vx.total - d.vx.visible, 0)), scroll.step_us);
    }
    report(w);
    repaint(w);
}

const Region = enum { nothing, heading, separator, tree, cell };

pub const Hit = struct { region: Region = .nothing, item: ?*Item = null, col: ?usize = null, shown_col: usize = 0, x_in: i32 = 0, depth: i32 = 0 };

pub fn hitTest(w: *Widget, x: i64, y: i64) Hit {
    const d = data(w);
    sync(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const c = content(w);
    var h: Hit = .{};
    const cols = shownCols(w, a) catch return h;
    // A point over the title columns sees them with no scroll.
    const band = columnX(w, cols, titleCols(w, cols));
    const xoff = if (x - c.x < band) 0 else num.pxRound(d.vx.pos);
    const cx: i64 = x - c.x + xoff;
    // The column under the point, and a heading border near it.
    var edge: i64 = 0;
    // As in Tk, the first column from its left edge to 4 pixels past its
    // right edge: a point on the edge of two columns is in the left one.
    for (cols, 0..) |k, i| {
        const cw = d.cols.items[k].width;
        if (h.col == null and cx >= edge and cx <= edge + cw + col_halo) {
            h.col = k;
            h.shown_col = i;
            h.x_in = @intCast(cx - edge);
        }
        edge += cw;
    }
    const hh = headH(w);
    if (hh > 0 and y >= c.y and y < c.y + hh) {
        var e: i64 = 0;
        for (cols, 0..) |k, i| {
            e += d.cols.items[k].width;
            if (@abs(cx - e) <= halo) {
                h.region = .separator;
                h.col = k;
                h.shown_col = i;
                return h;
            }
        }
        if (h.col != null) h.region = .heading;
        return h;
    }
    const r = rowsRect(w);
    // Tk 9.1 gives the row of a point to the right of the last column.
    if (y < r.y or y >= r.y + r.h or (h.col == null and !w.app.it.tcl9())) return h;
    const rs = rows(w, a) catch return h;
    const tband = @as(i64, @intCast(titleRows(w, rs.len))) * rowH(w);
    const ty = y - r.y + (if (y - r.y < tband) 0 else num.pxRound(d.vy.pos));
    if (ty < 0) return h;
    const k: usize = @intCast(@divTrunc(ty, rowH(w)));
    if (k >= rs.len) return h;
    h.item = rs[k];
    h.depth = depth(rs[k]);
    h.region = if (h.col == null) .nothing else if (h.col.? == 0) .tree else .cell;
    return h;
}

/// A screen distance: a number with an optional unit c, i, m, or p.
fn pixArg(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!i64 {
    const t = try it.str(v);
    // TreeviewIdentifyCommand and TreeviewHorribleIdentify of
    // ttkTreeview.c call Tk_GetPixelsFromObj.
    return options.parsePixels(t, w.app.scaling) orelse if (it.tcl9())
        options.failCode(it, "TK VALUE PIXELS", null, "expected screen distance but got \"{s}\"", .{t})
    else
        options.failCode(it, "TK VALUE PIXELS", null, "bad screen distance \"{s}\"", .{t});
}

fn cmdIdentify(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    if (argv.len == 4) {
        // The form of Tk 8.5: `identify x y`.
        const h = hitTest(w, try pixArg(w, it, argv[2]), try pixArg(w, it, argv[3]));
        return switch (h.region) {
            .heading, .separator => .{ .str = try std.fmt.allocPrint(a, "heading #{d}", .{shownNumber(w, h)}) },
            // As in Tk 8.6: the element under a tree column, the column
            // number of a cell.
            .tree => .{ .str = try std.fmt.allocPrint(a, "item {s} {s}", .{ h.item.?.id, elementAt(w, h) }) },
            .cell => .{ .str = try std.fmt.allocPrint(a, "cell {s} #{d}", .{ h.item.?.id, shownNumber(w, h) }) },
            .nothing => .{ .str = "nothing" },
        };
    }
    if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify command x y\"", .{w.path});
    const cmds = [_][]const u8{ "region", "item", "column", "row", "element", "cell" };
    const t = try it.str(argv[2]);
    var which: ?usize = null;
    const n_cmds: usize = if (it.tcl9()) cmds.len else cmds.len - 1;
    for (cmds[0..n_cmds], 0..) |c, i| if (std.mem.eql(u8, c, t)) {
        which = i;
    };
    if (which == null) return options.failCode(it, "TCL LOOKUP INDEX command", t, "bad command \"{s}\": must be region, item, column, row, {s}", .{ t, if (it.tcl9()) "element, or cell" else "or element" });
    const h = hitTest(w, try pixArg(w, it, argv[3]), try pixArg(w, it, argv[4]));
    switch (which.?) {
        5 => {
            const item = h.item orelse return Value.empty;
            if (h.col == null) return Value.empty;
            const col = try std.fmt.allocPrint(a, "#{d}", .{shownNumber(w, h)});
            return try ztcl.value.newList(a, &.{ try idValue(it, item), .{ .str = col } });
        },
        0 => return .{ .str = @tagName(h.region) },
        1, 3 => return if (h.item) |x| try idValue(it, x) else Value.empty,
        2 => return if (h.col != null) Value{ .str = try std.fmt.allocPrint(a, "#{d}", .{shownNumber(w, h)}) } else Value.empty,
        else => {
            if (h.item == null) return Value.empty;
            return .{ .str = elementAt(w, h) };
        },
    }
}

/// The name of the element of an item under a hit.
fn elementAt(w: *Widget, h: Hit) []const u8 {
    const item = h.item.?;
    if (h.col.? != 0) return "text";
    const indent = indentOf(w);
    const ind = levelPx(h.depth, indent);
    if (h.x_in >= ind and h.x_in < ind + indent) return "Treeitem.indicator";
    if (h.x_in < ind) return "padding";
    // As in Tk, the text element is as wide as the text: a point
    // past its end is on the padding of the item.
    var end = ind + indent;
    if (item.image.len > 0) if (w.app.images.find(item.image)) |ph| {
        end += @as(i32, @intCast(ph.logicalWidth())) + 4;
    };
    var font = w.style.font;
    if (lookOf(w, item).font) |fname| font = font_mod.Fonts.parseTk(fname, w.style.font, w.app.scaling) orelse font;
    end += paint.textAdvance(w.app, item.text, font);
    if (h.x_in >= end) return "padding";
    return "text";
}

/// The `#n` number of the column of a hit.
fn shownNumber(w: *Widget, h: Hit) usize {
    return if (showTree(w)) h.shown_col else h.shown_col + 1;
}

/// `drag COLUMN X`: DragColumn of ttkTreeview.c. The column takes the
/// move of its right edge, the columns at its left with -stretch take
/// what it cannot, and the columns at its right and the slack give it.
fn dragColumn(w: *Widget, k: usize, x: i64) ztcl.Error!void {
    const d = data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const cols = try shownCols(w, arena.allocator());
    const pos = std.mem.indexOfScalar(usize, cols, k) orelse return;
    const c = content(w);
    // A title column does not scroll.
    const xoff = if (pos < titleCols(w, cols)) 0 else num.pxRound(d.vx.pos);
    const right: i64 = c.x + columnX(w, cols, pos) - xoff + d.cols.items[k].width;
    const delta: i32 = @intCast(std.math.clamp(x - right, -num.max_px, num.max_px));
    const moved = stretchCol(d.cols.items[k], delta);
    const dl = delta - (if (pos > 0) shoveLeft(w, cols, pos - 1, delta - moved) else delta - moved);
    const dr = shoveRight(w, cols, pos + 1, pickupSlack(d, -dl));
    d.slack += dr;
    rowsChanged(w);
}

/// `drop`: ResizeColumns to the width of the columns, which empties the
/// slack, as TreeviewDropCommand of ttkTreeview.c does.
fn dropColumn(w: *Widget) void {
    const d = data(w);
    var buf: [256]usize = undefined;
    var fba = std.heap.FixedBufferAllocator.init(std.mem.sliceAsBytes(&buf));
    const cols = shownCols(w, fba.allocator()) catch return;
    const delta = totalWidth(w, cols) - (totalWidth(w, cols) + d.slack);
    const rest = distributeWidth(w, cols, pickupSlack(d, delta));
    d.slack += shoveLeft(w, cols, cols.len - 1, rest);
    rowsChanged(w);
}

// ---- Tags ----

fn cmdTag(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(w);
    const a = it.alloc();
    const gpa = w.app.gpa;
    const ops = [_][]const u8{ "add", "bind", "configure", "has", "names", "remove" };
    const k = if (it.tcl9()) blk: {
        if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag option ?arg ...?\"", .{w.path});
        const name = tag9.ops[try pickCommand(it, try it.str(argv[2]), &tag9.ops)];
        if (std.mem.eql(u8, name, "cell")) return try tag9.cell(w, it, argv);
        if (std.mem.eql(u8, name, "delete")) return try tagDelete(w, it, argv);
        if (std.mem.eql(u8, name, "configure")) return try tagConfigure9(w, it, argv);
        for (ops, 0..) |o, i| if (std.mem.eql(u8, o, name)) break :blk i;
        unreachable;
    } else blk: {
        if (argv.len < 3) return usage(it, w, "tag option ?arg ...?", "tag command ?arg arg...?");
        const op = try it.str(argv[2]);
        for (ops, 0..) |o, i| if (std.mem.eql(u8, o, op)) break :blk i;
        return options.failCode(it, "TCL LOOKUP INDEX command", op, "{s} command \"{s}\": must be add, bind, configure, has, names, or remove", .{ if (op.len == 0) "ambiguous" else "bad", op });
    };
    switch (k) {
        0 => {
            if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag add tagName items\"", .{w.path});
            const tn = try it.str(argv[3]);
            const list = try findList(w, it, argv[4]);
            if (it.tcl9()) for (list) |item| if (item == d.root) return it.fail("cannot tag root item", .{});
            _ = try ensureTag(w, tn);
            for (list) |item| {
                if (hasTag(it, item, tn)) continue;
                var l: std.ArrayList(Value) = .empty;
                try l.appendSlice(a, try it.list(.{ .str = item.tags }));
                try l.append(a, .{ .str = tn });
                setOwned(gpa, &item.tags, try it.str(try ztcl.value.newList(a, l.items))) catch return error.OutOfMemory;
            }
            repaint(w);
            return Value.empty;
        },
        1 => {
            if (argv.len < 4 or argv.len > 6) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag bind tagName ?sequence? ?script?\"", .{w.path});
            const tn = try it.str(argv[3]);
            if (argv.len == 4) {
                const pats = try d.bindings.list(tn, a);
                const vals = try a.alloc(Value, pats.len);
                for (pats, vals) |p, *sv| {
                    var b: [128]u8 = undefined;
                    sv.* = .{ .str = try a.dupe(u8, bind.formatPattern(p, &b)) };
                }
                return try ztcl.value.wrapList(a, vals);
            }
            const p = try bind.parsePattern(it, try it.str(argv[4]));
            switch (p.type) {
                .key_press, .key_release, .button_press, .button_release, .motion, .virtual => {},
                .enter, .leave => if (!it.tcl9()) return it.fail("unsupported event {s}\nonly key, button, motion, and virtual events supported", .{try it.str(argv[4])}),
                else => return it.fail("unsupported event {s}\nonly key, button, motion, {s}and virtual events supported", .{ try it.str(argv[4]), if (it.tcl9()) "enter, leave, " else "" }),
            }
            if (argv.len == 5) {
                const v = d.bindings.getValue(tn, p) orelse return Value.empty;
                if (it.holdsCommandValue(v)) return v;
                return .{ .str = try a.dupe(u8, try it.str(v)) };
            }
            _ = try ensureTag(w, tn);
            d.bindings.setValue(it, tn, p, argv[5]) catch return error.OutOfMemory;
            return Value.empty;
        },
        2 => {
            if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag configure tagName {s}\"", .{ w.path, if (it.tcl9()) "?-option ?value??..." else "?-option ?value ...??" });
            const t = try ensureTag(w, try it.str(argv[3]));
            if (argv.len == 4) {
                var out: std.ArrayList(Value) = .empty;
                for (tag_opts, 0..) |n, i| try out.appendSlice(a, &.{ .{ .str = n }, .{ .str = tagSlot(t, i).* } });
                return try ztcl.value.newList(a, out.items);
            }
            if (argv.len == 5) return .{ .str = tagSlot(t, try optIndex(it, &tag_opts, try it.str(argv[4]))).* };
            var i: usize = 4;
            while (i < argv.len) : (i += 2) {
                const n = try optIndex(it, &tag_opts, try it.str(argv[i]));
                if (i + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{tag_opts[n]});
                const v = try it.str(argv[i + 1]);
                if ((n == 3 or n == 4) and v.len > 0 and geom.Color.parseTk(v) == null) return options.colorError(it, v);
            }
            i = 4;
            while (i < argv.len) : (i += 2) {
                const n = optIndex(it, &tag_opts, try it.str(argv[i])) catch unreachable;
                setOwned(gpa, tagSlot(t, n), try it.str(argv[i + 1])) catch return error.OutOfMemory;
            }
            repaint(w);
            return Value.empty;
        },
        3 => {
            if (argv.len != 4 and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag has tagName ?item?\"", .{w.path});
            const tn = try it.str(argv[3]);
            if (argv.len == 5) return .{ .int = @intFromBool(hasTag(it, try find(w, it, argv[4]), tn)) };
            var out: std.ArrayList(Value) = .empty;
            try tagged(it, d.root, tn, &out, a);
            return try ztcl.value.newList(a, out.items);
        },
        4 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag names\"", .{w.path});
            const out = try a.alloc(Value, d.tags.items.len);
            for (d.tags.items, out) |t, *o| o.* = .{ .str = t.name };
            return try ztcl.value.newList(a, out);
        },
        else => {
            if (argv.len != 4 and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag remove tagName ?items?\"", .{w.path});
            const tn = try it.str(argv[3]);
            if (argv.len == 4) {
                var iter = d.items.valueIterator();
                while (iter.next()) |v| try dropTag(w, it, v.*, tn);
            } else {
                const list = try findList(w, it, argv[4]);
                if (it.tcl9()) for (list) |item| if (item == d.root) return it.fail("cannot tag root item", .{});
                for (list) |item| try dropTag(w, it, item, tn);
            }
            repaint(w);
            return Value.empty;
        },
    }
}

/// `tag delete TAG` (Tk 9.1): removes the tag from each item and cell, and
/// drops its options and its bindings.
fn tagDelete(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag delete tagName\"", .{w.path});
    const d = data(w);
    const tn = try it.str(argv[3]);
    var iter = d.items.valueIterator();
    while (iter.next()) |v| try dropTag(w, it, v.*, tn);
    try tag9.dropAll(w, it, tn);
    d.bindings.removeTag(tn);
    for (d.tags.items, 0..) |t, i| if (std.mem.eql(u8, t.name, tn)) {
        _ = d.tags.orderedRemove(i);
        freeTag(w.app.gpa, t);
        break;
    };
    repaint(w);
    return Value.empty;
}

/// `tag configure` with the options of Tk 9.1.
fn tagConfigure9(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag configure tagName ?-option? ?value? ?-option value ...?\"", .{w.path});
    const t = try ensureTag(w, try it.str(argv[3]));
    if (argv.len == 4) {
        var out: std.ArrayList(Value) = .empty;
        for (tag9.opts, 0..) |n, i| try out.appendSlice(a, &.{ .{ .str = n }, .{ .str = tagSlot9(t, i).* } });
        return try ztcl.value.newList(a, out.items);
    }
    if (argv.len == 5) return .{ .str = tagSlot9(t, try optIndex(it, &tag9.opts, try it.str(argv[4]))).* };
    var i: usize = 4;
    while (i < argv.len) : (i += 2) {
        const n = try optIndex(it, &tag9.opts, try it.str(argv[i]));
        if (i + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{tag9.opts[n]});
        const v = try it.str(argv[i + 1]);
        if ((n == 2 or n == 3 or n == 4) and v.len > 0 and geom.Color.parseTk(v) == null) return options.colorError(it, v);
    }
    i = 4;
    while (i < argv.len) : (i += 2) {
        const n = optIndex(it, &tag9.opts, try it.str(argv[i])) catch unreachable;
        setOwned(w.app.gpa, tagSlot9(t, n), try it.str(argv[i + 1])) catch return error.OutOfMemory;
    }
    repaint(w);
    return Value.empty;
}

fn tagged(it: *ztcl.Interp, item: *Item, tn: []const u8, out: *std.ArrayList(Value), a: std.mem.Allocator) !void {
    for (item.children.items) |c| {
        if (hasTag(it, c, tn)) try out.append(a, try idValue(it, c));
        try tagged(it, c, tn, out, a);
    }
}

fn dropTag(w: *Widget, it: *ztcl.Interp, item: *Item, tn: []const u8) ztcl.Error!void {
    if (!hasTag(it, item, tn)) return;
    const a = it.alloc();
    var l: std.ArrayList(Value) = .empty;
    for (try it.list(.{ .str = item.tags })) |v| if (!std.mem.eql(u8, try it.str(v), tn)) try l.append(a, v);
    setOwned(w.app.gpa, &item.tags, try it.str(try ztcl.value.newList(a, l.items))) catch return error.OutOfMemory;
}

// ---- Events of the tags ----

/// The bindings of the tags of an item run before the bindings of the
/// widget: the item under the pointer for a pointer event, and the focus
/// item for a key or a virtual event.
fn tagEvent(w: *Widget, ev: *const bind.WidgetEvent) void {
    if (!w.live()) return;
    const d = data(w);
    switch (ev.type) {
        .motion, .leave => {
            var hit = if (ev.type == .leave) null else hitTest(w, ev.x, ev.y);
            var h: ?*Item = if (hit) |x| x.item else null;
            const sep = if (hit) |x| x.region == .separator else false;
            var col: usize = if (hit) |x| x.col orelse 0 else 0;
            if (sep != d.sep_hot or (sep and col != d.sep_col)) {
                d.sep_hot = sep;
                d.sep_col = col;
                repaint(w);
            }
            // Tk 9.1 sends `<Leave>` to the tags of the last cell before
            // `current` changes, and `<Enter>` to the new cell after.
            var cell: ?Cell = if (h) |x| .{ .item = x, .col = col } else null;
            const tcl9 = w.app.it.tcl9();
            if (tcl9) if (d.enter_cell) |o| if (!sameCell(o, cell)) {
                d.enter_cell = null;
                var lv = ev.*;
                lv.type = .leave;
                runCellTags(w, o.item, o.col, &lv);
                if (!w.live()) return;
                // The script can delete or move the item under the pointer.
                if (hit != null) hit = hitTest(w, ev.x, ev.y);
                h = if (hit) |x| x.item else null;
                col = if (hit) |x| x.col orelse 0 else 0;
                cell = if (h) |x| .{ .item = x, .col = col } else null;
            };
            d.hover_col = if (h != null) hit.?.col else null;
            if (h != d.hover) {
                d.hover = h;
                repaint(w);
            }
            if (tcl9) if (cell) |c| if (!sameCell(c, d.enter_cell)) {
                d.enter_cell = c;
                var en = ev.*;
                en.type = .enter;
                runCellTags(w, c.item, c.col, &en);
                if (!w.live()) return;
            };
        },
        else => {},
    }
    switch (ev.type) {
        .button_press, .button_release, .motion => {
            const hit = hitTest(w, ev.x, ev.y);
            if (hit.item) |item| runCellTags(w, item, hit.col, ev);
        },
        .key_press, .key_release, .virtual => if (d.focus) |item| {
            const col: ?usize = if (d.cell_focus) |c| (if (c.item == item) c.col else null) else null;
            runCellTags(w, item, col, ev);
        },
        else => {},
    }
}

fn sameCell(a: Cell, b: ?Cell) bool {
    return if (b) |x| x.item == a.item and x.col == a.col else false;
}

/// Runs the bindings of the tags of an item, then those of the tags of
/// its cell in the column `col`. The names are copies: a binding can
/// delete the item or change its tags.
fn runCellTags(w: *Widget, item: *Item, col: ?usize, ev: *const bind.WidgetEvent) void {
    const d = data(w);
    const it = w.app.it;
    const a = it.alloc();
    var names: std.ArrayList([]const u8) = .empty;
    const words = it.list(.{ .str = item.tags }) catch return;
    for (words) |v| names.append(a, a.dupe(u8, it.str(v) catch continue) catch return) catch return;
    if (col) |k| {
        const cw = it.list(.{ .str = tag9.cellTags(d, .{ .item = item, .col = k }) }) catch return;
        for (cw) |v| names.append(a, a.dupe(u8, it.str(v) catch continue) catch return) catch return;
    }
    if (names.items.len > 0) bind.runTags(w.app, &d.bindings, names.items, ev);
}

// ---- Paint ----

fn paintTree(w: *Widget, b: *scene.Builder) anyerror!void {
    data(w).root_open = true;
    checkStyles(w);
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    sync(w);
    report(w);
    const d = data(w);
    const c = content(w);
    if (c.w <= 0 or c.h <= 0) return;
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const cols = try shownCols(w, a);
    const xoff = num.pxRound(d.vx.shown(w));
    const first_quad = b.scene.quads.items.len;
    if (d.vy.moving or d.vx.moving) {
        if (app.part_move != .blocked) app.part_move = .mixed;
    }
    // The heading row.
    const hh = headH(w);
    if (hh > 0) {
        const hs = headingStyle(w);
        b.pushClip(.{ .x = c.x, .y = c.y, .w = c.w, .h = hh });
        try paint.styledBox(b, .{ .x = c.x, .y = c.y, .w = c.w, .h = hh }, &hs);
        const sep = app.styles.compute(w, "separator", &w.style, app.env);
        // The headings of the title columns stay at the left; the others
        // scroll to the right of them.
        const tband = columnX(w, cols, titleCols(w, cols));
        for ([_]bool{ false, true }) |title| {
            if (title and tband == 0) continue;
            const clip: geom.Rect = if (title) .{ .x = c.x, .y = c.y, .w = @min(tband, c.w), .h = hh } else .{ .x = c.x + tband, .y = c.y, .w = @max(c.w - tband, 0), .h = hh };
            if (clip.w <= 0) continue;
            b.pushClip(clip);
            var x = c.x - (if (title) 0 else xoff);
            for (cols, 0..) |k, i| {
                const col = d.cols.items[k];
                const ins = paint.insets(&hs);
                const r: geom.Rect = .{ .x = x + ins.left, .y = c.y + ins.top, .w = col.width - ins.horizontal(), .h = hh - ins.vertical() };
                // The text of a heading stays in its column, as the text of a
                // cell does: a narrow column cuts it, and it never draws over
                // the next heading.
                b.pushClip(.{ .x = x, .y = c.y, .w = col.width, .h = hh });
                try paint.label(w, b, r, col.h_text, &hs, col.h_anchor, .left);
                b.popClip();
                x += col.width;
                // A divider goes between two columns only. The right edge of
                // the last column still resizes it, with no line (ztk#1317).
                // The border under the pointer, or of the drag, shows a grip
                // in the color of the focus ring: two lines over the full
                // height of the heading, so that a person sees where to grab.
                const grip = (d.sep_hot and d.sep_col == k) or (d.drag_col != null and d.drag_col.? == k);
                if (grip) {
                    const tone = paint.focusColor(w);
                    try b.box(.{ .x = x - 3, .y = c.y + 2, .w = 2, .h = @max(hh - 4, 1) }, .{ .fill = tone });
                    try b.box(.{ .x = x + 1, .y = c.y + 2, .w = 2, .h = @max(hh - 4, 1) }, .{ .fill = tone });
                } else if (i + 1 < cols.len) try b.box(.{ .x = x - 1, .y = c.y + 4, .w = 1, .h = @max(hh - 8, 1) }, .{ .fill = sep.background });
            }
            b.popClip();
        }
        try b.box(.{ .x = c.x, .y = c.y + hh - 1, .w = c.w, .h = 1 }, .{ .fill = sep.background });
        b.popClip();
    }
    const r = rowsRect(w);
    b.pushClip(r);
    defer b.popClip();
    if (d.root.children.items.len == 0) {
        const e = options.get(w, "-emptytext");
        if (e.set and e.text.len > 0) {
            const es = app.styles.compute(w, "empty", st, app.env);
            try paint.label(w, b, r, e.text, &es, .center, .center);
        }
        try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
        return;
    }
    // The title rows (-titleitems) and the title columns (-titlecolumns)
    // of Tk 9 stay in place: each band of the rows paints with its own
    // clip and offsets, the scrolled ones first.
    const rh = rowH(w);
    const nrows = if (rows(w, a)) |rs| rs.len else |_| 0;
    const rband: i32 = @intCast(@min(@as(i64, @intCast(titleRows(w, nrows))) * rh, r.h));
    const cband: i32 = @min(columnX(w, cols, titleCols(w, cols)), r.w);
    const yoff = num.pxRound(d.vy.shown(w));
    for ([_]bool{ false, true }) |trow| for ([_]bool{ false, true }) |tcol| {
        const clip: geom.Rect = .{
            .x = if (tcol) r.x else r.x + cband,
            .y = if (trow) r.y else r.y + rband,
            .w = if (tcol) cband else r.w - cband,
            .h = if (trow) rband else r.h - rband,
        };
        if (clip.w <= 0 or clip.h <= 0) continue;
        b.pushClip(clip);
        defer b.popClip();
        var p: Painter = .{
            .w = w,
            .b = b,
            .a = a,
            .cols = cols,
            .r = r,
            .xoff = if (tcol) 0 else xoff,
            .rh = rh,
            .ist = itemStyle(w),
            .sel = paint.partStyle(w, "selection", &d.sel_anim).style,
            .hov = app.styles.compute(w, "hover", &w.style, app.env),
            .ind = app.styles.compute(w, "indicator", &w.style, app.env),
            .fg = st.color,
            .y = r.y - (if (trow) 0 else yoff),
            .stop_y = clip.y + clip.h,
        };
        try p.children(d.root, 1);
    };
    try scroll.paintDrag(w, b, &d.vx, first_quad, 0);
    try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
}

const Painter = struct {
    w: *Widget,
    b: *scene.Builder,
    a: std.mem.Allocator,
    cols: []const usize,
    r: geom.Rect,
    xoff: i32,
    rh: i32,
    ist: style_mod.Style,
    sel: style_mod.Style,
    hov: style_mod.Style,
    ind: style_mod.Style,
    fg: geom.Color,
    /// The top of the next row.
    y: i32,
    /// The bottom of the band of the pass: no row starts below it.
    stop_y: i32,

    /// Paints the children of an item, with the shown fraction `f` of
    /// the block of the children.
    fn children(p: *Painter, item: *Item, f: f32) anyerror!void {
        for (item.children.items) |c| {
            if (p.y >= p.stop_y) return;
            try p.row(c);
            p.y += p.rh;
            const cf = openShown(p.w, c);
            if (cf <= 0 or c.children.items.len == 0) continue;
            if (cf >= 1) {
                try p.children(c, 1);
                continue;
            }
            // The block of the children shows its top part, and the rows
            // after it move up by the hidden part.
            const top = p.y;
            // A block of many rows of a huge -rowheight is past the range
            // of i32, so its height is in i64 and clamped to the largest size.
            const full: i64 = @as(i64, blockHeight(c)) * p.rh;
            const shown_h = num.pxRound(@as(f64, @floatFromInt(full)) * cf);
            p.b.pushClip(.{ .x = p.r.x, .y = top, .w = p.r.w, .h = shown_h });
            try p.children(c, cf);
            p.b.popClip();
            p.y = top + shown_h;
        }
        _ = f;
    }

    fn row(p: *Painter, item: *Item) !void {
        const w = p.w;
        const app = w.app;
        const d = data(w);
        if (p.y + p.rh <= p.r.y) return;
        const full_w = @max(totalWidth(w, p.cols), p.r.w);
        const rect: geom.Rect = .{ .x = p.r.x - p.xoff, .y = p.y, .w = full_w, .h = p.rh };
        const look = lookOf(w, item);
        var fg = look.fg orelse p.fg;
        if (look.bg) |bg| try p.b.box(rect, .{ .fill = bg });
        if (item.sel) {
            try paint.styledBox(p.b, rect, &p.sel);
            fg = p.sel.color;
        } else if (d.hover == item) {
            try paint.styledBox(p.b, rect, &p.hov);
        }
        if (d.focus == item and focus.marksInside(w)) {
            try p.b.box(rect, .{ .border = .{ 1, 1, 1, 1 }, .border_color = p.ind.color, .radii = .{ 4, 4, 4, 4 } });
        }
        var font = w.style.font;
        if (look.font) |fname| font = font_mod.Fonts.parseTk(fname, w.style.font, app.scaling) orelse font;
        var ts = p.ist;
        ts.color = fg;
        ts.font = font;
        const vals = app.it.list(.{ .str = item.values }) catch &.{};
        var x = p.r.x - p.xoff;
        for (p.cols) |k| {
            const col = d.cols.items[k];
            var cell: geom.Rect = .{ .x = x + p.ist.padding.left, .y = p.y, .w = col.width - p.ist.padding.left - p.ist.padding.right, .h = p.rh };
            var txt: []const u8 = "";
            if (k == 0) {
                const lvl = depth(item);
                const indent = indentOf(w);
                const ax = x + levelPx(lvl, indent);
                if (item.children.items.len > 0) try p.arrow(ax + @divTrunc(indent - arrow_size, 2) + 2, p.y + @divTrunc(p.rh - arrow_size, 2), openShown(w, item), fg);
                cell.x = ax + indent;
                cell.w = col.width - levelPx(lvl, indent) - indent - p.ist.padding.right;
                if (item.image.len > 0) if (app.images.find(item.image)) |ph| {
                    const ih: i32 = @intCast(ph.logicalHeight());
                    try label.drawImage(p.b, app.atlas, ph, cell.x, p.y + @divTrunc(p.rh - ih, 2), 1, fg);
                    cell.x += @as(i32, @intCast(ph.logicalWidth())) + 4;
                    cell.w -= @as(i32, @intCast(ph.logicalWidth())) + 4;
                };
                txt = item.text;
            } else if (k - 1 < vals.len) {
                txt = app.it.str(vals[k - 1]) catch "";
            }
            if (txt.len > 0 and cell.w > 0) {
                p.b.pushClip(.{ .x = x, .y = p.y, .w = col.width, .h = p.rh });
                try paint.label(w, p.b, cell, txt, &ts, if (k == 0) .w else col.anchor, .left);
                p.b.popClip();
            }
            x += col.width;
        }
    }

    /// The arrow of an item with children: a chevron that points right,
    /// turned by 90 degrees times the shown fraction of its children.
    fn arrow(p: *Painter, x: i32, y: i32, f: f32, color: geom.Color) !void {
        const cx: f32 = @as(f32, @floatFromInt(x)) + @as(f32, arrow_size) / 2.0;
        const cy: f32 = @as(f32, @floatFromInt(y)) + @as(f32, arrow_size) / 2.0;
        const ang = f * std.math.pi / 2.0;
        const co = @cos(ang);
        const si = @sin(ang);
        const base_pts = [_][2]f32{ .{ -2, -4 }, .{ 2.5, 0 }, .{ -2, 4 }, .{ -2, 2.2 }, .{ 0.5, 0 }, .{ -2, -2.2 } };
        var pts: [6]path.Pt = undefined;
        for (base_pts, 0..) |q, i| pts[i] = .{ .x = cx + q[0] * co - q[1] * si, .y = cy + q[0] * si + q[1] * co };
        var sh: path.Shape = .{};
        defer sh.deinit(p.b.gpa);
        try sh.contour(p.b.gpa, &pts);
        try paint.fillShape(p.b, &sh, color, 0.75);
    }
};

/// The count of rows under an open item, in the end state.
fn blockHeight(item: *const Item) i32 {
    var n: i32 = 0;
    for (item.children.items) |c| {
        n += 1;
        if (c.open) n += blockHeight(c);
    }
    return n;
}

// ---- The class bindings ----

const Action = enum { press, shift, control, double, motion, release, leave, key, toggle, space, expand };

/// `::ztk::priv::treeview action path ?args?`
fn cmdTreeview(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::treeview action window ?arg ...?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action", .{});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (w.class.paint != paintTree) return Value.empty;
    const d = data(w);
    const disabled = w.state.disabled;
    // At 9.1 each key and each click sends its own event.
    defer if (it.tcl9() and w.alive()) flushSelect(w);
    switch (act) {
        .press, .shift, .control, .double, .motion, .release => {
            if (argv.len < 5) return Value.empty;
            const x = try it.int(argv[3]);
            const y = try it.int(argv[4]);
            if (act == .motion) {
                if (d.drag_col) |k| try dragColumn(w, k, x) else if (d.select_drag and !disabled) try nav9.drag(w, it, x, y);
                return Value.empty;
            }
            if (act == .release) {
                d.drag_col = null;
                d.select_drag = false;
                const pk = d.pressed_heading orelse return Value.empty;
                d.pressed_heading = null;
                const h = hitTest(w, x, y);
                if (h.region == .heading and h.col != null and h.col.? == pk) {
                    const cmd = d.cols.items[pk].h_command;
                    if (cmd.len > 0 and !disabled) {
                        const script = try it.alloc().dupe(u8, cmd);
                        _ = try it.eval(script);
                    }
                }
                return Value.empty;
            }
            if (disabled) return Value.empty;
            if (focus.accepts(w)) focus.set(app, w);
            const h = hitTest(w, x, y);
            d.select_drag = false;
            // In Tk 9.1 Shift and Control with a click work only with
            // `-selectmode extended`.
            const plain_only = it.tcl9() and (act == .shift or act == .control) and selectMode(w) != 2;
            switch (h.region) {
                .separator => d.drag_col = h.col,
                // At 9.1 only a plain click runs the `-command`: no Shift, no
                // Control, and not the second click of a fast pair.
                .heading => if (it.tcl9() and act != .press) {
                    if (h.col) |k| if (act != .double and !plain_only and nav9.cellMode(w)) try nav9.column(w, k);
                } else {
                    d.pressed_heading = h.col;
                },
                .tree, .cell => {
                    if (plain_only) return Value.empty;
                    const item = h.item.?;
                    const indent = indentOf(w);
                    const on_arrow = h.region == .tree and h.x_in >= levelPx(h.depth, indent) and h.x_in < levelPx(h.depth + 1, indent) and item.children.items.len > 0;
                    if (act == .double) {
                        if (item.children.items.len > 0) {
                            try toggle(w, item);
                        } else if (it.tcl9() and !nav9.cellMode(w)) {
                            // At 9.1 the item becomes the selection, also
                            // after a click with Shift.
                            try choose(w, item, .set);
                            // Each click has its own event.
                            nav9.sendSelect(w);
                        } else if (it.tcl9()) if (h.col) |k| {
                            try nav9.clickCell(w, it, .{ .item = item, .col = k }, .set);
                            nav9.sendSelect(w);
                        };
                        return Value.empty;
                    }
                    if (on_arrow and act == .press) {
                        try toggle(w, item);
                        return Value.empty;
                    }
                    d.select_drag = it.tcl9() and act == .press;
                    if (it.tcl9() and nav9.cellMode(w)) if (h.col) |k| {
                        try nav9.clickCell(w, it, .{ .item = item, .col = k }, switch (act) {
                            .shift => .extend,
                            .control => .toggle,
                            else => .set,
                        });
                        return Value.empty;
                    };
                    try choose(w, item, switch (act) {
                        .shift => .extend,
                        .control => .toggle,
                        else => .set,
                    });
                },
                .nothing => {},
            }
        },
        .leave => {
            if (d.hover != null) {
                d.hover = null;
                d.hover_col = null;
                repaint(w);
            }
        },
        .expand => {
            if (argv.len < 4 or disabled) return Value.empty;
            try nav9.expand(w, it, try it.str(argv[3]));
        },
        .toggle => {
            if (disabled) return Value.empty;
            // Return with Control has no effect at 9.1.
            const state: i64 = if (argv.len > 3) try it.int(argv[3]) else 0;
            if (it.tcl9() and state & nav9.control_mask != 0) return Value.empty;
            if (it.tcl9() and nav9.cellMode(w)) {
                // Return goes to the cell below at 9.1.
                _ = try nav9.key(w, it, "down", 0);
                return Value.empty;
            }
            const f = d.focus orelse return Value.empty;
            if (f.children.items.len > 0) {
                try toggle(w, f);
            } else if (it.tcl9()) {
                // Return on an item with no children selects it at 9.1.
                _ = see(w, f);
                if (selectMode(w) != 0) try choose(w, f, .set);
            }
        },
        // The space key. At 9.1 it works with `-selectmode extended` only,
        // and the item comes into view.
        .space => {
            const nine = it.tcl9();
            if (nine and (selectMode(w) != 2 or disabled)) return Value.empty;
            const state: i64 = if (argv.len > 3) try it.int(argv[3]) else 0;
            if (nine and nav9.cellMode(w)) {
                try nav9.space(w, it, state);
                return Value.empty;
            }
            if (nine and state & 1 != 0) {
                // Shift selects the focus item, or the first row, only.
                var arena = std.heap.ArenaAllocator.init(app.gpa);
                defer arena.deinit();
                const rs = try rows(w, arena.allocator());
                const only = d.focus orelse if (rs.len > 0) rs[0] else return Value.empty;
                clearSel(w);
                setSel(w, only, true);
                repaint(w);
                return Value.empty;
            }
            const f = d.focus orelse return Value.empty;
            if (nine) _ = see(w, f);
            repaint(w);
            setSel(w, f, !f.sel);
            // At 9.1 the next range starts at the focus item.
            if (nine) {
                d.anchor = f;
                d.range_end = f;
            }
        },
        .key => {
            if (argv.len < 4 or disabled) return Value.empty;
            const key = try it.str(argv[3]);
            const extend = argv.len > 4 and std.mem.eql(u8, try it.str(argv[4]), "extend");
            // The last word is the state of the modifiers (%s).
            const state: i64 = if (argv.len > 4) it.int(argv[argv.len - 1]) catch 0 else 0;
            if (it.tcl9() and try nav9.key(w, it, key, state)) return Value.empty;
            try keynav(w, key, extend);
        },
    }
    return Value.empty;
}

pub const Choose = enum { set, extend, toggle };

/// A click on an item: the selection of the mode, the focus, and the
/// anchor. A range keeps the focus item. It starts at the anchor in Tcl 9
/// and at the focus item in Tcl 8.6, where a toggle keeps the focus too.
pub fn choose(w: *Widget, item: *Item, how: Choose) ztcl.Error!void {
    const d = data(w);
    const tcl9 = w.app.it.tcl9();
    const mode = selectMode(w);
    repaint(w);
    if (how == .toggle and mode == 2) {
        if (tcl9) setFocus(w, item);
        setSel(w, item, !item.sel);
        d.anchor = if (tcl9) item else d.focus orelse item;
        d.range_end = item;
        return;
    }
    if (how == .extend and mode == 2) {
        const from = if (tcl9) d.anchor else d.focus;
        if (from) |f| if (try selectRange(w, f, item)) {
            d.anchor = f;
            d.range_end = item;
            return;
        };
    }
    setFocus(w, item);
    d.range_end = item;
    if (mode == 0) return;
    clearSel(w);
    setSel(w, item, true);
    d.anchor = item;
}

/// Selects the items from one row to another, with the hidden items below
/// a closed item before the last row, as `wish` does. Gives false when
/// one of the two does not show.
pub fn selectRange(w: *Widget, a: *Item, b: *Item) ztcl.Error!bool {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const rs = rows(w, arena.allocator()) catch return error.OutOfMemory;
    const from = std.mem.indexOfScalar(*Item, rs, a) orelse return false;
    const to = std.mem.indexOfScalar(*Item, rs, b) orelse return false;
    clearSel(w);
    const last = @max(from, to);
    for (rs[@min(from, to)..last]) |x| {
        setSel(w, x, true);
        if (!x.open) selectBelow(w, x);
    }
    setSel(w, rs[last], true);
    return true;
}

fn selectBelow(w: *Widget, item: *Item) void {
    for (item.children.items) |c| {
        setSel(w, c, true);
        selectBelow(w, c);
    }
}

/// Opens or closes an item, with `<<TreeviewOpen>>` before an open and
/// `<<TreeviewClose>>` after a close, as the bindings of `wish` do.
pub fn toggle(w: *Widget, item: *Item) ztcl.Error!void {
    const d = data(w);
    const it = w.app.it;
    // A focus cell in the item stays.
    if (d.focus != item) setFocus(w, item);
    const id = try it.alloc().dupe(u8, item.id);
    const path_s = try it.alloc().dupe(u8, w.path);
    if (!item.open) {
        _ = try it.eval(try std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewOpen>>{s}", .{ path_s, try dataArg(it, id) }));
        if (!w.alive()) return;
        const again = data(w).items.get(id) orelse return;
        setOpen(w, again, true);
        if (!it.tcl9()) again.open_word = .true;
    } else {
        setOpen(w, item, false);
        if (!it.tcl9()) item.open_word = .false;
        _ = try it.eval(try std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewClose>>{s}", .{ path_s, try dataArg(it, id) }));
    }
}

/// Opens a closed item and keeps the focus item.
pub fn openAt(w: *Widget, item: *Item) ztcl.Error!void {
    const it = w.app.it;
    const id = try it.alloc().dupe(u8, item.id);
    _ = try it.eval(try std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewOpen>>{s}", .{ try it.alloc().dupe(u8, w.path), try dataArg(it, id) }));
    if (!w.alive()) return;
    const again = data(w).items.get(id) orelse return;
    setOpen(w, again, true);
    if (!it.tcl9()) again.open_word = .true;
}

/// ` -data ID` for a virtual event of Tk 9.1, as a list word.
pub fn dataArg(it: *ztcl.Interp, id: []const u8) ![]const u8 {
    if (!it.tcl9()) return "";
    const word = try it.str(try ztcl.value.newList(it.alloc(), &.{.{ .str = id }}));
    return try std.fmt.allocPrint(it.alloc(), " -data {s}", .{if (word.len == 0) "{}" else word});
}

/// Sets the focus item. In Tcl 9 a change sends `<<TreeviewFocus>>`
/// with the item as its data, at the tail of the event queue.
pub fn setFocus(w: *Widget, item: ?*Item) void {
    const d = data(w);
    d.cell_focus = null;
    if (d.focus == item) return;
    d.focus = item;
    repaint(w);
    const it = w.app.it;
    if (!it.tcl9()) return;
    const extra = dataArg(it, if (item) |x| x.id else "") catch return;
    const script = std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewFocus>> -when tail{s}", .{ w.path, extra }) catch return;
    _ = it.eval(script) catch |e| w.app.backgroundError(e);
}

/// In Tcl 9 a detached focus item loses the focus.
pub fn dropDetachedFocus(w: *Widget) void {
    const d = data(w);
    if (!w.app.it.tcl9()) return;
    if (d.focus) |f| if (tree9.isDetached(d, f)) setFocus(w, null);
    if (d.anchor) |f| if (tree9.isDetached(d, f)) {
        d.anchor = null;
    };
    if (d.range_end) |f| if (tree9.isDetached(d, f)) {
        d.range_end = null;
    };
}

/// Left and Right that close or open an item select it, unless a script of
/// `<<TreeviewOpen>>` or `<<TreeviewClose>>` deleted it.
fn toggleSelect(w: *Widget, item: *Item) ztcl.Error!void {
    const id = try w.app.it.alloc().dupe(u8, item.id);
    try toggle(w, item);
    if (!w.alive()) return;
    const again = data(w).items.get(id) orelse return;
    if (selectMode(w) != 0) try choose(w, again, .set);
}

fn keynav(w: *Widget, key: []const u8, extend: bool) ztcl.Error!void {
    const d = data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const rs = rows(w, arena.allocator()) catch return error.OutOfMemory;
    if (rs.len == 0) return;
    const cur = d.focus;
    const at = if (cur) |c| std.mem.indexOfScalar(*Item, rs, c) else null;
    const eq = std.mem.eql;
    var next: ?*Item = null;
    if (eq(u8, key, "up")) {
        next = if (at) |k| rs[if (k > 0) k - 1 else 0] else rs[0];
    } else if (eq(u8, key, "down")) {
        next = if (at) |k| rs[@min(k + 1, rs.len - 1)] else rs[0];
    } else if (eq(u8, key, "left")) {
        const c = cur orelse return;
        if (c.open and c.children.items.len > 0) return toggleSelect(w, c);
        if (c.parent) |p| if (p != d.root) {
            next = p;
        };
    } else if (eq(u8, key, "right")) {
        const c = cur orelse return;
        if (c.children.items.len > 0) {
            if (!c.open) return toggleSelect(w, c);
            next = c.children.items[0];
        } else next = c;
    } else if (eq(u8, key, "home")) {
        next = rs[0];
    } else if (eq(u8, key, "end")) {
        next = rs[rs.len - 1];
    }
    const n = next orelse return;
    setFocus(w, n);
    _ = see(w, n);
    // With Shift the focus moves, and the range starts at the anchor.
    if (extend and selectMode(w) == 2) if (d.anchor) |an| if (try selectRange(w, an, n)) return;
    if (selectMode(w) != 0) try choose(w, n, .set);
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("ttk::treeview", widget.classCommand(&class));
    try app.classes.put(app.gpa, "ttk::treeview", &class);
    try it.register("ztk::priv::treeview", cmdTreeview);
    _ = try it.eval(
        \\bind Treeview <Button-1> {::ztk::priv::treeview press %W %x %y}
        \\bind Treeview <Shift-Button-1> {::ztk::priv::treeview shift %W %x %y}
        \\bind Treeview <Control-Button-1> {::ztk::priv::treeview control %W %x %y}
        \\bind Treeview <Double-Button-1> {::ztk::priv::treeview double %W %x %y}
        \\bind Treeview <Control-Double-Button-1> {::ztk::priv::treeview control %W %x %y}
        \\bind Treeview <B1-Motion> {::ztk::priv::treeview motion %W %x %y}
        \\bind Treeview <ButtonRelease-1> {::ztk::priv::treeview release %W %x %y}
        \\bind Treeview <Leave> {::ztk::priv::treeview leave %W}
        \\bind Treeview <Key-Up> {::ztk::priv::treeview key %W up %s}
        \\bind Treeview <Key-Down> {::ztk::priv::treeview key %W down %s}
        \\bind Treeview <Shift-Key-Up> {::ztk::priv::treeview key %W up extend %s}
        \\bind Treeview <Shift-Key-Down> {::ztk::priv::treeview key %W down extend %s}
        \\bind Treeview <Key-Left> {::ztk::priv::treeview key %W left %s}
        \\bind Treeview <Key-Right> {::ztk::priv::treeview key %W right %s}
        \\bind Treeview <Key-Home> {::ztk::priv::treeview key %W home %s}
        \\bind Treeview <Key-End> {::ztk::priv::treeview key %W end %s}
        \\bind Treeview <Key-Prior> {%W yview scroll -1 pages}
        \\bind Treeview <Key-Next> {%W yview scroll 1 pages}
        \\bind Treeview <Key-Return> {::ztk::priv::treeview toggle %W %s}
        \\bind Treeview <Key-space> {::ztk::priv::treeview space %W %s}
        \\bind Treeview <MouseWheel> {%W yview scroll [expr {-%D / 40.0}] units}
        \\bind Treeview <TouchpadScroll> {lassign [tk::PreciseScrollDeltas %D] dx dy; if {$dx != 0} {%W xview scroll [expr {-$dx}] pixels}; if {$dy != 0} {%W yview scroll [expr {-$dy}] pixels}}
        \\bind Treeview <Shift-MouseWheel> {%W xview scroll [expr {-%D / 4.0}] units}
        \\bind Treeview <Button-4> {%W yview scroll -5 units}
        \\bind Treeview <Button-5> {%W yview scroll 5 units}
    );
    // The keys of Tk 9.1 that move the focus by a page and open or close an
    // item. Tk 8.6 only scrolls.
    if (it.tcl9()) _ = try it.eval(
        \\bind Treeview <Key-Prior> {::ztk::priv::treeview key %W prior %s}
        \\bind Treeview <Key-Next> {::ztk::priv::treeview key %W next %s}
        \\bind Treeview <Key-plus> {::ztk::priv::treeview expand %W plus}
        \\bind Treeview <Key-minus> {::ztk::priv::treeview expand %W minus}
        \\bind Treeview <Shift-Key-minus> {# no close}
        \\bind Treeview <Key-asterisk> {::ztk::priv::treeview expand %W asterisk}
    );
}

/// The shown fraction of the children of an item, for the tests.
pub fn openShownOf(w: *Widget, id: []const u8) f32 {
    const item = data(w).items.get(id) orelse return 0;
    return openShown(w, item);
}

/// The views that a finger drags (`gesture.zig`).
fn pan(w: *Widget, _: i32, _: i32) ?scroll.Pan {
    sync(w);
    const d = data(w);
    return .{ .x = &d.vx, .y = &d.vy };
}
