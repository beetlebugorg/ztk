//! `ztk sdk build [FOLDER] [--target T ...] [-o OUT]`: builds the Go or
//! Rust app of FOLDER for each target with `zig cc` and the SDK of the
//! target (ztk#2376), and puts each program with the libraries of ztk in
//! OUT/T/.
//!
//! The folder is a Go module (go.mod) or a crate (Cargo.toml). For each
//! target the command installs the SDK of the release when it is not in
//! the cache, sets the variables of `ztk sdk env --target T` for the
//! child, and runs `go build` or `cargo build --release`. The run path
//! of the program then points into the app folder, not into the cache:
//!
//!   linux    OUT/T/NAME, OUT/T/lib/*.so          run path $ORIGIN/lib
//!   windows  OUT/T/NAME.exe, OUT/T/*.dll         the DLLs next to it
//!   macos    OUT/T/NAME.app/Contents/MacOS/NAME, Contents/Frameworks/
//!            *.dylib, Info.plist, and the ad hoc signature of
//!            `machosign.zig`                     run path
//!                                                @executable_path/../Frameworks
//!
//! With no --target, the command builds for this computer.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const runtimes = @import("runtimes.zig");
const sdkcmd = @import("sdkcmd.zig");
const bundle = @import("../bundle.zig");
const Io = std.Io;

pub const usage =
    \\usage: ztk sdk build [FOLDER] [--target T ...] [-o OUT]
    \\
    \\Builds the Go module or the Rust crate of FOLDER (the current folder by
    \\default) for each target with `zig cc` and the SDK of the target, and
    \\puts the program and the libraries of ztk in OUT/T (OUT is `dist` by
    \\default): a folder with lib/ on Linux, the DLLs next to the program on
    \\Windows, and NAME.app with an ad hoc signature on macOS. A missing SDK
    \\is downloaded first. The targets are those of `ztk sdk env --target`.
    \\
;

/// The kind of project of a folder.
pub const Kind = enum { go, rust };

/// The run path of the program of a target, in the app folder.
pub fn rpathOf(c: sdkcmd.Cross) ?[]const u8 {
    if (c.windows()) return null;
    if (c.macos()) return "@executable_path/../Frameworks";
    return "$ORIGIN/lib";
}

/// The variables of the build of `c` with the SDK in `dir`: those of
/// `ztk sdk env --target`, with the run path of the app folder.
pub fn buildVars(a: std.mem.Allocator, dir: []const u8, c: sdkcmd.Cross) ![]const [2][]const u8 {
    const lib = try std.fs.path.join(a, &.{ dir, "lib" });
    var ld = try std.fmt.allocPrint(a, "-L{s}", .{lib});
    if (rpathOf(c)) |r| ld = try std.fmt.allocPrint(a, "{s} -Wl,-rpath,{s}", .{ ld, r });
    if (c.macos()) {
        const stub = try std.fs.path.join(a, &.{ lib, "stub" });
        ld = try std.fmt.allocPrint(a, "{s} -L{s} -F{s}", .{ ld, stub, stub });
    }
    var vars: std.ArrayList([2][]const u8) = .empty;
    try vars.appendSlice(a, &.{
        .{ "ZTK_SDK", dir },
        .{ "ZTK_LIB_DIR", lib },
        .{ "CGO_LDFLAGS", ld },
        .{ "PKG_CONFIG_PATH", dir },
        .{ "CC", try std.fmt.allocPrint(a, "zig cc -target {s}", .{c.zig}) },
        .{ "CGO_ENABLED", "1" },
        .{ "GOOS", c.goos },
        .{ "GOARCH", c.goarch },
        .{ "CARGO_BUILD_TARGET", c.rust },
    });
    if (c.macos()) try vars.append(a, .{ "GOFLAGS", "-ldflags=-w" });
    if (rpathOf(c)) |r| try vars.append(a, .{ "RUSTFLAGS", try std.fmt.allocPrint(a, "-C link-arg=-Wl,-rpath,{s}", .{r}) });
    // cargo links with the linker of the target, which is zig cc.
    const up = try std.ascii.allocUpperString(a, c.rust);
    std.mem.replaceScalar(u8, up, '-', '_');
    try vars.append(a, .{ try std.fmt.allocPrint(a, "CARGO_TARGET_{s}_LINKER", .{up}), try std.fmt.allocPrint(a, "zig-cc-{s}", .{c.zig}) });
    return vars.items;
}

