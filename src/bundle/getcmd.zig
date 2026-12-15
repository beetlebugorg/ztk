//! `ztk get`: the packages of ztk in the cache of the user (`packages.zig`,
//! ztk#1871), such as the Chromium engine of `ztk::webview`.
//!
//!   ztk get NAME[@VERSION] [--pre]   download, check, and install a version
//!                                    of a package: the newest release with
//!                                    no version, a pre-release with --pre
//!   ztk get list                     each package, and its versions here
//!   ztk get update [NAME]            the newest release of each package
//!                                    that has a version here
//!   ztk get remove NAME[@VERSION]    remove one version, or each version
//!   ztk get path NAME                the folder of the newest version here
//!
//! Each command is a command of the user, so it asks no question, and
//! `--yes` has no effect, as for `ztk runtime`. Only the install and
//! `update` reach the network.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const packages = @import("packages.zig");
const Io = std.Io;

pub const usage =
    \\usage: ztk get NAME[@VERSION] [--pre]
    \\       ztk get list
    \\       ztk get update [NAME]
    \\       ztk get remove NAME[@VERSION]
    \\       ztk get path NAME
    \\
    \\A package is a large part of ztk that the program does not hold, such as
    \\the Chromium engine of ztk::webview. `ztk get NAME` downloads the newest
    \\release of the package for this computer from its repository on GitHub,
    \\checks the signature of the release and the SHA-256 of the file, and
    \\keeps it in the cache of the user, one folder for each version. With
    \\--pre, a pre-release counts as the newest release.
    \\
    \\Packages:
    \\  chromium   the Chromium engine of ztk::webview (CEF)
    \\
    \\Environment:
    \\  ZTK_PACKAGE_URL=URL   the folder of the release, in place of GitHub
    \\
    \\More: https://beetlebug.org/ztk/runtimes/#packages
    \\
;

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    var words: std.ArrayList([]const u8) = .empty;
    var pre = false;
    for (args) |w| {
        if (std.mem.eql(u8, w, "--yes")) continue;
        if (std.mem.eql(u8, w, "--pre")) {
            pre = true;
            continue;
        }
        if (w.len > 1 and w[0] == '-') {
            try err.print("ztk get: unknown option \"{s}\"\n", .{w});
            try err.writeAll(usage);
            return 2;
        }
        try words.append(a, w);
    }
    const ws = words.items;
    if (ws.len == 0) {
        try err.writeAll(usage);
        return 2;
    }
    const target = packages.hostTarget() orelse {
        try err.writeAll("ztk get: this system has no packages\n");
        return 1;
    };
    if (std.mem.eql(u8, ws[0], "list") and ws.len == 1) return list(io, a, env, target, out);
    if (std.mem.eql(u8, ws[0], "update") and ws.len <= 2) return update(io, a, env, target, if (ws.len == 2) ws[1] else null, pre, out, err);
    if (std.mem.eql(u8, ws[0], "remove") and ws.len == 2) return remove(io, a, env, target, packages.parseSpec(ws[1]), out, err);
    if (std.mem.eql(u8, ws[0], "path") and ws.len == 2) return path(io, a, env, target, ws[1], out, err);
    if (ws.len == 1) return get(io, a, env, target, packages.parseSpec(ws[0]), pre, out, err);
    try err.writeAll(usage);
    return 2;
}

fn unknown(err: *Io.Writer, name: []const u8) !u8 {
    try err.print("ztk get: no package \"{s}\": `ztk get list` has each one\n", .{name});
    return 2;
}

pub fn get(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, spec: packages.Spec, pre: bool, out: *Io.Writer, err: *Io.Writer) !u8 {
    inline for (packages.all) |p| {
        if (std.mem.eql(u8, p.name, spec.name)) return install(p, io, a, env, target, spec.version, pre, out, err);
    }
    return unknown(err, spec.name);
}

pub const Probe = enum { found, missing, failed };

/// Checks that the release `spec` (the newest with no version) of a
/// package has an entry for `target`. It downloads the list of releases
/// and the manifest with its signature, and no package (ztk#1900).
pub fn probe(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, spec: packages.Spec, err: *Io.Writer) !Probe {
    inline for (packages.all) |p| {
        if (std.mem.eql(u8, p.name, spec.name)) return probeOf(p, io, a, env, target, spec.version, err);
    }
    try err.print("ztk get: no package \"{s}\"\n", .{spec.name});
    return .failed;
}

fn probeOf(comptime p: packages.Info, io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, want: ?[]const u8, err: *Io.Writer) !Probe {
    const R = packages.Of(p);
    var src = R.sourceOf(env);
    if (src.key == null) {
        try err.writeAll("ztk get: this build of ztk has no key for the signature of the packages\n");
        return .failed;
    }
    const v = want orelse (if (src.fixed != null) null else R.latestRelease(io, a, src, false)) orelse {
        try err.print("ztk get: {s}: no release found\n", .{p.name});
        return .failed;
    };
    src.version = v;
    const m = R.fetchFrom(io, a, src, v) catch |e| {
        try err.print("ztk get: the manifest of {s} {s}: {s}\n", .{ p.name, v, R.describe(e) });
        return .failed;
    };
    return if (m.entry(target) != null) .found else .missing;
}

