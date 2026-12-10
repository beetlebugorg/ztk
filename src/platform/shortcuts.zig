//! The global shortcuts of the desktop portal
//! (`org.freedesktop.portal.GlobalShortcuts`) over the D-Bus client of
//! `dbus.zig`, for `ztk::hotkey` on Wayland (ztk#63).
//!
//! The shortcuts have their own connection to the session bus. Its
//! first call is `Register` of `org.freedesktop.host.portal.Registry`
//! with the app id, because the portal gives no session to an app with
//! no id, and the portal accepts `Register` only before each other call
//! of the connection. The other portals of the backend use the main
//! connection, so they stay the same with and without shortcuts.
//!
//! The portal binds the shortcuts of a session one time only. So the
//! backend keeps the full list, and each change of the list closes the
//! session and makes a new one with the full list:
//!
//! 1. `CreateSession` gives a `Request`. Its `Response` has the path of
//!    the session in `session_handle`.
//! 2. `BindShortcuts` sends each shortcut as an id `hotkeyN`, with a
//!    description and a `preferred_trigger` in the format of the XDG
//!    shortcuts specification (`CTRL+ALT+k`). Its `Response` ends the
//!    bind.
//! 3. The signal `Activated` of the session has the id of the shortcut,
//!    and the backend gives a `hotkey` event with the number of the id.
//!
//! A change while a request waits sets `dirty`, and the next `Response`
//! starts the new session. The messages go out from `add` and `remove`,
//! and the backend polls the connection and calls `onReadable`.
//! The interface comes from the XML of the portal (docs/references/dbus.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const portal = @import("portal.zig");
const event = @import("../base/event.zig");
const keysym = @import("../base/keysym.zig");

const dest = "org.freedesktop.portal.Desktop";
const obj = "/org/freedesktop/portal/desktop";
const iface = "org.freedesktop.portal.GlobalShortcuts";

pub const activated_rule = "type='signal',interface='org.freedesktop.portal.GlobalShortcuts',member='Activated'";

/// Writes the trigger of a shortcut in the format of the XDG shortcuts
/// specification: the modifiers `CTRL`, `ALT`, `SHIFT`, and `LOGO`, and
/// the name of the key symbol, joined with `+`. An upper case letter
/// is the lower case letter with `SHIFT`. A key with no name gives null.
pub fn trigger(buf: []u8, mods: event.Mods, sym_in: u32) ?[]const u8 {
    var sym = sym_in;
    var shift = mods.shift;
    if (sym >= 'A' and sym <= 'Z') {
        sym += 32;
        shift = true;
    }
    const name = keysym.toName(sym) orelse return null;
    var w: std.Io.Writer = .fixed(buf);
    if (mods.control) w.writeAll("CTRL+") catch return null;
    if (mods.mod1) w.writeAll("ALT+") catch return null;
    if (shift) w.writeAll("SHIFT+") catch return null;
    if (mods.mod4) w.writeAll("LOGO+") catch return null;
    w.writeAll(name) catch return null;
    return w.buffered();
}

/// Writes the sequence of a shortcut as `ztk::hotkey` reads it, for the
/// description that the desktop shows: `Control-Alt-k`.
pub fn sequence(buf: []u8, mods: event.Mods, sym: u32) ?[]const u8 {
    const name = keysym.toName(sym) orelse return null;
    var w: std.Io.Writer = .fixed(buf);
    if (mods.control) w.writeAll("Control-") catch return null;
    if (mods.mod1) w.writeAll("Alt-") catch return null;
    if (mods.shift and !(sym >= 'A' and sym <= 'Z')) w.writeAll("Shift-") catch return null;
    if (mods.mod4) w.writeAll("Super-") catch return null;
    w.writeAll(name) catch return null;
    return w.buffered();
}

pub const Entry = struct { id: u32, window: *plat.Window, mods: event.Mods, sym: u32 };

/// Writes the body of `CreateSession`: the options with the two tokens.
pub fn writeCreate(w: *dbus.Writer, token: []const u8, session_token: []const u8) void {
    const a = w.beginArray(8);
    w.dictString("handle_token", token);
    w.dictString("session_handle_token", session_token);
    w.endArray(a);
}

