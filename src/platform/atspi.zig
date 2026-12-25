//! Screen readers on Linux: the AT-SPI 2 interfaces over the
//! accessibility bus (`dbus.zig`), for the accessible nodes of the core
//! (`a11y.zig`, `Platform.AccessTree`).
//!
//! The session bus gives the address of the accessibility bus
//! (`org.a11y.Bus.GetAddress`). The bridge connects to it and calls
//! `Embed` of the registry with the path of its root, so a screen reader
//! such as Orca finds the app in the desktop. The root
//! (`/org/a11y/atspi/accessible/root`) is the application. Its children
//! are the windows, and each window has its nodes as a tree: the parent
//! of a node is the `parent` index of the list.
//!
//! The bridge keeps no copy of a tree. Each call reads the list of the
//! window again with the hook of the core, so the answers follow the
//! widgets. The path of a node has the index of its window and its id,
//! `/org/a11y/atspi/accessible/K_ID` (ID in hex), so it stays the same
//! while the widget lives. A node that is gone gives the state `defunct`.
//! A line of a drawn menu is a node too, below its menu.
//!
//! Each node has the interfaces `Accessible` and `Component`. A node with
//! a main action (a button, a check box, a radio button) has `Action`,
//! and a node with a text value (an entry, a combobox, a spinbox) has
//! `Text` for reading. A change of the keyboard focus sends the signals
//! `Focus` and `StateChanged` (`focused`), and a change of the window
//! with the keyboard sends `Activate` or `Deactivate` of the window.
//! Wayland gives no place of a window on the screen, so the extents of a
//! node are in the coordinates of its window for each kind of coordinates.
//!
//! The source of the interfaces is the XML of at-spi2-core and its
//! documents (docs/references/dbus.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const Window = plat.Window;

pub const root_path = "/org/a11y/atspi/accessible/root";
const node_prefix = "/org/a11y/atspi/accessible/";
const null_path = "/org/a11y/atspi/null";

