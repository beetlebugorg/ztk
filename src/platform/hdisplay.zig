//! The shared display of headless apps: a folder that several ztk
//! processes with the headless backend use as one display, as X11 apps
//! use one X server. Each app listens on a Unix socket in the folder. The
//! file `table` of the folder holds a line `KIND<TAB>KEY<TAB>SOCKET` for
//! each name of an app (`app`) and each owner of a selection (`sel`); a
//! process holds the lock of `flock` on the file during each read and each
//! change. A name or an owner whose socket does not answer a connect is
//! stale, and a change of the table drops it.
//!
//! A request is one connection: the client writes a frame, the server
//! answers with one frame, and both close. A frame is a length of 4 bytes
//! (little endian) and its fields, each a length of 4 bytes and its bytes.
//! The requests: `get SELECTION TYPE` (the value of a selection), `clear
//! SELECTION` (the owner lost it), `send SCRIPT` (a script to evaluate),
//! and `unfocus` (another app took the keyboard focus, the row `focus` of
//! the table). The answer is `ok VALUE` or `err MESSAGE INFO CODE`. While a
//! client waits for its answer, it serves the requests to its own socket,
//! so two apps that ask each other do not wait forever. The App calls
//! `serve` in each pass of its event loop.
//!
//! It runs on Linux, macOS, and Windows: `open` gives `error.Unsupported`
//! elsewhere. On macOS, `Darwin` gives the calls of libc the form of the
//! system calls of Linux: a result below 0 as a usize holds the errno. On
//! Windows, `Windows` does the same with the AF_UNIX sockets of Winsock
//! (Windows 10 1803 and later) and LockFileEx (#2421).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
// Each other system keeps the calls of Linux, so the file compiles
// there: `open` gives `error.Unsupported` before a call.
const sys = if (builtin.os.tag.isDarwin()) Darwin else if (builtin.os.tag == .windows) Windows else std.os.linux;

pub const supported = builtin.os.tag == .linux or builtin.os.tag.isDarwin() or builtin.os.tag == .windows;

