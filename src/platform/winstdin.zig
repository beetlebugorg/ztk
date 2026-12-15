//! The reader of stdin of `ztk` with no script on Windows (#2419): a wait
//! of at most `ms` milliseconds for the next commands, as poll gives them
//! on Linux. A pipe has its bytes counted with PeekNamedPipe, a console
//! is waited on, and a file is read at once.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const HANDLE = *anyopaque;
const FILE_TYPE_DISK: u32 = 1;
const FILE_TYPE_CHAR: u32 = 2;
const FILE_TYPE_PIPE: u32 = 3;
const ERROR_BROKEN_PIPE: u32 = 109;
const WAIT_OBJECT_0: u32 = 0;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) ?HANDLE;
extern "kernel32" fn GetFileType(h: HANDLE) callconv(.winapi) u32;
extern "kernel32" fn PeekNamedPipe(h: HANDLE, buf: ?*anyopaque, size: u32, read: ?*u32, avail: ?*u32, left: ?*u32) callconv(.winapi) i32;
extern "kernel32" fn ReadFile(h: HANDLE, buf: [*]u8, n: u32, read: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WaitForSingleObject(h: HANDLE, ms: u32) callconv(.winapi) u32;
extern "kernel32" fn GetLastError() callconv(.winapi) u32;
extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;

/// The handle of stdin, or null with none.
pub fn stdin() ?HANDLE {
    const h = GetStdHandle(@bitCast(@as(i32, -10))) orelse return null;
    if (@intFromPtr(h) == std.math.maxInt(usize)) return null;
    return h;
}

/// The bytes that came on `h` within `ms` milliseconds: null for none
/// yet, 0 at the end of the input.
pub fn read(h: HANDLE, buf: []u8, ms: i32) !?usize {
    const wait: u32 = @intCast(@max(ms, 0));
    switch (GetFileType(h)) {
        FILE_TYPE_PIPE => {
            var avail: u32 = 0;
            if (PeekNamedPipe(h, null, 0, null, &avail, null) == 0) {
                if (GetLastError() == ERROR_BROKEN_PIPE) return 0;
                return error.ReadFailed;
            }
            if (avail == 0) {
                Sleep(wait);
                return null;
            }
        },
        FILE_TYPE_CHAR => if (WaitForSingleObject(h, wait) != WAIT_OBJECT_0) return null,
        else => {},
    }
    var n: u32 = 0;
    if (ReadFile(h, buf.ptr, @intCast(@min(buf.len, std.math.maxInt(u32))), &n, null) == 0) {
        if (GetLastError() == ERROR_BROKEN_PIPE) return 0;
        return error.ReadFailed;
    }
    return n;
}

extern "kernel32" fn CreatePipe(r: *HANDLE, w: *HANDLE, sa: ?*anyopaque, size: u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: HANDLE, buf: [*]const u8, n: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: HANDLE) callconv(.winapi) i32;

test "winstdin: a pipe gives none, then its bytes, then the end" {
    var r: HANDLE = undefined;
    var w: HANDLE = undefined;
    try std.testing.expect(CreatePipe(&r, &w, null, 0) != 0);
    defer _ = CloseHandle(r);
    var buf: [64]u8 = undefined;
    try std.testing.expectEqual(@as(?usize, null), try read(r, &buf, 1));
    const text = "puts hi\n";
    try std.testing.expect(WriteFile(w, text.ptr, text.len, null, null) != 0);
    const n = (try read(r, &buf, 1)).?;
    try std.testing.expectEqualStrings(text, buf[0..n]);
    _ = CloseHandle(w);
    try std.testing.expectEqual(@as(?usize, 0), try read(r, &buf, 1));
}
