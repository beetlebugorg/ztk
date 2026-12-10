//! The menu of a tray icon on Linux: the `com.canonical.dbusmenu`
//! interface at the object `/MenuBar` of the session bus. The core sends
//! the entries of the menu and of its cascades with `menuSet`, as it does
//! for the native menus of macOS and Windows. `Menus` keeps a copy of each
//! menu and answers the host of the panel from it.
//!
//! An item of the D-Bus menu has an id of 31 bits. The root of the menu
//! of a tray is 0. An entry has the id `menu << 10 | (index + 1)`: the
//! id of its native menu and its index in that menu. So the decode of an
//! id gives the menu and the entry of a `menu` event, and an id stays the
//! same after a change of another menu. A menu shows its first 1,023
//! entries.
//!
//! The host calls `GetLayout` for the tree, and `GetGroupProperties` or
//! `GetProperty` for the properties of items. `AboutToShow` of the root
//! or of a cascade queues the action `opening` of its menu: the core runs
//! `-postcommand` and sends the entries again. The event "clicked" queues
//! the action `invoke`. A change of the entries increments the revision
//! and sends the signal `LayoutUpdated`, and the host reads the layout
//! again.
//!
//! An entry has these properties: `type` ("separator"), `label` (with "_"
//! before the underlined letter and "__" for a literal "_"), `enabled`,
//! `toggle-type` ("checkmark" or "radio"), `toggle-state` (0 or 1),
//! `children-display` ("submenu"), and `shortcut`, an array of key
//! arrays from `-accelerator`, such as `[["Control", "O"]]`.
//!
//! The source of the protocol is the DBusMenu interface of libdbusmenu.
//! docs/references/dbus.md has the list.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const MenuAction = @import("../base/event.zig").MenuAction;

pub const path = "/MenuBar";
pub const iface = "com.canonical.dbusmenu";

/// The bits of the entry index in an item id.
const index_bits = 10;
const max_entries = (1 << index_bits) - 1;
/// The deepest cascade in a layout.
const max_depth = 16;

/// One entry of a menu, with copies of its strings.
pub const Entry = struct {
    kind: plat.MenuEntry.Kind,
    label: []u8,
    accelerator: []u8,
    underline: i32,
    enabled: bool,
    selected: bool,
    submenu: plat.MenuId,

    fn same(e: *const Entry, m: *const plat.MenuEntry) bool {
        return e.kind == m.kind and e.underline == m.underline and e.enabled == m.enabled and
            e.selected == m.selected and e.submenu == m.submenu and
            std.mem.eql(u8, e.label, m.label) and std.mem.eql(u8, e.accelerator, m.accelerator);
    }

    fn free(e: *Entry, gpa: std.mem.Allocator) void {
        gpa.free(e.label);
        gpa.free(e.accelerator);
    }

    fn copy(gpa: std.mem.Allocator, m: *const plat.MenuEntry) !Entry {
        const label = try gpa.dupe(u8, m.label);
        errdefer gpa.free(label);
        return .{ .kind = m.kind, .label = label, .accelerator = try gpa.dupe(u8, m.accelerator), .underline = m.underline, .enabled = m.enabled, .selected = m.selected, .submenu = m.submenu };
    }
};

const Stored = struct { id: plat.MenuId, entries: []Entry };

/// An action of the host for the core: a `menu` event.
pub const Action = struct { menu: plat.MenuId, entry: i32, action: MenuAction };

/// The item id of an entry, or null for an id that does not fit.
pub fn itemId(menu: plat.MenuId, index: usize) ?i32 {
    if (index >= max_entries or menu >= (1 << (31 - index_bits))) return null;
    return @intCast(menu << index_bits | @as(u32, @intCast(index + 1)));
}

/// The menu and the index of an item id. Null for the root and for a bad id.
pub fn decode(id: i32) ?struct { menu: plat.MenuId, index: usize } {
    if (id <= 0) return null;
    const u: u32 = @intCast(id);
    const low = u & max_entries;
    if (low == 0) return null;
    return .{ .menu = u >> index_bits, .index = low - 1 };
}

/// One item of the tree: the root (no entry) or an entry, and the menu of
/// its children, or 0.
const Node = struct { entry: ?*const Entry, children: plat.MenuId };