/// Writes the body of `BindShortcuts`: the session, the shortcuts, an
/// empty parent window, and the options with the token.
pub fn writeBind(w: *dbus.Writer, session: []const u8, list: []const Entry, prefix: []const u8, token: []const u8) void {
    w.string(session);
    const a = w.beginArray(8);
    for (list) |e| {
        var ib: [24]u8 = undefined;
        var db: [96]u8 = undefined;
        var tb: [96]u8 = undefined;
        w.beginStruct();
        w.string(std.fmt.bufPrint(&ib, "hotkey{d}", .{e.id}) catch unreachable);
        const d = w.beginArray(8);
        const seq = sequence(&db, e.mods, e.sym) orelse "";
        var full: [160]u8 = undefined;
        w.dictString("description", if (prefix.len > 0) std.fmt.bufPrint(&full, "{s}: {s}", .{ prefix, seq }) catch seq else seq);
        if (trigger(&tb, e.mods, e.sym)) |tr| w.dictString("preferred_trigger", tr);
        w.endArray(d);
    }
    w.endArray(a);
    w.string("");
    const o = w.beginArray(8);
    w.dictString("handle_token", token);
    w.endArray(o);
}

/// The id of a shortcut id text `hotkeyN`, or null.
pub fn idOf(text: []const u8) ?u32 {
    if (!std.mem.startsWith(u8, text, "hotkey")) return null;
    return std.fmt.parseInt(u32, text["hotkey".len..], 10) catch null;
}

/// The response code of a `Response` body and its `session_handle`.
pub fn readResponse(body: []const u8) dbus.Error!struct { code: u32, session: []const u8 } {
    var r: dbus.Reader = .{ .data = body };
    const code = try r.uint();
    var session: []const u8 = "";
    const end = try r.beginArray(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.signature();
        if (std.mem.eql(u8, key, "session_handle") and (std.mem.eql(u8, sig, "s") or std.mem.eql(u8, sig, "o"))) {
            session = try r.string();
        } else {
            var k: usize = 0;
            try r.skip(sig, &k);
        }
    }
    return .{ .code = code, .session = session };
}

pub const Hit = struct { window: *plat.Window, id: u32 };

