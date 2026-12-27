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
//! `update` compares the windows of the backend with the list `shown`. A
//! new window that the core knows and that is not withdrawn gets the next
//! number, and the signals `ChildrenChanged` (`add`) of the root and
//! `Create`. A window that closed or was withdrawn gets `Destroy` and
//! `ChildrenChanged` (`remove`), and its number does not come again: a
//! reader keeps the path of an object, and a path must not mean another
//! window later. A toplevel that is a dialog has the role `dialog`, as a
//! reader says the text of a dialog when it opens, and only the title of
//! another window.
//!
//! The bridge keeps one copy of the tree of each window (`Tree`), with an
//! index of the ids and the list of the children of each node, so a call
//! does not walk the widgets. A reader makes thousands of calls for a
//! large window. `changed` marks the copy as old, and the next call reads
//! the list of the core again, at most each `look_us`. The focus, a key,
//! and a press make the next call read it at once. The path of a node has the number of its window and its id,
//! `/org/a11y/atspi/accessible/K_ID` (ID in hex), so it stays the same
//! while the widget lives. A node that is gone gives the state `defunct`.
//! A line of a drawn menu is a node too, below its menu.
//!
//! A reader that starts walks each widget, with several calls for each.
//! So the bridge fills the cache of the reader (`org.a11y.atspi.Cache`):
//! `GetItems` gives all the nodes in one answer, and `AddAccessible` and
//! `RemoveAccessible` tell of the nodes that come and go later, and of a
//! node whose count of children changed. The reader then has the name, the
//! role, the states, and the place of each node with no call.
//!
//! Orca clears its cache of a window at each focus, but not of the nodes
//! below, and asks the window for each child again. So a window with more
//! than `max_direct` children of its own gets one panel with no name, and
//! the children are in the panel (`addPane`).
//!
//! Each node has the interfaces `Accessible` and `Component`. A node with
//! a main action (a button, a check box, a radio button) has `Action`,
//! and a node with a text has `Text` for reading, with its caret and its
//! selection (`textAt`). A reader gets only the part that it asks for. A change of the keyboard focus sends the signals
//! `Focus` and `StateChanged` (`focused`), and a change of the window
//! with the keyboard sends `Activate` or `Deactivate` of the window.
//! Wayland gives no place of a window on the screen, so the extents of a
//! node are in the coordinates of its window for each kind of coordinates.
//!
//! A change of a name, a description, a value, or a state sends its
//! event too. The core tells `changed` after each frame, and `tell`
//! compares the nodes with the last ones that the reader knows, at most
//! ten times in a second for a window. The text of the widget with the
//! focus does not wait for this. The bridge keeps the paragraph of its
//! caret, and `tellText` compares it with the new one: `TextChanged` has
//! only the part that changed, `TextCaretMoved` the new place of the
//! caret, and `TextSelectionChanged` tells of another selection.
//!
//! A widget that comes into an open window or goes gives `ChildrenChanged`
//! of its parent. Only the top one of a new or a gone part is told, as a
//! reader asks for the children below it.
//!
//! A reader speaks a new name or value only of the widget with the focus,
//! and the new title only of the active window. There a clock would talk
//! each second, so `Track` keeps a pace. The first two changes go out at
//! once. A third one with less than `rest_us` between them makes the text
//! a clock: it stays quiet until it rests that long, and then its last
//! text goes out. A key or a press of the person ends this: what the
//! person does is told at once. Each other node sends its event when it
//! changes, at most one in a second for a clock. The reader does not speak
//! it, but it forgets the old text, which it keeps for the next look. A
//! live region is not a part of this: its author asked for each text.
//!
//! The source of the interfaces is the XML of at-spi2-core and its
//! documents (docs/references/dbus.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const Window = plat.Window;
const Event = @import("../base/event.zig").Event;
const a11ytext = @import("../a11ytext.zig");

pub const root_path = "/org/a11y/atspi/accessible/root";
const node_prefix = "/org/a11y/atspi/accessible/";
const null_path = "/org/a11y/atspi/null";
const cache_path = "/org/a11y/atspi/cache";
/// A node of the cache: its path, the app, and the parent, its place, the
/// count of its children, its interfaces, name, role, description, states.
const cache_item = "((so)(so)(so)iiassusau)";

/// The windows of the backend, in order: the main window first.
pub const Windows = struct {
    ctx: *anyopaque,
    list: *const fn (ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void,
    /// The title of a window, the name of its frame.
    title: *const fn (ctx: *anyopaque, w: *Window) []const u8,
    /// The window with the keyboard now, or null.
    active: *const fn (ctx: *anyopaque) ?*Window,
};

/// The role of a window that is a dialog (`AccessNode.dialog`).
const role_dialog = 16;

/// The interfaces of the event signals.
const object_events = "org.a11y.atspi.Event.Object";
const window_events = "org.a11y.atspi.Event.Window";

/// The value of an event signal: a number, a text, or an object of the
/// app, by its path.
pub const Any = union(enum) { int: i32, number: f64, text: []const u8, object: []const u8 };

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
        // The number of a switch is new in at-spi2-core, and older readers
        // do not know it.
        .{ "switch", 62 }, // toggle button
        .{ "image", 27 },
    };
    if (password and std.mem.eql(u8, role, "text field")) return 40;
    for (map) |m| if (std.mem.eql(u8, m[0], role)) return m[1];
    return 67; // unknown
}

