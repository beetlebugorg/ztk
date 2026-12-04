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
//! `src/web.zig` registers them in the browser. The check of
//! `ztk bundle --target web` (ztk#1025) registers them in a headless run
//! of the app by the `ztk` program, so that the run finds what the page
//! would not do.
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
        if (e == error.TclError and i.in_error) {
            i.error_info.print(a, "\n    (file \"{s}\" line {d})", .{ path, i.proc_line }) catch {};
        }
        i.file_line = 0;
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
