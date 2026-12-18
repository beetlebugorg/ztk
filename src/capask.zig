//! Asks the user for a capability at its first use (ztk#1937,
//! docs/dev/capability-dialog.md).
//!
//! `install` puts a native command in the place of the command of ztcl
//! for a name with no command (`Interp.missing`) in the main interpreter
//! of a run with a window. A name of a capability that is off
//! (`errreport.ofCommand`) opens the dialog; each other name goes to the
//! command of before, which runs the `unknown` of the script.
//!
//! The dialog is a toplevel of ztk made in Zig, with sealed widgets: the
//! paths are not in `App.find` and `App.lookup`, the widget commands
//! fail, `winfo children` leaves them out, and `bind.deliver` runs no
//! binding on them. So a script cannot press a button, read the answer,
//! or change the text. A sealed widget gets only the input of the
//! backend: an event of `event generate` or `ztk::inject` is dropped
//! (`App.synthetic`). The wait is a nested event loop, as for
//! `tk_messageBox`, so the timers of the script keep running.
//!
//! "Allow once" calls `Interp.allow` with the bit of the capability and
//! runs the words again, so the script sees no error. "Always allow"
//! also writes the store of the answers of `ztk run` and `ztcl run`
//! (`~/.ztcl_allow`): a line for the hash of the path and the text of
//! the script, or the line of the project for `ztk run` (runperm.zig).
//! "Don't allow", Escape, Return, and the close button of the window
//! give the error of before, and the dialog does not come again for that
//! capability in the run. A use while the dialog is open gets the error.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const widget = @import("widget.zig");
const pack = @import("pack.zig");
const focus = @import("focus.zig");
const bind = @import("bind.zig");
const errreport = @import("errreport.zig");
const runperm = @import("runperm.zig");
const toplevel = @import("widgets/toplevel.zig");
const label = @import("widgets/label.zig");
const button = @import("widgets/button.zig");
const frame = @import("widgets/frame.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Capability = ztcl.interp.Capability;
const sa = ztcl.scriptallow;
const consent = ztcl.consent;

pub const Answer = enum { once, always, deny };

/// Where "Always allow" writes.
pub const Store = union(enum) {
    /// No store: the dialog has no button "Always allow".
    none,
    /// A script: the hash of its real path and its text.
    script: [64]u8,
    /// A project of `ztk run`: the hash of its code.
    project: [64]u8,
};

pub const Options = struct {
    io: Io,
    home: ?[]const u8,
    /// The name of the app in the dialog.
    name: []const u8,
    store: Store = .none,
    /// The folder of the project and the confinement of the run, for the
    /// stored answers.
    where: runperm.Where = .{ .folder = null, .confine = "" },
};

pub const State = struct {
    prev: ztcl.interp.Command,
    io: Io,
    home: ?[]const u8,
    name: []const u8,
    store: Store,
    /// Borrowed: it lives as long as the run.
    where: runperm.Where,
    /// The capabilities of "Don't allow" in this run.
    denied: u64 = 0,
    busy: bool = false,
    answer: ?Answer = null,
    top: ?*Widget = null,
    buttons: [3]?*Widget = .{ null, null, null },
    serial: u32 = 0,
    /// The rules that "Allow once" of a connection adds to `Interp.hosts.net`,
    /// and the hosts and ports of "Don't allow", in `net_arena`.
    net_arena: std.heap.ArenaAllocator,
    rules: std.ArrayList(ztcl.sock.Rule) = .empty,
    refused: std.StringHashMapUnmanaged(void) = .empty,
    /// Tests: called once the dialog shows, with the buttons.
    shown: ?*const fn (app: *App, buttons: [3]?*Widget) void = null,
};

/// Installs the dialog in the main interpreter of `app`.
pub fn install(app: *App, o: Options) !void {
    const st = try app.gpa.create(State);
    st.* = .{ .prev = app.it.missing, .io = o.io, .home = o.home, .name = try app.gpa.dupe(u8, o.name), .store = o.store, .where = o.where, .net_arena = .init(app.gpa) };
    app.capask = st;
    app.it.missing = .{ .name = "unknown", .impl = .{ .native = cmdMissing } };
    app.it.hosts.net_ask = netAsk;
    app.it.hosts.net_ask_ctx = app;
}

pub fn deinit(app: *App) void {
    const st = app.capask orelse return;
    app.it.missing = st.prev;
    app.it.hosts.net_ask = null;
    app.it.hosts.net_ask_ctx = null;
    // The policy holds the rules of the arena.
    if (st.rules.items.len > 0) app.it.hosts.net = .loopback;
    st.net_arena.deinit();
    app.gpa.free(st.name);
    app.gpa.destroy(st);
    app.capask = null;
}

/// The capabilities of the lines of the store for the script of hash
/// `key`, to turn on at the start of a run.
pub fn storedScript(io: Io, a: std.mem.Allocator, home: ?[]const u8, key: []const u8, confine: []const u8) u64 {
    const store = consent.readStore(runperm.asker(io, a, home));
    return linesOf(a, store.text, key, confine, null);
}

/// The capabilities of the lines for `key` in `text`, and with `out`, the
/// text with those lines left out.
fn linesOf(a: std.mem.Allocator, text: []const u8, key: []const u8, want: []const u8, out: ?*std.ArrayList(u8)) u64 {
    var bits: u64 = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var f = std.mem.splitScalar(u8, line, '\t');
        const k = f.next() orelse "";
        const names = f.next();
        const confine = f.next();
        const mine = std.mem.eql(u8, k, key) and names != null and confine != null and f.next() == null and
            want.len > 0 and std.mem.eql(u8, confine.?, want);
        if (mine) {
            if (Capability.parse(names.?)) |b| bits |= b;
        } else if (out) |o| if (line.len > 0) {
            o.appendSlice(a, line) catch {};
            o.append(a, '\n') catch {};
        };
    }
    return bits;
}