/// The English name of a role number, for `GetRoleName`.
fn roleName(n: u32) []const u8 {
    return switch (n) {
        23 => "frame",
        role_dialog => "dialog",
        54 => "status bar",
        2 => "alert",
        62 => "toggle button",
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
        27 => "image",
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
    const pressed = 20;
    const selectable = 22;
    const selected = 23;
    const sensitive = 24;
    const showing = 25;
    const single_line = 26;
    const multi_line = 17;
    const visible = 30;
};

/// The states whose change sends an event of its own. The focus and the
/// active window have theirs in `focus` and `activate`.
const told_states: u64 = 1 << State.enabled | 1 << State.sensitive | 1 << State.checked | 1 << State.selected | 1 << State.pressed;

fn focusableRole(role: []const u8) bool {
    const no = [_][]const u8{ "window", "label", "group", "separator", "progress bar", "scroll bar", "canvas", "menu bar", "image" };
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
    // A reader says the state of a toggle button from `pressed`.
    if (node.selected and std.mem.eql(u8, role, "switch")) set(&bits, State.pressed);
    if (editable) |e| {
        if (e) set(&bits, State.editable);
        if (std.mem.eql(u8, role, "text area")) set(&bits, State.multi_line) else set(&bits, State.single_line);
    }
    return .{ @truncate(bits), @truncate(bits >> 32) };
}

/// The most bytes of a title that the backends keep (`Title`).
const max_title = 255;

/// A copy of the title of a window, for `Windows.title`.
pub const Title = struct {
    buf: [max_title]u8 = undefined,
    len: usize = 0,

    /// Keeps the start of `s`, with no part of a code point at its end.
    pub fn set(self: *Title, s: []const u8) void {
        var end = @min(s.len, max_title);
        while (end > 0 and end < s.len and s[end] & 0xc0 == 0x80) end -= 1;
        @memcpy(self.buf[0..end], s[0..end]);
        self.len = end;
    }

    pub fn text(self: *const Title) []const u8 {
        return self.buf[0..self.len];
    }
};

/// The window number and the node id of a path, or null for another path.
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

/// The time with no change after which a text is no clock.
const rest_us = 10 * std.time.us_per_s;
/// The changes in a row that are told at once.
const calm_changes = 2;
/// The least time between two events of a clock that nobody hears.
const unheard_us = std.time.us_per_s;
/// The least time between two looks at the nodes of a window.
const look_us = 100 * std.time.us_per_ms;
/// The most children of a window with no panel between.
const max_direct = 64;
/// The children of one look that are told one by one. After these, only
/// the first one of each parent is told: Orca needs 2 ms for each event, so
/// a page of 2,000 widgets kept it silent for 4 seconds. The cache of the
/// reader still gets each node.
const max_told = 16;
/// The wait for the next question of a reader after an answer.
const linger_ms = 1;
/// The time in which a change counts as the work of the person.
const touch_us = std.time.us_per_s;

/// One text or number of a node, as its hash: the last one, the one that
/// the reader knows, and the pace of the changes.
const Track = struct {
    last: u64,
    told: u64,
    changed_us: i64,
    told_us: i64,
    /// The changes with less than `rest_us` between them.
    run: u8 = 0,

    fn init(v: u64, now: i64) Track {
        return .{ .last = v, .told = v, .changed_us = now - rest_us, .told_us = now - rest_us };
    }

    const Step = union(enum) { none, tell, wait: i64 };

    /// Takes the value of now. `heard`: the reader speaks the change.
    /// `person`: a key or a press was there just before.
    fn step(p: *Track, v: u64, now: i64, heard: bool, person: bool) Step {
        if (v != p.last) {
            if (now - p.changed_us >= rest_us) p.run = 0;
            p.run +|= 1;
            p.changed_us = now;
            p.last = v;
        }
        if (person) p.run = @min(p.run, 1);
        if (p.last == p.told) return .none;
        if (p.run > calm_changes) {
            const due = if (heard) p.changed_us + rest_us else p.told_us + unheard_us;
            if (now < due) return .{ .wait = due };
        }
        p.told = p.last;
        p.told_us = now;
        return .tell;
    }
};

/// A copy of the nodes of a window, for the calls of a reader. The memory
/// is one arena. `holds` counts its users: a script of the core can run the
/// event loop below a call, and another call then makes a new copy.
const Tree = struct {
    arena: std.heap.ArenaAllocator,
    nodes: []plat.AccessNode = &.{},
    /// The place in `nodes` of each id.
    ids: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    /// The children of the node `i` are `kids[starts[i]..starts[i + 1]]`.
    kids: []u32 = &.{},
    starts: []u32 = &.{},
    /// The place of each node among the children of its parent.
    place: []u32 = &.{},
    holds: u32 = 1,

    /// Copies `list` with its strings, which point into the widgets.
    fn create(gpa: std.mem.Allocator, list: []const plat.AccessNode) !*Tree {
        const tree = try gpa.create(Tree);
        tree.* = .{ .arena = .init(gpa) };
        errdefer tree.release();
        const a = tree.arena.allocator();
        tree.nodes = try a.dupe(plat.AccessNode, list);
        tree.starts = try a.alloc(u32, list.len + 1);
        tree.place = try a.alloc(u32, list.len);
        @memset(tree.starts, 0);
        try tree.ids.ensureTotalCapacity(a, @intCast(list.len));
        var count: u32 = 0;
        for (tree.nodes, 0..) |*n, i| {
            n.role = try a.dupe(u8, n.role);
            n.name = try a.dupe(u8, n.name);
            n.description = try a.dupe(u8, n.description);
            // The first of two nodes with one id has it.
            const e = tree.ids.getOrPutAssumeCapacity(n.id);
            if (!e.found_existing) e.value_ptr.* = @intCast(i);
            tree.place[i] = 0;
            if (n.parent) |p| {
                tree.place[i] = tree.starts[p + 1];
                tree.starts[p + 1] += 1;
                count += 1;
            }
        }
        for (1..tree.starts.len) |i| tree.starts[i] += tree.starts[i - 1];
        tree.kids = try a.alloc(u32, count);
        for (tree.nodes, 0..) |n, i| if (n.parent) |p| {
            tree.kids[tree.starts[p] + tree.place[i]] = @intCast(i);
        };
        return tree;
    }

    fn release(tree: *Tree) void {
        tree.holds -= 1;
        if (tree.holds > 0) return;
        const gpa = tree.arena.child_allocator;
        tree.arena.deinit();
        gpa.destroy(tree);
    }

    fn children(tree: *const Tree, i: u32) []const u32 {
        return tree.kids[tree.starts[i]..tree.starts[i + 1]];
    }
};

/// What the reader knows of a node.
const Item = struct {
    name: Track,
    description: Track,
    value: Track,
    states: u64,
    /// The count of its children, and its parent.
    kids: u32,
    parent: u64,
    /// The place among the children of its parent.
    place: u32,
    /// The look that had the node last.
    look: u32,
};

/// A window that the readers know: its number, and the id of its node.
const Shown = struct {
    win: *Window,
    number: u32,
    root: u64,
    /// The nodes at the last look, by their id.
    items: std.AutoHashMapUnmanaged(u64, Item) = .empty,
    looks: u32 = 0,
    looked_us: i64 = std.math.minInt(i64) / 2,
    /// The core changed something since the last look.
    changed: bool = true,
    /// The copy of the nodes for the calls of a reader, and its time.
    tree: ?*Tree = null,
    tree_us: i64 = 0,
    /// The core changed something since the copy.
    old: bool = true,
    /// The next call takes a new copy at once.
    now: bool = true,
    /// The window has its panel, from the first look with many children on.
    pane: bool = false,
    /// The time when a quiet text is due, or null.
    due_us: ?i64 = null,

    /// The time of the next look, or null.
    fn nextUs(s: *const Shown) ?i64 {
        if (s.changed) return s.looked_us + look_us;
        return if (s.due_us) |d| @max(d, s.looked_us + look_us) else null;
    }

    fn deinit(s: *Shown, gpa: std.mem.Allocator) void {
        s.items.deinit(gpa);
        if (s.tree) |x| x.release();
        s.tree = null;
    }
};

/// The text of the widget with the focus, as the reader knows it: the
/// caret, the selection, and the paragraph of the caret.
const Text = struct {
    win: *Window,
    id: u64,
    edit: plat.AccessEdit,
    part: plat.AccessSpan,
    /// The core changed something since the last look at it.
    changed: bool = false,
};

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
    /// The bus ended. The bridge stays until the end of the app, as the
    /// press of a reader can run a script, and a loop in it, below a call
    /// of the bridge.
    dead: bool = false,
    /// The windows of the tree, in the order of their numbers.
    shown: std.ArrayListUnmanaged(Shown) = .empty,
    next_number: u32 = 0,
    /// False until the first `update`, whose windows give no signal: the
    /// reader finds them below the root.
    seeded: bool = false,
    /// The focus of a window that has no keyboard yet. A reader drops an
    /// event of a window that is not active, so the event waits for the
    /// keyboard: after the end of a dialog, it comes later than the focus.
    waiting: ?struct { win: *Window, id: u64 } = null,
    /// The node that the readers know with the focus. A reader keeps the
    /// states of a node, so the end of the focus is told too.
    focused: ?struct { win: *Window, id: u64 } = null,
    text: ?Text = null,
    /// The time of the last key or press of the person.
    touched_us: i64 = std.math.minInt(i64) / 2,
    /// True during `tell`: a script of the core can run the event loop.
    telling: bool = false,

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
        b.update();
        // Each later window gives its signals, also the first one of the app.
        b.seeded = true;
        return b;
    }

    pub fn deinit(b: *Bridge) void {
        b.forget();
        b.conn.deinit();
        b.gpa.free(b.desktop_name);
        b.gpa.free(b.desktop_path);
        b.gpa.destroy(b);
    }

    /// The descriptor to poll, or -1 after the end of the bus.
    pub fn pollFd(b: *const Bridge) i32 {
        return if (b.dead) -1 else b.conn.fd;
    }

    /// Frees what the bridge keeps of the windows.
    fn forget(b: *Bridge) void {
        for (b.shown.items) |*s| s.deinit(b.gpa);
        b.shown.deinit(b.gpa);
        b.dropText();
    }

    fn dropText(b: *Bridge) void {
        if (b.text) |x| b.gpa.free(x.part.text);
        b.text = null;
    }

    /// Reads and answers the messages that wait on the bus. A reader asks
    /// one question after the other, each one after the answer before it.
    /// So the bridge waits up to `linger_ms` for the next one, and saves a
    /// turn of the event loop for each. After 64 messages, the app goes on.
    pub fn onReadable(b: *Bridge) void {
        var n: u32 = 0;
        while (n < 64) : (n += 1) {
            const ready = b.conn.readable(if (n == 0) 0 else linger_ms) catch return;
            if (!ready and n > 0) return;
            const m = b.conn.read(100) catch |e| {
                if (e == error.Disconnected) b.dead = true;
                return;
            };
            if (m.type == .signal) m.deinit(b.gpa) else b.conn.other(m);
        }
    }

    /// Compares the windows of the backend with the tree, and tells the
    /// readers of each window that came or went.
    pub fn update(b: *Bridge) void {
        var wins: std.ArrayListUnmanaged(*Window) = .empty;
        defer wins.deinit(b.gpa);
        b.windowList(&wins);
        var i = b.shown.items.len;
        while (i > 0) {
            i -= 1;
            const here = std.mem.indexOfScalar(*Window, wins.items, b.shown.items[i].win) != null;
            if (!here or b.rootOf(b.shown.items[i].win) == null) b.removeAt(i);
        }
        for (wins.items) |win| {
            if (b.positionOf(win) != null) continue;
            const root = b.rootOf(win) orelse continue;
            b.shown.append(b.gpa, .{ .win = win, .number = b.next_number, .root = root.id }) catch return;
            b.next_number += 1;
            if (!b.seeded) continue;
            var buf: [96]u8 = undefined;
            const s = b.shown.items[b.shown.items.len - 1];
            const path = writePath(&buf, s.number, s.root);
            b.signal(root_path, object_events, "ChildrenChanged", "add", @intCast(b.shown.items.len - 1), 0, .{ .object = path });
            b.signal(path, window_events, "Create", "", 0, 0, .{ .int = 0 });
            // The keyboard came before the core had the toplevel.
            if (b.active == win) b.tellActive(s, true);
        }
        if (b.shown.items.len > 0) b.seeded = true;
        b.tell(nowUs());
    }

    /// The nodes of `win` can have changed.
    pub fn changed(b: *Bridge, win: *Window) void {
        const s = &b.shown.items[b.positionOf(win) orelse return];
        s.changed = true;
        s.old = true;
        if (b.text) |*x| if (x.win == win) {
            x.changed = true;
        };
    }

    /// The next call of a reader sees the widgets of now.
    fn renew(b: *Bridge, win: *Window) void {
        const s = &b.shown.items[b.positionOf(win) orelse return];
        s.old = true;
        s.now = true;
    }

    /// The nodes of `win` for a call, or null for a window that is gone.
    /// The caller releases them.
    fn treeOf(b: *Bridge, win: *Window, now: i64) ?*Tree {
        const s = &b.shown.items[b.positionOf(win) orelse return null];
        const due = s.old and (s.now or now - s.tree_us >= look_us);
        const tree = if (s.tree != null and !due) s.tree.? else b.copyTree(win, now) orelse return null;
        tree.holds += 1;
        return tree;
    }

    /// Takes a new copy of the nodes of `win`. The bridge keeps it.
    fn copyTree(b: *Bridge, win: *Window, now: i64) ?*Tree {
        var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
        defer nodes.deinit(b.gpa);
        b.nodesOf(win, &nodes);
        const s = &b.shown.items[b.positionOf(win) orelse return null];
        addPane(b.gpa, s, &nodes) catch return null;
        const tree = Tree.create(b.gpa, nodes.items) catch return null;
        if (s.tree) |x| x.release();
        s.tree = tree;
        s.tree_us = now;
        s.old = false;
        s.now = false;
        return tree;
    }

    /// Takes the keys and the presses of the person from the events that
    /// go to the core.
    pub fn sawEvents(b: *Bridge, events: []const Event) void {
        for (events) |e| {
            const win = switch (e) {
                .key => |k| if (k.pressed) k.window else continue,
                .button => |k| k.window,
                .touch => |k| k.window,
                else => continue,
            };
            b.touched(win);
        }
    }

    fn touched(b: *Bridge, win: *Window) void {
        b.touched_us = nowUs();
        b.changed(win);
        b.renew(win);
    }

    /// The time until `update` has something to tell, or null.
    pub fn leftUs(b: *const Bridge) ?i64 {
        if (b.dead or b.telling) return null;
        if (b.text) |x| if (x.changed) return 0;
        var next: ?i64 = null;
        for (b.shown.items) |*s| if (s.nextUs()) |t_us| {
            next = if (next) |n| @min(n, t_us) else t_us;
        };
        return @max((next orelse return null) - nowUs(), 0);
    }

    /// Tells the changes of each window that is due at the time `now`.
    fn tell(b: *Bridge, now: i64) void {
        if (b.telling or b.dead) return;
        b.telling = true;
        defer b.telling = false;
        if (b.text) |x| if (x.changed) b.tellText(x.win);
        var i: usize = 0;
        while (i < b.shown.items.len) : (i += 1) {
            const next = b.shown.items[i].nextUs() orelse continue;
            if (now >= next) b.look(b.shown.items[i].win, now);
        }
    }

    /// Puts a panel between a window and its many children. It stays there
    /// when most of them go, so that the paths of the rest do not move twice.
    fn addPane(gpa: std.mem.Allocator, s: *Shown, nodes: *std.ArrayListUnmanaged(plat.AccessNode)) !void {
        if (nodes.items.len == 0) return;
        if (!s.pane) {
            var direct: u32 = 0;
            for (nodes.items) |n| direct += @intFromBool(n.parent == 0);
            s.pane = direct > max_direct;
        }
        if (!s.pane) return;
        const root = nodes.items[0];
        try nodes.insert(gpa, 1, .{ .id = std.hash.int(root.id), .role = "group", .name = "", .rect = root.rect, .parent = 0 });
        for (nodes.items[2..]) |*n| if (n.parent) |at| {
            n.parent = at + 1;
        };
    }

    /// Compares the nodes of `win` with the last look, and sends the events.
    fn look(b: *Bridge, win: *Window, now: i64) void {
        // A widget can have the focus before it is on the screen, as the
        // first field of a program, and has no text until then.
        if (b.text == null) if (b.focused) |f| if (f.win == win) b.followText(win, f.id);
        // First the text, as its read can run a script that changes a node.
        b.tellText(win);
        const tree = b.copyTree(win, now) orelse return;
        tree.holds += 1;
        defer tree.release();
        const s = &b.shown.items[b.positionOf(win) orelse return];
        const first = s.looks == 0;
        s.looks +%= 1;
        s.looked_us = now;
        s.changed = false;
        s.due_us = null;
        var person = now - b.touched_us < touch_us;
        var fresh: std.AutoHashMapUnmanaged(u64, void) = .empty;
        defer fresh.deinit(b.gpa);
        var told: u32 = 0;
        var last: u64 = 0;
        for (tree.nodes, 0..) |n, k| {
            const root = k == 0;
            const name = if (root and n.name.len == 0) b.windows.title(b.windows.ctx, win) else n.name;
            const values = [3]u64{ hashOf(name), hashOf(n.description), if (n.range) |r| @bitCast(r.now) else 0 };
            const words = stateBits(n, false, null);
            const states = (@as(u64, words[1]) << 32 | words[0]) & told_states;
            const kids: u32 = @intCast(tree.children(@intCast(k)).len);
            const parent = if (n.parent) |at| tree.nodes[at].id else 0;
            const e = s.items.getOrPut(b.gpa, n.id) catch return;
            if (!e.found_existing) {
                e.value_ptr.* = .{ .name = .init(values[0], now), .description = .init(values[1], now), .value = .init(values[2], now), .states = states, .kids = kids, .parent = parent, .place = tree.place[k], .look = s.looks };
                b.tellItem(s.*, tree, @intCast(k));
                // The parent stands before the node in the list. A new
                // parent was told, so its children need no signal.
                if (!first and !root and !fresh.contains(parent) and (told < max_told or parent != last)) {
                    b.tellChild(s.number, parent, "add", tree.place[k], n.id);
                    told += 1;
                    last = parent;
                }
                fresh.put(b.gpa, n.id, {}) catch return;
                continue;
            }
            const it = e.value_ptr;
            it.look = s.looks;
            it.place = tree.place[k];
            if (it.kids != kids or it.parent != parent) b.tellItem(s.*, tree, @intCast(k));
            it.kids = kids;
            it.parent = parent;
            var buf: [96]u8 = undefined;
            const path = writePath(&buf, s.number, n.id);
            const heard = if (root) b.active == win else n.focused;
            const mine = person and n.focused and !root;
            const tracks = [3]*Track{ &it.name, &it.description, &it.value };
            for (tracks, values, 0..) |track, v, what| switch (track.step(v, now, heard, mine)) {
                .none => {},
                .wait => |due| s.due_us = if (s.due_us) |d| @min(d, due) else due,
                .tell => {
                    if (mine) person = false;
                    switch (what) {
                        // The announcement of a live region said the name.
                        0 => if (n.live == .off or !heard) b.signal(path, object_events, "PropertyChange", "accessible-name", 0, 0, .{ .text = name }),
                        1 => b.signal(path, object_events, "PropertyChange", "accessible-description", 0, 0, .{ .text = n.description }),
                        else => if (n.range) |r| b.signal(path, object_events, "PropertyChange", "accessible-value", 0, 0, .{ .number = r.now }),
                    }
                },
            };
            inline for (.{ .{ State.enabled, "enabled" }, .{ State.sensitive, "sensitive" }, .{ State.checked, "checked" }, .{ State.selected, "selected" }, .{ State.pressed, "pressed" } }) |st| {
                const bit = @as(u64, 1) << st[0];
                if ((it.states ^ states) & bit != 0) b.signal(path, object_events, "StateChanged", st[1], @intFromBool(states & bit != 0), 0, .{ .int = 0 });
            }
            it.states = states;
        }
        // What the person did is told: the next change is of the program.
        if (!person) b.touched_us = now - touch_us;
        if (first or s.items.count() == tree.nodes.len) return;
        // The nodes that are gone.
        var gone: std.ArrayListUnmanaged(u64) = .empty;
        defer gone.deinit(b.gpa);
        var it = s.items.iterator();
        while (it.next()) |e| if (e.value_ptr.look != s.looks) gone.append(b.gpa, e.key_ptr.*) catch break;
        var away: u32 = 0;
        for (gone.items) |id| {
            const it2 = s.items.get(id).?;
            if (!tree.ids.contains(it2.parent) or (away >= max_told and it2.parent == last)) continue;
            b.tellChild(s.number, it2.parent, "remove", it2.place, id);
            away += 1;
            last = it2.parent;
        }
        for (gone.items) |id| {
            _ = s.items.remove(id);
            b.tellGone(s.number, id);
        }
    }

    /// Puts the node `i` into the caches of the readers, or puts it there
    /// again with its new count of children.
    fn tellItem(b: *Bridge, s: Shown, tree: *const Tree, i: u32) void {
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        b.writeItem(&w, s, tree, i);
        if (b.dead) return;
        _ = b.conn.send(.{ .type = .signal, .path = cache_path, .interface = "org.a11y.atspi.Cache", .member = "AddAccessible", .signature = cache_item, .body = w.bytes() catch return }) catch {};
    }

    fn tellGone(b: *Bridge, number: u32, id: u64) void {
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        var buf: [96]u8 = undefined;
        ref(&w, b.conn.unique, writePath(&buf, number, id));
        if (b.dead) return;
        _ = b.conn.send(.{ .type = .signal, .path = cache_path, .interface = "org.a11y.atspi.Cache", .member = "RemoveAccessible", .signature = "(so)", .body = w.bytes() catch return }) catch {};
    }

    /// Writes the node `i` of a window as `cache_item`.
    fn writeItem(b: *Bridge, w: *dbus.Writer, s: Shown, tree: *const Tree, i: u32) void {
        const node = tree.nodes[i];
        const me = b.conn.unique;
        var buf: [96]u8 = undefined;
        w.beginStruct();
        ref(w, me, writePath(&buf, s.number, node.id));
        ref(w, me, root_path);
        ref(w, me, if (node.parent) |p| writePath(&buf, s.number, tree.nodes[p].id) else root_path);
        w.int(@intCast(if (node.parent == null) b.positionOf(s.win) orelse 0 else tree.place[i]));
        w.int(@intCast(tree.children(i).len));
        const a = w.beginArray(4);
        writeInterfaces(w, node, node.text != null);
        w.endArray(a);
        w.string(if (node.parent == null and node.name.len == 0) b.windows.title(b.windows.ctx, s.win) else node.name);
        w.uint(if (node.dialog) role_dialog else roleNumber(node.role, if (node.text) |x| x.password else false));
        w.string(node.description);
        const bits = stateBits(node, b.active == s.win, if (node.text) |x| !x.read_only else null);
        const st = w.beginArray(4);
        w.uint(bits[0]);
        w.uint(bits[1]);
        w.endArray(st);
    }

    fn writeInterfaces(w: *dbus.Writer, node: plat.AccessNode, text: bool) void {
        w.string("org.a11y.atspi.Accessible");
        w.string("org.a11y.atspi.Component");
        if (hasAction(node.role)) w.string("org.a11y.atspi.Action");
        if (text) w.string("org.a11y.atspi.Text");
        if (node.range != null) w.string("org.a11y.atspi.Value");
    }

    /// The node `child` came below the node `parent` or went from there.
    fn tellChild(b: *Bridge, number: u32, parent: u64, what: []const u8, place: u32, child: u64) void {
        var buf: [2][96]u8 = undefined;
        b.signal(writePath(&buf[0], number, parent), object_events, "ChildrenChanged", what, @intCast(place), 0, .{ .object = writePath(&buf[1], number, child) });
    }

    /// Sends what changed in the text of the widget with the focus: the
    /// part of the text, the caret, and the selection. A password field
    /// has no text here, so nothing of it goes out.
    fn tellText(b: *Bridge, win: *Window) void {
        const id = if (b.text) |x| (if (x.win == win) x.id else return) else return;
        const e = b.editOf(win, id) orelse return b.dropText();
        const part = b.spanOf(win, id, .paragraph, e.caret, 0) orelse return b.dropText();
        // A script of the hook can have moved the focus.
        const old = b.text orelse return b.gpa.free(part.text);
        if (old.id != id or old.win != win) return b.gpa.free(part.text);
        b.text = .{ .win = win, .id = id, .edit = e, .part = part };
        defer b.gpa.free(old.part.text);
        // A button that shows or hides a password changes no text.
        if (old.edit.password or e.password) return;
        const at = b.positionOf(win) orelse return;
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, b.shown.items[at].number, id);
        const grown = @as(i64, e.chars) - old.edit.chars;
        const moved = @as(i64, e.caret) - old.edit.caret;
        if (part.start == old.part.start and grown == @as(i64, part.end) - old.part.end) {
            // The change is in the paragraph of the caret.
            if (changedPart(old.part.text, part.text)) |d| {
                const offset = @as(i32, @intCast(part.start)) + codepoints(part.text[0..d.start]);
                for ([2][]const u8{ old.part.text[d.start..d.old_end], part.text[d.start..d.new_end] }, [2][]const u8{ "delete", "insert" }) |piece, what| {
                    if (piece.len > 0) b.signal(path, object_events, "TextChanged", what, offset, codepoints(piece), .{ .text = piece });
                }
            }
        } else if (grown > 0 and moved == grown) {
            // New lines at the caret, from the Return key or a paste.
            if (b.spanOf(win, id, .range, old.edit.caret, e.caret)) |new| {
                defer b.gpa.free(new.text);
                b.signal(path, object_events, "TextChanged", "insert", @intCast(old.edit.caret), @intCast(grown), .{ .text = new.text });
            }
        } else if (grown < 0 and (moved == grown or moved == 0)) {
            // Lines that went at the caret. Only the end of a line is known.
            b.signal(path, object_events, "TextChanged", "delete", @intCast(e.caret), @intCast(-grown), .{ .text = if (grown == -1) "\n" else "" });
        }
        if (moved != 0) b.signal(path, object_events, "TextCaretMoved", "", @intCast(e.caret), 0, .{ .int = 0 });
        if (e.first != old.edit.first or e.last != old.edit.last) b.signal(path, object_events, "TextSelectionChanged", "", 0, 0, .{ .int = 0 });
    }

    /// The reader follows the text of the node `id` from now on.
    fn followText(b: *Bridge, win: *Window, id: u64) void {
        b.dropText();
        const e = b.editOf(win, id) orelse return;
        const part = b.spanOf(win, id, .paragraph, e.caret, 0) orelse return;
        b.dropText();
        b.text = .{ .win = win, .id = id, .edit = e, .part = part };
    }

    /// The backend closes `win`: its memory is gone after the call.
    pub fn closed(b: *Bridge, win: *Window) void {
        if (b.positionOf(win)) |i| b.removeAt(i);
        if (b.active == win) b.active = null;
        if (b.focused) |f| if (f.win == win) {
            b.focused = null;
        };
        if (b.waiting) |f| if (f.win == win) {
            b.waiting = null;
        };
    }

    fn removeAt(b: *Bridge, i: usize) void {
        var s = b.shown.orderedRemove(i);
        s.deinit(b.gpa);
        if (b.text) |x| if (x.win == s.win) b.dropText();
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, s.number, s.root);
        b.signal(path, window_events, "Destroy", "", 0, 0, .{ .int = 0 });
        b.signal(root_path, object_events, "ChildrenChanged", "remove", @intCast(i), 0, .{ .object = path });
    }

    /// The node of a window that a reader sees, or null for a window with
    /// no toplevel and for a withdrawn one.
    fn rootOf(b: *Bridge, win: *Window) ?plat.AccessNode {
        const node = if (b.hook.root) |f| f(b.hook.ctx, win) orelse return null else first: {
            var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
            defer nodes.deinit(b.gpa);
            b.nodesOf(win, &nodes);
            if (nodes.items.len == 0) return null;
            break :first nodes.items[0];
        };
        return if (node.hidden) null else node;
    }

    /// The place of `win` in `shown`, or null.
    fn positionOf(b: *Bridge, win: *Window) ?usize {
        for (b.shown.items, 0..) |s, i| if (s.win == win) return i;
        return null;
    }

    fn windowList(b: *Bridge, out: *std.ArrayListUnmanaged(*Window)) void {
        b.windows.list(b.windows.ctx, out, b.gpa);
    }

    /// The nodes of a window, in memory of `gpa`.
    fn nodesOf(b: *Bridge, win: *Window, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        b.hook.call(b.hook.ctx, win, b.gpa, out);
    }

    /// The text value of a node, or null.
    fn valueOf(b: *Bridge, win: *Window, id: u64) ?plat.AccessValue {
        const f = b.hook.value orelse return null;
        return f(b.hook.ctx, win, id, b.gpa);
    }

    /// The caret and the selection of the text of a node, or null. A core
    /// that gives only a text value has its caret at 0.
    fn editOf(b: *Bridge, win: *Window, id: u64) ?plat.AccessEdit {
        if (b.hook.edit) |f| return f(b.hook.ctx, win, id);
        const v = b.valueOf(win, id) orelse return null;
        defer b.gpa.free(v.text);
        return .{ .chars = @intCast(codepoints(v.text)), .read_only = v.read_only, .password = v.password };
    }

    /// The part `unit` at `at` of the text of a node, in memory of `gpa`.
    fn spanOf(b: *Bridge, win: *Window, id: u64, unit: plat.AccessUnit, at: u32, end: u32) ?plat.AccessSpan {
        if (b.hook.span) |f| return f(b.hook.ctx, win, id, unit, at, end, b.gpa);
        const v = b.valueOf(win, id) orelse return null;
        defer b.gpa.free(v.text);
        return a11ytext.spanIn(v.text, unit, at, end, b.gpa);
    }

    fn ref(w: *dbus.Writer, name: []const u8, path: []const u8) void {
        w.beginStruct();
        w.string(name);
        w.string(path);
    }

    /// The focus moved to the node `id` of `win`.
    pub fn focus(b: *Bridge, win: *Window, id: u64) void {
        b.renew(win);
        b.update();
        if (b.active != win or b.positionOf(win) == null) {
            b.waiting = .{ .win = win, .id = id };
            return;
        }
        b.waiting = null;
        var buf: [96]u8 = undefined;
        if (b.focused) |f| if (f.win != win or f.id != id) if (b.positionOf(f.win)) |i| {
            b.signal(writePath(&buf, b.shown.items[i].number, f.id), object_events, "StateChanged", "focused", 0, 0, .{ .int = 0 });
        };
        b.focused = .{ .win = win, .id = id };
        const path = writePath(&buf, b.shown.items[b.positionOf(win).?].number, id);
        b.signal(path, object_events, "StateChanged", "focused", 1, 0, .{ .int = 0 });
        b.signal(path, "org.a11y.atspi.Event.Focus", "Focus", "", 0, 0, .{ .int = 0 });
        b.followText(win, id);
    }

    /// Says `text` with the `Announcement` event of AT-SPI 2.46 on the
    /// frame of `win` (ztk#2466): the first number is the politeness, 1
    /// polite or 2 assertive, and the variant is the text.
    pub fn announce(b: *Bridge, win: *Window, text: []const u8, politeness: plat.Politeness) void {
        b.update();
        const k = b.positionOf(win) orelse return;
        const s = b.shown.items[k];
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, s.number, s.root);
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        writeAnnouncement(&w, text, politeness);
        _ = b.conn.send(.{ .type = .signal, .path = path, .interface = "org.a11y.atspi.Event.Object", .member = "Announcement", .signature = "siiva{sv}", .body = w.bytes() catch return }) catch {};
    }

    /// A window got or lost the keyboard.
    pub fn activate(b: *Bridge, win: *Window, on: bool) void {
        b.update();
        if (on) b.active = win else if (b.active == win) b.active = null;
        // A window that the core does not know yet: `update` tells it later.
        const k = b.positionOf(win) orelse return;
        b.tellActive(b.shown.items[k], on);
    }

    fn tellActive(b: *Bridge, s: Shown, on: bool) void {
        var buf: [96]u8 = undefined;
        const path = writePath(&buf, s.number, s.root);
        b.signal(path, window_events, if (on) "Activate" else "Deactivate", "", 0, 0, .{ .int = 0 });
        b.signal(path, object_events, "StateChanged", "active", @intFromBool(on), 0, .{ .int = 0 });
        if (on) if (b.waiting) |f| if (f.win == s.win) b.focus(f.win, f.id);
    }

    /// An event signal: `siiva{sv}`, the detail, two numbers, the value,
    /// and no properties.
    fn signal(b: *Bridge, path: []const u8, iface: []const u8, member: []const u8, detail: []const u8, d1: i32, d2: i32, any: Any) void {
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        if (b.dead) return;
        writeEvent(&w, b.conn.unique, detail, d1, d2, any);
        _ = b.conn.send(.{ .type = .signal, .path = path, .interface = iface, .member = member, .signature = "siiva{sv}", .body = w.bytes() catch return }) catch {};
    }

    /// Answers one method call. False for a path that is not ours.
    fn handle(ctx: *anyopaque, c: *dbus.Conn, msg: *const dbus.Message) bool {
        const b: *Bridge = @ptrCast(@alignCast(ctx));
        var w: dbus.Writer = .{ .gpa = b.gpa };
        defer w.deinit();
        b.update();
        if (std.mem.eql(u8, msg.path, root_path)) {
            b.handleRoot(c, msg, &w);
            return true;
        }
        if (std.mem.eql(u8, msg.path, cache_path)) {
            if (eq(msg.member, "GetItems")) {
                const a = w.beginArray(8);
                // By number, as `treeOf` asks the core, which owns the windows.
                var at: usize = 0;
                while (at < b.shown.items.len) : (at += 1) {
                    const s = b.shown.items[at];
                    const tree = b.treeOf(s.win, nowUs()) orelse continue;
                    defer tree.release();
                    for (0..tree.nodes.len) |i| b.writeItem(&w, s, tree, @intCast(i));
                }
                w.endArray(a);
                reply(c, msg, &w, "a" ++ cache_item);
            } else c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
            return true;
        }
        const p = parsePath(msg.path) orelse return false;
        const win: ?*Window = for (b.shown.items) |s| {
            if (s.number == p.win) break s.win;
        } else null;
        const tree = if (win) |x| b.treeOf(x, nowUs()) else null;
        defer if (tree) |x| x.release();
        const idx: ?u32 = if (tree) |x| x.ids.get(p.id) else null;
        b.handleNode(c, msg, &w, p.win, win, tree, idx);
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
                if (!b.rootProp(w, iface, prop)) return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownProperty");
                return reply(c, msg, w, "v");
            }
            if (eq(m, "GetAll")) {
                const a = w.beginArray(8);
                const names: []const []const u8 = if (eq(iface, "org.a11y.atspi.Application")) &.{ "ToolkitName", "Version", "AtspiVersion", "Id" } else &.{ "Name", "Description", "Parent", "ChildCount", "Locale", "AccessibleId" };
                for (names) |n| {
                    w.beginStruct();
                    w.string(n);
                    _ = b.rootProp(w, iface, n);
                }
                w.endArray(a);
                return reply(c, msg, w, "a{sv}");
            }
            return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
        }
        if (eq(m, "GetChildren")) {
            const a = w.beginArray(8);
            for (b.shown.items) |s| ref(w, c.unique, writePath(&buf, s.number, s.root));
            w.endArray(a);
            return reply(c, msg, w, "a(so)");
        }
        if (eq(m, "GetChildAtIndex")) {
            var r = msg.reader();
            const i = r.uint() catch 0;
            if (i < b.shown.items.len) {
                const s = b.shown.items[i];
                ref(w, c.unique, writePath(&buf, s.number, s.root));
            } else ref(w, "", null_path);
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
    fn rootProp(b: *Bridge, w: *dbus.Writer, iface: []const u8, prop: []const u8) bool {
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
            w.int(@intCast(b.shown.items.len));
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

    fn handleNode(b: *Bridge, c: *dbus.Conn, msg: *const dbus.Message, w: *dbus.Writer, k: u32, win: ?*Window, copy: ?*const Tree, idx: ?u32) void {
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
        const tree = copy.?;
        const nodes = tree.nodes;
        const node = nodes[i];
        const value = if (hasText(node.role)) b.editOf(x, node.id) else null;
        if (eq(iface, "org.freedesktop.DBus.Properties")) {
            var r = msg.reader();
            const pi = r.string() catch "";
            if (eq(m, "Set")) return reply(c, msg, w, "");
            if (eq(m, "Get")) {
                const prop = r.string() catch "";
                if (!b.nodeProp(w, c, k, tree, i, value, prop)) return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownProperty");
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
                else if (eq(pi, "org.a11y.atspi.Value"))
                    &.{ "CurrentValue", "MinimumValue", "MaximumValue", "MinimumIncrement" }
                else
                    &.{ "Name", "Description", "Parent", "ChildCount", "Locale", "AccessibleId" };
                for (names) |n| {
                    w.beginStruct();
                    w.string(n);
                    _ = b.nodeProp(w, c, k, tree, i, value, n);
                }
                w.endArray(a);
                return reply(c, msg, w, "a{sv}");
            }
            return c.sendError(msg, "org.freedesktop.DBus.Error.UnknownMethod");
        }
        if (eq(m, "GetChildren")) {
            const a = w.beginArray(8);
            for (tree.children(i)) |kid| ref(w, c.unique, writePath(&buf, k, nodes[kid].id));
            w.endArray(a);
            return reply(c, msg, w, "a(so)");
        }
        if (eq(m, "GetChildAtIndex")) {
            var r = msg.reader();
            const want = r.uint() catch 0;
            const kids = tree.children(i);
            if (want < kids.len) ref(w, c.unique, writePath(&buf, k, nodes[kids[want]].id)) else ref(w, "", null_path);
            return reply(c, msg, w, "(so)");
        }
        if (eq(m, "GetIndexInParent")) {
            w.int(@intCast(if (node.parent == null) b.positionOf(x) orelse 0 else tree.place[i]));
            return reply(c, msg, w, "i");
        }
        const password = if (value) |v| v.password else false;
        const role = if (node.dialog) role_dialog else roleNumber(node.role, password);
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
            writeInterfaces(w, node, value != null);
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
            writeDouble(w, 1);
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
            b.touched(x);
            const ok = hasAction(node.role) and if (b.hook.act) |f| f(b.hook.ctx, x, node.id) else false;
            w.boolean(ok);
            return reply(c, msg, w, "b");
        }
        // Text, for reading.
        if (value) |v| {
            const chars: i32 = @intCast(v.chars);
            if (eq(m, "GetText")) {
                var r = msg.reader();
                const s = placeOf(&r, v.chars);
                const e: i32 = @bitCast(r.uint() catch 0);
                return b.replySpan(c, msg, w, x, node.id, .range, s, if (e < 0) v.chars else @min(v.chars, @as(u32, @intCast(e))), .text);
            }
            if (eq(m, "GetStringAtOffset") or eq(m, "GetTextAtOffset") or eq(m, "GetTextBeforeOffset") or eq(m, "GetTextAfterOffset")) {
                var r = msg.reader();
                var at = placeOf(&r, v.chars);
                const kind = r.uint() catch 0;
                const unit = if (eq(m, "GetStringAtOffset")) granularity(kind) else boundary(kind);
                if (eq(m, "GetTextBeforeOffset") or eq(m, "GetTextAfterOffset")) {
                    const here = b.spanOf(x, node.id, unit, at, 0) orelse return c.sendError(msg, "org.freedesktop.DBus.Error.Failed");
                    defer b.gpa.free(here.text);
                    const before = eq(m, "GetTextBeforeOffset");
                    // No part is before the first one or after the last one.
                    if (if (before) here.start == 0 else here.end >= v.chars) {
                        w.string("");
                        for (0..2) |_| w.int(if (before) 0 else chars);
                        return reply(c, msg, w, "sii");
                    }
                    at = if (before) here.start - 1 else here.end;
                }
                return b.replySpan(c, msg, w, x, node.id, unit, at, 0, .place);
            }
            if (eq(m, "GetCharacterAtOffset")) {
                var r = msg.reader();
                const at = placeOf(&r, v.chars);
                return b.replySpan(c, msg, w, x, node.id, .range, at, at + 1, .char);
            }
            if (eq(m, "GetNSelections")) {
                w.int(@intFromBool(v.last > v.first));
                return reply(c, msg, w, "i");
            }
            if (eq(m, "GetSelection")) {
                var r = msg.reader();
                const first = (r.uint() catch 0) == 0;
                w.int(if (first) @intCast(v.first) else 0);
                w.int(if (first) @intCast(v.last) else 0);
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

    /// The next number of a call as a place in a text of `chars`.
    fn placeOf(r: *dbus.Reader, chars: u32) u32 {
        const v: i32 = @bitCast(r.uint() catch 0);
        return @min(chars, @as(u32, @intCast(@max(v, 0))));
    }

    /// Answers with a part of a text: the text, the text with its place, or
    /// the number of its first character.
    fn replySpan(b: *Bridge, c: *dbus.Conn, msg: *const dbus.Message, w: *dbus.Writer, win: *Window, id: u64, unit: plat.AccessUnit, at: u32, end: u32, what: enum { text, place, char }) void {
        const p = b.spanOf(win, id, unit, at, end) orelse return c.sendError(msg, "org.freedesktop.DBus.Error.Failed");
        defer b.gpa.free(p.text);
        switch (what) {
            .text => {
                w.string(p.text);
                return reply(c, msg, w, "s");
            },
            .place => {
                w.string(p.text);
                w.int(@intCast(p.start));
                w.int(@intCast(p.end));
                return reply(c, msg, w, "sii");
            },
            .char => {
                w.int(if (p.text.len > 0) @intCast(std.unicode.utf8Decode(p.text) catch 0) else 0);
                return reply(c, msg, w, "i");
            },
        }
    }

    /// The part for a number of `AtspiTextGranularity`: the character, the
    /// word, the sentence, the line, and the paragraph.
    fn granularity(n: u32) plat.AccessUnit {
        return switch (n) {
            0 => .char,
            1 => .word,
            2 => .sentence,
            4 => .paragraph,
            else => .line,
        };
    }

    /// The part for a number of `AtspiTextBoundaryType`: the character, the
    /// start and the end of a word, of a sentence, and of a line.
    fn boundary(n: u32) plat.AccessUnit {
        return switch (n) {
            0 => .char,
            1 => .word,
            2 => .word_end,
            3 => .sentence,
            4 => .sentence_end,
            else => .line,
        };
    }

    fn frameTitle(b: *Bridge, k: u32) []const u8 {
        for (b.shown.items) |s| if (s.number == k) return b.windows.title(b.windows.ctx, s.win);
        return "";
    }

    fn hasText(role: []const u8) bool {
        return eq(role, "text field") or eq(role, "combo box") or eq(role, "spin button") or eq(role, "text area");
    }

    fn nodeProp(b: *Bridge, w: *dbus.Writer, c: *dbus.Conn, k: u32, tree: *const Tree, i: u32, value: ?plat.AccessEdit, prop: []const u8) bool {
        const node = tree.nodes[i];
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
            if (node.parent) |p| ref(w, c.unique, writePath(&buf, k, tree.nodes[p].id)) else ref(w, c.unique, root_path);
        } else if (eq(prop, "ChildCount")) {
            w.variant("i");
            w.int(@intCast(tree.children(i).len));
        } else if (eq(prop, "NActions")) {
            w.variant("i");
            w.int(@intFromBool(hasAction(node.role)));
        } else if (eq(prop, "CurrentValue") or eq(prop, "MinimumValue") or eq(prop, "MaximumValue") or eq(prop, "MinimumIncrement")) {
            const r = node.range orelse return false;
            w.variant("d");
            writeDouble(w, if (prop[0] == 'C') r.now else if (eq(prop, "MinimumValue")) r.min else if (eq(prop, "MaximumValue")) r.max else r.step);
        } else if (eq(prop, "CharacterCount")) {
            const v = value orelse return false;
            w.variant("i");
            w.int(@intCast(v.chars));
        } else if (eq(prop, "CaretOffset")) {
            const v = value orelse return false;
            w.variant("i");
            w.int(@intCast(v.caret));
        } else return false;
        return true;
    }
};

/// The event body `siiva{sv}`. `name` is the bus name of the app.
pub fn writeEvent(w: *dbus.Writer, name: []const u8, detail: []const u8, d1: i32, d2: i32, any: Any) void {
    w.string(detail);
    w.int(d1);
    w.int(d2);
    switch (any) {
        .int => |v| {
            w.variant("i");
            w.int(v);
        },
        .number => |v| {
            w.variant("d");
            writeDouble(w, v);
        },
        .text => |v| {
            w.variant("s");
            w.string(v);
        },
        .object => |path| {
            w.variant("(so)");
            w.beginStruct();
            w.string(name);
            w.string(path);
        },
    }
    const a = w.beginArray(8);
    w.endArray(a);
}

fn writeDouble(w: *dbus.Writer, v: f64) void {
    w.alignTo(8);
    w.raw(&@as([8]u8, @bitCast(v)));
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

fn nowUs() i64 {
    var ts: std.os.linux.timespec = undefined;
    _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
    return @as(i64, ts.sec) * std.time.us_per_s + @divFloor(@as(i64, ts.nsec), 1000);
}

fn hashOf(text: []const u8) u64 {
    return std.hash.Wyhash.hash(0, text);
}

fn codepoints(text: []const u8) i32 {
    return @intCast(std.unicode.utf8CountCodepoints(text) catch text.len);
}

/// The bytes that differ between two texts, or null for the same text:
/// the part from `start` to `old_end` of the old one became the part from
/// `start` to `new_end` of the new one. Each end is the start of a code point.
fn changedPart(old: []const u8, new: []const u8) ?struct { start: usize, old_end: usize, new_end: usize } {
    if (std.mem.eql(u8, old, new)) return null;
    const least = @min(old.len, new.len);
    const inside = struct {
        fn f(s: []const u8, at: usize) bool {
            return at < s.len and s[at] & 0xc0 == 0x80;
        }
    }.f;
    var start: usize = 0;
    while (start < least and old[start] == new[start]) start += 1;
    while (start > 0 and (inside(old, start) or inside(new, start))) start -= 1;
    var tail: usize = 0;
    while (tail < least - start and old[old.len - 1 - tail] == new[new.len - 1 - tail]) tail += 1;
    while (tail > 0 and (inside(old, old.len - tail) or inside(new, new.len - tail))) tail -= 1;
    return .{ .start = start, .old_end = old.len - tail, .new_end = new.len - tail };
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
    while (true) {
        const m = try client.read(1000);
        if (m.type != .signal) return m;
        m.deinit(t.allocator);
    }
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
    defer b.forget();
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
    defer b.forget();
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

/// A core with a main window and a dialog that opens and closes.
const TwoWindows = struct {
    main: Window = .{ .size = .{ .w = 200, .h = 100 } },
    ask: Window = .{ .size = .{ .w = 100, .h = 50 } },
    open: bool = false,
    withdrawn: bool = false,

    fn of(ctx: *anyopaque) *TwoWindows {
        return @ptrCast(@alignCast(ctx));
    }
    fn root(ctx: *anyopaque, w: *Window) ?plat.AccessNode {
        const c = of(ctx);
        const dialog = w == &c.ask;
        return .{ .id = if (dialog) 0x20 else 0x10, .role = "window", .name = "", .rect = .{ .w = w.size.w, .h = w.size.h }, .parent = null, .dialog = dialog, .hidden = dialog and c.withdrawn };
    }
    fn nodes(ctx: *anyopaque, w: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        out.append(gpa, root(ctx, w).?) catch {};
        out.append(gpa, .{ .id = 0x21, .role = "button", .name = "Yes", .rect = .{}, .parent = 0 }) catch {};
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        const c = of(ctx);
        out.append(gpa, &c.main) catch {};
        if (c.open) out.append(gpa, &c.ask) catch {};
    }
    fn title(ctx: *anyopaque, w: *Window) []const u8 {
        return if (w == &of(ctx).ask) "Save changes?" else "Notes";
    }
    fn none(_: *anyopaque) ?*Window {
        return null;
    }
};

/// A bridge on one end of a socket, and a reader on the other end.
/// The test of a backend uses it too.
pub const Wire = struct {
    fds: [2]i32 = undefined,
    server: dbus.Conn = undefined,
    client: dbus.Conn = undefined,
    bridge: Bridge = undefined,
    /// The nodes that came into the cache of the reader and that went.
    added: u32 = 0,
    removed: u32 = 0,

    pub fn init(x: *Wire, hook: plat.AccessTree, windows: Windows) !void {
        const linux = std.os.linux;
        if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &x.fds))) < 0) return error.SkipZigTest;
        x.server = .{ .gpa = t.allocator, .fd = x.fds[0], .unique = @constCast(":1.1") };
        x.client = .{ .gpa = t.allocator, .fd = x.fds[1] };
        x.bridge = .{ .gpa = t.allocator, .conn = &x.server, .hook = hook, .windows = windows };
        x.server.objects = .{ .ctx = &x.bridge, .call = Bridge.handle };
    }

    pub fn deinit(x: *Wire) void {
        x.bridge.forget();
        x.server.pending.deinit(t.allocator);
        x.client.pending.deinit(t.allocator);
        for (x.fds) |fd| _ = std.os.linux.close(fd);
    }

    /// The next signals as lines `NODE MEMBER DETAIL NUMBER VALUE`, with
    /// the end of the path of the node, until none waits.
    pub fn heard(x: *Wire, out: []u8) ![]const u8 {
        var at: usize = 0;
        while (try x.client.readable(0)) {
            const m = try x.client.read(1000);
            defer m.deinit(t.allocator);
            // The signals of the cache have a test of their own.
            if (std.mem.eql(u8, m.path, cache_path)) {
                if (std.mem.eql(u8, m.member, "AddAccessible")) x.added += 1 else x.removed += 1;
                continue;
            }
            var r = m.reader();
            const detail = try r.string();
            const d1 = try r.uint();
            _ = try r.uint();
            const sig = try r.signature();
            var num: [16]u8 = undefined;
            const value = if (std.mem.eql(u8, sig, "s")) try r.string() else if (std.mem.eql(u8, sig, "(so)")) v: {
                try r.alignTo(8);
                _ = try r.string();
                break :v (try r.string())[node_prefix.len..];
            } else if (std.mem.eql(u8, sig, "d")) try std.fmt.bufPrint(&num, "{d}", .{try r.double()}) else try std.fmt.bufPrint(&num, "{d}", .{try r.uint()});
            const line = try std.fmt.bufPrint(out[at..], "{s} {s} {s} {d} {s}\n", .{ m.path[node_prefix.len..], m.member, detail, d1, value });
            at += line.len;
        }
        return out[0..at];
    }
};

