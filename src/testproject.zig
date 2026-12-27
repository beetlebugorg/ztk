//! `ztk test [FILE...]`: runs the tests of the project of the current
//! folder with Tk, as `ztcl test` does without Tk (ztk#757).
//!
//! The command reads `ztcl.project` with the reader of ztcl, which runs
//! no Tcl. It puts `main` and each file below the paths of `files`,
//! `data`, and `tests` into a zip payload, as `ztcl test` does. Each test
//! file runs in a new interpreter and a new app on the headless backend.
//! The interpreter has the payload at `//zipfs:/app` and the capability
//! `embedded` only, as in `ztcl test`: the file reads the files of the
//! project, and it has no file of the host, no channel, no process, no
//! socket, and no clock. A file with the capability clock reads the
//! clock and the time zones of the system. So `[info script]` is
//! `//zipfs:/app/tests/NAME.test`.
//!
//! Before the file, the interpreter runs `package require tcltest`, the
//! tcltest of `ztcl test` that cmds.zig puts in the package table. After
//! the file, the command reads the counts of `::tcltest::numTests` and
//! prints a line in the form of tcltest. An error of the file counts as
//! a failure of the file. The app has no `exit`: a file that calls it
//! ends with an error. The status is 0 when each file passes, and 1
//! otherwise.
//!
//! The files are the words after `test`, or else each file
//! `tests/*.test` below the folder of the key `tests`, in sorted order.
//!
//! A file can get more capabilities (ztk#1921): `--allow NAME,...` gives
//! them to each file. The lines `#: allow NAME ...` before the first
//! command of a file (the form of the `ztcl` runner, `scriptallow.zig` of
//! ztcl) name what the file needs. Each one must be in the key `allow` of
//! the project, so a test gets no more than the app, and be given with
//! `--allow`: the files of a project do not give themselves a capability
//! that the user did not name.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const ztcl = @import("ztcl");
const runcmd = ztcl.runcmd;
const App = @import("app.zig").App;
const Headless = @import("platform/headless.zig").Headless;
const timezone = @import("sys/timezone.zig");

/// The Io of the clock functions of a file with the capability clock.
var clock_io: Io = undefined;

fn hostNow(_: ?*anyopaque) i64 {
    const t = Io.Clock.real.now(clock_io);
    return @intCast(@divFloor(t.toNanoseconds(), 1000));
}

fn hostZone(_: ?*anyopaque, name: []const u8, a: Allocator) ?[]const u8 {
    return timezone.named(clock_io, name, a);
}

fn hostLocal(_: ?*anyopaque, a: Allocator) ?[]const u8 {
    return timezone.system(clock_io, a);
}

pub const usage =
    \\usage: ztk test [--allow NAME,...] [--build-extensions] [FILE ...]
    \\
    \\Runs the test files of the project of this folder (ztcl.project) with
    \\Tk on the headless backend: the words, or else each file *.test in the
    \\folder of the key tests. Each file runs in a new interpreter with the
    \\project at //zipfs:/app and the package tcltest. The status is 0 when
    \\each test passes.
    \\
    \\A file has only the capability embedded. --allow gives more to each
    \\file. The lines "#: allow NAME ..." at the top of a file name what that
    \\file needs; each one must be in the key allow of the project and be
    \\given with --allow.
    \\--allow also takes the grants of ztk, hotkey, webview, and chromium, as
    \\the run of a program does.
    \\
    \\--build-extensions builds the commands in Rust and Go of the key
    \\extensions. The build runs code of the project, so it needs the flag.
    \\
;

pub const Counts = struct { total: u32 = 0, passed: u32 = 0, skipped: u32 = 0, failed: u32 = 0 };

fn writeTo(ctx: ?*anyopaque, bytes: []const u8) void {
    const w: *Io.Writer = @ptrCast(@alignCast(ctx.?));
    w.writeAll(bytes) catch {};
}

