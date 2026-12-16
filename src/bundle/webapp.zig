//! The commands of an app of a web bundle (`ztk bundle --target wasm`),
//! which the web build has in place of the file commands of ztcl.
//!
//! The page gives the app no file system. The files of the app are a
//! zip mounted at `//zipfs:/app/` (`appbin.mount`). `source` reads only
//! those files and sets `info script` while one runs. `file` has the
//! path forms (`dirname`, `tail`, `join`, `split`, `extension`,
//! `rootname`) and `exists` and `isfile` for the files of the app.
//! `::ztk::priv::readbinary` gives the bytes of a file of the app to
//! `image create photo -file`. `register` also sets `argv`, `argc`, and
//! `argv0`, as wish does, with no arguments.
//!
//! `open`, `read`, `gets`, `eof`, and `close` read the files of the app
//! (ztk#1047), with no capability: an app reads only its own files, as
//! `source` does. `open` gives a copy of the file as the text of the
//! channel: in mode `r`, with each CR LF as LF, and in mode `rb`, with
//! one character for each byte. A mode that writes, and a pipe, give an
//! error. The channels are in a table of this module, outside the heap
//! of the interpreter, so their number and their bytes have a limit
//! (`max_chans`, `max_bytes`).
//!
//! `src/web.zig` registers them in the browser. The check of
//! `ztk bundle --target web` (ztk#1025) registers them in a headless run
//! of the app by the `ztk` program, so that the run finds what the page
//! would not do.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");

/// The folder of the files of the app.
pub const app_dir = "//zipfs:/app/";

/// `missing`: only the commands that the interpreter does not have, as
/// in the browser. `replace`: each of them, over the commands of ztcl,
/// for the check.
pub const Mode = enum { missing, replace };

/// Registers the commands, and the variables of the arguments with
/// `main` as `argv0`.
pub fn register(it: *ztcl.Interp, main: []const u8, mode: Mode) !void {
    const all = mode == .replace;
    if (all or it.findCommand("source") == null) try it.register("source", cmdSource);
    if (all or it.findCommand("file") == null) try it.register("file", cmdFile);
    // `image create photo -file` reads the file with this helper, which
    // uses `open` in a build with channels.
    if (all or it.findCommand("open") == null) try it.register("ztk::priv::readbinary", cmdReadBinary);
    const chan_cmds = [_]struct { []const u8, ztcl.interp.NativeFn }{
        .{ "open", cmdOpen }, .{ "read", cmdRead }, .{ "gets", cmdGets }, .{ "eof", cmdEof }, .{ "close", cmdClose },
    };
    for (chan_cmds) |c| if (all or it.findCommand(c[0]) == null) try it.register(c[0], c[1]);
    // A page has no arguments to give the app (#923).
    try it.setVar("argv", .{ .str = "" });
    try it.setVar("argc", .{ .int = 0 });
    try it.setVar("argv0", .{ .str = main });
}

/// The bytes of the file `name` of the app: a path of the mount, or a
/// name relative to the folder of the app.
pub fn read(it: *ztcl.Interp, name: []const u8) ztcl.Error![]const u8 {
    const path = if (ztcl.vfs.isOurs(name)) name else try std.mem.concat(it.alloc(), u8, &.{ app_dir, name });
    const hit = (try ztcl.vfs.find(it, path)) orelse
        return it.failCode("POSIX ENOENT {no such file or directory}", "couldn't read file \"{s}\": no such file or directory", .{name});
    return ztcl.vfs.read(it, hit, "read", path);
}

/// `::ztk::priv::readbinary PATH` for the app of a bundle: the bytes of a
/// file of the app as a binary string, one character for each byte.
fn cmdReadBinary(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("::ztk::priv::readbinary path");
    const bytes = try read(i, try i.str(argv[1]));
    const out = try i.alloc().alloc(u8, bytes.len * 2);
    var n: usize = 0;
    for (bytes) |b| n += std.unicode.utf8Encode(b, out[n..]) catch unreachable;
    return .{ .str = out[0..n] };
}