/// The calls of `std.os.linux` that this file uses, on Windows. A socket
/// and a file are each a handle of the system, kept as an i32 as the
/// handles are small numbers; `close` and `read` try the call of a socket
/// first, and the call of a file when the handle is no socket.
const Windows = struct {
    const L = std.os.linux;
    pub const E = L.E;
    pub const sockaddr = L.sockaddr;
    pub const AF = L.AF;
    pub const pollfd = L.pollfd;
    pub const POLL = L.POLL;
    pub const F = L.F;
    pub const MSG = struct {
        pub const NOSIGNAL: u32 = 0;
    };
    pub const SOCK = struct {
        pub const STREAM: u32 = L.SOCK.STREAM;
        pub const CLOEXEC: u32 = L.SOCK.CLOEXEC;
        pub const NONBLOCK: u32 = L.SOCK.NONBLOCK;
    };

    const HANDLE = *anyopaque;
    const SOCKET = usize;
    const INVALID_SOCKET: SOCKET = std.math.maxInt(usize);
    const WSAPOLLFD = extern struct { fd: SOCKET, events: i16, revents: i16 };
    const OVERLAPPED = extern struct { internal: usize = 0, internal_high: usize = 0, offset: u32 = 0, offset_high: u32 = 0, event: ?HANDLE = null };
    const WSADATA = extern struct { data: [512]u8 = undefined };
    const FIONBIO: i32 = @bitCast(@as(u32, 0x8004667e));
    const WSA_FLAG_NO_HANDLE_INHERIT: u32 = 0x80;
    const POLLRDNORM: i16 = 0x0100;
    const POLLWRNORM: i16 = 0x0010;
    const POLLERR: i16 = 0x0001;
    const POLLHUP: i16 = 0x0002;
    const POLLNVAL: i16 = 0x0004;

    extern "ws2_32" fn WSAStartup(v: u16, d: *WSADATA) callconv(.winapi) i32;
    extern "ws2_32" fn WSAGetLastError() callconv(.winapi) i32;
    extern "ws2_32" fn WSASocketW(af: i32, ty: i32, proto: i32, info: ?*anyopaque, g: u32, flags: u32) callconv(.winapi) SOCKET;
    extern "ws2_32" fn closesocket(s: SOCKET) callconv(.winapi) i32;
    const bindFn = @extern(*const fn (SOCKET, *const anyopaque, i32) callconv(.winapi) i32, .{ .name = "bind", .library_name = "ws2_32" });
    const listenFn = @extern(*const fn (SOCKET, i32) callconv(.winapi) i32, .{ .name = "listen", .library_name = "ws2_32" });
    extern "ws2_32" fn accept(s: SOCKET, addr: ?*anyopaque, len: ?*i32) callconv(.winapi) SOCKET;
    const connectFn = @extern(*const fn (SOCKET, *const anyopaque, i32) callconv(.winapi) i32, .{ .name = "connect", .library_name = "ws2_32" });
    extern "ws2_32" fn recv(s: SOCKET, buf: [*]u8, n: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn send(s: SOCKET, buf: [*]const u8, n: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn ioctlsocket(s: SOCKET, cmd: i32, arg: *u32) callconv(.winapi) i32;
    extern "ws2_32" fn WSAPoll(fds: [*]WSAPOLLFD, n: u32, timeout: i32) callconv(.winapi) i32;
    extern "kernel32" fn GetLastError() callconv(.winapi) u32;
    extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
    extern "kernel32" fn CreateDirectoryW(p: [*:0]const u16, sa: ?*anyopaque) callconv(.winapi) i32;
    extern "kernel32" fn RemoveDirectoryW(p: [*:0]const u16) callconv(.winapi) i32;
    extern "kernel32" fn DeleteFileW(p: [*:0]const u16) callconv(.winapi) i32;
    extern "kernel32" fn CreateFileW(p: [*:0]const u16, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: ?HANDLE) callconv(.winapi) HANDLE;
    extern "kernel32" fn CloseHandle(h: HANDLE) callconv(.winapi) i32;
    extern "kernel32" fn ReadFile(h: HANDLE, buf: [*]u8, n: u32, read: ?*u32, ov: ?*OVERLAPPED) callconv(.winapi) i32;
    extern "kernel32" fn WriteFile(h: HANDLE, buf: [*]const u8, n: u32, written: ?*u32, ov: ?*OVERLAPPED) callconv(.winapi) i32;
    extern "kernel32" fn SetFilePointerEx(h: HANDLE, dist: i64, new: ?*i64, how: u32) callconv(.winapi) i32;
    extern "kernel32" fn SetEndOfFile(h: HANDLE) callconv(.winapi) i32;
    extern "kernel32" fn LockFileEx(h: HANDLE, flags: u32, r: u32, lo: u32, hi: u32, ov: *OVERLAPPED) callconv(.winapi) i32;
    extern "kernel32" fn UnlockFileEx(h: HANDLE, r: u32, lo: u32, hi: u32, ov: *OVERLAPPED) callconv(.winapi) i32;

    var started = std.atomic.Value(bool).init(false);
    fn start() void {
        if (started.swap(true, .acq_rel)) return;
        var d: WSADATA = .{};
        _ = WSAStartup(0x0202, &d);
    }

    fn fail(e: E) usize {
        return @bitCast(-@as(isize, @intCast(@backingInt(e))));
    }
    /// The errno of Linux for the last error of Winsock.
    fn wsaFail() usize {
        return fail(switch (WSAGetLastError()) {
            10035 => .AGAIN, // WSAEWOULDBLOCK
            // WSAENOBUFS: the queue of the listener is full, where Linux
            // gives EAGAIN, so the app of the socket is busy.
            10055 => .AGAIN,
            10004 => .INTR,
            10054 => .CONNRESET,
            10061 => .CONNREFUSED,
            10038 => .NOTSOCK,
            10048 => .ADDRINUSE,
            else => .IO,
        });
    }
    fn fileFail() usize {
        return fail(switch (GetLastError()) {
            2, 3 => .NOENT,
            5 => .ACCES,
            183 => .EXIST,
            145 => .NOTEMPTY,
            109 => .PIPE,
            else => .IO,
        });
    }
    fn sock(fd: i32) SOCKET {
        return @as(u32, @bitCast(fd));
    }
    fn handle(fd: i32) HANDLE {
        return @ptrFromInt(@as(u32, @bitCast(fd)));
    }
    fn wide(p: [*:0]const u8, buf: *[1024:0]u16) ?[*:0]const u16 {
        const n = std.unicode.utf8ToUtf16Le(buf, std.mem.span(p)) catch return null;
        if (n >= buf.len) return null;
        buf[n] = 0;
        return buf[0..n :0].ptr;
    }

    pub fn errno(rc: usize) E {
        const v: isize = @bitCast(rc);
        return if (v < 0 and v > -4096) @fromBackingInt(@intCast(@as(u16, @intCast(-v)))) else .SUCCESS;
    }
    pub fn mkdir(p: [*:0]const u8, _: u32) usize {
        var b: [1024:0]u16 = undefined;
        const w = wide(p, &b) orelse return fail(.NAMETOOLONG);
        return if (CreateDirectoryW(w, null) != 0) 0 else fileFail();
    }
    pub fn rmdir(p: [*:0]const u8) usize {
        var b: [1024:0]u16 = undefined;
        const w = wide(p, &b) orelse return fail(.NAMETOOLONG);
        return if (RemoveDirectoryW(w) != 0) 0 else fileFail();
    }
    pub fn unlink(p: [*:0]const u8) usize {
        var b: [1024:0]u16 = undefined;
        const w = wide(p, &b) orelse return fail(.NAMETOOLONG);
        return if (DeleteFileW(w) != 0) 0 else fileFail();
    }
    pub fn getpid() i32 {
        return @intCast(GetCurrentProcessId());
    }
    pub fn close(fd: i32) usize {
        if (closesocket(sock(fd)) == 0) return 0;
        return if (CloseHandle(handle(fd)) != 0) 0 else fileFail();
    }
    fn blocking(s: SOCKET, on: bool) void {
        var v: u32 = if (on) 0 else 1;
        _ = ioctlsocket(s, FIONBIO, &v);
    }
    pub fn socket(domain: u32, ty: u32, proto: u32) usize {
        start();
        const s = WSASocketW(@intCast(domain), @intCast(ty & 0xf), @intCast(proto), null, 0, WSA_FLAG_NO_HANDLE_INHERIT);
        if (s == INVALID_SOCKET) return wsaFail();
        if (ty & SOCK.NONBLOCK != 0) blocking(s, false);
        return s;
    }
    pub fn accept4(fd: i32, _: ?*sockaddr, _: ?*u32, _: u32) usize {
        const s = accept(sock(fd), null, null);
        if (s == INVALID_SOCKET) return wsaFail();
        // An accepted socket of Winsock keeps the mode of the listener;
        // accept4 with no SOCK.NONBLOCK gives a blocking socket.
        blocking(s, true);
        return s;
    }
    pub fn bind(fd: i32, addr: *const sockaddr, len: u32) usize {
        return if (Windows.bindFn(sock(fd), addr, @intCast(len)) == 0) 0 else wsaFail();
    }
    pub fn listen(fd: i32, n: u32) usize {
        return if (Windows.listenFn(sock(fd), @intCast(n)) == 0) 0 else wsaFail();
    }
    /// A connect of Winsock on a nonblocking socket gives WSAEWOULDBLOCK
    /// while it runs, where an AF_UNIX connect of Linux ends at once:
    /// the socket blocks for the connect.
    pub fn connect(fd: i32, addr: *const anyopaque, len: u32) usize {
        blocking(sock(fd), true);
        return if (Windows.connectFn(sock(fd), addr, @intCast(len)) == 0) 0 else wsaFail();
    }
    /// `fcntl(fd, F.SETFL, 0)` of a socket: a blocking socket.
    pub fn fcntl(fd: i32, _: i32, _: usize) usize {
        blocking(sock(fd), true);
        return 0;
    }
    pub fn open(p: [*:0]const u8, _: anytype, _: u32) usize {
        var b: [1024:0]u16 = undefined;
        const w = wide(p, &b) orelse return fail(.NAMETOOLONG);
        // GENERIC_READ | GENERIC_WRITE, shared, OPEN_ALWAYS.
        const h = CreateFileW(w, 0xC0000000, 7, null, 4, 0x80, null);
        if (@intFromPtr(h) == std.math.maxInt(usize)) return fileFail();
        return @intFromPtr(h);
    }
    /// LOCK.EX takes the lock of the whole file, LOCK.UN gives it back.
    pub fn flock(fd: i32, op: i32) usize {
        var ov: OVERLAPPED = .{};
        if (op & std.posix.LOCK.UN != 0) return if (UnlockFileEx(handle(fd), 0, 0xffff_ffff, 0xffff_ffff, &ov) != 0) 0 else fileFail();
        // LOCKFILE_EXCLUSIVE_LOCK; with LOCK.NB, LOCKFILE_FAIL_IMMEDIATELY.
        const flags: u32 = 2 | @as(u32, if (op & std.posix.LOCK.NB != 0) 1 else 0);
        return if (LockFileEx(handle(fd), flags, 0, 0xffff_ffff, 0xffff_ffff, &ov) != 0) 0 else fileFail();
    }
    pub fn read(fd: i32, buf: [*]u8, n: usize) usize {
        const m: i32 = @intCast(@min(n, std.math.maxInt(i32)));
        const r = recv(sock(fd), buf, m, 0);
        if (r >= 0) return @intCast(r);
        if (WSAGetLastError() != 10038) return wsaFail();
        // A file reads from its position, as read of Linux does.
        var got: u32 = 0;
        return if (ReadFile(handle(fd), buf, @intCast(m), &got, null) != 0) got else if (GetLastError() == 38) 0 else fileFail();
    }
    pub fn pwrite(fd: i32, buf: [*]const u8, n: usize, off: i64) usize {
        var ov: OVERLAPPED = .{ .offset = @truncate(@as(u64, @bitCast(off))), .offset_high = @truncate(@as(u64, @bitCast(off)) >> 32) };
        var put: u32 = 0;
        return if (WriteFile(handle(fd), buf, @intCast(n), &put, &ov) != 0) put else fileFail();
    }
    pub fn ftruncate(fd: i32, len: i64) usize {
        if (SetFilePointerEx(handle(fd), len, null, 0) == 0) return fileFail();
        return if (SetEndOfFile(handle(fd)) != 0) 0 else fileFail();
    }
    pub fn sendto(fd: i32, buf: [*]const u8, n: usize, _: u32, _: ?*const sockaddr, _: u32) usize {
        const r = send(sock(fd), buf, @intCast(@min(n, std.math.maxInt(i32))), 0);
        return if (r >= 0) @intCast(r) else wsaFail();
    }
    pub fn poll(fds: [*]pollfd, n: usize, timeout: i32) usize {
        var w: [8]WSAPOLLFD = undefined;
        if (n > w.len) return fail(.INVAL);
        for (fds[0..n], w[0..n]) |f, *x| {
            var ev: i16 = 0;
            if (f.events & POLL.IN != 0) ev |= POLLRDNORM;
            if (f.events & POLL.OUT != 0) ev |= POLLWRNORM;
            x.* = .{ .fd = sock(f.fd), .events = ev, .revents = 0 };
        }
        const r = WSAPoll(&w, @intCast(n), timeout);
        if (r < 0) return wsaFail();
        for (fds[0..n], w[0..n]) |*f, x| {
            var rev: i16 = 0;
            if (x.revents & POLLRDNORM != 0) rev |= POLL.IN;
            if (x.revents & POLLWRNORM != 0) rev |= POLL.OUT;
            if (x.revents & POLLERR != 0) rev |= POLL.ERR;
            if (x.revents & POLLHUP != 0) rev |= POLL.HUP;
            if (x.revents & POLLNVAL != 0) rev |= POLL.NVAL;
            f.revents = rev;
        }
        return @intCast(r);
    }
};

/// The calls of `std.os.linux` that this file uses, on libc of macOS.
const Darwin = struct {
    const c = std.c;
    pub const E = c.E;
    pub const sockaddr = c.sockaddr;
    pub const AF = c.AF;
    pub const pollfd = c.pollfd;
    pub const POLL = c.POLL;
    pub const F = c.F;
    pub const MSG = struct {
        pub const NOSIGNAL: u32 = 0;
    };
    /// SOCK.CLOEXEC and SOCK.NONBLOCK are flags of `socket` on Linux
    /// only: here `socket` sets them with `fcntl`.
    pub const SOCK = struct {
        pub const STREAM: u32 = c.SOCK.STREAM;
        pub const CLOEXEC: u32 = 1 << 28;
        pub const NONBLOCK: u32 = 1 << 29;
    };

    fn ret(rc: anytype) usize {
        if (rc != -1) return @intCast(rc);
        const e: isize = @backingInt(c.errno(@as(c_int, -1)));
        return @bitCast(-e);
    }
    pub fn errno(rc: usize) E {
        const v: isize = @bitCast(rc);
        return if (v < 0 and v > -4096) @fromBackingInt(@intCast(-v)) else .SUCCESS;
    }
    pub fn mkdir(p: [*:0]const u8, mode: u32) usize {
        return ret(c.mkdir(p, @intCast(mode)));
    }
    pub fn rmdir(p: [*:0]const u8) usize {
        return ret(c.rmdir(p));
    }
    pub fn unlink(p: [*:0]const u8) usize {
        return ret(c.unlink(p));
    }
    pub fn getpid() c.pid_t {
        return c.getpid();
    }
    pub fn close(fd: i32) usize {
        return ret(c.close(fd));
    }
    fn setFlags(fd: i32, flags: u32) usize {
        if (flags & SOCK.CLOEXEC != 0 and c.fcntl(fd, c.F.SETFD, @as(c_int, c.FD_CLOEXEC)) == -1) return ret(@as(c_int, -1));
        // macOS gives SIGPIPE on a write to a closed socket: Linux uses MSG_NOSIGNAL.
        const one: c_int = 1;
        _ = c.setsockopt(fd, c.SOL.SOCKET, c.SO.NOSIGPIPE, std.mem.asBytes(&one), @sizeOf(c_int));
        const fl = c.fcntl(fd, c.F.GETFL, @as(c_int, 0));
        if (fl == -1) return ret(@as(c_int, -1));
        // An accepted socket gets O_NONBLOCK of the listener on macOS, and none on Linux.
        const want: c_int = if (flags & SOCK.NONBLOCK != 0) fl | @as(c_int, @bitCast(c.O{ .NONBLOCK = true })) else fl & ~@as(c_int, @bitCast(c.O{ .NONBLOCK = true }));
        return ret(c.fcntl(fd, c.F.SETFL, want));
    }
    pub fn socket(domain: u32, ty: u32, proto: u32) usize {
        const fd = c.socket(@intCast(domain), @intCast(ty & ~(SOCK.CLOEXEC | SOCK.NONBLOCK)), @intCast(proto));
        if (fd == -1) return ret(fd);
        if (errno(setFlags(fd, ty)) != .SUCCESS) {
            _ = c.close(fd);
            return ret(@as(c_int, -1));
        }
        return @intCast(fd);
    }
    pub fn accept4(fd: i32, addr: ?*c.sockaddr, len: ?*c.socklen_t, flags: u32) usize {
        const r = c.accept(fd, addr, len);
        if (r == -1) return ret(r);
        _ = setFlags(r, flags);
        return @intCast(r);
    }
    pub fn bind(fd: i32, addr: *const c.sockaddr, len: c.socklen_t) usize {
        return ret(c.bind(fd, addr, len));
    }
    pub fn listen(fd: i32, n: u32) usize {
        return ret(c.listen(fd, @intCast(n)));
    }
    pub fn connect(fd: i32, addr: *const anyopaque, len: c.socklen_t) usize {
        return ret(c.connect(fd, @ptrCast(@alignCast(addr)), len));
    }
    pub fn fcntl(fd: i32, cmd: i32, arg: usize) usize {
        return ret(c.fcntl(fd, cmd, @as(c_int, @intCast(arg))));
    }
    pub fn open(p: [*:0]const u8, flags: c.O, mode: c.mode_t) usize {
        return ret(c.open(p, flags, mode));
    }
    pub fn flock(fd: i32, op: i32) usize {
        return ret(c.flock(fd, op));
    }
    pub fn read(fd: i32, buf: [*]u8, n: usize) usize {
        return ret(c.read(fd, buf, n));
    }
    pub fn pwrite(fd: i32, buf: [*]const u8, n: usize, off: i64) usize {
        return ret(c.pwrite(fd, buf, n, off));
    }
    pub fn ftruncate(fd: i32, len: i64) usize {
        return ret(c.ftruncate(fd, len));
    }
    pub fn sendto(fd: i32, buf: [*]const u8, n: usize, flags: u32, addr: ?*const c.sockaddr, len: c.socklen_t) usize {
        return ret(c.sendto(fd, buf, n, flags, addr, len));
    }
    pub fn poll(fds: [*]c.pollfd, n: usize, timeout: i32) usize {
        return ret(c.poll(fds, @intCast(n), timeout));
    }
};

pub const Error = error{ OutOfMemory, Unsupported, PathTooLong, SystemFailed, NoAnswer, BadFrame, Died };

const platform = @import("platform.zig");
pub const Result = platform.SharedResult;
pub const Host = platform.SharedHost;

fn isErr(rc: usize) bool {
    return @as(isize, @bitCast(rc)) < 0;
}

/// The longest timeout of one request, in milliseconds.
pub const request_timeout_ms: i32 = 5000;

/// The count of the displays that the process opened.
var opened: std.atomic.Value(u32) = .init(0);

/// The displays that are open in the process, on its main thread: the
/// app of a child interpreter has one of its own. A request of one
/// serves the others while it waits, as their answer comes from the
/// same thread.
var local: ?*Display = null;

pub const Display = struct {
    gpa: std.mem.Allocator,
    dir: []u8,
    sock: [:0]u8,
    fd: i32,
    host: Host,
    /// The name of the app in the table, or null before `register`.
    name: ?[]u8 = null,
    /// The depth of `serve`: a request inside a handler does not serve again
    /// at the same level.
    depth: u32 = 0,
    /// The next display of the process (`local`).
    next_local: ?*Display = null,

    /// Makes the folder `dir` when it does not exist, and listens on a new
    /// socket in it.
    pub fn open(gpa: std.mem.Allocator, dir: []const u8, host: Host) Error!*Display {
        if (!supported) return error.Unsupported;
        var dbuf: [256]u8 = undefined;
        const dz = try zpath(&dbuf, &.{dir});
        _ = sys.mkdir(dz, 0o700);
        const d = try gpa.create(Display);
        errdefer gpa.destroy(d);
        const owned_dir = try gpa.dupe(u8, dir);
        errdefer gpa.free(owned_dir);
        var nbuf: [32]u8 = undefined;
        // A second display of the process, for the app of a child
        // interpreter, gets a socket of its own.
        const n = opened.fetchAdd(1, .monotonic);
        const leaf = (if (n == 0) std.fmt.bufPrint(&nbuf, "s{d}", .{sys.getpid()}) else std.fmt.bufPrint(&nbuf, "s{d}-{d}", .{ sys.getpid(), n })) catch unreachable;
        const sock = try std.mem.concatWithSentinel(gpa, u8, &.{ dir, "/", leaf }, 0);
        errdefer gpa.free(sock);
        var addr: sys.sockaddr.un = .{ .path = @splat(0) };
        if (sock.len >= addr.path.len) return error.PathTooLong;
        @memcpy(addr.path[0..sock.len], sock);
        _ = sys.unlink(sock);
        const rc = sys.socket(sys.AF.UNIX, sys.SOCK.STREAM | sys.SOCK.CLOEXEC | sys.SOCK.NONBLOCK, 0);
        if (isErr(rc)) return error.SystemFailed;
        const fd: i32 = @intCast(rc);
        errdefer _ = sys.close(fd);
        if (isErr(sys.bind(fd, @ptrCast(&addr), @sizeOf(sys.sockaddr.un)))) return error.SystemFailed;
        if (isErr(sys.listen(fd, 16))) return error.SystemFailed;
        d.* = .{ .gpa = gpa, .dir = owned_dir, .sock = sock, .fd = fd, .host = host, .next_local = local };
        local = d;
        return d;
    }

    /// Stops listening, and drops the name and the selections of the app
    /// from the table.
    pub fn close(d: *Display) void {
        var at = &local;
        while (at.*) |x| : (at = &x.next_local) if (x == d) {
            at.* = d.next_local;
            break;
        };
        d.dropMine() catch {};
        _ = sys.close(d.fd);
        _ = sys.unlink(d.sock);
        if (d.name) |n| d.gpa.free(n);
        d.gpa.free(d.sock);
        d.gpa.free(d.dir);
        d.gpa.destroy(d);
    }

    // ---- The table ----

    const Row = struct { kind: []const u8, key: []const u8, sock: []const u8 };

    /// Holds the lock of the table and its rows, in memory of `a`.
    const Table = struct {
        fd: i32,
        rows: std.ArrayListUnmanaged(Row) = .empty,

        fn find(t: *const Table, kind: []const u8, key: []const u8) ?usize {
            for (t.rows.items, 0..) |r, i| if (eql(r.kind, kind) and eql(r.key, key)) return i;
            return null;
        }
    };

    fn lockTable(d: *Display, a: std.mem.Allocator) Error!Table {
        var buf: [256]u8 = undefined;
        const p = try zpath(&buf, &.{ d.dir, "/table" });
        const rc = sys.open(p, .{ .ACCMODE = .RDWR, .CREAT = true, .CLOEXEC = true }, 0o600);
        if (isErr(rc)) return error.SystemFailed;
        const fd: i32 = @intCast(rc);
        errdefer _ = sys.close(fd);
        while (true) {
            const lr = sys.flock(fd, std.posix.LOCK.EX);
            if (!isErr(lr)) break;
            if (sys.errno(lr) != .INTR) return error.SystemFailed;
        }
        var text: std.ArrayListUnmanaged(u8) = .empty;
        var chunk: [4096]u8 = undefined;
        while (true) {
            const n = sys.read(fd, &chunk, chunk.len);
            if (isErr(n)) {
                if (sys.errno(n) == .INTR) continue;
                return error.SystemFailed;
            }
            if (n == 0) break;
            try text.appendSlice(a, chunk[0..n]);
        }
        var t: Table = .{ .fd = fd };
        var lines = std.mem.splitScalar(u8, text.items, '\n');
        while (lines.next()) |line| {
            var f = std.mem.splitScalar(u8, line, '\t');
            const kind = f.next() orelse continue;
            const key = f.next() orelse continue;
            const sock = f.next() orelse continue;
            try t.rows.append(a, .{ .kind = kind, .key = key, .sock = sock });
        }
        return t;
    }

    /// Writes the rows, with no row of a socket that does not answer, and
    /// gives up the lock.
    fn writeTable(t: *Table, a: std.mem.Allocator) Error!void {
        defer _ = sys.close(t.fd);
        var out: std.ArrayListUnmanaged(u8) = .empty;
        for (t.rows.items) |r| {
            if (!alive(r.sock)) continue;
            try out.print(a, "{s}\t{s}\t{s}\n", .{ r.kind, r.key, r.sock });
        }
        if (isErr(sys.ftruncate(t.fd, 0))) return error.SystemFailed;
        var off: usize = 0;
        while (off < out.items.len) {
            const n = sys.pwrite(t.fd, out.items[off..].ptr, out.items.len - off, @intCast(off));
            if (isErr(n)) {
                if (sys.errno(n) == .INTR) continue;
                return error.SystemFailed;
            }
            off += n;
        }
    }

    fn unlockTable(t: *Table) void {
        _ = sys.close(t.fd);
    }

    fn dropMine(d: *Display) Error!void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        var i: usize = 0;
        while (i < t.rows.items.len) {
            if (eql(t.rows.items[i].sock, d.sock)) _ = t.rows.orderedRemove(i) else i += 1;
        }
        try writeTable(&t, a);
    }

    /// Gives the app the name `want`, or `want #2`, `want #3`, and so on
    /// when another app has it, as Tk does. Gives the name.
    pub fn register(d: *Display, want: []const u8) Error![]const u8 {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        if (t.find("app", want)) |i| {
            if (eql(t.rows.items[i].sock, d.sock)) {
                unlockTable(&t);
                return d.name orelse want;
            }
        }
        // The old name of the app goes.
        if (d.name) |old| if (t.find("app", old)) |i| {
            if (eql(t.rows.items[i].sock, d.sock)) _ = t.rows.orderedRemove(i);
        };
        var name: []const u8 = want;
        var n: u32 = 2;
        while (t.find("app", name)) |i| {
            if (!alive(t.rows.items[i].sock)) {
                _ = t.rows.orderedRemove(i);
                continue;
            }
            name = try std.fmt.allocPrint(a, "{s} #{d}", .{ want, n });
            n += 1;
        }
        try t.rows.append(a, .{ .kind = "app", .key = name, .sock = d.sock });
        try writeTable(&t, a);
        const owned = try d.gpa.dupe(u8, name);
        if (d.name) |old| d.gpa.free(old);
        d.name = owned;
        return owned;
    }

    /// Removes the name of the app from the display, as the delete of the
    /// command `send` does in Tk. `register` gives it a name again.
    pub fn unregister(d: *Display) Error!void {
        const old = d.name orelse return;
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        if (t.find("app", old)) |i| {
            if (eql(t.rows.items[i].sock, d.sock)) _ = t.rows.orderedRemove(i);
        }
        try writeTable(&t, a);
        d.gpa.free(old);
        d.name = null;
    }

    /// The names of the apps that answer, in memory of `a`.
    pub fn names(d: *Display, a: std.mem.Allocator) Error![]const []const u8 {
        var t = try d.lockTable(a);
        defer unlockTable(&t);
        var out: std.ArrayListUnmanaged([]const u8) = .empty;
        for (t.rows.items) |r| {
            if (eql(r.kind, "app") and alive(r.sock)) try out.append(a, r.key);
        }
        return out.items;
    }

    /// The socket of the app with the name, in memory of `a`, or null.
    fn appSocket(d: *Display, a: std.mem.Allocator, name: []const u8) Error!?[]const u8 {
        var t = try d.lockTable(a);
        defer unlockTable(&t);
        const i = t.find("app", name) orelse return null;
        return t.rows.items[i].sock;
    }

    /// Makes the app the owner of the selection, and tells the app that
    /// owned it before.
    pub fn own(d: *Display, sel: []const u8) Error!void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        var old: ?[]const u8 = null;
        if (t.find("sel", sel)) |i| {
            old = t.rows.items[i].sock;
            t.rows.items[i].sock = d.sock;
        } else try t.rows.append(a, .{ .kind = "sel", .key = sel, .sock = d.sock });
        try writeTable(&t, a);
        if (old) |o| if (!eql(o, d.sock)) {
            _ = d.request(a, o, &.{ "clear", sel }, .timed) catch {};
        };
    }

    /// Makes the app the one with the keyboard focus of the display, and
    /// tells the app that had it.
    pub fn takeFocus(d: *Display) Error!void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        var old: ?[]const u8 = null;
        if (t.find("focus", "")) |i| {
            old = t.rows.items[i].sock;
            t.rows.items[i].sock = d.sock;
        } else try t.rows.append(a, .{ .kind = "focus", .key = "", .sock = d.sock });
        try writeTable(&t, a);
        // The other app hears of it later, as of a FocusOut event of X11:
        // an app that is busy does not stop this one.
        if (old) |o| if (!eql(o, d.sock)) {
            _ = d.request(a, o, &.{"unfocus"}, .no) catch {};
        };
    }

    /// Drops the selection from the table, and tells the app that owned
    /// it, as XSetSelectionOwner with None does.
    pub fn clear(d: *Display, sel: []const u8) Error!void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        const i = t.find("sel", sel) orelse return unlockTable(&t);
        const old = t.rows.items[i].sock;
        _ = t.rows.orderedRemove(i);
        try writeTable(&t, a);
        if (!eql(old, d.sock)) _ = d.request(a, old, &.{ "clear", sel }, .timed) catch {};
    }

    /// Adds the row of a window of the app, or drops it.
    pub fn window(d: *Display, id: []const u8, on: bool) Error!void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var t = try d.lockTable(a);
        if (t.find("win", id)) |i| _ = t.rows.orderedRemove(i);
        if (on) try t.rows.append(a, .{ .kind = "win", .key = id, .sock = d.sock });
        try writeTable(&t, a);
    }

    /// Sends `embed FIELDS...` to the app of the window, as an event of X
    /// goes to the client of a window. With `wait`, gives the answer, in
    /// memory of `a`; without, "". Null when no app has the window.
    pub fn embed(d: *Display, a: std.mem.Allocator, id: []const u8, fields: []const []const u8, wait: bool) Error!?[]const u8 {
        const s = blk: {
            var t = try d.lockTable(a);
            defer unlockTable(&t);
            const i = t.find("win", id) orelse return null;
            break :blk t.rows.items[i].sock;
        };
        if (!alive(s)) return null;
        const all = try a.alloc([]const u8, fields.len + 1);
        all[0] = "embed";
        @memcpy(all[1..], fields);
        const r = try d.request(a, s, all, if (wait) .timed else .no);
        return r.data;
    }

    /// The interface of the core, `platform.Shared`.
    pub fn shared(d: *Display) platform.Shared {
        return .{ .ctx = d, .vt = &vtable };
    }

    const vtable: platform.Shared.VTable = .{
        .serve = vServe,
        .register = vRegister,
        .unregister = vUnregister,
        .names = vNames,
        .own = vOwn,
        .clear = vClear,
        .focus = vFocus,
        .get = vGet,
        .send = vSend,
        .peer = vPeer,
        .close = vClose,
        .window = vWindow,
        .embed = vEmbed,
    };
    fn vWindow(ctx: *anyopaque, id: []const u8, on: bool) anyerror!void {
        return self(ctx).window(id, on);
    }
    fn vEmbed(ctx: *anyopaque, a: std.mem.Allocator, id: []const u8, fields: []const []const u8, wait: bool) anyerror!?[]const u8 {
        return self(ctx).embed(a, id, fields, wait);
    }
    fn self(ctx: *anyopaque) *Display {
        return @ptrCast(@alignCast(ctx));
    }
    fn vPeer(ctx: *anyopaque, gpa: std.mem.Allocator, host: Host) anyerror!platform.Shared {
        const d: *Display = @ptrCast(@alignCast(ctx));
        const p = try Display.open(gpa, d.dir, host);
        return p.shared();
    }

    fn vClose(ctx: *anyopaque) void {
        const d: *Display = @ptrCast(@alignCast(ctx));
        d.close();
    }

    fn vServe(ctx: *anyopaque) void {
        self(ctx).serve();
    }
    fn vRegister(ctx: *anyopaque, want: []const u8) anyerror![]const u8 {
        return self(ctx).register(want);
    }
    fn vUnregister(ctx: *anyopaque) anyerror!void {
        return self(ctx).unregister();
    }
    fn vNames(ctx: *anyopaque, a: std.mem.Allocator) anyerror![]const []const u8 {
        return self(ctx).names(a);
    }
    fn vOwn(ctx: *anyopaque, sel: []const u8) anyerror!void {
        return self(ctx).own(sel);
    }
    fn vClear(ctx: *anyopaque, sel: []const u8) anyerror!void {
        return self(ctx).clear(sel);
    }
    fn vFocus(ctx: *anyopaque) anyerror!void {
        return self(ctx).takeFocus();
    }
    fn vGet(ctx: *anyopaque, a: std.mem.Allocator, sel: []const u8, typ: []const u8) anyerror!?Result {
        return self(ctx).get(a, sel, typ);
    }
    fn vSend(ctx: *anyopaque, a: std.mem.Allocator, app: []const u8, script: []const u8, wait: bool) anyerror!?Result {
        return self(ctx).send(a, app, script, wait);
    }

    /// The socket of the owner of the selection when another app owns it,
    /// in memory of `a`.
    fn otherOwner(d: *Display, a: std.mem.Allocator, sel: []const u8) Error!?[]const u8 {
        var t = try d.lockTable(a);
        defer unlockTable(&t);
        const i = t.find("sel", sel) orelse return null;
        const s = t.rows.items[i].sock;
        if (eql(s, d.sock)) return null;
        return s;
    }

    /// The value of a selection that another app owns, or null when no
    /// other app owns it.
    pub fn get(d: *Display, a: std.mem.Allocator, sel: []const u8, typ: []const u8) Error!?Result {
        const s = (try d.otherOwner(a, sel)) orelse return null;
        if (!alive(s)) return null;
        return try d.request(a, s, &.{ "get", sel, typ }, .timed);
    }

    /// Sends a script to the app with the name. With `wait` false, it gives
    /// an empty result at once. Null when no app has the name.
    pub fn send(d: *Display, a: std.mem.Allocator, app: []const u8, script: []const u8, wait: bool) Error!?Result {
        const s = (try d.appSocket(a, app)) orelse return null;
        if (!alive(s)) return null;
        // As in Tk, a send waits until the app answers or ends.
        return try d.request(a, s, &.{ "send", script }, if (wait) .forever else .no);
    }

    // ---- The wire ----

    /// How long `request` waits for the answer: not at all, up to
    /// `request_timeout_ms`, or until the app answers or ends.
    const Wait = enum { no, timed, forever };

    /// Connects to the socket, writes the frame of the fields, and with
    /// `wait` reads the answer while it serves its own socket. An app that
    /// ends before it answers gives `error.Died`.
    fn request(d: *Display, a: std.mem.Allocator, sock: []const u8, fields: []const []const u8, wait: Wait) Error!Result {
        // A full queue empties when the other app serves: this one
        // serves its own socket meanwhile.
        var tries: i32 = 0;
        const fd = while (true) {
            break connectTo(sock) catch |e| switch (e) {
                error.Busy => {
                    if (tries * 20 >= request_timeout_ms) return error.NoAnswer;
                    tries += 1;
                    var pfd = [1]sys.pollfd{.{ .fd = d.fd, .events = sys.POLL.IN, .revents = 0 }};
                    if (sys.poll(&pfd, 1, 20) == 1) d.serve();
                    d.serveLocal();
                    continue;
                },
                else => |e2| return e2,
            };
        };
        defer _ = sys.close(fd);
        try writeFrame(a, fd, fields);
        if (wait == .no) return .{ .ok = true, .data = "" };
        var waited: i32 = 0;
        while (wait == .forever or waited < request_timeout_ms) {
            var pfd = [2]sys.pollfd{
                .{ .fd = fd, .events = sys.POLL.IN, .revents = 0 },
                .{ .fd = d.fd, .events = sys.POLL.IN, .revents = 0 },
            };
            const step: i32 = 20;
            const rc = sys.poll(&pfd, 2, if (local != null and local.?.next_local != null) 1 else step);
            d.serveLocal();
            if (isErr(rc)) {
                if (sys.errno(rc) == .INTR) continue;
                return error.SystemFailed;
            }
            if (rc == 0) {
                waited += if (local != null and local.?.next_local != null) 1 else step;
                continue;
            }
            if (pfd[1].revents != 0) d.serve();
            if (pfd[0].revents != 0) {
                const f = try readFrame(a, fd, request_timeout_ms);
                if (f.len >= 2 and eql(f[0], "ok")) return .{ .ok = true, .data = f[1] };
                if (f.len >= 4 and eql(f[0], "err")) return .{ .ok = false, .data = f[1], .info = f[2], .code = f[3] };
                return error.BadFrame;
            }
        }
        return error.NoAnswer;
    }

    /// Serves the other displays of the process (`local`).
    fn serveLocal(d: *Display) void {
        var x = local;
        while (x) |o| : (x = o.next_local) if (o != d) o.serve();
    }

    /// Answers each request that waits on the socket of the app.
    pub fn serve(d: *Display) void {
        d.depth += 1;
        defer d.depth -= 1;
        while (true) {
            const rc = sys.accept4(d.fd, null, null, sys.SOCK.CLOEXEC);
            if (isErr(rc)) return;
            const fd: i32 = @intCast(rc);
            d.answer(fd);
            _ = sys.close(fd);
        }
    }

    fn answer(d: *Display, fd: i32) void {
        var arena = std.heap.ArenaAllocator.init(d.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const f = readFrame(a, fd, 2000) catch return;
        if (f.len == 0) return;
        var r: Result = .{ .ok = false, .data = "bad request" };
        if (eql(f[0], "get") and f.len == 3) {
            r = d.host.get(d.host.ctx, a, f[1], f[2]);
        } else if (eql(f[0], "clear") and f.len == 2) {
            d.host.lost(d.host.ctx, f[1]);
            r = .{ .ok = true, .data = "" };
        } else if (eql(f[0], "unfocus") and f.len == 1) {
            d.host.unfocus(d.host.ctx);
            r = .{ .ok = true, .data = "" };
        } else if (eql(f[0], "send") and f.len == 2) {
            r = d.host.send(d.host.ctx, a, f[1]);
        } else if (eql(f[0], "embed")) {
            r = .{ .ok = true, .data = if (d.host.embed) |e| e(d.host.ctx, a, f[1..]) else "" };
        }
        const out: []const []const u8 = if (r.ok) &.{ "ok", r.data } else &.{ "err", r.data, r.info, r.code };
        writeFrame(a, fd, out) catch {};
    }
};

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The path of the parts with a 0 at the end, in `buf`.
fn zpath(buf: []u8, parts: []const []const u8) Error![*:0]const u8 {
    var n: usize = 0;
    for (parts) |p| {
        if (n + p.len + 1 > buf.len) return error.PathTooLong;
        @memcpy(buf[n .. n + p.len], p);
        n += p.len;
    }
    buf[n] = 0;
    return @ptrCast(buf[0..n :0]);
}

