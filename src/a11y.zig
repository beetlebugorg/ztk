//! The accessible nodes of a window (section 4.9 of the plan, ztk#320).
//!
//! ztk draws its own widgets, so a screen reader sees none of them until
//! a backend gives the system a tree. `collect` makes that tree for one
//! window as a list: the window first, and then each mapped widget whose
//! class has a role, in the order of the widget tree. A node has its
//! parent as an index of the list, so a backend walks the tree with no
//! pointer of the core. A widget with no role, such as a plain frame,
//! gives no node, and its children hang on the nearest node above. A
//! toplevel inside the window has its own window and its own list.
//!
//! A menu that ztk draws is no widget of the layout, so `menus` adds it
//! after the widgets: the menu bar of the window, and the posted menu.
//! Each entry is a node with its own id (`lineId`), and the lines of an
//! open cascade hang on the entry that opened it. While a line is active,
//! it has the focus in place of the widget, as the keys go to the menu.
//! The menus of the system need no node here.
//!
//! The name of a node is the name of `tk accessible`, the text of the
//! option `-text` or of the text variable, or the `-label` of a scale. A
//! widget with none takes the text of the label to its left on its row,
//! or of the label above it, in the same parent (ztk#2337). The id is a hash of the path of the widget, so it
//! stays the same while the widget lives. The rectangle is in logical
//! pixels of the window. The strings of a node point into the widgets:
//! they are valid until the next change of the widget tree.
//!
//! A live region (ztk#2466) is a widget with the role `status` or
//! `alert`, or with `-live polite` or `-live assertive`: when its name
//! changes, `checkLive` gives the new text to the screen readers on the
//! next frame, and the focus stays where it is. The widget keeps the
//! text that it said last, so a frame with no change says nothing. An
//! empty text says nothing. `ztk::announce` says a text with no widget.
//! Each text that goes to the screen readers goes in a log of the last
//! 32 too, which `ztk::announce` with no argument gives, so a script and
//! a headless test see what was said.
//!
//! A `Detail` has what a screen reader reads past the role and the name
//! (ztk#1224): the value, the range, the states, and the items that a
//! widget draws itself, such as the rows of a listbox, the tabs of a
//! notebook, and the rows of a tree. An item is no widget, so `collect`
//! gives no node for it. The hook `access` of the class fills the
//! `Detail`. A widget with many items gives only the ones in view and the
//! active one, each with its place in the full set.
//!
//! The web build has the same data as JSON (`a11y_json.zig`). The Win32
//! backend gives the list to UI Automation (`platform/winuia.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const options = @import("options.zig");
const geom = @import("base/geom.zig");
const plat = @import("platform/platform.zig");
const Widget = @import("widget.zig").Widget;
const menu = @import("widgets/menu.zig");
const drawn = @import("widgets/menudraw.zig");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;

pub const Node = plat.AccessNode;
pub const Politeness = plat.Politeness;

/// The texts said to the screen readers, the last `max` of them, with a
/// count of all, so a reader such as the web page takes each one once.
pub const Log = struct {
    pub const max = 32;
    pub const Entry = struct { text: []const u8, politeness: Politeness };
    entries: std.ArrayListUnmanaged(Entry) = .empty,
    /// The count of all the texts said since the start.
    count: u64 = 0,
    /// The count of widgets that were made live regions: while it is 0,
    /// a frame checks no widget.
    live_widgets: u32 = 0,

    pub fn add(l: *Log, gpa: std.mem.Allocator, text: []const u8, politeness: Politeness) !void {
        const copy = try gpa.dupe(u8, text);
        errdefer gpa.free(copy);
        if (l.entries.items.len == max) {
            gpa.free(l.entries.orderedRemove(0).text);
        }
        try l.entries.append(gpa, .{ .text = copy, .politeness = politeness });
        l.count += 1;
    }

    /// The entries said after the first `seen` texts.
    pub fn since(l: *const Log, seen: u64) []const Entry {
        const new = @min(l.count -| seen, l.entries.items.len);
        return l.entries.items[l.entries.items.len - new ..];
    }

    pub fn deinit(l: *Log, gpa: std.mem.Allocator) void {
        for (l.entries.items) |e| gpa.free(e.text);
        l.entries.deinit(gpa);
    }
};

/// How a screen reader speaks a change of the name of `w`: the option
/// `-live`, else from the role: `status` is polite and `alert` is
/// assertive, as on the web. Off for each other widget.
pub fn liveOf(w: *const Widget) Politeness {
    const t = w.a11y orelse return .off;
    if (std.meta.stringToEnum(Politeness, t.get(.live))) |p| return p;
    const role = t.get(.role);
    if (std.mem.eql(u8, role, "status")) return .polite;
    if (std.mem.eql(u8, role, "alert")) return .assertive;
    return .off;
}