/// The windows of the backend, in order: the main window first.
pub const Windows = struct {
    ctx: *anyopaque,
    list: *const fn (ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void,
    /// The title of a window, the name of its frame.
    title: *const fn (ctx: *anyopaque, w: *Window) []const u8,
    /// The window with the keyboard now, or null.
    active: *const fn (ctx: *anyopaque) ?*Window,
};

/// The role numbers of AT-SPI (`AtspiRole`) for the roles of the core.
pub fn roleNumber(role: []const u8, password: bool) u32 {
    const map = [_]struct { []const u8, u32 }{
        .{ "window", 23 }, // frame
        .{ "button", 43 }, // push button
        .{ "check box", 7 },
        .{ "combo box", 11 },
        .{ "text field", 79 }, // entry
        .{ "text area", 61 }, // text
        .{ "listbox", 31 }, // list
        .{ "menu", 33 },
        .{ "menu bar", 34 },
        .{ "menu item", 35 },
        .{ "check menu item", 8 },
        .{ "radio menu item", 45 },
        .{ "popup menu", 41 },
        .{ "progress bar", 42 },
        .{ "radio button", 44 },
        .{ "scroll bar", 48 },
        .{ "slider", 51 },
        .{ "spin button", 52 },
        .{ "tablist", 38 }, // page tab list
        .{ "label", 29 },
        .{ "tree", 65 },
        .{ "group", 39 }, // panel
        .{ "terminal", 60 },
        .{ "canvas", 6 },
        .{ "separator", 50 },
        .{ "status", 54 }, // status bar
        .{ "alert", 2 },
    };
    if (password and std.mem.eql(u8, role, "text field")) return 40;
    for (map) |m| if (std.mem.eql(u8, m[0], role)) return m[1];
    return 67; // unknown
}

/// The English name of a role number, for `GetRoleName`.
fn roleName(n: u32) []const u8 {
    return switch (n) {
        23 => "frame",
        54 => "status bar",
        2 => "alert",
        43 => "push button",
        7 => "check box",
        11 => "combo box",
        79 => "entry",
        61 => "text",
        31 => "list",
        33 => "menu",
        34 => "menu bar",
        35 => "menu item",
        8 => "check menu item",
        45 => "radio menu item",
        41 => "popup menu",
        42 => "progress bar",
        44 => "radio button",
        48 => "scroll bar",
        51 => "slider",
        52 => "spin button",
        38 => "page tab list",
        29 => "label",
        65 => "tree",
        39 => "panel",
        60 => "terminal",
        6 => "canvas",
        50 => "separator",
        40 => "password text",
        75 => "application",
        else => "unknown",
    };
}

/// The state bits of AT-SPI (`AtspiStateType`) that the bridge uses.
const State = struct {
    const active = 1;
    const checked = 4;
    const defunct = 6;
    const editable = 7;
    const enabled = 8;
    const focusable = 11;
    const focused = 12;
    const selectable = 22;
    const selected = 23;
    const sensitive = 24;
    const showing = 25;
    const single_line = 26;
    const multi_line = 17;
    const visible = 30;
};

fn focusableRole(role: []const u8) bool {
    const no = [_][]const u8{ "window", "label", "group", "separator", "progress bar", "scroll bar", "canvas", "menu bar" };
    for (no) |r| if (std.mem.eql(u8, r, role)) return false;
    return true;
}

fn hasAction(role: []const u8) bool {
    const yes = [_][]const u8{ "button", "check box", "radio button", "menu", "menu item", "check menu item", "radio menu item" };
    for (yes) |r| if (std.mem.eql(u8, r, role)) return true;
    return false;
}

/// The two words of `GetState` for a node.
pub fn stateBits(node: plat.AccessNode, active: bool, editable: ?bool) [2]u32 {
    var bits: u64 = 0;
    const set = struct {
        fn f(b: *u64, n: u6) void {
            b.* |= @as(u64, 1) << n;
        }
    }.f;
    set(&bits, State.showing);
    set(&bits, State.visible);
    if (!node.disabled) {
        set(&bits, State.enabled);
        set(&bits, State.sensitive);
    }
    const role = node.role;
    if (std.mem.eql(u8, role, "window")) {
        if (active) set(&bits, State.active);
    } else if (focusableRole(role)) set(&bits, State.focusable);
    if (node.focused) set(&bits, State.focused);
    const checks = [_][]const u8{ "check box", "radio button", "check menu item", "radio menu item" };
    if (for (checks) |r| {
        if (std.mem.eql(u8, r, role)) break true;
    } else false) {
        if (node.selected) set(&bits, State.checked);
    } else if (node.selected) {
        set(&bits, State.selectable);
        set(&bits, State.selected);
    }
    if (editable) |e| {
        if (e) set(&bits, State.editable);
        if (std.mem.eql(u8, role, "text area")) set(&bits, State.multi_line) else set(&bits, State.single_line);
    }
    return .{ @truncate(bits), @truncate(bits >> 32) };
}

/// The window index and the node id of a path, or null for another path.
pub fn parsePath(path: []const u8) ?struct { win: u32, id: u64 } {
    if (!std.mem.startsWith(u8, path, node_prefix)) return null;
    const rest = path[node_prefix.len..];
    const us = std.mem.indexOfScalar(u8, rest, '_') orelse return null;
    const k = std.fmt.parseInt(u32, rest[0..us], 10) catch return null;
    const id = std.fmt.parseInt(u64, rest[us + 1 ..], 16) catch return null;
    return .{ .win = k, .id = id };
}

pub fn writePath(buf: []u8, win: usize, id: u64) []const u8 {
    return std.fmt.bufPrint(buf, node_prefix ++ "{d}_{x}", .{ win, id }) catch unreachable;
}

pub const Bridge = struct {
    gpa: std.mem.Allocator,
    conn: *dbus.Conn,
    hook: plat.AccessTree,
    windows: Windows,
    /// The bus name and the path of the desktop, from `Embed`.
    desktop_name: []u8 = &.{},
    desktop_path: []u8 = &.{},
    /// The window with the keyboard, or null.
    active: ?*Window = null,
    /// The id that the registry gives the app with `Set` of `Id`.
    app_id: i32 = 0,

    /// Connects to the accessibility bus of `address` and embeds the
    /// root in the desktop of the registry.
    pub fn start(gpa: std.mem.Allocator, address: []const u8, hook: plat.AccessTree, windows: Windows) !*Bridge {
        const conn = try dbus.Conn.connect(gpa, address);
        errdefer conn.deinit();
        const b = try gpa.create(Bridge);
        errdefer gpa.destroy(b);
        b.* = .{ .gpa = gpa, .conn = conn, .hook = hook, .windows = windows, .active = windows.active(windows.ctx) };
        conn.objects = .{ .ctx = b, .call = handle };
        var w: dbus.Writer = .{ .gpa = gpa };
        defer w.deinit();
        w.beginStruct();
        w.string(conn.unique);
        w.string(root_path);
        const ans = try conn.call(.{ .destination = "org.a11y.atspi.Registry", .path = root_path, .interface = "org.a11y.atspi.Socket", .member = "Embed", .signature = "(so)", .body = try w.bytes() }, 3000);
        defer ans.deinit(gpa);
        var r = ans.reader();
        try r.alignTo(8);
        b.desktop_name = try gpa.dupe(u8, try r.string());
        b.desktop_path = gpa.dupe(u8, try r.string()) catch |e| {
            gpa.free(b.desktop_name);
            return e;
        };
        return b;
    }

    pub fn deinit(b: *Bridge) void {
        b.conn.deinit();
        b.gpa.free(b.desktop_name);
        b.gpa.free(b.desktop_path);
        b.gpa.destroy(b);
    }

    /// Reads and answers the messages that wait on the bus.
    pub fn onReadable(b: *Bridge) void {
        var n: u32 = 0;
        while (n < 64) : (n += 1) {
            const ready = b.conn.readable(0) catch return;
            if (!ready and n > 0) return;
            const m = b.conn.read(100) catch return;
            if (m.type == .signal) m.deinit(b.gpa) else b.conn.other(m);
        }
    }

    fn windowList(b: *Bridge, out: *std.ArrayListUnmanaged(*Window)) void {
        b.windows.list(b.windows.ctx, out, b.gpa);
    }

    /// The nodes of a window, in memory of `gpa`.
    fn nodesOf(b: *Bridge, win: *Window, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        b.hook.call(b.hook.ctx, win, b.gpa, out);
    }

    fn indexOfId(nodes: []const plat.AccessNode, id: u64) ?u32 {
        for (nodes, 0..) |n, i| if (n.id == id) return @intCast(i);
        return null;
    }

    /// The text value of a node, or null.
    fn valueOf(b: *Bridge, win: *Window, id: u64) ?plat.AccessValue {
        const f = b.hook.value orelse return null;
        return f(b.hook.ctx, win, id, b.gpa);
    }

    fn ref(w: *dbus.Writer, name: []const u8, path: []const u8) void {
        w.beginStruct();
        w.string(name);
        w.string(path);
    }

    /// The focus moved to the node `id` of `win`.
    pub fn focus(b: *Bridge, win: *Window, id: u64) void {
        const k = b.indexOfWindow(win) orelse return;
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, k, id);
        b.event(path, "org.a11y.atspi.Event.Object", "StateChanged", "focused", 1);
        b.event(path, "org.a11y.atspi.Event.Focus", "Focus", "", 0);
    }

    /// Says `text` with the `Announcement` event of AT-SPI 2.46 on the
    /// frame of `win` (ztk#2466): the first number is the politeness, 1
    /// polite or 2 assertive, and the variant is the text.
    pub fn announce(b: *Bridge, win: *Window, text: []const u8, politeness: plat.Politeness) void {
        const k = b.indexOfWindow(win) orelse return;
        var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
        defer nodes.deinit(b.gpa);
        b.nodesOf(win, &nodes);
        if (nodes.items.len == 0) return;
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, k, nodes.items[0].id);
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        writeAnnouncement(&w, text, politeness);
        _ = b.conn.send(.{ .type = .signal, .path = path, .interface = "org.a11y.atspi.Event.Object", .member = "Announcement", .signature = "siiva{sv}", .body = w.bytes() catch return }) catch {};
    }

    /// A window got or lost the keyboard.
    pub fn activate(b: *Bridge, win: *Window, on: bool) void {
        if (on) b.active = win else if (b.active == win) b.active = null;
        const k = b.indexOfWindow(win) orelse return;
        var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
        defer nodes.deinit(b.gpa);
        b.nodesOf(win, &nodes);
        if (nodes.items.len == 0) return;
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, k, nodes.items[0].id);
        b.event(path, "org.a11y.atspi.Event.Window", if (on) "Activate" else "Deactivate", "", 0);
        b.event(path, "org.a11y.atspi.Event.Object", "StateChanged", "active", @intFromBool(on));
    }

    fn indexOfWindow(b: *Bridge, win: *Window) ?usize {
        var wins: std.ArrayListUnmanaged(*Window) = .empty;
        defer wins.deinit(b.gpa);
        b.windowList(&wins);
        for (wins.items, 0..) |x, k| if (x == win) return k;
        return null;
    }

    /// An event signal: `siiva{sv}`, the detail, two numbers, a variant
    /// (an int 0), and no properties.
    fn event(b: *Bridge, path: []const u8, iface: []const u8, member: []const u8, detail: []const u8, d1: i32) void {
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        writeEvent(&w, detail, d1);
        _ = b.conn.send(.{ .type = .signal, .path = path, .interface = iface, .member = member, .signature = "siiva{sv}", .body = w.bytes() catch return }) catch {};
    }

    /// Answers one method call. False for a path that is not ours.
    fn handle(ctx: *anyopaque, c: *dbus.Conn, msg: *const dbus.Message) bool {
        const b: *Bridge = @ptrCast(@alignCast(ctx));
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        if (std.mem.eql(u8, msg.path, root_path)) {
            b.handleRoot(c, msg, &w);
            return true;
        }
        // The cache of the app: empty, so a client asks each object.
        if (std.mem.eql(u8, msg.path, "/org/a11y/atspi/cache")) {
            if (eq(msg.member, "GetItems")) {
                const a = w.beginArray(8);
                w.endArray(a);
                reply(c, msg, &w, "a((so)(so)(so)iiassusau)");
            } else c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
            return true;
        }
        const p = parsePath(msg.path) orelse return false;
        var wins: std.ArrayListUnmanaged(*Window) = .empty;
        defer wins.deinit(b.gpa);
        b.windowList(&wins);
        var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
        defer nodes.deinit(b.gpa);
        const win: ?*Window = if (p.win < wins.items.len) wins.items[p.win] else null;
        if (win) |x| b.nodesOf(x, &nodes);
        const idx: ?u32 = indexOfId(nodes.items, p.id);
        b.handleNode(c, msg, &w, p.win, win, nodes.items, idx);
        return true;
    }

    fn eq(a: []const u8, x: []const u8) bool {
        return std.mem.eql(u8, a, x);
    }

    fn reply(c: *dbus.Conn, msg: *const dbus.Message, w: *dbus.Writer, sig: []const u8) void {
        c.sendReply(msg, sig, w.bytes() catch return);
    }

    fn handleRoot(b: *Bridge, c: *dbus.Conn, msg: *const dbus.Message, w: *dbus.Writer) void {
        const m = msg.member;
        var wins: std.ArrayListUnmanaged(*Window) = .empty;
        defer wins.deinit(b.gpa);
        b.windowList(&wins);
        var buf: [96]u8 = undefined;
        if (eq(msg.interface, "org.freedesktop.DBus.Properties")) {
            var r = msg.reader();
            const iface = r.string() catch "";
            if (eq(m, "Set")) {
                const prop = r.string() catch "";
                if (eq(prop, "Id")) {
                    _ = r.signature() catch {};
                    b.app_id = @bitCast(r.uint() catch 0);
                }
                return reply(c, msg, w, "");
            }
            if (eq(m, "Get")) {
                const prop = r.string() catch "";
                if (!b.rootProp(w, wins.items, iface, prop)) return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownProperty");
                return reply(c, msg, w, "v");
            }
            if (eq(m, "GetAll")) {
                const a = w.beginArray(8);
                const names: []const []const u8 = if (eq(iface, "org.a11y.atspi.Application")) &.{ "ToolkitName", "Version", "AtspiVersion", "Id" } else &.{ "Name", "Description", "Parent", "ChildCount", "Locale", "AccessibleId" };
                for (names) |n| {
                    w.beginStruct();
                    w.string(n);
                    _ = b.rootProp(w, wins.items, iface, n);
                }
                w.endArray(a);
                return reply(c, msg, w, "a{sv}");
            }
            return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
        }
        if (eq(m, "GetChildren")) {
            const a = w.beginArray(8);
            for (wins.items, 0..) |x, k| {
                var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
                defer nodes.deinit(b.gpa);
                b.nodesOf(x, &nodes);
                if (nodes.items.len > 0) ref(w, c.unique, writePath(&buf, k, nodes.items[0].id));
            }
            w.endArray(a);
            return reply(c, msg, w, "a(so)");
        }
        if (eq(m, "GetChildAtIndex")) {
            var r = msg.reader();
            const i = r.uint() catch 0;
            if (i < wins.items.len) {
                var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
                defer nodes.deinit(b.gpa);
                b.nodesOf(wins.items[i], &nodes);
                if (nodes.items.len > 0) {
                    ref(w, c.unique, writePath(&buf, i, nodes.items[0].id));
                    return reply(c, msg, w, "(so)");
                }
            }
            ref(w, "", null_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetIndexInParent")) {
            w.int(-1);
            return reply(c, msg, w, "i");
        }
        if (eq(m, "GetRole")) {
            w.uint(75);
            return reply(c, msg, w, "u");
        }
        if (eq(m, "GetRoleName") or eq(m, "GetLocalizedRoleName")) {
            w.string("application");
            return reply(c, msg, w, "s");
        }
        if (eq(m, "GetState")) {
            const a = w.beginArray(4);
            w.uint(0);
            w.uint(0);
            w.endArray(a);
            return reply(c, msg, w, "au");
        }
        if (eq(m, "GetAttributes")) {
            const a = w.beginArray(8);
            w.beginStruct();
            w.string("toolkit");
            w.string("ztk");
            w.endArray(a);
            return reply(c, msg, w, "a{ss}");
        }
        if (eq(m, "GetApplication")) {
            ref(w, c.unique, root_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetInterfaces")) {
            const a = w.beginArray(4);
            w.string("org.a11y.atspi.Accessible");
            w.string("org.a11y.atspi.Application");
            w.endArray(a);
            return reply(c, msg, w, "as");
        }
        if (eq(m, "GetRelationSet")) {
            const a = w.beginArray(8);
            w.endArray(a);
            return reply(c, msg, w, "a(ua(so))");
        }
        if (eq(m, "GetLocale")) {
            w.string("C");
            return reply(c, msg, w, "s");
        }
        c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
    }

    /// A property of the root as a variant. False for an unknown one.
    fn rootProp(b: *Bridge, w: *dbus.Writer, wins: []const *Window, iface: []const u8, prop: []const u8) bool {
        _ = iface;
        if (eq(prop, "Name")) {
            w.variant("s");
            w.string("ztk");
        } else if (eq(prop, "Description") or eq(prop, "AccessibleId")) {
            w.variant("s");
            w.string("");
        } else if (eq(prop, "Locale")) {
            w.variant("s");
            w.string("C");
        } else if (eq(prop, "Parent")) {
            w.variant("(so)");
            ref(w, b.desktop_name, b.desktop_path);
        } else if (eq(prop, "ChildCount")) {
            w.variant("i");
            w.int(@intCast(wins.len));
        } else if (eq(prop, "ToolkitName")) {
            w.variant("s");
            w.string("ztk");
        } else if (eq(prop, "Version")) {
            w.variant("s");
            w.string("1");
        } else if (eq(prop, "AtspiVersion")) {
            w.variant("s");
            w.string("2.1");
        } else if (eq(prop, "Id")) {
            w.variant("i");
            w.int(b.app_id);
        } else return false;
        return true;
    }

    fn childCount(nodes: []const plat.AccessNode, idx: u32) i32 {
        var n: i32 = 0;
        for (nodes) |x| if (x.parent == idx) {
            n += 1;
        };
        return n;
    }

    fn handleNode(b: *Bridge, c: *dbus.Conn, msg: *const dbus.Message, w: *dbus.Writer, k: u32, win: ?*Window, nodes: []const plat.AccessNode, idx: ?u32) void {
        const m = msg.member;
        var buf: [96]u8 = undefined;
        const iface = msg.interface;
        // A node that is gone: only its state, `defunct`.
        const i = idx orelse {
            if (eq(m, "GetState")) {
                const a = w.beginArray(4);
                w.uint(@as(u32, 1) << State.defunct);
                w.uint(0);
                w.endArray(a);
                return reply(c, msg, w, "au");
            }
            return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownObject");
        };
        const x = win.?;
        const node = nodes[i];
        const value = if (hasText(node.role)) b.valueOf(x, node.id) else null;
        defer if (value) |v| b.gpa.free(v.text);
        if (eq(iface, "org.freedesktop.DBus.Properties")) {
            var r = msg.reader();
            const pi = r.string() catch "";
            if (eq(m, "Set")) return reply(c, msg, w, "");
            if (eq(m, "Get")) {
                const prop = r.string() catch "";
                if (!b.nodeProp(w, c, k, nodes, i, value, prop)) return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownProperty");
                return reply(c, msg, w, "v");
            }
            if (eq(m, "GetAll")) {
                const a = w.beginArray(8);
                const names: []const []const u8 = if (eq(pi, "org.a11y.atspi.Action"))
                    &.{"NActions"}
                else if (eq(pi, "org.a11y.atspi.Text"))
                    &.{ "CharacterCount", "CaretOffset" }
                else if (eq(pi, "org.a11y.atspi.Component"))
                    &.{}
                else
                    &.{ "Name", "Description", "Parent", "ChildCount", "Locale", "AccessibleId" };
                for (names) |n| {
                    w.beginStruct();
                    w.string(n);
                    _ = b.nodeProp(w, c, k, nodes, i, value, n);
                }
                w.endArray(a);
                return reply(c, msg, w, "a{sv}");
            }
            return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
        }
        if (eq(m, "GetChildren")) {
            const a = w.beginArray(8);
            for (nodes) |n| if (n.parent == i) ref(w, c.unique, writePath(&buf, k, n.id));
            w.endArray(a);
            return reply(c, msg, w, "a(so)");
        }
        if (eq(m, "GetChildAtIndex")) {
            var r = msg.reader();
            const want = r.uint() catch 0;
            var seen: u32 = 0;
            for (nodes) |n| if (n.parent == i) {
                if (seen == want) {
                    ref(w, c.unique, writePath(&buf, k, n.id));
                    return reply(c, msg, w, "(so)");
                }
                seen += 1;
            };
            ref(w, "", null_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetIndexInParent")) {
            var pos: i32 = @intCast(k);
            if (node.parent) |p| {
                pos = 0;
                for (nodes[0..i]) |n| if (n.parent == p) {
                    pos += 1;
                };
            }
            w.int(pos);
            return reply(c, msg, w, "i");
        }
        const password = if (value) |v| v.password else false;
        const role = roleNumber(node.role, password);
        if (eq(m, "GetRole")) {
            w.uint(role);
            return reply(c, msg, w, "u");
        }
        if (eq(m, "GetRoleName") or eq(m, "GetLocalizedRoleName")) {
            w.string(roleName(role));
            return reply(c, msg, w, "s");
        }
        if (eq(m, "GetState")) {
            const editable: ?bool = if (value) |v| !v.read_only else null;
            const bits = stateBits(node, b.active == x, editable);
            const a = w.beginArray(4);
            w.uint(bits[0]);
            w.uint(bits[1]);
            w.endArray(a);
            return reply(c, msg, w, "au");
        }
        if (eq(m, "GetAttributes")) {
            const a = w.beginArray(8);
            w.beginStruct();
            w.string("toolkit");
            w.string("ztk");
            // A live region (ztk#2466), with the attributes of a live
            // region of the web that Orca reads.
            if (node.live != .off) {
                w.beginStruct();
                w.string("live");
                w.string(@tagName(node.live));
                w.beginStruct();
                w.string("container-live");
                w.string(@tagName(node.live));
            }
            w.endArray(a);
            return reply(c, msg, w, "a{ss}");
        }
        if (eq(m, "GetApplication")) {
            ref(w, c.unique, root_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetInterfaces")) {
            const a = w.beginArray(4);
            w.string("org.a11y.atspi.Accessible");
            w.string("org.a11y.atspi.Component");
            if (hasAction(node.role)) w.string("org.a11y.atspi.Action");
            if (value != null) w.string("org.a11y.atspi.Text");
            w.endArray(a);
            return reply(c, msg, w, "as");
        }
        if (eq(m, "GetRelationSet")) {
            const a = w.beginArray(8);
            w.endArray(a);
            return reply(c, msg, w, "a(ua(so))");
        }
        if (eq(m, "GetLocale")) {
            w.string("C");
            return reply(c, msg, w, "s");
        }
        // Component.
        if (eq(m, "GetExtents")) {
            w.beginStruct();
            w.int(node.rect.x);
            w.int(node.rect.y);
            w.int(node.rect.w);
            w.int(node.rect.h);
            return reply(c, msg, w, "(iiii)");
        }
        if (eq(m, "GetPosition") or eq(m, "GetSize")) {
            w.beginStruct();
            if (eq(m, "GetPosition")) {
                w.int(node.rect.x);
                w.int(node.rect.y);
            } else {
                w.int(node.rect.w);
                w.int(node.rect.h);
            }
            return reply(c, msg, w, "(ii)");
        }
        if (eq(m, "Contains")) {
            var r = msg.reader();
            const px: i32 = @bitCast(r.uint() catch 0);
            const py: i32 = @bitCast(r.uint() catch 0);
            const rc = node.rect;
            w.boolean(px >= rc.x and py >= rc.y and px < rc.x + rc.w and py < rc.y + rc.h);
            return reply(c, msg, w, "b");
        }
        if (eq(m, "GetAccessibleAtPoint")) {
            var r = msg.reader();
            const px: i32 = @bitCast(r.uint() catch 0);
            const py: i32 = @bitCast(r.uint() catch 0);
            // The deepest node at the point: the last one in tree order.
            var hit: ?u64 = null;
            for (nodes) |n| {
                const rc = n.rect;
                if (px >= rc.x and py >= rc.y and px < rc.x + rc.w and py < rc.y + rc.h) hit = n.id;
            }
            if (hit) |h| ref(w, c.unique, writePath(&buf, k, h)) else ref(w, "", null_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetLayer")) {
            w.uint(if (node.parent == null) 7 else 3);
            return reply(c, msg, w, "u");
        }
        if (eq(m, "GetAlpha")) {
            w.alignTo(8);
            w.raw(&@as([8]u8, @bitCast(@as(f64, 1))));
            return reply(c, msg, w, "d");
        }
        if (eq(m, "GrabFocus") or eq(m, "ScrollTo") or eq(m, "ScrollToPoint") or eq(m, "SetExtents") or eq(m, "SetPosition") or eq(m, "SetSize")) {
            w.boolean(false);
            return reply(c, msg, w, "b");
        }
        // Action.
        if (eq(m, "GetName") or eq(m, "GetLocalizedName")) {
            w.string(if (eq(node.role, "button")) "press" else "click");
            return reply(c, msg, w, "s");
        }
        if (eq(m, "GetDescription") or eq(m, "GetKeyBinding")) {
            w.string("");
            return reply(c, msg, w, "s");
        }
        if (eq(m, "GetActions")) {
            const a = w.beginArray(8);
            if (hasAction(node.role)) {
                w.beginStruct();
                w.string(if (eq(node.role, "button")) "press" else "click");
                w.string("");
                w.string("");
            }
            w.endArray(a);
            return reply(c, msg, w, "a(sss)");
        }
        if (eq(m, "DoAction")) {
            const ok = hasAction(node.role) and if (b.hook.act) |f| f(b.hook.ctx, x, node.id) else false;
            w.boolean(ok);
            return reply(c, msg, w, "b");
        }
        // Text, for reading.
        if (value) |v| {
            const chars: i32 = @intCast(std.unicode.utf8CountCodepoints(v.text) catch v.text.len);
            if (eq(m, "GetText")) {
                var r = msg.reader();
                const s: i32 = @bitCast(r.uint() catch 0);
                const e: i32 = @bitCast(r.uint() catch 0);
                w.string(codepointSlice(v.text, s, if (e < 0) chars else e));
                return reply(c, msg, w, "s");
            }
            if (eq(m, "GetStringAtOffset") or eq(m, "GetTextAtOffset") or eq(m, "GetTextBeforeOffset") or eq(m, "GetTextAfterOffset")) {
                // The whole value is one line.
                w.string(v.text);
                w.int(0);
                w.int(chars);
                const sig: []const u8 = if (eq(m, "GetStringAtOffset")) "(sii)" else "sii";
                if (sig[0] == '(') {
                    var w2: dbus.Writer = .{ .gpa = b.gpa };
                    defer w2.deinit();
                    w2.beginStruct();
                    w2.string(v.text);
                    w2.int(0);
                    w2.int(chars);
                    return reply(c, msg, &w2, sig);
                }
                return reply(c, msg, w, sig);
            }
            if (eq(m, "GetCharacterAtOffset")) {
                var r = msg.reader();
                const off: i32 = @bitCast(r.uint() catch 0);
                const s = codepointSlice(v.text, off, off + 1);
                const cp: i32 = if (s.len > 0) @intCast(std.unicode.utf8Decode(s) catch 0) else 0;
                w.int(cp);
                return reply(c, msg, w, "i");
            }
            if (eq(m, "GetNSelections")) {
                w.int(0);
                return reply(c, msg, w, "i");
            }
            if (eq(m, "GetSelection")) {
                w.int(0);
                w.int(0);
                return reply(c, msg, w, "ii");
            }
            if (eq(m, "GetAttributeRun") or eq(m, "GetDefaultAttributeSet") or eq(m, "GetAttributes")) {
                const a = w.beginArray(8);
                w.endArray(a);
                if (eq(m, "GetAttributeRun")) {
                    w.int(0);
                    w.int(chars);
                    return reply(c, msg, w, "a{ss}ii");
                }
                return reply(c, msg, w, "a{ss}");
            }
        }
        c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
    }

    fn frameTitle(b: *Bridge, k: u32) []const u8 {
        var wins: std.ArrayListUnmanaged(*Window) = .empty;
        defer wins.deinit(b.gpa);
        b.windowList(&wins);
        if (k >= wins.items.len) return "";
        return b.windows.title(b.windows.ctx, wins.items[k]);
    }

    fn hasText(role: []const u8) bool {
        return eq(role, "text field") or eq(role, "combo box") or eq(role, "spin button") or eq(role, "text area");
    }

    fn nodeProp(b: *Bridge, w: *dbus.Writer, c: *dbus.Conn, k: u32, nodes: []const plat.AccessNode, i: u32, value: ?plat.AccessValue, prop: []const u8) bool {
        const node = nodes[i];
        var buf: [96]u8 = undefined;
        if (eq(prop, "Name")) {
            w.variant("s");
            w.string(if (node.parent == null and node.name.len == 0) b.frameTitle(k) else node.name);
        } else if (eq(prop, "Description")) {
            w.variant("s");
            w.string(node.description);
        } else if (eq(prop, "AccessibleId") or eq(prop, "HelpText")) {
            w.variant("s");
            w.string("");
        } else if (eq(prop, "Locale")) {
            w.variant("s");
            w.string("C");
        } else if (eq(prop, "Parent")) {
            w.variant("(so)");
            if (node.parent) |p| ref(w, c.unique, writePath(&buf, k, nodes[p].id)) else ref(w, c.unique, root_path);
        } else if (eq(prop, "ChildCount")) {
            w.variant("i");
            w.int(childCount(nodes, i));
        } else if (eq(prop, "NActions")) {
            w.variant("i");
            w.int(@intFromBool(hasAction(node.role)));
        } else if (eq(prop, "CharacterCount")) {
            const v = value orelse return false;
            w.variant("i");
            w.int(@intCast(std.unicode.utf8CountCodepoints(v.text) catch v.text.len));
        } else if (eq(prop, "CaretOffset")) {
            if (value == null) return false;
            w.variant("i");
            w.int(0);
        } else return false;
        return true;
    }
};

/// The event body `siiva{sv}`.
pub fn writeEvent(w: *dbus.Writer, detail: []const u8, d1: i32) void {
    w.string(detail);
    w.int(d1);
    w.int(0);
    w.variant("i");
    w.int(0);
    const a = w.beginArray(8);
    w.endArray(a);
}

/// The body `siiva{sv}` of an announcement: no detail, the politeness,
/// 0, the text, and no properties.
pub fn writeAnnouncement(w: *dbus.Writer, text: []const u8, politeness: plat.Politeness) void {
    w.string("");
    w.int(@backingInt(politeness));
    w.int(0);
    w.variant("s");
    w.string(text);
    const a = w.beginArray(8);
    w.endArray(a);
}

/// The bytes of the code points from `s` to `e` of a UTF-8 text.
fn codepointSlice(text: []const u8, s: i32, e: i32) []const u8 {
    if (e <= s or s < 0) return "";
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    var n: i32 = 0;
    var start: usize = text.len;
    var end: usize = text.len;
    while (true) {
        if (n == s) start = it.i;
        if (n == e) {
            end = it.i;
            break;
        }
        if (it.nextCodepointSlice() == null) break;
        n += 1;
    }
    if (start > end) return "";
    return text[start..end];
}

/// The address of the accessibility bus from the session bus, or null.
pub fn busAddress(gpa: std.mem.Allocator, session: *dbus.Conn) ?[]u8 {
    const ans = session.call(.{ .destination = "org.a11y.Bus", .path = "/org/a11y/bus", .interface = "org.a11y.Bus", .member = "GetAddress" }, 2000) catch return null;
    defer ans.deinit(gpa);
    var r = ans.reader();
    const s = r.string() catch return null;
    return gpa.dupe(u8, s) catch null;
}

/// True when a screen reader or another client asked for accessibility:
/// the property `IsEnabled` or `ScreenReaderEnabled` of `org.a11y.Status`.
pub fn enabled(gpa: std.mem.Allocator, session: *dbus.Conn) bool {
    for ([_][]const u8{ "IsEnabled", "ScreenReaderEnabled" }) |prop| {
        var w: dbus.Writer = .{ .gpa = gpa };
        defer w.deinit();
        w.string("org.a11y.Status");
        w.string(prop);
        const ans = session.call(.{ .destination = "org.a11y.Bus", .path = "/org/a11y/bus", .interface = "org.freedesktop.DBus.Properties", .member = "Get", .signature = "ss", .body = w.bytes() catch return false }, 2000) catch continue;
        defer ans.deinit(gpa);
        var r = ans.reader();
        const sig = r.signature() catch continue;
        if (std.mem.eql(u8, sig, "b") and (r.boolean() catch false)) return true;
    }
    return false;
}

/// The match rule for a change of `org.a11y.Status`.
pub const status_rule = "type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='/org/a11y/bus'";

/// True for a `PropertiesChanged` signal that turns accessibility on.
pub fn statusOn(body: []const u8) bool {
    var r: dbus.Reader = .{ .data = body };
    const iface = r.string() catch return false;
    if (!std.mem.eql(u8, iface, "org.a11y.Status")) return false;
    const end = r.beginArray(8) catch return false;
    while (r.pos < end) {
        r.alignTo(8) catch return false;
        _ = r.string() catch return false;
        const sig = r.signature() catch return false;
        if (!std.mem.eql(u8, sig, "b")) return false;
        if (r.boolean() catch false) return true;
    }
    return false;
}

const t = std.testing;

test "atspi: the roles and the states of nodes" {
    try t.expectEqual(@as(u32, 43), roleNumber("button", false));
    try t.expectEqual(@as(u32, 79), roleNumber("text field", false));
    try t.expectEqual(@as(u32, 40), roleNumber("text field", true));
    try t.expectEqual(@as(u32, 67), roleNumber("gauge", false));
    try t.expectEqual(@as(u32, 34), roleNumber("menu bar", false));
    try t.expectEqual(@as(u32, 35), roleNumber("menu item", false));
    try t.expect(hasAction("menu item") and !hasAction("popup menu"));
    const box: plat.AccessNode = .{ .id = 1, .role = "check box", .name = "Wrap", .rect = .{}, .parent = 0, .selected = true, .focused = true };
    const s = stateBits(box, false, null);
    const bit = struct {
        fn on(b: [2]u32, n: u5) bool {
            return b[0] & (@as(u32, 1) << n) != 0;
        }
    }.on;
    try t.expect(bit(s, State.checked) and bit(s, State.focused) and bit(s, State.focusable) and bit(s, State.enabled));
    try t.expect(!bit(s, State.selected));
    const off: plat.AccessNode = .{ .id = 2, .role = "text field", .name = "", .rect = .{}, .parent = 0, .disabled = true };
    const s2 = stateBits(off, false, true);
    try t.expect(!bit(s2, State.enabled) and bit(s2, State.editable) and bit(s2, State.single_line));
    const frame: plat.AccessNode = .{ .id = 3, .role = "window", .name = "Notes", .rect = .{}, .parent = null };
    try t.expect(bit(stateBits(frame, true, null), State.active));
    try t.expect(!bit(stateBits(frame, true, null), State.focusable));
}

test "atspi: a node path gives its window and its id back" {
    var buf: [96]u8 = undefined;
    const p = writePath(&buf, 2, 0xdeadbeef01);
    try t.expectEqualStrings("/org/a11y/atspi/accessible/2_deadbeef01", p);
    const got = parsePath(p).?;
    try t.expectEqual(@as(u32, 2), got.win);
    try t.expectEqual(@as(u64, 0xdeadbeef01), got.id);
    try t.expect(parsePath(root_path) == null);
    try t.expect(parsePath("/org/a11y/atspi/accessible/x_1") == null);
}

test "atspi: the code points of a text" {
    try t.expectEqualStrings("é€", codepointSlice("aé€b", 1, 3));
    try t.expectEqualStrings("", codepointSlice("ab", 2, 1));
    try t.expectEqualStrings("ab", codepointSlice("ab", 0, 2));
}

test "atspi: a status change turns accessibility on" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.a11y.Status");
    const a = w.beginArray(8);
    w.dictBool("ScreenReaderEnabled", true);
    w.endArray(a);
    const b = w.beginArray(4);
    w.endArray(b);
    try t.expect(statusOn(try w.bytes()));
}

/// A core with one window: the window, a button, and an entry.
const FakeCore = struct {
    pressed: u32 = 0,

    fn nodes(_: *anyopaque, _: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        out.append(gpa, .{ .id = 1, .role = "window", .name = "", .rect = .{ .w = 200, .h = 100 }, .parent = null }) catch {};
        out.append(gpa, .{ .id = 2, .role = "button", .name = "Save", .description = "Writes the notes", .rect = .{ .x = 10, .y = 10, .w = 60, .h = 24 }, .parent = 0 }) catch {};
        out.append(gpa, .{ .id = 3, .role = "text field", .name = "", .rect = .{ .x = 10, .y = 40, .w = 120, .h = 24 }, .parent = 0, .focused = true }) catch {};
        out.append(gpa, .{ .id = 4, .role = "status", .name = "Saved", .rect = .{ .x = 10, .y = 70, .w = 120, .h = 20 }, .parent = 0, .live = .polite }) catch {};
    }
    fn act(ctx: *anyopaque, _: *Window, id: u64) bool {
        const f: *FakeCore = @ptrCast(@alignCast(ctx));
        if (id == 2) f.pressed += 1;
        return id == 2;
    }
    fn value(_: *anyopaque, _: *Window, id: u64, gpa: std.mem.Allocator) ?plat.AccessValue {
        if (id != 3) return null;
        return .{ .text = gpa.dupe(u8, "Ada") catch return null };
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        out.append(gpa, @ptrCast(@alignCast(ctx))) catch {};
    }
    fn title(_: *anyopaque, _: *Window) []const u8 {
        return "Notes";
    }
    fn none(_: *anyopaque) ?*Window {
        return null;
    }
};

/// Sends one call from `client` and gives the reply that the bridge
/// writes on `server`.
fn ask(client: *dbus.Conn, server: *dbus.Conn, path: []const u8, iface: []const u8, member: []const u8, sig: []const u8, body: []const u8) !dbus.Message {
    _ = try client.send(.{ .destination = ":1.1", .path = path, .interface = iface, .member = member, .signature = sig, .body = body });
    server.other(try server.read(1000));
    return client.read(1000);
}

test "atspi: the bridge answers the calls of a screen reader" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    defer _ = linux.close(fds[0]);
    defer _ = linux.close(fds[1]);
    var server: dbus.Conn = .{ .gpa = t.allocator, .fd = fds[0], .unique = @constCast(":1.1") };
    var client: dbus.Conn = .{ .gpa = t.allocator, .fd = fds[1] };
    var core: FakeCore = .{};
    var win: Window = .{ .size = .{ .w = 200, .h = 100 } };
    var b: Bridge = .{ .gpa = t.allocator, .conn = &server, .hook = .{ .ctx = &core, .call = FakeCore.nodes, .act = FakeCore.act, .value = FakeCore.value }, .windows = .{ .ctx = &win, .list = FakeCore.list, .title = FakeCore.title, .active = FakeCore.none } };
    server.objects = .{ .ctx = &b, .call = Bridge.handle };
    defer server.pending.deinit(t.allocator);
    defer client.pending.deinit(t.allocator);

    // The root has one child: the frame of the window.
    const kids = try ask(&client, &server, root_path, "org.a11y.atspi.Accessible", "GetChildren", "", "");
    defer kids.deinit(t.allocator);
    try t.expectEqualStrings("a(so)", kids.signature);
    var r = kids.reader();
    const end = try r.beginArray(8);
    try t.expect(r.pos < end);
    try r.alignTo(8);
    try t.expectEqualStrings(":1.1", try r.string());
    try t.expectEqualStrings("/org/a11y/atspi/accessible/0_1", try r.string());

    // The frame has the title of the window as its name.
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.a11y.atspi.Accessible");
    w.string("Name");
    const name = try ask(&client, &server, "/org/a11y/atspi/accessible/0_1", "org.freedesktop.DBus.Properties", "Get", "ss", try w.bytes());
    defer name.deinit(t.allocator);
    var rn = name.reader();
    try t.expectEqualStrings("s", try rn.signature());
    try t.expectEqualStrings("Notes", try rn.string());

    // The button gives its description.
    var wd: dbus.Writer = .{ .gpa = t.allocator };
    defer wd.deinit();
    wd.string("org.a11y.atspi.Accessible");
    wd.string("Description");
    const desc = try ask(&client, &server, "/org/a11y/atspi/accessible/0_2", "org.freedesktop.DBus.Properties", "Get", "ss", try wd.bytes());
    defer desc.deinit(t.allocator);
    var rdesc = desc.reader();
    try t.expectEqualStrings("s", try rdesc.signature());
    try t.expectEqualStrings("Writes the notes", try rdesc.string());

    // The button is a push button, and its action presses it.
    const role = try ask(&client, &server, "/org/a11y/atspi/accessible/0_2", "org.a11y.atspi.Accessible", "GetRole", "", "");
    defer role.deinit(t.allocator);
    var rr = role.reader();
    try t.expectEqual(@as(u32, 43), try rr.uint());
    var wa: dbus.Writer = .{ .gpa = t.allocator };
    defer wa.deinit();
    wa.int(0);
    const done = try ask(&client, &server, "/org/a11y/atspi/accessible/0_2", "org.a11y.atspi.Action", "DoAction", "i", try wa.bytes());
    defer done.deinit(t.allocator);
    var rd = done.reader();
    try t.expect(try rd.boolean());
    try t.expectEqual(@as(u32, 1), core.pressed);

    // The entry gives its text.
    var wt: dbus.Writer = .{ .gpa = t.allocator };
    defer wt.deinit();
    wt.int(0);
    wt.int(-1);
    const text = try ask(&client, &server, "/org/a11y/atspi/accessible/0_3", "org.a11y.atspi.Text", "GetText", "ii", try wt.bytes());
    defer text.deinit(t.allocator);
    var rt = text.reader();
    try t.expectEqualStrings("Ada", try rt.string());

    // A node that is gone is defunct.
    const gone = try ask(&client, &server, "/org/a11y/atspi/accessible/0_9", "org.a11y.atspi.Accessible", "GetState", "", "");
    defer gone.deinit(t.allocator);
    var rg = gone.reader();
    _ = try rg.beginArray(4);
    try t.expectEqual(@as(u32, 1) << State.defunct, try rg.uint());
}

test "atspi: a live region has its role and its attributes, and an announcement is a signal (ztk#2466)" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    defer _ = linux.close(fds[0]);
    defer _ = linux.close(fds[1]);
    var server: dbus.Conn = .{ .gpa = t.allocator, .fd = fds[0], .unique = @constCast(":1.1") };
    var client: dbus.Conn = .{ .gpa = t.allocator, .fd = fds[1] };
    var core: FakeCore = .{};
    var win: Window = .{ .size = .{ .w = 200, .h = 100 } };
    var b: Bridge = .{ .gpa = t.allocator, .conn = &server, .hook = .{ .ctx = &core, .call = FakeCore.nodes, .act = FakeCore.act, .value = FakeCore.value }, .windows = .{ .ctx = &win, .list = FakeCore.list, .title = FakeCore.title, .active = FakeCore.none } };
    server.objects = .{ .ctx = &b, .call = Bridge.handle };
    defer server.pending.deinit(t.allocator);
    defer client.pending.deinit(t.allocator);

    // The status is a status bar.
    const role = try ask(&client, &server, "/org/a11y/atspi/accessible/0_4", "org.a11y.atspi.Accessible", "GetRole", "", "");
    defer role.deinit(t.allocator);
    var rr = role.reader();
    try t.expectEqual(@as(u32, 54), try rr.uint());

    // Its attributes say that it is a polite live region.
    const attrs = try ask(&client, &server, "/org/a11y/atspi/accessible/0_4", "org.a11y.atspi.Accessible", "GetAttributes", "", "");
    defer attrs.deinit(t.allocator);
    var ra = attrs.reader();
    const end = try ra.beginArray(8);
    var live: []const u8 = "";
    while (ra.pos < end) {
        try ra.alignTo(8);
        const k = try ra.string();
        const v = try ra.string();
        if (std.mem.eql(u8, k, "container-live")) live = v;
    }
    try t.expectEqualStrings("polite", live);

    // An announcement goes to the frame of the window, assertive is 2.
    b.announce(&win, "Disk full", .assertive);
    const sig = try client.read(1000);
    defer sig.deinit(t.allocator);
    try t.expectEqualStrings("Announcement", sig.member);
    try t.expectEqualStrings("/org/a11y/atspi/accessible/0_1", sig.path);
    var rs = sig.reader();
    try t.expectEqualStrings("", try rs.string());
    try t.expectEqual(@as(u32, 2), try rs.uint());
}