pub const Menus = struct {
    list: std.ArrayListUnmanaged(Stored) = .empty,
    /// The revision of the layout. Each change increments it.
    revision: u32 = 1,
    /// The actions of the host, for the backend to give as `menu` events.
    actions: std.ArrayListUnmanaged(Action) = .empty,

    pub fn deinit(ms: *Menus, gpa: std.mem.Allocator) void {
        for (ms.list.items) |*s| freeStored(gpa, s);
        ms.list.deinit(gpa);
        ms.actions.deinit(gpa);
    }

    fn freeStored(gpa: std.mem.Allocator, s: *Stored) void {
        for (s.entries) |*e| e.free(gpa);
        gpa.free(s.entries);
    }

    fn find(ms: *const Menus, id: plat.MenuId) ?*Stored {
        for (ms.list.items) |*s| if (s.id == id) return s;
        return null;
    }

    /// Keeps the entries of a menu. Gives true when they changed.
    pub fn set(ms: *Menus, gpa: std.mem.Allocator, m: *const plat.Menu) bool {
        const old = ms.find(m.id);
        if (old) |s| if (s.entries.len == m.entries.len) {
            for (s.entries, m.entries) |*a, *b| {
                if (!a.same(b)) break;
            } else return false;
        };
        const list = gpa.alloc(Entry, m.entries.len) catch return false;
        var n: usize = 0;
        for (m.entries) |*e| {
            list[n] = Entry.copy(gpa, e) catch {
                for (list[0..n]) |*x| x.free(gpa);
                gpa.free(list);
                return false;
            };
            n += 1;
        }
        if (old) |s| {
            for (s.entries) |*e| e.free(gpa);
            gpa.free(s.entries);
            s.entries = list;
        } else ms.list.append(gpa, .{ .id = m.id, .entries = list }) catch {
            var s: Stored = .{ .id = m.id, .entries = list };
            freeStored(gpa, &s);
            return false;
        };
        ms.revision +%= 1;
        return true;
    }

    /// Changes one entry. Gives true when it changed.
    pub fn setEntry(ms: *Menus, gpa: std.mem.Allocator, id: plat.MenuId, index: u32, e: *const plat.MenuEntry) bool {
        const s = ms.find(id) orelse return false;
        if (index >= s.entries.len or s.entries[index].same(e)) return false;
        const n = Entry.copy(gpa, e) catch return false;
        s.entries[index].free(gpa);
        s.entries[index] = n;
        ms.revision +%= 1;
        return true;
    }

    /// Removes a menu. Gives true when it was there.
    pub fn drop(ms: *Menus, gpa: std.mem.Allocator, id: plat.MenuId) bool {
        for (ms.list.items, 0..) |*s, k| if (s.id == id) {
            freeStored(gpa, s);
            _ = ms.list.orderedRemove(k);
            ms.revision +%= 1;
            return true;
        };
        return false;
    }

    /// Sends `LayoutUpdated` for the whole tree.
    pub fn layoutUpdated(ms: *const Menus, c: *dbus.Conn) void {
        var w: dbus.Writer = .{ .gpa = c.gpa };
        defer w.deinit();
        w.uint(ms.revision);
        w.int(0);
        _ = c.send(.{ .type = .signal, .path = path, .interface = iface, .member = "LayoutUpdated", .signature = "ui", .body = w.bytes() catch return, .no_reply = true }) catch {};
    }

    fn node(ms: *const Menus, root: plat.MenuId, id: i32) ?Node {
        if (id == 0) return .{ .entry = null, .children = root };
        const d = decode(id) orelse return null;
        const s = ms.find(d.menu) orelse return null;
        if (d.index >= s.entries.len) return null;
        const e = &s.entries[d.index];
        return .{ .entry = e, .children = if (e.kind == .cascade) e.submenu else 0 };
    }

    /// Writes one item `(ia{sv}av)` and its children to `depth` (-1: all).
    pub fn writeLayout(ms: *const Menus, w: *dbus.Writer, id: i32, n: Node, depth: i32, names: *const Names, level: u8) void {
        w.beginStruct();
        w.int(id);
        writeProps(w, n, names);
        const a = w.beginArray(1);
        if (depth != 0 and level < max_depth) if (ms.find(n.children)) |s| for (s.entries, 0..) |*e, k| {
            const cid = itemId(s.id, k) orelse break;
            w.variant("(ia{sv}av)");
            ms.writeLayout(w, cid, .{ .entry = e, .children = if (e.kind == .cascade) e.submenu else 0 }, if (depth > 0) depth - 1 else -1, names, level + 1);
        };
        w.endArray(a);
    }

    /// The handler of the calls to `/MenuBar`. `root` is the menu of the
    /// tray of the call, or 0.
    pub fn handle(ms: *Menus, gpa: std.mem.Allocator, c: *dbus.Conn, msg: *const dbus.Message, root: plat.MenuId) bool {
        var w: dbus.Writer = .{ .gpa = gpa };
        defer w.deinit();
        var r = msg.reader();
        const m = msg.member;
        const eq = std.mem.eql;
        if (eq(u8, msg.interface, "org.freedesktop.DBus.Properties")) {
            const ifc = r.string() catch "";
            if (eq(u8, m, "GetAll")) {
                const a = w.beginArray(8);
                if (eq(u8, ifc, iface)) for (menu_props) |p| {
                    w.beginStruct();
                    w.string(p);
                    menuProperty(&w, p);
                };
                w.endArray(a);
                c.sendReply(msg, "a{sv}", w.bytes() catch return true);
            } else if (eq(u8, m, "Get")) {
                const name = r.string() catch "";
                for (menu_props) |p| if (eq(u8, p, name) and eq(u8, ifc, iface)) {
                    menuProperty(&w, p);
                    c.sendReply(msg, "v", w.bytes() catch return true);
                    return true;
                };
                c.sendError(msg, "org.freedesktop.DBus.Error.UnknownProperty");
            } else c.sendError(msg, "org.freedesktop.DBus.Error.PropertyReadOnly");
            return true;
        }
        if (eq(u8, msg.interface, "org.freedesktop.DBus.Introspectable") and eq(u8, m, "Introspect")) {
            w.string(introspection);
            c.sendReply(msg, "s", w.bytes() catch return true);
            return true;
        }
        if (msg.interface.len > 0 and !eq(u8, msg.interface, iface)) return false;
        if (eq(u8, m, "GetLayout")) {
            const parent = readInt(&r) catch return badArgs(c, msg);
            const depth = readInt(&r) catch return badArgs(c, msg);
            const names = Names.read(&r) catch return badArgs(c, msg);
            const n = ms.node(root, parent) orelse {
                c.sendError(msg, "org.freedesktop.DBus.Error.InvalidArgs");
                return true;
            };
            w.uint(ms.revision);
            ms.writeLayout(&w, parent, n, depth, &names, 0);
            c.sendReply(msg, "u(ia{sv}av)", w.bytes() catch return true);
        } else if (eq(u8, m, "GetGroupProperties")) {
            var ids: std.ArrayListUnmanaged(i32) = .empty;
            defer ids.deinit(gpa);
            const end = r.beginArray(4) catch return badArgs(c, msg);
            while (r.pos < end) ids.append(gpa, readInt(&r) catch return badArgs(c, msg)) catch return true;
            const names = Names.read(&r) catch return badArgs(c, msg);
            const a = w.beginArray(8);
            for (ids.items) |id| if (ms.node(root, id)) |n| {
                w.beginStruct();
                w.int(id);
                writeProps(&w, n, &names);
            };
            w.endArray(a);
            c.sendReply(msg, "a(ia{sv})", w.bytes() catch return true);
        } else if (eq(u8, m, "GetProperty")) {
            const id = readInt(&r) catch return badArgs(c, msg);
            const name = r.string() catch return badArgs(c, msg);
            const n = ms.node(root, id) orelse return badArgs(c, msg);
            if (!has(n, name)) return badArgs(c, msg);
            writeValue(&w, n, name);
            c.sendReply(msg, "v", w.bytes() catch return true);
        } else if (eq(u8, m, "Event")) {
            const ev = readEvent(&r) catch return badArgs(c, msg);
            if (!ms.event(gpa, root, ev.id, ev.name)) return badArgs(c, msg);
            c.sendReply(msg, "", "");
        } else if (eq(u8, m, "EventGroup")) {
            const end = r.beginArray(8) catch return badArgs(c, msg);
            const a = w.beginArray(4);
            while (r.pos < end) {
                r.alignTo(8) catch return badArgs(c, msg);
                const ev = readEvent(&r) catch return badArgs(c, msg);
                if (!ms.event(gpa, root, ev.id, ev.name)) w.int(ev.id);
            }
            w.endArray(a);
            c.sendReply(msg, "ai", w.bytes() catch return true);
        } else if (eq(u8, m, "AboutToShow")) {
            const id = readInt(&r) catch return badArgs(c, msg);
            if (!ms.aboutToShow(gpa, root, id)) return badArgs(c, msg);
            w.boolean(false);
            c.sendReply(msg, "b", w.bytes() catch return true);
        } else if (eq(u8, m, "AboutToShowGroup")) {
            const end = r.beginArray(4) catch return badArgs(c, msg);
            const updates = w.beginArray(4);
            w.endArray(updates);
            const errors = w.beginArray(4);
            while (r.pos < end) {
                const id = readInt(&r) catch return badArgs(c, msg);
                if (!ms.aboutToShow(gpa, root, id)) w.int(id);
            }
            w.endArray(errors);
            c.sendReply(msg, "aiai", w.bytes() catch return true);
        } else {
            c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
        }
        return true;
    }

    /// An event of the host on an item. "clicked" on an enabled entry
    /// queues `invoke`. Gives false for an id with no item.
    pub fn event(ms: *Menus, gpa: std.mem.Allocator, root: plat.MenuId, id: i32, name: []const u8) bool {
        const n = ms.node(root, id) orelse return false;
        const e = n.entry orelse return true;
        if (!std.mem.eql(u8, name, "clicked") or !e.enabled) return true;
        if (e.kind == .separator or e.kind == .cascade) return true;
        const d = decode(id).?;
        ms.actions.append(gpa, .{ .menu = d.menu, .entry = @intCast(d.index), .action = .invoke }) catch {};
        return true;
    }

    /// The root or a cascade opens: queues `opening` of its menu. Gives
    /// false for an id with no item.
    pub fn aboutToShow(ms: *Menus, gpa: std.mem.Allocator, root: plat.MenuId, id: i32) bool {
        const n = ms.node(root, id) orelse return false;
        if (n.children != 0) ms.actions.append(gpa, .{ .menu = n.children, .entry = -1, .action = .opening }) catch {};
        return true;
    }
};