test "atspi: a dialog has its own tree from its opening to its close, and its number does not come again" {
    var core: TwoWindows = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = TwoWindows.nodes, .root = TwoWindows.root }, .{ .ctx = &core, .list = TwoWindows.list, .title = TwoWindows.title, .active = TwoWindows.none });
    defer x.deinit();
    const b = &x.bridge;
    var buf: [2048]u8 = undefined;

    // The windows of the start give no signal: the reader finds them.
    b.update();
    b.activate(&core.main, true);
    try t.expectEqualStrings("0_10 Activate  0 0\n0_10 StateChanged active 1 0\n", try x.heard(&buf));

    // The dialog comes, and then its focus and the keyboard. The focus
    // waits for the keyboard.
    core.open = true;
    b.focus(&core.ask, 0x21);
    b.activate(&core.main, false);
    b.activate(&core.ask, true);
    try t.expectEqualStrings(
        \\root ChildrenChanged add 1 1_20
        \\1_20 Create  0 0
        \\0_10 Deactivate  0 0
        \\0_10 StateChanged active 0 0
        \\1_20 Activate  0 0
        \\1_20 StateChanged active 1 0
        \\1_21 StateChanged focused 1 0
        \\1_21 Focus  0 0
        \\
    , try x.heard(&buf));

    // Its role is `dialog`, and its name is its own title.
    const role = try ask(&x.client, &x.server, node_prefix ++ "1_20", "org.a11y.atspi.Accessible", "GetRole", "", "");
    defer role.deinit(t.allocator);
    var rr = role.reader();
    try t.expectEqual(@as(u32, 16), try rr.uint());
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.a11y.atspi.Accessible");
    w.string("Name");
    const name = try ask(&x.client, &x.server, node_prefix ++ "1_20", "org.freedesktop.DBus.Properties", "Get", "ss", try w.bytes());
    defer name.deinit(t.allocator);
    var rn = name.reader();
    _ = try rn.signature();
    try t.expectEqualStrings("Save changes?", try rn.string());

    // The close. The next dialog in the same memory is another object.
    core.open = false;
    b.closed(&core.ask);
    try t.expectEqualStrings("1_20 Destroy  0 0\nroot ChildrenChanged remove 1 1_20\n", try x.heard(&buf));
    core.open = true;
    b.update();
    try t.expectEqualStrings("root ChildrenChanged add 1 2_20\n2_20 Create  0 0\n", try x.heard(&buf));
    const old = try ask(&x.client, &x.server, node_prefix ++ "1_20", "org.a11y.atspi.Accessible", "GetState", "", "");
    defer old.deinit(t.allocator);
    var ro = old.reader();
    _ = try ro.beginArray(4);
    try t.expectEqual(@as(u32, 1) << State.defunct, try ro.uint());

    // `wm withdraw` ends the window for a reader.
    core.withdrawn = true;
    b.update();
    try t.expectEqualStrings("2_20 Destroy  0 0\nroot ChildrenChanged remove 1 2_20\n", try x.heard(&buf));
}

