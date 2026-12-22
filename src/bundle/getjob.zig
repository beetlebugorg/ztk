//! `ztk::get` (ztk#1900): the download of a package of `ztk get` from a
//! script, such as `chromium-codecs` when a page asks for H.264.
//!
//! `ztk::priv::get_start NAME` starts a thread that runs the install of
//! `ztk get NAME` (getcmd.zig), with the same manifest, signature, and
//! checks, and gives the id of the job. `ztk::priv::get_poll ID` gives
//! `running`, or `ok FOLDER` or `error TEXT` once and forgets the job.
//! `ztk::get` polls with `after`, so the event loop runs during the
//! download. `ztk::webview::offerCodecs` and `ztk::webview::offerEngine`
//! ask the user with `tk_messageBox`, show a window with a progress bar,
//! and download with `ztk::get -command`. A download needs the grant `chromium` of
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
const Io = std.Io;

/// A web build has no thread and no key of the packages, also when a
/// package of native commands links a libc into it.
const has_packages = builtin.link_libc and !builtin.cpu.arch.isWasm();

const State = enum { running, ok, failed };

const Job = struct {
    id: u32,
    /// A job of the update on its own: no script polls it, so its thread
    /// frees it at the end.
    quiet: bool = false,
    /// A check that the release has this target, with no download of the
    /// package. It ends with `ok yes`, `ok no`, or an error.
    check: bool = false,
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

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::get", cmdGet);
    try it.register("ztk::priv::get_tick", cmdTick);
    try it.register("ztk::priv::get_start", cmdStart);
    try it.register("ztk::priv::get_poll", cmdPoll);
    try it.register("ztk::priv::get_offerchecked", cmdOfferChecked);
    try it.register("ztk::webview::offerCodecs", cmdOfferCodecs);
    try it.register("ztk::webview::offerEngine", cmdOfferEngine);
    try it.register("ztk::priv::get_offerdone", cmdOfferDone);
    try it.register("ztk::webview::engineUpdates", cmdUpdates);
    _ = try it.eval("namespace eval " ++ state_ns ++ " {variable asked {}; variable spec; array set spec {chromium chromium chromium-codecs chromium-codecs}}");
}

fn fail(it: *ztcl.Interp, code: []const u8, comptime fmt: []const u8, args: anytype) ztcl.Error!Value {
    return it.failCode(code, fmt, args);
}

/// `ztk::get NAME ?-command SCRIPT?`: with -command it returns at once,
/// and `ztk::priv::get_tick` polls the job each 100 ms from a timer; with
/// no -command it waits in the event loop (`vwait` on a timer) and gives
/// the folder or raises the error.
fn cmdGet(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const usage = "ztk::get name ?-command script?";
    if (argv.len != 2 and argv.len != 4) return it.wrongArgs(usage);
    if (argv.len == 4 and !std.mem.eql(u8, try it.str(argv[2]), "-command")) return it.wrongArgs(usage);
    const idv = try cmdStart(it, argv[0..2], null);
    const id = idv.int;
    if (argv.len == 4) {
        const cmd = [_]Value{ .{ .str = "ztk::priv::get_tick" }, .{ .int = id }, argv[3] };
        const words = [_]Value{ .{ .str = "after" }, .{ .str = "100" }, try ztcl.value.newList(it.alloc(), &cmd) };
        _ = try it.evalWords(&words);
        return .{ .str = "" };
    }
    while (true) {
        const r = try poll(it, id);
        if (r) |done| {
            if (done.ok) return .{ .str = done.text };
            return it.failCode("ZTK GET FAILED", "{s}", .{done.text});
        }
        _ = try it.eval("after 50 {set ::ztk::priv::get_wake 1}; vwait ::ztk::priv::get_wake");
    }
}

/// `ztk::priv::get_tick ID SCRIPT`: the timer of `ztk::get -command`.
fn cmdTick(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("ztk::priv::get_tick id script");
    const id = try it.int(argv[1]);
    const a = it.alloc();
    const r = try poll(it, id) orelse {
        const words = [_]Value{ .{ .str = "after" }, .{ .str = "100" }, try ztcl.value.newList(a, argv[0..3]) };
        _ = try it.evalWords(&words);
        return .{ .str = "" };
    };
    const call = [_]Value{ .{ .str = if (r.ok) "ok" else "error" }, .{ .str = r.text } };
    const text = try std.fmt.allocPrint(a, "{s} {s}", .{ try it.str(argv[2]), try it.str(try ztcl.value.newList(a, &call)) });
    const g = [_]Value{ .{ .str = "uplevel" }, .{ .str = "#0" }, .{ .str = text } };
    _ = try it.evalWords(&g);
    return .{ .str = "" };
}