/// Runs the test file `name` of the payload in a new interpreter and a
/// new headless app, with the output to `out`. Gives the counts, or null
/// after an error of the file, which goes to `out`.
pub fn runFile(gpa: Allocator, io: Io, payload: []const u8, tcl: ztcl.interp.TclVersion, name: []const u8, grants: u64, ztk_grants: Grants, loader: bool, out: *Io.Writer) !?Counts {
    var it: ztcl.Interp = undefined;
    try it.init(gpa);
    defer it.deinit();
    it.output = .{ .ctx = out, .write = writeTo };
    it.mem_limit = ztcl.envcmd.default_mem;
    ztcl.vfs.mountBytes(&it, "app", "", payload) catch |e| {
        try out.print("{s}: the payload: {s}\n", .{ name, @errorName(e) });
        return null;
    };
    try it.setTclVersion(tcl);
    try it.allow(@backingInt(ztcl.interp.Capability.embedded) | grants);
    it.hosts.random = @import("entropy.zig").host;
    // The capability clock reads the clock and the zones of the system,
    // as in the ztk program (ztk#2357).
    if (grants & @backingInt(ztcl.interp.Capability.clock) != 0) {
        clock_io = io;
        it.hosts.clock = .{ .now = hostNow, .zone = hostZone, .local = hostLocal };
    }
    // A file with the capability file or channels uses the paths of the
    // host, as `ztk` does with no --root.
    const fs_bits = @backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels);
    if (grants & fs_bits != 0) ztcl.fsroot.setHost(&it) catch {
        try out.print("{s}: this system has no host mode for the file commands\n", .{name});
        return null;
    };
    const head = try Headless.init(gpa);
    defer head.deinit();
    const app = try App.init(gpa, &it, .{
        .platform = head.platform(),
        .err_output = .{ .ctx = out, .write = writeTo },
        .style_root = "//zipfs:/app",
        .app_name = std.fs.path.stem(name),
        .io = io,
        .animations = false,
        .hotkeys = ztk_grants.hotkey,
        .webview = ztk_grants.webview,
        .chromium = ztk_grants.chromium,
    });
    defer app.deinit();
    _ = it.eval("package require tcltest") catch {
        try out.print("{s}: package require tcltest: {s}\n", .{ name, it.str(it.result) catch "error" });
        return null;
    };
    const a = it.alloc();
    if (loader) {
        const lcmd = try ztcl.value.newList(a, &.{ .{ .str = "source" }, .{ .str = "//zipfs:/app/" ++ ztcl.extensions.loader_name } });
        _ = it.eval(try it.str(lcmd)) catch {
            try out.print("{s}: {s}: {s}\n", .{ name, ztcl.extensions.loader_name, it.str(it.result) catch "error" });
            return null;
        };
    }
    const path = try std.fmt.allocPrint(a, "//zipfs:/app/{s}", .{name});
    try it.setVar("argv0", .{ .str = path });
    const cmd = try ztcl.value.newList(a, &.{ .{ .str = "source" }, .{ .str = path } });
    _ = it.eval(try it.str(cmd)) catch {
        try out.print("{s}: error: {s}\n", .{ name, it.str(it.result) catch "error" });
        return null;
    };
    const v = it.eval("dict values $::tcltest::numTests") catch return null;
    var c: Counts = .{};
    var words = std.mem.tokenizeScalar(u8, try it.str(v), ' ');
    inline for (.{ "total", "passed", "skipped", "failed" }) |f| {
        @field(c, f) = std.fmt.parseInt(u32, words.next() orelse "0", 10) catch 0;
    }
    return c;
}

