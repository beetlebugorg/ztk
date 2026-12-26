//! The accessible nodes of the windows of an app as JSON, and the actions
//! of a node, for the web build (ztk#1224).
//!
//! `write` gives the windows as one JSON list, the parent before its
//! children, which `web/ztk.js` turns into elements with ARIA roles. A
//! node has the texts of `a11y.zig` and the `Detail` of its widget: the
//! value, the range, the states, and the items. The menu bars, the posted
//! menus, and the drawn list of a combobox have a node too. A node has a
//! key only when its value is not the default: an absent `disabled` is
//! false. The states follow the states and properties of WAI-ARIA 1.2
//! (https://www.w3.org/TR/wai-aria-1.2/).
//!
//! `press` does the main action of a widget or of an item: what a click
//! or the key of the widget does. `replace` changes the text of a widget
//! as a text field of the page changed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const a11y = @import("a11y.zig");
const geom = @import("base/geom.zig");
const options = @import("options.zig");
const menu = @import("widgets/menu.zig");
const menudraw = @import("widgets/menudraw.zig");
const entry = @import("widgets/entry.zig");
const listbox = @import("widgets/listbox.zig");
const textw = @import("widgets/text.zig");
const combobox = @import("ttk/combobox.zig");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

const Detail = a11y.Detail;

/// The name of the window of `top`: its title, as `wm title` gives it.
pub fn titleOf(app: *App, top: *Widget) []const u8 {
    const st = app.wmOf(top);
    if (st.title_set) return st.title;
    return if (top == app.root) app.app_name else top.name();
}

// ---- JSON ----