const Done = struct { ok: bool, text: []const u8 };

/// The end of job `id`, once, or null while it runs.
fn poll(it: *ztcl.Interp, id: i64) ztcl.Error!?Done {
    const v = try cmdPoll(it, &.{ .{ .str = "" }, .{ .int = id } }, null);
    const l = try it.list(v);
    if (l.len != 2) return null;
    return .{ .ok = std.mem.eql(u8, try it.str(l[0]), "ok"), .text = try it.str(l[1]) };
}

/// `ztk::priv::get_start NAME`
fn cmdStart(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::get name ?-command script?");
    const app = App.of(it);
    const name = try it.str(argv[1]);
    if (!app.chromium_allowed) return fail(it, "ZTK GET GRANT", "ztk::get: a download of a package needs a grant of the embedder (ztk --allow chromium)", .{});
    const spec = packages.parseSpec(name);
    if (packages.find(spec.name) == null) return fail(it, "ZTK GET UNKNOWN", "ztk::get: no package \"{s}\"", .{spec.name});
    if (comptime !has_packages) return fail(it, "ZTK GET UNSUPPORTED", "ztk::get: this system has no packages", .{});
    const io = app.io orelse return fail(it, "ZTK GET UNSUPPORTED", "ztk::get: this system has no packages", .{});
    const job = start(io, name, false, false) orelse return error.OutOfMemory;
    return .{ .int = job.id };
}

fn finish(job: *Job, state: State, text: []const u8) void {
    lock();
    if (job.quiet) {
        for (jobs.items, 0..) |j, k| if (j == job) {
            _ = jobs.orderedRemove(k);
            break;
        };
        mutex.unlock();
        job.arena.deinit();
        std.heap.page_allocator.destroy(job);
        return;
    }
    defer mutex.unlock();
    job.text = text;
    job.state = state;
}

/// Starts a job for the package spec `name`; null when no job starts.
fn start(io: std.Io, name: []const u8, quiet: bool, check: bool) ?*Job {
    const job = std.heap.page_allocator.create(Job) catch return null;
    job.* = .{ .id = 0, .quiet = quiet, .check = check, .arena = .init(std.heap.page_allocator) };
    const word = job.arena.allocator().dupe(u8, name) catch {
        job.arena.deinit();
        std.heap.page_allocator.destroy(job);
        return null;
    };
    lock();
    job.id = next_id;
    next_id += 1;
    jobs.append(std.heap.page_allocator, job) catch {
        mutex.unlock();
        job.arena.deinit();
        std.heap.page_allocator.destroy(job);
        return null;
    };
    mutex.unlock();
    const t = std.Thread.spawn(.{}, run, .{ job, io, word }) catch {
        finish(job, .failed, "ztk::get: no thread for the download");
        return job;
    };
    t.detach();
    return job;
}

// ---- The update on its own (ztk#1871) ----

/// Off after `ztk::webview::engineUpdates off`, for the rest of the run.
pub var updates_on: bool = true;
var update_checked: std.atomic.Value(bool) = .init(false);
/// The time between two checks of a newer release, in seconds.
pub const update_every: i64 = 24 * 3600;

/// Called at the create of a Chromium view: at most once a day, and once
/// for each run, a quiet job downloads the newest release of each
/// installed package of the engine. The new version loads at the next
/// start; the old one stays in the cache, so a failed download changes
/// no start. Never in CI, and only with the grant `chromium`.
pub fn autoUpdate(app: *App) void {
    if (comptime !has_packages) return;
    if (!updates_on or !app.chromium_allowed) return;
    if (std.c.getenv("CI")) |v| if (std.mem.span(v).len > 0) return;
    if (update_checked.swap(true, .acq_rel)) return;
    const io = app.io orelse return;
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var env: std.process.Environ.Map = .init(a);
    inline for (env_keys) |k| {
        if (std.c.getenv(k)) |v| env.put(k, std.mem.span(v)) catch {};
    }
    const target = packages.hostTarget() orelse return;
    const base = packages.Of(packages.find("chromium").?).cacheBase(a, &env) catch return;
    const stamp = std.fs.path.join(a, &.{ std.fs.path.dirname(base) orelse return, "last-update" }) catch return;
    const now: i64 = @intCast(@divFloor(Io.Clock.real.now(io).toNanoseconds(), std.time.ns_per_s));
    const last = Io.Dir.cwd().readFileAlloc(io, stamp, a, .limited(64)) catch "";
    if (!due(now, last)) return;
    const text = std.fmt.allocPrint(a, "{d}\n", .{now}) catch return;
    Io.Dir.cwd().writeFile(io, .{ .sub_path = stamp, .data = text }) catch return;
    inline for (.{ "chromium", "chromium-codecs" }) |n| {
        const vs = packages.installed(comptime packages.find(n).?, io, a, &env, target) catch &[_][]const u8{};
        if (vs.len > 0) _ = start(io, n, true, false);
    }
}