/// The text of ztk.pc for an app folder: the prefix is the SDK folder
/// `sdk`, and the run path of the libraries is gone.
pub fn pcNoRpath(a: std.mem.Allocator, text: []const u8, sdk: []const u8) ![]const u8 {
    const no_rpath = try std.mem.replaceOwned(u8, a, text, " -Wl,-rpath,${libdir}", "");
    return std.mem.replaceOwned(u8, a, no_rpath, "prefix=${pcfiledir}", try std.fmt.allocPrint(a, "prefix={s}", .{sdk}));
}

/// The name of the package of a Cargo.toml: the value of `name` in the
/// section [package], or null.
pub fn cargoName(text: []const u8) ?[]const u8 {
    var in_pkg = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len > 0 and line[0] == '[') {
            in_pkg = std.mem.eql(u8, line, "[package]");
            continue;
        }
        if (!in_pkg or !std.mem.startsWith(u8, line, "name")) continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        if (std.mem.trim(u8, line[4..eq], " \t").len != 0) continue;
        const v = std.mem.trim(u8, line[eq + 1 ..], " \t\"'");
        if (v.len > 0) return v;
    }
    return null;
}

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, err: *Io.Writer) !u8 {
    var dir: []const u8 = ".";
    var out_dir: []const u8 = "dist";
    var targets: std.ArrayList(sdkcmd.Cross) = .empty;
    var k: usize = 0;
    while (k < args.len) : (k += 1) {
        const w = args[k];
        if (std.mem.eql(u8, w, "--target") or std.mem.eql(u8, w, "-target") or std.mem.eql(u8, w, "-o")) {
            if (k + 1 >= args.len) {
                try err.writeAll(usage);
                return 2;
            }
            k += 1;
            if (w[1] == 'o') {
                out_dir = args[k];
                continue;
            }
            try targets.append(a, sdkcmd.crossOf(args[k]) orelse {
                try err.print("ztk sdk build: bad target \"{s}\": x86_64-linux, aarch64-linux, x86_64-macos, aarch64-macos, or x86_64-windows\n", .{args[k]});
                return 2;
            });
        } else if (w.len > 0 and w[0] == '-') {
            try err.writeAll(usage);
            return 2;
        } else dir = w;
    }
    if (targets.items.len == 0) {
        try targets.append(a, sdkcmd.crossOf(ztcl.buildnative.hostTarget()) orelse {
            try err.print("ztk sdk build: ztk has no SDK for {s}\n", .{ztcl.buildnative.hostTarget()});
            return 1;
        });
    }
    const cwd = Io.Dir.cwd();
    const kind: Kind = if (runtimes.exists(io, try std.fs.path.join(a, &.{ dir, "go.mod" })))
        .go
    else if (runtimes.exists(io, try std.fs.path.join(a, &.{ dir, "Cargo.toml" })))
        .rust
    else {
        try err.print("ztk sdk build: {s} has no go.mod and no Cargo.toml\n", .{dir});
        return 1;
    };
    const abs = try cwd.realPathFileAlloc(io, dir, a);
    var name: []const u8 = std.fs.path.basename(abs);
    if (kind == .rust) {
        const toml = try cwd.readFileAlloc(io, try std.fs.path.join(a, &.{ dir, "Cargo.toml" }), a, .limited(1 << 20));
        name = cargoName(toml) orelse name;
    }
    for (targets.items) |c| {
        const code = try buildOne(io, a, env, err, abs, out_dir, name, kind, c);
        if (code != 0) return code;
    }
    return 0;
}