/// `source ?-encoding NAME? PATH` for the app of a bundle: the files of
/// the app only. `info script` gives the path while the file runs.
fn cmdSource(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const usage = "source ?-encoding name? fileName";
    const name = switch (argv.len) {
        2 => try i.str(argv[1]),
        4 => if (std.mem.eql(u8, try i.str(argv[1]), "-encoding")) try i.str(argv[3]) else return i.wrongArgs(usage),
        else => return i.wrongArgs(usage),
    };
    const text = try read(i, name);
    const a = i.alloc();
    const path = if (ztcl.vfs.isOurs(name)) name else try std.mem.concat(a, u8, &.{ app_dir, name });
    const saved = i.script_name;
    i.script_name = path;
    defer i.script_name = saved;
    // As `source` of ztcl: the script is a file, so an error gives the
    // line of the file in the stack.
    const script = try i.compile(text);
    ztcl.Interp.markFile(script);
    const keep = [_]usize{ @intFromPtr(script), @intFromPtr(text.ptr), @intFromPtr(saved.ptr) };
    return i.evalBody(script, argv, &keep) catch |e| {
        if (e == error.TclReturn and i.ret_level <= 1 and i.ret_code == .ok) return i.result;
        if (e == error.TclError and i.err.active) {
            i.err.info.print(a, "\n    (file \"{s}\" line {d})", .{ path, i.err.proc_line }) catch {};
        }
        i.err.file_line = 0;
        return e;
    };
}

/// `file` for the app of a bundle: `dirname`, `tail`, `join`, `split`,
/// `extension`, `rootname`, and `exists` and `isfile` on the files of
/// the app. The paths use `/` only.
fn cmdFile(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const path = std.fs.path;
    const usage = "file subcommand ?arg ...?";
    if (argv.len < 3) return i.wrongArgs(usage);
    const sub = try i.str(argv[1]);
    const a = i.alloc();
    const p = try i.str(argv[2]);
    if (std.mem.eql(u8, sub, "join")) {
        var out: []const u8 = "";
        for (argv[2..]) |v| {
            const part = try i.str(v);
            out = if (out.len == 0 or (part.len > 0 and (part[0] == '/' or ztcl.vfs.isOurs(part)))) part else try std.mem.concat(a, u8, &.{ std.mem.trimEnd(u8, out, "/"), "/", part });
        }
        return .{ .str = out };
    }
    if (argv.len != 3) return i.wrongArgs(usage);
    if (std.mem.eql(u8, sub, "dirname")) {
        const d = path.dirnamePosix(p) orelse return .{ .str = if (p.len > 0 and p[0] == '/') "/" else "." };
        // The folder of //zipfs:/app/x is //zipfs:/app.
        return .{ .str = if (std.mem.eql(u8, d, "//zipfs:")) "//zipfs:/" else d };
    }
    if (std.mem.eql(u8, sub, "tail")) return .{ .str = path.basenamePosix(p) };
    if (std.mem.eql(u8, sub, "extension")) return .{ .str = path.extension(path.basenamePosix(p)) };
    if (std.mem.eql(u8, sub, "rootname")) return .{ .str = p[0 .. p.len - path.extension(path.basenamePosix(p)).len] };
    if (std.mem.eql(u8, sub, "split")) {
        var parts: std.ArrayList(ztcl.Value) = .empty;
        var itp = std.mem.tokenizeScalar(u8, p, '/');
        if (p.len > 0 and p[0] == '/') try parts.append(a, .{ .str = "/" });
        while (itp.next()) |x| try parts.append(a, .{ .str = x });
        return ztcl.value.wrapList(a, parts.items);
    }
    if (std.mem.eql(u8, sub, "exists") or std.mem.eql(u8, sub, "isfile")) {
        _ = read(i, p) catch return .{ .int = 0 };
        return .{ .int = 1 };
    }
    return i.fail("bad option \"{s}\": in an app of the web, file has dirname, exists, extension, isfile, join, rootname, split, and tail", .{sub});
}

// ---- the channels of the files of the app (ztk#1047) ----

