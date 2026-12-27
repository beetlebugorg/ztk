//! The long run of the damaged pictures and fonts, one process for each
//! file, so a crash of one file does not hide the next one.
//!
//!   zig build damaged -- [--seeds N] [--from N] [--jobs N] [--mb N]
//!                        [--seconds N] [--only TEXT] [--keep DIR]
//!   zig build damaged -- --write DIR
//!
//! The run reads each file of the small set (`src/tests/damaged_files.zig`),
//! then N files with changes by chance of each right file, with the seeds
//! from --from on: the same seed gives the same file. Each file runs in
//! a process of its own with a limit of the address space (--mb, 2048) and
//! of the time (--seconds, 5). A file fails when its process ends by a
//! signal, by the time, or with a wrong answer. A file that fails is
//! written to --keep. --write only writes the small set.
//!
//! The exit status is 0 when no file failed, 1 when one did, and 2 on a
//! wrong call.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const damaged = @import("ztk").damaged;
const Io = std.Io;

const usage =
    \\usage: damaged [--seeds N] [--from N] [--jobs N] [--mb N] [--seconds N]
    \\               [--only TEXT] [--keep DIR]
    \\       damaged --write DIR
    \\
;

const Opts = struct {
    seeds: usize = 0,
    from: u64 = 0,
    jobs: usize = 2,
    mb: u64 = 2048,
    seconds: u32 = 5,
    only: []const u8 = "",
    keep: []const u8 = "damaged-out",
    write: bool = false,
};

extern "c" fn alarm(seconds: c_uint) c_uint;

/// The child: reads one file under the limits, and prints the most memory
/// that the reader had in use. The status is 0 for a file that the reader
/// took and 10 for one that it refused.
fn child(io: Io, gpa: std.mem.Allocator, kind: []const u8, path: []const u8, mb: u64, seconds: u32) !u8 {
    const bytes = try Io.Dir.cwd().readFileAlloc(io, path, gpa, .unlimited);
    const lim: std.c.rlimit = .{ .cur = mb << 20, .max = mb << 20 };
    _ = std.c.setrlimit(.AS, &lim);
    _ = alarm(seconds);
    var l: damaged.Limited = .{ .child = gpa, .limit = std.math.maxInt(usize) };
    const got = damaged.run(l.allocator(), std.meta.stringToEnum(damaged.Kind, kind) orelse return 2, bytes, damaged.max_work);
    var buf: [128]u8 = undefined;
    var w = Io.File.stdout().writerStreaming(io, &buf);
    try w.interface.print("{d}\n", .{l.peak >> 10});
    try w.interface.flush();
    if (l.used != 0) return 11;
    return if (got) 0 else 10;
}

const Job = struct { file: usize, seed: ?u64 };

const Run = struct {
    io: Io,
    gpa: std.mem.Allocator,
    o: Opts,
    self: []const u8,
    files: []const damaged.File,
    jobs: []const Job,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(usize) = .init(0),
    lock: Io.Mutex = .init,

    fn worker(r: *Run, no: usize) void {
        while (true) {
            const i = r.next.fetchAdd(1, .monotonic);
            if (i >= r.jobs.len) return;
            r.one(no, r.jobs[i]) catch |e| {
                std.debug.print("damaged: {s}\n", .{@errorName(e)});
                _ = r.failed.fetchAdd(1, .monotonic);
            };
        }
    }

    fn one(r: *Run, no: usize, j: Job) !void {
        var arena_state = std.heap.ArenaAllocator.init(r.gpa);
        defer arena_state.deinit();
        const a = arena_state.allocator();
        const f = r.files[j.file];
        const bytes = if (j.seed) |s| try damaged.mutate(a, f.bytes, s) else f.bytes;
        const name = if (j.seed) |s| try std.fmt.allocPrint(a, "{s}-seed-{d}", .{ f.name, s }) else f.name;
        const dir = Io.Dir.cwd();
        const path = try std.fmt.allocPrint(a, "{s}/job-{d}", .{ r.o.keep, no });
        try dir.writeFile(r.io, .{ .sub_path = path, .data = bytes });
        const from = Io.Clock.awake.now(r.io).toMilliseconds();
        const res = try std.process.run(a, r.io, .{ .argv = &.{ r.self, "--child", @tagName(f.kind), path, try std.fmt.allocPrint(a, "{d}", .{r.o.mb}), try std.fmt.allocPrint(a, "{d}", .{r.o.seconds}) } });
        const ms = Io.Clock.awake.now(r.io).toMilliseconds() - from;
        const want: files_want = if (j.seed == null) f.want else .any;
        const why: []const u8 = switch (res.term) {
            .exited => |c| switch (c) {
                0 => if (want == .bad) "a bad file was read" else "",
                10 => if (want == .ok) "a right file was refused" else "",
                11 => "memory was not freed",
                else => try std.fmt.allocPrint(a, "status {d}", .{c}),
            },
            .signal => |s| if (s == .ALRM) "over the time" else try std.fmt.allocPrint(a, "signal {s}", .{@tagName(s)}),
            else => "no status",
        };
        const kb = std.mem.trim(u8, res.stdout, "\n");
        if (why.len == 0 and (j.seed != null)) return;
        r.lock.lockUncancelable(r.io);
        defer r.lock.unlock(r.io);
        var buf: [4096]u8 = undefined;
        var w = Io.File.stdout().writerStreaming(r.io, &buf);
        w.interface.print("{s}\t{s}\t{d} B\t{d} ms\t{s} KB\n", .{ if (why.len > 0) why else "ok", name, bytes.len, ms, if (kb.len > 0) kb else "?" }) catch {};
        if (why.len > 0) {
            // The lines of the trap: the message and the first places.
            var lines = std.mem.splitScalar(u8, res.stderr, '\n');
            var n: usize = 0;
            while (lines.next()) |line| if (std.mem.indexOf(u8, line, "panic") != null or std.mem.indexOf(u8, line, ".zig:") != null) {
                w.interface.print("    {s}\n", .{line}) catch {};
                n += 1;
                if (n == 5) break;
            };
        }
        w.interface.flush() catch {};
        if (why.len == 0) return;
        _ = r.failed.fetchAdd(1, .monotonic);
        try dir.writeFile(r.io, .{ .sub_path = try std.fmt.allocPrint(a, "{s}/{s}", .{ r.o.keep, name }), .data = bytes });
    }
};

