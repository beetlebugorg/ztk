//! `ztk run [FOLDER] [flags] [ARG...]`: runs the project of FOLDER or
//! of the current folder, as `ztcl run` does, with Tk.
//!
//! The command reads `ztcl.project` with the reader of ztcl, which runs
//! no Tcl, and makes the payload of `ztcl run` (`runcmd.payloadOf`):
//! `main`, then each file below the paths of `files` and `data`, and the
//! manifest. main.zig then runs it as the payload of a bundled app
//! (`appbin.mount`): the files are at `//zipfs:/app/`, read-only, and the
//! program has the capabilities of `allow`, `embedded`, and no other. A
//! file that the project file does not list is not in the payload.
//!
//! The key `net` is the network policy of `socket` (ztk#758). It stays
//! out of the payload: main.zig applies it after a question to the user,
//! or after `--net` with the same policy (`netQuestion`).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const ztcl = @import("ztcl");
const runcmd = ztcl.runcmd;

const max_file = 64 << 20;

/// The text of `ztk run --help` and `ztk help run`.
pub const usage =
    \\usage: ztk run [FOLDER] [flags] [--] [ARG...]
    \\
    \\Runs the project of FOLDER, or of this folder: the file ztcl.project
    \\names the main script, the files, and the capabilities of the app.
    \\The flags of ztk go before the arguments of the script. A -- ends the
    \\flags, and the words after it are the arguments, in $argv.
    \\
    \\  --build-extensions
    \\               build the commands in Rust and Go of the key
    \\               extensions: the build runs the code of the project
    \\  --help, -h   print this text and stop
    \\
;

/// The payload and the network policy of a project.
pub const Prepared = struct {
    payload: []u8,
    /// The name of the app: the key `name`, or the name of the folder.
    name: []const u8 = "",
    /// The real path of the folder of the project, or null when it
    /// cannot be read: then no stored answer counts.
    folder: ?[]const u8 = null,
    /// The capabilities of the key `allow`.
    allow: u64 = 0,
    /// The grants of ztk of the key `allow` (`runperm.Grant` bits).
    grants: u8 = 0,
    /// The hash of the code (`runcmd.codeHash`), for the stored answer.
    code: [64]u8 = @splat('0'),
    /// The text of the key `net`, checked by `ztcl.sock.parsePolicy`,
    /// or null with no key.
    net: ?[]const u8 = null,
};

/// The payload of the project of the folder `dir`, or null after a
/// message on `err`.
pub fn prepare(io: Io, a: std.mem.Allocator, dir: Io.Dir, env: *const std.process.Environ.Map, build: bool, err: *Io.Writer) !?Prepared {
    dir.access(io, "ztcl.project", .{}) catch {
        try err.print("ztk run: no ztcl.project in this folder: run a script with ztk FILE\n", .{});
        return null;
    };
    var proj = try runcmd.readProject(io, a, dir, "ztk run", err) orelse return null;
    const net = proj.net;
    proj.net = null;
    if (net) |n| if (try ztcl.sock.parsePolicy(a, n) == null) {
        try err.print("ztk run: ztcl.project: bad network policy \"{s}\": use loopback, any, or allow=LIST\n", .{n});
        return null;
    };
    if (proj.kind == .library) {
        try err.print("ztk run: a library has no main script: run a script of it with ztk FILE\n", .{});
        return null;
    }
    const m = proj.main orelse {
        try err.print("ztk run: the project file has no main\n", .{});
        return null;
    };
    if (!try plainPath(io, dir, "ztk run", m, err)) return null;
    const main_data = dir.readFileAlloc(io, m, a, .limited(max_file)) catch |e| {
        try err.print("ztk run: {s}: {s}\n", .{ m, @errorName(e) });
        return null;
    };
    var files: std.ArrayList(runcmd.File) = .empty;
    for ([_][]const []const u8{ proj.files, proj.data }) |list| for (list) |path| {
        if (!try addPath(io, a, dir, "ztk run", path, &files, err)) return null;
    };
    if (!try addExtensions(io, a, dir, "ztk run", proj, env, build, &files, err)) return null;
    const folder: ?[]const u8 = dir.realPathFileAlloc(io, ".", a) catch null;
    return switch (try runcmd.payloadOf(a, proj, main_data, files.items)) {
        .ok => |p| .{
            .payload = p,
            .net = net,
            .name = try titleOf(a, proj.name orelse std.fs.path.basename(folder orelse "app")),
            .folder = folder,
            .allow = if (@import("runperm.zig").allowOf(proj.allow)) |al| al.caps else 0,
            .grants = if (@import("runperm.zig").allowOf(proj.allow)) |al| al.grants else 0,
            .code = runcmd.codeHash(m, main_data, files.items),
        },
        .err => |msg| {
            try err.print("ztk run: {s}\n", .{msg});
            return null;
        },
    };
}