test "atspi: the end of the bus ends the poll of its descriptor" {
    var core: TwoWindows = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = TwoWindows.nodes, .root = TwoWindows.root }, .{ .ctx = &core, .list = TwoWindows.list, .title = TwoWindows.title, .active = TwoWindows.none });
    defer x.deinit();
    try t.expectEqual(x.fds[0], x.bridge.pollFd());
    _ = std.os.linux.shutdown(x.fds[1], std.os.linux.SHUT.RDWR);
    x.bridge.onReadable();
    try t.expectEqual(@as(i32, -1), x.bridge.pollFd());
    x.bridge.focus(&core.main, 0x21);
}

test "atspi: a clock with the focus is told twice, then when it rests, and at once after a key" {
    const s = std.time.us_per_s;
    var p: Track = .init(0, 100 * s);
    // The ticks of a clock, one in a second.
    try t.expectEqual(Track.Step.tell, p.step(1, 100 * s, true, false));
    try t.expectEqual(Track.Step.tell, p.step(2, 101 * s, true, false));
    var i: u64 = 3;
    while (i < 60) : (i += 1) {
        const now: i64 = @intCast((99 + i) * s);
        try t.expectEqual(Track.Step{ .wait = now + rest_us }, p.step(i, now, true, false));
    }
    // It rests, and the last text goes out, one time.
    try t.expectEqual(Track.Step{ .wait = 168 * s }, p.step(59, 167 * s, true, false));
    try t.expectEqual(Track.Step.tell, p.step(59, 168 * s, true, false));
    try t.expectEqual(Track.Step.none, p.step(59, 169 * s, true, false));
    // It starts again, and a key tells the text of now.
    for (60..64, 170..) |v, at| _ = p.step(v, @as(i64, @intCast(at)) * s, true, false);
    try t.expectEqual(Track.Step.tell, p.step(63, 174 * s, true, true));
    // Nobody hears a node with no focus: its clock gives one event in a second.
    var q: Track = .init(0, 0);
    var told: u32 = 0;
    for (1..101) |v| told += @intFromBool(q.step(v, @as(i64, @intCast(v)) * (s / 10), false, false) == .tell);
    try t.expectEqual(@as(u32, 11), told);
    // Each change with a rest before it is told.
    var r: Track = .init(0, 0);
    for (1..6) |v| try t.expectEqual(Track.Step.tell, r.step(v, @as(i64, @intCast(v)) * rest_us, true, false));
}