fn badArgs(c: *dbus.Conn, msg: *const dbus.Message) bool {
    c.sendError(msg, "org.freedesktop.DBus.Error.InvalidArgs");
    return true;
}

fn readInt(r: *dbus.Reader) dbus.Error!i32 {
    return @bitCast(try r.uint());
}

/// The arguments `(isvu)` of `Event` and of an element of `EventGroup`.
fn readEvent(r: *dbus.Reader) dbus.Error!struct { id: i32, name: []const u8 } {
    const id = try readInt(r);
    const name = try r.string();
    var k: usize = 0;
    try r.skip("v", &k);
    _ = try r.uint();
    return .{ .id = id, .name = name };
}

/// The property names of a call (`as`). An empty list, or a list longer
/// than `names`, is each property.
pub const Names = struct {
    names: [16][]const u8 = undefined,
    len: usize = 0,
    all: bool = true,

    fn read(r: *dbus.Reader) dbus.Error!Names {
        var n: Names = .{};
        const end = try r.beginArray(4);
        while (r.pos < end) {
            const s = try r.string();
            if (n.len < n.names.len) {
                n.names[n.len] = s;
                n.len += 1;
            } else n.len = n.names.len + 1;
        }
        n.all = n.len == 0 or n.len > n.names.len;
        return n;
    }

    fn want(n: *const Names, key: []const u8) bool {
        if (n.all) return true;
        for (n.names[0..n.len]) |s| if (std.mem.eql(u8, s, key)) return true;
        return false;
    }
};