/// Connects with no wait. A full queue of the listener gives
/// `error.Busy`: the app lives, but it has not taken its connections.
/// The socket blocks after the connect.
fn connectTo(sock: []const u8) (Error || error{Busy})!i32 {
    var addr: sys.sockaddr.un = .{ .path = @splat(0) };
    if (sock.len >= addr.path.len) return error.PathTooLong;
    @memcpy(addr.path[0..sock.len], sock);
    const rc = sys.socket(sys.AF.UNIX, sys.SOCK.STREAM | sys.SOCK.CLOEXEC | sys.SOCK.NONBLOCK, 0);
    if (isErr(rc)) return error.SystemFailed;
    const fd: i32 = @intCast(rc);
    const cr = sys.connect(fd, @ptrCast(&addr), @sizeOf(sys.sockaddr.un));
    if (isErr(cr)) {
        _ = sys.close(fd);
        const e = sys.errno(cr);
        if (e == .AGAIN) return error.Busy;
        // macOS refuses a connect when the queue of the listener is
        // full, where Linux gives EAGAIN: a socket of a live process is
        // busy, and a socket of a process that ended is stale.
        if (builtin.os.tag.isDarwin() and e == .CONNREFUSED and processLives(sock)) return error.Busy;
        return error.NoAnswer;
    }
    _ = sys.fcntl(fd, sys.F.SETFL, 0);
    return fd;
}