const files_want = @FieldType(damaged.File, "want");

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    if (args.len == 6 and std.mem.eql(u8, args[1], "--child")) {
        return child(io, init.gpa, args[2], args[3], try std.fmt.parseInt(u64, args[4], 10), try std.fmt.parseInt(u32, args[5], 10));
    }
    var o: Opts = .{};
    var i: usize = 1;
    while (i + 1 < args.len) : (i += 2) {
        const v = args[i + 1];
        const name = args[i];
        if (std.mem.eql(u8, name, "--seeds")) o.seeds = try std.fmt.parseInt(usize, v, 10) else if (std.mem.eql(u8, name, "--from")) o.from = try std.fmt.parseInt(u64, v, 10) else if (std.mem.eql(u8, name, "--jobs")) o.jobs = try std.fmt.parseInt(usize, v, 10) else if (std.mem.eql(u8, name, "--mb")) o.mb = try std.fmt.parseInt(u64, v, 10) else if (std.mem.eql(u8, name, "--seconds")) o.seconds = try std.fmt.parseInt(u32, v, 10) else if (std.mem.eql(u8, name, "--only")) o.only = v else if (std.mem.eql(u8, name, "--keep")) o.keep = v else if (std.mem.eql(u8, name, "--write")) {
            o.keep = v;
            o.write = true;
        } else break;
    }
    if (i != args.len or o.jobs == 0) {
        std.debug.print("{s}", .{usage});
        return 2;
    }
    // The small set, and a font of the package with its large lookups.
    const all = try std.mem.concat(a, damaged.File, &.{ try damaged.small(a, damaged.jpeg, damaged.jpeg_prog), &.{.{ .name = "font-inter", .kind = .font, .bytes = damaged.inter, .want = .ok }} });
    try Io.Dir.cwd().createDirPath(io, o.keep);
    if (o.write) {
        for (all) |f| try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.allocPrint(a, "{s}/{s}", .{ o.keep, f.name }), .data = f.bytes });
        return 0;
    }
    var jobs: std.ArrayListUnmanaged(Job) = .empty;
    for (all, 0..) |f, k| if (std.mem.indexOf(u8, f.name, o.only) != null) try jobs.append(a, .{ .file = k, .seed = null });
    for (0..o.seeds) |n| for (all, 0..) |f, k| {
        if (f.want == .ok and std.mem.indexOf(u8, f.name, o.only) != null) try jobs.append(a, .{ .file = k, .seed = o.from + n });
    };
    var r: Run = .{ .io = io, .gpa = init.gpa, .o = o, .self = args[0], .files = all, .jobs = jobs.items };
    const threads = try a.alloc(std.Thread, o.jobs);
    for (threads, 0..) |*t, k| t.* = try std.Thread.spawn(.{}, Run.worker, .{ &r, k });
    for (threads) |t| t.join();
    for (0..o.jobs) |k| Io.Dir.cwd().deleteFile(io, try std.fmt.allocPrint(a, "{s}/job-{d}", .{ o.keep, k })) catch {};
    const failed = r.failed.load(.monotonic);
    std.debug.print("damaged: {d} files, {d} failed\n", .{ jobs.items.len, failed });
    return if (failed > 0) 1 else 0;
}