const Out = struct {
    app: *App,
    gpa: std.mem.Allocator,
    a: std.mem.Allocator,
    list: *std.ArrayListUnmanaged(u8),
    /// The widget that the keys go to, unless a menu has them.
    focus: ?*Widget,

    fn str(o: *Out, key: []const u8, text: []const u8) !void {
        if (text.len == 0) return;
        try o.list.print(o.gpa, ",\"{s}\":", .{key});
        try string(o.gpa, o.list, text);
    }

    fn flag(o: *Out, key: []const u8, v: ?bool) !void {
        if (v) |b| try o.list.print(o.gpa, ",\"{s}\":{}", .{ key, b });
    }

    /// Only a true value: false is the default.
    fn on(o: *Out, key: []const u8, v: bool) !void {
        if (v) try o.flag(key, true);
    }

    fn num(o: *Out, key: []const u8, v: ?f64) !void {
        const x = v orelse return;
        if (std.math.isFinite(x)) try o.list.print(o.gpa, ",\"{s}\":{d}", .{ key, x });
    }

    fn count(o: *Out, key: []const u8, v: u64) !void {
        if (v > 0) try o.list.print(o.gpa, ",\"{s}\":{d}", .{ key, v });
    }

    fn open(o: *Out, path: []const u8, kind: []const u8, parent: []const u8, r: geom.Rect) !void {
        if (o.list.items.len > 1) try o.list.append(o.gpa, ',');
        try o.list.appendSlice(o.gpa, "{\"path\":");
        try string(o.gpa, o.list, path);
        try o.str("kind", kind);
        try o.str("parent", parent);
        try o.list.print(o.gpa, ",\"x\":{d},\"y\":{d},\"w\":{d},\"h\":{d}", .{ r.x, r.y, r.w, r.h });
    }

    fn close(o: *Out) !void {
        try o.list.append(o.gpa, '}');
    }

    fn items(o: *Out, d: *const Detail) !void {
        if (d.items.items.len == 0) return;
        try o.list.appendSlice(o.gpa, ",\"items\":[");
        for (d.items.items, 0..) |*it, i| {
            if (i > 0) try o.list.append(o.gpa, ',');
            try o.list.appendSlice(o.gpa, "{\"key\":");
            try string(o.gpa, o.list, it.key);
            try o.str("role", it.role);
            try o.str("name", it.name);
            try o.list.print(o.gpa, ",\"x\":{d},\"y\":{d},\"w\":{d},\"h\":{d}", .{ it.rect.x, it.rect.y, it.rect.w, it.rect.h });
            try o.flag("selected", it.selected);
            try o.flag("checked", it.checked);
            try o.flag("expanded", it.expanded);
            try o.on("disabled", it.disabled);
            try o.on("popup", it.popup);
            try o.count("level", it.level);
            try o.count("pos", it.pos);
            try o.count("size", it.size);
            try o.str("keys", it.keys);
            try o.close();
        }
        try o.list.append(o.gpa, ']');
        if (d.active) |i| if (i < d.items.items.len) try o.str("active", d.items.items[i].key);
    }

    /// One widget: `at` is its place in the window of ".".
    fn widget(o: *Out, w: *Widget, parent: []const u8, at: geom.Point) !void {
        const d = try a11y.detailOf(w, o.a);
        const T = a11y.Texts.Key;
        const said = struct {
            fn get(x: *const Widget, k: T) []const u8 {
                return a11y.getText(x, k);
            }
        }.get;
        try o.open(w.path, w.class.role, parent, .{ .x = at.x, .y = at.y, .w = w.geom.w, .h = w.geom.h });
        try o.str("role", said(w, .role));
        try o.str("name", a11y.nameOf(w));
        try o.str("description", said(w, .description));
        try o.str("help", said(w, .help));
        try o.str("valuetext", said(w, .value));
        try o.on("disabled", w.state.disabled);
        try o.on("invalid", w.state.invalid);
        try o.on("focus", o.focus == w);
        const live = a11y.liveOf(w);
        if (live != .off) try o.str("live", @tagName(live));
        if (d.checked) |c| try o.str("checked", @tagName(c));
        try o.num("now", d.now);
        try o.num("min", d.min);
        try o.num("max", d.max);
        try o.on("readonly", d.readonly);
        try o.on("password", d.password);
        try o.flag("expanded", d.expanded);
        try o.str("popup", d.popup);
        try o.on("multiselect", d.multiselect);
        try o.flag("vertical", d.vertical);
        try o.str("controls", d.controls);
        try o.str("placeholder", d.placeholder);
        if (d.text) |t| {
            try o.list.appendSlice(o.gpa, ",\"text\":");
            try string(o.gpa, o.list, t.text);
            try o.list.print(o.gpa, ",\"caret\":{d},\"first\":{d},\"last\":{d}", .{ t.caret, t.first, t.last });
            try o.count("from", t.from);
        }
        try o.items(&d);
        try o.close();
    }

    fn walk(o: *Out, w: *Widget, parent: []const u8, org: geom.Point) anyerror!void {
        if (!w.mapped or w.isToplevel() or w.class == &menu.class) return;
        const at: geom.Point = .{ .x = org.x + w.geom.x, .y = org.y + w.geom.y };
        const node = w.class.role.len > 0;
        if (node) {
            try o.widget(w, parent, at);
            // The drawn list of a combobox is no widget.
            if (w.app.popdown.widget == w and !w.app.popdown.closing) try o.popdown(w, parent, at);
        }
        for (w.children.items) |c| try o.walk(c, if (node) w.path else parent, at);
    }

    /// The path of the drawn list of the combobox `w`. No widget has it.
    fn popdown(o: *Out, w: *Widget, parent: []const u8, at: geom.Point) !void {
        var d: Detail = .{};
        const r = try combobox.accessList(w, o.a, &d);
        try o.open(try std.fmt.allocPrint(o.a, "{s} list", .{w.path}), "listbox", parent, .{ .x = at.x + r.x, .y = at.y + r.y, .w = r.w, .h = r.h });
        try o.str("name", a11y.nameOf(w));
        try o.items(&d);
        try o.close();
    }

    fn top(o: *Out, w: *Widget, org: geom.Point) !void {
        try o.open(w.path, "window", if (w == o.app.root) "" else ".", .{ .x = org.x, .y = org.y, .w = w.geom.w, .h = w.geom.h });
        const own = a11y.getText(w, .name);
        try o.str("name", if (own.len > 0) own else titleOf(o.app, w));
        try o.str("role", a11y.getText(w, .role));
        try o.str("description", a11y.getText(w, .description));
        try o.on("focus", o.focus == w);
        try o.on("modal", w != o.app.root and o.app.grab.widget == w);
        try o.close();
        if (menudraw.barOf(w)) |bar| try o.menuNode(bar, w.path, org);
        for (w.children.items) |c| try o.walk(c, w.path, org);
    }

    /// The window `top_path` shows the menu `w`.
    fn menuNode(o: *Out, w: *Widget, top_path: []const u8, org: geom.Point) !void {
        const m = menu.data(w);
        var r = menudraw.rect(w);
        if (m.is_bar and o.app.menu_root != w) r = .{ .x = 0, .y = menudraw.barEntryRect(w, 0).y, .w = w.toplevel().geom.w, .h = menudraw.barHeight(w) };
        var d: Detail = .{ .vertical = !m.is_bar };
        try menuItems(w, o.a, &d, r);
        try o.open(w.path, if (m.is_bar) "menubar" else "menu", top_path, .{ .x = org.x + r.x, .y = org.y + r.y, .w = r.w, .h = r.h });
        try o.str("name", a11y.getText(w, .name));
        try o.str("description", a11y.getText(w, .description));
        try o.flag("vertical", d.vertical);
        try o.on("focus", w == menuFocus(o.app));
        try o.items(&d);
        try o.close();
    }
};

