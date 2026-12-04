//! `ztk serve`: a Tk app as a web page. The script runs on the server
//! with the headless backend; the browser gets the widget tree as HTML
//! elements (`src/library/serve.tcl`) and a small script
//! (`src/library/serve.js`) that sends the events of the user over a
//! WebSocket and applies the patches of the DOM that come back.
//!
//! The server runs on the main thread, between the passes of the event
//! loop of the app, as `--mcp-window` does with stdin: a pass runs the
//! due events, then `poll` waits up to 16 ms on the listening socket and
//! the connections. Each connection is HTTP/1.1 with one request:
//!
//! - `GET /` gives the page. Before it renders, the patches that the
//!   open pages have not seen go to them, so each page starts from the
//!   same state.
//! - `GET /ztk-serve.js` gives the script.
//! - `GET /ws` with `Upgrade: websocket` becomes a WebSocket (RFC 6455):
//!   text frames of JSON events `{"e":..,"w":..,"v":..}` from the
//!   browser, and text frames of JSON ops to it. Each event runs
//!   `::ztk::priv::serve::event`, then `::ztk::priv::serve::diff`, and
//!   the ops go to each open page. A new frame of the app (a timer, a
//!   trace) also runs the diff.
//!
//! The server listens only on a loopback address. The Host of a request
//! must be a loopback name with the port, and the Origin of a WebSocket
//! must be `http://` and that Host, so another site in the browser, or
//! a name that points at 127.0.0.1 (DNS rebinding), reaches no app. One
//! interpreter serves each page (one session); the sessions of #1139
//! come later. The server uses POSIX sockets and `poll`: Linux and macOS.
//!
//! `register` adds `::ztk::priv::serve::css PATH`, the computed style of
//! a widget as CSS declarations, and evaluates `serve.tcl`. Only the
//! `ztk` program calls it, for `ztk serve`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const anim = @import("../anim.zig");
const geom = @import("../base/geom.zig");
const sys = ztcl.sys;

pub const supported = @import("builtin").os.tag == .linux or @import("builtin").os.tag.isDarwin();

const page_script = @embedFile("../library/serve.tcl");
const client_js = @embedFile("../library/serve.js");

/// The largest request head and the largest WebSocket message.
const max_head = 64 << 10;
const max_message = 1 << 20;

pub fn register(app: *App) !void {
    try app.it.register("ztk::priv::serve::css", cmdCss);
    _ = try app.it.eval(page_script);
}

fn appendColor(a: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, c: geom.Color) !void {
    try out.print(a, "{s}:rgba({d},{d},{d},{d:.3});", .{ name, c.r, c.g, c.b, @as(f32, @floatFromInt(c.a)) / 255 });
}