fn saveScript(st: *State, a: std.mem.Allocator, key: []const u8, bit: u64) bool {
    const q = runperm.asker(st.io, a, st.home);
    const store = consent.readStore(q);
    const path = store.path orelse return false;
    var rest: std.ArrayList(u8) = .empty;
    const confine = st.where.confine;
    if (confine.len == 0 or !sa.storable(confine)) return false;
    const have = linesOf(a, store.text, key, confine, &rest);
    const line = sa.storeLine(a, key, sa.withIncluded(have | bit), confine) catch return false;
    const all = std.mem.concat(a, u8, &.{ rest.items, line }) catch return false;
    return consent.saveStore(q, path, all);
}

fn save(st: *State, a: std.mem.Allocator, bit: u64) bool {
    switch (st.store) {
        .none => return false,
        .script => |k| return saveScript(st, a, &k, bit),
        .project => |code| {
            const p = (runperm.pending(st.io, a, st.home, st.where, bit, 0, null, null, code) catch return false) orelse return true;
            return runperm.save(st.io, a, st.home, p) catch false;
        },
    }
}

/// The words of the dialog for a capability: what the app asks, and a
/// warning for a capability with the power of the user.
fn about(cap: []const u8) struct { []const u8, ?[]const u8 } {
    const full = "This gives the app the full power of your user account. It is not sandboxed.";
    const table = [_]struct { []const u8, []const u8, ?[]const u8 }{
        .{ "exec", "run other programs", full },
        .{ "launch", "open files and links in other apps", full },
        .{ "socket", "open network connections", null },
        .{ "interp", "make interpreters", null },
        .{ "sqlite", "open databases", null },
        .{ "event", "use timers and events", null },
        .{ "audio", "play sounds", null },
        .{ "sysinfo", "read the processes, memory, and disks of this computer", null },
        .{ "notify", "show notifications", null },
        .{ "device", "use the battery, vibration, and network state", null },
        .{ "location", "know your location", null },
        .{ "sensors", "read the motion sensors", null },
        .{ "meter", "measure its use of compute and memory", null },
        .{ "thread", "run threads", null },
        .{ "hotkey", "listen to keys in other apps", null },
    };
    for (table) |row| if (std.mem.eql(u8, row[0], cap)) return .{ row[1], row[2] };
    return .{ "use a capability that is off", null };
}

fn cmdMissing(it: *ztcl.Interp, argv: []const Value, c: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const st = app.capask orelse return error.TclError;
    if (argv.len == 0 or it != app.it or st.busy or app.closing) return it.call(&st.prev, argv, c);
    const name = try it.str(argv[0]);
    const m = errreport.ofCommand(name) orelse return it.call(&st.prev, argv, c);
    const bit = Capability.parse(m.cap) orelse return it.call(&st.prev, argv, c);
    if (st.denied & bit != 0) return it.call(&st.prev, argv, c);
    const answer = ask(app, st, try capText(it.alloc(), st, m)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => .deny,
    };
    if (answer == .deny) {
        st.denied |= bit;
        return it.call(&st.prev, argv, c);
    }
    try it.allow(bit);
    // A store that cannot be written leaves the capability on for the run.
    if (answer == .always) _ = save(st, it.alloc(), bit);
    const cmd = it.findCommand(name) orelse return it.call(&st.prev, argv, c);
    return it.call(cmd, argv, c);
}