const Chan = struct { text: []u8, pos: usize = 0, eof: bool = false };

/// The most channels open at one time, and the most bytes in them.
pub const max_chans = 64;
pub const max_bytes = 64 << 20;

var chans: [max_chans]?Chan = @splat(null);
var chan_bytes: usize = 0;

const chan_gpa = if (@import("builtin").cpu.arch.isWasm()) std.heap.wasm_allocator else std.heap.page_allocator;
const chan_prefix = "file";
const first_chan = 3;

/// True for the mode of `open` that reads: `r`, `rb`, or a list of
/// `RDONLY` and `BINARY` with `RDONLY`. `binary` gets the flag `b`.
fn readMode(mode: []const u8, binary: *bool) bool {
    if (std.mem.eql(u8, mode, "r") or std.mem.eql(u8, mode, "rb")) {
        binary.* = mode.len == 2;
        return true;
    }
    var rdonly = false;
    var words = std.mem.tokenizeAny(u8, mode, " \t");
    while (words.next()) |w| {
        if (std.mem.eql(u8, w, "RDONLY")) rdonly = true else if (std.mem.eql(u8, w, "BINARY")) binary.* = true else return false;
    }
    return rdonly;
}

/// `open NAME ?MODE? ?PERMISSIONS?` for the app of a bundle.
fn cmdOpen(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2 or argv.len > 4) return i.wrongArgs("open fileName ?access? ?permissions?");
    const name = try i.str(argv[1]);
    if (name.len > 0 and name[0] == '|')
        return i.failCode("POSIX ENOSYS {function not implemented}", "couldn't open \"{s}\": a web app runs no process", .{name});
    var binary = false;
    if (argv.len > 2 and !readMode(try i.str(argv[2]), &binary))
        return i.failCode("POSIX EROFS {read-only file system}", "couldn't open \"{s}\": a web app reads the files of the app only, with the mode r or rb", .{name});
    const path = if (ztcl.vfs.isOurs(name)) name else try std.mem.concat(i.alloc(), u8, &.{ app_dir, name });
    const found = ztcl.vfs.find(i, path) catch |e| if (e == error.TclError) null else return e;
    const hit = found orelse
        return i.failCode("POSIX ENOENT {no such file or directory}", "couldn't open \"{s}\": no such file or directory", .{name});
    const bytes = try ztcl.vfs.read(i, hit, "open", path);
    const slot = for (&chans, 0..) |*c, k| {
        if (c.* == null) break k;
    } else return i.failCode("POSIX EMFILE {too many open files}", "couldn't open \"{s}\": too many open files", .{name});
    // The text of the channel: one character for each byte in mode rb,
    // and LF for each CR LF in mode r.
    var size: usize = 0;
    if (binary) {
        for (bytes) |b| size += std.unicode.utf8CodepointSequenceLength(b) catch unreachable;
    } else size = bytes.len - std.mem.count(u8, bytes, "\r\n");
    if (chan_bytes + size > max_bytes)
        return i.failCode("POSIX ENOMEM {not enough memory}", "couldn't open \"{s}\": the open files of the app have more than {d} bytes", .{ name, max_bytes });
    const text = chan_gpa.alloc(u8, size) catch return i.fail("couldn't open \"{s}\": out of memory", .{name});
    var n: usize = 0;
    if (binary) {
        for (bytes) |b| n += std.unicode.utf8Encode(b, text[n..]) catch unreachable;
    } else {
        var k: usize = 0;
        while (k < bytes.len) : (k += 1) {
            if (bytes[k] == '\r' and k + 1 < bytes.len and bytes[k + 1] == '\n') continue;
            text[n] = bytes[k];
            n += 1;
        }
    }
    chans[slot] = .{ .text = text };
    chan_bytes += size;
    return .{ .str = try std.fmt.allocPrint(i.alloc(), chan_prefix ++ "{d}", .{slot + first_chan}) };
}