fn buildOne(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, abs: []const u8, out_dir: []const u8, name: []const u8, kind: Kind, c: sdkcmd.Cross) !u8 {
    const rt_name = try std.fmt.allocPrint(a, "sdk-{s}", .{c.name});
    const t = runtimes.find(rt_name) orelse {
        try err.print("ztk sdk build: ztk has no SDK for {s}\n", .{c.name});
        return 1;
    };
    const pc = runtimes.obtain(io, a, env, t.name, .yes, err) orelse return 1;
    const sdk = std.fs.path.dirname(pc) orelse pc;
    if (c.macos()) try sdkcmd.writeStub(io, a, sdk);
    // zig cc is one word for cargo: a small script runs it.
    const wrap_dir = try std.fs.path.join(a, &.{ abs, "target", "ztk-cc" });
    try Io.Dir.cwd().createDirPath(io, wrap_dir);
    const wrap = try std.fs.path.join(a, &.{ wrap_dir, try std.fmt.allocPrint(a, "zig-cc-{s}", .{c.zig}) });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = wrap, .data = try std.fmt.allocPrint(a, "#!/bin/sh\nexec zig cc -target {s} \"$@\"\n", .{c.zig}), .flags = .{ .permissions = .executable_file } });
    var child_env = try env.clone(a);
    for (try buildVars(a, sdk, c)) |v| try child_env.put(v[0], v[1]);
    // ztk.pc of the SDK gives a run path into the cache: the program of an
    // app folder gets the copy of `pcNoRpath` in place of it.
    const pc_dir = try std.fs.path.join(a, &.{ wrap_dir, c.alias });
    try Io.Dir.cwd().createDirPath(io, pc_dir);
    const pc_text = try Io.Dir.cwd().readFileAlloc(io, pc, a, .limited(1 << 20));
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ pc_dir, "ztk.pc" }), .data = try pcNoRpath(a, pc_text, sdk) });
    try child_env.put("PKG_CONFIG_PATH", pc_dir);
    const path = env.get("PATH") orelse "";
    try child_env.put("PATH", try std.fmt.allocPrint(a, "{s}:{s}", .{ wrap_dir, path }));

    const dest = try std.fs.path.join(a, &.{ out_dir, c.alias });
    try Io.Dir.cwd().createDirPath(io, dest);
    const exe_name = if (c.windows()) try std.fmt.allocPrint(a, "{s}.exe", .{name}) else name;
    const built = switch (kind) {
        .go => try std.fs.path.join(a, &.{ abs, "target", "ztk-go", c.alias, exe_name }),
        .rust => try std.fs.path.join(a, &.{ abs, "target", c.rust, "release", exe_name }),
    };
    const argv: []const []const u8 = switch (kind) {
        .go => &.{ "go", "build", "-o", built, "." },
        .rust => &.{ "cargo", "build", "--release", "--target", c.rust },
    };
    try err.print("ztk sdk build: {s} for {s}\n", .{ name, c.alias });
    try err.flush();
    var child = std.process.spawn(io, .{ .argv = argv, .environ_map = &child_env, .cwd = .{ .path = abs } }) catch |e| {
        try err.print("ztk sdk build: {s}: {s}\n", .{ argv[0], @errorName(e) });
        return 1;
    };
    const term = child.wait(io) catch |e| {
        try err.print("ztk sdk build: {s}: {s}\n", .{ argv[0], @errorName(e) });
        return 1;
    };
    if (term != .exited or term.exited != 0) {
        try err.print("ztk sdk build: {s} failed for {s}\n", .{ argv[0], c.alias });
        return 1;
    }
    try place(io, a, sdk, built, dest, name, exe_name, c);
    try err.print("ztk sdk build: {s}\n", .{dest});
    return 0;
}