/// True when the process of a socket `.../sPID` or `.../sPID-N` runs.
fn processLives(sock: []const u8) bool {
    const leaf = std.fs.path.basename(sock);
    if (leaf.len < 2 or leaf[0] != 's') return false;
    const end = std.mem.indexOfScalar(u8, leaf, '-') orelse leaf.len;
    const pid = std.fmt.parseInt(i32, leaf[1..end], 10) catch return false;
    if (pid <= 0) return false;
    if (std.c.kill(pid, @fromBackingInt(@intCast(0))) == 0) return true;
    return std.c.errno(@as(c_int, -1)) == .PERM;
}

test "processLives reads the process of a socket" {
    if (!builtin.os.tag.isDarwin()) return error.SkipZigTest;
    var buf: [64]u8 = undefined;
    try std.testing.expect(processLives(try std.fmt.bufPrint(&buf, "/d/s{d}", .{std.c.getpid()})));
    try std.testing.expect(processLives(try std.fmt.bufPrint(&buf, "/d/s{d}-2", .{std.c.getpid()})));
    try std.testing.expect(!processLives("/d/s999999999"));
    try std.testing.expect(!processLives("/d/table"));
}

/// True when a process listens on the socket.
fn alive(sock: []const u8) bool {
    const fd = connectTo(sock) catch |e| return e == error.Busy;
    _ = sys.close(fd);
    return true;
}