const item_props = [_][]const u8{ "type", "label", "enabled", "toggle-type", "toggle-state", "children-display", "shortcut" };

/// True when an item has a property.
fn has(n: Node, key: []const u8) bool {
    const eq = std.mem.eql;
    const e = n.entry orelse return eq(u8, key, "children-display");
    if (e.kind == .separator) return eq(u8, key, "type");
    if (eq(u8, key, "label") or eq(u8, key, "enabled")) return true;
    if (eq(u8, key, "toggle-type") or eq(u8, key, "toggle-state")) return e.kind == .checkbutton or e.kind == .radiobutton;
    if (eq(u8, key, "children-display")) return e.kind == .cascade and e.submenu != 0;
    if (eq(u8, key, "shortcut")) return shortcut(e.accelerator, null) > 0;
    return false;
}

/// Writes the variant of one property of an item. `has` is true for it.
fn writeValue(w: *dbus.Writer, n: Node, key: []const u8) void {
    const eq = std.mem.eql;
    const e = n.entry orelse {
        w.variant("s");
        w.string("submenu");
        return;
    };
    if (eq(u8, key, "type")) {
        w.variant("s");
        w.string("separator");
    } else if (eq(u8, key, "label")) {
        w.variant("s");
        writeLabel(w, e.label, e.underline);
    } else if (eq(u8, key, "enabled")) {
        w.variant("b");
        w.boolean(e.enabled);
    } else if (eq(u8, key, "toggle-type")) {
        w.variant("s");
        w.string(if (e.kind == .checkbutton) "checkmark" else "radio");
    } else if (eq(u8, key, "toggle-state")) {
        w.variant("i");
        w.int(@intFromBool(e.selected));
    } else if (eq(u8, key, "children-display")) {
        w.variant("s");
        w.string("submenu");
    } else if (eq(u8, key, "shortcut")) {
        w.variant("aas");
        var keys: [8][]const u8 = undefined;
        const count = shortcut(e.accelerator, &keys);
        const outer = w.beginArray(4);
        const inner = w.beginArray(4);
        for (keys[0..count]) |k| w.string(k);
        w.endArray(inner);
        w.endArray(outer);
    }
}

