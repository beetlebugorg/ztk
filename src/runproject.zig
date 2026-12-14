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
    \\  --help, -h   print this text and stop
    \\
;

/// The payload and the network policy of a project.
pub const Prepared = struct {
    payload: []u8,
    /// The name of the app: the key `name`, or the name of the folder.
    name: []const u8 = "",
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
pub fn prepare(io: Io, a: std.mem.Allocator, dir: Io.Dir, env: *const std.process.Environ.Map, err: *Io.Writer) !?Prepared {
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
    const main_data = dir.readFileAlloc(io, m, a, .limited(max_file)) catch |e| {
        try err.print("ztk run: {s}: {s}\n", .{ m, @errorName(e) });
        return null;
    };
    var files: std.ArrayList(runcmd.File) = .empty;
    for ([_][]const []const u8{ proj.files, proj.data }) |list| for (list) |path| {
        if (!try runcmd.addPathOf(io, a, dir, "ztk run", path, &files, err)) return null;
    };
    if (!try addExtensions(io, a, dir, proj, env, &files, err)) return null;
    return switch (try runcmd.payloadOf(a, proj, main_data, files.items)) {
        .ok => |p| .{
            .payload = p,
            .net = net,
            .name = try titleOf(a, proj.name orelse std.fs.path.basename(Io.Dir.cwd().realPathFileAlloc(io, ".", a) catch "app")),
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
    try std.testing.expectEqualStrings("Notebook", try titleOf(std.testing.allocator_instance.allocator(), "notebook"));
}

/// Builds the commands in Rust and Go of the project (the key
/// `extensions` of ztcl.project, ztcl#2379) and adds their modules and
/// the loader `ext/load.tcl` to `files`. A module whose sources did not
/// change comes from the cache in `build/ext`. False after an error of
/// the build, with its findings on `err`.
pub fn addExtensions(io: Io, a: std.mem.Allocator, dir: Io.Dir, proj: anytype, env: *const std.process.Environ.Map, files: *std.ArrayList(runcmd.File), err: *Io.Writer) !bool {
    const ext = ztcl.extensions;
    const exts = try ext.plan(io, a, dir, proj);
    if (exts.len == 0) return true;
    const built = try ext.build(io, a, dir, exts, env, err);
    try ext.report(a, built.diags, false, err);
    if (built.failed) return false;
    for (built.entries) |e| try files.append(a, .{ .name = e.name, .data = e.data });
    return true;
}
