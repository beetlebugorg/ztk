//! `ztk sdk`: the SDK of libztk for the programs in C, Go, and Rust
//! (docs/zig-api.md). The SDK of this computer is the runtime
//! `sdk-TARGET` of the release (`runtimes.zig`): one zip with lib/
//! (libtcl8.6 and libtk8.6 of ztk), include/ (ztk.h, tcl.h, tk.h),
//! ztk.pc, rust/ (the crate of the Rust binding), and the license files.
//! The download and its checks are the ones of `ztk runtime install`.
//!
//!   ztk sdk install [--target T]   download, check, and install the SDK
//!   ztk sdk path [--target T]      the folder of the SDK
//!   ztk sdk env [--target T] [-shell sh|pwsh|cmd]
//!                         the lines of the shell that give the SDK to
//!                         go, cargo, cc, and pkg-config
//!   ztk sdk build [FOLDER] [--target T ...] [-o OUT]
//!                         build a Go or Rust app for each target
//!                         (`sdkbuild.zig`)
//!
//! `--target T` takes the SDK of another platform (ztk#2376), such as
//! `aarch64-linux` or `linux-arm64`, for a cross build with `zig cc`:
//! `env` then also writes CC, CGO_ENABLED, GOOS, GOARCH, and
//! CARGO_BUILD_TARGET. Go links /usr/lib/libresolv.9.dylib on macOS and
//! Zig has no SDK of macOS, so `env` of a macOS target writes the stub
//! `lib/stub/libresolv.tbd` and `lib/stub/CoreFoundation.framework`
//! (Go also links the framework) into the SDK and puts the folder in
//! CGO_LDFLAGS with -L and -F, and it writes GOFLAGS=-ldflags=-w: else go runs the
//! `strip` of the host on the Mach-O file, which fails.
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
    \\usage: ztk sdk install [--target T]
    \\       ztk sdk path [--target T]
    \\       ztk sdk env [--target T] [-shell sh|pwsh|cmd]
    \\       ztk sdk build [FOLDER] [--target T ...] [-o OUT]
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
    \\`--target T` takes the SDK of another platform for a cross build with
    \\`zig cc`: x86_64-linux, aarch64-linux, x86_64-macos, aarch64-macos, or
    \\x86_64-windows (also linux-x64, linux-arm64, macos-x64, macos-arm64,
    \\windows-x64). `env` then also gives CC, GOOS, GOARCH, and the target of
    \\cargo:
    \\
    \\  eval "$(ztk sdk env --target linux-arm64)"; go build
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

/// A target of a cross build: the names of Zig, Go, and Rust.
pub const Cross = struct {
    name: []const u8,
    alias: []const u8,
    zig: []const u8,
    goos: []const u8,
    goarch: []const u8,
    rust: []const u8,

    pub fn windows(c: Cross) bool {
        return std.mem.eql(u8, c.goos, "windows");
    }
    pub fn macos(c: Cross) bool {
        return std.mem.eql(u8, c.goos, "darwin");
    }
};

pub const crosses = [_]Cross{
    .{ .name = "x86_64-linux", .alias = "linux-x64", .zig = "x86_64-linux-gnu", .goos = "linux", .goarch = "amd64", .rust = "x86_64-unknown-linux-gnu" },
    .{ .name = "aarch64-linux", .alias = "linux-arm64", .zig = "aarch64-linux-gnu", .goos = "linux", .goarch = "arm64", .rust = "aarch64-unknown-linux-gnu" },
    .{ .name = "x86_64-macos", .alias = "macos-x64", .zig = "x86_64-macos", .goos = "darwin", .goarch = "amd64", .rust = "x86_64-apple-darwin" },
    .{ .name = "aarch64-macos", .alias = "macos-arm64", .zig = "aarch64-macos", .goos = "darwin", .goarch = "arm64", .rust = "aarch64-apple-darwin" },
    .{ .name = "x86_64-windows", .alias = "windows-x64", .zig = "x86_64-windows-gnu", .goos = "windows", .goarch = "amd64", .rust = "x86_64-pc-windows-gnu" },
};

/// The target of `--target`, by its name or its short name.
pub fn crossOf(word: []const u8) ?Cross {
    for (crosses) |c| if (std.mem.eql(u8, word, c.name) or std.mem.eql(u8, word, c.alias)) return c;
    return null;
}

/// The stub of libresolv of the SDK of macOS.
pub const libresolv_tbd = @embedFile("sdk/libresolv.tbd");

