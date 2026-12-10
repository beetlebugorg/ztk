//! The native menus of the Android backend (docs/dev/android-selection.md):
//! each posted menu of the core is an `android.widget.PopupMenu`.
//!
//! The thread of ztk keeps a copy of each menu of `menuSet` (`Store`).
//! `postMenu` copies the menu and its cascades (`Post`) and hands the copy
//! to the main thread, where the views live. There `show` puts an anchor
//! view of 1 by 1 pixel at the point in the decor view of the window, and
//! shows a `PopupMenu` on it:
//!
//! - A command is an item, and a cascade is a submenu, which Android shows
//!   in place of its parent.
//! - A check entry is a checkable item. A run of radio entries is a group
//!   with one checked item. A separator starts a new group, and the groups
//!   have dividers (API 28).
//! - A disabled entry is a disabled item. The accelerator, the underline,
//!   and the column break do not show.
//!
//! One `org.ztk.Listener` with the id `listener_id` gets the taps and the
//! dismiss of the popup. A tap on an item gives `invoke`, a tap on a
//! cascade gives `opening` of its submenu, and the dismiss gives `closed`
//! of the posted menu. The events go to the thread of ztk through `Sink`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("views/jni.zig");
const views = @import("views/views.zig");
const plat = @import("../platform.zig");
const event = @import("../../base/event.zig");
const What = @import("../../bundle/dexztk.zig").What;

const J = jni.J;
const Obj = jni.Obj;
const MenuId = plat.MenuId;

/// The id of the listener of the popup: below the ids of
/// `ztcl::location`, which are the negative handles of its fixes.
pub const listener_id: i64 = -(1 << 40);

/// The cascades nest at most this deep: a menu that is its own cascade
/// stops here.
const max_depth = 8;

/// One entry of a copied menu. The label is owned.
pub const Entry = struct {
    kind: plat.MenuEntry.Kind,
    label: []u8,
    enabled: bool,
    selected: bool,
    submenu: MenuId,

    fn of(gpa: std.mem.Allocator, e: *const plat.MenuEntry) !Entry {
        return .{ .kind = e.kind, .label = try gpa.dupe(u8, e.label), .enabled = e.enabled, .selected = e.selected, .submenu = e.submenu };
    }
};

fn freeEntries(gpa: std.mem.Allocator, entries: []Entry) void {
    for (entries) |e| gpa.free(e.label);
    gpa.free(entries);
}

fn copyEntries(gpa: std.mem.Allocator, from: []const Entry) ![]Entry {
    const out = try gpa.alloc(Entry, from.len);
    var n: usize = 0;
    errdefer {
        for (out[0..n]) |e| gpa.free(e.label);
        gpa.free(out);
    }
    for (from) |e| {
        out[n] = e;
        out[n].label = try gpa.dupe(u8, e.label);
        n += 1;
    }
    return out;
}

/// The menus of `menuSet`, on the thread of ztk.
pub const Store = struct {
    gpa: std.mem.Allocator,
    menus: std.AutoHashMapUnmanaged(MenuId, []Entry) = .empty,

    pub fn deinit(st: *Store) void {
        var it = st.menus.valueIterator();
        while (it.next()) |v| freeEntries(st.gpa, v.*);
        st.menus.deinit(st.gpa);
    }

    pub fn set(st: *Store, menu: *const plat.Menu) void {
        const entries = st.gpa.alloc(Entry, menu.entries.len) catch return;
        var n: usize = 0;
        for (menu.entries) |*e| {
            entries[n] = Entry.of(st.gpa, e) catch break;
            n += 1;
        }
        const gop = st.menus.getOrPut(st.gpa, menu.id) catch {
            freeEntries(st.gpa, entries[0..n]);
            return;
        };
        if (gop.found_existing) freeEntries(st.gpa, gop.value_ptr.*);
        gop.value_ptr.* = if (n == entries.len) entries else st.gpa.realloc(entries, n) catch entries[0..n];
    }

    pub fn setEntry(st: *Store, id: MenuId, index: u32, e: *const plat.MenuEntry) void {
        const entries = st.menus.get(id) orelse return;
        if (index >= entries.len) return;
        const new = Entry.of(st.gpa, e) catch return;
        st.gpa.free(entries[index].label);
        entries[index] = new;
    }

    pub fn drop(st: *Store, id: MenuId) void {
        const kv = st.menus.fetchRemove(id) orelse return;
        freeEntries(st.gpa, kv.value);
    }

    /// A copy of the menu `root` and of each menu that its cascades
    /// reach, for the main thread.
    pub fn post(st: *Store, window: *plat.Window, root: MenuId, x: f32, y: f32) ?*Post {
        const p = st.gpa.create(Post) catch return null;
        p.* = .{ .gpa = st.gpa, .window = window, .root = root, .x = x, .y = y };
        st.copyInto(p, root, 0) catch {
            p.deinit();
            return null;
        };
        return p;
    }

    fn copyInto(st: *Store, p: *Post, id: MenuId, depth: u8) !void {
        if (depth > max_depth or p.find(id) != null) return;
        const entries = st.menus.get(id) orelse return;
        const copy = try copyEntries(st.gpa, entries);
        p.menus.append(st.gpa, .{ .id = id, .entries = copy }) catch |err| {
            freeEntries(st.gpa, copy);
            return err;
        };
        for (entries) |e| if (e.kind == .cascade and e.submenu != 0) try st.copyInto(p, e.submenu, depth + 1);
    }
};