/// Says `text` to the screen readers of the window `win`, and keeps it
/// in the log of the app.
pub fn announce(app: *App, win: ?*plat.Window, text: []const u8, politeness: Politeness) !void {
    if (text.len == 0 or politeness == .off) return;
    try app.a11y_log.add(app.gpa, text, politeness);
    if (win) |w| app.platform.announce(w, text, politeness);
}

/// Says the new name of each live region of the window of `top` whose
/// name changed since it last said one.
pub fn checkLive(app: *App, top: *Widget, win: *plat.Window) void {
    checkTree(app, top, win) catch {};
}

fn checkTree(app: *App, w: *Widget, win: *plat.Window) !void {
    if (w.a11y) |t| {
        const live = liveOf(w);
        if (live != .off) {
            const name = nameOf(w);
            if (!std.mem.eql(u8, name, t.said)) {
                try t.setSaid(app.gpa, name);
                if (w.mapped) try announce(app, win, name, live);
            }
        }
    }
    for (w.children.items) |c| if (!c.isToplevel()) try checkTree(app, c, win);
}

/// The value of a check box: on, off, or neither.
pub const Checked = enum { false, true, mixed };

/// The text of an entry or of a text widget. The offsets count
/// characters from the start of `text`.
pub const Text = struct {
    text: []const u8,
    caret: usize = 0,
    /// The selection is [first, last), or equal for none.
    first: usize = 0,
    last: usize = 0,
    /// The characters of the widget before `text`: a long text widget
    /// gives a part of its text.
    from: u64 = 0,
};

/// A part of a widget that a user reads and selects, such as a row.
pub const Item = struct {
    /// The key of the item in its widget: it stays the same while the
    /// item lives, as far as the widget has such a key.
    key: []const u8,
    /// `option`, `tab`, `treeitem`, `menuitem`, `menuitemcheckbox`,
    /// `menuitemradio`, or `separator`: the roles of WAI-ARIA.
    role: []const u8,
    name: []const u8 = "",
    /// In the coordinates of the widget.
    rect: geom.Rect = .{},
    /// Null for an item that no user selects.
    selected: ?bool = null,
    checked: ?bool = null,
    /// Null for an item with nothing to open.
    expanded: ?bool = null,
    disabled: bool = false,
    /// The item opens a menu.
    popup: bool = false,
    /// The level in a tree, from 1, or 0.
    level: u32 = 0,
    /// The place among the items of the same parent, from 1, and the
    /// count of them, or 0.
    pos: usize = 0,
    size: usize = 0,
    /// The key of the shortcut, as the menu shows it.
    keys: []const u8 = "",
};

pub const Detail = struct {
    text: ?Text = null,
    /// The number of a slider, a spin button, a scroll bar, or a progress
    /// bar, and its range. A bar with no known end has no `now`.
    now: ?f64 = null,
    min: ?f64 = null,
    max: ?f64 = null,
    checked: ?Checked = null,
    readonly: bool = false,
    password: bool = false,
    /// Null for a widget with nothing to open.
    expanded: ?bool = null,
    /// `menu` or `listbox`: what the widget opens.
    popup: []const u8 = "",
    multiselect: bool = false,
    vertical: ?bool = null,
    /// The path of the widget that a scroll bar scrolls.
    controls: []const u8 = "",
    placeholder: []const u8 = "",
    items: std.ArrayList(Item) = .empty,
    /// The index in `items` of the item that the keys move, or null.
    active: ?usize = null,
};

/// The detail of `w`, in memory of `a`.
pub fn detailOf(w: *Widget, a: std.mem.Allocator) !Detail {
    var d: Detail = .{};
    if (w.class.access) |f| try f(w, a, &d);
    return d;
}

/// The option `-orient` of `w` is `vertical`, or null with no such option.
pub fn isVertical(w: *const Widget) ?bool {
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-orient")) return std.mem.startsWith(u8, if (slot.set) slot.text else sp.default, "v");
    }
    return null;
}

/// The id of a widget: a hash of its path.
pub fn idOf(path: []const u8) u64 {
    return std.hash.Wyhash.hash(0, path);
}

/// The id of the widget `w` in its window. A guest shares the window of its
/// host, and both have a widget `.`, so an id of a guest has its number too.
pub fn idFor(w: *const Widget) u64 {
    return idOf(w.path) ^ salt(w);
}

fn salt(w: *const Widget) u64 {
    const g = &(w.app.guest orelse return 0);
    return @as(u64, g.owner) *% 0x9e37_79b9_7f4a_7c15;
}

