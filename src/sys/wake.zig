//! A wake descriptor: another thread ends a wait of the main thread
//! (#827). The main thread polls the read end with its other
//! descriptors, and any thread calls `signal`, which only writes:
//!
//!   - Linux: one eventfd. A write adds to its count, and a read sets the
//!     count back to 0, so many signals before a wait give one wake.
//!   - macOS and the other systems of POSIX: a pipe with both ends
//!     nonblocking. A signal writes one byte; a full pipe already wakes,
//!     so a failed write is fine. `drain` reads each byte.
//!   - Windows and the browser: none. `init` gives null, and the caller
//!     keeps its poll.
//!
//! Each descriptor is close-on-exec, so a process of `exec` gets none.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;

const is_linux = builtin.os.tag == .linux;
pub const supported = is_linux or (builtin.os.tag != .windows and builtin.os.tag != .freestanding and builtin.os.tag != .wasi and builtin.link_libc);

pub const Wake = struct {
    /// The descriptor that a signal makes readable.
    read_fd: i32,
    /// The descriptor that `signal` writes: the same eventfd on Linux.
    write_fd: i32,

    /// A new wake descriptor, or null when the system has none or is out
    /// of descriptors.
    pub fn init() ?Wake {
        if (comptime !supported) return null;
        if (is_linux) {
            const rc = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
            if (linux.errno(rc) != .SUCCESS) return null;
            const fd: i32 = @intCast(rc);
            return .{ .read_fd = fd, .write_fd = fd };
        }
        var fds: [2]std.c.fd_t = undefined;
        if (std.c.pipe(&fds) != 0) return null;
        for (fds) |f| {
            const fl = std.c.fcntl(f, std.c.F.GETFL);
            _ = std.c.fcntl(f, std.c.F.SETFL, fl | @as(c_int, @bitCast(std.c.O{ .NONBLOCK = true })));
            _ = std.c.fcntl(f, std.c.F.SETFD, @as(c_int, std.c.FD_CLOEXEC));
        }
        return .{ .read_fd = fds[0], .write_fd = fds[1] };
    }

    pub fn deinit(w: Wake) void {
        if (comptime !supported) return;
        if (is_linux) {
            _ = linux.close(w.read_fd);
            return;
        }
        _ = std.c.close(w.read_fd);
        _ = std.c.close(w.write_fd);
    }

    /// Makes `read_fd` readable. Safe from any thread, and it only writes.
    pub fn signal(w: Wake) void {
        if (comptime !supported) return;
        if (is_linux) {
            const one: u64 = 1;
            _ = linux.write(w.write_fd, std.mem.asBytes(&one), 8);
            return;
        }
        const one = [1]u8{1};
        _ = std.c.write(w.write_fd, &one, 1);
    }

    /// Reads each pending signal, so the next poll waits again.
    pub fn drain(w: Wake) void {
        if (comptime !supported) return;
        var buf: [64]u8 = undefined;
        if (is_linux) {
            _ = linux.read(w.read_fd, &buf, 8);
            return;
        }
        while (std.c.read(w.read_fd, &buf, buf.len) > 0) {}
    }

    /// Waits up to `timeout_ms` (-1: no limit) for a signal, and drains
    /// it. Gives true when a signal came.
    pub fn wait(w: Wake, timeout_ms: i32) bool {
        if (comptime !supported) return false;
        if (is_linux) {
            var pfd = [1]linux.pollfd{.{ .fd = w.read_fd, .events = linux.POLL.IN, .revents = 0 }};
            const r = linux.poll(&pfd, 1, timeout_ms);
            if (@as(isize, @bitCast(r)) <= 0) return false;
        } else {
            var pfd = [1]std.c.pollfd{.{ .fd = w.read_fd, .events = std.c.POLL.IN, .revents = 0 }};
            if (std.c.poll(&pfd, 1, timeout_ms) <= 0) return false;
        }
        w.drain();
        return true;
    }
};

test "wake: a signal from another thread ends a wait" {
    if (comptime !supported or builtin.single_threaded) return error.SkipZigTest;
    const w = Wake.init() orelse return error.SkipZigTest;
    defer w.deinit();
    // Nothing pending: the wait ends at its timeout.
    try std.testing.expect(!w.wait(0));
    // Many signals give one wake.
    w.signal();
    w.signal();
    w.signal();
    try std.testing.expect(w.wait(1000));
    try std.testing.expect(!w.wait(0));
    // A signal of another thread during a wait with no limit.
    const th = try std.Thread.spawn(.{}, Wake.signal, .{w});
    try std.testing.expect(w.wait(-1));
    th.join();
}