/// Writes the properties `a{sv}` of an item.
fn writeProps(w: *dbus.Writer, n: Node, names: *const Names) void {
    const a = w.beginArray(8);
    for (item_props) |p| if (names.want(p) and has(n, p)) {
        w.beginStruct();
        w.string(p);
        writeValue(w, n, p);
    };
    w.endArray(a);
}

/// Writes a label as a string: "_" before the character at `underline`,
/// and "__" for each "_" of the text. An underline past the last
/// character has no mark.
fn writeLabel(w: *dbus.Writer, label: []const u8, underline: i32) void {
    var extra: usize = 0;
    var count: i32 = 0;
    for (label) |ch| {
        extra += @intFromBool(ch == '_');
        // A byte that is not a continuation byte starts a character.
        count += @intFromBool(ch & 0xC0 != 0x80);
    }
    const mark = underline >= 0 and underline < count;
    w.uint(@intCast(label.len + extra + @intFromBool(mark)));
    var chars: i32 = 0;
    for (label) |ch| {
        if (ch & 0xC0 != 0x80) {
            if (mark and chars == underline) w.byte('_');
            chars += 1;
        }
        if (ch == '_') w.byte('_');
        w.byte(ch);
    }
    w.byte(0);
}

/// Splits an accelerator such as "Ctrl+Shift+S" or "Command-Q" into the
/// key names of dbusmenu. Gives the count of names, or 0 when the text
/// is not a known key combination. `out` null only counts.
fn shortcut(text: []const u8, out: ?*[8][]const u8) usize {
    var n: usize = 0;
    var rest = text;
    // A "+" or "-" at the start of the rest is the key itself, as in "Ctrl+-".
    while (std.mem.indexOfAnyPos(u8, rest, 1, "+-")) |sep| {
        if (n == 7) return 0;
        const name = modifier(rest[0..sep]) orelse return 0;
        if (out) |o| o[n] = name;
        n += 1;
        rest = rest[sep + 1 ..];
    }
    if (rest.len == 0 or std.mem.indexOfScalar(u8, rest, ' ') != null) return 0;
    if (out) |o| o[n] = rest;
    return n + 1;
}

fn modifier(word: []const u8) ?[]const u8 {
    const eqi = std.ascii.eqlIgnoreCase;
    if (eqi(word, "Ctrl") or eqi(word, "Control")) return "Control";
    if (eqi(word, "Shift")) return "Shift";
    if (eqi(word, "Alt") or eqi(word, "Option") or eqi(word, "Meta")) return "Alt";
    if (eqi(word, "Cmd") or eqi(word, "Command") or eqi(word, "Super")) return "Super";
    return null;
}

const menu_props = [_][]const u8{ "Version", "TextDirection", "Status", "IconThemePath" };