/// The thread of a job: the install of `ztk get NAME`, or the check of
/// its release.
fn run(job: *Job, io: std.Io, name: []const u8) void {
    const a = job.arena.allocator();
    var env: std.process.Environ.Map = .init(a);
    inline for (env_keys) |k| {
        if (std.c.getenv(k)) |v| env.put(k, std.mem.span(v)) catch {};
    }
    var out: std.Io.Writer.Allocating = .init(a);
    var err: std.Io.Writer.Allocating = .init(a);
    const target = packages.hostTarget() orelse return finish(job, .failed, "ztk::get: this system has no packages");
    if (job.check) {
        const r = getcmd.probe(io, a, &env, target, packages.parseSpec(name), &err.writer) catch |e| return finish(job, .failed, @errorName(e));
        if (r == .failed) return finish(job, .failed, std.mem.trim(u8, err.written(), " \n"));
        return finish(job, .ok, if (r == .found) "yes" else "no");
    }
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

/// 1 when the variable CI of the environment is set,
/// as in a run of CI, where the offers of a download show no dialog.
fn cmdCi(_: *ztcl.Interp, _: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (comptime !has_packages) return .{ .int = 0 };
    const v = std.c.getenv("CI") orelse return .{ .int = 0 };
    return .{ .int = @intFromBool(std.mem.span(v).len > 0) };
}

/// `ztk::webview::engineUpdates ?on|off?`
fn cmdUpdates(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len > 2) return it.wrongArgs("ztk::webview::engineUpdates ?on|off?");
    if (argv.len == 2) {
        const w = try it.str(argv[1]);
        updates_on = @import("../options.zig").parseBool(w) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{w});
    }
    return .{ .str = if (updates_on) "on" else "off" };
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

// ---- The offers of a package of the engine (ztk#1900, ztk#1871) ----
//
// The state is in Tcl variables, so a test can set it: `asked` has the
// packages that an offer asked for in this run, and `spec(PKG)` the word
// of `ztk::get` for each package (a test with a mirror of one release
// gives it a version, such as chromium@1.1.0).
const state_ns = "::ztk::priv::codecs";

/// The value of the Tcl expression or command `text`, or "" on an error.
fn evalOr(it: *ztcl.Interp, text: []const u8) []const u8 {
    const v = it.eval(text) catch return "";
    return it.str(v) catch "";
}

fn run3(it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
    return it.evalWords(words);
}

const Offer = struct {
    pkg: []const u8,
    title: []const u8,
    message: []const u8,
    detail: []const u8,
    after: []const u8,
    ask: bool = true,
    /// Check first that the release has this target.
    check: bool = false,
};

fn offer(it: *ztcl.Interp, parent: []const u8, o: Offer) ztcl.Error!Value {
    const asked = try it.list(try it.eval("set " ++ state_ns ++ "::asked"));
    for (asked) |x| if (std.mem.eql(u8, try it.str(x), o.pkg)) return .{ .str = "skipped" };
    // In CI no dialog shows, unless a test gave the answer of the next
    // dialog with `ztk::inject . dialog` (headless).
    const injected = (it.eval("info exists " ++ @import("../inject.zig").answer_var) catch Value{ .int = 0 });
    const has_answer = std.mem.eql(u8, it.str(injected) catch "0", "1");
    if (!has_answer and (try cmdCi(it, &.{}, null)).int != 0) return .{ .str = "skipped" };
    _ = try run3(it, &.{ .{ .str = "lappend" }, .{ .str = state_ns ++ "::asked" }, .{ .str = o.pkg } });
    if (o.check and startCheck(it, parent, o)) return .{ .str = "checking" };
    return dialog(it, parent, o);
}