/// `::ztk::priv::serve::css PATH`: the color, the background, the font,
/// the padding, the border, the radius, and the opacity of the computed
/// style of the widget.
fn cmdCss(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::serve::css pathName");
    const app = App.of(it);
    const path = try it.str(argv[1]);
    const w = app.lookup(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    const st = anim.shown(app, w);
    const a = it.alloc();
    var out: std.ArrayList(u8) = .empty;
    try appendColor(a, &out, "color", st.color);
    if (st.background.a > 0) try appendColor(a, &out, "background-color", st.background);
    try out.appendSlice(a, "font-family:");
    const generic = [_][]const u8{ "system-ui", "sans-serif", "serif", "monospace", "cursive", "fantasy" };
    var is_generic = false;
    for (generic) |g| is_generic = is_generic or std.mem.eql(u8, st.font.family, g);
    if (!is_generic) {
        // A family name keeps only the characters that a CSS string allows.
        try out.append(a, '"');
        for (st.font.family) |ch| if (ch != '"' and ch != '\\' and ch >= 0x20) try out.append(a, ch);
        try out.appendSlice(a, "\",");
    }
    try out.print(a, "system-ui,sans-serif;font-size:{d:.1}px;font-weight:{d};", .{ st.font.size, st.font.weight });
    if (st.font.italic) try out.appendSlice(a, "font-style:italic;");
    const p = st.padding;
    try out.print(a, "padding:{d}px {d}px {d}px {d}px;", .{ p.top, p.right, p.bottom, p.left });
    const bw = st.border_width;
    if (bw[0] > 0 or bw[1] > 0 or bw[2] > 0 or bw[3] > 0) {
        try out.print(a, "border-style:solid;border-width:{d:.1}px {d:.1}px {d:.1}px {d:.1}px;", .{ bw[0], bw[1], bw[2], bw[3] });
        try appendColor(a, &out, "border-color", st.border_color);
    } else try out.appendSlice(a, "border:none;");
    const r = st.radius;
    if (r[0] > 0 or r[1] > 0 or r[2] > 0 or r[3] > 0) try out.print(a, "border-radius:{d:.1}px {d:.1}px {d:.1}px {d:.1}px;", .{ r[0], r[1], r[2], r[3] });
    if (st.opacity < 1) try out.print(a, "opacity:{d:.3};", .{st.opacity});
    return .{ .str = out.items };
}

const Conn = struct {
    fd: sys.Fd,
    buf: std.ArrayList(u8) = .empty,
    ws: bool = false,
    dead: bool = false,
};

const Server = struct {
    gpa: std.mem.Allocator,
    app: *App,
    listen_fd: sys.Fd,
    port: u16,
    conns: std.ArrayList(*Conn) = .empty,
    last_frames: u64 = 0,

    fn eval(s: *Server, words: []const ztcl.Value) ?[]const u8 {
        const it = s.app.it;
        const call = ztcl.value.newList(it.alloc(), words) catch return null;
        const text = it.str(call) catch return null;
        const v = it.eval(text) catch |e| {
            const msg = if (e == error.TclError) it.str(it.result) catch "error" else @errorName(e);
            std.debug.print("ztk serve: {s}\n", .{msg});
            return null;
        };
        return it.str(v) catch null;
    }

    /// Runs the diff and sends its ops to each page.
    fn broadcastDiff(s: *Server) void {
        s.last_frames = s.app.frames;
        var any = false;
        for (s.conns.items) |c| any = any or (c.ws and !c.dead);
        if (!any) return;
        const ops = s.eval(&.{.{ .str = "::ztk::priv::serve::diff" }}) orelse return;
        if (ops.len == 0) return;
        for (s.conns.items) |c| if (c.ws and !c.dead) sendFrame(c, 0x1, ops);
    }

    fn accept(s: *Server) void {
        while (sys.accept(s.listen_fd)) |acc| {
            if (!ztcl.sock.isLoop(acc.peer)) {
                sys.close(acc.fd);
                continue;
            }
            const c = s.gpa.create(Conn) catch {
                sys.close(acc.fd);
                return;
            };
            c.* = .{ .fd = acc.fd };
            s.conns.append(s.gpa, c) catch {
                sys.close(acc.fd);
                s.gpa.destroy(c);
                return;
            };
        }
    }

    fn readable(s: *Server, c: *Conn) void {
        var chunk: [16384]u8 = undefined;
        const n = switch (sys.read(c.fd, &chunk)) {
            .n => |n| n,
            .again => return,
            .err => 0,
        };
        if (n == 0) {
            c.dead = true;
            return;
        }
        c.buf.appendSlice(s.gpa, chunk[0..n]) catch {
            c.dead = true;
            return;
        };
        if (c.ws) return s.frames(c);
        const end = std.mem.indexOf(u8, c.buf.items, "\r\n\r\n") orelse {
            if (c.buf.items.len > max_head) c.dead = true;
            return;
        };
        s.request(c, c.buf.items[0 .. end + 4]);
        const rest = c.buf.items.len - (end + 4);
        std.mem.copyForwards(u8, c.buf.items[0..rest], c.buf.items[end + 4 ..]);
        c.buf.shrinkRetainingCapacity(rest);
        if (c.ws and c.buf.items.len > 0) s.frames(c);
    }

    /// True when `host` (a Host header) is a loopback name with the port
    /// of the server.
    fn hostOk(s: *Server, host: []const u8) bool {
        var buf: [32]u8 = undefined;
        const names = [_][]const u8{ "127.0.0.1", "localhost", "[::1]" };
        for (names) |n| {
            const want = std.fmt.bufPrint(&buf, "{s}:{d}", .{ n, s.port }) catch continue;
            if (std.ascii.eqlIgnoreCase(host, want)) return true;
        }
        return false;
    }

    fn request(s: *Server, c: *Conn, head: []const u8) void {
        var lines = std.mem.splitSequence(u8, head, "\r\n");
        const first = lines.next() orelse return reply(c, "400 Bad Request", "text/plain", "bad request\n");
        var parts = std.mem.splitScalar(u8, first, ' ');
        const method = parts.next() orelse "";
        const target = parts.next() orelse "";
        var host: []const u8 = "";
        var origin: ?[]const u8 = null;
        var upgrade = false;
        var key: []const u8 = "";
        while (lines.next()) |line| {
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            const name = std.mem.trim(u8, line[0..colon], " ");
            const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
            if (std.ascii.eqlIgnoreCase(name, "host")) host = value;
            if (std.ascii.eqlIgnoreCase(name, "origin")) origin = value;
            if (std.ascii.eqlIgnoreCase(name, "upgrade") and std.ascii.eqlIgnoreCase(value, "websocket")) upgrade = true;
            if (std.ascii.eqlIgnoreCase(name, "sec-websocket-key")) key = value;
        }
        if (!s.hostOk(host)) return reply(c, "421 Misdirected Request", "text/plain", "this server answers only to its loopback address\n");
        if (!std.mem.eql(u8, method, "GET")) return reply(c, "405 Method Not Allowed", "text/plain", "only GET\n");
        const path = target[0 .. std.mem.indexOfScalar(u8, target, '?') orelse target.len];
        if (std.mem.eql(u8, path, "/") or std.mem.eql(u8, path, "/index.html")) {
            s.broadcastDiff();
            const html = s.eval(&.{.{ .str = "::ztk::priv::serve::page" }}) orelse return reply(c, "500 Internal Server Error", "text/plain", "the page failed\n");
            return reply(c, "200 OK", "text/html; charset=utf-8", html);
        }
        if (std.mem.eql(u8, path, "/ztk-serve.js")) return reply(c, "200 OK", "text/javascript; charset=utf-8", client_js);
        if (std.mem.eql(u8, path, "/ws") and upgrade and key.len > 0) {
            if (origin) |o| {
                var buf: [300]u8 = undefined;
                const want = std.fmt.bufPrint(&buf, "http://{s}", .{host}) catch "";
                if (!std.ascii.eqlIgnoreCase(o, want)) return reply(c, "403 Forbidden", "text/plain", "bad origin\n");
            }
            var sha = std.crypto.hash.Sha1.init(.{});
            sha.update(key);
            sha.update("258EAFA5-E914-47DA-95CA-C5AB0DC85B11");
            var digest: [20]u8 = undefined;
            sha.final(&digest);
            var acc: [28]u8 = undefined;
            _ = std.base64.standard.Encoder.encode(&acc, &digest);
            var out: [256]u8 = undefined;
            const resp = std.fmt.bufPrint(&out, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {s}\r\n\r\n", .{acc}) catch return;
            if (!writeAll(c.fd, resp)) {
                c.dead = true;
                return;
            }
            c.ws = true;
            return;
        }
        reply(c, "404 Not Found", "text/plain", "not found\n");
    }

    /// Reads the whole frames of the buffer of a WebSocket.
    fn frames(s: *Server, c: *Conn) void {
        while (!c.dead) {
            const b = c.buf.items;
            if (b.len < 2) return;
            const fin = b[0] & 0x80 != 0;
            const op = b[0] & 0x0f;
            const masked = b[1] & 0x80 != 0;
            var len: u64 = b[1] & 0x7f;
            var at: usize = 2;
            if (len == 126) {
                if (b.len < 4) return;
                len = std.mem.readInt(u16, b[2..4], .big);
                at = 4;
            } else if (len == 127) {
                if (b.len < 10) return;
                len = std.mem.readInt(u64, b[2..10], .big);
                at = 10;
            }
            // A frame of a client is masked; a large or split message
            // ends the connection.
            if (!masked or !fin or len > max_message) {
                c.dead = true;
                return;
            }
            if (b.len < at + 4 + len) return;
            const mask = b[at..][0..4].*;
            const data = b[at + 4 ..][0..@intCast(len)];
            for (data, 0..) |*ch, i| ch.* ^= mask[i % 4];
            switch (op) {
                0x1 => s.message(data),
                0x8 => {
                    sendFrame(c, 0x8, "");
                    c.dead = true;
                },
                0x9 => sendFrame(c, 0xA, data),
                else => {},
            }
            const used = at + 4 + @as(usize, @intCast(len));
            const rest = c.buf.items.len - used;
            std.mem.copyForwards(u8, c.buf.items[0..rest], c.buf.items[used..]);
            c.buf.shrinkRetainingCapacity(rest);
        }
    }

    fn message(s: *Server, data: []const u8) void {
        const Ev = struct { e: []const u8, w: []const u8, v: []const u8 = "" };
        const parsed = std.json.parseFromSlice(Ev, s.gpa, data, .{ .ignore_unknown_fields = true }) catch return;
        defer parsed.deinit();
        const it = s.app.it;
        const a = it.alloc();
        const e = a.dupe(u8, parsed.value.e) catch return;
        const w = a.dupe(u8, parsed.value.w) catch return;
        const v = a.dupe(u8, parsed.value.v) catch return;
        _ = s.eval(&.{ .{ .str = "::ztk::priv::serve::event" }, .{ .str = e }, .{ .str = w }, .{ .str = v } });
        s.broadcastDiff();
    }

    fn sweep(s: *Server) void {
        var i: usize = 0;
        while (i < s.conns.items.len) {
            const c = s.conns.items[i];
            if (c.dead) {
                sys.close(c.fd);
                c.buf.deinit(s.gpa);
                s.gpa.destroy(c);
                _ = s.conns.swapRemove(i);
            } else i += 1;
        }
    }

    fn deinit(s: *Server) void {
        for (s.conns.items) |c| c.dead = true;
        s.sweep();
        s.conns.deinit(s.gpa);
        sys.close(s.listen_fd);
    }
};

fn writeAll(fd: sys.Fd, bytes: []const u8) bool {
    var at: usize = 0;
    while (at < bytes.len) {
        switch (sys.write(fd, bytes[at..])) {
            .n => |n| at += n,
            .again => {
                var want = [_]sys.Want{.{ .fd = fd, .write = true }};
                sys.poll(std.heap.page_allocator, &want, 1000);
                if (!want[0].can_write) return false;
            },
            .err => return false,
        }
    }
    return true;
}

/// An answer that ends the connection.
fn reply(c: *Conn, status: []const u8, ctype: []const u8, body: []const u8) void {
    var head: [512]u8 = undefined;
    const h = std.fmt.bufPrint(&head, "HTTP/1.1 {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n", .{ status, ctype, body.len }) catch return;
    _ = writeAll(c.fd, h) and writeAll(c.fd, body);
    c.dead = true;
}

fn sendFrame(c: *Conn, op: u8, data: []const u8) void {
    var head: [10]u8 = undefined;
    head[0] = 0x80 | op;
    var n: usize = 2;
    if (data.len < 126) {
        head[1] = @intCast(data.len);
    } else if (data.len <= 0xffff) {
        head[1] = 126;
        std.mem.writeInt(u16, head[2..4], @intCast(data.len), .big);
        n = 4;
    } else {
        head[1] = 127;
        std.mem.writeInt(u64, head[2..10], data.len, .big);
        n = 10;
    }
    if (!writeAll(c.fd, head[0..n]) or !writeAll(c.fd, data)) c.dead = true;
}

pub const Error = error{ BadAddress, NotLoopback, Listen, NotSupported, OutOfMemory };

/// Parses HOST:PORT, with HOST an IPv4 address, `localhost`, or `[::1]`.
pub fn parseListen(text: []const u8) Error!sys.Addr {
    const colon = std.mem.lastIndexOfScalar(u8, text, ':') orelse return error.BadAddress;
    var host = text[0..colon];
    const port = std.fmt.parseInt(u16, text[colon + 1 ..], 10) catch return error.BadAddress;
    if (std.mem.eql(u8, host, "localhost")) host = "127.0.0.1";
    if (host.len > 2 and host[0] == '[' and host[host.len - 1] == ']') host = host[1 .. host.len - 1];
    var addr = sys.parseAddr(host) orelse return error.BadAddress;
    if (!ztcl.sock.isLoop(addr)) return error.NotLoopback;
    addr.port = port;
    return addr;
}

/// Serves the app until `.` is destroyed. Prints the URL to `log`.
pub fn run(app: *App, listen: []const u8, log: *std.Io.Writer) Error!void {
    if (comptime !supported) return error.NotSupported;
    const addr = try parseListen(listen);
    sys.ignorePipeSignal();
    const fd = switch (sys.listenAt(addr, true)) {
        .fd => |f| f,
        .err => return error.Listen,
    };
    sys.setBlocking(fd, false);
    const port = if (sys.sockName(fd)) |n| n.port else addr.port;
    var s: Server = .{ .gpa = app.gpa, .app = app, .listen_fd = fd, .port = port };
    defer s.deinit();
    log.print("ztk serve: http://{s}:{d}/\n", .{ if (addr.v6) "[::1]" else "127.0.0.1", port }) catch {};
    log.flush() catch {};
    var wants: std.ArrayList(sys.Want) = .empty;
    defer wants.deinit(app.gpa);
    while (app.root != null) {
        var n_events: usize = 0;
        while (n_events < 64 and (app.doOneEvent(false) catch false)) n_events += 1;
        if (app.root == null) return;
        if (app.frames != s.last_frames) s.broadcastDiff();
        wants.clearRetainingCapacity();
        try wants.append(app.gpa, .{ .fd = fd, .read = true });
        for (s.conns.items) |c| try wants.append(app.gpa, .{ .fd = c.fd, .read = true });
        sys.poll(app.gpa, wants.items, 16);
        if (wants.items[0].can_read) s.accept();
        for (wants.items[1..], 0..) |w, i| {
            if (i >= s.conns.items.len) break;
            const c = s.conns.items[i];
            if (w.can_read and !c.dead) s.readable(c);
        }
        s.sweep();
        _ = app.maybeCompact();
    }
}

test "serve: parseListen takes only loopback addresses" {
    const a = try parseListen("127.0.0.1:8080");
    try std.testing.expectEqual(@as(u16, 8080), a.port);
    _ = try parseListen("localhost:0");
    _ = try parseListen("[::1]:9000");
    try std.testing.expectError(error.NotLoopback, parseListen("0.0.0.0:8080"));
    try std.testing.expectError(error.BadAddress, parseListen("127.0.0.1"));
}