/// The menu of the posted chain with the entry that the keys move: the
/// last one with an active entry, else the last one.
fn menuFocus(app: *App) ?*Widget {
    var buf: [menudraw.max_depth]*Widget = undefined;
    const ws = menudraw.chain(app, &buf);
    var i = ws.len;
    while (i > 0) {
        i -= 1;
        if (menu.data(ws[i]).active >= 0) return ws[i];
    }
    return if (ws.len > 0) ws[ws.len - 1] else null;
}

/// The entries of a menu with the box `box` as items.
fn menuItems(w: *Widget, a: std.mem.Allocator, d: *Detail, box: geom.Rect) !void {
    const m = menu.data(w);
    var size: usize = 0;
    for (m.entries.items) |en| size += @intFromBool(en.kind != .separator and en.kind != .tearoff);
    var pos: usize = 0;
    for (m.entries.items, 0..) |*en, i| {
        if (en.kind == .tearoff or (en.kind == .separator and m.is_bar)) continue;
        const r: geom.Rect = if (m.is_bar) blk: {
            const b = menudraw.barEntryRect(w, @intCast(i));
            break :blk .{ .x = b.x, .y = 0, .w = b.w, .h = b.h };
        } else blk: {
            const y = menu.yOf(w, @intCast(i));
            break :blk .{ .x = 0, .y = y, .w = box.w, .h = menu.yOf(w, @intCast(i + 1)) - y };
        };
        const key = try std.fmt.allocPrint(a, "{d}", .{i});
        if (en.kind == .separator) {
            try d.items.append(a, .{ .key = key, .role = "separator", .rect = r });
            continue;
        }
        pos += 1;
        if (m.active == @as(i64, @intCast(i))) d.active = d.items.items.len;
        const check = en.kind == .checkbutton or en.kind == .radiobutton;
        try d.items.append(a, .{
            .key = key,
            .role = switch (en.kind) {
                .checkbutton => "menuitemcheckbox",
                .radiobutton => "menuitemradio",
                else => "menuitem",
            },
            .name = en.get(.label),
            .rect = r,
            .checked = if (check) menu.selected(w, en) else null,
            .expanded = if (en.kind == .cascade) m.cascade == @as(i64, @intCast(i)) else null,
            .popup = en.kind == .cascade,
            .disabled = std.mem.eql(u8, en.get(.state), "disabled"),
            .pos = pos,
            .size = size,
            .keys = en.get(.accelerator),
        });
    }
}