/// Starts the check that the newest release of the package has this
/// target, and polls it with `after`. False when no check runs: with no
/// grant, or on a system with no packages, the offer goes on at once.
fn startCheck(it: *ztcl.Interp, parent: []const u8, o: Offer) bool {
    if (comptime !has_packages) return false;
    const app = App.of(it);
    if (!app.chromium_allowed or packages.hostTarget() == null) return false;
    const io = app.io orelse return false;
    const a = it.alloc();
    const spec = it.eval(std.fmt.allocPrint(a, "set " ++ state_ns ++ "::spec({s})", .{o.pkg}) catch return false) catch return false;
    const job = start(io, it.str(spec) catch return false, false, true) orelse return false;
    const fin = ztcl.value.newList(a, &.{ .{ .str = "ztk::priv::get_offerchecked" }, .{ .str = parent }, .{ .str = o.pkg }, .{ .str = o.title }, .{ .str = o.message }, .{ .str = o.detail }, .{ .str = o.after }, .{ .str = if (o.ask) "1" else "0" } }) catch return false;
    const tick = ztcl.value.newList(a, &.{ .{ .str = "ztk::priv::get_tick" }, .{ .int = job.id }, fin }) catch return false;
    _ = it.evalWords(&.{ .{ .str = "after" }, .{ .str = "100" }, tick }) catch return false;
    return true;
}

/// `ztk::priv::get_offerchecked PARENT PKG TITLE MESSAGE DETAIL AFTER ASK HOW TEXT`:
/// the end of the check of an offer. It shows the dialog only when the
/// release has the target.
fn cmdOfferChecked(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 10) return it.wrongArgs("ztk::priv::get_offerchecked parent pkg title message detail after ask how text");
    if (!std.mem.eql(u8, try it.str(argv[8]), "ok") or !std.mem.eql(u8, try it.str(argv[9]), "yes")) return .{ .str = "" };
    _ = try dialog(it, try it.str(argv[1]), .{
        .pkg = try it.str(argv[2]),
        .title = try it.str(argv[3]),
        .message = try it.str(argv[4]),
        .detail = try it.str(argv[5]),
        .after = try it.str(argv[6]),
        .ask = std.mem.eql(u8, try it.str(argv[7]), "1"),
    });
    return .{ .str = "" };
}

/// The question, the window with the progress bar, and the download.
fn dialog(it: *ztcl.Interp, parent: []const u8, o: Offer) ztcl.Error!Value {
    const a = it.alloc();
    if (o.ask) {
        const ans = try run3(it, &.{ .{ .str = "tk_messageBox" }, .{ .str = "-parent" }, .{ .str = parent }, .{ .str = "-type" }, .{ .str = "yesno" }, .{ .str = "-icon" }, .{ .str = "question" }, .{ .str = "-title" }, .{ .str = o.title }, .{ .str = "-message" }, .{ .str = o.message }, .{ .str = "-detail" }, .{ .str = o.detail } });
        if (!std.mem.eql(u8, try it.str(ans), "yes")) return .{ .str = "asked" };
    }
    const t = ".__ztk_codecs";
    _ = it.eval("destroy " ++ t) catch {};
    _ = try it.eval("toplevel " ++ t);
    _ = try run3(it, &.{ .{ .str = "wm" }, .{ .str = "title" }, .{ .str = t }, .{ .str = o.title } });
    _ = try run3(it, &.{ .{ .str = "ttk::label" }, .{ .str = t ++ ".l" }, .{ .str = "-text" }, .{ .str = try std.fmt.allocPrint(a, "Downloading the {s}...", .{o.title}) } });
    _ = try it.eval("ttk::progressbar " ++ t ++ ".p -mode indeterminate -length 280; pack " ++ t ++ ".l " ++ t ++ ".p -padx 16 -pady 8; " ++ t ++ ".p start");
    const spec = try run3(it, &.{ .{ .str = "set" }, .{ .str = try std.fmt.allocPrint(a, state_ns ++ "::spec({s})", .{o.pkg}) } });
    const done = try ztcl.value.newList(a, &.{ .{ .str = "ztk::priv::get_offerdone" }, .{ .str = t }, .{ .str = o.title }, .{ .str = o.after } });
    const get = try ztcl.value.newList(a, &.{ .{ .str = "ztk::get" }, spec, .{ .str = "-command" }, done });
    const caught = try run3(it, &.{ .{ .str = "catch" }, get, .{ .str = state_ns ++ "::msg" } });
    if ((try it.int(caught)) != 0) {
        const msg = try run3(it, &.{ .{ .str = "set" }, .{ .str = state_ns ++ "::msg" } });
        const call = try ztcl.value.newList(a, &.{ .{ .str = "error" }, msg });
        const script = try std.fmt.allocPrint(a, "{s} {s}", .{ try it.str(done), try it.str(call) });
        _ = try run3(it, &.{ .{ .str = "after" }, .{ .str = "idle" }, .{ .str = script } });
    }
    return .{ .str = "asked" };
}