pub const Shortcuts = struct {
    gpa: std.mem.Allocator,
    /// The connection of the shortcuts. `deinit` closes it.
    bus: *dbus.Conn,
    /// The app name for the descriptions, or empty.
    app_name: []const u8 = "",
    list: std.ArrayListUnmanaged(Entry) = .empty,
    next: u32 = 1,
    /// The path of the session after the `Response` of `CreateSession`.
    session: ?[]u8 = null,
    /// The path of the `Request` that waits for its `Response`.
    request: ?[]u8 = null,
    stage: enum { idle, creating, binding } = .idle,
    /// The list changed after the last `BindShortcuts`.
    dirty: bool = false,
    /// The portal has no global shortcuts: each add gives 0.
    failed: bool = false,
    token: u32 = 0,
    matched: bool = false,
    /// `Register` of the app id succeeded.
    registered: bool = false,

    /// Starts the shortcuts on a new connection: `Register` with the app
    /// id. An error of `Register` is no failure: the portal knows the id
    /// of a sandboxed app without it.
    pub fn init(gpa: std.mem.Allocator, bus: *dbus.Conn, app_id: []const u8) Shortcuts {
        var w: dbus.Writer = .{ .gpa = gpa };
        defer w.deinit();
        w.string(app_id);
        const a = w.beginArray(8);
        w.endArray(a);
        var registered = false;
        if (w.bytes()) |body| {
            if (bus.call(.{ .destination = dest, .path = obj, .interface = "org.freedesktop.host.portal.Registry", .member = "Register", .signature = "sa{sv}", .body = body }, 5000)) |reply| {
                reply.deinit(gpa);
                registered = true;
            } else |_| {}
        } else |_| {}
        return .{ .gpa = gpa, .bus = bus, .app_name = app_id, .registered = registered };
    }

    pub fn deinit(s: *Shortcuts) void {
        s.close(s.bus);
        if (s.request) |r| s.gpa.free(r);
        s.list.deinit(s.gpa);
        s.bus.deinit();
    }

    /// Reads one message of the connection and the signals that waited.
    /// Gives the `Activated` shortcuts to `push`. False: the connection
    /// is lost.
    pub fn onReadable(s: *Shortcuts, ctx: anytype, comptime push: fn (@TypeOf(ctx), Hit) void) bool {
        const bus = s.bus;
        if (bus.read(100)) |m| {
            bus.other(m);
        } else |e| if (e != error.Timeout) return false;
        s.drain(ctx, push);
        return true;
    }

    /// Reads the signals that wait. A call of `handle` can add more.
    pub fn drain(s: *Shortcuts, ctx: anytype, comptime push: fn (@TypeOf(ctx), Hit) void) void {
        const bus = s.bus;
        while (bus.pending.items.len > 0) {
            const m = bus.pending.orderedRemove(0);
            defer m.deinit(s.gpa);
            if (s.owns(&m)) if (s.handle(bus, &m)) |hit| push(ctx, hit);
        }
    }

    /// Adds a shortcut and gives its id, or 0 when the portal has no
    /// global shortcuts.
    pub fn add(s: *Shortcuts, win: *plat.Window, mods: event.Mods, sym: u32) u32 {
        if (s.failed) return 0;
        const bus = s.bus;
        var tb: [96]u8 = undefined;
        if (trigger(&tb, mods, sym) == null) return 0;
        const id = s.next;
        s.list.append(s.gpa, .{ .id = id, .window = win, .mods = mods, .sym = sym }) catch return 0;
        s.next += 1;
        s.dirty = true;
        s.sync(bus);
        if (s.failed) {
            s.list.clearRetainingCapacity();
            return 0;
        }
        return id;
    }

    pub fn remove(s: *Shortcuts, id: u32) void {
        const bus = s.bus;
        for (s.list.items, 0..) |e, i| if (e.id == id) {
            _ = s.list.orderedRemove(i);
            s.dirty = true;
            s.sync(bus);
            return;
        };
    }

    /// Closes the session. Its shortcuts end with it.
    fn close(s: *Shortcuts, bus: *dbus.Conn) void {
        const path = s.session orelse return;
        defer s.gpa.free(path);
        s.session = null;
        _ = bus.send(.{ .destination = dest, .path = path, .interface = "org.freedesktop.portal.Session", .member = "Close", .no_reply = true }) catch {};
    }

    /// Starts a new session for a changed list, when no request waits.
    fn sync(s: *Shortcuts, bus: *dbus.Conn) void {
        if (s.stage != .idle or !s.dirty) return;
        s.dirty = false;
        s.close(bus);
        if (s.list.items.len == 0) return;
        if (!s.matched) {
            bus.addMatch(activated_rule) catch {};
            s.matched = true;
        }
        var stb: [24]u8 = undefined;
        const st = std.fmt.bufPrint(&stb, "ztks{d}", .{s.token + 1}) catch unreachable;
        var w: dbus.Writer = .{ .gpa = s.gpa };
        defer w.deinit();
        var tok: [24]u8 = undefined;
        const token = s.newToken(&tok);
        writeCreate(&w, token, st);
        if (!s.call(bus, "CreateSession", "a{sv}", &w, token)) {
            s.failed = true;
            if (s.registered) {
                std.debug.print("ztk: the desktop portal has no global shortcuts\n", .{});
            } else {
                std.debug.print("ztk: the desktop portal gives global shortcuts only to an app with a desktop file: {s}.desktop\n", .{s.app_name});
            }
            return;
        }
        s.stage = .creating;
    }

    fn newToken(s: *Shortcuts, buf: []u8) []const u8 {
        s.token += 1;
        return std.fmt.bufPrint(buf, "ztks{d}", .{s.token}) catch unreachable;
    }

    /// Adds the match of the `Response`, calls the method, and keeps the
    /// path of its `Request`.
    fn call(s: *Shortcuts, bus: *dbus.Conn, member: []const u8, sig: []const u8, w: *dbus.Writer, token: []const u8) bool {
        var pbuf: [256]u8 = undefined;
        const path = portal.requestPath(&pbuf, bus.unique, token) catch return false;
        var rbuf: [400]u8 = undefined;
        // The match goes first, so the signal cannot come before it.
        bus.addMatch(std.fmt.bufPrint(&rbuf, "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{path}) catch return false) catch return false;
        const body = w.bytes() catch return false;
        const reply = bus.call(.{ .destination = dest, .path = obj, .interface = iface, .member = member, .signature = sig, .body = body }, 5000) catch return false;
        defer reply.deinit(s.gpa);
        var rr = reply.reader();
        const req_path = rr.string() catch return false;
        // An old portal gives another path. Its signal can then come before this match.
        if (!std.mem.eql(u8, req_path, path)) {
            bus.addMatch(std.fmt.bufPrint(&rbuf, "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{req_path}) catch return false) catch {};
        }
        if (s.request) |r| s.gpa.free(r);
        s.request = s.gpa.dupe(u8, req_path) catch null;
        return s.request != null;
    }

    /// Whether a signal is for the shortcuts: the `Response` of the
    /// request that waits, or `Activated` of the session.
    pub fn owns(s: *const Shortcuts, m: *const dbus.Message) bool {
        if (m.type != .signal) return false;
        if (std.mem.eql(u8, m.interface, "org.freedesktop.portal.Request") and std.mem.eql(u8, m.member, "Response")) {
            const r = s.request orelse return false;
            return std.mem.eql(u8, m.path, r);
        }
        return std.mem.eql(u8, m.interface, iface) and std.mem.eql(u8, m.member, "Activated");
    }

    /// Reads a signal of `owns`. `Activated` of a shortcut of the session
    /// gives its window and its id.
    pub fn handle(s: *Shortcuts, bus: *dbus.Conn, m: *const dbus.Message) ?Hit {
        if (std.mem.eql(u8, m.member, "Activated")) {
            const session = s.session orelse return null;
            var r: dbus.Reader = .{ .data = m.body };
            const sp = r.string() catch return null;
            if (!std.mem.eql(u8, sp, session)) return null;
            const id = idOf(r.string() catch return null) orelse return null;
            for (s.list.items) |e| if (e.id == id) return .{ .window = e.window, .id = id };
            return null;
        }
        if (s.request) |r| s.gpa.free(r);
        s.request = null;
        const res = readResponse(m.body) catch {
            s.stage = .idle;
            return null;
        };
        switch (s.stage) {
            .idle => {},
            .creating => {
                s.stage = .idle;
                if (res.code != 0 or res.session.len == 0) {
                    std.debug.print("ztk: the global shortcuts portal answered {d} to CreateSession\n", .{res.code});
                    return null;
                }
                s.session = s.gpa.dupe(u8, res.session) catch return null;
                // The bind has the full list, so the changes up to now are in it.
                s.dirty = false;
                var w: dbus.Writer = .{ .gpa = s.gpa };
                defer w.deinit();
                var tok: [24]u8 = undefined;
                const token = s.newToken(&tok);
                writeBind(&w, s.session.?, s.list.items, s.app_name, token);
                if (s.call(bus, "BindShortcuts", "oa(sa{sv})sa{sv}", &w, token)) {
                    s.stage = .binding;
                } else {
                    std.debug.print("ztk: the call BindShortcuts of the global shortcuts portal failed\n", .{});
                }
            },
            .binding => {
                s.stage = .idle;
                if (res.code != 0) std.debug.print("ztk: the global shortcuts portal answered {d} to BindShortcuts\n", .{res.code});
                s.sync(bus);
            },
        }
        return null;
    }
};

const t = std.testing;

test "shortcuts: the trigger and the description of a sequence" {
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("CTRL+ALT+k", trigger(&buf, .{ .control = true, .mod1 = true }, 'k').?);
    try t.expectEqualStrings("SHIFT+LOGO+k", trigger(&buf, .{ .mod4 = true, .shift = true }, 'K').?);
    try t.expectEqualStrings("CTRL+F5", trigger(&buf, .{ .control = true }, 0xffc2).?);
    try t.expectEqualStrings("LOGO+Return", trigger(&buf, .{ .mod4 = true }, 0xff0d).?);
    try t.expect(trigger(&buf, .{}, 0x12345678) == null);
    try t.expectEqualStrings("Control-Alt-k", sequence(&buf, .{ .control = true, .mod1 = true }, 'k').?);
    try t.expectEqualStrings("Super-K", sequence(&buf, .{ .mod4 = true, .shift = true }, 'K').?);
    try t.expectEqual(@as(?u32, 12), idOf("hotkey12"));
    try t.expectEqual(@as(?u32, null), idOf("other1"));
}

test "shortcuts: the body of BindShortcuts" {
    var win: plat.Window = undefined;
    const list = [_]Entry{
        .{ .id = 1, .window = &win, .mods = .{ .control = true, .mod1 = true }, .sym = 'k' },
        .{ .id = 3, .window = &win, .mods = .{ .mod4 = true }, .sym = 0xffc2 },
    };
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    writeBind(&w, "/org/freedesktop/portal/desktop/session/1_7/ztks1", &list, "notes", "ztks2");
    var r: dbus.Reader = .{ .data = try w.bytes() };
    try t.expectEqualStrings("/org/freedesktop/portal/desktop/session/1_7/ztks1", try r.string());
    const end = try r.beginArray(8);
    const want = [_][3][]const u8{ .{ "hotkey1", "notes: Control-Alt-k", "CTRL+ALT+k" }, .{ "hotkey3", "notes: Super-F5", "LOGO+F5" } };
    var n: usize = 0;
    while (r.pos < end) : (n += 1) {
        try r.alignTo(8);
        try t.expectEqualStrings(want[n][0], try r.string());
        const dend = try r.beginArray(8);
        var k: usize = 1;
        while (r.pos < dend) : (k += 1) {
            try r.alignTo(8);
            _ = try r.string();
            try t.expectEqualStrings("s", try r.signature());
            try t.expectEqualStrings(want[n][k], try r.string());
        }
        try t.expectEqual(@as(usize, 3), k);
    }
    try t.expectEqual(@as(usize, 2), n);
    try t.expectEqualStrings("", try r.string());
    var j: usize = 0;
    try r.skip("a{sv}", &j);
    try t.expectEqual(r.data.len, r.pos);
}

test "shortcuts: the body of CreateSession and of a Response" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    writeCreate(&w, "ztks1", "ztks1");
    var r: dbus.Reader = .{ .data = try w.bytes() };
    var k: usize = 0;
    try r.skip("a{sv}", &k);
    try t.expectEqual(r.data.len, r.pos);
    var b: dbus.Writer = .{ .gpa = t.allocator };
    defer b.deinit();
    responseBody(&b, 0, "/s/1");
    const res = try readResponse(try b.bytes());
    try t.expectEqual(@as(u32, 0), res.code);
    try t.expectEqualStrings("/s/1", res.session);
}

fn responseBody(w: *dbus.Writer, code: u32, session: []const u8) void {
    w.uint(code);
    const a = w.beginArray(8);
    if (session.len > 0) w.dictString("session_handle", session);
    w.endArray(a);
}

/// The bus and the portal for the test: SASL, Hello, AddMatch, Register,
/// CreateSession, and BindShortcuts, each with its Response, and then
/// one Activated signal of the session.
fn fakeBus(fd: i32) void {
    const linux = std.os.linux;
    var line: [256]u8 = undefined;
    var got: usize = 0;
    var ok_sent = false;
    while (std.mem.indexOf(u8, line[0..got], "BEGIN\r\n") == null) {
        if (got == line.len) return;
        const rc = linux.read(fd, line[got..].ptr, 1);
        if (@as(isize, @bitCast(rc)) <= 0) return;
        got += rc;
        if (!ok_sent and std.mem.endsWith(u8, line[0..got], "\r\n")) {
            _ = linux.write(fd, "OK 0123456789abcdef\r\n", 21);
            ok_sent = true;
        }
    }
    var c: dbus.Conn = .{ .gpa = t.allocator, .fd = fd };
    const session = "/org/freedesktop/portal/desktop/session/1_7/ztks1";
    var registered = false;
    while (true) {
        const m = c.read(2000) catch return;
        defer m.deinit(t.allocator);
        var w: dbus.Writer = .{ .gpa = t.allocator };
        defer w.deinit();
        if (std.mem.eql(u8, m.member, "Hello")) {
            w.string(":1.7");
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "s", .body = w.bytes() catch return }) catch return;
        } else if (std.mem.eql(u8, m.member, "AddMatch")) {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
        } else if (std.mem.eql(u8, m.member, "Register")) {
            var r = m.reader();
            const id = r.string() catch return;
            if (!std.mem.eql(u8, id, "org.example.Notes")) return;
            registered = true;
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
        } else if (std.mem.eql(u8, m.member, "CreateSession") or std.mem.eql(u8, m.member, "BindShortcuts")) {
            const create = std.mem.eql(u8, m.member, "CreateSession");
            // The portal gives no session to an app with no id.
            if (!registered) return;
            var r = m.reader();
            if (!create) {
                const sp = r.string() catch return;
                if (!std.mem.eql(u8, sp, session)) return;
                var k: usize = 0;
                r.skip("a(sa{sv})s", &k) catch return;
            }
            // The handle_token of the options names the request.
            _ = r.beginArray(8) catch return;
            r.alignTo(8) catch return;
            _ = r.string() catch return;
            _ = r.signature() catch return;
            const token = r.string() catch return;
            var pbuf: [128]u8 = undefined;
            const req = std.fmt.bufPrint(&pbuf, "/org/freedesktop/portal/desktop/request/1_7/{s}", .{token}) catch return;
            w.string(req);
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "o", .body = w.bytes() catch return }) catch return;
            var b: dbus.Writer = .{ .gpa = t.allocator };
            defer b.deinit();
            responseBody(&b, 0, if (create) session else "");
            _ = c.send(.{ .type = .signal, .path = req, .interface = "org.freedesktop.portal.Request", .member = "Response", .signature = "ua{sv}", .body = b.bytes() catch return }) catch return;
            if (create) continue;
            var a: dbus.Writer = .{ .gpa = t.allocator };
            defer a.deinit();
            a.string(session);
            a.string("hotkey1");
            a.alignTo(8);
            a.raw(&@as([8]u8, @bitCast(@as(u64, 1234))));
            const e = a.beginArray(8);
            a.endArray(e);
            _ = c.send(.{ .type = .signal, .path = obj, .interface = iface, .member = "Activated", .signature = "osta{sv}", .body = a.bytes() catch return }) catch return;
            return;
        }
    }
}

test "shortcuts: create, bind, and Activated over a fake bus" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    const th = try std.Thread.spawn(.{}, fakeBus, .{fds[1]});
    defer {
        th.join();
        _ = linux.close(fds[1]);
    }
    const conn = try dbus.Conn.fromFd(t.allocator, fds[0]);
    var s: Shortcuts = .init(t.allocator, conn, "org.example.Notes");
    defer s.deinit();
    var win: plat.Window = undefined;
    try t.expectEqual(@as(u32, 1), s.add(&win, .{ .control = true, .mod1 = true }, 'k'));
    try t.expect(s.stage == .creating);
    const Got = struct {
        hit: ?Hit = null,
        fn push(g: *@This(), h: Hit) void {
            g.hit = h;
        }
    };
    var got: Got = .{};
    var reads: usize = 0;
    while (got.hit == null and reads < 20) : (reads += 1) try t.expect(s.onReadable(&got, Got.push));
    try t.expectEqual(@as(u32, 1), got.hit.?.id);
    try t.expect(got.hit.?.window == &win);
    try t.expect(s.stage == .idle);
    try t.expectEqualStrings("/org/freedesktop/portal/desktop/session/1_7/ztks1", s.session.?);
}