/// The question for the network policy `net` of a project. The policy
/// goes to the terminal with no control code.
pub fn netQuestion(w: *Io.Writer, net: []const u8) Io.Writer.Error!void {
    try w.writeAll("ztcl.project asks for the network policy ");
    try ztcl.scriptallow.clean(w, net);
    try w.writeAll(": with it, socket reaches hosts past this computer.\nRun it with this policy? y: yes  n: no\n> ");
}

/// True when the policy of the project needs the consent of the user:
/// each policy but the default, loopback.
pub fn netNeedsConsent(net: ?[]const u8) bool {
    const n = net orelse return false;
    return !std.mem.eql(u8, n, "loopback");
}

/// Whether `path` of the project is relative, with no "..", and has no
/// symbolic link in any of its parts, so a project reads only its own
/// files (F-02). A folder of the project can have no link either: the
/// walk of `runcmd.addPathOf` skips each entry that is not a file.
pub fn plainPath(io: Io, dir: Io.Dir, cmd: []const u8, path: []const u8, err: *Io.Writer) !bool {
    if (!runcmd.relative(path)) {
        try err.print("{s}: {s}: a path of the project is relative, with no \"..\"\n", .{ cmd, path });
        return false;
    }
    var end: usize = 0;
    while (end < path.len) {
        end = if (std.mem.indexOfAnyPos(u8, path, end + 1, "/\\")) |i| i else path.len;
        const part = std.mem.trimEnd(u8, path[0..end], "/\\");
        if (part.len == 0) continue;
        const st = dir.statFile(io, part, .{ .follow_symlinks = false }) catch |e| switch (e) {
            error.FileNotFound => return true,
            else => {
                try err.print("{s}: {s}: {s}\n", .{ cmd, part, @errorName(e) });
                return false;
            },
        };
        if (st.kind == .sym_link) {
            try err.print("{s}: {s}: a file of the project is not a link\n", .{ cmd, part });
            return false;
        }
    }
    return true;
}

/// `runcmd.addPathOf` for a path that `plainPath` takes.
pub fn addPath(io: Io, a: std.mem.Allocator, dir: Io.Dir, cmd: []const u8, path: []const u8, files: *std.ArrayList(runcmd.File), err: *Io.Writer) !bool {
    if (!try plainPath(io, dir, cmd, path, err)) return false;
    return runcmd.addPathOf(io, a, dir, cmd, path, files, err);
}

test "runproject: the network policy needs consent unless it is loopback" {
    try std.testing.expect(!netNeedsConsent(null));
    try std.testing.expect(!netNeedsConsent("loopback"));
    try std.testing.expect(netNeedsConsent("any"));
    try std.testing.expect(netNeedsConsent("allow=example.com:443"));
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    try netQuestion(&w, "allow=a\x1b[2J.com");
    try std.testing.expect(std.mem.indexOfScalar(u8, w.buffered(), 0x1b) == null);
    try std.testing.expect(std.mem.endsWith(u8, w.buffered(), "y: yes  n: no\n> "));
}

/// The name of a project as a person reads it: the first letter upper
/// case, so the project `notebook` shows as Notebook.
fn titleOf(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    if (name.len == 0 or !std.ascii.isLower(name[0])) return name;
    const out = try a.dupe(u8, name);
    out[0] = std.ascii.toUpper(out[0]);
    return out;
}

test "titleOf" {
    const t = try titleOf(std.testing.allocator, "notebook");
    defer std.testing.allocator.free(t);
    try std.testing.expectEqualStrings("Notebook", t);
}