/// A posted menu: the copy of its menus, the window, and the point in
/// pixels of the window. The main thread frees it.
pub const Post = struct {
    gpa: std.mem.Allocator,
    window: *plat.Window,
    root: MenuId,
    x: f32,
    y: f32,
    menus: std.ArrayListUnmanaged(struct { id: MenuId, entries: []Entry }) = .empty,

    pub fn deinit(p: *Post) void {
        for (p.menus.items) |m| freeEntries(p.gpa, m.entries);
        p.menus.deinit(p.gpa);
        p.gpa.destroy(p);
    }

    fn find(p: *const Post, id: MenuId) ?[]Entry {
        for (p.menus.items) |m| if (m.id == id) return m.entries;
        return null;
    }
};

/// An event of a native menu for the thread of ztk.
pub const Ev = struct { window: *plat.Window, menu: MenuId, entry: i32, action: event.MenuAction };

/// Where the main thread sends the events of the menus.
pub const Sink = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, ev: Ev) void,
};

/// One item of the shown popup: its menu and its entry, and the submenu
/// of a cascade or 0. The id of the item is its index plus one.
const Item = struct { menu: MenuId, index: u32, sub: MenuId };

/// The shown popup, on the main thread. The items stay after the dismiss
/// until the next `show`, for a tap in a submenu that comes after it.
const Open = struct {
    popup: Obj = null,
    anchor: Obj = null,
    decor: Obj = null,
    window: *plat.Window,
    root: MenuId,
    items: std.ArrayListUnmanaged(Item) = .empty,
};

var open: ?Open = null;
var sink: ?Sink = null;
var gpa_open: std.mem.Allocator = undefined;

/// Shows the menu of `p` on the main thread, and frees `p`. A popup that
/// is still open closes first.
pub fn show(j: J, activity: Obj, p: *Post, to: Sink) void {
    defer p.deinit();
    sink = to;
    if (open) |o| if (o.popup != null) j.call(o.popup, "dismiss", "()V", &.{});
    forget(j);
    if (!j.pushFrame(512)) return;
    defer j.popFrame();
    const win = j.object(activity, "getWindow", "()Landroid/view/Window;", &.{});
    const decor = j.object(win, "getDecorView", "()Landroid/view/View;", &.{});
    if (decor == null) return;
    const anchor = j.new("android/view/View", "(Landroid/content/Context;)V", &.{.{ .l = activity }});
    const lp = j.new("android/widget/FrameLayout$LayoutParams", "(II)V", &.{ .{ .i = 1 }, .{ .i = 1 } });
    if (anchor == null or lp == null) return;
    j.call(decor, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = anchor }, .{ .l = lp } });
    j.call(anchor, "setX", "(F)V", &.{.{ .f = p.x }});
    j.call(anchor, "setY", "(F)V", &.{.{ .f = p.y }});
    const popup = j.new("android/widget/PopupMenu", "(Landroid/content/Context;Landroid/view/View;)V", &.{ .{ .l = activity }, .{ .l = anchor } });
    if (popup == null) {
        j.call(decor, "removeView", "(Landroid/view/View;)V", &.{.{ .l = anchor }});
        return;
    }
    gpa_open = p.gpa;
    open = .{ .window = p.window, .root = p.root };
    const o = &open.?;
    const menu = j.object(popup, "getMenu", "()Landroid/view/Menu;", &.{});
    fill(j, p, menu, p.root, &o.items, 0);
    const l = views.listenerOf(j, listener_id);
    j.call(popup, "setOnMenuItemClickListener", "(Landroid/widget/PopupMenu$OnMenuItemClickListener;)V", &.{.{ .l = l }});
    j.call(popup, "setOnDismissListener", "(Landroid/widget/PopupMenu$OnDismissListener;)V", &.{.{ .l = l }});
    o.popup = j.keep(popup);
    o.anchor = j.keep(anchor);
    o.decor = j.keep(decor);
    j.call(o.popup, "show", "()V", &.{});
}