/// Adds the windows of the app to `out` as a JSON list: "." first, then
/// each other toplevel that shows, then the posted menus. The rectangles
/// are in logical pixels of the window of ".".
pub fn write(app: *App, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8)) !void {
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    // The hooks read lists through the interpreter.
    app.enter();
    defer app.leave();
    const posted = app.menu_root != null;
    var o: Out = .{ .app = app, .gpa = gpa, .a = arena.allocator(), .list = out, .focus = if (posted) null else app.focus.current };
    try out.append(gpa, '[');
    if (app.root) |r| {
        try o.top(r, .{});
        for (app.tops.items) |t| {
            if (!t.alive() or app.topOf(t) == null or app.wmOf(t).withdrawn) continue;
            const win = app.winOf(t) orelse continue;
            try o.top(t, .{ .x = win.pos.x, .y = win.pos.y });
        }
        var buf: [menudraw.max_depth]*Widget = undefined;
        const t = app.menu_top orelse r;
        const org: geom.Point = if (t == r) .{} else if (app.winOf(t)) |win| .{ .x = win.pos.x, .y = win.pos.y } else .{};
        for (menudraw.chain(app, &buf)) |m| if (!menu.data(m).is_bar) try o.menuNode(m, t.path, org);
    }
    try out.append(gpa, ']');
}

/// Adds `text` as a JSON string. A byte that is no UTF-8 gives U+FFFD.
pub fn string(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), text: []const u8) !void {
    try out.append(gpa, '"');
    var i: usize = 0;
    while (i < text.len) {
        const c = text[i];
        if (c >= 0x80) {
            const n = std.unicode.utf8ByteSequenceLength(c) catch 0;
            if (n == 0 or i + n > text.len or !std.unicode.utf8ValidateSlice(text[i .. i + n])) {
                try out.appendSlice(gpa, "\u{FFFD}");
                i += 1;
                continue;
            }
            try out.appendSlice(gpa, text[i .. i + n]);
            i += n;
            continue;
        }
        switch (c) {
            '"' => try out.appendSlice(gpa, "\\\""),
            '\\' => try out.appendSlice(gpa, "\\\\"),
            '\n' => try out.appendSlice(gpa, "\\n"),
            0...9, 11...31 => try out.print(gpa, "\\u{x:0>4}", .{c}),
            else => try out.append(gpa, c),
        }
        i += 1;
    }
    try out.append(gpa, '"');
}

// ---- Actions ----

fn eval(app: *App, words: []const []const u8) !void {
    var vals: [8]ztcl.Value = undefined;
    for (words, 0..) |x, i| vals[i] = .{ .str = x };
    _ = app.it.evalWords(vals[0..words.len]) catch |e| {
        app.backgroundError(e);
        return error.Failed;
    };
}

/// Does the main action of the widget `path`, or of its item `key`: the
/// press of a button, the selection of a row or a tab, or the choice of a
/// menu entry. The path ` list` after the path of a combobox is its drawn
/// list. False when there is no such widget or item, it is disabled, or
/// it has no action.
pub fn press(app: *App, path: []const u8, key: ?[]const u8) bool {
    app.enter();
    defer app.leave();
    return pressIt(app, path, key) catch false;
}

