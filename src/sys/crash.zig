//! The message of the `ztk` program for a fatal signal: an error in ztk
//! or ztcl, such as a read of freed memory.
//!
//! `install` sets one handler for SIGSEGV, SIGBUS, SIGILL, and SIGFPE,
//! on a stack of its own, so a stack overflow also gets the message. The
//! handler writes a text to the error output with no allocation: that
//! ztk stopped on an internal error and the script is not the cause, the
//! version and the target, the signal and its address, the address of
//! `install` (a known function, for the offsets), and the return
//! addresses of the frame chain. With `dialog` on, which the program
//! sets for a window of macOS, a child process then runs `osascript`
//! with the same first lines as an alert. The parent does not wait for
//! it.
//!
//! The handler has the flag SA_RESETHAND. It returns, the instruction
//! faults again with the default action, and the system writes its own
//! crash report with the stack of the fault.
//!
//! The walk of the frame chain needs frame pointers. Each frame address
//! must be aligned, above the one before it, and within 64 MiB of the
//! first one. The handler has its own stack, so the chain leaves that
//! range one time, to the stack of the fault. The text before the stack
//! is written first: a broken chain can fault in the walk, and the
//! process then ends with that text on the error output.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const posix = std.posix;

/// True on the systems with the handler.
pub const supported = builtin.os.tag == .macos or builtin.os.tag == .linux;

const report_at = "https://github.com/beetlebugorg/ztk/issues/new";

var version_buf: [64]u8 = undefined;
var version_len: usize = 0;
var script_buf: [512]u8 = undefined;
var script_len: usize = 0;
/// True: the handler also shows an alert of the system.
pub var dialog = false;
/// The stack of the handler.
var alt_stack: [64 * 1024]u8 align(16) = undefined;
/// The file descriptor of the text. A test sets a pipe.
pub var out_fd: i32 = 2;

/// Sets the handler. `version` is the version of the program and
/// `script` the path of the script, or empty.
pub fn install(version: []const u8, script: []const u8) void {
    if (comptime !supported) return;
    version_len = @min(version.len, version_buf.len);
    @memcpy(version_buf[0..version_len], version[0..version_len]);
    setScript(script);
    var ss: posix.stack_t = .{ .sp = &alt_stack, .flags = 0, .size = alt_stack.len };
    posix.sigaltstack(&ss, null) catch {};
    const act: posix.Sigaction = .{
        .handler = .{ .sigaction = onSignal },
        .mask = posix.sigemptyset(),
        .flags = std.c.SA.SIGINFO | std.c.SA.ONSTACK | std.c.SA.RESETHAND,
    };
    for ([_]posix.SIG{ .SEGV, .BUS, .ILL, .FPE }) |sig| posix.sigaction(sig, &act, null);
}

/// Sets the path of the script that runs, for the text.
pub fn setScript(script: []const u8) void {
    script_len = @min(script.len, script_buf.len);
    @memcpy(script_buf[0..script_len], script[0..script_len]);
}

fn rawWrite(bytes: []const u8) void {
    if (builtin.os.tag == .linux) {
        _ = std.os.linux.write(out_fd, bytes.ptr, bytes.len);
    } else {
        _ = std.c.write(out_fd, bytes.ptr, bytes.len);
    }
}

/// A text in a fixed buffer, made with no allocation.
const Text = struct {
    buf: [2048]u8 = undefined,
    len: usize = 0,

    fn add(t: *Text, s: []const u8) void {
        const n = @min(s.len, t.buf.len - t.len);
        @memcpy(t.buf[t.len..][0..n], s[0..n]);
        t.len += n;
    }

    fn hex(t: *Text, v: usize) void {
        t.add("0x");
        var digits: [16]u8 = undefined;
        var n: usize = 0;
        var x = v;
        while (true) {
            digits[n] = "0123456789abcdef"[x & 15];
            n += 1;
            x >>= 4;
            if (x == 0) break;
        }
        while (n > 0) {
            n -= 1;
            t.add(digits[n .. n + 1]);
        }
    }
};

fn signalName(sig: posix.SIG) []const u8 {
    return switch (sig) {
        .SEGV => "SIGSEGV",
        .BUS => "SIGBUS",
        .ILL => "SIGILL",
        .FPE => "SIGFPE",
        else => "a signal",
    };
}

/// The first lines of the text: what happened, in words for the user.
fn headline(t: *Text, sig: posix.SIG, addr: usize) void {
    t.add("ztk stopped on an internal error (");
    t.add(signalName(sig));
    t.add(" at ");
    t.hex(addr);
    t.add(").\nThis is a bug in ztk or ztcl. The script is not the cause.\n");
}

fn faultAddress(info: *const posix.siginfo_t) usize {
    return switch (builtin.os.tag) {
        .linux => @intFromPtr(info.fields.sigfault.addr),
        else => @intFromPtr(info.addr),
    };
}

