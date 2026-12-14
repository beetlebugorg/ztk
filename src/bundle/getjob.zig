//! `ztk::get` (ztk#1900): the download of a package of `ztk get` from a
//! script, such as `chromium-codecs` when a page asks for H.264.
//!
//! `ztk::priv::get_start NAME` starts a thread that runs the install of
//! `ztk get NAME` (getcmd.zig), with the same manifest, signature, and
//! checks, and gives the id of the job. `ztk::priv::get_poll ID` gives
//! `running`, or `ok FOLDER` or `error TEXT` once and forgets the job.
//! The Tcl part (`library/get.tcl`) polls with `after`, so the event loop
//! runs during the download. A download needs the grant `chromium` of
//! the embedder: each package is a part of the Chromium engine.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const packages = @import("packages.zig");
const getcmd = @import("getcmd.zig");
const Value = ztcl.Value;

const State = enum { running, ok, failed };

const Job = struct {
    id: u32,
    state: State = .running,
    /// The folder of the package, or the text of the error. Owned by
    /// the arena of the job.
    text: []const u8 = "",
    arena: std.heap.ArenaAllocator,
};

var mutex: std.atomic.Mutex = .unlocked;
var jobs: std.ArrayListUnmanaged(*Job) = .empty;
var next_id: u32 = 1;

fn lock() void {
    while (!mutex.tryLock()) std.atomic.spinLoopHint();
}

/// The variables of the environment that the install reads: the cache
/// of the user and the source of the releases.
const env_keys = .{ "HOME", "XDG_CACHE_HOME", "LOCALAPPDATA", "ZTK_PACKAGE_URL", "ZTK_PACKAGE_DOWNLOAD", "HTTPS_PROXY", "https_proxy" };

pub const script = @embedFile("../library/get.tcl");

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::priv::get_start", cmdStart);
    try it.register("ztk::priv::get_poll", cmdPoll);
    try it.register("ztk::priv::get_ci", cmdCi);
    _ = try it.eval(script);
}

fn fail(it: *ztcl.Interp, code: []const u8, comptime fmt: []const u8, args: anytype) ztcl.Error!Value {
    return it.failCode(code, fmt, args);
}

/// `ztk::priv::get_start NAME`
fn cmdStart(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::get name ?-command script?");
    const app = App.of(it);
    const name = try it.str(argv[1]);
    if (!app.chromium_allowed) return fail(it, "ZTK GET GRANT", "ztk::get: a download of a package needs a grant of the embedder (ztk --allow chromium)", .{});
    const spec = packages.parseSpec(name);
    if (packages.find(spec.name) == null) return fail(it, "ZTK GET UNKNOWN", "ztk::get: no package \"{s}\"", .{spec.name});
    if (comptime !builtin.link_libc) return fail(it, "ZTK GET UNSUPPORTED", "ztk::get: this system has no packages", .{});
    const io = app.io orelse return fail(it, "ZTK GET UNSUPPORTED", "ztk::get: this system has no packages", .{});
    const job = std.heap.page_allocator.create(Job) catch return error.OutOfMemory;
    job.* = .{ .id = 0, .arena = .init(std.heap.page_allocator) };
    const a = job.arena.allocator();
    const word = a.dupe(u8, name) catch return error.OutOfMemory;
    lock();
    job.id = next_id;
    next_id += 1;
    jobs.append(std.heap.page_allocator, job) catch {
        mutex.unlock();
        return error.OutOfMemory;
    };
    mutex.unlock();
    const t = std.Thread.spawn(.{}, run, .{ job, io, word }) catch {
        finish(job, .failed, "ztk::get: no thread for the download");
        return .{ .int = job.id };
    };
    t.detach();
    return .{ .int = job.id };
}

fn finish(job: *Job, state: State, text: []const u8) void {
    lock();
    defer mutex.unlock();
    job.text = text;
    job.state = state;
}

/// The thread of a job: the install of `ztk get NAME`.
fn run(job: *Job, io: std.Io, name: []const u8) void {
    const a = job.arena.allocator();
    var env: std.process.Environ.Map = .init(a);
    inline for (env_keys) |k| {
        if (std.c.getenv(k)) |v| env.put(k, std.mem.span(v)) catch {};
    }
    var out: std.Io.Writer.Allocating = .init(a);
    var err: std.Io.Writer.Allocating = .init(a);
    const target = packages.hostTarget() orelse return finish(job, .failed, "ztk::get: this system has no packages");
    const code = getcmd.get(io, a, &env, target, packages.parseSpec(name), false, &out.writer, &err.writer) catch |e| return finish(job, .failed, @errorName(e));
    if (code != 0) {
        const msg = std.mem.trim(u8, err.written(), " \n");
        return finish(job, .failed, if (std.mem.startsWith(u8, msg, "ztk get: ")) msg["ztk get: ".len..] else msg);
    }
    // The last line is "NAME VERSION: installed FOLDER".
    const text = std.mem.trimEnd(u8, out.written(), "\n");
    const line = text[if (std.mem.lastIndexOfScalar(u8, text, '\n')) |i| i + 1 else 0..];
    const mark = ": installed ";
    const folder = if (std.mem.indexOf(u8, line, mark)) |i| line[i + mark.len ..] else line;
    finish(job, .ok, folder);
}

/// `ztk::priv::get_ci`: 1 when the variable CI of the environment is set,
/// as in a run of CI, where the offers of a download show no dialog.
fn cmdCi(_: *ztcl.Interp, _: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (comptime !builtin.link_libc) return .{ .int = 0 };
    const v = std.c.getenv("CI") orelse return .{ .int = 0 };
    return .{ .int = @intFromBool(std.mem.span(v).len > 0) };
}

/// `ztk::priv::get_poll ID`
fn cmdPoll(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::priv::get_poll id");
    const id = try it.int(argv[1]);
    lock();
    const i = for (jobs.items, 0..) |j, k| {
        if (j.id == id) break k;
    } else {
        mutex.unlock();
        return fail(it, "ZTK GET JOB", "ztk::get: no job {d}", .{id});
    };
    const job = jobs.items[i];
    if (job.state == .running) {
        mutex.unlock();
        return .{ .str = "running" };
    }
    _ = jobs.orderedRemove(i);
    mutex.unlock();
    defer {
        job.arena.deinit();
        std.heap.page_allocator.destroy(job);
    }
    const a = it.alloc();
    const words = [_]Value{ .{ .str = if (job.state == .ok) "ok" else "error" }, .{ .str = try a.dupe(u8, job.text) } };
    return try ztcl.value.newList(a, &words);
}