test "atspi: the changed part of a text starts and ends at a code point" {
    const cases = [_]struct { []const u8, []const u8, []const u8, []const u8 }{
        .{ "Ada", "Adam", "", "m" }, .{ "aab", "ab", "a", "" }, .{ "x\u{e9}y", "x\u{e8}y", "\u{e9}", "\u{e8}" },
        .{ "", "new", "", "new" },   .{ "old", "", "old", "" }, .{ "\u{20ac}", "\u{20ac}\u{20ac}", "", "\u{20ac}" },
    };
    for (cases) |c| {
        const d = changedPart(c[0], c[1]).?;
        try t.expectEqualStrings(c[2], c[0][d.start..d.old_end]);
        try t.expectEqualStrings(c[3], c[1][d.start..d.new_end]);
    }
    try t.expect(changedPart("same", "same") == null);
}

/// A core with one window, a check box, a scale, and an entry that a test changes.
const Changing = struct {
    win: Window = .{ .size = .{ .w = 200, .h = 100 } },
    title: []const u8 = "Notes",
    name: []const u8 = "Bold",
    description: []const u8 = "",
    on: bool = false,
    off: bool = false,
    volume: f64 = 10,
    text: []const u8 = "Ada",
    password: bool = false,
    gone: bool = false,
    focus: u64 = 2,

    fn of(ctx: *anyopaque) *Changing {
        return @ptrCast(@alignCast(ctx));
    }
    fn nodes(ctx: *anyopaque, _: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        const c = of(ctx);
        out.append(gpa, .{ .id = 1, .role = "window", .name = "", .rect = .{}, .parent = null }) catch {};
        out.append(gpa, .{ .id = 2, .role = "check box", .name = c.name, .description = c.description, .rect = .{}, .parent = 0, .selected = c.on, .disabled = c.off, .focused = c.focus == 2 }) catch {};
        if (!c.gone) out.append(gpa, .{ .id = 3, .role = "slider", .name = "Volume", .rect = .{}, .parent = 0, .range = .{ .now = c.volume, .min = 0, .max = 100, .step = 1 } }) catch {};
        out.append(gpa, .{ .id = 4, .role = "text field", .name = "Name", .rect = .{}, .parent = 0, .focused = c.focus == 4 }) catch {};
    }
    fn value(ctx: *anyopaque, _: *Window, id: u64, gpa: std.mem.Allocator) ?plat.AccessValue {
        const c = of(ctx);
        if (id != 4) return null;
        return .{ .text = gpa.dupe(u8, if (c.password) "" else c.text) catch return null, .password = c.password };
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        out.append(gpa, &of(ctx).win) catch {};
    }
    fn titleOf(ctx: *anyopaque, _: *Window) []const u8 {
        return of(ctx).title;
    }
    fn active(ctx: *anyopaque) ?*Window {
        return &of(ctx).win;
    }
};

