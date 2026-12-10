//! The output of an iOS app in the unified log of the system.
//!
//! An app on a device has no terminal: `puts`, the errors of the script,
//! and the lines of ztk go to the standard output and the standard error,
//! which only `devicectl device process launch --console` shows. `start`
//! puts a pipe in place of each of the two, and a thread for each pipe
//! copies each byte to the old file and each line to `syslog`, which iOS
//! keeps in the unified log. So the Console app of a Mac and `log stream`
//! show the output, and the terminal of `ztk --ios` and
//! `simctl launch --console-pty` still shows it.
//!
//! A line of the standard output goes to `syslog` with the level notice,
//! and a line of the standard error with the level error; the unified log
//! of iOS 27 shows both as Default. A line longer than the buffer goes to
//! the log in parts.
//!
//! At the exit of the process (`atexit`), `drain` puts the old files back
//! in place of the pipes, so each pipe has no writer, and waits for each
//! thread to copy what is left and end. Without it, the last lines of a
//! script that ends with `exit` can be lost.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

extern "c" fn syslog(priority: c_int, fmt: [*:0]const u8, ...) void;
extern "c" fn atexit(f: *const fn () callconv(.c) void) c_int;

const log_err: c_int = 3;
const log_notice: c_int = 5;

var started = false;

/// A file in place of which a pipe is: the old file, and the thread that
/// copies the pipe to it.
const Tee = struct { fd: c_int, old: c_int, thread: std.Thread };
var tees: [2]?Tee = .{ null, null };

/// Copies the standard output and the standard error to the unified log.
/// It runs once; an error leaves the output as it was.
pub fn start() void {
    if (started) return;
    started = true;
    tee(0, 1, log_notice);
    tee(1, 2, log_err);
    _ = atexit(drain);
}

/// Puts the old files back and waits for the threads to copy the rest.
fn drain() callconv(.c) void {
    for (&tees) |*slot| {
        const t = slot.* orelse continue;
        slot.* = null;
        // The pipe loses its last writer, so the thread reads to the end.
        _ = std.c.dup2(t.old, t.fd);
        t.thread.join();
    }
}

fn tee(i: usize, fd: c_int, level: c_int) void {
    var p: [2]c_int = undefined;
    if (std.c.pipe(&p) != 0) return;
    const old = std.c.dup(fd);
    if (old < 0 or std.c.dup2(p[1], fd) < 0) {
        _ = std.c.close(p[0]);
        _ = std.c.close(p[1]);
        if (old >= 0) _ = std.c.close(old);
        return;
    }
    _ = std.c.close(p[1]);
    const t = std.Thread.spawn(.{ .stack_size = 64 << 10 }, copy, .{ p[0], old, level }) catch {
        // No thread: the old file again, so a write cannot block.
        _ = std.c.dup2(old, fd);
        _ = std.c.close(old);
        _ = std.c.close(p[0]);
        return;
    };
    tees[i] = .{ .fd = fd, .old = old, .thread = t };
}

fn copy(from: c_int, to: c_int, level: c_int) void {
    var buf: [4096]u8 = undefined;
    var line: [1024]u8 = undefined;
    var n_line: usize = 0;
    while (true) {
        const n = std.c.read(from, &buf, buf.len);
        if (n <= 0) return;
        const got = buf[0..@intCast(n)];
        var done: usize = 0;
        while (done < got.len) {
            const w = std.c.write(to, got[done..].ptr, got.len - done);
            if (w <= 0) break;
            done += @intCast(w);
        }
        for (got) |c| {
            if (c == '\n' or n_line == line.len) {
                emit(line[0..n_line], level);
                n_line = 0;
                if (c == '\n') continue;
            }
            line[n_line] = c;
            n_line += 1;
        }
    }
}

fn emit(text: []const u8, level: c_int) void {
    if (text.len == 0) return;
    syslog(level, "%.*s", @as(c_int, @intCast(text.len)), text.ptr);
}