/// The name of a widget for a screen reader: the name of `tk accessible`,
/// else the text (-text), else the label of a scale (-label), else the
/// text of the label next to it (`nearLabel`). A group, such as a frame,
/// gets no name from another widget: a group with no name of its own is
/// no element for VoiceOver (`platform/apple/access.zig`).
pub fn nameOf(w: *Widget) []const u8 {
    const own = ownName(w);
    if (own.len > 0 or std.mem.eql(u8, w.class.role, "label") or std.mem.eql(u8, w.class.role, "group")) return own;
    if (nearLabel(w)) |l| return ownName(l);
    return "";
}

/// The description of `w`: the text of `ztk::accessible -description`,
/// else the text of a `-summary` option, as a chart has.
pub fn descriptionOf(w: *Widget) []const u8 {
    if (w.a11y) |t| if (t.get(.description).len > 0) return t.get(.description);
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-summary")) return slot.text;
    }
    return "";
}

fn ownName(w: *Widget) []const u8 {
    if (w.a11y) |t| if (t.get(.name).len > 0) return t.get(.name);
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-text")) return if (w.class.variable_text) |f| (f(w) orelse slot.text) else slot.text;
    }
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-label")) return slot.text;
    }
    // A chart takes its name from its title.
    if (std.mem.eql(u8, w.class.role, "image")) for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-title")) return slot.text;
    };
    return "";
}

/// The label that names a widget with no name of its own, as a form
/// reads: the nearest mapped label with text in the same parent whose
/// right edge is at or left of the widget on the same row, else the
/// nearest one above it that overlaps it across (ztk#2337).
fn nearLabel(w: *Widget) ?*Widget {
    const p = w.parent orelse return null;
    const g = w.geom;
    var left: ?*Widget = null;
    var left_gap: i32 = std.math.maxInt(i32);
    var above: ?*Widget = null;
    var above_gap: i32 = std.math.maxInt(i32);
    for (p.children.items) |c| {
        if (c == w or !c.mapped or !std.mem.eql(u8, c.class.role, "label") or ownName(c).len == 0) continue;
        const r = c.geom;
        const mid = r.y + @divTrunc(r.h, 2);
        if (r.x + r.w <= g.x and mid >= g.y and mid < g.y + g.h) {
            const gap = g.x - (r.x + r.w);
            if (gap < left_gap) {
                left = c;
                left_gap = gap;
            }
        } else if (r.y + r.h <= g.y and r.x < g.x + g.w and r.x + r.w > g.x) {
            const gap = g.y - (r.y + r.h);
            if (gap < above_gap) {
                above = c;
                above_gap = gap;
            }
        }
    }
    return left orelse above;
}

/// The labels of one parent, for the names of all its children: with the
/// scan of `nearLabel` for each child, a form with 2,000 fields compares
/// each field with each widget. The labels are in two orders, so a search
/// starts at the row of the widget. `near` gives the label of `nearLabel`.
const Labels = struct {
    const Label = struct { w: *Widget, order: u32, mid: i32, bottom: i32 };
    rows: []Label = &.{},
    bottoms: []Label = &.{},

    fn init(gpa: std.mem.Allocator, p: *Widget) !Labels {
        var list: std.ArrayListUnmanaged(Label) = .empty;
        defer list.deinit(gpa);
        for (p.children.items, 0..) |c, i| {
            if (!c.mapped or !std.mem.eql(u8, c.class.role, "label") or ownName(c).len == 0) continue;
            const r = c.geom;
            try list.append(gpa, .{ .w = c, .order = @intCast(i), .mid = r.y + @divTrunc(r.h, 2), .bottom = r.y + r.h });
        }
        const rows = try gpa.dupe(Label, list.items);
        errdefer gpa.free(rows);
        const bottoms = try gpa.dupe(Label, list.items);
        sort.stable(Label, rows, {}, struct {
            fn less(_: void, a: Label, b: Label) bool {
                return a.mid < b.mid;
            }
        }.less);
        sort.stable(Label, bottoms, {}, struct {
            fn less(_: void, a: Label, b: Label) bool {
                return a.bottom < b.bottom;
            }
        }.less);
        return .{ .rows = rows, .bottoms = bottoms };
    }

    fn deinit(l: Labels, gpa: std.mem.Allocator) void {
        gpa.free(l.rows);
        gpa.free(l.bottoms);
    }

    /// The first place in `list` whose `field` is `v` or more.
    fn from(list: []const Label, comptime field: []const u8, v: i32) usize {
        var a: usize = 0;
        var z = list.len;
        while (a < z) {
            const m = a + (z - a) / 2;
            if (@field(list[m], field) < v) a = m + 1 else z = m;
        }
        return a;
    }

    fn near(l: Labels, w: *Widget) ?*Widget {
        const g = w.geom;
        // The nearest one on the left in the row. Of two with the same
        // gap, the first of the parent.
        var best: ?Label = null;
        var gap: i32 = 0;
        for (l.rows[from(l.rows, "mid", g.y)..]) |c| {
            if (c.mid >= g.y + g.h) break;
            const d = g.x - (c.w.geom.x + c.w.geom.w);
            if (c.w == w or d < 0) continue;
            if (best == null or d < gap or (d == gap and c.order < best.?.order)) {
                best = c;
                gap = d;
            }
        }
        if (best) |c| return c.w;
        // The lowest one above it that overlaps it across.
        var i = from(l.bottoms, "bottom", g.y +| 1);
        while (i > 0) {
            i -= 1;
            const c = l.bottoms[i];
            if (best) |x| if (c.bottom < x.bottom) break;
            const r = c.w.geom;
            if (c.w == w or r.x >= g.x + g.w or r.x + r.w <= g.x) continue;
            if (best == null or c.order < best.?.order) best = c;
        }
        return if (best) |c| c.w else null;
    }
};