test "atspi: a new name, description, value, state, title, and text give their events" {
    var core: Changing = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = Changing.nodes, .value = Changing.value }, .{ .ctx = &core, .list = Changing.list, .title = Changing.titleOf, .active = Changing.active });
    defer x.deinit();
    const b = &x.bridge;
    b.active = &core.win;
    var buf: [2048]u8 = undefined;
    const s = std.time.us_per_s;
    // The first look learns the nodes and tells nothing.
    b.update();
    b.look(&core.win, 1000 * s);
    try t.expectEqualStrings("", try x.heard(&buf));

    core.name = "Bold text";
    core.description = "Makes it bold";
    core.on = true;
    core.off = true;
    core.volume = 11.5;
    core.title = "Notes *";
    b.look(&core.win, 1001 * s);
    try t.expectEqualStrings(
        \\0_1 PropertyChange accessible-name 0 Notes *
        \\0_2 PropertyChange accessible-name 0 Bold text
        \\0_2 PropertyChange accessible-description 0 Makes it bold
        \\0_2 StateChanged enabled 0 0
        \\0_2 StateChanged sensitive 0 0
        \\0_2 StateChanged checked 1 0
        \\0_3 PropertyChange accessible-value 0 11.5
        \\
    , try x.heard(&buf));
    b.look(&core.win, 1002 * s);
    try t.expectEqualStrings("", try x.heard(&buf));

    // The text of the widget with the focus: only the part that changed.
    core.focus = 4;
    b.focus(&core.win, 4);
    _ = try x.heard(&buf);
    core.text = "Adam";
    b.look(&core.win, 1003 * s);
    try t.expectEqualStrings("0_4 TextChanged insert 3 m\n", try x.heard(&buf));
    core.text = "Eve";
    b.look(&core.win, 1004 * s);
    try t.expectEqualStrings("0_4 TextChanged delete 0 Adam\n0_4 TextChanged insert 0 Eve\n", try x.heard(&buf));
    // A text that becomes a password, or is one no more, stays silent.
    core.password = true;
    b.look(&core.win, 1005 * s);
    core.password = false;
    b.look(&core.win, 1006 * s);
    try t.expectEqualStrings("", try x.heard(&buf));

    // A node that went and comes back is new.
    core.gone = true;
    b.look(&core.win, 1007 * s);
    try t.expect(std.mem.indexOf(u8, try x.heard(&buf), "0_1 ChildrenChanged remove ") != null);
    try t.expectEqual(@as(u32, 3), b.shown.items[0].items.count());
    core.gone = false;
    core.volume = 50;
    b.look(&core.win, 1008 * s);
    try t.expect(std.mem.indexOf(u8, try x.heard(&buf), "0_1 ChildrenChanged add ") != null);

    // The scale has the interface of a value.
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.a11y.atspi.Value");
    w.string("MaximumValue");
    const max = try ask(&x.client, &x.server, node_prefix ++ "0_3", "org.freedesktop.DBus.Properties", "Get", "ss", try w.bytes());
    defer max.deinit(t.allocator);
    var r = max.reader();
    try t.expectEqualStrings("d", try r.signature());
    try t.expectEqual(@as(f64, 100), try r.double());
}

