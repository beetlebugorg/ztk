//! Ends the wait of the loop when a channel with a handler of `fileevent`
//! becomes ready (ztk#2412). The wait of the backend polls only its own
//! descriptors, so a helper thread polls the descriptors of the channels
//! and calls the wake of the backend.
//!
//! The main thread calls `arm` with the descriptors before each wait and
//! `disarm` after it. Each call changes the list under a lock, adds 1 to
//! a generation, and signals a control descriptor. The thread copies the
//! list and polls it with the control descriptor. When a channel is
//! ready and the generation is the one that it copied, it marks the list
//! done and wakes the backend once. A done list polls only the control
//! descriptor, so a channel that stays ready gives no more wakes until
//! the next `arm`. A wake that comes late, after a `disarm`, ends one
//! wait early, and the loop then waits again.
//!
//! Windows and the browser have no wake descriptor: `init` gives null
//! there, and the loop keeps its poll of 5 ms.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const wake_mod = @import("sys/wake.zig");
const Wake = wake_mod.Wake;

/// The most descriptors that the thread polls. A loop with more keeps
/// its poll of 5 ms.
pub const max = 64;

pub const Want = struct { fd: i32, read: bool, write: bool };

const is_linux = builtin.os.tag == .linux;
const Poll = if (is_linux) std.os.linux.pollfd else std.c.pollfd;
const IN: i16 = if (is_linux) std.os.linux.POLL.IN else std.c.POLL.IN;
const OUT: i16 = if (is_linux) std.os.linux.POLL.OUT else std.c.POLL.OUT;

// The browser and freestanding targets have no std.Thread.
const Thread = if (wake_mod.supported) std.Thread else void;

pub const ChanWake = struct {
    ctl: Wake,
    thread: Thread,
    wake: *const fn (ctx: ?*anyopaque) void,
    ctx: ?*anyopaque,
    lock: std.atomic.Mutex = .unlocked,
    // Under `lock`:
    wants: [max]Want = undefined,
    len: usize = 0,
    armed: bool = false,
    gen: u64 = 0,
    quit: bool = false,

    /// A new helper thread that calls `wake(ctx)`, or null when the
    /// system has no wake descriptor or no thread.
    pub fn init(gpa: std.mem.Allocator, wake: *const fn (ctx: ?*anyopaque) void, ctx: ?*anyopaque) ?*ChanWake {
        if (comptime !wake_mod.supported) return null;
        const ctl = Wake.init() orelse return null;
        const cw = gpa.create(ChanWake) catch {
            ctl.deinit();
            return null;
        };
        cw.* = .{ .ctl = ctl, .thread = undefined, .wake = wake, .ctx = ctx };
        cw.thread = std.Thread.spawn(.{}, run, .{cw}) catch {
            ctl.deinit();
            gpa.destroy(cw);
            return null;
        };
        return cw;
    }

    pub fn deinit(cw: *ChanWake, gpa: std.mem.Allocator) void {
        if (comptime !wake_mod.supported) return;
        cw.hold();
        cw.quit = true;
        cw.lock.unlock();
        cw.ctl.signal();
        cw.thread.join();
        cw.ctl.deinit();
        gpa.destroy(cw);
    }

    fn hold(cw: *ChanWake) void {
        while (!cw.lock.tryLock()) std.atomic.spinLoopHint();
    }

    /// Polls `wants` until the next `disarm`. Gives false when the list is
    /// too long: the caller keeps its own poll then.
    pub fn arm(cw: *ChanWake, wants: []const Want) bool {
        if (wants.len > max) return false;
        cw.hold();
        @memcpy(cw.wants[0..wants.len], wants);
        cw.len = wants.len;
        cw.armed = true;
        cw.gen +%= 1;
        cw.lock.unlock();
        cw.ctl.signal();
        return true;
    }

    pub fn disarm(cw: *ChanWake) void {
        cw.hold();
        const was = cw.armed;
        cw.armed = false;
        cw.gen +%= 1;
        cw.lock.unlock();
        if (was) cw.ctl.signal();
    }

    fn run(cw: *ChanWake) void {
        var fds: [max + 1]Poll = undefined;
        while (true) {
            cw.hold();
            if (cw.quit) {
                cw.lock.unlock();
                return;
            }
            const gen = cw.gen;
            var n: usize = 1;
            fds[0] = .{ .fd = cw.ctl.read_fd, .events = IN, .revents = 0 };
            if (cw.armed) for (cw.wants[0..cw.len]) |w| {
                var ev: i16 = 0;
                if (w.read) ev |= IN;
                if (w.write) ev |= OUT;
                fds[n] = .{ .fd = w.fd, .events = ev, .revents = 0 };
                n += 1;
            };
            cw.lock.unlock();
            // ppoll and never poll: x86_64 Android refuses poll (#2592).
            const r: isize = if (is_linux)
                @bitCast(std.os.linux.ppoll(&fds, n, null, null))
            else
                std.c.poll(&fds, @intCast(n), -1);
            if (r <= 0) continue;
            if (fds[0].revents != 0) cw.ctl.drain();
            var ready = false;
            for (fds[1..n]) |f| {
                if (f.revents != 0) ready = true;
            }
            if (!ready) continue;
            cw.hold();
            const fire = cw.armed and cw.gen == gen;
            if (fire) cw.armed = false;
            cw.lock.unlock();
            if (fire) cw.wake(cw.ctx);
        }
    }
};

test "chanwake: a readable pipe calls the wake once" {
    if (comptime !is_linux) return error.SkipZigTest;
    const Count = struct {
        n: std.atomic.Value(u32) = .init(0),
        fn hit(ctx: ?*anyopaque) void {
            const c: *@This() = @ptrCast(@alignCast(ctx.?));
            _ = c.n.fetchAdd(1, .seq_cst);
        }
    };
    var count: Count = .{};
    const cw = ChanWake.init(std.testing.allocator, Count.hit, &count) orelse return error.SkipZigTest;
    defer cw.deinit(std.testing.allocator);
    const p = Wake.init() orelse return error.SkipZigTest;
    defer p.deinit();
    try std.testing.expect(cw.arm(&.{.{ .fd = p.read_fd, .read = true, .write = false }}));
    p.signal();
    var waited: u32 = 0;
    while (count.n.load(.seq_cst) == 0 and waited < 2000) : (waited += 1) {
        const ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 1_000_000 };
        _ = std.os.linux.nanosleep(&ts, null);
    }
    try std.testing.expectEqual(@as(u32, 1), count.n.load(.seq_cst));
    // A done list gives no second wake while the pipe stays readable.
    cw.disarm();
    try std.testing.expectEqual(@as(u32, 1), count.n.load(.seq_cst));
}