/// Runs the command. `args` are the words after `test`. Gives the exit
/// code.
pub fn run(io: Io, gpa: Allocator, a: Allocator, dir: Io.Dir, env: *const std.process.Environ.Map, args: []const []const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    const proj = try runcmd.readProject(io, a, dir, "ztk test", err) orelse return 1;
    if (proj.requires.len > 0) {
        try err.writeAll("ztk test: ztk test does not yet load the packages of requires\n");
        return 1;
    }
    var files: std.ArrayList(runcmd.File) = .empty;
    if (proj.main) |m| if (!try @import("runproject.zig").addPath(io, a, dir, "ztk test", m, &files, err)) return 1;
    for ([_][]const []const u8{ proj.files, proj.data }) |list| for (list) |path| {
        if (!try @import("runproject.zig").addPath(io, a, dir, "ztk test", path, &files, err)) return 1;
    };
    if (!try @import("runproject.zig").addPath(io, a, dir, "ztk test", proj.tests, &files, err)) return 1;
    // The commands in Rust and Go of the project, loaded before each test file.
    const build_ext = for (args) |w| {
        if (std.mem.eql(u8, w, "--build-extensions")) break true;
    } else false;
    if (!try @import("runproject.zig").addExtensions(io, a, dir, "ztk test", proj, env, build_ext, &files, err)) return 1;
    const loader = for (files.items) |f| {
        if (std.mem.eql(u8, f.name, ztcl.extensions.loader_name)) break true;
    } else false;
    // One entry for each name: a test folder can be in `files` too.
    var entries: std.ArrayList(runcmd.File) = .empty;
    for (files.items) |f| {
        const seen = for (entries.items) |e| {
            if (std.mem.eql(u8, e.name, f.name)) break true;
        } else false;
        if (!seen) try entries.append(a, f);
    }
    // The capabilities that a test can get: those of the project.
    const proj_bits = bitsOf(proj.allow) orelse {
        try err.writeAll("ztk test: the key allow of ztcl.project has an unknown capability\n");
        return 1;
    };
    var given: u64 = 0;
    var grants: Grants = .{};
    var words: std.ArrayList([]const u8) = .empty;
    var k: usize = 0;
    while (k < args.len) : (k += 1) {
        const w = args[k];
        if (std.mem.eql(u8, w, "--build-extensions")) continue;
        const list = if (std.mem.eql(u8, w, "--allow")) blk: {
            k += 1;
            if (k == args.len) {
                try err.writeAll("ztk test: --allow needs a list of capabilities\n");
                return 2;
            }
            break :blk args[k];
        } else if (std.mem.startsWith(u8, w, "--allow=")) w["--allow=".len..] else {
            try words.append(a, w);
            continue;
        };
        var it = std.mem.tokenizeAny(u8, list, ", ");
        while (it.next()) |n| {
            if (grantOf(n)) |g| {
                // A grant of ztk, which the key allow must have too.
                const proj_g = grantsOf(proj.allow);
                if ((g.hotkey and !proj_g.hotkey) or (g.webview and !proj_g.webview) or (g.chromium and !proj_g.chromium)) {
                    try err.print("ztk test: --allow: the grant {s} is not in the key allow of ztcl.project\n", .{n});
                    return 1;
                }
                grants.add(g);
                continue;
            }
            given |= ztcl.interp.Capability.parse(n) orelse {
                try err.print("ztk test: --allow: unknown capability \"{s}\"\n", .{n});
                return 2;
            };
        }
    }
    if (!try within(a, err, "--allow", given, proj_bits)) return 1;
    var names: std.ArrayList([]const u8) = .empty;
    if (words.items.len > 0) {
        for (words.items) |w| {
            const name = try a.dupe(u8, w);
            std.mem.replaceScalar(u8, name, '\\', '/');
            const found = for (entries.items) |e| {
                if (std.mem.eql(u8, e.name, name)) break true;
            } else false;
            if (!runcmd.relative(name) or !found) {
                try err.print("ztk test: {s}: not a file of the project (main, files, data, or {s})\n", .{ w, proj.tests });
                return 1;
            }
            try names.append(a, name);
        }
    } else {
        const prefix = try std.fmt.allocPrint(a, "{s}/", .{std.mem.trimEnd(u8, proj.tests, "/")});
        for (entries.items) |e| {
            if (std.mem.startsWith(u8, e.name, prefix) and std.mem.endsWith(u8, e.name, ".test")) try names.append(a, e.name);
        }
        if (names.items.len == 0) {
            try err.print("ztk test: no file *.test in {s}\n", .{proj.tests});
            return 1;
        }
    }
    const payload = ztcl.zipwrite.write(a, entries.items, false) catch |e| switch (e) {
        error.TooLarge => {
            try err.writeAll("ztk test: the files of the project are too large for a payload\n");
            return 1;
        },
        error.OutOfMemory => return error.OutOfMemory,
    };
    const tcl = proj.tcl orelse ztcl.interp.TclVersion.host_default;
    var sum: Counts = .{};
    var bad: u32 = 0;
    for (names.items) |name| {
        const data = for (entries.items) |e| {
            if (std.mem.eql(u8, e.name, name)) break e.data;
        } else "";
        const lines: u64 = switch (try ztcl.scriptallow.parse(a, data)) {
            .ok => |req| req.allow,
            .err => |e| {
                try out.print("{s}:{d}: {s}\n", .{ name, e.line, e.msg });
                bad += 1;
                continue;
            },
        };
        if (!try within(a, out, name, lines, proj_bits)) {
            bad += 1;
            continue;
        }
        // A line of the file asks; the user gives with --allow. The key
        // allow of the project is the most a file can get, not consent.
        if (!try consented(a, out, name, lines, given)) {
            bad += 1;
            continue;
        }
        const c = try runFile(gpa, io, payload, tcl, name, given | lines, grants, loader, out) orelse {
            bad += 1;
            try out.flush();
            continue;
        };
        try out.print("{s}:\tTotal\t{d}\tPassed\t{d}\tSkipped\t{d}\tFailed\t{d}\n", .{ name, c.total, c.passed, c.skipped, c.failed });
        try out.flush();
        inline for (.{ "total", "passed", "skipped", "failed" }) |f| @field(sum, f) += @field(c, f);
    }
    if (names.items.len > 1) {
        try out.print("all:\tTotal\t{d}\tPassed\t{d}\tSkipped\t{d}\tFailed\t{d}", .{ sum.total, sum.passed, sum.skipped, sum.failed });
        if (bad > 0) try out.print("\tfiles with an error\t{d}", .{bad});
        try out.writeAll("\n");
    }
    return if (sum.failed == 0 and bad == 0) 0 else 1;
}

