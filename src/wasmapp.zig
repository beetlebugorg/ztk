//! WebAssembly apps: `ztk::wasm::run FILE` runs a module that uses the
//! interface `tk` (src/library/wasm/tk.wit) as a ztk app.
//!
//! The host side of the interface is Tcl over the engine `ztcl::wasm`:
//! `host.tcl` loads the module and routes its events, `glue.tcl` has one
//! proc for each import (written by tools/wasm-tk-gen.py from tk.wit),
//! and `tk.tcl` has each function over the commands of Tk. The three
//! files are in the program. The first call of `ztk::wasm::run` reads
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
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const scripts = [_][]const u8{
    @embedFile("library/wasm/host.tcl"),
    @embedFile("library/wasm/glue.tcl"),
    @embedFile("library/wasm/tk.tcl"),
};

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
pub fn fetch(io: std.Io, gpa: std.mem.Allocator, url: []const u8) FetchError![]u8 {
    if (!std.ascii.startsWithIgnoreCase(url, "https://")) return error.NotHttps;
    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();
    const uri = std.Uri.parse(url) catch return error.Network;
    var req = client.request(.GET, uri, .{ .redirect_behavior = @fromBackingInt(3), .headers = .{ .accept_encoding = .omit } }) catch return error.Network;
    defer req.deinit();
    req.sendBodiless() catch return error.Network;
    var redirect: [8192]u8 = undefined;
    var response = req.receiveHead(&redirect) catch return error.Network;
    if (response.head.status != .ok) return error.Status;
    if (response.head.content_encoding != .identity) return error.Network;
    var transfer: [64]u8 = undefined;
    const r = response.reader(&transfer);
    var body: std.Io.Writer.Allocating = .init(gpa);
    errdefer body.deinit();
    var left: u64 = max_remote + 1;
    while (true) {
        const n = r.stream(&body.writer, .limited(left)) catch |e| switch (e) {
            error.EndOfStream => break,
            error.ReadFailed => return error.Network,
            error.WriteFailed => return error.OutOfMemory,
        };
        left -= n;
        if (left == 0) return error.TooLarge;
    }
    const bytes = try body.toOwnedSlice();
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
/// the app only (`App.sandboxed`).
const sandbox_script =
    \\foreach ztk_c {
    \\    send interp package zipfs source cd pwd glob open file exec socket load
    \\    tk_getOpenFile tk_getSaveFile tk_chooseDirectory
    \\    ztk::hotkey ztk::tray ztk::recent ztk::taskbar ztk::dnd ztk::toast
    \\    ztk::terminal ztk::inject ztk::snapshot ztk::debug
    \\} { catch {rename $ztk_c {}} }
    \\foreach ztk_c [concat [info commands ::ztk::mac::*] [info commands ::ztk::win::*] [info commands ::ztcl::*]] {
    \\    if {$ztk_c ne "::ztcl::wasm"} { catch {rename $ztk_c {}} }
    \\}
    \\unset ztk_c
    \\
;

/// Makes the interpreter the sandbox of an app from a URL. The runner
/// gave it no capability of ztcl. This removes the commands of
/// `sandbox_script`, keeps the clipboard of the system away, and sets a
/// memory limit when the embedder set none.
pub fn sandbox(it: *ztcl.Interp) ztcl.Error!void {
    @import("app.zig").App.of(it).sandboxed = true;
    if (it.mem_limit > remote_mem_limit) it.mem_limit = remote_mem_limit;
    _ = try it.eval(sandbox_script);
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
    if (!std.mem.eql(u8, sub, "decode")) return it.fail("bad option \"{s}\": must be decode or encode", .{sub});
    const bytes = try ztcl.more.toBytes(it, text);
    if (std.unicode.utf8ValidateSlice(bytes)) return .{ .str = bytes };
    // Bytes that are no UTF-8: each bad sequence becomes U+FFFD.
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{f}", .{std.unicode.fmtUtf8(bytes)}) };
}

/// `ztk::wasm::run FILE`, and `ztk::wasm::run -remote` for the module of
/// `remote`, which runs in the sandbox.
pub fn cmdRun(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::wasm::run file");
    if (it.findCommand("ztk::wasm::start") == null) {
        for (scripts) |text| _ = try it.eval(text);
    }
    if (std.mem.eql(u8, try it.str(argv[1]), "-remote")) {
        const bytes = remote orelse return it.fail("ztk::wasm::run -remote: the program has no module of a URL", .{});
        try sandbox(it);
        return it.callWords(&.{ .{ .str = "ztk::wasm::boot" }, .{ .str = try ztcl.more.fromBytes(it, bytes) } });
    }
    return it.callWords(&.{ .{ .str = "ztk::wasm::start" }, argv[1] });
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

test "isModule reads the extension" {
    try std.testing.expect(isModule("app.wasm") and isModule("/a/b/App.WASM"));
    try std.testing.expect(!isModule("app.tcl") and !isModule("wasm") and !isModule("app.wasm.tcl"));
}