/// The name of `w`, as `nameOf` gives it. `labels` has the labels of its
/// parent after the first widget that needs one.
fn nameIn(gpa: std.mem.Allocator, w: *Widget, labels: *?Labels) ![]const u8 {
    const own = ownName(w);
    if (own.len > 0 or std.mem.eql(u8, w.class.role, "label") or std.mem.eql(u8, w.class.role, "group")) return own;
    const p = w.parent orelse return "";
    if (labels.* == null) labels.* = try .init(gpa, p);
    return if (labels.*.?.near(w)) |l| ownName(l) else "";
}

/// Adds the nodes of the window of `root` to `out`: `root` is "." or a
/// toplevel.
pub fn collect(gpa: std.mem.Allocator, root: *Widget, out: *std.ArrayListUnmanaged(Node)) !void {
    try out.append(gpa, windowNode(root));
    try walkChildren(gpa, root, 0, 0, 0, out);
    try menus(gpa, root, 0, 0, 0, out);
}

/// Adds the nodes of the guest in the container `c`, whose corner is at
/// `x`, `y` of the window.
fn guestNodes(gpa: std.mem.Allocator, c: *Widget, x: i32, y: i32, me: u32, out: *std.ArrayListUnmanaged(Node)) !void {
    const root = (@import("guest.zig").in(c) orelse return).root orelse return;
    const first = out.items.len;
    try walkChildren(gpa, root, x, y, me, out);
    try menus(gpa, root, x, y, me, out);
    // The focus is on the widget inside, not on the container too.
    for (out.items[first..]) |n| if (n.focused) {
        for (out.items[0..first]) |*w| w.focused = false;
        break;
    };
}

/// The node of the window of `root` alone.
pub fn windowNode(root: *Widget) Node {
    return .{
        .id = idOf(root.path),
        .role = "window",
        .name = "",
        .rect = .{ .x = 0, .y = 0, .w = root.geom.w, .h = root.geom.h },
        .parent = null,
        .focused = root.state.focus,
        .dialog = isDialog(root),
        .hidden = root.app.wmOf(root).withdrawn,
    };
}

/// True for a toplevel that is a dialog: its class is `Dialog`, as the
/// dialogs of Tk have it, or `wm transient` gave it a master. EWMH says
/// that a transient window with no type is a dialog.
fn isDialog(root: *Widget) bool {
    if (std.mem.eql(u8, root.tk_class, "Dialog")) return true;
    return root.app.wmOf(root).prop("transient").len > 0;
}

/// Adds the drawn menu bar of the window of `root` and its posted menu.
fn menus(gpa: std.mem.Allocator, root: *Widget, x: i32, y: i32, parent: u32, out: *std.ArrayListUnmanaged(Node)) !void {
    const widgets = out.items.len;
    var list: [2]*Widget = undefined;
    for (firstMenus(root, &list)) |m| {
        const me: u32 = @intCast(out.items.len);
        try out.append(gpa, .{
            .id = idFor(m),
            .role = if (menu.data(m).is_bar) "menu bar" else "popup menu",
            .name = getText(m, .name),
            .description = getText(m, .description),
            .rect = drawn.rect(m).translate(x, y),
            .parent = parent,
        });
        const from = out.items.len;
        try lines(gpa, m, me, 1, out);
        for (out.items[from..]) |*n| n.rect = n.rect.translate(x, y);
    }
    for (out.items[widgets..]) |n| {
        if (!n.focused) continue;
        for (out.items[0..widgets]) |*w| w.focused = false;
        break;
    }
}