fn writeAll(fd: i32, b: []const u8) Error!void {
    var off: usize = 0;
    while (off < b.len) {
        const rc = sys.sendto(fd, b[off..].ptr, b.len - off, sys.MSG.NOSIGNAL, null, 0);
        if (isErr(rc)) {
            if (sys.errno(rc) == .INTR) continue;
            return error.SystemFailed;
        }
        off += rc;
    }
}

fn writeFrame(a: std.mem.Allocator, fd: i32, fields: []const []const u8) Error!void {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    try out.appendNTimes(a, 0, 4);
    for (fields) |f| {
        var len: [4]u8 = undefined;
        std.mem.writeInt(u32, &len, @intCast(f.len), .little);
        try out.appendSlice(a, &len);
        try out.appendSlice(a, f);
    }
    std.mem.writeInt(u32, out.items[0..4], @intCast(out.items.len - 4), .little);
    try writeAll(fd, out.items);
}

fn readExact(fd: i32, out: []u8, timeout_ms: i32) Error!void {
    var off: usize = 0;
    while (off < out.len) {
        var pfd = [1]sys.pollfd{.{ .fd = fd, .events = sys.POLL.IN, .revents = 0 }};
        const pr = sys.poll(&pfd, 1, timeout_ms);
        if (isErr(pr)) {
            if (sys.errno(pr) == .INTR) continue;
            return error.SystemFailed;
        }
        if (pr == 0) return error.NoAnswer;
        const rc = sys.read(fd, out[off..].ptr, out.len - off);
        if (isErr(rc)) {
            if (sys.errno(rc) == .INTR) continue;
            // An app that ends with the request unread resets the socket.
            if (sys.errno(rc) == .CONNRESET) return error.Died;
            return error.SystemFailed;
        }
        // The other end closed: before the frame, the app ended.
        if (rc == 0) return if (off == 0) error.Died else error.BadFrame;
        off += rc;
    }
}