fn menuProperty(w: *dbus.Writer, p: []const u8) void {
    if (std.mem.eql(u8, p, "Version")) {
        w.variant("u");
        w.uint(3);
    } else if (std.mem.eql(u8, p, "TextDirection")) {
        w.variant("s");
        w.string("ltr");
    } else if (std.mem.eql(u8, p, "Status")) {
        w.variant("s");
        w.string("normal");
    } else if (std.mem.eql(u8, p, "IconThemePath")) {
        w.variant("as");
        const a = w.beginArray(4);
        w.endArray(a);
    }
}

const introspection =
    \\<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
    \\<node>
    \\ <interface name="com.canonical.dbusmenu">
    \\  <property name="Version" type="u" access="read"/>
    \\  <property name="TextDirection" type="s" access="read"/>
    \\  <property name="Status" type="s" access="read"/>
    \\  <property name="IconThemePath" type="as" access="read"/>
    \\  <method name="GetLayout"><arg type="i" name="parentId" direction="in"/><arg type="i" name="recursionDepth" direction="in"/><arg type="as" name="propertyNames" direction="in"/><arg type="u" name="revision" direction="out"/><arg type="(ia{sv}av)" name="layout" direction="out"/></method>
    \\  <method name="GetGroupProperties"><arg type="ai" name="ids" direction="in"/><arg type="as" name="propertyNames" direction="in"/><arg type="a(ia{sv})" name="properties" direction="out"/></method>
    \\  <method name="GetProperty"><arg type="i" name="id" direction="in"/><arg type="s" name="name" direction="in"/><arg type="v" name="value" direction="out"/></method>
    \\  <method name="Event"><arg type="i" name="id" direction="in"/><arg type="s" name="eventId" direction="in"/><arg type="v" name="data" direction="in"/><arg type="u" name="timestamp" direction="in"/></method>
    \\  <method name="EventGroup"><arg type="a(isvu)" name="events" direction="in"/><arg type="ai" name="idErrors" direction="out"/></method>
    \\  <method name="AboutToShow"><arg type="i" name="id" direction="in"/><arg type="b" name="needUpdate" direction="out"/></method>
    \\  <method name="AboutToShowGroup"><arg type="ai" name="ids" direction="in"/><arg type="ai" name="updatesNeeded" direction="out"/><arg type="ai" name="idErrors" direction="out"/></method>
    \\  <signal name="ItemsPropertiesUpdated"><arg type="a(ia{sv})" name="updatedProps"/><arg type="a(ias)" name="removedProps"/></signal>
    \\  <signal name="LayoutUpdated"><arg type="u" name="revision"/><arg type="i" name="parent"/></signal>
    \\  <signal name="ItemActivationRequested"><arg type="i" name="id"/><arg type="u" name="timestamp"/></signal>
    \\ </interface>
    \\ <interface name="org.freedesktop.DBus.Properties">
    \\  <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    \\  <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    \\ </interface>
    \\ <interface name="org.freedesktop.DBus.Introspectable">
    \\  <method name="Introspect"><arg type="s" direction="out"/></method>
    \\ </interface>
    \\</node>
    \\
;

const testing = std.testing;

/// The menus of the tests: a menu 1 with a command, a separator, a check
/// entry, a disabled radio entry, and a cascade to menu 2.
fn testMenus(ms: *Menus) void {
    _ = ms.set(testing.allocator, &.{ .id = 2, .entries = &.{.{ .label = "Deep" }} });
    _ = ms.set(testing.allocator, &.{ .id = 1, .entries = &.{
        .{ .label = "Open_File", .accelerator = "Ctrl+O", .underline = 0 },
        .{ .kind = .separator },
        .{ .kind = .checkbutton, .label = "Bold", .selected = true },
        .{ .kind = .radiobutton, .label = "A", .enabled = false },
        .{ .kind = .cascade, .label = "More", .submenu = 2 },
    } });
}