/// The menu bar of the window of `root`, and the first posted menu there.
fn firstMenus(root: *Widget, list: *[2]*Widget) []*Widget {
    var n: usize = 0;
    if (drawn.barOf(root)) |bar| {
        list[n] = bar;
        n += 1;
    }
    if (root.app.menu_root) |m| if (m.live() and !menu.data(m).is_bar and drawn.shownTop(m) == root) {
        list[n] = m;
        n += 1;
    };
    return list[0..n];
}

/// Adds the entries of the menu `m`, and below an entry its open cascade.
fn lines(gpa: std.mem.Allocator, m: *Widget, parent: u32, depth: u32, out: *std.ArrayListUnmanaged(Node)) !void {
    const d = menu.data(m);
    const sub = drawn.cascadeOf(m);
    const box = drawn.rect(m);
    const sizes = menu.metrics(m);
    var y = box.y + sizes.pad;
    for (d.entries.items, 0..) |*en, i| {
        const h = menu.rowHeight(sizes, en.kind);
        defer y += h;
        if (en.kind == .tearoff) continue;
        const me: u32 = @intCast(out.items.len);
        try out.append(gpa, .{
            .id = lineId(m, en),
            .role = switch (en.kind) {
                .cascade => "menu",
                .checkbutton => "check menu item",
                .radiobutton => "radio menu item",
                .separator, .tearoff => "separator",
                .command => "menu item",
            },
            .name = if (en.kind == .separator) "" else en.get(.label),
            .description = if (en.kind == .separator) "" else en.get(.accelerator),
            .rect = if (d.is_bar) drawn.barEntryRect(m, @intCast(i)) else .{ .x = box.x, .y = y, .w = box.w, .h = h },
            .parent = parent,
            .disabled = en.kind != .separator and !en.usable(),
            .selected = menu.selected(m, en),
            .focused = d.posted and i == d.active and (sub == null or menu.data(sub.?).active < 0),
        });
        if (sub) |s| if (i == d.cascade and depth < drawn.max_depth) try lines(gpa, s, me, depth + 1, out);
    }
}

/// The id of an entry of a menu: a hash of the path of the menu with the
/// key of the entry, which stays the same while the entry lives.
pub fn lineId(m: *const Widget, en: *const menu.Entry) u64 {
    return std.hash.Wyhash.hash(en.key, m.path) ^ salt(m);
}

/// The menu and the index of an entry that a reader sees.
pub const Line = struct { menu: *Widget, index: i64 };

/// The entry with the id `id` in the drawn menus of the window of `root`,
/// and in those of its guests.
pub fn findLine(root: *Widget, id: u64) ?Line {
    if (lineIn(root, id)) |l| return l;
    for (root.app.hub.apps.items) |a| {
        const c = @import("guest.zig").containerOf(a) orelse continue;
        if (c.toplevel() != root) continue;
        if (findLine(a.root.?, id)) |l| return l;
    }
    return null;
}

fn lineIn(root: *Widget, id: u64) ?Line {
    var list: [2]*Widget = undefined;
    for (firstMenus(root, &list)) |first| {
        var m: ?*Widget = first;
        var depth: u32 = 0;
        while (m) |x| : (m = drawn.cascadeOf(x)) {
            if (depth == drawn.max_depth) break;
            depth += 1;
            for (menu.data(x).entries.items, 0..) |*en, i| {
                if (lineId(x, en) == id) return .{ .menu = x, .index = @intCast(i) };
            }
        }
    }
    return null;
}

fn walkChildren(gpa: std.mem.Allocator, w: *Widget, x: i32, y: i32, me: u32, out: *std.ArrayListUnmanaged(Node)) error{OutOfMemory}!void {
    var labels: ?Labels = null;
    defer if (labels) |l| l.deinit(gpa);
    for (w.children.items) |c| try walk(gpa, c, x, y, me, &labels, out);
}

fn walk(gpa: std.mem.Allocator, w: *Widget, ox: i32, oy: i32, parent: u32, labels: *?Labels, out: *std.ArrayListUnmanaged(Node)) !void {
    if (!w.mapped or w.isToplevel()) return;
    const x = ox + w.geom.x;
    const y = oy + w.geom.y;
    var me = parent;
    if (w.class.role.len > 0) {
        me = @intCast(out.items.len);
        try out.append(gpa, .{
            .id = idFor(w),
            .role = roleOf(w),
            .name = try nameIn(gpa, w, labels),
            .description = descriptionOf(w),
            .rect = .{ .x = x, .y = y, .w = w.geom.w, .h = w.geom.h },
            .parent = parent,
            .disabled = w.state.disabled,
            .selected = w.state.selected,
            .focused = w.state.focus,
            .live = liveOf(w),
            .range = rangeOf(w),
            .text = fieldOf(w),
        });
    }
    try walkChildren(gpa, w, x, y, me, out);
    try guestNodes(gpa, w, x, y, me, out);
}

