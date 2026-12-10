//! `ztk sdk`: the SDK of libztk for the programs in C, Go, and Rust
//! (docs/zig-api.md). The SDK of this computer is the runtime
//! `sdk-TARGET` of the release (`runtimes.zig`): one zip with lib/
//! (libtcl8.6 and libtk8.6 of ztk), include/ (ztk.h, tcl.h, tk.h),
//! ztk.pc, rust/ (the crate of the Rust binding), and the license files.
//! The download and its checks are the ones of `ztk runtime install`.
//!
//!   ztk sdk install       download, check, and install the SDK
//!   ztk sdk path          the folder of the SDK
//!   ztk sdk env [-shell sh|pwsh|cmd]
//!                         the lines of the shell that give the SDK to
//!                         go, cargo, cc, and pkg-config
//!
//! `env` writes ZTK_SDK (the folder), ZTK_LIB_DIR (the libraries, for
//! the build.rs of the Rust binding), CGO_LDFLAGS (the libraries, and
//! the run path of the program), PKG_CONFIG_PATH, and RUSTFLAGS (the run
//! path of a Rust program). On Windows it puts the folder of the DLLs on
//! PATH in place of a run path, because Windows has no run path.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const runtimes = @import("runtimes.zig");
const Io = std.Io;

pub const usage =
    \\usage: ztk sdk install
    \\       ztk sdk path
    \\       ztk sdk env [-shell sh|pwsh|cmd]
    \\
    \\The SDK of libztk links a program in C, Go, or Rust with ztk: the
    \\libraries, the headers, ztk.pc of pkg-config, and the Rust binding.
    \\`install` downloads the SDK of this version of ztk and of this computer
    \\from the release on GitHub, checks the signature of the release and the
    \\SHA-256 of the SDK, and keeps it in the cache of the user. Nothing
    \\compiles. `env` prints the lines of the shell for go, cargo, and cc:
    \\
    \\  eval "$(ztk sdk env)"                       sh, bash, zsh
    \\  ztk sdk env -shell pwsh | Invoke-Expression PowerShell
    \\
    \\Environment:
    \\  ZTK_RUNTIME_URL=URL  the folder of the release, in place of GitHub
    \\
    \\More: https://beetlebug.org/ztk/zig-api/
    \\
;

/// The shells of `env`.
pub const Shell = enum { sh, pwsh, cmd };

/// The name of the runtime of the SDK of this computer.
pub fn targetName(a: std.mem.Allocator) ![]const u8 {
    return std.fmt.allocPrint(a, "sdk-{s}", .{ztcl.buildnative.hostTarget()});
}

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    if (args.len == 0) {
        try err.writeAll(usage);
        return 2;
    }
    const sub = args[0];
    const name = try targetName(a);
    const t = runtimes.find(name) orelse {
        try err.print("ztk sdk: ztk has no SDK for {s}\n", .{ztcl.buildnative.hostTarget()});
        return 1;
    };
    if (std.mem.eql(u8, sub, "install") and args.len == 1) {
        const p = runtimes.obtain(io, a, env, t.name, .yes, err) orelse return 1;
        try out.print("{s}\n", .{std.fs.path.dirname(p) orelse p});
        try out.flush();
        return 0;
    }
    if (std.mem.eql(u8, sub, "path") and args.len == 1) {
        const dir = (try folder(io, a, env, t, err)) orelse return 1;
        try out.print("{s}\n", .{dir});
        try out.flush();
        return 0;
    }
    if (std.mem.eql(u8, sub, "env")) {
        var shell: Shell = if (builtin.os.tag == .windows) .pwsh else .sh;
        if (args.len == 3 and std.mem.eql(u8, args[1], "-shell")) {
            shell = std.meta.stringToEnum(Shell, args[2]) orelse {
                try err.print("ztk sdk env: bad shell \"{s}\": sh, pwsh, or cmd\n", .{args[2]});
                return 2;
            };
        } else if (args.len != 1) {
            try err.writeAll(usage);
            return 2;
        }
        const dir = (try folder(io, a, env, t, err)) orelse return 1;
        try writeEnv(out, a, dir, shell, builtin.os.tag == .windows);
        try out.flush();
        return 0;
    }
    try err.print("ztk sdk: bad command \"{s}\"\n", .{sub});
    try err.writeAll(usage);
    return 2;
}