/// Builds the commands in Rust and Go of the project (the key
/// `extensions` of ztcl.project, ztcl#2379) and adds their modules and
/// the loader `ext/load.tcl` to `files`. Only the key names an
/// extension: a Cargo.toml or a go.mod alone is none. The build runs
/// code of the project before the user gives it a capability, so it
/// needs `build`, the flag --build-extensions. A module whose sources did not
/// change comes from the cache in `build/ext`. False after an error of
/// the build, with its findings on `err`.
pub fn addExtensions(io: Io, a: std.mem.Allocator, dir: Io.Dir, cmd: []const u8, proj: anytype, env: *const std.process.Environ.Map, build: bool, files: *std.ArrayList(runcmd.File), err: *Io.Writer) !bool {
    const ext = ztcl.extensions;
    const list = proj.extensions orelse return true;
    if (list.len == 0) return true;
    if (!build) {
        try err.print("{s}: the project has extensions in Rust or Go, and their build runs code of the project: run {s} --build-extensions to build them\n", .{ cmd, cmd });
        return false;
    }
    const exts = try ext.plan(io, a, dir, proj);
    if (exts.len == 0) return true;
    const built = try ext.build(io, a, dir, exts, env, err);
    try ext.report(a, built.diags, false, err);
    if (built.failed) return false;
    for (built.entries) |e| try files.append(a, .{ .name = e.name, .data = e.data });
    return true;
}

test "ztk run: a project reads no file through a link, and main stays in the project (F-02)" {
    const io = std.testing.io;
    var out = std.testing.tmpDir(.{});
    defer out.cleanup();
    try out.dir.writeFile(io, .{ .sub_path = "secret", .data = "s3cret" });
    try out.dir.createDirPath(io, "sdir");
    try out.dir.writeFile(io, .{ .sub_path = "sdir/key", .data = "s3cret" });
    var buf: [512]u8 = undefined;
    const n = try out.dir.realPathFile(io, ".", &buf);
    const outside = buf[0..n];
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var env: std.process.Environ.Map = .init(std.testing.allocator);
    defer env.deinit();
    const Case = struct { main: []const u8, files: []const u8, link: ?[2][]const u8 };
    const cases = [_]Case{
        .{ .main = "main.tcl", .files = "secrets", .link = .{ "secrets", "secret" } },
        .{ .main = "main.tcl", .files = "d", .link = .{ "d", "sdir" } },
        .{ .main = "main.tcl", .files = "d/key", .link = .{ "d", "sdir" } },
        .{ .main = "m.tcl", .files = "", .link = .{ "m.tcl", "secret" } },
        .{ .main = "../secret", .files = "", .link = null },
        .{ .main = "/etc/hostname", .files = "", .link = null },
    };
    for (cases) |c| {
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const proj = try std.fmt.allocPrint(a, "format 1\nkind app\nname t\nversion 0.1.0\nmain {s}\nfiles {{{s}}}\n", .{ c.main, c.files });
        try tmp.dir.writeFile(io, .{ .sub_path = "ztcl.project", .data = proj });
        try tmp.dir.writeFile(io, .{ .sub_path = "main.tcl", .data = "" });
        if (c.link) |l| try tmp.dir.symLink(io, try std.fmt.allocPrint(a, "{s}/{s}", .{ outside, l[1] }), l[0], .{});
        var err_buf: [1024]u8 = undefined;
        var err: Io.Writer = .fixed(&err_buf);
        try std.testing.expect(try prepare(io, a, tmp.dir, &env, false, &err) == null);
    }
    // A project with no link reads its files.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "ztcl.project", .data = "format 1\nkind app\nname t\nversion 0.1.0\nmain main.tcl\nfiles {d}\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "main.tcl", .data = "" });
    try tmp.dir.createDirPath(io, "d");
    try tmp.dir.writeFile(io, .{ .sub_path = "d/x", .data = "x" });
    var err_buf: [1024]u8 = undefined;
    var err: Io.Writer = .fixed(&err_buf);
    try std.testing.expect(try prepare(io, a, tmp.dir, &env, false, &err) != null);
}

test "ztk run builds no extension without --build-extensions" {
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var env: std.process.Environ.Map = .init(a);
    // A Cargo.toml alone names no extension, and the run builds nothing.
    try tmp.dir.writeFile(io, .{ .sub_path = "main.tcl", .data = "puts hi\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Cargo.toml", .data = "[package]\nname = \"x\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "ztcl.project", .data = "format 1\nkind app\nname x\nmain main.tcl\n" });
    var buf: [512]u8 = undefined;
    var err: Io.Writer = .fixed(&buf);
    try std.testing.expect(try prepare(io, a, tmp.dir, &env, false, &err) != null);
    // The key names one: the run stops before the build.
    try tmp.dir.writeFile(io, .{ .sub_path = "ztcl.project", .data = "format 1\nkind app\nname x\nmain main.tcl\nextensions {{path .}}\n" });
    err = .fixed(&buf);
    try std.testing.expect(try prepare(io, a, tmp.dir, &env, false, &err) == null);
    try std.testing.expect(std.mem.indexOf(u8, err.buffered(), "--build-extensions") != null);
}