/// Installs version `want` of `p`, or its newest release.
fn install(comptime p: packages.Info, io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, want: ?[]const u8, pre: bool, out: *Io.Writer, err: *Io.Writer) !u8 {
    const R = packages.Of(p);
    var src = R.sourceOf(env);
    if (src.key == null) {
        try err.writeAll("ztk get: this build of ztk has no key for the signature of the packages, so it downloads none: use a release of ztk\n");
        return 1;
    }
    const v = want orelse (if (src.fixed != null) null else R.latestRelease(io, a, src, pre)) orelse {
        try err.print("ztk get: {s}: no release found; give a version, such as {s}@1.0.0\n", .{ p.name, p.name });
        return 1;
    };
    src.version = v;
    const dest = try std.fs.path.join(a, &.{ try packages.folder(p, a, env, v, target), packages.marker });
    if (R.exists(io, dest)) {
        try out.print("{s} {s}: installed {s}\n", .{ p.name, v, std.fs.path.dirname(dest).? });
        try out.flush();
        return 0;
    }
    const m = R.fetchFrom(io, a, src, v) catch |e| {
        try err.print("ztk get: the manifest of {s} {s}: {s}\n", .{ p.name, v, R.describe(e) });
        return 1;
    };
    const e = m.entry(target) orelse {
        try err.print("ztk get: the release of {s} {s} has nothing for {s}\n", .{ p.name, v, target });
        return 1;
    };
    try out.print("{s} {s}: downloading {d:.1} MB\n", .{ p.name, v, @as(f64, @floatFromInt(e.size)) / 1e6 });
    try out.flush();
    R.installFrom(io, a, try R.folderOf(a, src, v), e, dest) catch |x| {
        try err.print("ztk get: {s} {s}: {s}\n", .{ p.name, v, R.describe(x) });
        return 1;
    };
    packages.setExecutables(io, a, std.fs.path.dirname(dest).?) catch {};
    try out.print("{s} {s}: installed {s}\n", .{ p.name, v, std.fs.path.dirname(dest).? });
    try out.flush();
    return 0;
}

fn list(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, out: *Io.Writer) !u8 {
    try out.print("The packages of ztk for {s}:\n", .{target});
    inline for (packages.all) |p| {
        const vs = try packages.installed(p, io, a, env, target);
        try out.print("  {s:<12} {s}\n", .{ p.name, p.what });
        if (vs.len == 0) try out.writeAll("               not installed\n");
        for (vs) |v| try out.print("               {s:<16} {s}\n", .{ v, try packages.folder(p, a, env, v, target) });
    }
    try out.flush();
    return 0;
}

fn update(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, only: ?[]const u8, pre: bool, out: *Io.Writer, err: *Io.Writer) !u8 {
    if (only) |n| if (packages.find(n) == null) return unknown(err, n);
    var rc: u8 = 0;
    var any = false;
    inline for (packages.all) |p| {
        if (only == null or std.mem.eql(u8, only.?, p.name)) {
            const vs = try packages.installed(p, io, a, env, target);
            if (vs.len > 0 or only != null) {
                any = true;
                const r = try install(p, io, a, env, target, null, pre, out, err);
                if (r != 0) rc = r;
            }
        }
    }
    if (!any) {
        try out.writeAll("No package is installed: `ztk get NAME` installs one.\n");
        try out.flush();
    }
    return rc;
}

fn remove(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, spec: packages.Spec, out: *Io.Writer, err: *Io.Writer) !u8 {
    inline for (packages.all) |p| {
        if (std.mem.eql(u8, p.name, spec.name)) {
            const vs = try packages.installed(p, io, a, env, target);
            var n: usize = 0;
            for (vs) |v| {
                if (spec.version) |want| if (!std.mem.eql(u8, want, v)) continue;
                const dir = try std.fs.path.join(a, &.{ try packages.Of(p).cacheBase(a, env), v });
                Io.Dir.cwd().deleteTree(io, dir) catch {
                    try err.print("ztk get: cannot remove {s}\n", .{dir});
                    return 1;
                };
                try out.print("{s} {s}: removed\n", .{ p.name, v });
                n += 1;
            }
            if (n == 0) try out.print("{s}: no such version here\n", .{spec.name});
            try out.flush();
            return 0;
        }
    }
    return unknown(err, spec.name);
}

fn path(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8, name: []const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    inline for (packages.all) |p| {
        if (std.mem.eql(u8, p.name, name)) {
            const vs = try packages.installed(p, io, a, env, target);
            if (vs.len == 0) {
                try err.print("ztk get: {s} is not installed: `ztk get {s}`\n", .{ name, name });
                return 1;
            }
            try out.print("{s}\n", .{try packages.folder(p, a, env, vs[0], target)});
            try out.flush();
            return 0;
        }
    }
    return unknown(err, name);
}
