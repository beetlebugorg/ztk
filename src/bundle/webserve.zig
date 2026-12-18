//! `ztk bundle --target web -o Name.zip --serve` (ztk#1025): serves the
//! folder of the zip on 127.0.0.1, opens the browser, and prints the
//! console of the page in the terminal, until Ctrl-C.
//!
//! The server reads one request from each connection and closes it after
//! the answer (`Connection: close`), one connection at a time. It serves
//! the files of the zip from memory, by path, with the type of their
//! extension: `application/wasm` for the module, so the browser compiles
//! it while it downloads. A path that is no file is 404, which the
//! terminal shows, and a method other than GET and HEAD is 405, except
//! the log below.
//!
//! The console: `index.html` goes out with `console_bridge` before its
//! first script. The bridge wraps `console.log`, `info`, `warn`, and
//! `error`, and sends each line, and each error and rejection that the
//! page does not catch, with `navigator.sendBeacon` to `POST /__ztk/log`.
//! The server writes each one to the terminal as `page: LEVEL: TEXT`.
//! The bridge is only in the answers of this server: the zip has the
//! page as it is. The log takes a request only with a Host of loopback
//! and no Origin of another site, so another page of the browser cannot
//! write to the terminal, and each control byte of a line, and of a
//! path of a 404, prints as \xHH (`visible`), so a page cannot send
//! escape sequences to the terminal.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;

pub const File = struct { path: []const u8, data: []const u8 };

pub const log_path = "/__ztk/log";

/// The script that `index.html` gets from this server.
pub const console_bridge =
    \\<script>
    \\(() => {
    \\  const text = (a) => {
    \\    if (typeof a === "string") return a;
    \\    if (a instanceof Error) return a.stack || a.message;
    \\    try { return JSON.stringify(a); } catch { return String(a); }
    \\  };
    \\  const send = (level, args) => {
    \\    try { navigator.sendBeacon("/__ztk/log", level + " " + args.map(text).join(" ")); } catch {}
    \\  };
    \\  for (const level of ["log", "info", "warn", "error"]) {
    \\    const f = console[level].bind(console);
    \\    console[level] = (...args) => { f(...args); send(level, args); };
    \\  }
    \\  addEventListener("error", (e) => send("error", [`${e.message} (${e.filename}:${e.lineno})`]));
    \\  addEventListener("unhandledrejection", (e) => send("error", [e.reason]));
    \\})();
    \\</script>
    \\
;

/// The type of a file by its extension.
pub fn contentType(path: []const u8) []const u8 {
    const ext = std.fs.path.extension(path);
    const types = [_]struct { []const u8, []const u8 }{
        .{ ".html", "text/html; charset=utf-8" },
        .{ ".js", "text/javascript; charset=utf-8" },
        .{ ".mjs", "text/javascript; charset=utf-8" },
        .{ ".wasm", "application/wasm" },
        .{ ".css", "text/css; charset=utf-8" },
        .{ ".json", "application/json" },
        .{ ".ttf", "font/ttf" },
        .{ ".png", "image/png" },
        .{ ".svg", "image/svg+xml" },
        .{ ".txt", "text/plain; charset=utf-8" },
    };
    for (types) |ty| if (std.ascii.eqlIgnoreCase(ext, ty[0])) return ty[1];
    return "application/octet-stream";
}

/// `index.html` with the bridge before its first `<script`, or at the end.
pub fn withBridge(a: std.mem.Allocator, page: []const u8) ![]u8 {
    const at = std.mem.indexOf(u8, page, "<script") orelse page.len;
    return std.mem.concat(a, u8, &.{ page[0..at], console_bridge, page[at..] });
}

/// The file of the path of a request: `/` is `index.html`, and a query
/// goes away. Null for no file.
pub fn find(files: []const File, target: []const u8) ?File {
    var path = target;
    if (std.mem.indexOfAny(u8, path, "?#")) |q| path = path[0..q];
    if (path.len == 0 or path[0] != '/') return null;
    path = path[1..];
    if (path.len == 0) path = "index.html";
    for (files) |f| if (std.mem.eql(u8, f.path, path)) return f;
    return null;
}

pub const Options = struct {
    port: u16 = 8000,
    /// The command that opens a URL, or null for none.
    open: ?[]const []const u8 = null,
};

