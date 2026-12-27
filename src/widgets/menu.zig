//! The menu class: the model of a Tk menu. A menu has a list of entries.
//! Each entry has a type and a value for each option of its type. A null
//! value is the default of the option. The tables `kind_opts` give the
//! options of each type in the order of `entryconfigure` in `wish` 8.6.16,
//! and `opt_specs` gives the spec of each option, so `options.parseValue`
//! checks a value as it checks a widget option.
//!
//! A menu with `-tearoff 1` has a `tearoff` entry at index 0. The other
//! entries keep their Tk index. The native menus of the platform get the
//! list without the tearoff entry, so the index of a native entry is the
//! Tk index minus the count of tearoff entries.
//!
//! The indicator of a check or radio entry is not stored. It is the value
//! of the variable of the entry, read when the menu shows. So a write of the
//! variable needs no trace.
//!
//! With native menus (`Platform.hasNativeMenus`), the core gives each menu
//! an id, sends the entries with `menuSet` before a post or a menu bar, and
//! handles the `menu` events and the handler calls of the backend. Without
//! them, `post` posts a drawn menu (`menudraw.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const varlink = @import("../varlink.zig");
const kinds = @import("../kinds.zig");
const event = @import("../base/event.zig");
const plat = @import("../platform/platform.zig");
const drawn = @import("menudraw.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const type_words = [_][]const u8{ "normal", "tearoff", "menubar" };

/// The options of `wish` 8.6.16 for `menu`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-activebackground", .db_name = "activeBackground", .db_class = "Foreground", .type = .color, .default = "#ececec" },
    .{ .name = "-activeborderwidth", .db_name = "activeBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1", .keep_text = true },
    .{ .name = "-activeforeground", .db_name = "activeForeground", .db_class = "Background", .type = .color, .default = "#000000" },
    .{ .name = "-activerelief", .db_name = "activeRelief", .db_class = "Relief", .type = .relief, .default = "raised", .tk9 = true },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1", .from_style = true, .style_prop = .border_width, .keep_text = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .default = "arrow", .allow_empty = true },
    .{ .name = "-disabledforeground", .db_name = "disabledForeground", .db_class = "DisabledForeground", .type = .color, .default = "#a3a3a3", .allow_empty = true },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkMenuFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-postcommand", .db_name = "postCommand", .db_class = "Command", .type = .script, .allow_empty = true },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "raised", .from_style = true },
    .{ .name = "-selectcolor", .db_name = "selectColor", .db_class = "Background", .type = .color, .default = "#000000" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    .{ .name = "-tearoff", .db_name = "tearOff", .db_class = "TearOff", .type = .boolean, .default = "1", .default9 = "0" },
    .{ .name = "-tearoffcommand", .db_name = "tearOffCommand", .db_class = "TearOffCommand", .type = .script, .allow_empty = true },
    .{ .name = "-title", .db_name = "title", .db_class = "Title", .type = .string, .allow_empty = true },
    .{ .name = "-type", .db_name = "type", .db_class = "Type", .type = .word, .default = "normal", .words = &type_words, .words9 = &.{ "menubar", "normal", "tearoff" } },
};

pub const Kind = enum { cascade, checkbutton, command, radiobutton, separator, tearoff };

/// The entry options of all types.
pub const Opt = enum { activebackground, activeforeground, accelerator, background, bitmap, columnbreak, command, compound, font, foreground, hidemargin, image, label, state, underline, indicatoron, offvalue, onvalue, selectcolor, selectimage, variable, value, menu };
const n_opts = @typeInfo(Opt).@"enum".field_names.len;

const state_words = [_][]const u8{ "active", "normal", "disabled" };
/// Tk 9 lists the states of an entry in the order of the alphabet.
const state_words9 = [_][]const u8{ "active", "disabled", "normal" };
const compound_words = [_][]const u8{ "bottom", "center", "left", "none", "right", "top" };

fn e(comptime name: []const u8, t: options.Type, default: []const u8) Spec {
    return .{ .name = name, .type = t, .default = default, .allow_empty = default.len == 0 };
}

/// The spec of each entry option, indexed by `Opt`.
const opt_specs = [n_opts]Spec{
    e("-activebackground", .color, ""),
    e("-activeforeground", .color, ""),
    e("-accelerator", .string, ""),
    e("-background", .color, ""),
    e("-bitmap", .bitmap, ""),
    e("-columnbreak", .boolean, "0"),
    e("-command", .script, ""),
    .{ .name = "-compound", .db_name = "compound", .db_class = "Compound", .type = .word, .default = "none", .words = &compound_words },
    e("-font", .font, ""),
    e("-foreground", .color, ""),
    e("-hidemargin", .boolean, "0"),
    e("-image", .image, ""),
    e("-label", .string, ""),
    .{ .name = "-state", .type = .word, .default = "normal", .words = &state_words, .words9 = &state_words9 },
    .{ .name = "-underline", .type = .int, .default = "-1", .default9 = "" },
    e("-indicatoron", .boolean, "1"),
    e("-offvalue", .string, "0"),
    e("-onvalue", .string, "1"),
    e("-selectcolor", .color, ""),
    e("-selectimage", .image, ""),
    e("-variable", .string, ""),
    e("-value", .string, ""),
    e("-menu", .string, ""),
};

const common = [_]Opt{ .activebackground, .activeforeground, .accelerator, .background, .bitmap, .columnbreak, .command, .compound, .font, .foreground, .hidemargin, .image, .label, .state, .underline };

fn kindOpts(k: Kind) []const Opt {
    return switch (k) {
        .command => &common,
        .cascade => &([_]Opt{.menu} ++ common),
        .checkbutton => &([_]Opt{ .indicatoron, .offvalue, .onvalue, .selectcolor, .selectimage, .variable } ++ common),
        .radiobutton => &([_]Opt{ .indicatoron, .selectcolor, .selectimage, .value, .variable } ++ common),
        .separator => &[_]Opt{.background},
        .tearoff => &[_]Opt{ .background, .state },
    };
}

/// The specs of the options of one type, in the order of `kindOpts`.
fn kindSpecs(comptime k: Kind) []const Spec {
    const list = comptime kindOpts(k);
    const out = comptime blk: {
        var a: [list.len]Spec = undefined;
        for (list, 0..) |o, i| a[i] = opt_specs[@backingInt(o)];
        break :blk a;
    };
    return &out;
}

fn specsOf(k: Kind) []const Spec {
    return switch (k) {
        inline else => |c| kindSpecs(c),
    };
}

/// The entry options whose value keeps its type. `-label` stays text: a
/// program of tkinter compares it with its own string.
const kept = [_]Opt{ .offvalue, .onvalue, .value };

pub const Entry = struct {
    kind: Kind,
    vals: [n_opts]?[]u8 = @splat(null),
    /// The kinds of `-offvalue`, `-onvalue`, and `-value`
    /// (`kinds.zig`): the variable gets an int for an int. Owned.
    val_kinds: [kept.len][]u8 = @splat(&.{}),
    /// The id of the entry in Tcl 9 mode, owned: given to `add` or
    /// `insert`, else e001, e002, and so on (MenuAddOrInsert of tkMenu.c
    /// at core-9-1-0). A tearoff entry has none.
    id: ?[]u8 = null,
    /// A `-command` that is a command value of ztcl (ztcl#2395), held
    /// while the entry keeps it: its text alone does not name the
    /// command (ztk#2247).
    held: ?Value = null,
    /// The key of the entry in its menu, or 0: a script can move or
    /// delete the entry, so code that ran a script finds it by its key.
    key: u32 = 0,

    /// The value of an option: the set value or the default. The radio
    /// entry has the variable `selectedButton` by default.
    pub fn get(en: *const Entry, o: Opt) []const u8 {
        if (en.vals[@backingInt(o)]) |v| return v;
        if (o == .variable and en.kind == .radiobutton) return "selectedButton";
        return opt_specs[@backingInt(o)].default;
    }

    fn has(en: *const Entry, o: Opt) bool {
        return std.mem.indexOfScalar(Opt, kindOpts(en.kind), o) != null;
    }

    /// The value of an option with the type that the script gave.
    fn value(en: *const Entry, it: *ztcl.Interp, o: Opt) ztcl.Error!Value {
        const text = try it.alloc().dupe(u8, en.get(o));
        if (std.mem.indexOfScalar(Opt, &kept, o)) |i| return kinds.restore(it, text, en.val_kinds[i]);
        return .{ .str = text };
    }

    /// `set` with the text of `v` and its type.
    fn setValue(en: *Entry, gpa: std.mem.Allocator, it: *ztcl.Interp, o: Opt, v: Value) !void {
        const i = std.mem.indexOfScalar(Opt, &kept, o).?;
        const word = try kinds.of(gpa, v);
        errdefer gpa.free(word);
        try en.set(gpa, o, try it.str(v));
        gpa.free(en.val_kinds[i]);
        en.val_kinds[i] = word;
    }

    fn set(en: *Entry, gpa: std.mem.Allocator, o: Opt, v: []const u8) !void {
        const copy = try gpa.dupe(u8, v);
        if (en.vals[@backingInt(o)]) |old| gpa.free(old);
        en.vals[@backingInt(o)] = copy;
    }

    fn free(en: *Entry, gpa: std.mem.Allocator) void {
        for (&en.vals) |*v| if (v.*) |x| {
            gpa.free(x);
            v.* = null;
        };
        for (&en.val_kinds) |*x| {
            gpa.free(x.*);
            x.* = &.{};
        }
        if (en.id) |x| gpa.free(x);
        en.id = null;
    }

    /// `free`, and the release of the held command.
    fn drop(en: *Entry, w: *Widget) void {
        if (en.held) |v| w.app.it.release(v);
        en.held = null;
        en.free(w.app.gpa);
    }

    /// True for an entry that `activate` and `invoke` accept.
    pub fn usable(en: *const Entry) bool {
        return en.kind != .separator and en.kind != .tearoff and !std.mem.eql(u8, en.get(.state), "disabled");
    }
};

pub const Data = struct {
    entries: std.ArrayListUnmanaged(Entry) = .empty,
    /// The active entry, or -1.
    active: i64 = -1,
    /// The id of the native menu, or 0.
    native_id: plat.MenuId = 0,
    /// The menu is posted as a popup.
    posted: bool = false,
    /// The point of the post, in the coordinates of the window of the toplevel.
    post_at: geom.Point = .{},
    /// The box of the menu on the screen at its last post, or no size when
    /// it was never posted (`winfo` gives it after the unpost, as Tk).
    last_box: geom.Rect = .{ .x = 0, .y = 0, .w = 1, .h = 1 },
    /// The entry with the open cascade, or -1.
    cascade: i64 = -1,
    /// The menu is the menu bar of a toplevel.
    is_bar: bool = false,
    /// The start of the open move of a drawn menu.
    open_us: i64 = 0,
    /// The move of the highlight of a drawn menu: its top at the start, and the start time, or 0.
    hl_from: i32 = 0,
    hl_us: i64 = 0,
    /// The path of the menu that this menu clones, or null.
    master: ?[]u8 = null,
    /// The paths of the clones of this menu.
    clones: std.ArrayListUnmanaged([]u8) = .empty,
    /// A clone that a toplevel made for its `-menu`.
    is_bar_clone: bool = false,
    /// A change of an option is going out to the linked menus.
    syncing: bool = false,
    /// The result of the last `-postcommand`.
    post_result: Value = Value.empty,
    /// The count of the ids that `add` and `insert` made.
    serial: u32 = 0,
    /// The key of the last entry that `addEntry` made.
    last_key: u32 = 0,
};

/// The index of the entry with the id `id`, or null.
fn idIndex(w: *Widget, id: []const u8) ?usize {
    for (data(w).entries.items, 0..) |en, i| if (en.id) |x| if (std.mem.eql(u8, x, id)) return i;
    return null;
}

/// The id for a new entry: the given one, or the next free eNNN of the
/// menu, with the serial in hex as Tk gives it.
fn newId(w: *Widget, it: *ztcl.Interp, others: []const *Widget) ztcl.Error![]const u8 {
    const d = data(w);
    while (true) {
        d.serial +%= 1;
        const id = try std.fmt.allocPrint(it.alloc(), "e{X:0>3}", .{d.serial});
        if (idIndex(w, id) != null) continue;
        for (others) |o| if (idIndex(o, id) != null) continue;
        return id;
    }
}

/// True while the entry with the key `key` is in the menu.
fn hasKey(w: *Widget, key: u32) bool {
    if (!w.live()) return false;
    for (data(w).entries.items) |en| if (en.key == key) return true;
    return false;
}

pub fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

pub const class: widget.Class = .{
    .command = "menu",
    .tk_class = "Menu",
    .no_toplevel_tag = true,
    .role = "menu",
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .created = created,
    .configured = configured,
    .subcommand = subcommand,
    .measure = measure,
    .bad_option_list = "activate, add, cget, clone, configure, delete, entrycget, entryconfigure, index, insert, invoke, post, postcascade, type, unpost, xposition, or yposition",
    .bad_option_list9 = "activate, add, cget, clone, configure, delete, entrycget, entryconfigure, id, index, insert, invoke, post, postcascade, type, unpost, xposition, or yposition",
};

/// The requested size of a menu is the size of the drawn menu, as in Tk,
/// where `winfo reqwidth` of a menu gives its width when it is posted.
fn measure(w: *Widget) geom.Size {
    w.app.ensureStyle(w);
    return drawn.size(w);
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn deinit(w: *Widget) void {
    const d = data(w);
    const gpa = w.app.gpa;
    for (d.entries.items) |*en| en.drop(w);
    d.entries.deinit(gpa);
    if (d.master) |m| gpa.free(m);
    for (d.clones.items) |c| gpa.free(c);
    d.clones.deinit(gpa);
    gpa.destroy(d);
    w.data = null;
}

fn teardown(w: *Widget) void {
    const app = w.app;
    const d = data(w);
    drawn.forget(w);
    releaseClone(w);
    // A clone leaves the list of its master.
    if (d.master) |m| if (app.find(m)) |mw| if (mw.class == &class) {
        const md = data(mw);
        for (md.clones.items, 0..) |c, i| if (std.mem.eql(u8, c, w.path)) {
            app.gpa.free(md.clones.orderedRemove(i));
            break;
        };
    };
    // A clone goes away with its master.
    var gone = d.clones;
    d.clones = .empty;
    defer {
        for (gone.items) |c| app.gpa.free(c);
        gone.deinit(app.gpa);
    }
    for (gone.items) |c| {
        if (app.find(c) == null) continue;
        _ = app.it.callWords(&.{ .{ .str = "destroy" }, .{ .str = c } }) catch {};
    }
    if (d.native_id != 0) {
        if (d.posted) app.platform.unpostMenu(d.native_id);
        app.platform.menuDrop(d.native_id);
        _ = app.menu_ids.remove(d.native_id);
        d.native_id = 0;
    }
}

fn tearoffWanted(w: *const Widget) bool {
    const t = options.get(w, "-tearoff").value;
    const ty = options.get(w, "-type").value;
    const bar = ty == .word and ty.word == 2;
    return t == .boolean and t.boolean and !bar;
}

fn hasTearoff(d: *const Data) bool {
    return d.entries.items.len > 0 and d.entries.items[0].kind == .tearoff;
}

/// Adds or removes the tearoff entry to match `-tearoff` and `-type`.
fn syncTearoff(w: *Widget) !void {
    const d = data(w);
    const want = tearoffWanted(w);
    if (want == hasTearoff(d)) return;
    if (want) {
        try d.entries.insert(w.app.gpa, 0, .{ .kind = .tearoff });
        if (d.active >= 0) d.active += 1;
    } else {
        var en = d.entries.orderedRemove(0);
        en.drop(w);
        if (d.active == 0) d.active = -1 else if (d.active > 0) d.active -= 1;
    }
}

fn created(w: *Widget) ztcl.Error!void {
    syncTearoff(w) catch return error.OutOfMemory;
    try adoptNew(w);
}

// ---- The clone tree ----
//
// As in wish, a toplevel with `-menu M` has a clone of M of the type
// menubar, `.#M` for `.` and `.t.#M` for `.t`, and each clone has a clone
// of the menu of each of its cascade entries, so a menubar has a tree of
// clones. A clone of the menu `.m.a` under the clone C is `C.#m#a`. The
// cascade entry of a clone names the clone; when that clone goes away,
// the entry names the menu of the master entry again.

/// The path of the clone of `name` under `parent`: the path of the
/// parent, a dot, and `name` with each dot changed to `#`.
fn cloneName(a: std.mem.Allocator, parent: []const u8, name: []const u8) ![]u8 {
    const base = if (std.mem.eql(u8, parent, ".")) "" else parent;
    const out = try std.fmt.allocPrint(a, "{s}.{s}", .{ base, name });
    for (out[base.len + 1 ..]) |*c| {
        if (c.* == '.') c.* = '#';
    }
    return out;
}

/// True when `path` is a window inside `parent`.
fn inside(path: []const u8, parent: []const u8) bool {
    const base = if (std.mem.eql(u8, parent, ".")) "" else parent;
    return path.len > base.len + 1 and std.mem.startsWith(u8, path, base) and path[base.len] == '.';
}

/// The path of the parent window of `path`.
fn parentPath(path: []const u8) []const u8 {
    const i = std.mem.lastIndexOfScalar(u8, path, '.') orelse return ".";
    return if (i == 0) "." else path[0..i];
}

/// True when the clone c, or a clone above it in the tree of clones, is
/// a clone of m.
fn loops(c: *Widget, m: *Widget) bool {
    var x: ?*Widget = c;
    while (x) |w| {
        if (w.class != &class) return false;
        if (w == m) return true;
        const master = data(w).master orelse return false;
        if (std.mem.eql(u8, master, m.path)) return true;
        x = w.app.find(parentPath(w.path));
    }
    return false;
}

/// Gives each cascade entry of the clone c a clone of its menu.
fn syncCascades(c: *Widget) ztcl.Error!void {
    if (data(c).master == null) return;
    const app = c.app;
    const a = app.it.alloc();
    var i: usize = 0;
    while (i < data(c).entries.items.len) : (i += 1) {
        const en = &data(c).entries.items[i];
        if (en.kind != .cascade) continue;
        const name = en.get(.menu);
        if (name.len == 0 or inside(name, c.path)) continue;
        const m = app.find(name) orelse continue;
        if (m.class != &class) continue;
        // A cascade to a menu that has a clone above c would clone
        // without end. Tk 9.1 refuses it; Tk 8.6 gets no clone.
        // The menu can also be a clone itself, of a menu above c: that one
        // gets no clone, and no error, as in Tk 9.1.
        const direct = loops(c, m);
        if (direct or loops(c, topOf(m))) {
            if (direct and app.it.tcl9()) return recursion(app.it, m.path);
            continue;
        }
        const cn = cloneName(a, c.path, name) catch return error.OutOfMemory;
        if (app.find(cn) == null) try clone(m, app.it, cn, "normal");
        data(c).entries.items[i].set(app.gpa, .menu, cn) catch return error.OutOfMemory;
    }
}

/// A new menu gets its clones: one under each clone with a cascade entry
/// that names it, and one for each toplevel with it as `-menu`.
fn adoptNew(w: *Widget) ztcl.Error!void {
    const app = w.app;
    const a = app.it.alloc();
    var clones: std.ArrayListUnmanaged(*Widget) = .empty;
    var tops: std.ArrayListUnmanaged(*Widget) = .empty;
    var iter = app.widgets.valueIterator();
    while (iter.next()) |pw| {
        const x = pw.*;
        if (x == w) continue;
        if (x.class == &class) {
            if (data(x).master == null) continue;
            for (data(x).entries.items) |*en| if (en.kind == .cascade and std.mem.eql(u8, en.get(.menu), w.path)) {
                try clones.append(a, x);
                break;
            };
        } else if (x.class.is_toplevel) {
            const o = options.maybe(x, "-menu") orelse continue;
            if (std.mem.eql(u8, o.text, w.path)) try tops.append(a, x);
        }
    }
    for (clones.items) |x| try syncCascades(x);
    for (tops.items) |t| try setBarClone(t, w.path);
}

/// Makes the menubar clone of the toplevel `top` for the menu `name`, and
/// destroys its other menubar clones. An empty name leaves none.
pub fn setBarClone(top: *Widget, name: []const u8) ztcl.Error!void {
    const app = top.app;
    const a = app.it.alloc();
    const want: ?[]u8 = if (name.len == 0) null else cloneName(a, top.path, name) catch return error.OutOfMemory;
    var old: std.ArrayListUnmanaged([]const u8) = .empty;
    var iter = app.widgets.valueIterator();
    while (iter.next()) |pw| {
        const x = pw.*;
        if (x.class != &class or data(x).master == null or !data(x).is_bar_clone) continue;
        if (!std.mem.eql(u8, parentPath(x.path), top.path)) continue;
        if (want != null and std.mem.eql(u8, x.path, want.?) and std.mem.eql(u8, data(x).master.?, name)) continue;
        try old.append(a, try a.dupe(u8, x.path));
    }
    for (old.items) |p| if (app.find(p) != null) {
        _ = try app.it.callWords(&.{ .{ .str = "destroy" }, .{ .str = p } });
    };
    const cn = want orelse return;
    if (app.find(cn) != null) return;
    const m = app.find(name) orelse return;
    if (m.class != &class or data(m).master != null) return;
    try clone(m, app.it, cn, "menubar");
    if (app.find(cn)) |c| data(c).is_bar_clone = true;
}

/// When the clone w goes away, a cascade entry of its parent clone that
/// names it names the menu of the master entry again.
fn releaseClone(w: *Widget) void {
    const app = w.app;
    if (data(w).master == null) return;
    const pw = app.find(parentPath(w.path)) orelse return;
    if (pw.class != &class or data(pw).master == null) return;
    const top = topOf(pw);
    for (data(pw).entries.items, 0..) |*en, k| {
        if (en.kind != .cascade or !std.mem.eql(u8, en.get(.menu), w.path)) continue;
        const mi = @as(i64, @intCast(k)) - tearCount(pw) + tearCount(top);
        const me = entryAt(top, mi) orelse continue;
        en.set(app.gpa, .menu, me.get(.menu)) catch {};
    }
}

fn configured(w: *Widget, changed_opts: []const usize) ztcl.Error!void {
    syncTearoff(w) catch return error.OutOfMemory;
    changed(w);
    try shareOptions(w, changed_opts);
}

/// The menus of the group of w, except w: the first master and all its clones.
/// Tk keeps one list of instances for a master (tkMenu.c: MenuAddOrInsert,
/// ConfigureMenuEntry, and DeleteMenuCloneEntries loop over it).
fn linked(w: *Widget) ztcl.Error![]const *Widget {
    const app = w.app;
    const a = app.it.alloc();
    var out: std.ArrayListUnmanaged(*Widget) = .empty;
    const top = topOf(w);
    if (top != w) try out.append(a, top);
    for (data(top).clones.items) |c| {
        const cw = app.find(c) orelse continue;
        if (cw != w and cw.class == &class) try out.append(a, cw);
    }
    return out.items;
}

/// The first master of a menu: the menu itself if it is no clone.
fn topOf(w: *Widget) *Widget {
    const m = data(w).master orelse return w;
    const mw = w.app.find(m) orelse return w;
    return if (mw.class == &class) mw else w;
}

/// The count of tearoff entries of a menu: 0 or 1.
fn tearCount(w: *Widget) i64 {
    return if (hasTearoff(data(w))) 1 else 0;
}

/// Copies the changed options to the other menus of the group, as `ConfigureMenu` does (tkMenu.c).
fn shareOptions(w: *Widget, changed_opts: []const usize) ztcl.Error!void {
    const d = data(w);
    if (d.syncing or changed_opts.len == 0) return;
    const app = w.app;
    const it = app.it;
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    for (changed_opts) |i| {
        const sp = specs[i];
        if (sp.type == .synonym or std.mem.eql(u8, sp.name, "-type")) continue;
        try words.append(a, .{ .str = sp.name });
        try words.append(a, .{ .str = try a.dupe(u8, w.opts[i].text) });
    }
    if (words.items.len == 0) return;
    // The whole group is syncing, so a nested `configure` does not fan out again.
    const targets = try linked(w);
    d.syncing = true;
    for (targets) |tw| data(tw).syncing = true;
    defer {
        d.syncing = false;
        for (targets) |tw| data(tw).syncing = false;
    }
    for (targets) |tw| {
        var call: std.ArrayListUnmanaged(Value) = .empty;
        try call.append(a, .{ .str = try a.dupe(u8, tw.path) });
        try call.append(a, .{ .str = "configure" });
        try call.appendSlice(a, words.items);
        // An error, also a limit error, goes to the caller, as in `ConfigureMenu`.
        _ = try it.callWords(call.items);
    }
}

/// Sends the entries again to the native menu after a change.
pub fn changed(w: *Widget) void {
    const d = data(w);
    if (d.native_id != 0) syncNative(w, 0) catch {};
    // A drawn bar: each toplevel lays out and paints again, because the row can change its height.
    if (d.is_bar and !w.app.platform.hasNativeMenuBar()) {
        const all: widget.Dirty = .{ .style = false, .measure = true, .layout = true, .paint = true };
        if (w.app.root) |r| r.invalidate(all);
        for (w.app.tops.items) |t| if (t.alive()) t.invalidate(all);
    }
}

// ---- Indexes ----

fn globMatch(pat: []const u8, s: []const u8) bool {
    if (pat.len == 0) return s.len == 0;
    switch (pat[0]) {
        '*' => {
            var i: usize = 0;
            while (i <= s.len) : (i += 1) if (globMatch(pat[1..], s[i..])) return true;
            return false;
        },
        '?' => return s.len > 0 and globMatch(pat[1..], s[1..]),
        '\\' => if (pat.len > 1) return s.len > 0 and s[0] == pat[1] and globMatch(pat[2..], s[1..]),
        else => {},
    }
    return s.len > 0 and s[0] == pat[0] and globMatch(pat[1..], s[1..]);
}

/// The number of an index. In wish 8.6 only a digit starts one, so ` 1`,
/// `+1`, and `-0` go on as label patterns.
fn parseNumber(it: *ztcl.Interp, text: []const u8) ?i64 {
    if (!it.tcl9() and (text.len == 0 or !std.ascii.isDigit(text[0]))) return null;
    return std.fmt.parseInt(i64, std.mem.trim(u8, text, " \t\n"), 0) catch null;
}

/// The number of an index, and at 9.1 the forms of `options.managedIndex9`
/// too, where `end` is `last`. A result below 0 is -1. Null for text that
/// goes on as a label pattern: at 9.1 also a space before `end`, a space
/// after a plain `end`, only spaces, and a result below 0 of text that
/// starts with a minus sign.
fn numberOf(it: *ztcl.Interp, text: []const u8, last: i64) ?i64 {
    if (!it.tcl9()) return parseNumber(it, text);
    const s = std.mem.trim(u8, text, " \t\n");
    if (s.len == 0) return null;
    if (std.mem.startsWith(u8, s, "end") and (text[0] != 'e' or s.len == 3)) return null;
    const v = parseNumber(it, text) orelse options.managedIndex9(text, last) orelse return null;
    if (v < 0) return if (text[0] == '-') null else -1;
    return v;
}

/// The index of an entry from its Tk form, or -1 for `none`. `end_ok`
/// lets a number past the end give the last entry, as `wish` does.
pub fn parseIndex(w: *Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!i64 {
    const d = data(w);
    const n: i64 = @intCast(d.entries.items.len);
    if (text.len == 0 or std.mem.eql(u8, text, "none")) return -1;
    if (std.mem.eql(u8, text, "active")) return d.active;
    if (std.mem.eql(u8, text, "end") or std.mem.eql(u8, text, "last")) return n - 1;
    if (text[0] == '@') {
        // `@y` or `@x,y`. Text that is no number goes on as a label pattern.
        const rest = text[1..];
        const ys = if (std.mem.indexOfScalar(u8, rest, ',')) |c| rest[c + 1 ..] else rest;
        if (std.fmt.parseInt(i32, ys, 0)) |y| return entryAtY(w, y) else |_| {}
    }
    if (numberOf(it, text, n - 1)) |i| return @min(i, n - 1);
    if (it.tcl9()) if (idIndex(w, text)) |i| return @intCast(i);
    for (d.entries.items, 0..) |*en, i| {
        if (!en.has(.label)) continue;
        if (globMatch(text, en.get(.label))) return @intCast(i);
    }
    return it.failCode("TK MENU INDEX", "bad menu entry index \"{s}\"", .{text});
}

/// True when an entry of the menu `w` has the image `name` as `-image` or
/// `-selectimage`.
pub fn usesImage(w: *Widget, name: []const u8) bool {
    if (w.class != &class or w.data == null) return false;
    for (data(w).entries.items) |*en| {
        if (std.mem.eql(u8, en.get(.image), name) or std.mem.eql(u8, en.get(.selectimage), name)) return true;
    }
    return false;
}

/// The place of a new entry from the index of `insert`. A number past the
/// end is the place after the last entry. No entry is an error, with a text
/// of its own in Tk 8.6.
fn insertPlace(w: *Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!usize {
    const n: i64 = @intCast(data(w).entries.items.len);
    if (std.mem.eql(u8, text, "end") or std.mem.eql(u8, text, "last")) return @intCast(n);
    // At 9.1 the `end` of end-1 is the place after the last entry too.
    if (numberOf(it, text, n)) |i| if (i >= 0) return @intCast(@min(i, n));
    const i = try parseIndex(w, it, text);
    if (i >= 0) return @intCast(i);
    if (it.tcl9()) return it.failCode("TK MENU INDEX", "bad menu entry index \"{s}\"", .{text});
    return it.failCode("TK MENU INDEX", "bad index \"{s}\"", .{text});
}

fn entryAt(w: *Widget, i: i64) ?*Entry {
    const d = data(w);
    if (i < 0 or i >= d.entries.items.len) return null;
    return &d.entries.items[@intCast(i)];
}

// ---- Layout ----

/// The heights of the rows: the line of the font and the padding of the
/// part `::item`, a separator, and a tearoff entry.
pub const Metrics = struct { pad: i32, row: i32, sep: i32, tear: i32 };

pub fn metrics(w: *Widget) Metrics {
    const app = w.app;
    app.ensureStyle(w);
    const box = paint.insets(&w.style);
    const item = app.styles.compute(w, "item", &w.style, app.env);
    const ins = paint.insets(&item);
    return .{ .pad = box.top, .row = paint.lineHeight(app, item.font) + ins.vertical(), .sep = 9, .tear = 8 };
}

pub fn rowHeight(m: Metrics, k: Kind) i32 {
    return switch (k) {
        .separator => m.sep,
        .tearoff => m.tear,
        else => m.row,
    };
}

/// The top of an entry in the coordinates of the menu.
pub fn yOf(w: *Widget, index: i64) i32 {
    const m = metrics(w);
    var y = m.pad;
    for (data(w).entries.items, 0..) |en, i| {
        if (i == index) break;
        y += rowHeight(m, en.kind);
    }
    return y;
}

pub fn entryAtY(w: *Widget, y: i32) i64 {
    const m = metrics(w);
    var top = m.pad;
    if (y < top) return -1;
    for (data(w).entries.items, 0..) |en, i| {
        const h = rowHeight(m, en.kind);
        if (y < top + h) return @intCast(i);
        top += h;
    }
    return -1;
}

// ---- Entries ----

fn kindOf(it: *ztcl.Interp, text: []const u8) ztcl.Error!Kind {
    // A unique prefix names a type, as in Tk: `add sep` adds a separator.
    var pick: ?Kind = null;
    var count: usize = 0;
    inline for (.{ "cascade", "checkbutton", "command", "radiobutton", "separator" }) |name| {
        if (std.mem.eql(u8, text, name)) return @field(Kind, name);
        if (text.len > 0 and std.mem.startsWith(u8, name, text)) {
            pick = @field(Kind, name);
            count += 1;
        }
    }
    if (count == 1) return pick.?;
    if (count > 1 or text.len == 0) return options.failCode(it, "TCL LOOKUP INDEX {menu entry type}", text, "ambiguous menu entry type \"{s}\": must be cascade, checkbutton, command, radiobutton, or separator", .{text});
    return options.failCode(it, "TCL LOOKUP INDEX {menu entry type}", text, "bad menu entry type \"{s}\": must be cascade, checkbutton, command, radiobutton, or separator", .{text});
}

/// The error of Tk 9.1 for a cascade that leads back to its own menu.
fn recursion(it: *ztcl.Interp, path: []const u8) ztcl.Error {
    return it.failCode("TK MENU RECURSION", "cannot add recursive cascade menu \"{s}\"", .{path});
}

/// True when the menu `path` is the menu `w`, or has a chain of cascades to
/// it. A clone counts as its master. The walk visits each menu one time.
fn leadsTo(w: *Widget, path: []const u8) ztcl.Error!bool {
    const app = w.app;
    const a = app.it.alloc();
    const goal = topOf(w);
    var seen: std.ArrayListUnmanaged(*Widget) = .empty;
    const first = app.find(path) orelse return false;
    if (first.class != &class) return false;
    try seen.append(a, topOf(first));
    var k: usize = 0;
    while (k < seen.items.len) : (k += 1) {
        const m = seen.items[k];
        if (m == goal) return true;
        for (data(m).entries.items) |*en| {
            if (en.kind != .cascade) continue;
            const sub = app.find(en.get(.menu)) orelse continue;
            if (sub.class != &class) continue;
            const top = topOf(sub);
            if (std.mem.indexOfScalar(*Widget, seen.items, top) == null) try seen.append(a, top);
        }
    }
    return false;
}

/// Checks option-value pairs, and then sets them on an entry. A bad pair
/// gives an error before any change, so the entry stays as it was.
fn configureEntry(w: *Widget, it: *ztcl.Interp, en: *Entry, index: i64, pairs: []const Value) ztcl.Error!void {
    const gpa = w.app.gpa;
    const sp = specsOf(en.kind);
    const list = kindOpts(en.kind);
    if (pairs.len % 2 != 0) {
        _ = try options.find(it, sp, try it.str(pairs[pairs.len - 1]));
        return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(pairs[pairs.len - 1])});
    }
    const Set = struct { o: Opt, norm: []const u8 };
    const sets = try it.alloc().alloc(Set, pairs.len / 2);
    for (sets, 0..) |*x, n| {
        const i = try options.find(it, sp, try it.str(pairs[2 * n]));
        const text = try it.str(pairs[2 * n + 1]);
        var norm: []const u8 = text;
        _ = try options.parseValue(w, it, sp[i], text, &norm);
        x.* = .{ .o = list[i], .norm = norm };
        if (it.tcl9() and x.o == .menu and try leadsTo(w, norm)) return recursion(it, norm);
    }
    for (sets, 0..) |x, n| {
        const o = x.o;
        const norm = x.norm;
        if (o == .state) {
            const d = data(w);
            if (std.mem.eql(u8, norm, "active")) {
                if (en.kind != .separator and en.kind != .tearoff) d.active = index;
                en.set(gpa, o, "normal") catch return error.OutOfMemory;
                continue;
            }
            if (d.active == index) d.active = -1;
        }
        if (std.mem.indexOfScalar(Opt, &kept, o) != null) {
            en.setValue(gpa, it, o, pairs[2 * n + 1]) catch return error.OutOfMemory;
            continue;
        }
        en.set(gpa, o, norm) catch return error.OutOfMemory;
        if (o == .command) {
            const v = pairs[2 * n + 1];
            const held: ?Value = if (it.holdsCommandValue(v)) v else null;
            if (held) |y| try it.hold(y);
            if (en.held) |y| it.release(y);
            en.held = held;
        }
    }
}

/// Adds one entry to this menu only. The caller runs it for each instance, as
/// `MenuAddOrInsert` does (tkMenu.c). In Tcl 9 mode the entry gets the id
/// `id`, or with null a new id, which then is in `id`. The entry has its id
/// before it goes in the menu. `initVariables` runs when each instance has
/// its entry.
fn addEntry(w: *Widget, it: *ztcl.Interp, at: usize, kind: Kind, pairs: []const Value, id: *?[]const u8) ztcl.Error!Added {
    const gpa = w.app.gpa;
    var en: Entry = .{ .kind = kind };
    errdefer en.drop(w);
    try configureEntry(w, it, &en, -1, pairs);
    // A check entry without a variable uses its label, and a radio entry without a value uses its label.
    if (kind == .checkbutton and en.vals[@backingInt(Opt.variable)] == null) en.set(gpa, .variable, en.get(.label)) catch return error.OutOfMemory;
    if (kind == .radiobutton and en.vals[@backingInt(Opt.value)] == null) en.setValue(gpa, it, .value, try en.value(it, .label)) catch return error.OutOfMemory;
    const d = data(w);
    if (it.tcl9()) {
        if (id.* == null) id.* = try newId(w, it, try linked(w));
        en.id = gpa.dupe(u8, id.*.?) catch return error.OutOfMemory;
    }
    d.last_key +%= 1;
    en.key = d.last_key;
    d.entries.insert(gpa, at, en) catch return error.OutOfMemory;
    // A new entry at the place of the active one leaves no active entry, as
    // in wish. An active entry after the new one stays active.
    if (d.active == @as(i64, @intCast(at))) d.active = -1 else if (d.active > @as(i64, @intCast(at))) d.active += 1;
    if (d.cascade >= @as(i64, @intCast(at))) d.cascade += 1;
    return .{ .menu = w, .key = en.key };
}

/// A new entry: its menu and its key there.
const Added = struct { menu: *Widget, key: u32 };

/// A new or changed check entry sets an unset variable to its off value,
/// and a radio entry sets it to the empty text. `added` has the entry of
/// each instance of the menu. This runs last, because a trace
/// of the variable can delete the entry or destroy a menu. A read trace
/// that deletes the entry leaves the variable, as in Tk.
fn initVariables(it: *ztcl.Interp, added: []const Added) ztcl.Error!void {
    const en = for (data(added[0].menu).entries.items) |*x| {
        if (x.key == added[0].key) break x;
    } else return;
    if (en.kind != .checkbutton and en.kind != .radiobutton) return;
    const name = try it.alloc().dupe(u8, en.get(.variable));
    const off = if (en.kind == .radiobutton) Value.empty else try en.value(it, .offvalue);
    for (added) |x| {
        if (!hasKey(x.menu, x.key) or varlink.read(x.menu, name) != null) continue;
        if (!hasKey(x.menu, x.key)) continue;
        // As in Tk, an error of a trace does not end the subcommand.
        varlink.writeValue(x.menu, name, off) catch |err| if (err != error.TclError) return err;
    }
}

fn entryInfo(it: *ztcl.Interp, en: *const Entry, i: usize) ztcl.Error!Value {
    const a = it.alloc();
    const sp = specsOf(en.kind)[i];
    const o = kindOpts(en.kind)[i];
    const cur: Value = if (std.mem.indexOfScalar(Opt, &kept, o) != null)
        try en.value(it, o)
    else
        .{ .str = try a.dupe(u8, shown(it, en, o, -1, -2)) };
    return ztcl.value.newList(a, &.{ .{ .str = sp.name }, .{ .str = sp.db_name }, .{ .str = sp.db_class }, .{ .str = options.defaultOf(sp, it) }, cur });
}

/// The text of an option for `entrycget`: `-state` is `active` for the active entry.
fn shown(it: *const ztcl.Interp, en: *const Entry, o: Opt, index: i64, active: i64) []const u8 {
    if (o == .state and index == active and std.mem.eql(u8, en.get(.state), "normal")) return "active";
    if (o == .underline and en.vals[@backingInt(o)] == null) return options.defaultOf(opt_specs[@backingInt(o)], it);
    return en.get(o);
}

/// Runs a script at the global level and gives its result.
fn evalGlobal(app: *App, script: []const u8) ztcl.Error!Value {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.eval(try it.alloc().dupe(u8, script));
}

/// Runs a held command value at the global level and gives its result.
fn evalHeld(app: *App, v: Value) ztcl.Error!Value {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.evalScript(try it.heldScript(v));
}

/// `invoke`: sets the variable of a check or radio entry, then runs
/// `-command`. The entry gives its values before the write, as in Tk: a
/// trace of the variable can change the entry or delete it.
pub fn invoke(w: *Widget, index: i64) ztcl.Error!Value {
    const app = w.app;
    const en = entryAt(w, index) orelse return Value.empty;
    if (!en.usable()) return Value.empty;
    const it = app.it;
    const a = it.alloc();
    const cmd = try a.dupe(u8, en.get(.command));
    const held = en.held;
    if (held) |v| try it.hold(v);
    defer if (held) |v| it.release(v);
    switch (en.kind) {
        .checkbutton => {
            const next = try en.value(it, if (selected(w, en)) .offvalue else .onvalue);
            try varlink.writeValue(w, try a.dupe(u8, en.get(.variable)), next);
        },
        .radiobutton => {
            try varlink.writeValue(w, try a.dupe(u8, en.get(.variable)), try en.value(it, .value));
        },
        else => {},
    }
    // As in Tk, a menu with no entry left runs no command.
    if (!w.live() or data(w).entries.items.len == 0 or cmd.len == 0) return Value.empty;
    if (held) |v| return evalHeld(app, v);
    return evalGlobal(app, cmd);
}

/// True when the indicator of a check or radio entry is on. The paint
/// calls it for each entry, so it runs no read trace, as in Tk.
pub fn selected(w: *Widget, en: *const Entry) bool {
    const want = switch (en.kind) {
        .checkbutton => en.get(.onvalue),
        .radiobutton => en.get(.value),
        else => return false,
    };
    const cur = varlink.readQuiet(w, en.get(.variable)) orelse return false;
    return std.mem.eql(u8, cur, want);
}

/// Sets the active entry. An entry that `activate` does not accept gives none.
pub fn activate(w: *Widget, index: i64) void {
    const d = data(w);
    const en = entryAt(w, index);
    const before = d.active;
    d.active = if (en != null and en.?.usable()) index else -1;
    if (d.posted and d.active >= 0 and d.active != before) drawn.tellFocus(w);
    if (d.posted and w.alive()) w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// Runs `-postcommand`. An error goes to the background error handler.
pub fn runPostCommand(w: *Widget) ztcl.Error!void {
    const slot = options.get(w, "-postcommand");
    const cmd = slot.text;
    data(w).post_result = Value.empty;
    if (cmd.len == 0) return;
    if (slot.held) |v| {
        w.app.callbackWith(v, "");
        return;
    }
    data(w).post_result = try evalGlobal(w.app, cmd);
}

fn subWindow(w: *Widget) ?*plat.Window {
    return w.app.winOf(w.toplevel());
}

/// Posts the menu at a point of the window of its toplevel.
pub fn post(w: *Widget, at: geom.Point, entry: i64) ztcl.Error!void {
    // A posted menu has a window, native or drawn (#1105).
    w.has_window = true;
    try runPostCommand(w);
    if (!w.alive()) return;
    const app = w.app;
    const d = data(w);
    d.posted = true;
    d.post_at = at;
    if (app.platform.hasNativeMenus()) {
        try syncNative(w, 0);
        const win = subWindow(w) orelse return;
        const native: i32 = if (entry < 0) -1 else @intCast(entry - @intFromBool(hasTearoff(d)));
        app.platform.postMenu(win, d.native_id, at, native);
        return;
    }
    if (entry >= 0) d.post_at.y -= yOf(w, entry);
    drawn.post(w);
}

pub fn unpost(w: *Widget) void {
    const app = w.app;
    const d = data(w);
    if (!app.platform.hasNativeMenus()) return drawn.unpost(w);
    if (d.native_id != 0 and d.posted) app.platform.unpostMenu(d.native_id);
    d.posted = false;
    d.active = -1;
    d.cascade = -1;
    if (w.alive()) w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

// ---- Native menus ----

/// The id of the native menu of a widget. It makes the id on the first call.
fn nativeId(w: *Widget) !plat.MenuId {
    const app = w.app;
    const d = data(w);
    if (d.native_id != 0) return d.native_id;
    if (app.menu_next == 0) app.menu_next = 1;
    d.native_id = app.menu_next;
    app.menu_next +%= 1;
    try app.menu_ids.put(app.gpa, d.native_id, w);
    return d.native_id;
}

/// The native menu of a menu widget for a use other than a bar or a
/// cascade, such as the menu of a tray: the entries go to the backend,
/// and the id comes back. Null for a widget of another class or a
/// backend with no `Platform.sendsMenus`.
pub fn nativeMenuOf(w: *Widget) ?plat.MenuId {
    if (w.class != &class or !w.app.platform.sendsMenus()) return null;
    syncNative(w, 0) catch return null;
    return data(w).native_id;
}

/// The role of a cascade menu in a menu bar, from its name as Tk on macOS has it.
fn roleOf(bar: *Widget, sub: *Widget) plat.Menu.Role {
    if (!data(bar).is_bar or sub.parent != bar) return .none;
    const name = sub.path[std.mem.lastIndexOfScalar(u8, sub.path, '.').? + 1 ..];
    if (std.mem.eql(u8, name, "apple")) return .app;
    if (std.mem.eql(u8, name, "help")) return .help;
    if (std.mem.eql(u8, name, "window")) return .window;
    return .none;
}

/// Sends the entries of a menu and of its cascades to the backend.
pub fn syncNative(w: *Widget, depth: u8) ztcl.Error!void {
    return syncAs(w, depth, "", .none);
}

fn syncAs(w: *Widget, depth: u8, title: []const u8, role: plat.Menu.Role) ztcl.Error!void {
    const app = w.app;
    if (!app.platform.sendsMenus() or depth > 16) return;
    const id = nativeId(w) catch return error.OutOfMemory;
    const d = data(w);
    const a = app.it.alloc();
    var list: std.ArrayListUnmanaged(plat.MenuEntry) = .empty;
    for (d.entries.items) |*en| {
        if (en.kind == .tearoff) continue;
        var me: plat.MenuEntry = .{
            .kind = switch (en.kind) {
                .cascade => .cascade,
                .checkbutton => .checkbutton,
                .radiobutton => .radiobutton,
                .separator => .separator,
                else => .command,
            },
        };
        if (en.kind != .separator) {
            me.label = en.get(.label);
            me.accelerator = en.get(.accelerator);
            me.underline = std.fmt.parseInt(i32, en.get(.underline), 0) catch -1;
            me.enabled = !std.mem.eql(u8, en.get(.state), "disabled");
            me.selected = selected(w, en);
            me.column_break = options.parseBool(en.get(.columnbreak)) orelse false;
        }
        if (en.kind == .cascade) if (app.find(en.get(.menu))) |sub| if (sub.class == &class and sub != w) {
            try syncAs(sub, depth + 1, en.get(.label), roleOf(w, sub));
            me.submenu = data(sub).native_id;
        };
        list.append(a, me) catch return error.OutOfMemory;
    }
    app.platform.menuSet(&.{ .id = id, .title = title, .role = role, .entries = list.items });
}

/// The menu of a native id, or null.
fn byId(app: *App, id: plat.MenuId) ?*Widget {
    const w = app.menu_ids.get(id) orelse return null;
    if (!w.alive()) return null;
    return w;
}

/// The Tk index of a native entry index.
fn tkIndex(w: *Widget, entry: i32) i64 {
    if (entry < 0) return -1;
    return @as(i64, entry) + @intFromBool(hasTearoff(data(w)));
}

/// Handles a `menu` event of the backend.
pub fn handleEvent(app: *App, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
    const w = byId(app, id) orelse return;
    const i = tkIndex(w, entry);
    switch (action) {
        .invoke => {
            _ = invoke(w, i) catch |err| app.backgroundError(err);
            // Without native menus, this is the menu of a tray. Its host
            // shows the entries of the last `menuSet`, so send the new
            // indicators of the check and radio entries.
            if (w.alive() and !app.platform.hasNativeMenus()) syncNative(w, 0) catch {};
        },
        .select => {
            activate(w, i);
            selectEvent(w);
        },
        .opening => {
            runPostCommand(w) catch |err| app.backgroundError(err);
            if (w.alive()) syncNative(w, 0) catch {};
        },
        .closed => {
            const d = data(w);
            d.posted = false;
            d.active = -1;
        },
    }
}

/// Sends `<<MenuSelect>>` to the menu, as Tk does from its C code: to
/// the bindings, also of a menu that was never posted, where `event
/// generate` drops an event (#1105).
pub fn selectEvent(w: *Widget) void {
    w.app.virtualEvent(w, "MenuSelect");
}

fn handlerCall(ctx: ?*anyopaque, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    app.enter();
    defer app.leave();
    handleEvent(app, id, entry, action);
}

/// Sets the native menu bar of a toplevel from its `-menu`. An empty name removes it.
pub fn setBar(top: *Widget, name: []const u8) ztcl.Error!void {
    const app = top.app;
    if (!app.platform.hasNativeMenuBar()) return;
    const win = app.winOf(top) orelse return;
    const m = app.find(name) orelse {
        app.platform.setMenuBar(win, 0);
        return;
    };
    if (m.class != &class) return;
    data(m).is_bar = true;
    try syncNative(m, 0);
    app.platform.setMenuBar(win, data(m).native_id);
}

// ---- Subcommands ----

fn wrong(it: *ztcl.Interp, w: *Widget, comptime rest: []const u8) ztcl.Error {
    return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} " ++ rest ++ "\"", .{w.path});
}

/// Deletes the entries first to last of this menu only. The caller runs it for
/// each instance, as `DeleteMenuCloneEntries` does (tkMenu.c).
fn deleteRange(w: *Widget, first: i64, last: i64) void {
    const d = data(w);
    // The open submenu of a deleted entry closes, and the entry of another
    // one can move.
    if (d.cascade >= first and d.cascade <= last) {
        drawn.postCascade(w, -1) catch {};
        d.cascade = -1;
    } else if (d.cascade > last) d.cascade -= last - first + 1;
    var k = last;
    while (k >= first) : (k -= 1) {
        var en = d.entries.orderedRemove(@intCast(k));
        en.drop(w);
    }
    const n = last - first + 1;
    if (d.active >= first and d.active <= last) d.active = -1 else if (d.active > last) d.active -= n;
    changed(w);
}

/// The id word of `add` and `insert` in Tcl 9 mode: a word before the
/// option pairs, when their count is odd. Gives the id or null, and the
/// pairs.
fn entryId(w: *Widget, it: *ztcl.Interp, rest: []const Value) ztcl.Error!struct { ?[]const u8, []const Value } {
    if (!it.tcl9() or rest.len % 2 == 0) return .{ null, rest };
    const id = try it.str(rest[0]);
    if (idIndex(w, id) != null) return it.fail("entry \"{s}\" already exists", .{id});
    return .{ id, rest[1..] };
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = data(w);
    const eq = std.mem.eql;
    if (eq(u8, sub, "add")) {
        if (argv.len < 3) return wrong(it, w, "add type ?-option value ...?");
        const kind = try kindOf(it, try it.str(argv[2]));
        var id, const rest = try entryId(w, it, argv[3..]);
        var added: std.ArrayList(Added) = .empty;
        try added.append(it.alloc(), try addEntry(w, it, d.entries.items.len, kind, rest, &id));
        changed(w);
        const others = try linked(w);
        for (others) |o| {
            try added.append(it.alloc(), try addEntry(o, it, data(o).entries.items.len, kind, rest, &id));
            changed(o);
        }
        try syncGroup(w, others);
        try initVariables(it, added.items);
        return if (id) |x| .{ .str = x } else Value.empty;
    }
    if (eq(u8, sub, "insert")) {
        if (argv.len < 4) return wrong(it, w, "insert index type ?-option value ...?");
        var at: i64 = @intCast(try insertPlace(w, it, try it.str(argv[2])));
        if (hasTearoff(d) and at == 0) at = 1;
        const kind = try kindOf(it, try it.str(argv[3]));
        var id, const rest = try entryId(w, it, argv[4..]);
        const at_w: usize = @intCast(@min(at, @as(i64, @intCast(d.entries.items.len))));
        var added: std.ArrayList(Added) = .empty;
        try added.append(it.alloc(), try addEntry(w, it, at_w, kind, rest, &id));
        changed(w);
        const others = try linked(w);
        for (others) |o| {
            const od = data(o);
            const at_o = @max(0, at - tearCount(w) + tearCount(o));
            const at_ou: usize = @intCast(@min(at_o, @as(i64, @intCast(od.entries.items.len))));
            try added.append(it.alloc(), try addEntry(o, it, at_ou, kind, rest, &id));
            changed(o);
        }
        try syncGroup(w, others);
        try initVariables(it, added.items);
        return if (id) |x| .{ .str = x } else Value.empty;
    }
    if (eq(u8, sub, "id") and it.tcl9()) {
        if (argv.len != 3) return wrong(it, w, "id index");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        const en = entryAt(w, i) orelse return Value.empty;
        return if (en.id) |x| .{ .str = try it.alloc().dupe(u8, x) } else Value.empty;
    }
    if (eq(u8, sub, "delete")) {
        if (argv.len < 3 or argv.len > 4) return wrong(it, w, "delete first ?last?");
        // A number past the end deletes no entry, as in `wish`.
        const n_entries: i64 = @intCast(d.entries.items.len);
        const first_text = try it.str(argv[2]);
        if (parseNumber(it, first_text)) |v| if (v >= n_entries) return Value.empty;
        var first = try parseIndex(w, it, first_text);
        const last = if (argv.len == 4) try parseIndex(w, it, try it.str(argv[3])) else first;
        if (first < 0 or last < 0) return Value.empty;
        // The tearoff entry stays, as in `wish`.
        if (first == 0 and hasTearoff(d)) first = 1;
        if (last < first) return Value.empty;
        // The clones of the cascade menus of the deleted entries go too.
        var gone: std.ArrayListUnmanaged([]const u8) = .empty;
        try cascadeClones(w, first, last, &gone);
        deleteRange(w, first, last);
        for (try linked(w)) |o| {
            const shift = tearCount(o) - tearCount(w);
            const f = @max(first + shift, tearCount(o));
            const l = @min(last + shift, @as(i64, @intCast(data(o).entries.items.len)) - 1);
            if (l < f) continue;
            try cascadeClones(o, f, l, &gone);
            deleteRange(o, f, l);
        }
        for (gone.items) |p| if (w.app.find(p) != null) {
            _ = try it.callWords(&.{ .{ .str = "destroy" }, .{ .str = p } });
        };
        return Value.empty;
    }
    if (eq(u8, sub, "index")) {
        if (argv.len != 3) return wrong(it, w, "index string");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        // Tk 9 gives the empty string for no entry.
        return if (i < 0) (if (it.tcl9()) Value.empty else .{ .str = "none" }) else .{ .int = i };
    }
    if (eq(u8, sub, "type")) {
        if (argv.len != 3) return wrong(it, w, "type index");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        const en = entryAt(w, i) orelse return Value.empty;
        return .{ .str = @tagName(en.kind) };
    }
    if (eq(u8, sub, "entrycget")) {
        if (argv.len != 4) return wrong(it, w, "entrycget index option");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        const en = entryAt(w, i) orelse return Value.empty;
        const k = try options.find(it, specsOf(en.kind), try it.str(argv[3]));
        if (kindOpts(en.kind)[k] == .command) if (en.held) |v| return v;
        const o = kindOpts(en.kind)[k];
        if (std.mem.indexOfScalar(Opt, &kept, o) != null) return try en.value(it, o);
        return .{ .str = try it.alloc().dupe(u8, shown(it, en, o, i, d.active)) };
    }
    if (eq(u8, sub, "entryconfigure")) {
        if (argv.len < 3) return wrong(it, w, "entryconfigure index ?-option value ...?");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        const en = entryAt(w, i) orelse return Value.empty;
        if (argv.len == 3) {
            const a = it.alloc();
            const list = kindOpts(en.kind);
            const items = try a.alloc(Value, list.len);
            for (items, 0..) |*v, k| v.* = try entryInfo(it, en, k);
            return try ztcl.value.newList(a, items);
        }
        if (argv.len == 4) {
            const k = try options.find(it, specsOf(en.kind), try it.str(argv[3]));
            return try entryInfo(it, en, k);
        }
        try configureEntry(w, it, en, i, argv[3..]);
        var links: std.ArrayList(Added) = .empty;
        try links.append(it.alloc(), .{ .menu = w, .key = en.key });
        changed(w);
        const others = try linked(w);
        for (others) |o| {
            const io = i - tearCount(w) + tearCount(o);
            const eo = entryAt(o, io) orelse continue;
            // A clone entry that gets a new menu drops the clone of the old one.
            const before = try it.alloc().dupe(u8, eo.get(.menu));
            try configureEntry(o, it, eo, io, argv[3..]);
            try links.append(it.alloc(), .{ .menu = o, .key = eo.key });
            changed(o);
            const now = (entryAt(o, io) orelse continue).get(.menu);
            if (!std.mem.eql(u8, before, now) and inside(before, o.path) and w.app.find(before) != null)
                _ = try it.callWords(&.{ .{ .str = "destroy" }, .{ .str = before } });
        }
        try syncGroup(w, others);
        if (w.alive()) try initVariables(it, links.items);
        return Value.empty;
    }
    if (eq(u8, sub, "activate")) {
        if (argv.len != 3) return wrong(it, w, "activate index");
        activate(w, try parseIndex(w, it, try it.str(argv[2])));
        return Value.empty;
    }
    if (eq(u8, sub, "invoke")) {
        if (argv.len != 3) return wrong(it, w, "invoke index");
        return try invoke(w, try parseIndex(w, it, try it.str(argv[2])));
    }
    if (eq(u8, sub, "post")) {
        if (argv.len != 4 and argv.len != 5) return wrong(it, w, "post x y ?index?");
        if (options.get(w, "-type").value == .word and options.get(w, "-type").value.word == 2)
            return it.fail("a menubar menu cannot be posted", .{});
        // A root place of the screen, to the window of the toplevel.
        const off = @import("../wm.zig").rootOffset(w.app, w);
        const x = try it.int(argv[2]) - off.x;
        const y = try it.int(argv[3]) - off.y;
        const entry = if (argv.len == 5) try parseIndex(w, it, try it.str(argv[4])) else -1;
        const clamp = struct {
            fn f(v: i64) i32 {
                return @intCast(std.math.clamp(v, -1 << 24, 1 << 24));
            }
        }.f;
        try post(w, .{ .x = clamp(x), .y = clamp(y) }, entry);
        return if (w.alive()) data(w).post_result else Value.empty;
    }
    if (eq(u8, sub, "unpost")) {
        if (argv.len != 2) return wrong(it, w, "unpost");
        unpost(w);
        return Value.empty;
    }
    if (eq(u8, sub, "postcascade")) {
        if (argv.len != 3) return wrong(it, w, "postcascade index");
        const i = try parseIndex(w, it, try it.str(argv[2]));
        if (!w.app.platform.hasNativeMenus()) {
            try drawn.postCascade(w, i);
            return Value.empty;
        }
        const en = entryAt(w, i);
        d.cascade = if (d.posted and en != null and en.?.kind == .cascade and en.?.usable()) i else -1;
        return Value.empty;
    }
    if (eq(u8, sub, "xposition")) {
        if (argv.len != 3) return wrong(it, w, "xposition index");
        // As yposition: a menu with no entry, or the index `none`, gives 0.
        const i = @min(try parseIndex(w, it, try it.str(argv[2])), @as(i64, @intCast(data(w).entries.items.len)) - 1);
        if (i < 0) return .{ .int = 0 };
        return .{ .int = metrics(w).pad };
    }
    if (eq(u8, sub, "yposition")) {
        if (argv.len != 3) return wrong(it, w, "yposition index");
        // An index past the end is the last entry, and a menu with no
        // entry has 0, as in MenuDoYPosition of Tk.
        const i = @min(try parseIndex(w, it, try it.str(argv[2])), @as(i64, @intCast(data(w).entries.items.len)) - 1);
        if (i < 0) return .{ .int = 0 };
        return .{ .int = yOf(w, i) };
    }
    if (eq(u8, sub, "clone")) {
        if (argv.len < 3 or argv.len > 4) return wrong(it, w, "clone newMenuName ?menuType?");
        try clone(w, it, try it.str(argv[2]), if (argv.len == 4) try it.str(argv[3]) else null);
        return Value.empty;
    }
    return null;
}

/// Adds the clone menus that the cascade entries first to last of the
/// clone w name.
fn cascadeClones(w: *Widget, first: i64, last: i64, out: *std.ArrayListUnmanaged([]const u8)) ztcl.Error!void {
    if (data(w).master == null) return;
    const a = w.app.it.alloc();
    const items = data(w).entries.items;
    var k = first;
    while (k <= last and k < items.len) : (k += 1) {
        const en = &items[@intCast(k)];
        if (en.kind == .cascade and inside(en.get(.menu), w.path)) try out.append(a, try a.dupe(u8, en.get(.menu)));
    }
}

/// Gives the clones of a group the clones of their cascade menus.
fn syncGroup(w: *Widget, others: []const *Widget) ztcl.Error!void {
    try syncCascades(w);
    for (others) |o| if (w.app.find(o.path) == o) try syncCascades(o);
}

/// `clone`: a new menu with the options and the entries of this menu.
fn clone(w: *Widget, it: *ztcl.Interp, path: []const u8, ty: ?[]const u8) ztcl.Error!void {
    const app = w.app;
    const a = it.alloc();
    if (ty) |t| {
        var n: usize = 0;
        for (type_words) |tw| if (t.len > 0 and std.mem.startsWith(u8, tw, t)) {
            n += 1;
        };
        if (n != 1) return options.failCode(it, "TCL LOOKUP INDEX {menu type}", t, "bad menu type \"{s}\": must be {s}", .{ t, if (it.tcl9()) "menubar, normal, or tearoff" else "normal, tearoff, or menubar" });
    }
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.append(a, .{ .str = "menu" });
    try words.append(a, .{ .str = try a.dupe(u8, path) });
    for (specs, 0..) |sp, i| {
        if (sp.type == .synonym or !w.opts[i].set) continue;
        try words.append(a, .{ .str = sp.name });
        try words.append(a, .{ .str = try a.dupe(u8, w.opts[i].text) });
    }
    if (ty) |t| {
        try words.append(a, .{ .str = "-type" });
        try words.append(a, .{ .str = try a.dupe(u8, t) });
    }
    _ = try it.callWords(words.items);
    const c = app.find(path) orelse return;
    const cd = data(c);
    // A clone of a clone belongs to the first master.
    const top = topOf(w);
    // The clone has its own path first, then the tags of the first master (tkMenu.c: CloneMenu).
    const tags = try it.callWords(&.{ .{ .str = "bindtags" }, .{ .str = top.path } });
    _ = try it.callWords(&.{ .{ .str = "bindtags" }, .{ .str = path }, try it.callWords(&.{ .{ .str = "linsert" }, tags, .{ .str = "0" }, .{ .str = try a.dupe(u8, path) } }) });
    cd.master = app.gpa.dupe(u8, top.path) catch return error.OutOfMemory;
    data(top).clones.append(app.gpa, app.gpa.dupe(u8, path) catch return error.OutOfMemory) catch return error.OutOfMemory;
    for (data(w).entries.items) |*en| {
        if (en.kind == .tearoff) continue;
        var copy: Entry = .{ .kind = en.kind };
        if (en.id) |x| copy.id = app.gpa.dupe(u8, x) catch return error.OutOfMemory;
        for (en.vals, 0..) |v, k| if (v) |x| {
            copy.vals[k] = app.gpa.dupe(u8, x) catch {
                copy.free(app.gpa);
                return error.OutOfMemory;
            };
        };
        for (en.val_kinds, &copy.val_kinds) |k, *to| to.* = app.gpa.dupe(u8, k) catch {
            copy.free(app.gpa);
            return error.OutOfMemory;
        };
        cd.entries.append(app.gpa, copy) catch {
            copy.free(app.gpa);
            return error.OutOfMemory;
        };
        // The clone runs the same command value.
        if (en.held) |v| {
            try it.hold(v);
            cd.entries.items[cd.entries.items.len - 1].held = v;
        }
    }
    try syncCascades(c);
}

pub fn register(app: *App) !void {
    try app.it.register("menu", widget.classCommand(&class));
    try app.classes.put(app.gpa, "menu", &class);
    app.platform.setMenuHandler(.{ .ctx = app, .call = handlerCall });
    try drawn.register(app);
    _ = try app.it.eval(
        \\proc ::tk_popup {menu x y {entry {}}} {
        \\    if {$entry eq {}} {$menu post $x $y; return}
        \\    $menu post $x $y $entry
        \\    # The entry at x and y is the active one, as in wish.
        \\    $menu activate $entry
        \\}
    );
}