test "atspi: a clock in the title is quiet, and the wait of the backend ends when a text is due" {
    var core: Changing = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = Changing.nodes, .value = Changing.value }, .{ .ctx = &core, .list = Changing.list, .title = Changing.titleOf, .active = Changing.active });
    defer x.deinit();
    const b = &x.bridge;
    b.active = &core.win;
    var buf: [2048]u8 = undefined;
    b.update();
    // After a look with no change, the backend waits with no limit.
    b.look(&core.win, nowUs());
    try t.expect(b.leftUs() == null);
    b.changed(&core.win);
    try t.expect(b.leftUs().? <= look_us);

    const start = nowUs();
    var told: usize = 0;
    var titles: [30][8]u8 = undefined;
    for (&titles, 0..) |*title, i| {
        core.title = try std.fmt.bufPrint(title, "12:00:{d:0>2}", .{i});
        b.look(&core.win, start + @as(i64, @intCast(i)) * std.time.us_per_s);
        told += std.mem.count(u8, try x.heard(&buf), "accessible-name");
    }
    try t.expectEqual(@as(usize, calm_changes), told);
    const left = b.leftUs().?;
    try t.expect(left > 29 * std.time.us_per_s and left <= 29 * std.time.us_per_s + rest_us);
    b.look(&core.win, start + 40 * std.time.us_per_s);
    try t.expectEqualStrings("0_1 PropertyChange accessible-name 0 12:00:29\n", try x.heard(&buf));
}

/// A core with many buttons in one window, which counts its walks. The
/// signals of its nodes fit into the buffer of the socket of the test.
const Large = struct {
    win: Window = .{ .size = .{ .w = 200, .h = 100 } },
    walks: u32 = 0,
    name: []const u8 = "Save",

    fn of(ctx: *anyopaque) *Large {
        return @ptrCast(@alignCast(ctx));
    }
    fn root(_: *anyopaque, _: *Window) ?plat.AccessNode {
        return .{ .id = 1, .role = "window", .name = "", .rect = .{}, .parent = null };
    }
    fn nodes(ctx: *anyopaque, _: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        const c = of(ctx);
        c.walks += 1;
        out.append(gpa, root(ctx, &c.win).?) catch {};
        for (0..100) |i| out.append(gpa, .{ .id = 0x100 + i, .role = "button", .name = c.name, .rect = .{}, .parent = 0 }) catch {};
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        out.append(gpa, &of(ctx).win) catch {};
    }
    fn title(_: *anyopaque, _: *Window) []const u8 {
        return "Large";
    }
    fn none(_: *anyopaque) ?*Window {
        return null;
    }
};

test "atspi: the calls of a reader walk the widgets of a large window one time until they change" {
    var core: Large = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = Large.nodes, .root = Large.root }, .{ .ctx = &core, .list = Large.list, .title = Large.title, .active = Large.none });
    defer x.deinit();
    const b = &x.bridge;
    b.update();
    core.walks = 0;
    var path: [96]u8 = undefined;
    for (0..100) |i| {
        const m = try ask(&x.client, &x.server, writePath(&path, 0, 0x100 + i), "org.a11y.atspi.Accessible", "GetIndexInParent", "", "");
        defer m.deinit(t.allocator);
        var r = m.reader();
        try t.expectEqual(@as(u32, @intCast(i)), try r.uint());
    }
    // The window has one child, the panel with the buttons.
    const top = try ask(&x.client, &x.server, writePath(&path, 0, 1), "org.a11y.atspi.Accessible", "GetChildren", "", "");
    defer top.deinit(t.allocator);
    var rt = top.reader();
    const end = try rt.beginArray(8);
    try rt.alignTo(8);
    _ = try rt.string();
    const pane = parsePath(try rt.string()).?;
    try t.expectEqual(end, rt.pos);
    const in_pane = try ask(&x.client, &x.server, writePath(&path, 0, pane.id), "org.a11y.atspi.Accessible", "GetChildren", "", "");
    defer in_pane.deinit(t.allocator);
    try t.expectEqual(@as(usize, 100), std.mem.count(u8, in_pane.body, node_prefix));

    // With no change of the core, no call and no look walks again.
    try t.expect(core.walks <= 1);

    // After the focus moves, the next call sees the widgets of now.
    core.name = "Print";
    b.focus(&core.win, 0x100);
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.a11y.atspi.Accessible");
    w.string("Name");
    const m = try ask(&x.client, &x.server, writePath(&path, 0, 0x100), "org.freedesktop.DBus.Properties", "Get", "ss", try w.bytes());
    defer m.deinit(t.allocator);
    var r = m.reader();
    _ = try r.signature();
    try t.expectEqualStrings("Print", try r.string());
}

test "atspi: the cache of a reader gets each node of a window in one answer, and each node that comes or goes" {
    var core: TwoWindows = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = TwoWindows.nodes, .root = TwoWindows.root }, .{ .ctx = &core, .list = TwoWindows.list, .title = TwoWindows.title, .active = TwoWindows.none });
    defer x.deinit();
    const b = &x.bridge;
    var buf: [2048]u8 = undefined;
    b.update();
    _ = try x.heard(&buf);
    try t.expectEqual(@as(u32, 2), x.added);

    const m = try ask(&x.client, &x.server, cache_path, "org.a11y.atspi.Cache", "GetItems", "", "");
    defer m.deinit(t.allocator);
    try t.expectEqualStrings("a" ++ cache_item, m.signature);
    var r = m.reader();
    const end = try r.beginArray(8);
    const Want = struct { path: []const u8, parent: []const u8, kids: u32, name: []const u8, role: u32 };
    for ([_]Want{
        .{ .path = node_prefix ++ "0_10", .parent = root_path, .kids = 1, .name = "Notes", .role = 23 },
        .{ .path = node_prefix ++ "0_21", .parent = node_prefix ++ "0_10", .kids = 0, .name = "Yes", .role = 43 },
    }) |want| {
        try r.alignTo(8);
        for ([_][]const u8{ want.path, root_path, want.parent }) |path| {
            try r.alignTo(8);
            try t.expectEqualStrings(":1.1", try r.string());
            try t.expectEqualStrings(path, try r.string());
        }
        try t.expectEqual(@as(u32, 0), try r.uint());
        try t.expectEqual(want.kids, try r.uint());
        const names = try r.beginArray(4);
        try t.expectEqualStrings("org.a11y.atspi.Accessible", try r.string());
        while (r.pos < names) _ = try r.string();
        try t.expectEqualStrings(want.name, try r.string());
        try t.expectEqual(want.role, try r.uint());
        try t.expectEqualStrings("", try r.string());
        const states = try r.beginArray(4);
        while (r.pos < states) _ = try r.uint();
    }
    try t.expectEqual(end, r.pos);
}