/// Serves `files` until the process ends. With the port in use, it uses
/// a free port. `out` gets the URL and the console of the page.
pub fn serve(io: Io, a: std.mem.Allocator, out: *Io.Writer, files: []const File, o: Options) !void {
    var server = blk: {
        const addr = try Io.net.IpAddress.parseIp4("127.0.0.1", o.port);
        break :blk addr.listen(io, .{ .reuse_address = true }) catch |e| switch (e) {
            error.AddressInUse => try (try Io.net.IpAddress.parseIp4("127.0.0.1", 0)).listen(io, .{ .reuse_address = true }),
            else => return e,
        };
    };
    defer server.deinit(io);
    const url = try std.fmt.allocPrint(a, "http://127.0.0.1:{d}/", .{server.socket.address.getPort()});
    try out.print("serving at {s} (Ctrl-C ends it)\n", .{url});
    try out.flush();
    if (o.open) |cmd| {
        const argv = try std.mem.concat(a, []const u8, &.{ cmd, &.{url} });
        if (std.process.spawn(io, .{ .argv = argv, .stdin = .ignore, .stdout = .ignore, .stderr = .ignore })) |_| {} else |e| {
            try out.print("the browser did not open ({s}): open {s}\n", .{ @errorName(e), url });
            try out.flush();
        }
    }
    while (true) {
        const s = server.accept(io) catch continue;
        handle(io, a, out, s, files) catch {};
        s.close(io);
    }
}