/// The fields of one frame, in memory of `a`.
fn readFrame(a: std.mem.Allocator, fd: i32, timeout_ms: i32) Error![]const []const u8 {
    var len: [4]u8 = undefined;
    try readExact(fd, &len, timeout_ms);
    const n = std.mem.readInt(u32, &len, .little);
    if (n > 256 << 20) return error.BadFrame;
    const body = try a.alloc(u8, n);
    try readExact(fd, body, timeout_ms);
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    var i: usize = 0;
    while (i < body.len) {
        if (i + 4 > body.len) return error.BadFrame;
        const fl = std.mem.readInt(u32, body[i..][0..4], .little);
        i += 4;
        if (i + fl > body.len) return error.BadFrame;
        try out.append(a, body[i .. i + fl]);
        i += fl;
    }
    return out.items;
}

// ---- Tests ----

const TestHost = struct {
    value: []const u8 = "",
    lost: u32 = 0,
    unfocused: u32 = 0,

    fn get(ctx: *anyopaque, a: std.mem.Allocator, sel: []const u8, typ: []const u8) Result {
        const h: *TestHost = @ptrCast(@alignCast(ctx));
        if (!eql(typ, "STRING")) return .{ .ok = false, .data = std.fmt.allocPrint(a, "{s} selection doesn't exist or form \"{s}\" not defined", .{ sel, typ }) catch "" };
        return .{ .ok = true, .data = h.value };
    }
    fn lostFn(ctx: *anyopaque, _: []const u8) void {
        const h: *TestHost = @ptrCast(@alignCast(ctx));
        h.lost += 1;
    }
    fn sendFn(_: *anyopaque, a: std.mem.Allocator, script: []const u8) Result {
        return .{ .ok = true, .data = std.fmt.allocPrint(a, "ran {s}", .{script}) catch "" };
    }
    fn unfocusFn(ctx: *anyopaque) void {
        const h: *TestHost = @ptrCast(@alignCast(ctx));
        h.unfocused += 1;
    }
    fn host(h: *TestHost) Host {
        return .{ .ctx = h, .get = get, .lost = lostFn, .send = sendFn, .unfocus = unfocusFn };
    }
};