/// The capability to run the script again with, after the script ended
/// with the error `msg` of a capability that is off and the user allowed
/// it in the sealed dialog; null with no dialog, no such error, or no.
/// No Tcl runs: the script cannot answer for the user, and the name of
/// the script is text in a label, never a part of a script (ztk#F-01).
pub fn approveAfterError(app: *App, msg: []const u8) ?[]const u8 {
    const st = app.capask orelse return null;
    const m = errreport.missing(msg) orelse return null;
    // A command of a capability that is off asked already in cmdMissing.
    if (!std.mem.eql(u8, m.cap, "env")) return null;
    if (st.busy or app.closing) return null;
    if (Capability.parse(m.cap)) |bit| if (st.denied & bit != 0) return null;
    var text = capText(app.it.alloc(), st, m) catch return null;
    text.always = false;
    const answer = ask(app, st, text) catch return null;
    if (answer == .deny) return null;
    return m.cap;
}

/// Shows the dialog for `m` and waits for the answer.
/// The words of a dialog: the request, the detail, and whether it has
/// the button "Always allow".
pub const Text = struct { head: []const u8, detail: []const u8, always: bool };

/// The words of the dialog for the command of a capability.
fn capText(a: std.mem.Allocator, st: *const State, m: errreport.Missing) !Text {
    const what, const warn = about(m.cap);
    return .{
        .head = try std.fmt.allocPrint(a, "{s} wants to {s}.", .{ st.name, what }),
        .detail = try std.fmt.allocPrint(a, "It needs the capability \"{s}\" for the command \"{s}\".{s}{s}", .{ m.cap, m.what, if (warn != null) "\n\n" else "", warn orelse "" }),
        .always = st.store != .none,
    };
}

/// `Interp.hosts.net_ask`: the policy refuses a connection of the main
/// interpreter to `host` and `port`. "Allow once" adds a rule for the
/// host and the port to `Interp.hosts.net` for the run, and ztcl checks the
/// policy again. The dialog has no "Always allow": the key `net` of a
/// project keeps a policy (runperm.zig).
fn netAsk(ctx: ?*anyopaque, it: *ztcl.Interp, host: []const u8, port: u16) bool {
    const app: *App = @ptrCast(@alignCast(ctx orelse return false));
    const st = app.capask orelse return false;
    if (it != app.it or st.busy or app.closing) return false;
    if (it.hosts.net == .any) return false;
    const a = it.alloc();
    const key = std.fmt.allocPrint(a, "{s}:{d}", .{ host, port }) catch return false;
    if (st.refused.contains(key)) return false;
    const text: Text = .{
        .head = std.fmt.allocPrint(a, "{s} wants to connect to {s}, port {d}.", .{ st.name, host, port }) catch return false,
        .detail = "The network policy of the app gives no connection to this host. \"Allow once\" lets the app connect to this host and port until it ends.",
        .always = false,
    };
    const answer = ask(app, st, text) catch .deny;
    const na = st.net_arena.allocator();
    if (answer == .deny) {
        st.refused.put(na, na.dupe(u8, key) catch return false, {}) catch {};
        return false;
    }
    addRule(it, st, host, port) catch return false;
    return true;
}

/// Adds a rule for `host` and `port` to the policy of `it`. The first
/// rule keeps the loopback of the policy `loopback`.
fn addRule(it: *ztcl.Interp, st: *State, host: []const u8, port: u16) !void {
    const na = st.net_arena.allocator();
    if (st.rules.items.len == 0) switch (it.hosts.net) {
        .loopback => {
            const p = (try ztcl.sock.parsePolicy(na, "allow=127.0.0.0/8,::1")).?;
            try st.rules.appendSlice(na, p.allow);
        },
        .allow => |r| try st.rules.appendSlice(na, r),
        .any => return,
    };
    const v6 = std.mem.indexOfScalar(u8, host, ':') != null;
    const text = try std.fmt.allocPrint(na, "allow={s}{s}{s}:{d}", .{ if (v6) "[" else "", host, if (v6) "]" else "", port });
    const p = (try ztcl.sock.parsePolicy(na, text)) orelse return error.BadHost;
    try st.rules.appendSlice(na, p.allow);
    it.hosts.net = .{ .allow = st.rules.items };
}

/// Shows the dialog with `text` and waits for the answer.
pub fn ask(app: *App, st: *State, text: Text) !Answer {
    st.busy = true;
    defer st.busy = false;
    st.answer = null;
    const top = try build(app, st, text);
    defer {
        st.top = null;
        st.buttons = .{ null, null, null };
        if (top.alive()) widget.destroy(top);
    }
    const saved_grab = app.grab.widget;
    const saved_focus = app.focus.current;
    const saved_synthetic = app.synthetic;
    app.grab.widget = top;
    app.synthetic = 0;
    defer {
        app.synthetic = saved_synthetic;
        if (app.grab.widget == top) app.grab.widget = saved_grab;
        if (saved_focus) |f| if (f.alive()) focus.set(app, f);
    }
    if (st.buttons[2]) |b| focus.set(app, b);
    if (st.shown) |f| f(app, st.buttons);
    while (st.answer == null and top.alive() and !app.closing) {
        // A wait can end before a timer is due, such as for a frame to
        // draw. Only a loop with no timer and no live backend can get no
        // answer.
        if (!try app.doOneEvent(true) and app.loop.nextTimeoutUs() == null and !app.platform.live) break;
    }
    return st.answer orelse .deny;
}