/// The kind of the text of an entry, a combobox, a spinbox, or a text.
fn fieldOf(w: *const Widget) ?plat.AccessField {
    if (std.mem.eql(u8, w.class.role, "text area")) return .{ .read_only = @import("widgets/text.zig").disabled(w) };
    if (!@import("widgets/entry.zig").isEntry(w)) return null;
    return .{ .read_only = w.state.disabled or w.state.readonly, .password = @import("a11ytext.zig").isPassword(w) };
}

/// The number of a scale, of a progress bar in the determinate mode, or
/// of a spinbox. A spinbox with words (`-values`) has the place of its
/// word in the list, and one with another text has no number.
pub fn rangeOf(w: *Widget) ?plat.AccessRange {
    const role = w.class.role;
    if (std.mem.eql(u8, role, "slider")) {
        const a = number(w, "-from");
        const z = number(w, "-to");
        return .{ .now = @import("widgets/scale.zig").valueOf(w), .min = @min(a, z), .max = @max(a, z), .step = number(w, "-resolution") };
    }
    if (std.mem.eql(u8, role, "progress bar")) {
        if (std.mem.eql(u8, options.get(w, "-mode").text, "indeterminate")) return null;
        return .{ .now = number(w, "-value"), .min = 0, .max = number(w, "-maximum") };
    }
    if (std.mem.eql(u8, role, "spin button")) {
        const text = @import("widgets/entry.zig").dataOf(w).edit.text();
        const words = options.get(w, "-values").text;
        if (words.len > 0) {
            const list = w.app.it.list(.{ .str = words }) catch return null;
            for (list, 0..) |v, i| {
                const s = w.app.it.str(v) catch return null;
                if (std.mem.eql(u8, s, text)) return .{ .now = @floatFromInt(i), .min = 0, .max = @floatFromInt(list.len - 1), .step = 1 };
            }
            return null;
        }
        const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return null;
        return .{ .now = v, .min = number(w, "-from"), .max = number(w, "-to"), .step = number(w, "-increment") };
    }
    return null;
}

/// The number of an option, or 0 for a widget without it.
fn number(w: *const Widget, name: []const u8) f64 {
    for (w.class.specs, w.opts) |sp, slot| if (std.mem.eql(u8, sp.name, name)) return switch (slot.value) {
        .double => |v| v,
        .int => |v| @floatFromInt(v),
        else => std.fmt.parseFloat(f64, if (slot.text.len > 0) slot.text else sp.default) catch 0,
    };
    return 0;
}

/// The role of a widget: the one of `ztk::accessible`, else of its class.
pub fn roleOf(w: *const Widget) []const u8 {
    const own = getText(w, .role);
    return if (own.len > 0) own else w.class.role;
}

/// True for a role with a press: a button, a check box, or a radio button.
pub fn pressable(role: []const u8) bool {
    for ([_][]const u8{ "button", "check box", "radio button", "switch" }) |r| if (std.mem.eql(u8, r, role)) return true;
    return false;
}

/// The path of the widget of the node `id` in the window of `root`. A line
/// of a menu is no widget of its own: it has the path of its menu. "" with
/// no such node.
pub fn pathOf(root: *Widget, id: u64) []const u8 {
    if (find(root, id)) |w| return w.path;
    if (findLine(root, id)) |l| return l.menu.path;
    var list: [2]*Widget = undefined;
    for (firstMenus(root, &list)) |m| if (idOf(m.path) == id) return m.path;
    return "";
}

/// The mapped widget with the id `id` in the window of `root`, or null.
pub fn find(root: *Widget, id: u64) ?*Widget {
    if (idFor(root) == id) return root;
    for (root.children.items) |c| {
        if (!c.mapped or c.isToplevel()) continue;
        if (find(c, id)) |w| return w;
    }
    if (@import("guest.zig").in(root)) |g| if (g.root) |r| return find(r, id);
    return null;
}