/// `ztk::priv::get_offerdone T TITLE AFTER HOW TEXT`: the end of the
/// download of an offer.
fn cmdOfferDone(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 6) return it.wrongArgs("ztk::priv::get_offerdone t title after how text");
    _ = try run3(it, &.{ .{ .str = "destroy" }, argv[1] });
    const ok = std.mem.eql(u8, try it.str(argv[4]), "ok");
    _ = try run3(it, &.{ .{ .str = "tk_messageBox" }, .{ .str = "-type" }, .{ .str = "ok" }, .{ .str = "-icon" }, .{ .str = if (ok) "info" else "error" }, .{ .str = "-title" }, argv[2], .{ .str = "-message" }, .{ .str = if (ok) "The download is complete." else "The download failed." }, .{ .str = "-detail" }, if (ok) argv[3] else argv[5] });
    return .{ .str = "" };
}

/// `ztk::webview::offerCodecs W TYPE`
fn cmdOfferCodecs(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("ztk::webview::offerCodecs w type");
    const a = it.alloc();
    const w = try it.str(argv[1]);
    if (it.evalWords(&.{ argv[1], .{ .str = "engine" } })) |e| {
        if (std.mem.endsWith(u8, try it.str(e), " codecs")) return .{ .str = "installed" };
    } else |_| {}
    const top = evalOr(it, try std.fmt.allocPrint(a, "winfo toplevel {s}", .{w}));
    return offer(it, if (top.len > 0) top else ".", .{
        .pkg = "chromium-codecs",
        .title = "Video codecs",
        .message = "This page plays video in a format that needs the codecs H.264 and AAC.",
        .detail = try std.fmt.allocPrint(a, "Download the Chromium engine with these codecs? The app uses it from its next start. ({s})", .{try it.str(argv[2])}),
        .after = "Start the app again to play this video.",
        .check = true,
    });
}

/// `ztk::webview::offerEngine W ?-ask BOOLEAN?`
fn cmdOfferEngine(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const usage = "ztk::webview::offerEngine w ?-ask boolean?";
    if (argv.len != 2 and argv.len != 4) return it.wrongArgs(usage);
    var ask = true;
    if (argv.len == 4) {
        if (!std.mem.eql(u8, try it.str(argv[2]), "-ask")) return it.wrongArgs(usage);
        const word = try it.str(argv[3]);
        ask = @import("../options.zig").parseBool(word) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{word});
    }
    const a = it.alloc();
    const reason = if (it.evalWords(&.{ argv[1], .{ .str = "engine" }, .{ .str = "-reason" } })) |r| try it.str(r) else |_| "";
    if (std.mem.indexOf(u8, reason, "not installed") == null) return .{ .str = "installed" };
    const top = evalOr(it, try std.fmt.allocPrint(a, "winfo toplevel {s}", .{try it.str(argv[1])}));
    return offer(it, if (top.len > 0) top else ".", .{
        .pkg = "chromium",
        .title = "Chromium engine",
        .message = "This app shows its pages with the Chromium engine. This computer does not have it.",
        .detail = "Download it? It is about 120 MB. The app uses it from its next start, and until then it uses the web view of the system.",
        .after = "Start the app again to use the Chromium engine.",
        .ask = ask,
    });
}

/// True when the check of a newer release is due: no time of the last
/// check, a day since it, or a time in the future (a changed clock).
fn due(now: i64, last: []const u8) bool {
    const then = std.fmt.parseInt(i64, std.mem.trim(u8, last, " \n"), 10) catch return true;
    return now - then >= update_every or now < then;
}

test "getjob: the check of an update is due once a day" {
    try std.testing.expect(due(1000, ""));
    try std.testing.expect(due(1000, "junk"));
    try std.testing.expect(!due(1000 + update_every - 1, "1000\n"));
    try std.testing.expect(due(1000 + update_every, "1000\n"));
    try std.testing.expect(due(500, "1000"));
}