/// The stub of the framework CoreFoundation, which Go also links on
/// macOS: its folder goes in CGO_LDFLAGS with -F.
pub const corefoundation_tbd = @embedFile("sdk/CoreFoundation.tbd");

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    if (args.len == 0) {
        try err.writeAll(usage);
        return 2;
    }
    const sub = args[0];
    if (std.mem.eql(u8, sub, "build")) return @import("sdkbuild.zig").run(io, a, env, args[1..], err);
    // --target T, anywhere after the command.
    var cross: ?Cross = null;
    var rest: std.ArrayList([:0]const u8) = .empty;
    try rest.append(a, sub);
    var k: usize = 1;
    while (k < args.len) : (k += 1) {
        if (std.mem.eql(u8, args[k], "--target") or std.mem.eql(u8, args[k], "-target")) {
            if (k + 1 >= args.len) {
                try err.writeAll(usage);
                return 2;
            }
            cross = crossOf(args[k + 1]) orelse {
                try err.print("ztk sdk: bad target \"{s}\": x86_64-linux, aarch64-linux, x86_64-macos, aarch64-macos, or x86_64-windows\n", .{args[k + 1]});
                return 2;
            };
            k += 1;
        } else try rest.append(a, args[k]);
    }
    const argv = rest.items;
    const host = ztcl.buildnative.hostTarget();
    const name = try std.fmt.allocPrint(a, "sdk-{s}", .{if (cross) |c| c.name else host});
    const t = runtimes.find(name) orelse {
        try err.print("ztk sdk: ztk has no SDK for {s}\n", .{if (cross) |c| c.name else host});
        return 1;
    };
    if (std.mem.eql(u8, sub, "install") and argv.len == 1) {
        const p = runtimes.obtain(io, a, env, t.name, .yes, err) orelse return 1;
        try out.print("{s}\n", .{std.fs.path.dirname(p) orelse p});
        try out.flush();
        return 0;
    }
    if (std.mem.eql(u8, sub, "path") and argv.len == 1) {
        const dir = (try folder(io, a, env, t, err)) orelse return 1;
        try out.print("{s}\n", .{dir});
        try out.flush();
        return 0;
    }
    if (std.mem.eql(u8, sub, "env")) {
        var shell: Shell = if (builtin.os.tag == .windows) .pwsh else .sh;
        if (argv.len == 3 and std.mem.eql(u8, argv[1], "-shell")) {
            shell = std.meta.stringToEnum(Shell, argv[2]) orelse {
                try err.print("ztk sdk env: bad shell \"{s}\": sh, pwsh, or cmd\n", .{argv[2]});
                return 2;
            };
        } else if (argv.len != 1) {
            try err.writeAll(usage);
            return 2;
        }
        const dir = (try folder(io, a, env, t, err)) orelse return 1;
        const target_windows = if (cross) |c| c.windows() else builtin.os.tag == .windows;
        if (cross) |c| if (c.macos()) try writeStub(io, a, dir);
        try writeEnvFor(out, a, dir, shell, builtin.os.tag == .windows, target_windows, cross);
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
        try err.writeAll("ztk sdk: the SDK is not on this computer: run `ztk sdk install` with the same --target\n");
        return null;
    }
    return std.fs.path.dirname(p) orelse p;
}

/// Writes the stub of libresolv into lib/stub of the SDK in `dir`, when
/// it is not there: an SDK of an older release has none.
pub fn writeStub(io: Io, a: std.mem.Allocator, dir: []const u8) !void {
    const stub = try std.fs.path.join(a, &.{ dir, "lib", "stub" });
    const fw = try std.fs.path.join(a, &.{ stub, "CoreFoundation.framework" });
    const files = [_][2][]const u8{
        .{ try std.fs.path.join(a, &.{ stub, "libresolv.tbd" }), libresolv_tbd },
        .{ try std.fs.path.join(a, &.{ fw, "CoreFoundation.tbd" }), corefoundation_tbd },
    };
    for (files) |f| {
        if (runtimes.exists(io, f[0])) continue;
        try Io.Dir.cwd().createDirPath(io, std.fs.path.dirname(f[0]).?);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    }
}

/// Writes the lines of `shell` for the SDK in `dir`. `windows`: the SDK
/// of Windows on Windows, with its DLLs in bin/ and no run path.
pub fn writeEnv(out: *Io.Writer, a: std.mem.Allocator, dir: []const u8, shell: Shell, windows: bool) !void {
    return writeEnvFor(out, a, dir, shell, windows, windows, null);
}