/// Sets the name and the description of `w` for a screen reader. An
/// empty name gives the text of the widget again.
/// The texts of a widget for a screen reader. Each is owned by the App
/// allocator; an empty text is not set.
pub const Texts = struct {
    text: std.EnumArray(Key, []const u8) = .initFill(""),

    /// The text that a live region said last (`checkLive`).
    said: []const u8 = "",

    /// The keys: the attributes of `tk accessible` of Tk 9.1, and the
    /// politeness of a live region (`-live` of `ztk::accessible`).
    pub const Key = enum { name, description, role, value, state, action, help, live };

    pub fn get(t: *const Texts, k: Key) []const u8 {
        return t.text.get(k);
    }

    pub fn setSaid(t: *Texts, gpa: std.mem.Allocator, text: []const u8) !void {
        const copy = if (text.len > 0) try gpa.dupe(u8, text) else "";
        if (t.said.len > 0) gpa.free(t.said);
        t.said = copy;
    }

    pub fn destroy(t: *Texts, gpa: std.mem.Allocator) void {
        if (t.said.len > 0) gpa.free(t.said);
        for (t.text.values) |v| if (v.len > 0) gpa.free(v);
        gpa.destroy(t);
    }
};

/// The text of `k`, or "".
pub fn getText(w: *const Widget, k: Texts.Key) []const u8 {
    return if (w.a11y) |t| t.get(k) else "";
}

/// Sets one text. An empty text clears it.
pub fn setOne(w: *Widget, k: Texts.Key, v: []const u8) !void {
    const gpa = w.app.gpa;
    if (w.a11y == null) {
        if (v.len == 0) return;
        const t = try gpa.create(Texts);
        t.* = .{};
        w.a11y = t;
    }
    const t = w.a11y.?;
    const was_live = liveOf(w) != .off;
    const copy = if (v.len > 0) try gpa.dupe(u8, v) else "";
    const old = t.text.get(k);
    if (old.len > 0) gpa.free(old);
    t.text.set(k, copy);
    if (w.app.winOf(w.toplevel())) |win| w.app.platform.accessChanged(win);
    // A widget that becomes a live region says its next change, not the
    // text that it shows now.
    if (!was_live and liveOf(w) != .off) {
        try t.setSaid(gpa, nameOf(w));
        w.app.a11y_log.live_widgets += 1;
    }
}

pub fn setText(w: *Widget, name: ?[]const u8, description: ?[]const u8) !void {
    if (name) |n| try setOne(w, .name, n);
    if (description) |d| try setOne(w, .description, d);
}

/// `ztk::accessible PATH ?-name TEXT? ?-description TEXT? ?-role ROLE?
/// ?-live off|polite|assertive?`: sets what a screen reader says about
/// the widget, and makes it a live region. With no option, gives a dict
/// of the four, with the role of the class when none was set, and the
/// politeness that the role gives when `-live` was not set.
pub fn cmdAccessible(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    if (argv.len < 2 or argv.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::accessible pathName ?-option value ...?\"", .{});
    const path = try it.str(argv[1]);
    const w = app.find(path) orelse return @import("options.zig").badWindow(it, path);
    if (argv.len == 2) {
        const role = if (getText(w, .role).len > 0) getText(w, .role) else w.class.role;
        // Copies: the widget frees its text when a new one comes.
        const gpa = it.alloc();
        const words = [_]ztcl.Value{
            .{ .str = "-name" },        .{ .str = try gpa.dupe(u8, getText(w, .name)) },
            .{ .str = "-description" }, .{ .str = try gpa.dupe(u8, getText(w, .description)) },
            .{ .str = "-role" },        .{ .str = try gpa.dupe(u8, role) },
            .{ .str = "-live" },        .{ .str = @tagName(liveOf(w)) },
        };
        return ztcl.value.wrapList(gpa, try gpa.dupe(ztcl.Value, &words));
    }
    // Each option is checked before any is set.
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const k = try it.str(argv[i]);
        const key = optionKey(k) orelse return options.failCode(it, "TCL LOOKUP INDEX option", k, "bad option \"{s}\": must be -name, -description, -role, or -live", .{k});
        if (key == .live) {
            const v = try it.str(argv[i + 1]);
            if (std.meta.stringToEnum(Politeness, v) == null) return options.failCode(it, "TCL LOOKUP INDEX politeness", v, "bad politeness \"{s}\": must be off, polite, or assertive", .{v});
        }
    }
    i = 2;
    while (i < argv.len) : (i += 2) {
        setOne(w, optionKey(try it.str(argv[i])).?, try it.str(argv[i + 1])) catch return error.OutOfMemory;
    }
    return ztcl.Value.empty;
}

fn optionKey(k: []const u8) ?Texts.Key {
    const map = [_]struct { []const u8, Texts.Key }{ .{ "-name", .name }, .{ "-description", .description }, .{ "-role", .role }, .{ "-live", .live } };
    for (map) |m| if (std.mem.eql(u8, k, m[0])) return m[1];
    return null;
}