/// A core with one entry whose text and caret the test sets.
const Typing = struct {
    win: Window = .{ .size = .{ .w = 200, .h = 100 } },
    text: []const u8 = "red green",
    caret: u32 = 0,
    first: u32 = 0,
    last: u32 = 0,
    mapped: bool = true,

    fn of(ctx: *anyopaque) *Typing {
        return @ptrCast(@alignCast(ctx));
    }
    fn nodes(_: *anyopaque, _: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        out.append(gpa, .{ .id = 1, .role = "window", .name = "", .rect = .{}, .parent = null }) catch {};
        out.append(gpa, .{ .id = 2, .role = "text field", .name = "Color", .rect = .{}, .parent = 0, .focused = true }) catch {};
    }
    fn edit(ctx: *anyopaque, _: *Window, id: u64) ?plat.AccessEdit {
        const c = of(ctx);
        return if (id == 2 and c.mapped) .{ .chars = a11ytext.count(c.text), .caret = c.caret, .first = c.first, .last = c.last } else null;
    }
    fn span(ctx: *anyopaque, _: *Window, id: u64, unit: plat.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?plat.AccessSpan {
        return if (id == 2) a11ytext.spanIn(of(ctx).text, unit, at, end, gpa) else null;
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        out.append(gpa, &of(ctx).win) catch {};
    }
    fn title(_: *anyopaque, _: *Window) []const u8 {
        return "Typing";
    }
    fn active(ctx: *anyopaque) ?*Window {
        return &of(ctx).win;
    }
};

test "atspi: a move of the caret and a selection are told at once, and the letter and the word at the caret are given" {
    var core: Typing = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = Typing.nodes, .edit = Typing.edit, .span = Typing.span }, .{ .ctx = &core, .list = Typing.list, .title = Typing.title, .active = Typing.active });
    defer x.deinit();
    const b = &x.bridge;
    b.active = &core.win;
    var buf: [2048]u8 = undefined;
    b.update();
    b.focus(&core.win, 2);
    _ = try x.heard(&buf);

    // Each move goes out with no wait for the next look at the window.
    for ([_]u32{ 1, 4 }) |to| {
        core.caret = to;
        b.changed(&core.win);
        try t.expectEqual(@as(?i64, 0), b.leftUs());
        b.update();
        var line: [64]u8 = undefined;
        try t.expectEqualStrings(try std.fmt.bufPrint(&line, "0_2 TextCaretMoved  {d} 0\n", .{to}), try x.heard(&buf));
    }
    core.first = 4;
    core.last = 9;
    b.changed(&core.win);
    b.update();
    try t.expectEqualStrings("0_2 TextSelectionChanged  0 0\n", try x.heard(&buf));

    // A letter that is typed: the text, and then the caret.
    core = .{ .win = core.win, .text = "red dgreen", .caret = 5 };
    b.changed(&core.win);
    b.update();
    try t.expectEqualStrings("0_2 TextChanged insert 4 d\n0_2 TextCaretMoved  5 0\n0_2 TextSelectionChanged  0 0\n", try x.heard(&buf));

    // A field that has the focus before it is on the screen.
    core = .{ .win = core.win, .mapped = false };
    b.focus(&core.win, 2);
    core.mapped = true;
    b.look(&core.win, nowUs());
    core.caret = 1;
    b.changed(&core.win);
    _ = try x.heard(&buf);
    b.update();
    try t.expectEqualStrings("0_2 TextCaretMoved  1 0\n", try x.heard(&buf));

    // The letter (0), the word (1), and the line (3) at a place.
    core.text = "red green";
    for ([_]struct { u32, u32, []const u8, u32, u32 }{ .{ 4, 0, "g", 4, 5 }, .{ 5, 1, "green", 4, 9 }, .{ 1, 1, "red ", 0, 4 }, .{ 9, 0, "", 9, 9 }, .{ 2, 3, "red green", 0, 9 } }) |want| {
        var w: dbus.Writer = .{ .gpa = t.allocator };
        defer w.deinit();
        w.uint(want[0]);
        w.uint(want[1]);
        const m = try ask(&x.client, &x.server, node_prefix ++ "0_2", "org.a11y.atspi.Text", "GetStringAtOffset", "iu", try w.bytes());
        defer m.deinit(t.allocator);
        try t.expectEqualStrings("sii", m.signature);
        var r = m.reader();
        try t.expectEqualStrings(want[2], try r.string());
        try t.expectEqual(want[3], try r.uint());
        try t.expectEqual(want[4], try r.uint());
    }

    // Both ways over a letter with its own accent, the sentences, and the
    // ends of the words and the sentences.
    const Ask = struct { []const u8, []const u8, u32, u32, []const u8, u32, u32 };
    for ([_]Ask{
        .{ "e\u{301}X", "GetStringAtOffset", 0, 0, "e\u{301}", 0, 2 },
        .{ "e\u{301}X", "GetStringAtOffset", 1, 0, "e\u{301}", 0, 2 },
        .{ "e\u{301}X", "GetTextAfterOffset", 0, 0, "X", 2, 3 },
        .{ "e\u{301}X", "GetTextAfterOffset", 1, 0, "X", 2, 3 },
        .{ "e\u{301}X", "GetTextBeforeOffset", 2, 0, "e\u{301}", 0, 2 },
        .{ "One. Two.", "GetStringAtOffset", 1, 2, "One. ", 0, 5 },
        .{ "One. Two.", "GetStringAtOffset", 6, 2, "Two.", 5, 9 },
        .{ "One. Two.", "GetTextAtOffset", 6, 3, "Two.", 5, 9 },
        .{ "One. Two.", "GetTextAtOffset", 6, 4, " Two.", 4, 9 },
        .{ "One. Two.", "GetTextBeforeOffset", 6, 4, "One.", 0, 4 },
        .{ "red green", "GetTextAtOffset", 5, 1, "green", 4, 9 },
        .{ "red green", "GetTextAtOffset", 5, 2, " green", 3, 9 },
        .{ "red green", "GetTextAtOffset", 1, 2, "red", 0, 3 },
        .{ "red green", "GetTextBeforeOffset", 5, 2, "red", 0, 3 },
        .{ "red green", "GetTextAfterOffset", 1, 2, " green", 3, 9 },
    }) |want| {
        core.text = want[0];
        var w: dbus.Writer = .{ .gpa = t.allocator };
        defer w.deinit();
        w.uint(want[2]);
        w.uint(want[3]);
        const m = try ask(&x.client, &x.server, node_prefix ++ "0_2", "org.a11y.atspi.Text", want[1], "iu", try w.bytes());
        defer m.deinit(t.allocator);
        var r = m.reader();
        try t.expectEqualStrings(want[4], try r.string());
        try t.expectEqual(want[5], try r.uint());
        try t.expectEqual(want[6], try r.uint());
    }
}

/// A core that gets a frame with a switch in it while its window is open.
const Growing = struct {
    win: Window = .{ .size = .{ .w = 200, .h = 100 } },
    more: bool = false,
    on: bool = false,
    rows: u32 = 0,

    fn of(ctx: *anyopaque) *Growing {
        return @ptrCast(@alignCast(ctx));
    }
    fn nodes(ctx: *anyopaque, _: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
        const c = of(ctx);
        out.append(gpa, .{ .id = 1, .role = "window", .name = "", .rect = .{}, .parent = null }) catch {};
        out.append(gpa, .{ .id = 2, .role = "button", .name = "More", .rect = .{}, .parent = 0 }) catch {};
        for (0..c.rows) |i| out.append(gpa, .{ .id = 0x100 + i, .role = "label", .name = "Row", .rect = .{}, .parent = 0 }) catch {};
        if (!c.more) return;
        out.append(gpa, .{ .id = 3, .role = "group", .name = "", .rect = .{}, .parent = 0 }) catch {};
        out.append(gpa, .{ .id = 4, .role = "switch", .name = "Night", .rect = .{}, .parent = 2 + c.rows, .selected = c.on }) catch {};
    }
    fn list(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        out.append(gpa, &of(ctx).win) catch {};
    }
    fn title(_: *anyopaque, _: *Window) []const u8 {
        return "Growing";
    }
    fn none(_: *anyopaque) ?*Window {
        return null;
    }
};

test "atspi: a widget that comes into an open window or goes is told one time, and a switch is a toggle button" {
    var core: Growing = .{};
    var x: Wire = .{};
    try x.init(.{ .ctx = &core, .call = Growing.nodes }, .{ .ctx = &core, .list = Growing.list, .title = Growing.title, .active = Growing.none });
    defer x.deinit();
    const b = &x.bridge;
    var buf: [2048]u8 = undefined;
    const s = std.time.us_per_s;
    b.update();
    b.look(&core.win, 1000 * s);
    try t.expectEqualStrings("", try x.heard(&buf));
    core.more = true;
    b.look(&core.win, 1001 * s);
    try t.expectEqualStrings("0_1 ChildrenChanged add 1 0_3\n", try x.heard(&buf));

    try t.expectEqual(@as(u32, 62), roleNumber("switch", false));
    core.on = true;
    b.look(&core.win, 1002 * s);
    const told = try x.heard(&buf);
    try t.expect(std.mem.indexOf(u8, told, "0_4 StateChanged pressed 1 0\n") != null);

    // Of many widgets at once, only the first ones are told.
    core.rows = 40;
    b.look(&core.win, 1003 * s);
    try t.expectEqual(@as(usize, max_told), std.mem.count(u8, try x.heard(&buf), "ChildrenChanged add"));
    core.rows = 0;
    b.look(&core.win, 1004 * s);
    try t.expectEqual(@as(usize, max_told), std.mem.count(u8, try x.heard(&buf), "ChildrenChanged remove"));
    core.more = false;
    b.look(&core.win, 1005 * s);
    try t.expectEqualStrings("0_1 ChildrenChanged remove 1 0_3\n", try x.heard(&buf));
}