/// The folder of the SDK, or null with the reason on `err`.
fn folder(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, t: runtimes.Target, err: *Io.Writer) !?[]const u8 {
    const p = try runtimes.cachedPath(a, env, t);
    if (!runtimes.exists(io, p)) {
        try err.writeAll("ztk sdk: the SDK is not on this computer: run `ztk sdk install`\n");
        return null;
    }
    return std.fs.path.dirname(p) orelse p;
}

/// Writes the lines of `shell` for the SDK in `dir`. `windows`: the SDK
/// of Windows, with its DLLs in bin/ and no run path.
pub fn writeEnv(out: *Io.Writer, a: std.mem.Allocator, dir: []const u8, shell: Shell, windows: bool) !void {
    const sep: []const u8 = if (windows) "\\" else "/";
    const lib = try std.fmt.allocPrint(a, "{s}{s}lib", .{ dir, sep });
    const bin = try std.fmt.allocPrint(a, "{s}{s}bin", .{ dir, sep });
    const ld = if (windows)
        try std.fmt.allocPrint(a, "-L{s}", .{lib})
    else
        try std.fmt.allocPrint(a, "-L{s} -Wl,-rpath,{s}", .{ lib, lib });
    const vars = [_][2][]const u8{
        .{ "ZTK_SDK", dir },
        .{ "ZTK_LIB_DIR", lib },
        .{ "CGO_LDFLAGS", ld },
        .{ "PKG_CONFIG_PATH", dir },
    };
    for (vars) |v| try setLine(out, shell, v[0], v[1]);
    // The run path of a Rust program: the build.rs of a crate cannot give
    // it to the program of another crate.
    if (!windows) try setLine(out, shell, "RUSTFLAGS", try std.fmt.allocPrint(a, "-C link-arg=-Wl,-rpath,{s}", .{lib}));
    if (windows) switch (shell) {
        .sh => try out.print("export PATH='{s}':\"$PATH\"\n", .{bin}),
        .pwsh => try out.print("$env:PATH = \"{s};\" + $env:PATH\n", .{bin}),
        .cmd => try out.print("set \"PATH={s};%PATH%\"\n", .{bin}),
    };
}

fn setLine(out: *Io.Writer, shell: Shell, name: []const u8, value: []const u8) !void {
    switch (shell) {
        .sh => {
            try out.print("export {s}='", .{name});
            for (value) |c| if (c == '\'') try out.writeAll("'\\''") else try out.writeByte(c);
            try out.writeAll("'\n");
        },
        .pwsh => {
            try out.print("$env:{s} = '", .{name});
            for (value) |c| if (c == '\'') try out.writeAll("''") else try out.writeByte(c);
            try out.writeAll("'\n");
        },
        .cmd => try out.print("set \"{s}={s}\"\n", .{ name, value }),
    }
}

test "sdkcmd: the lines of each shell" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var buf: Io.Writer.Allocating = .init(arena.allocator());
    try writeEnv(&buf.writer, arena.allocator(), "/opt/a b/kit", .sh, false);
    try t.expectEqualStrings(
        \\export ZTK_SDK='/opt/a b/kit'
        \\export ZTK_LIB_DIR='/opt/a b/kit/lib'
        \\export CGO_LDFLAGS='-L/opt/a b/kit/lib -Wl,-rpath,/opt/a b/kit/lib'
        \\export PKG_CONFIG_PATH='/opt/a b/kit'
        \\export RUSTFLAGS='-C link-arg=-Wl,-rpath,/opt/a b/kit/lib'
        \\
    , buf.written());
    buf.clearRetainingCapacity();
    try writeEnv(&buf.writer, arena.allocator(), "C:\\Tools\\o'k\\kit", .pwsh, true);
    try t.expectEqualStrings(
        \\$env:ZTK_SDK = 'C:\Tools\o''k\kit'
        \\$env:ZTK_LIB_DIR = 'C:\Tools\o''k\kit\lib'
        \\$env:CGO_LDFLAGS = '-LC:\Tools\o''k\kit\lib'
        \\$env:PKG_CONFIG_PATH = 'C:\Tools\o''k\kit'
        \\$env:PATH = "C:\Tools\o'k\kit\bin;" + $env:PATH
        \\
    , buf.written());
}