/// Whether the capabilities of the lines "#: allow" of a file are given
/// with --allow; prints the others. A file of the project cannot give
/// itself a capability that the user did not name.
fn consented(a: Allocator, w: *Io.Writer, what: []const u8, bits: u64, given: u64) !bool {
    const extra = bits & ~given;
    if (extra == 0) return true;
    var names: std.ArrayList(u8) = .empty;
    inline for (comptime std.enums.values(ztcl.interp.Capability)) |c| {
        const bit: u64 = @backingInt(c);
        if (bit != 0 and std.math.isPowerOfTwo(bit) and extra & bit != 0) {
            if (names.items.len > 0) try names.append(a, ',');
            try names.appendSlice(a, @tagName(c));
        }
    }
    try w.print("ztk test: {s}: the file asks for {s}: run ztk test --allow {s} to give it\n", .{ what, names.items, names.items });
    return false;
}

/// The bits of the names of the key allow, or null with an unknown name.
fn bitsOf(allow: []const []const u8) ?u64 {
    var bits: u64 = 0;
    for (allow) |n| {
        const t = std.mem.trim(u8, n, " \t");
        if (grantOf(t) != null) continue;
        bits |= ztcl.interp.Capability.parse(t) orelse return null;
    }
    return bits;
}

/// The grants of ztk that a test can get, as the run of a program takes
/// them: `hotkey`, `webview`, and `chromium`, which has the webview too
/// (ztk#2364).
pub const Grants = struct {
    hotkey: bool = false,
    webview: bool = false,
    chromium: bool = false,

    fn add(g: *Grants, o: Grants) void {
        g.hotkey = g.hotkey or o.hotkey;
        g.webview = g.webview or o.webview;
        g.chromium = g.chromium or o.chromium;
    }
};

fn grantOf(name: []const u8) ?Grants {
    if (std.mem.eql(u8, name, "hotkey")) return .{ .hotkey = true };
    if (std.mem.eql(u8, name, "webview")) return .{ .webview = true };
    if (std.mem.eql(u8, name, "chromium")) return .{ .webview = true, .chromium = true };
    return null;
}