/// Puts the program and the libraries of the SDK into `dest`.
fn place(io: Io, a: std.mem.Allocator, sdk: []const u8, built: []const u8, dest: []const u8, name: []const u8, exe_name: []const u8, c: sdkcmd.Cross) !void {
    const cwd = Io.Dir.cwd();
    const exe = try cwd.readFileAlloc(io, built, a, .limited(1 << 30));
    if (c.windows()) {
        try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ dest, exe_name }), .data = exe });
        try copyLibs(io, a, try std.fs.path.join(a, &.{ sdk, "bin" }), dest, ".dll");
        return;
    }
    if (!c.macos()) {
        try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ dest, exe_name }), .data = exe, .flags = .{ .permissions = .executable_file } });
        const lib = try std.fs.path.join(a, &.{ dest, "lib" });
        try cwd.createDirPath(io, lib);
        try copyLibs(io, a, try std.fs.path.join(a, &.{ sdk, "lib" }), lib, ".so");
        return;
    }
    const app_path = try std.fs.path.join(a, &.{ dest, try std.fmt.allocPrint(a, "{s}.app", .{name}) });
    try cwd.createDirPath(io, try std.fs.path.join(a, &.{ app_path, "Contents", "MacOS" }));
    const fw = try std.fs.path.join(a, &.{ app_path, "Contents", "Frameworks" });
    try cwd.createDirPath(io, fw);
    try copyLibs(io, a, try std.fs.path.join(a, &.{ sdk, "lib" }), fw, ".dylib");
    var app = try cwd.openDir(io, app_path, .{});
    defer app.close(io);
    const id = try std.fmt.allocPrint(a, "org.ztk.{s}", .{name});
    try app.writeFile(io, .{ .sub_path = "Contents/Info.plist", .data = try bundle.plist(a, .{ .name = name, .id = id }, false) });
    const exe_path = try std.fmt.allocPrint(a, "Contents/MacOS/{s}", .{name});
    try bundle.signApp(io, a, app, exe_path, exe, id);
}

/// Copies each file of `from` whose name has `ext` into `to`.
fn copyLibs(io: Io, a: std.mem.Allocator, from: []const u8, to: []const u8, ext: []const u8) !void {
    const cwd = Io.Dir.cwd();
    var d = try cwd.openDir(io, from, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    while (try it.next(io)) |e| {
        if (e.kind != .file and e.kind != .sym_link) continue;
        if (std.mem.indexOf(u8, e.name, ext) == null) continue;
        const data = try d.readFileAlloc(io, e.name, a, .limited(256 << 20));
        try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ to, e.name }), .data = data, .flags = .{ .permissions = .executable_file } });
    }
}

test "sdkbuild: the variables of a cross build" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The SDK folder is a path of the host: its parts join with the
    // separator of the host.
    const sep = std.fs.path.sep_str;
    const lib = "/s" ++ sep ++ "lib";
    const stub = lib ++ sep ++ "stub";
    const mac = sdkcmd.crossOf("macos-arm64").?;
    const vars = try buildVars(a, "/s", mac);
    var got: std.StringHashMapUnmanaged([]const u8) = .empty;
    for (vars) |v| try got.put(a, v[0], v[1]);
    try std.testing.expectEqualStrings("-L" ++ lib ++ " -Wl,-rpath,@executable_path/../Frameworks -L" ++ stub ++ " -F" ++ stub, got.get("CGO_LDFLAGS").?);
    try std.testing.expectEqualStrings("-ldflags=-w", got.get("GOFLAGS").?);
    try std.testing.expectEqualStrings("zig-cc-aarch64-macos", got.get("CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER").?);
    const lin = try buildVars(a, "/s", sdkcmd.crossOf("linux-arm64").?);
    try std.testing.expectEqualStrings("-L" ++ lib ++ " -Wl,-rpath,$ORIGIN/lib", lin[2][1]);
    const win = try buildVars(a, "/s", sdkcmd.crossOf("windows-x64").?);
    try std.testing.expectEqualStrings("-L" ++ lib, win[2][1]);
}

test "sdkbuild: ztk.pc of an app folder has no run path" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try pcNoRpath(arena.allocator(), "prefix=${pcfiledir}\nlibdir=${prefix}/lib\nLibs: -L${libdir} -Wl,-rpath,${libdir} -ltk8.6 -ltcl8.6\n", "/s");
    try std.testing.expectEqualStrings("prefix=/s\nlibdir=${prefix}/lib\nLibs: -L${libdir} -ltk8.6 -ltcl8.6\n", got);
}

test "sdkbuild: the name of a crate" {
    try std.testing.expectEqualStrings("hello", cargoName("[package]\nname = \"hello\"\nversion = \"0.1.0\"\n").?);
    try std.testing.expectEqualStrings("b", cargoName("[workspace]\nname = \"a\"\n[package]\nnames = 1\nname=\"b\"\n").?);
    try std.testing.expect(cargoName("[dependencies]\nname = \"x\"\n") == null);
}