fn handle(io: Io, a: std.mem.Allocator, out: *Io.Writer, s: Io.net.Stream, files: []const File) !void {
    var rbuf: [8192]u8 = undefined;
    var r = s.reader(io, &rbuf);
    const first = try r.interface.takeDelimiterInclusive('\n');
    var words = std.mem.tokenizeAny(u8, first, " \r\n");
    const method = words.next() orelse return;
    const target = words.next() orelse return;
    var length: usize = 0;
    var host_buf: [128]u8 = undefined;
    var origin_buf: [160]u8 = undefined;
    var host: []const u8 = "";
    var origin: ?[]const u8 = null;
    while (true) {
        const line = try r.interface.takeDelimiterInclusive('\n');
        const l = std.mem.trimEnd(u8, line, "\r\n");
        if (l.len == 0) break;
        const colon = std.mem.indexOfScalar(u8, l, ':') orelse continue;
        if (std.ascii.eqlIgnoreCase(l[0..colon], "content-length"))
            length = std.fmt.parseInt(usize, std.mem.trim(u8, l[colon + 1 ..], " "), 10) catch 0;
        const v = std.mem.trim(u8, l[colon + 1 ..], " \t");
        if (std.ascii.eqlIgnoreCase(l[0..colon], "host") and v.len <= host_buf.len) {
            @memcpy(host_buf[0..v.len], v);
            host = host_buf[0..v.len];
        }
        if (std.ascii.eqlIgnoreCase(l[0..colon], "origin")) origin = if (v.len <= origin_buf.len) blk: {
            @memcpy(origin_buf[0..v.len], v);
            break :blk origin_buf[0..v.len];
        } else "?";
    }
    var wbuf: [8192]u8 = undefined;
    var w = s.writer(io, &wbuf);
    const wi = &w.interface;
    if (std.mem.eql(u8, method, "POST") and std.mem.eql(u8, target, log_path)) {
        if (!sameSite(host, origin)) {
            try wi.writeAll("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            return wi.flush();
        }
        const body = try r.interface.take(@min(length, 64 << 10));
        const sp = std.mem.indexOfScalar(u8, body, ' ') orelse body.len;
        try out.writeAll("page: ");
        try visible(out, body[0..sp]);
        try out.writeAll(": ");
        try visible(out, if (sp < body.len) body[sp + 1 ..] else "");
        try out.writeAll("\n");
        try out.flush();
        try wi.writeAll("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n");
        return wi.flush();
    }
    const head = std.mem.eql(u8, method, "HEAD");
    if (!head and !std.mem.eql(u8, method, "GET")) {
        try wi.writeAll("HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
        return wi.flush();
    }
    const f = find(files, target) orelse {
        try wi.writeAll("HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: 10\r\nConnection: close\r\n\r\nno file.\r\n");
        // The browser asks for /favicon.ico by itself.
        if (!std.mem.eql(u8, target, "/favicon.ico")) {
            try out.writeAll("404 ");
            try visible(out, target);
            try out.writeAll("\n");
            try out.flush();
        }
        return wi.flush();
    };
    const data = if (std.mem.eql(u8, f.path, "index.html")) try withBridge(a, f.data) else f.data;
    defer if (data.ptr != f.data.ptr) a.free(data);
    try wi.print("HTTP/1.1 200 OK\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n", .{ contentType(f.path), data.len });
    if (!head) try wi.writeAll(data);
    try wi.flush();
}

/// True when the request comes from the page of this server: the Host is
/// loopback, and an Origin, when the browser sends one, is that host.
fn sameSite(host: []const u8, origin: ?[]const u8) bool {
    const name = if (std.mem.startsWith(u8, host, "[")) blk: {
        const end = std.mem.indexOfScalar(u8, host, ']') orelse return false;
        break :blk host[0 .. end + 1];
    } else host[0 .. std.mem.indexOfScalar(u8, host, ':') orelse host.len];
    const loop = std.mem.eql(u8, name, "127.0.0.1") or std.mem.eql(u8, name, "localhost") or std.mem.eql(u8, name, "[::1]");
    if (!loop) return false;
    const o = origin orelse return true;
    return std.mem.startsWith(u8, o, "http://") and std.mem.eql(u8, o["http://".len..], host);
}

/// Writes `text` with each control character, C0, DEL, and C1, and each
/// byte of bad UTF-8, as \xHH.
fn visible(out: *Io.Writer, text: []const u8) !void {
    var i: usize = 0;
    while (i < text.len) {
        const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 0;
        const cp: ?u21 = if (n > 0 and i + n <= text.len) std.unicode.utf8Decode(text[i .. i + n]) catch null else null;
        if (cp) |c| if (c >= 0x20 and !(c >= 0x7f and c <= 0x9f)) {
            try out.writeAll(text[i .. i + n]);
            i += n;
            continue;
        };
        try out.print("\\x{x:0>2}", .{text[i]});
        i += 1;
    }
}

test "webserve: a line of the page prints no control byte" {
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    try visible(&w, "ok \x1b]52;c;eA==\x07 \x1b[2J \xc2\x9b é");
    try std.testing.expectEqualStrings("ok \\x1b]52;c;eA==\\x07 \\x1b[2J \\xc2\\x9b é", w.buffered());
}

test "webserve: the log takes a request only from the page of the server" {
    try std.testing.expect(sameSite("127.0.0.1:8080", null));
    try std.testing.expect(sameSite("localhost:8080", "http://localhost:8080"));
    try std.testing.expect(sameSite("[::1]:8080", "http://[::1]:8080"));
    try std.testing.expect(!sameSite("evil.example:8080", null));
    try std.testing.expect(!sameSite("127.0.0.1:8080", "http://evil.example"));
    try std.testing.expect(!sameSite("127.0.0.1:8080", "null"));
    try std.testing.expect(!sameSite("", null));
}

/// The command that opens a URL in the browser of this system.
pub fn openCommand(os: std.Target.Os.Tag) ?[]const []const u8 {
    return switch (os) {
        .macos => &.{"open"},
        .windows => &.{ "rundll32", "url.dll,FileProtocolHandler" },
        .linux, .freebsd, .openbsd, .netbsd => &.{"xdg-open"},
        else => null,
    };
}

const t = std.testing;

test "webserve: the file of a path" {
    const files = [_]File{ .{ .path = "index.html", .data = "page" }, .{ .path = "fonts/a.ttf", .data = "font" } };
    try t.expectEqualStrings("page", find(&files, "/").?.data);
    try t.expectEqualStrings("page", find(&files, "/index.html?x=1").?.data);
    try t.expectEqualStrings("font", find(&files, "/fonts/a.ttf").?.data);
    try t.expect(find(&files, "/../index.html") == null);
    try t.expect(find(&files, "index.html") == null);
    try t.expect(find(&files, "/nope") == null);
}

test "webserve: the types and the bridge" {
    try t.expectEqualStrings("application/wasm", contentType("App.wasm"));
    try t.expectEqualStrings("text/javascript; charset=utf-8", contentType("main.js"));
    try t.expectEqualStrings("application/octet-stream", contentType("x.bin"));
    const page = try withBridge(t.allocator, "<head></head><body><script type=\"module\" src=\"main.js\"></script></body>");
    defer t.allocator.free(page);
    const b = std.mem.indexOf(u8, page, "navigator.sendBeacon").?;
    try t.expect(b < std.mem.indexOf(u8, page, "src=\"main.js\"").?);
}