fn testDir(buf: []u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "/tmp/ztk-hdisplay-test-{d}", .{sys.getpid()});
}

test "hdisplay: names, a selection, and a send between two displays" {
    if (!supported) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    var dbuf: [64]u8 = undefined;
    const dir = try testDir(&dbuf);
    var ha: TestHost = .{};
    var hb: TestHost = .{ .value = "from b" };
    defer {
        var pbuf: [96]u8 = undefined;
        if (zpath(&pbuf, &.{ dir, "/table" })) |p| _ = sys.unlink(p) else |_| {}
        if (zpath(&pbuf, &.{dir})) |p| _ = sys.rmdir(p) else |_| {}
    }
    const a = try Display.open(gpa, dir, ha.host());
    defer a.close();
    // The second display of the same process needs its own socket.
    const b = blk: {
        const d = try gpa.create(Display);
        errdefer gpa.destroy(d);
        const sock = try std.mem.concatWithSentinel(gpa, u8, &.{ dir, "/second" }, 0);
        var addr: sys.sockaddr.un = .{ .path = @splat(0) };
        @memcpy(addr.path[0..sock.len], sock);
        _ = sys.unlink(sock);
        const fd: i32 = @intCast(sys.socket(sys.AF.UNIX, sys.SOCK.STREAM | sys.SOCK.CLOEXEC | sys.SOCK.NONBLOCK, 0));
        try std.testing.expect(!isErr(sys.bind(fd, @ptrCast(&addr), @sizeOf(sys.sockaddr.un))));
        try std.testing.expect(!isErr(sys.listen(fd, 16)));
        d.* = .{ .gpa = gpa, .dir = try gpa.dupe(u8, dir), .sock = sock, .fd = fd, .host = hb.host() };
        break :blk d;
    };
    defer b.close();
    try std.testing.expectEqualStrings("app", try a.register("app"));
    try std.testing.expectEqualStrings("app #2", try b.register("app"));
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const ar = arena.allocator();
    try std.testing.expectEqual(@as(usize, 2), (try a.names(ar)).len);
    // B serves on a thread while A waits.
    const Server = struct {
        fn run(d: *Display, stop: *std.atomic.Value(bool)) void {
            while (!stop.load(.acquire)) {
                d.serve();
                var pfd = [1]sys.pollfd{.{ .fd = d.fd, .events = sys.POLL.IN, .revents = 0 }};
                _ = sys.poll(&pfd, 1, 10);
            }
        }
    };
    var stop = std.atomic.Value(bool).init(false);
    const th = try std.Thread.spawn(.{}, Server.run, .{ b, &stop });
    var joined = false;
    defer if (!joined) {
        stop.store(true, .release);
        th.join();
    };
    try b.own("PRIMARY");
    try std.testing.expect((try b.get(ar, "PRIMARY", "STRING")) == null);
    const r = (try a.get(ar, "PRIMARY", "STRING")).?;
    try std.testing.expect(r.ok);
    try std.testing.expectEqualStrings("from b", r.data);
    const bad = (try a.get(ar, "PRIMARY", "BOGUS")).?;
    try std.testing.expect(!bad.ok);
    const s = (try a.send(ar, "app #2", "x", true)).?;
    try std.testing.expectEqualStrings("ran x", s.data);
    try std.testing.expect((try a.send(ar, "nobody", "x", true)) == null);
    // A owns PRIMARY now: B hears that it lost it.
    try a.own("PRIMARY");
    try std.testing.expectEqual(@as(u32, 1), hb.lost);
    try std.testing.expect((try a.get(ar, "PRIMARY", "STRING")) == null);
    // B gets the keyboard, then A: B hears that it lost it. B serves on
    // this thread from here.
    stop.store(true, .release);
    th.join();
    joined = true;
    try b.takeFocus();
    try a.takeFocus();
    // B hears of it when it serves.
    b.serve();
    try std.testing.expectEqual(@as(u32, 1), hb.unfocused);
    try std.testing.expectEqual(@as(u32, 0), ha.unfocused);
    // With no name, B gets no script.
    try b.unregister();
    try std.testing.expect((try a.send(ar, "app #2", "x", true)) == null);
}