fn onSignal(sig: posix.SIG, info: *const posix.siginfo_t, _: ?*anyopaque) callconv(.c) void {
    const addr = faultAddress(info);
    var t: Text = .{};
    t.add("\n");
    headline(&t, sig, addr);
    t.add("ztk ");
    t.add(version_buf[0..version_len]);
    t.add(" " ++ @tagName(builtin.cpu.arch) ++ "-" ++ @tagName(builtin.os.tag));
    if (script_len > 0) {
        t.add(", script ");
        t.add(script_buf[0..script_len]);
    }
    t.add("\ninstall at ");
    t.hex(@intFromPtr(&install));
    t.add(", stack:");
    // The text so far goes out first: the walk below reads the stack,
    // and a second fault there ends the process.
    rawWrite(t.buf[0..t.len]);
    t.len = 0;
    // The return addresses of the frame chain, from this handler up. The
    // handler has a stack of its own, so the chain goes one time to the
    // stack of the fault, which is at another address.
    var fp = @frameAddress();
    var base = fp;
    var jumped = false;
    var count: usize = 0;
    while (count < 32) : (count += 1) {
        if (fp == 0 or fp % @alignOf(usize) != 0) break;
        const frame: [*]const usize = @ptrFromInt(fp);
        const ret = frame[1];
        if (ret == 0) break;
        t.add(" ");
        t.hex(ret);
        const next = frame[0];
        const near = next > fp and next - base <= (64 << 20);
        if (!near) {
            if (jumped or next == 0) break;
            jumped = true;
            base = next;
        }
        fp = next;
    }
    t.add("\nReport it with this text: " ++ report_at ++ "\n");
    rawWrite(t.buf[0..t.len]);
    if (dialog and builtin.os.tag == .macos) alert(sig, addr);
}

/// Shows an alert of macOS from a child process. `fork` and `execve`
/// are safe in a signal handler.
fn alert(sig: posix.SIG, addr: usize) void {
    var t: Text = .{};
    t.add("display alert \"ztk stopped on an internal error\" message \"");
    var m: Text = .{};
    headline(&m, sig, addr);
    m.add("ztk ");
    m.add(version_buf[0..version_len]);
    m.add("\nThe terminal has the details. Report it: " ++ report_at);
    // The text goes into an AppleScript string.
    for (m.buf[0..m.len]) |ch| {
        if (ch == '"' or ch == '\\') t.add("\\");
        t.add(&.{ch});
    }
    t.add("\" as critical");
    if (t.len >= t.buf.len) return;
    t.buf[t.len] = 0;
    const script: [*:0]const u8 = @ptrCast(&t.buf);
    const pid = std.c.fork();
    if (pid != 0) return;
    const argv = [_:null]?[*:0]const u8{ "/usr/bin/osascript", "-e", script };
    const envp = [_:null]?[*:0]const u8{};
    _ = std.c.execve("/usr/bin/osascript", &argv, &envp);
    std.c._exit(127);
}

test "crash: a fatal signal writes the text, and the signal still ends the process" {
    if (comptime !supported or builtin.os.tag != .macos) return error.SkipZigTest;
    const t = std.testing;
    var fds: [2]c_int = undefined;
    try t.expectEqual(@as(c_int, 0), std.c.pipe(&fds));
    const pid = std.c.fork();
    try t.expect(pid >= 0);
    if (pid == 0) {
        // The child: the text goes to the pipe, then a read of a bad address.
        _ = std.c.close(fds[0]);
        out_fd = fds[1];
        install("9.9.9-test", "/tmp/app.tcl");
        const p: *volatile u8 = @ptrFromInt(0x6600003058);
        _ = p.*;
        std.c._exit(0);
    }
    _ = std.c.close(fds[1]);
    var buf: [4096]u8 = undefined;
    var n: usize = 0;
    while (n < buf.len) {
        const r = std.c.read(fds[0], buf[n..].ptr, buf.len - n);
        if (r <= 0) break;
        n += @intCast(r);
    }
    _ = std.c.close(fds[0]);
    var status: c_int = 0;
    _ = std.c.waitpid(pid, &status, 0);
    const text = buf[0..n];
    errdefer std.debug.print("text: {s}\n", .{text});
    // The signal ended the child with its default action.
    const st: u32 = @bitCast(status);
    try t.expect(st & 0x7f == @backingInt(std.c.SIG.SEGV) or st & 0x7f == @backingInt(std.c.SIG.BUS));
    try t.expect(std.mem.startsWith(u8, text, "\nztk stopped on an internal error (SIG"));
    try t.expect(std.mem.indexOf(u8, text, " at 0x6600003058).\nThis is a bug in ztk or ztcl. The script is not the cause.\n") != null);
    try t.expect(std.mem.indexOf(u8, text, "ztk 9.9.9-test " ++ @tagName(builtin.cpu.arch) ++ "-macos, script /tmp/app.tcl\n") != null);
    try t.expect(std.mem.indexOf(u8, text, ", stack: 0x") != null);
    try t.expect(std.mem.endsWith(u8, text, "Report it with this text: " ++ report_at ++ "\n"));
}
