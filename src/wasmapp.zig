//! WebAssembly apps: `ztk::wasm::run FILE` runs a module that uses the
//! interface `tk` (src/library/wasm/tk.wit) as a ztk app.
//!
//! The host side of the interface is Tcl over the engine `ztcl::wasm`:
//! `host.tcl` loads the module and routes its events, `glue.tcl` has one
//! proc for each import (written by tools/wasm-tk-gen.py from tk.wit),
//! and `tk.tcl` has each function over the commands of Tk.
//! `native-glue.tcl` and `native.tcl` are the same two layers for the
//! interface `native` (native.wit), over the classes of the native views
//! of a phone. The files are in the program. The first call of `ztk::wasm::run` reads
//! them, so an app with no module pays no start time for them. The
//! command then calls `ztk::wasm::start FILE`, which gives the module
//! its imports and calls its export `app_init`.
//!
//! `ztk FILE.wasm` runs the script of `launch_script`: this command with
//! the file of the command line.
//!
//! `ztk https://HOST/FILE.wasm` runs a module from the network, which is
//! code of a stranger. The runner downloads it (`fetch`: https only, a
//! size limit, and the magic number of WebAssembly), turns on no
//! capability of ztcl, and runs `launch_remote`. `sandbox` then removes
//! each command that reaches outside the window of the app, before the
//! module gets its imports. The module reaches the Tk commands through
//! the import `call` and through scripts of widgets, so the sandbox is
//! the interpreter itself, and a check of the words of `call` is none.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const https = @import("sys/https.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const scripts = [_][]const u8{
    @embedFile("library/wasm/host.tcl"),
    @embedFile("library/wasm/glue.tcl"),
    @embedFile("library/wasm/tk.tcl"),
    @embedFile("library/wasm/native-glue.tcl"),
    @embedFile("library/wasm/native.tcl"),
    @embedFile("library/wasm/wit.tcl"),
};

/// `ztk::wasm::worker`: the script that makes a thread a host of modules with no
/// window.
pub fn cmdWorker(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 1) return it.wrongArgs("ztk::wasm::worker");
    return .{ .str = worker };
}
const worker = @embedFile("library/wasm/host.tcl") ++ @embedFile("library/wasm/wit.tcl") ++ @embedFile("library/wasm/worker.tcl");

/// The script of `ztk FILE.wasm`: `argv0` is the file.
pub const launch_script = "ztk::wasm::run $argv0\n";

/// The script of `ztk URL`: the module that the runner downloaded.
pub const launch_remote = "ztk::wasm::run -remote\n";

/// The bytes of the module of `ztk URL`, from the runner.
pub var remote: ?[]const u8 = null;

/// The largest module of a URL.
pub const max_remote = 64 << 20;

/// The memory limit of an app from a URL, when the embedder set none.
pub const remote_mem_limit = 1 << 30;

/// True for a path of a WebAssembly module, by its extension.
pub fn isModule(path: []const u8) bool {
    return std.ascii.endsWithIgnoreCase(path, ".wasm");
}

/// True for a word of the command line that is a URL.
pub fn isUrl(path: []const u8) bool {
    return std.ascii.startsWithIgnoreCase(path, "https://") or std.ascii.startsWithIgnoreCase(path, "http://");
}

/// The URL of the file itself. A page of GitHub for a file
/// (`https://github.com/OWNER/REPO/blob/REF/PATH`) is HTML, so the result
/// is the URL of its raw bytes. Each other URL comes back with no change.
pub fn rawUrl(a: std.mem.Allocator, url: []const u8) std.mem.Allocator.Error![]const u8 {
    const prefix = "https://github.com/";
    if (!std.ascii.startsWithIgnoreCase(url, prefix)) return url;
    var rest = url[prefix.len..];
    if (std.mem.indexOfAny(u8, rest, "?#")) |q| rest = rest[0..q];
    var parts = std.mem.splitScalar(u8, rest, '/');
    const owner = parts.next() orelse return url;
    const repo = parts.next() orelse return url;
    const kind = parts.next() orelse return url;
    if (!std.mem.eql(u8, kind, "blob") and !std.mem.eql(u8, kind, "raw")) return url;
    const path = parts.rest();
    if (owner.len == 0 or repo.len == 0 or path.len == 0) return url;
    return std.fmt.allocPrint(a, "https://raw.githubusercontent.com/{s}/{s}/{s}", .{ owner, repo, path });
}

