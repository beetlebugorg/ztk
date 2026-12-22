//! Stop signals while the program holds the console (ztk#2509). A child
//! process takes a fake console and sends signals to itself, and the
//! mode of that console is in memory that both processes see.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const linux = std.os.linux;
const t = std.testing;
const console = @import("../platform/console.zig");
const stopsignal = @import("../stopsignal.zig");

const text = 0;
const graphics = 1;

const Shared = extern struct {
    mode: u32 = text,
    /// The child sends itself a signal in the first change to text mode,
    /// before the mode changes.
    again: bool = false,
};

const Fake = struct {
    fn of(ctx: ?*anyopaque) *Shared {
        return @ptrCast(@alignCast(ctx.?));
    }
    fn activeVt(_: ?*anyopaque, buf: []u8) ?[]const u8 {
        @memcpy(buf[0..4], "tty3");
        return buf[0..4];
    }
    fn ownTty(_: ?*anyopaque, buf: []u8) ?[]const u8 {
        @memcpy(buf[0..9], "/dev/tty3");
        return buf[0..9];
    }
    fn open(_: ?*anyopaque, _: []const u8) ?i32 {
        return 1000;
    }
    fn getMode(ctx: ?*anyopaque, _: i32) ?u32 {
        return of(ctx).mode;
    }
    fn setMode(ctx: ?*anyopaque, _: i32, mode: u32) bool {
        const s = of(ctx);
        if (mode == text and s.again) {
            s.again = false;
            _ = linux.tkill(linux.gettid(), .TERM);
        }
        s.mode = mode;
        return true;
    }
    fn close(_: ?*anyopaque, _: i32) void {}
};

const End = struct { status: u32, mode: u32 };

/// Runs a child that takes the console and sends itself `signals`.
/// `stats` is the case with ZTK_FRAME_STATS.
fn run(stats: bool, again: bool, signals: []const linux.SIG) !End {
    const page = try std.posix.mmap(null, std.heap.pageSize(), .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED, .ANONYMOUS = true }, -1, 0);
    defer std.posix.munmap(page);
    const s: *Shared = @ptrCast(page.ptr);
    s.* = .{ .again = again };
    const pid: i32 = @intCast(@as(isize, @bitCast(linux.fork())));
    if (pid == 0) {
        // The runner of the tests can ignore a signal, and an ignored one
        // gets no handler of the console.
        const default: linux.Sigaction = .{ .handler = .{ .handler = linux.SIG.DFL }, .mask = linux.sigemptyset(), .flags = 0 };
        _ = linux.sigaction(.TERM, &default, null);
        _ = linux.sigaction(.INT, &default, null);
        const host: console.Host = .{ .ctx = s, .activeVt = Fake.activeVt, .ownTty = Fake.ownTty, .open = Fake.open, .getMode = Fake.getMode, .setMode = Fake.setMode, .close = Fake.close };
        var c: console.Console = .{ .host = &host };
        c.prepare(.{}, null) catch linux.exit_group(2);
        c.graphics() catch linux.exit_group(3);
        if (stats) stopsignal.setHandlers();
        for (signals) |sig| _ = linux.tkill(linux.gettid(), sig);
        linux.exit_group(4);
    }
    var raw: i32 = 0;
    _ = linux.waitpid(pid, &raw, 0);
    return .{ .status = @bitCast(raw), .mode = s.mode };
}

test "stop signals: the third one with ZTK_FRAME_STATS gives the console back (ztk#2509)" {
    for ([_][3]linux.SIG{ .{ .TERM, .TERM, .TERM }, .{ .INT, .INT, .INT }, .{ .TERM, .INT, .TERM } }) |three| {
        const end = try run(true, false, &three);
        try t.expect(linux.W.IFEXITED(end.status));
        try t.expectEqual(@as(u8, 128) + @as(u8, @intCast(@backingInt(three[2]))), linux.W.EXITSTATUS(end.status));
        try t.expectEqual(@as(u32, text), end.mode);
    }
    // One or two signals leave the process to its event loop.
    const two = try run(true, false, &.{ .TERM, .TERM });
    try t.expectEqual(@as(u8, 4), linux.W.EXITSTATUS(two.status));
    try t.expectEqual(@as(u32, graphics), two.mode);
}

test "stop signals: without ZTK_FRAME_STATS the first one gives the console back" {
    const end = try run(false, false, &.{ .TERM, .TERM, .TERM });
    try t.expect(linux.W.IFSIGNALED(end.status));
    try t.expectEqual(@as(u32, text), end.mode);
}

test "stop signals: a second one while the first gives the console back does not end the process before the text mode" {
    const end = try run(false, true, &.{.TERM});
    try t.expect(linux.W.IFSIGNALED(end.status));
    try t.expectEqual(@as(u32, text), end.mode);
}