/// The lines of `writeEnv` for the SDK of a target. `host_windows`: the
/// paths of this computer take `\`. `target_windows`: the program has
/// no run path. `cross`: the target of `--target`, with the compiler and
/// the names of go and cargo.
pub fn writeEnvFor(out: *Io.Writer, a: std.mem.Allocator, dir: []const u8, shell: Shell, host_windows: bool, target_windows: bool, cross: ?Cross) !void {
    const sep: []const u8 = if (host_windows) "\\" else "/";
    const lib = try std.fmt.allocPrint(a, "{s}{s}lib", .{ dir, sep });
    const bin = try std.fmt.allocPrint(a, "{s}{s}bin", .{ dir, sep });
    var ld = if (target_windows)
        try std.fmt.allocPrint(a, "-L{s}", .{lib})
    else
        try std.fmt.allocPrint(a, "-L{s} -Wl,-rpath,{s}", .{ lib, lib });
    if (cross) |c| if (c.macos()) {
        ld = try std.fmt.allocPrint(a, "{s} -L{s}{s}stub -F{s}{s}stub", .{ ld, lib, sep, lib, sep });
    };
    const vars = [_][2][]const u8{
        .{ "ZTK_SDK", dir },
        .{ "ZTK_LIB_DIR", lib },
        .{ "CGO_LDFLAGS", ld },
        .{ "PKG_CONFIG_PATH", dir },
    };
    for (vars) |v| try setLine(out, shell, v[0], v[1]);
    // The run path of a Rust program: the build.rs of a crate cannot give
    // it to the program of another crate.
    if (!target_windows) try setLine(out, shell, "RUSTFLAGS", try std.fmt.allocPrint(a, "-C link-arg=-Wl,-rpath,{s}", .{lib}));
    if (cross) |c| {
        try setLine(out, shell, "CC", try std.fmt.allocPrint(a, "zig cc -target {s}", .{c.zig}));
        try setLine(out, shell, "CGO_ENABLED", "1");
        try setLine(out, shell, "GOOS", c.goos);
        try setLine(out, shell, "GOARCH", c.goarch);
        if (c.macos()) try setLine(out, shell, "GOFLAGS", "-ldflags=-w");
        try setLine(out, shell, "CARGO_BUILD_TARGET", c.rust);
        // The DLLs of the SDK are for the program on Windows, not for
        // this computer.
        return;
    }
    if (target_windows) switch (shell) {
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

test "sdkcmd: the lines of a cross build with --target" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var buf: Io.Writer.Allocating = .init(arena.allocator());
    try writeEnvFor(&buf.writer, arena.allocator(), "/c/sdk", .sh, false, false, crossOf("macos-arm64").?);
    try t.expectEqualStrings(
        \\export ZTK_SDK='/c/sdk'
        \\export ZTK_LIB_DIR='/c/sdk/lib'
        \\export CGO_LDFLAGS='-L/c/sdk/lib -Wl,-rpath,/c/sdk/lib -L/c/sdk/lib/stub -F/c/sdk/lib/stub'
        \\export PKG_CONFIG_PATH='/c/sdk'
        \\export RUSTFLAGS='-C link-arg=-Wl,-rpath,/c/sdk/lib'
        \\export CC='zig cc -target aarch64-macos'
        \\export CGO_ENABLED='1'
        \\export GOOS='darwin'
        \\export GOARCH='arm64'
        \\export GOFLAGS='-ldflags=-w'
        \\export CARGO_BUILD_TARGET='aarch64-apple-darwin'
        \\
    , buf.written());
    buf.clearRetainingCapacity();
    try writeEnvFor(&buf.writer, arena.allocator(), "/c/w", .sh, false, true, crossOf("x86_64-windows").?);
    try t.expectEqualStrings(
        \\export ZTK_SDK='/c/w'
        \\export ZTK_LIB_DIR='/c/w/lib'
        \\export CGO_LDFLAGS='-L/c/w/lib'
        \\export PKG_CONFIG_PATH='/c/w'
        \\export CC='zig cc -target x86_64-windows-gnu'
        \\export CGO_ENABLED='1'
        \\export GOOS='windows'
        \\export GOARCH='amd64'
        \\export CARGO_BUILD_TARGET='x86_64-pc-windows-gnu'
        \\
    , buf.written());
    try t.expect(crossOf("bogus") == null);
    try t.expect(std.mem.indexOf(u8, libresolv_tbd, "libresolv.9.dylib") != null);
}