fn build(app: *App, st: *State, text: Text) !*Widget {
    const it = app.it;
    const a = it.alloc();
    st.serial +%= 1;
    const path = try std.fmt.allocPrint(a, ".ztk#ask{d}", .{st.serial});
    const msg = text.head;
    const detail = text.detail;
    const top = try widget.make(app, &toplevel.class, path, &.{ .{ .str = "-padx" }, .{ .str = "16" }, .{ .str = "-pady" }, .{ .str = "12" } });
    errdefer widget.destroy(top);
    const wm = app.wmOf(top);
    const title = try app.gpa.dupe(u8, "Permission");
    app.gpa.free(wm.title);
    wm.title = title;
    const head = try widget.make(app, &label.class, try cat(a, path, ".m"), &.{ .{ .str = "-text" }, .{ .str = msg }, .{ .str = "-font" }, .{ .str = "TkHeadingFont" }, .{ .str = "-anchor" }, .{ .str = "w" }, .{ .str = "-justify" }, .{ .str = "left" }, .{ .str = "-wraplength" }, .{ .str = "360" } });
    try pack.configure(head, .{ .fill = .x, .pady = 0, .pady_bottom = 6 });
    const body = try widget.make(app, &label.class, try cat(a, path, ".d"), &.{ .{ .str = "-text" }, .{ .str = detail }, .{ .str = "-anchor" }, .{ .str = "w" }, .{ .str = "-justify" }, .{ .str = "left" }, .{ .str = "-wraplength" }, .{ .str = "360" } });
    try pack.configure(body, .{ .fill = .x, .pady = 0, .pady_bottom = 12 });
    const row = try widget.make(app, &frame.class, try cat(a, path, ".b"), &.{});
    try pack.configure(row, .{ .fill = .x });
    const texts = [3][]const u8{ "Allow once", "Always allow", "Don't allow" };
    const names = [3][]const u8{ ".b.once", ".b.always", ".b.deny" };
    for (0..3) |i| {
        if (i == 1 and !text.always) continue;
        const b = try widget.make(app, &button.class, try cat(a, path, names[i]), &.{ .{ .str = "-text" }, .{ .str = texts[i] } });
        try pack.configure(b, .{ .side = .right, .padx = 6, .padx_right = 0 });
        st.buttons[i] = b;
    }
    seal(top);
    st.top = top;
    return top;
}

fn cat(a: std.mem.Allocator, x: []const u8, y: []const u8) ![]const u8 {
    return std.mem.concat(a, u8, &.{ x, y });
}

fn seal(w: *Widget) void {
    w.sealed = true;
    for (w.children.items) |c| seal(c);
}

fn index(st: *State, w: *Widget) ?usize {
    for (st.buttons, 0..) |b, i| if (b == w) return i;
    return null;
}

fn finish(st: *State, i: usize) void {
    st.answer = switch (i) {
        0 => .once,
        1 => .always,
        else => .deny,
    };
}

/// An event of the backend on a sealed widget (`bind.deliver`).
pub fn deliver(app: *App, ev: *const bind.WidgetEvent) void {
    const w = ev.widget;
    if (w.class.event) |f| if (w.alive()) f(w, ev);
    const st = app.capask orelse return;
    if (st.top == null or w.toplevel() != st.top.?) return;
    const i = index(st, w);
    switch (ev.type) {
        .button_press => if (ev.button == 1) if (i != null) {
            label.dataOf(w).armed = true;
            focus.set(app, w);
        },
        .button_release => if (ev.button == 1) if (i) |n| {
            const d = label.dataOf(w);
            const was = d.armed;
            d.armed = false;
            if (was and w.state.hover) finish(st, n);
        },
        .leave => if (i != null) {
            label.dataOf(w).armed = false;
        },
        .enter => if (i != null and w.state.pressed) {
            label.dataOf(w).armed = true;
        },
        .key_press => switch (ev.keysym) {
            0xff1b => st.answer = .deny,
            0xff0d, 0xff8d, 0x20 => finish(st, i orelse 2),
            0xff09, 0xfe20 => {
                const back = ev.keysym == 0xfe20 or ev.mods.shift;
                var n: usize = i orelse 2;
                var k: usize = 0;
                while (k < 3) : (k += 1) {
                    n = if (back) (n + 2) % 3 else (n + 1) % 3;
                    if (st.buttons[n]) |b| {
                        focus.set(app, b);
                        break;
                    }
                }
            },
            else => {},
        },
        else => {},
    }
}