pub const FetchError = error{ NotHttps, Network, Status, TooLarge, NotWasm, OutOfMemory };

/// Downloads the module of an https URL into memory of `gpa`: at most
/// `max_remote` bytes, and only bytes that start as a WebAssembly module.
/// Each redirect must go to an https URL too.
pub fn fetch(io: std.Io, gpa: std.mem.Allocator, url: []const u8) FetchError![]u8 {
    return get(io, gpa, url, "https");
}

/// `fetch` with the scheme of each URL: https, or http in a test with a
/// local server (`sys/https.zig`).
fn get(io: std.Io, gpa: std.mem.Allocator, url: []const u8, scheme: []const u8) FetchError![]u8 {
    const bytes = https.get(io, gpa, url, scheme, max_remote) catch |e| return switch (e) {
        error.NotHttps => error.NotHttps,
        error.Network => error.Network,
        error.Status => error.Status,
        error.TooLarge => error.TooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
    if (!isWasm(bytes)) {
        gpa.free(bytes);
        return error.NotWasm;
    }
    return bytes;
}

/// True for bytes with the magic number and the version 1 of WebAssembly.
pub fn isWasm(bytes: []const u8) bool {
    return std.mem.startsWith(u8, bytes, "\x00asm\x01\x00\x00\x00");
}

/// The commands that a sandboxed app does not get. Each one reaches the
/// desktop, another program, or the files of the program outside the
/// window of the app. The clipboard commands stay: they use the store of
/// the app only (`App.sandboxed`). The commands of `::ztk` and
/// `::ztk::priv` are an allowlist: a command that a later change adds
/// is gone in the sandbox until it is named here. The namespaces of
/// `::ztk` other than `priv`, `dialog`, and `wasm` go, and the share
/// sheet.
const sandbox_script =
    \\foreach ztk_c {
    \\    send interp package zipfs source cd pwd glob open file exec socket load
    \\    tk_getOpenFile tk_getSaveFile tk_chooseDirectory
    \\    ztk::hotkey ztk::tray ztk::recent ztk::taskbar ztk::dnd ztk::toast
    \\    ztk::terminal ztk::webview ztk::inject ztk::snapshot ztk::debug
    \\    chan close eof fblocked fconfigure fcopy fileevent flush gets read seek tell
    \\    encoding foreachLine readFile writeFile pid auto_execok
    \\} { catch {rename $ztk_c {}} }
    \\unset -nocomplain ::env ::argv ::argv0
    \\foreach ztk_c [concat [info commands ::ztk::mac::*] [info commands ::ztk::win::*] [info commands ::ztcl::*]] {
    \\    if {$ztk_c ne "::ztcl::wasm"} { catch {rename $ztk_c {}} }
    \\}
    \\foreach ztk_c [info commands ::ztk::*] {
    \\    if {[namespace tail $ztk_c] ni {
    \\        accessible animate badge canvas class clock draw flex has keyboard
    \\        limit photo platform scene style titlebar tooltip tree
    \\    }} { catch {rename $ztk_c {}} }
    \\}
    \\foreach ztk_c [info commands ::ztk::priv::*] {
    \\    if {[info procs $ztk_c] eq "" && [namespace tail $ztk_c] ni {
    \\        attribtable button check checkvar combo entry entry_var focus_follow
    \\        focus_move focus_ok imageerror listbox listboxvar menu menubutton
    \\        notebook paned photostringmatch progress progressvar scale scalevar
    \\        define scroll_retry scrollbar spin text textvar tk_core treeview vwait
    \\    }} { catch {rename $ztk_c {}} }
    \\}
    \\foreach ztk_c [namespace children ::ztk] {
    \\    if {[namespace tail $ztk_c] ni {priv dialog wasm}} { catch {namespace delete $ztk_c} }
    \\}
    \\foreach ztk_c [info commands ::ztk::share::*] { catch {rename $ztk_c {}} }
    \\catch {namespace delete ::ztk::priv::display}
    \\unset ztk_c
    \\
;

/// A guest has its place in the window of its host, so it opens no other window. A wait
/// inside of it would hold a call of the host.
const guest_script =
    \\foreach ztk_c {toplevel tk_messageBox tk_dialog tk_chooseColor vwait tkwait} { catch {rename $ztk_c {}} }
    \\unset ztk_c
    \\
;

/// The capabilities that reach nothing outside the interpreter. ztk has its own `after`
/// and `update` in the place of those of `event`, so `deny` must not remove them.
const harmless = @backingInt(ztcl.interp.Capability.event) | @backingInt(ztcl.interp.Capability.clock);

/// Makes the interpreter the sandbox of a stranger: an app from a URL, or a plugin in a
/// child of a program. A child has the capabilities of its parent, so they go here, and
/// no caller can forget it. Then the commands of `sandbox_script` go, and the clipboard
/// of the system, and a memory limit comes when the embedder set none.
pub fn sandbox(it: *ztcl.Interp) ztcl.Error!void {
    const app = @import("app.zig").App.of(it);
    app.sandboxed = true;
    try it.deny(it.capabilities & ~@as(u64, harmless));
    // A hidden command has its capability while it runs.
    if (it.capabilities & ~@as(u64, harmless) != 0 or it.hidden.count() != 0) return it.fail("the sandbox has a capability", .{});
    if (it.mem_limit > remote_mem_limit) it.mem_limit = remote_mem_limit;
    _ = try it.eval(sandbox_script);
    if (app.guest != null) _ = try it.eval(guest_script);
}

/// `ztk::wasm::utf8 decode BYTES` gives the text of UTF-8 bytes, and
/// `ztk::wasm::utf8 encode TEXT` gives the UTF-8 bytes of a text. The
/// host of a module uses them for each string, since the `encoding`
/// command of ztcl needs a capability, and a sandboxed app has none.
pub fn cmdUtf8(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("ztk::wasm::utf8 decode|encode value");
    const sub = try it.str(argv[1]);
    const text = try it.str(argv[2]);
    if (std.mem.eql(u8, sub, "encode")) return .{ .str = try ztcl.more.fromBytes(it, text) };
    if (!std.mem.eql(u8, sub, "decode")) return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be decode or encode", .{sub});
    const bytes = try ztcl.more.toBytes(it, text);
    if (std.unicode.utf8ValidateSlice(bytes)) return .{ .str = bytes };
    // Bytes that are no UTF-8: each bad sequence becomes U+FFFD.
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{f}", .{std.unicode.fmtUtf8(bytes)}) };
}

/// `ztk::wasm::run ?-in FRAME? ?-compute UNITS? ?-interface {WIT PREFIX}?
/// ?-sandbox BOOL? FILE`, the same with `-data BYTES` in place of the file, and
/// `ztk::wasm::run -remote` for the module of `remote`, which runs in the
/// sandbox.
pub fn cmdRun(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const usage = "ztk::wasm::run ?-in frame? ?-compute units? ?-interface {{wit prefix}}? ?-sandbox boolean? file|-data bytes";
    var frame: ?[]const u8 = null;
    var compute: ?Value = null;
    var file: ?Value = null;
    var data: ?Value = null;
    var interfaces: std.ArrayListUnmanaged(Value) = .empty;
    var is_sandbox = false;
    // The options come before or after the file, as the Zig API gives them.
    var i: usize = 1;
    while (i < argv.len) : (i += 1) {
        const o = try it.str(argv[i]);
        const is_option = o.len > 1 and o[0] == '-' and !std.mem.eql(u8, o, "-remote");
        if (!is_option) {
            if (file != null) return it.wrongArgs(usage);
            file = argv[i];
            continue;
        }
        if (i + 1 >= argv.len) return it.wrongArgs(usage);
        i += 1;
        if (std.mem.eql(u8, o, "-in")) {
            frame = try it.str(argv[i]);
        } else if (std.mem.eql(u8, o, "-compute")) {
            const n = try it.int(argv[i]);
            if (n <= 0) return it.fail("expected a positive count of compute units but got \"{s}\"", .{try it.str(argv[i])});
            compute = argv[i];
        } else if (std.mem.eql(u8, o, "-data")) {
            data = argv[i];
        } else if (std.mem.eql(u8, o, "-sandbox")) {
            const on = try it.str(argv[i]);
            is_sandbox = options.parseBool(on) orelse return it.fail("expected boolean value but got \"{s}\"", .{on});
        } else if (std.mem.eql(u8, o, "-interface")) {
            const pair = try it.list(argv[i]);
            if (pair.len != 2) return it.fail("expected the text of a WIT file and a command prefix for -interface", .{});
            try interfaces.appendSlice(it.alloc(), pair);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -in, -compute, -data, -interface, or -sandbox", .{o});
    }
    if ((file == null) == (data == null)) return it.wrongArgs(usage);
    // The sandbox is the interpreter, so an app in a frame of a program has none.
    if (is_sandbox and frame != null) return it.fail("-sandbox is for the whole interpreter: run the module in an interpreter of its own, and not with -in", .{});
    const path = file orelse Value{ .str = "" };
    if (it.findCommand("ztk::wasm::start") == null) {
        for (scripts) |text| _ = try it.eval(text);
    }
    if (std.mem.eql(u8, try it.str(path), "-remote")) {
        if (argv.len != 2) return it.wrongArgs(usage);
        const bytes = remote orelse return it.fail("ztk::wasm::run -remote: the program has no module of a URL", .{});
        try sandbox(it);
        return it.callWords(&.{ .{ .str = "ztk::wasm::boot" }, .{ .str = try ztcl.more.fromBytes(it, bytes) } });
    }
    const ns = if (frame == null or std.mem.eql(u8, frame.?, ".")) "ztk::wasm" else try addApp(it, frame.?);
    if (compute) |c| _ = try it.callWords(&.{ .{ .str = "set" }, .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}::compute", .{ns}) }, c });
    if (interfaces.items.len > 0) {
        try interfaces.insertSlice(it.alloc(), 0, &.{ .{ .str = "lappend" }, .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}::interfaces", .{ns}) } });
        _ = try it.callWords(interfaces.items);
    }
    if (is_sandbox) try sandbox(it);
    if (data) |d| return it.callWords(&.{ .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}::boot", .{ns}) }, d });
    return it.callWords(&.{ .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}::start", .{ns}) }, path });
}

/// Loads the host scripts for an app in `frame` (ztk#759), in the
/// namespace ztk::wasm::iN in place of ztk::wasm, and gives that
/// namespace. `ztk::wasm::utf8` stays the one command of the program.
fn addApp(it: *ztcl.Interp, frame: []const u8) ztcl.Error![]const u8 {
    const a = it.alloc();
    const n = try it.str(try it.callWords(&.{ .{ .str = "ztk::wasm::Claim" }, .{ .str = frame } }));
    const ns = try std.fmt.allocPrint(a, "ztk::wasm::i{s}", .{n});
    const prefix = try std.fmt.allocPrint(a, "{s}::", .{ns});
    for (scripts) |text| {
        var s = try std.mem.replaceOwned(u8, a, text, "ztk::wasm::", prefix);
        s = try std.mem.replaceOwned(u8, a, s, try std.fmt.allocPrint(a, "{s}utf8", .{prefix}), "ztk::wasm::utf8");
        s = try std.mem.replaceOwned(u8, a, s, "namespace eval ztk::wasm {", try std.fmt.allocPrint(a, "namespace eval {s} {{", .{ns}));
        _ = try it.eval(s);
    }
    _ = try it.callWords(&.{ .{ .str = "ztk::wasm::Add" }, .{ .str = frame }, .{ .str = ns } });
    return ns;
}

test "rawUrl gives the raw file of a GitHub page" {
    const a = std.testing.allocator;
    const raw = try rawUrl(a, "https://github.com/o/r/blob/main/dist/app.wasm?raw=true");
    defer a.free(raw);
    try std.testing.expectEqualStrings("https://raw.githubusercontent.com/o/r/main/dist/app.wasm", raw);
    const same = "https://example.org/blob/app.wasm";
    try std.testing.expectEqualStrings(same, try rawUrl(a, same));
    try std.testing.expectEqualStrings("https://github.com/o/r", try rawUrl(a, "https://github.com/o/r"));
}

test "isUrl, isWasm, and the https rule of fetch" {
    try std.testing.expect(isUrl("https://a/b.wasm") and isUrl("HTTP://a/b") and !isUrl("app.wasm") and !isUrl("/https://x"));
    try std.testing.expect(isWasm("\x00asm\x01\x00\x00\x00rest") and !isWasm("<!DOCTYPE html>") and !isWasm(""));
    try std.testing.expectError(error.NotHttps, fetch(std.testing.io, std.testing.allocator, "http://example.org/app.wasm"));
}

/// A server of the tests on 127.0.0.1: it gives each reply of `replies`
/// to one connection, in order, after the head of the request.
const TestServer = struct {
    server: std.Io.net.Server,
    replies: []const []const u8,
    io: std.Io,

    fn run(t: *TestServer) void {
        for (t.replies) |reply| {
            const s = t.server.accept(t.io) catch return;
            defer s.close(t.io);
            // The head of the request: lines up to an empty one.
            var buf: [4096]u8 = undefined;
            var r = s.reader(t.io, &buf);
            while (true) {
                const line = r.interface.takeDelimiterInclusive('\n') catch return;
                if (line.len <= 2) break;
            }
            var wbuf: [256]u8 = undefined;
            var w = s.writer(t.io, &wbuf);
            w.interface.writeAll(reply) catch return;
            w.interface.flush() catch return;
        }
    }
};

/// A server of the tests on a free port of 127.0.0.1.
fn getLocal(replies: []const []const u8) !TestServer {
    const io = std.testing.io;
    const addr = try std.Io.net.IpAddress.parseIp4("127.0.0.1", 0);
    return .{ .server = try addr.listen(io, .{ .reuse_address = true }), .replies = replies, .io = io };
}

test "fetch follows a redirect of the same scheme, and stops at a redirect to another scheme" {
    const io = std.testing.io;
    const gpa = std.testing.allocator;
    const wasm = "\x00asm\x01\x00\x00\x00";
    // A relative redirect, then the module.
    {
        const replies = [_][]const u8{
            "HTTP/1.1 302 Found\r\nLocation: /b\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 8\r\nConnection: close\r\n\r\n" ++ wasm,
        };
        var t = try getLocal(&replies);
        defer t.server.deinit(io);
        const th = try std.Thread.spawn(.{}, TestServer.run, .{&t});
        defer th.join();
        const url = try std.fmt.allocPrint(gpa, "http://127.0.0.1:{d}/a", .{t.server.socket.address.getPort()});
        defer gpa.free(url);
        const got = try get(io, gpa, url, "http");
        defer gpa.free(got);
        try std.testing.expectEqualStrings(wasm, got);
    }
    // A redirect to another scheme: fetch stops before it connects there.
    {
        var loc_buf: [128]u8 = undefined;
        var t = try getLocal(&.{});
        defer t.server.deinit(io);
        const port = t.server.socket.address.getPort();
        const loc = try std.fmt.bufPrint(&loc_buf, "HTTP/1.1 301 Moved Permanently\r\nLocation: https://127.0.0.1:{d}/b\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", .{port});
        const replies = [_][]const u8{loc};
        t.replies = &replies;
        const th = try std.Thread.spawn(.{}, TestServer.run, .{&t});
        defer th.join();
        const url = try std.fmt.allocPrint(gpa, "http://127.0.0.1:{d}/a", .{port});
        defer gpa.free(url);
        try std.testing.expectError(error.NotHttps, get(io, gpa, url, "http"));
    }
}

test "isModule reads the extension" {
    try std.testing.expect(isModule("app.wasm") and isModule("/a/b/App.WASM"));
    try std.testing.expect(!isModule("app.tcl") and !isModule("wasm") and !isModule("app.wasm.tcl"));
}