/// Reads one item `(ia{sv}av)` of a layout into lines of text, such as
/// "1025 label=_Open__File enabled=1 shortcut=Control+O".
fn readItem(r: *dbus.Reader, out: *std.ArrayListUnmanaged(u8), indent: usize) !void {
    const gpa = testing.allocator;
    try r.alignTo(8);
    const id: i32 = @bitCast(try r.uint());
    try out.appendNTimes(gpa, ' ', indent);
    try out.print(gpa, "{d}", .{id});
    const pend = try r.beginArray(8);
    while (r.pos < pend) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.signature();
        try out.print(gpa, " {s}=", .{key});
        if (std.mem.eql(u8, sig, "s")) {
            try out.appendSlice(gpa, try r.string());
        } else if (std.mem.eql(u8, sig, "b") or std.mem.eql(u8, sig, "i")) {
            try out.print(gpa, "{d}", .{try r.uint()});
        } else if (std.mem.eql(u8, sig, "aas")) {
            const e1 = try r.beginArray(4);
            while (r.pos < e1) {
                const e2 = try r.beginArray(4);
                var first = true;
                while (r.pos < e2) : (first = false) {
                    if (!first) try out.append(gpa, '+');
                    try out.appendSlice(gpa, try r.string());
                }
            }
        } else return error.BadMessage;
    }
    try out.append(gpa, '\n');
    const cend = try r.beginArray(1);
    while (r.pos < cend) {
        try testing.expectEqualStrings("(ia{sv}av)", try r.signature());
        try readItem(r, out, indent + 1);
    }
}

fn layoutText(ms: *const Menus, root: plat.MenuId, parent: i32, depth: i32, names: Names) ![]u8 {
    var w: dbus.Writer = .{ .gpa = testing.allocator };
    defer w.deinit();
    const n = ms.node(root, parent) orelse return error.NoNode;
    ms.writeLayout(&w, parent, n, depth, &names, 0);
    var r: dbus.Reader = .{ .data = try w.bytes() };
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(testing.allocator);
    try readItem(&r, &out, 0);
    try testing.expectEqual(r.data.len, r.pos);
    return out.toOwnedSlice(testing.allocator);
}

test "dbusmenu: an item id has the menu and the index of its entry" {
    try testing.expectEqual(@as(?i32, 1025), itemId(1, 0));
    const d = decode(itemId(7, 41).?).?;
    try testing.expectEqual(@as(plat.MenuId, 7), d.menu);
    try testing.expectEqual(@as(usize, 41), d.index);
    try testing.expect(decode(0) == null);
    try testing.expect(decode(1024) == null);
    try testing.expect(itemId(1, max_entries) == null);
}

test "dbusmenu: the layout of a menu and its cascade" {
    var ms: Menus = .{};
    defer ms.deinit(testing.allocator);
    testMenus(&ms);
    const all = try layoutText(&ms, 1, 0, -1, .{});
    defer testing.allocator.free(all);
    try testing.expectEqualStrings(
        \\0 children-display=submenu
        \\ 1025 label=_Open__File enabled=1 shortcut=Control+O
        \\ 1026 type=separator
        \\ 1027 label=Bold enabled=1 toggle-type=checkmark toggle-state=1
        \\ 1028 label=A enabled=0 toggle-type=radio toggle-state=0
        \\ 1029 label=More enabled=1 children-display=submenu
        \\  2049 label=Deep enabled=1
        \\
    , all);
    // The depth 1 leaves out the cascade, and the names filter the properties.
    var names: Names = .{ .all = false, .len = 1 };
    names.names[0] = "label";
    const top = try layoutText(&ms, 1, 0, 1, names);
    defer testing.allocator.free(top);
    try testing.expectEqualStrings(
        \\0
        \\ 1025 label=_Open__File
        \\ 1026
        \\ 1027 label=Bold
        \\ 1028 label=A
        \\ 1029 label=More
        \\
    , top);
    // The layout from a cascade entry.
    const sub = try layoutText(&ms, 1, 1029, -1, .{});
    defer testing.allocator.free(sub);
    try testing.expectEqualStrings(
        \\1029 label=More enabled=1 children-display=submenu
        \\ 2049 label=Deep enabled=1
        \\
    , sub);
}

test "dbusmenu: a change increments the revision, and the same entries do not" {
    var ms: Menus = .{};
    defer ms.deinit(testing.allocator);
    testMenus(&ms);
    const rev = ms.revision;
    try testing.expect(!ms.set(testing.allocator, &.{ .id = 2, .entries = &.{.{ .label = "Deep" }} }));
    try testing.expectEqual(rev, ms.revision);
    try testing.expect(ms.setEntry(testing.allocator, 2, 0, &.{ .label = "Deeper" }));
    try testing.expect(ms.drop(testing.allocator, 2));
    try testing.expectEqual(rev + 2, ms.revision);
    try testing.expect(!ms.drop(testing.allocator, 2));
}