/// The grants of the names of `allow`.
fn grantsOf(allow: []const []const u8) Grants {
    var g: Grants = .{};
    for (allow) |n| if (grantOf(std.mem.trim(u8, n, " \t"))) |x| g.add(x);
    return g;
}

/// True when each capability of `bits` is in `allowed`. Else it prints
/// the others, with `what` (--allow or the name of the file).
fn within(a: Allocator, w: *Io.Writer, what: []const u8, bits: u64, allowed: u64) !bool {
    const extra = bits & ~allowed;
    if (extra == 0) return true;
    var names: std.ArrayList(u8) = .empty;
    inline for (comptime std.enums.values(ztcl.interp.Capability)) |c| {
        const bit: u64 = @backingInt(c);
        if (bit != 0 and std.math.isPowerOfTwo(bit) and extra & bit != 0) {
            if (names.items.len > 0) try names.append(a, ',');
            try names.appendSlice(a, @tagName(c));
        }
    }
    const one = std.mem.indexOfScalar(u8, names.items, ',') == null;
    try w.print("ztk test: {s}: the {s} {s} {s} not in the key allow of ztcl.project\n", .{ what, if (one) "capability" else "capabilities", names.items, if (one) "is" else "are" });
    return false;
}

fn counts(text: []const u8) !Counts {
    return countsWith(text, 0);
}

fn countsWith(text: []const u8, grants: u64) !Counts {
    return countsGrants(text, grants, .{});
}

fn countsGrants(text: []const u8, grants: u64, ztk_grants: Grants) !Counts {
    var out_buf: [8192]u8 = undefined;
    var out: Io.Writer = .fixed(&out_buf);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const payload = try ztcl.zipwrite.write(arena.allocator(), &.{
        .{ .name = "lib/x.tcl", .data = "proc twice {n} { expr {2 * $n} }" },
        .{ .name = "tests/x.test", .data = text },
    }, false);
    return (try runFile(std.testing.allocator, std.testing.io, payload, ztcl.interp.TclVersion.host_default, "tests/x.test", grants, ztk_grants, false, &out)) orelse error.TestUnexpectedResult;
}

test "ztk test: a file with widgets, the project, and the counts of each kind" {
    const c = try counts(
        \\source [file join [file dirname [info script]] .. lib x.tcl]
        \\test twice-1 {} -body { twice 2 } -result 4
        \\test button-1 {} -body { button .b -text Hi; pack .b; update; winfo ismapped .b } -result 1
        \\test button-2 {} -body { .b cget -text } -result Ho
        \\test off-1 {} -constraints off -body { twice 3 } -result 6
        \\test err-1 {} -body { error boom } -returnCodes error -result boom
    );
    try std.testing.expectEqual(Counts{ .total = 5, .passed = 3, .skipped = 1, .failed = 1 }, c);
}

test "ztk test: an error of the file gives no counts" {
    try std.testing.expectError(error.TestUnexpectedResult, counts("test a-1 {} -body { list } -result {}\nnosuchcommand"));
}

test "ztk test: the file has no capability of the host" {
    const c = try counts(
        \\test file-1 {} -body { catch {open /etc/passwd} } -result 1
        \\test exec-1 {} -body { llength [info commands exec] } -result 0
        \\test socket-1 {} -body { llength [info commands socket] } -result 0
    );
    try std.testing.expectEqual(Counts{ .total = 3, .passed = 3 }, c);
}

test "ztk test: a grant gives the file the commands of a capability" {
    const t1 = "test audio-1 {} -body { llength [info commands ztcl::audio] } -result 1";
    try std.testing.expectEqual(Counts{ .total = 1, .failed = 1 }, try counts(t1));
    try std.testing.expectEqual(Counts{ .total = 1, .passed = 1 }, try countsWith(t1, @backingInt(ztcl.interp.Capability.audio)));
}