fn pressIt(app: *App, path: []const u8, key: ?[]const u8) !bool {
    const eql = std.mem.eql;
    const a = app.it.alloc();
    if (std.mem.endsWith(u8, path, " list")) {
        const w = app.find(path[0 .. path.len - " list".len]) orelse return false;
        if (app.popdown.widget != w or grabbed(app, w)) return false;
        try combobox.pickRow(w, try std.fmt.parseInt(i32, key orelse return false, 10));
        return true;
    }
    const w = app.find(path) orelse return false;
    if (w.state.disabled) return false;
    // A posted menu has the grab, and its cascades are no children of it.
    const by_menu = w.class == &menu.class and app.menu_root != null and app.grab.widget == app.menu_root;
    if (!by_menu and grabbed(app, w)) return false;
    // The path and the key stay valid if a script deletes the widget.
    const p = try a.dupe(u8, w.path);
    const role = w.class.role;
    if (key) |k0| {
        const k = try a.dupe(u8, k0);
        if (w.class == &menu.class) return menudraw.press(w, w.toplevel(), try std.fmt.parseInt(i64, k, 10));
        if (eql(u8, role, "tablist")) {
            try eval(app, &.{ p, "select", k });
            return true;
        }
        const list = eql(u8, role, "listbox");
        if (!list and !eql(u8, role, "tree")) return false;
        // `-selectmode none`: a user moves the focus and selects no row. A
        // script of the lines below can delete the widget, so this is first.
        const none = if (options.maybe(w, "-selectmode")) |m| eql(u8, m.text, "none") else false;
        try eval(app, &.{ "focus", p });
        if (list) {
            try eval(app, &.{ p, "activate", k });
            try eval(app, &.{ p, "see", k });
            // A script of the lines above can delete the widget.
            const l = app.find(p) orelse return true;
            if (l.class == &listbox.class) try listbox.pressRow(l, try std.fmt.parseInt(i64, k, 10));
        } else {
            try eval(app, &.{ p, "focus", k });
            try eval(app, &.{ p, "see", k });
            if (none) return true;
            try eval(app, &.{ p, "selection", "set", try app.it.str(try ztcl.value.newList(a, &.{.{ .str = k }})) });
        }
        return true;
    }
    if (std.mem.endsWith(u8, w.class.command, "menubutton")) {
        try eval(app, &.{ "::ztk::priv::menubutton", "key", p });
        return true;
    }
    if (eql(u8, role, "switch")) {
        try eval(app, &.{ p, "toggle" });
        return true;
    }
    for ([_][]const u8{ "button", "check box", "radio button" }) |r| if (eql(u8, r, role)) {
        try eval(app, &.{ p, "invoke" });
        return true;
    };
    if (!w.class.focusable) return false;
    try eval(app, &.{ "focus", "-force", p });
    return true;
}

/// Gives the widget `path` the focus: a screen reader moved to its
/// element. False under the grab of another window.
pub fn focusOn(app: *App, path: []const u8) bool {
    app.enter();
    defer app.leave();
    const w = app.find(path) orelse return false;
    if (grabbed(app, w)) return false;
    @import("focus.zig").focusForce(w) catch return false;
    return true;
}

/// A grab, such as the one of a dialog, keeps the pointer from `w`.
fn grabbed(app: *App, w: *Widget) bool {
    return @import("grab.zig").redirect(app, w) != w;
}

/// Replaces the characters from `first` to `last`, which are `old`, of the
/// text of an entry, a spinbox, a combobox, or a text widget: a change that
/// a browser or a dictation made in its text field. `first` and `last`
/// count from the start of the widget. It is one change: one validation
/// and one step of undo. False with no change for a widget that accepts
/// none, or whose text is not `old` there: the page had an older text.
pub fn replace(app: *App, path: []const u8, first: u64, last: u64, old: []const u8, text: []const u8) bool {
    app.enter();
    defer app.leave();
    const w = app.find(path) orelse return false;
    if (w.state.disabled or w.state.readonly or !@import("textinput.zig").isTextWidget(w) or grabbed(app, w)) return false;
    return replaceIt(app, w, first, last, old, text) catch false;
}

fn replaceIt(app: *App, w: *Widget, first: u64, last: u64, old: []const u8, text: []const u8) !bool {
    const eql = std.mem.eql;
    if (last < first) return false;
    if (!eql(u8, w.class.role, "text area")) {
        const e = &entry.dataOf(w).edit;
        if (last > e.len()) return false;
        // The page has dots for a password.
        const show = options.maybe(w, "-show");
        const hidden = if (show) |s| s.set and s.text.len > 0 else false;
        if (!hidden and !eql(u8, e.text()[e.byteOf(@intCast(first))..e.byteOf(@intCast(last))], old)) return false;
        return entry.replaceChars(w, @intCast(first), @intCast(last), text);
    }
    const a = app.it.alloc();
    if (!eql(u8, try textw.part(w, a, first, last), old)) return false;
    const p = try a.dupe(u8, w.path);
    const t = try a.dupe(u8, text);
    const from = try textw.indexOf(w, a, first);
    try eval(app, &.{ p, "replace", from, try textw.indexOf(w, a, last), t });
    const now = app.find(p) orelse return true;
    try eval(app, &.{ p, "mark", "set", "insert", try textw.indexOf(now, a, first + (std.unicode.utf8CountCodepoints(t) catch t.len)) });
    try eval(app, &.{ p, "see", "insert" });
    return true;
}