fn chanOf(i: *ztcl.Interp, v: ztcl.Value) ztcl.Error!*Chan {
    const name = try i.str(v);
    if (std.mem.startsWith(u8, name, chan_prefix)) {
        if (std.fmt.parseInt(usize, name[chan_prefix.len..], 10)) |k| {
            if (k >= first_chan and k - first_chan < max_chans) if (chans[k - first_chan]) |*c| return c;
        } else |_| {}
    }
    if (std.mem.eql(u8, name, "stdin"))
        return i.fail("can not find channel named \"stdin\": a web app has no input", .{});
    return i.fail("can not find channel named \"{s}\"", .{name});
}

/// The end of `count` characters from `pos` of `text`, as far as its end.
fn charsEnd(text: []const u8, pos: usize, count: usize) usize {
    var k = pos;
    var left = count;
    while (left > 0 and k < text.len) : (left -= 1)
        k += std.unicode.utf8ByteSequenceLength(text[k]) catch 1;
    return @min(k, text.len);
}

/// `read ?-nonewline? CHANNEL`, `read CHANNEL NUMCHARS`.
fn cmdRead(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const usage = "read channelId ?numChars?\" or \"read ?-nonewline? channelId";
    if (argv.len < 2 or argv.len > 3) return i.wrongArgs(usage);
    const nonewline = argv.len == 3 and std.mem.eql(u8, try i.str(argv[1]), "-nonewline");
    const c = try chanOf(i, argv[if (nonewline) 2 else 1]);
    var end = c.text.len;
    if (argv.len == 3 and !nonewline) {
        const count = std.fmt.parseInt(usize, try i.str(argv[2]), 10) catch
            return i.fail("expected non-negative integer but got \"{s}\"", .{try i.str(argv[2])});
        end = charsEnd(c.text, c.pos, count);
    }
    var got = c.text[c.pos..end];
    c.pos = end;
    if (c.pos == c.text.len) c.eof = true;
    if (nonewline and got.len > 0 and got[got.len - 1] == '\n') got = got[0 .. got.len - 1];
    return .{ .str = try i.alloc().dupe(u8, got) };
}

/// `gets CHANNEL ?VARNAME?`.
fn cmdGets(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2 or argv.len > 3) return i.wrongArgs("gets channelId ?varName?");
    const c = try chanOf(i, argv[1]);
    var line: []const u8 = "";
    var none = false;
    if (c.pos == c.text.len) {
        c.eof = true;
        none = true;
    } else if (std.mem.indexOfScalarPos(u8, c.text, c.pos, '\n')) |nl| {
        line = c.text[c.pos..nl];
        c.pos = nl + 1;
    } else {
        line = c.text[c.pos..];
        c.pos = c.text.len;
        c.eof = true;
    }
    const value: ztcl.Value = .{ .str = try i.alloc().dupe(u8, line) };
    if (argv.len == 2) return value;
    try i.setVar(try i.str(argv[2]), value);
    if (none) return .{ .int = -1 };
    return .{ .int = @intCast(std.unicode.utf8CountCodepoints(line) catch line.len) };
}

/// `eof CHANNEL`.
fn cmdEof(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("eof channelId");
    return .{ .int = @intFromBool((try chanOf(i, argv[1])).eof) };
}

/// `close CHANNEL ?DIRECTION?`.
fn cmdClose(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2 or argv.len > 3) return i.wrongArgs("close channelId ?direction?");
    const c = try chanOf(i, argv[1]);
    chan_bytes -= c.text.len;
    chan_gpa.free(c.text);
    const k = (@intFromPtr(c) - @intFromPtr(&chans[0])) / @sizeOf(?Chan);
    chans[k] = null;
    return .{ .str = "" };
}

test "webapp: the modes of open that read" {
    var b = false;
    try std.testing.expect(readMode("r", &b) and !b);
    try std.testing.expect(readMode("rb", &b) and b);
    b = false;
    try std.testing.expect(readMode("RDONLY BINARY", &b) and b);
    for ([_][]const u8{ "w", "a", "r+", "RDWR", "WRONLY CREAT", "BINARY", "" }) |m| try std.testing.expect(!readMode(m, &b));
}