/// Adds the entries of the menu `id` of `p` to the `Menu` object `menu`.
fn fill(j: J, p: *const Post, menu: Obj, id: MenuId, items: *std.ArrayListUnmanaged(Item), depth: u8) void {
    const entries = p.find(id) orelse return;
    var group: i32 = 0;
    var radio = false;
    // The radio groups, checkable after their items exist.
    var radio_groups: std.ArrayListUnmanaged(i32) = .empty;
    defer radio_groups.deinit(p.gpa);
    var checks: std.ArrayListUnmanaged(struct { item: Obj, on: bool, radio: bool }) = .empty;
    defer checks.deinit(p.gpa);
    for (entries, 0..) |e, i| {
        if (e.kind == .separator) {
            group += 1;
            radio = false;
            continue;
        }
        const is_radio = e.kind == .radiobutton;
        if (is_radio != radio) {
            group += 1;
            if (is_radio) radio_groups.append(p.gpa, group) catch {};
        }
        radio = is_radio;
        const title = j.string(p.gpa, e.label);
        const item_id: i32 = @intCast(items.items.len + 1);
        const sub = if (e.kind == .cascade and depth < max_depth) e.submenu else 0;
        items.append(p.gpa, .{ .menu = id, .index = @intCast(i), .sub = sub }) catch return;
        const args = [_]jvalue{ .{ .i = group }, .{ .i = item_id }, .{ .i = 0 }, .{ .l = title } };
        var item: Obj = null;
        if (sub != 0) {
            const sm = j.object(menu, "addSubMenu", "(IIILjava/lang/CharSequence;)Landroid/view/SubMenu;", &args);
            item = j.object(sm, "getItem", "()Landroid/view/MenuItem;", &.{});
            fill(j, p, sm, sub, items, depth + 1);
        } else {
            item = j.object(menu, "add", "(IIILjava/lang/CharSequence;)Landroid/view/MenuItem;", &args);
        }
        if (item == null) continue;
        if (!e.enabled) _ = j.object(item, "setEnabled", "(Z)Landroid/view/MenuItem;", &.{.{ .i = 0 }});
        if (e.kind == .checkbutton) _ = j.object(item, "setCheckable", "(Z)Landroid/view/MenuItem;", &.{.{ .i = 1 }});
        if (e.kind == .checkbutton or is_radio) checks.append(p.gpa, .{ .item = item, .on = e.selected, .radio = is_radio }) catch {};
    }
    for (radio_groups.items) |g| j.call(menu, "setGroupCheckable", "(IZZ)V", &.{ .{ .i = g }, .{ .i = 1 }, .{ .i = 1 } });
    // In an exclusive group, setChecked checks the item whatever its
    // argument: so only the selected radio item gets the call.
    for (checks.items) |c| if (c.on or !c.radio) {
        _ = j.object(c.item, "setChecked", "(Z)Landroid/view/MenuItem;", &.{.{ .i = @intFromBool(c.on) }});
    };
    // The lines between the groups: API 28.
    _ = j.tried(menu, "setGroupDividerEnabled", "(Z)V", &.{.{ .i = 1 }});
}

const jvalue = @import("../../sys/android.zig").jvalue;

/// Closes the popup of the menu `root`, on the main thread.
pub fn hide(j: J, root: MenuId) void {
    const o = open orelse return;
    if (o.root != root or o.popup == null) return;
    j.call(o.popup, "dismiss", "()V", &.{});
}

/// Removes the anchor and drops the references of the popup.
fn release(j: J) void {
    if (open == null) return;
    const x = &open.?;
    if (x.decor != null and x.anchor != null) j.call(x.decor, "removeView", "(Landroid/view/View;)V", &.{.{ .l = x.anchor }});
    j.dropGlobal(x.popup);
    j.dropGlobal(x.anchor);
    j.dropGlobal(x.decor);
    x.popup = null;
    x.anchor = null;
    x.decor = null;
}

/// Frees the shown popup and its items.
fn forget(j: J) void {
    if (open == null) return;
    release(j);
    open.?.items.deinit(gpa_open);
    open = null;
}

/// A call of the listener of the popup, on the main thread. Gives the
/// result of `onMenuItemClick`: false for a cascade, so its submenu opens.
pub fn fire(j: J, what: What, obj: Obj) bool {
    const o = open orelse return false;
    const to = sink orelse return false;
    switch (what) {
        .menu_item => {
            const id = j.int(obj, "getItemId", "()I", &.{});
            if (id < 1 or id > o.items.items.len) return false;
            const it = o.items.items[@intCast(id - 1)];
            if (it.sub != 0) {
                to.f(to.ctx, .{ .window = o.window, .menu = it.sub, .entry = -1, .action = .opening });
                return false;
            }
            to.f(to.ctx, .{ .window = o.window, .menu = it.menu, .entry = @intCast(it.index), .action = .invoke });
            return true;
        },
        .popup_dismiss => {
            to.f(to.ctx, .{ .window = o.window, .menu = o.root, .entry = -1, .action = .closed });
            release(j);
            return false;
        },
        else => return false,
    }
}