test "ztk test: a grant of random gives the bytes of the system, and no grant gives none (ztk#2551)" {
    const t1 =
        \\test random-1 {two calls differ} -body {
        \\    package require ztcl::crypto
        \\    set a [ztcl::crypto random 32]
        \\    list [string length $a] [expr {$a ne [ztcl::crypto random 32]}]
        \\} -result {32 1}
    ;
    try std.testing.expectEqual(Counts{ .total = 1, .failed = 1 }, try counts(t1));
    try std.testing.expectEqual(Counts{ .total = 1, .passed = 1 }, try countsWith(t1, @backingInt(ztcl.interp.Capability.random)));
}

test "ztk test: a grant of clock gives the file the clock of the system (ztk#2357)" {
    const t1 = "test clock-1 {} -body { expr {[clock milliseconds] > 0} } -result 1";
    try std.testing.expectEqual(Counts{ .total = 1, .passed = 1 }, try countsWith(t1, @backingInt(ztcl.interp.Capability.clock)));
}

test "ztk test: a grant of file gives the file commands the paths of the host" {
    const t1 = "test file-1 {} -body { file isdirectory [pwd] } -result 1";
    try std.testing.expectEqual(Counts{ .total = 1, .passed = 1 }, try countsWith(t1, @backingInt(ztcl.interp.Capability.file)));
}

test "ztk test: a grant must be in the key allow of the project" {
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    const audio: u64 = @backingInt(ztcl.interp.Capability.audio);
    const exec: u64 = @backingInt(ztcl.interp.Capability.exec);
    try std.testing.expect(try within(std.testing.allocator, &w, "--allow", audio, audio | exec));
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expect(!try within(arena.allocator(), &w, "--allow", audio | exec, audio));
    try std.testing.expectEqualStrings("ztk test: --allow: the capability exec is not in the key allow of ztcl.project\n", w.buffered());
}

test "ztk test: a grant of ztk reaches the app of the file (ztk#2364)" {
    const t1 = "test hotkey-1 {} -body { catch {ztk::hotkey add <Control-a> {}} m; string match *grant* $m } -result 0";
    try std.testing.expectEqual(Counts{ .total = 1, .failed = 1 }, try counts(t1));
    try std.testing.expectEqual(Counts{ .total = 1, .passed = 1 }, try countsGrants(t1, 0, .{ .hotkey = true }));
}

test "ztk test: the names of the key allow are capabilities and grants" {
    try std.testing.expectEqual(@backingInt(ztcl.interp.Capability.clock), bitsOf(&.{ "clock", "webview" }).?);
    try std.testing.expect(bitsOf(&.{"nosuch"}) == null);
    const g = grantsOf(&.{ "clock", "chromium", " hotkey" });
    try std.testing.expect(g.hotkey and g.webview and g.chromium);
}

test "ztk test: a line #: allow of a file gives nothing that --allow does not give" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "ztcl.project", .data = "format 1\nkind app\nname t\nversion 0.1.0\nmain main.tcl\nallow {exec}\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "main.tcl", .data = "" });
    try tmp.dir.createDirPath(io, "tests");
    try tmp.dir.writeFile(io, .{ .sub_path = "tests/x.test", .data = "#: allow exec\ntest exec-1 {} -body { llength [info commands exec] } -result 1\n" });
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var env: std.process.Environ.Map = .init(std.testing.allocator);
    defer env.deinit();
    var out_buf: [2048]u8 = undefined;
    var err_buf: [2048]u8 = undefined;
    var out: Io.Writer = .fixed(&out_buf);
    var err: Io.Writer = .fixed(&err_buf);
    try std.testing.expectEqual(@as(u8, 1), try run(io, std.testing.allocator, arena.allocator(), tmp.dir, &env, &.{}, &out, &err));
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "--allow exec") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "Passed") == null);
    // With --allow exec the user gives it.
    out = .fixed(&out_buf);
    try std.testing.expectEqual(@as(u8, 0), try run(io, std.testing.allocator, arena.allocator(), tmp.dir, &env, &.{ "--allow", "exec" }, &out, &err));
}