/// `ztk::announce TEXT ?-politeness polite|assertive?`: says a text to
/// the screen readers, polite by default, with no widget and with the
/// focus where it is. With no argument, gives the last texts said, of
/// `ztk::announce` and of the live regions, as a list of politeness and
/// text pairs, the oldest first.
pub fn cmdAnnounce(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    if (argv.len == 1) {
        const items = app.a11y_log.entries.items;
        const words = try it.alloc().alloc(ztcl.Value, items.len * 2);
        for (items, 0..) |e, n| {
            words[2 * n] = .{ .str = @tagName(e.politeness) };
            words[2 * n + 1] = .{ .str = try it.alloc().dupe(u8, e.text) };
        }
        return ztcl.value.wrapList(it.alloc(), words);
    }
    if (argv.len != 2 and argv.len != 4) return it.wrongArgs("ztk::announce ?text? ?-politeness polite|assertive?");
    var politeness: Politeness = .polite;
    if (argv.len == 4) {
        const k = try it.str(argv[2]);
        if (!std.mem.eql(u8, k, "-politeness")) return options.failCode(it, "TCL LOOKUP INDEX option", k, "bad option \"{s}\": must be -politeness", .{k});
        const v = try it.str(argv[3]);
        politeness = std.meta.stringToEnum(Politeness, v) orelse .off;
        if (politeness == .off) return options.failCode(it, "TCL LOOKUP INDEX politeness", v, "bad politeness \"{s}\": must be polite or assertive", .{v});
    }
    const text = try it.str(argv[1]);
    // The window of the focus, else the main window.
    const top: ?*Widget = if (app.focus.current) |f| f.toplevel() else app.root;
    const win = if (top) |t| app.winOf(t) else null;
    announce(app, win, text, politeness) catch return error.OutOfMemory;
    return ztcl.Value.empty;
}

/// `tk accessible SUBCOMMAND ?arg ...?`: the command of Tk 9.1, beside
/// `ztk::accessible`, so a script for Tk 9.1 runs unchanged.
///
/// - `set_acc_KEY PATH VALUE` and `get_acc_KEY PATH`, with KEY one of
///   role, name, description, value, state, action, or help. The name,
///   the description, and the role go to the screen reader, and on the
///   web the value and the help too; the others are kept for get.
/// - `add_acc_object PATH`, `emit_selection_change PATH`, and
///   `emit_focus_change PATH`: the tree of ztk follows the widgets on each
///   frame, so these check the path and do nothing more.
/// - `check_screenreader`: 1 when the backend gives the tree to a screen
///   reader, else 0.
pub fn tkAccessible(it: *ztcl.Interp, argv: []const ztcl.Value) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    if (argv.len < 3) return it.wrongArgs("tk accessible subcommand ?arg ...?");
    const sub = try it.str(argv[2]);
    if (std.mem.eql(u8, sub, "check_screenreader")) {
        if (argv.len != 3) return it.wrongArgs("tk accessible check_screenreader");
        return .{ .int = @intFromBool(app.platform.vtable.setAccessTree != null) };
    }
    if (argv.len < 4) return it.wrongArgs("tk accessible subcommand window ?arg?");
    const path = try it.str(argv[3]);
    const w = app.find(path) orelse return @import("options.zig").badWindow(it, path);
    for ([_][]const u8{ "add_acc_object", "emit_selection_change", "emit_focus_change" }) |n| {
        if (std.mem.eql(u8, sub, n)) {
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"tk accessible {s} window\"", .{n});
            return ztcl.Value.empty;
        }
    }
    const set = std.mem.startsWith(u8, sub, "set_acc_");
    if (set or std.mem.startsWith(u8, sub, "get_acc_")) {
        if (std.meta.stringToEnum(Texts.Key, sub[8..])) |k| if (k != .live) {
            if (set) {
                if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"tk accessible {s} window value\"", .{sub});
                setOne(w, k, try it.str(argv[4])) catch return error.OutOfMemory;
                return ztcl.Value.empty;
            }
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"tk accessible {s} window\"", .{sub});
            return .{ .str = try it.alloc().dupe(u8, getText(w, k)) };
        };
    }
    return it.fail("unknown or ambiguous subcommand \"{s}\": must be add_acc_object, check_screenreader, emit_focus_change, emit_selection_change, get_acc_action, get_acc_description, get_acc_help, get_acc_name, get_acc_role, get_acc_state, get_acc_value, set_acc_action, set_acc_description, set_acc_help, set_acc_name, set_acc_role, set_acc_state, or set_acc_value", .{sub});
}