test "dbusmenu: the accelerators as shortcuts" {
    var keys: [8][]const u8 = undefined;
    try testing.expectEqual(@as(usize, 3), shortcut("Ctrl+Shift+S", &keys));
    try testing.expectEqualStrings("Shift", keys[1]);
    try testing.expectEqual(@as(usize, 2), shortcut("Command-Q", &keys));
    try testing.expectEqualStrings("Super", keys[0]);
    try testing.expectEqual(@as(usize, 2), shortcut("Ctrl+-", &keys));
    try testing.expectEqualStrings("-", keys[1]);
    try testing.expectEqual(@as(usize, 1), shortcut("F5", &keys));
    try testing.expectEqual(@as(usize, 0), shortcut("Hyper+X", &keys));
    try testing.expectEqual(@as(usize, 0), shortcut("", &keys));
}

/// Sends a method call to `/MenuBar` from `peer`, runs the handler on the
/// message at `c`, and gives the reply at `peer`.
fn roundTrip(ms: *Menus, c: *dbus.Conn, peer: *dbus.Conn, member: []const u8, sig: []const u8, body: []const u8) !dbus.Message {
    _ = try peer.send(.{ .path = path, .interface = iface, .member = member, .signature = sig, .body = body });
    const m = try c.read(1000);
    defer m.deinit(testing.allocator);
    try testing.expect(ms.handle(testing.allocator, c, &m, 1));
    return peer.read(1000);
}

test "dbusmenu: a fake bus calls Event, AboutToShow, and GetLayout" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    defer for (fds) |fd| {
        _ = linux.close(fd);
    };
    var c: dbus.Conn = .{ .gpa = testing.allocator, .fd = fds[0] };
    var peer: dbus.Conn = .{ .gpa = testing.allocator, .fd = fds[1] };
    var ms: Menus = .{};
    defer ms.deinit(testing.allocator);
    testMenus(&ms);

    // Event (isvu): "clicked" on the check entry, with an empty data string.
    var w: dbus.Writer = .{ .gpa = testing.allocator };
    defer w.deinit();
    w.int(1027);
    w.string("clicked");
    w.variant("s");
    w.string("");
    w.uint(0);
    const r1 = try roundTrip(&ms, &c, &peer, "Event", "isvu", try w.bytes());
    defer r1.deinit(testing.allocator);
    try testing.expectEqual(dbus.MsgType.method_return, r1.type);
    try testing.expectEqual(@as(usize, 1), ms.actions.items.len);
    try testing.expectEqual(Action{ .menu = 1, .entry = 2, .action = .invoke }, ms.actions.items[0]);

    // A click on a disabled entry queues no action, and a bad id is an error.
    w.buf.clearRetainingCapacity();
    w.int(1028);
    w.string("clicked");
    w.variant("i");
    w.int(0);
    w.uint(0);
    const r2 = try roundTrip(&ms, &c, &peer, "Event", "isvu", try w.bytes());
    defer r2.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), ms.actions.items.len);
    w.buf.clearRetainingCapacity();
    w.int(5000);
    w.string("clicked");
    w.variant("s");
    w.string("");
    w.uint(0);
    const r3 = try roundTrip(&ms, &c, &peer, "Event", "isvu", try w.bytes());
    defer r3.deinit(testing.allocator);
    try testing.expectEqual(dbus.MsgType.@"error", r3.type);

    // AboutToShow of the cascade queues `opening` of menu 2.
    w.buf.clearRetainingCapacity();
    w.int(1029);
    const r4 = try roundTrip(&ms, &c, &peer, "AboutToShow", "i", try w.bytes());
    defer r4.deinit(testing.allocator);
    try testing.expectEqualStrings("b", r4.signature);
    try testing.expectEqual(Action{ .menu = 2, .entry = -1, .action = .opening }, ms.actions.items[1]);

    // GetLayout of the root to depth 0: the revision and the root item.
    w.buf.clearRetainingCapacity();
    w.int(0);
    w.int(0);
    const a = w.beginArray(4);
    w.endArray(a);
    const r5 = try roundTrip(&ms, &c, &peer, "GetLayout", "iias", try w.bytes());
    defer r5.deinit(testing.allocator);
    try testing.expectEqualStrings("u(ia{sv}av)", r5.signature);
    var rd = r5.reader();
    try testing.expectEqual(ms.revision, try rd.uint());
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(testing.allocator);
    try readItem(&rd, &out, 0);
    try testing.expectEqualStrings("0 children-display=submenu\n", out.items);
}
