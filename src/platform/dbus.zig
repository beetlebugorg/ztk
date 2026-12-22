//! A client of the D-Bus wire protocol on a Unix socket, with no library.
//! It connects to the session bus of DBUS_SESSION_BUS_ADDRESS (`unix:path=`
//! or `unix:abstract=`), authenticates with EXTERNAL and the user id, and
//! sends `Hello`. `call` sends a method call and reads messages until its
//! reply. The signals that arrive in the meantime go to a list, and
//! `waitSignal` reads that list and then the socket. Each message is little
//! endian, and a big-endian message from the bus gives `error.BadMessage`.
//! A connection of `fromFdWith(.{ .unix_fds = true })` asks for file
//! descriptors with `NEGOTIATE_UNIX_FD` and reads with `recvmsg`, so the
//! descriptors that come with a message (`SCM_RIGHTS`) wait in a list
//! for `takeFd`, such as the device of udisks2 (`udisks.zig`).
//! The code follows the D-Bus specification (docs/references/dbus.md):
//! the marshaling of each type, the header fields, and the SASL lines.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const linux = std.os.linux;

pub const Error = error{ ConnectFailed, AuthFailed, Disconnected, BadMessage, Timeout, CallFailed, OutOfMemory };

pub const MsgType = enum(u8) { invalid = 0, method_call = 1, method_return = 2, @"error" = 3, signal = 4, _ };

/// The header field codes.
const F = struct {
    const path = 1;
    const interface = 2;
    const member = 3;
    const error_name = 4;
    const reply_serial = 5;
    const destination = 6;
    const sender = 7;
    const signature = 8;
};

fn isErr(rc: usize) bool {
    return @as(isize, @bitCast(rc)) < 0;
}

// ---- Marshaling ----

/// Writes the values of a body or a header. Each value is aligned to its
/// size from the start of the buffer, and a message body starts at a
/// multiple of 8, so the alignment is the same as in the message.
pub const Writer = struct {
    gpa: std.mem.Allocator,
    buf: std.ArrayListUnmanaged(u8) = .empty,
    /// Set after an allocation failure. `bytes` then gives `error.OutOfMemory`.
    failed: bool = false,

    pub fn deinit(w: *Writer) void {
        w.buf.deinit(w.gpa);
    }

    pub fn bytes(w: *const Writer) Error![]const u8 {
        if (w.failed) return error.OutOfMemory;
        return w.buf.items;
    }

    pub fn alignTo(w: *Writer, n: usize) void {
        while (w.buf.items.len % n != 0) w.raw(&.{0});
    }

    pub fn raw(w: *Writer, b: []const u8) void {
        w.buf.appendSlice(w.gpa, b) catch {
            w.failed = true;
        };
    }

    pub fn byte(w: *Writer, v: u8) void {
        w.raw(&.{v});
    }

    pub fn uint(w: *Writer, v: u32) void {
        w.alignTo(4);
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .little);
        w.raw(&b);
    }

    pub fn int(w: *Writer, v: i32) void {
        w.uint(@bitCast(v));
    }

    pub fn boolean(w: *Writer, v: bool) void {
        w.uint(@intFromBool(v));
    }

    pub fn uint64(w: *Writer, v: u64) void {
        w.alignTo(8);
        var b: [8]u8 = undefined;
        std.mem.writeInt(u64, &b, v, .little);
        w.raw(&b);
    }

    /// A string or an object path: the length, the bytes, and a 0.
    pub fn string(w: *Writer, s: []const u8) void {
        w.uint(@intCast(s.len));
        w.raw(s);
        w.raw(&.{0});
    }

    /// A signature: a one-byte length, the bytes, and a 0.
    pub fn signature(w: *Writer, s: []const u8) void {
        w.byte(@intCast(s.len));
        w.raw(s);
        w.raw(&.{0});
    }

    /// Starts an array of elements with the alignment `elem_align`. Give
    /// the result to `endArray`. The length leaves out the padding before
    /// the first element.
    pub fn beginArray(w: *Writer, elem_align: usize) [2]usize {
        w.uint(0);
        const at = w.buf.items.len - 4;
        w.alignTo(elem_align);
        return .{ at, w.buf.items.len };
    }

    pub fn endArray(w: *Writer, a: [2]usize) void {
        if (w.failed) return;
        std.mem.writeInt(u32, w.buf.items[a[0]..][0..4], @intCast(w.buf.items.len - a[1]), .little);
    }

    /// A struct or a dict entry starts at a multiple of 8.
    pub fn beginStruct(w: *Writer) void {
        w.alignTo(8);
    }

    /// A variant: its signature. The value follows.
    pub fn variant(w: *Writer, sig: []const u8) void {
        w.signature(sig);
    }

    /// An array of bytes with a 0 at the end, as the portals give paths (`ay`).
    pub fn byteString(w: *Writer, s: []const u8) void {
        const a = w.beginArray(1);
        w.raw(s);
        w.raw(&.{0});
        w.endArray(a);
    }

    /// One entry `{sv}` of a dictionary, with a string value.
    pub fn dictString(w: *Writer, key: []const u8, v: []const u8) void {
        w.beginStruct();
        w.string(key);
        w.variant("s");
        w.string(v);
    }

    pub fn dictBool(w: *Writer, key: []const u8, v: bool) void {
        w.beginStruct();
        w.string(key);
        w.variant("b");
        w.boolean(v);
    }
};

/// Reads the values of a body. A value past the end gives `error.BadMessage`.
pub const Reader = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn alignTo(r: *Reader, n: usize) Error!void {
        const p = std.mem.alignForward(usize, r.pos, n);
        if (p > r.data.len) return error.BadMessage;
        r.pos = p;
    }

    fn take(r: *Reader, n: usize) Error![]const u8 {
        if (r.pos + n > r.data.len) return error.BadMessage;
        defer r.pos += n;
        return r.data[r.pos..][0..n];
    }

    pub fn byte(r: *Reader) Error!u8 {
        return (try r.take(1))[0];
    }

    pub fn uint(r: *Reader) Error!u32 {
        try r.alignTo(4);
        return std.mem.readInt(u32, (try r.take(4))[0..4], .little);
    }

    pub fn boolean(r: *Reader) Error!bool {
        return try r.uint() != 0;
    }

    pub fn uint64(r: *Reader) Error!u64 {
        try r.alignTo(8);
        return std.mem.readInt(u64, (try r.take(8))[0..8], .little);
    }

    pub fn double(r: *Reader) Error!f64 {
        try r.alignTo(8);
        return @bitCast(std.mem.readInt(u64, (try r.take(8))[0..8], .little));
    }

    pub fn string(r: *Reader) Error![]const u8 {
        const n = try r.uint();
        const s = try r.take(n);
        _ = try r.take(1);
        return s;
    }

    pub fn signature(r: *Reader) Error![]const u8 {
        const n = try r.byte();
        const s = try r.take(n);
        _ = try r.take(1);
        return s;
    }

    /// Reads the length of an array and gives the end of its elements.
    pub fn beginArray(r: *Reader, elem_align: usize) Error!usize {
        const n = try r.uint();
        try r.alignTo(elem_align);
        if (r.pos + n > r.data.len) return error.BadMessage;
        return r.pos + n;
    }

    /// Skips one complete type of a signature, from `sig[i.*]`.
    pub fn skip(r: *Reader, sig: []const u8, i: *usize) Error!void {
        if (i.* >= sig.len) return error.BadMessage;
        const ch = sig[i.*];
        i.* += 1;
        switch (ch) {
            'y' => _ = try r.take(1),
            'b', 'i', 'u', 'h' => _ = try r.uint(),
            'n', 'q' => {
                try r.alignTo(2);
                _ = try r.take(2);
            },
            'x', 't', 'd' => {
                try r.alignTo(8);
                _ = try r.take(8);
            },
            's', 'o' => _ = try r.string(),
            'g' => _ = try r.signature(),
            'v' => {
                const vs = try r.signature();
                var k: usize = 0;
                try r.skip(vs, &k);
            },
            'a' => {
                const elem_align = alignOf(sig, i.*);
                const end = try r.beginArray(elem_align);
                const start_sig = i.*;
                var j = start_sig;
                // Find the end of the element type with an empty walk.
                try skipSig(sig, &j);
                while (r.pos < end) {
                    var k = start_sig;
                    try r.skip(sig, &k);
                }
                if (r.pos != end) return error.BadMessage;
                i.* = j;
            },
            '(', '{' => {
                try r.alignTo(8);
                const close: u8 = if (ch == '(') ')' else '}';
                while (i.* < sig.len and sig[i.*] != close) try r.skip(sig, i);
                if (i.* >= sig.len) return error.BadMessage;
                i.* += 1;
            },
            else => return error.BadMessage,
        }
    }
};

/// The alignment of the type at `sig[i]`.
fn alignOf(sig: []const u8, i: usize) usize {
    if (i >= sig.len) return 1;
    return switch (sig[i]) {
        'y', 'g', 'v' => 1,
        'n', 'q' => 2,
        'x', 't', 'd', '(', '{' => 8,
        else => 4,
    };
}

/// Moves `i` past one complete type of a signature.
fn skipSig(sig: []const u8, i: *usize) Error!void {
    if (i.* >= sig.len) return error.BadMessage;
    const ch = sig[i.*];
    i.* += 1;
    switch (ch) {
        'a' => try skipSig(sig, i),
        '(', '{' => {
            const close: u8 = if (ch == '(') ')' else '}';
            while (i.* < sig.len and sig[i.*] != close) try skipSig(sig, i);
            if (i.* >= sig.len) return error.BadMessage;
            i.* += 1;
        },
        else => {},
    }
}

// ---- Messages ----

/// One message from the bus. The strings point into `raw`.
pub const Message = struct {
    raw: []u8,
    type: MsgType,
    serial: u32,
    reply_serial: u32 = 0,
    path: []const u8 = "",
    interface: []const u8 = "",
    member: []const u8 = "",
    error_name: []const u8 = "",
    sender: []const u8 = "",
    destination: []const u8 = "",
    signature: []const u8 = "",
    body: []const u8 = "",

    pub fn deinit(m: Message, gpa: std.mem.Allocator) void {
        gpa.free(m.raw);
    }

    pub fn reader(m: *const Message) Reader {
        return .{ .data = m.body };
    }

    /// Parses a complete message. The message keeps `raw`.
    pub fn parse(raw: []u8) Error!Message {
        if (raw.len < 16 or raw[0] != 'l' or raw[3] != 1) return error.BadMessage;
        var m: Message = .{ .raw = raw, .type = @fromBackingInt(@intCast(raw[1])), .serial = std.mem.readInt(u32, raw[8..12], .little) };
        const body_len = std.mem.readInt(u32, raw[4..8], .little);
        var r: Reader = .{ .data = raw, .pos = 12 };
        const end = try r.beginArray(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const code = try r.byte();
            const sig = try r.signature();
            if (sig.len != 1) {
                var k: usize = 0;
                try r.skip(sig, &k);
                continue;
            }
            switch (sig[0]) {
                's', 'o' => {
                    const s = try r.string();
                    switch (code) {
                        F.path => m.path = s,
                        F.interface => m.interface = s,
                        F.member => m.member = s,
                        F.error_name => m.error_name = s,
                        F.sender => m.sender = s,
                        F.destination => m.destination = s,
                        else => {},
                    }
                },
                'g' => {
                    const s = try r.signature();
                    if (code == F.signature) m.signature = s;
                },
                'u' => {
                    const v = try r.uint();
                    if (code == F.reply_serial) m.reply_serial = v;
                },
                else => {
                    var k: usize = 0;
                    try r.skip(sig, &k);
                },
            }
        }
        try r.alignTo(8);
        if (r.pos + body_len != raw.len) return error.BadMessage;
        m.body = raw[r.pos..];
        return m;
    }
};

/// The size of a complete message from its first 16 bytes.
pub fn messageSize(head: *const [16]u8) Error!usize {
    if (head[0] != 'l') return error.BadMessage;
    const body_len = std.mem.readInt(u32, head[4..8], .little);
    const fields_len = std.mem.readInt(u32, head[12..16], .little);
    if (body_len > 1 << 27 or fields_len > 1 << 26) return error.BadMessage;
    return std.mem.alignForward(usize, 16 + fields_len, 8) + body_len;
}

/// The fields of a message to send.
pub const Call = struct {
    type: MsgType = .method_call,
    destination: []const u8 = "",
    path: []const u8 = "",
    interface: []const u8 = "",
    member: []const u8 = "",
    error_name: []const u8 = "",
    reply_serial: u32 = 0,
    signature: []const u8 = "",
    body: []const u8 = "",
    /// No reply: the flag NO_REPLY_EXPECTED.
    no_reply: bool = false,
};

/// Writes a whole message: the header, its fields, the padding, and the body.
pub fn encode(gpa: std.mem.Allocator, serial: u32, c: Call) Error![]u8 {
    var w: Writer = .{ .gpa = gpa };
    errdefer w.deinit();
    w.byte('l');
    w.byte(@backingInt(c.type));
    w.byte(if (c.no_reply) 1 else 0);
    w.byte(1);
    w.uint(@intCast(c.body.len));
    w.uint(serial);
    const a = w.beginArray(8);
    const strs = [_]struct { u8, u8, []const u8 }{
        .{ F.path, 'o', c.path },
        .{ F.interface, 's', c.interface },
        .{ F.member, 's', c.member },
        .{ F.error_name, 's', c.error_name },
        .{ F.destination, 's', c.destination },
    };
    for (strs) |f| if (f[2].len > 0) {
        w.beginStruct();
        w.byte(f[0]);
        w.signature(&.{f[1]});
        w.string(f[2]);
    };
    if (c.reply_serial != 0) {
        w.beginStruct();
        w.byte(F.reply_serial);
        w.signature("u");
        w.uint(c.reply_serial);
    }
    if (c.signature.len > 0) {
        w.beginStruct();
        w.byte(F.signature);
        w.signature("g");
        w.signature(c.signature);
    }
    w.endArray(a);
    w.alignTo(8);
    w.raw(c.body);
    _ = try w.bytes();
    return w.buf.toOwnedSlice(gpa) catch error.OutOfMemory;
}

// ---- The connection ----

pub const Conn = struct {
    gpa: std.mem.Allocator,
    fd: i32,
    serial: u32 = 0,
    /// The unique name of the connection, from `Hello`.
    unique: []u8 = &.{},
    /// The signals that `call` read before its reply.
    pending: std.ArrayListUnmanaged(Message) = .empty,
    /// The objects of this client: the handler answers the method calls
    /// to them. It gives false for a call that it does not know.
    objects: ?Objects = null,
    /// The connection asked for file descriptors (`NEGOTIATE_UNIX_FD`).
    unix_fds: bool = false,
    /// The descriptors that came with the messages, oldest first.
    fds: std.ArrayListUnmanaged(i32) = .empty,
    /// While set, each wait ends at this time (monotonic microseconds),
    /// with `error.Timeout`: the shared limit of the startup reads.
    deadline_us: ?i64 = null,
    /// True after a wait ended at `deadline_us`.
    timed_out: bool = false,
    /// The error reply of the last `call`, when it gave
    /// `error.CallFailed`.
    failed: ?Message = null,

    pub const Objects = struct {
        ctx: *anyopaque,
        call: *const fn (ctx: *anyopaque, c: *Conn, msg: *const Message) bool,
    };

    /// Connects to the first address of a bus address list that works.
    pub fn connect(gpa: std.mem.Allocator, address: []const u8) Error!*Conn {
        return connectWith(gpa, address, .{});
    }

    pub fn connectWith(gpa: std.mem.Allocator, address: []const u8, o: Options) Error!*Conn {
        var it = std.mem.splitScalar(u8, address, ';');
        while (it.next()) |a| {
            const fd = connectOne(a, o.deadline_us) catch |e| {
                if (e == error.Timeout) return e;
                continue;
            };
            return fromFdWith(gpa, fd, o);
        }
        return error.ConnectFailed;
    }

    /// With a deadline the connect does not block: a full backlog of the
    /// server (EAGAIN) tries again each 5 ms until the deadline.
    fn connectOne(a: []const u8, deadline_us: ?i64) Error!i32 {
        if (!std.mem.startsWith(u8, a, "unix:")) return error.ConnectFailed;
        var addr: linux.sockaddr.un = .{ .path = @splat(0) };
        var len: usize = 0;
        var kv = std.mem.splitScalar(u8, a[5..], ',');
        while (kv.next()) |p| {
            const eq = std.mem.indexOfScalar(u8, p, '=') orelse continue;
            const key = p[0..eq];
            const val = p[eq + 1 ..];
            const abstract = std.mem.eql(u8, key, "abstract");
            if (!abstract and !std.mem.eql(u8, key, "path")) continue;
            // An abstract name starts with a 0 byte. A value has no escapes here.
            const off: usize = @intFromBool(abstract);
            if (off + val.len >= addr.path.len or std.mem.indexOfScalar(u8, val, '%') != null) return error.ConnectFailed;
            @memcpy(addr.path[off..][0..val.len], val);
            len = off + val.len + @intFromBool(!abstract);
        }
        if (len == 0) return error.ConnectFailed;
        const nb: u32 = if (deadline_us != null) linux.SOCK.NONBLOCK else 0;
        const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC | nb, 0);
        if (isErr(rc)) return error.ConnectFailed;
        const fd: i32 = @intCast(rc);
        errdefer _ = linux.close(fd);
        const slen: linux.socklen_t = @intCast(@sizeOf(linux.sa_family_t) + len);
        const end = deadline_us orelse {
            if (isErr(linux.connect(fd, &addr, slen))) return error.ConnectFailed;
            return fd;
        };
        while (true) {
            const cr = linux.connect(fd, &addr, slen);
            if (!isErr(cr)) break;
            switch (linux.errno(cr)) {
                .INTR => continue,
                .AGAIN => {
                    const left = @divTrunc(end - nowUs() + 999, 1000);
                    if (left <= 0) return error.Timeout;
                    var pfd = [1]linux.pollfd{.{ .fd = -1, .events = 0, .revents = 0 }};
                    _ = linux.poll(&pfd, 1, @intCast(@min(5, left)));
                },
                .INPROGRESS => {
                    // Wait for POLLOUT, then read the result of the connect.
                    var pfd = [1]linux.pollfd{.{ .fd = fd, .events = linux.POLL.OUT, .revents = 0 }};
                    while (true) {
                        const left = @divTrunc(end - nowUs() + 999, 1000);
                        if (left <= 0) return error.Timeout;
                        const pr = linux.poll(&pfd, 1, @intCast(left));
                        if (isErr(pr)) {
                            if (linux.errno(pr) == .INTR) continue;
                            return error.ConnectFailed;
                        }
                        if (pr == 0) return error.Timeout;
                        break;
                    }
                    var err: i32 = 0;
                    var el: linux.socklen_t = @sizeOf(i32);
                    if (isErr(linux.getsockopt(fd, linux.SOL.SOCKET, linux.SO.ERROR, @ptrCast(&err), &el)) or err != 0) return error.ConnectFailed;
                    break;
                },
                else => return error.ConnectFailed,
            }
        }
        // The waits of the connection poll, so the socket blocks again.
        const fl = linux.fcntl(fd, linux.F.GETFL, 0);
        _ = linux.fcntl(fd, linux.F.SETFL, fl & ~@as(usize, @as(u32, @bitCast(linux.O{ .NONBLOCK = true }))));
        return fd;
    }

    pub const Options = struct {
        unix_fds: bool = false,
        /// The end of each wait of the connect, the auth, and `Hello`, in
        /// the monotonic microseconds of `nowUs`. Null: no end.
        deadline_us: ?i64 = null,
    };

    /// Authenticates on a connected socket and sends `Hello`.
    pub fn fromFd(gpa: std.mem.Allocator, fd: i32) Error!*Conn {
        return fromFdWith(gpa, fd, .{});
    }

    pub fn fromFdWith(gpa: std.mem.Allocator, fd: i32, o: Options) Error!*Conn {
        const c = try gpa.create(Conn);
        c.* = .{ .gpa = gpa, .fd = fd, .unix_fds = o.unix_fds, .deadline_us = o.deadline_us };
        errdefer {
            c.clearFailed();
            _ = linux.close(fd);
            gpa.destroy(c);
        }
        try c.auth();
        const reply = try c.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "Hello" }, 5000);
        defer reply.deinit(gpa);
        var r = reply.reader();
        c.unique = try gpa.dupe(u8, try r.string());
        c.deadline_us = null;
        return c;
    }

    /// The oldest descriptor that came with a message, or null. The
    /// caller closes it.
    pub fn takeFd(c: *Conn) ?i32 {
        if (c.fds.items.len == 0) return null;
        return c.fds.orderedRemove(0);
    }

    pub fn deinit(c: *Conn) void {
        for (c.fds.items) |f| _ = linux.close(f);
        c.fds.deinit(c.gpa);
        _ = linux.close(c.fd);
        for (c.pending.items) |m| m.deinit(c.gpa);
        c.pending.deinit(c.gpa);
        c.clearFailed();
        c.gpa.free(c.unique);
        c.gpa.destroy(c);
    }

    fn writeAll(c: *Conn, b: []const u8) Error!void {
        var off: usize = 0;
        while (off < b.len) {
            const rc = linux.sendto(c.fd, b[off..].ptr, b.len - off, linux.MSG.NOSIGNAL, null, 0);
            if (isErr(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.Disconnected;
            }
            off += rc;
        }
    }

    /// Reads exactly `out.len` bytes, waiting at most `timeout_ms` for each read (-1: no limit).
    fn readAll(c: *Conn, out: []u8, timeout_ms: i32) Error!void {
        var off: usize = 0;
        while (off < out.len) {
            if (!try c.readable(timeout_ms)) {
                if (c.deadline_us != null) c.timed_out = true;
                return error.Timeout;
            }
            const rc = if (c.unix_fds) c.recvFds(out[off..]) else linux.read(c.fd, out[off..].ptr, out.len - off);
            if (isErr(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.Disconnected;
            }
            if (rc == 0) return error.Disconnected;
            off += rc;
        }
    }

    /// One `recvmsg`: the bytes into `out`, and each descriptor of an
    /// `SCM_RIGHTS` message into `fds`.
    fn recvFds(c: *Conn, out: []u8) usize {
        var iov = [1]std.posix.iovec{.{ .base = out.ptr, .len = out.len }};
        var ctl: [256]u8 align(8) = undefined;
        var mh: linux.msghdr = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &ctl, .controllen = ctl.len, .flags = 0 };
        const rc = linux.recvmsg(c.fd, &mh, linux.MSG.CMSG_CLOEXEC);
        if (isErr(rc)) return rc;
        // Each control message: its length, level, and type (16 bytes on
        // 64-bit Linux), then the data, aligned to the size of a usize.
        var at: usize = 0;
        const hsize = @sizeOf(usize) + 8;
        while (at + hsize <= mh.controllen) {
            const len = std.mem.readInt(usize, ctl[at..][0..@sizeOf(usize)], .little);
            const level = std.mem.readInt(i32, ctl[at + @sizeOf(usize) ..][0..4], .little);
            const kind = std.mem.readInt(i32, ctl[at + @sizeOf(usize) + 4 ..][0..4], .little);
            if (len < hsize or at + len > mh.controllen) break;
            if (level == linux.SOL.SOCKET and kind == 1) { // SCM_RIGHTS
                var k = at + hsize;
                while (k + 4 <= at + len) : (k += 4) {
                    const f = std.mem.readInt(i32, ctl[k..][0..4], .little);
                    c.fds.append(c.gpa, f) catch {
                        _ = linux.close(f);
                    };
                }
            }
            at += std.mem.alignForward(usize, len, @sizeOf(usize));
        }
        return rc;
    }

    pub fn readable(c: *Conn, timeout_ms_in: i32) Error!bool {
        var timeout_ms = timeout_ms_in;
        if (c.deadline_us) |end| {
            // Rounded up, so a wait ends at or after the deadline.
            const left = @divTrunc(end - nowUs() + 999, 1000);
            if (left <= 0) return false;
            const l: i32 = @intCast(@min(left, std.math.maxInt(i32)));
            timeout_ms = if (timeout_ms < 0) l else @min(timeout_ms, l);
        }
        var pfd = [1]linux.pollfd{.{ .fd = c.fd, .events = linux.POLL.IN, .revents = 0 }};
        while (true) {
            const rc = linux.poll(&pfd, 1, timeout_ms);
            if (isErr(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.Disconnected;
            }
            return rc > 0;
        }
    }

    /// The SASL lines: a 0 byte, AUTH EXTERNAL with the user id in hex, and BEGIN.
    fn auth(c: *Conn) Error!void {
        var uid_buf: [16]u8 = undefined;
        const uid = std.fmt.bufPrint(&uid_buf, "{d}", .{linux.getuid()}) catch unreachable;
        var line: [64]u8 = undefined;
        var n: usize = 0;
        const head = "\x00AUTH EXTERNAL ";
        @memcpy(line[0..head.len], head);
        n = head.len;
        for (uid) |ch| {
            _ = std.fmt.bufPrint(line[n..][0..2], "{x:0>2}", .{ch}) catch unreachable;
            n += 2;
        }
        @memcpy(line[n..][0..2], "\r\n");
        n += 2;
        try c.writeAll(line[0..n]);
        var resp: [128]u8 = undefined;
        var got: usize = 0;
        while (got < 2 or !std.mem.eql(u8, resp[got - 2 .. got], "\r\n")) {
            if (got == resp.len) return error.AuthFailed;
            try c.readAll(resp[got..][0..1], 5000);
            got += 1;
        }
        if (!std.mem.startsWith(u8, resp[0..got], "OK ")) return error.AuthFailed;
        if (c.unix_fds) {
            try c.writeAll("NEGOTIATE_UNIX_FD\r\n");
            got = 0;
            while (got < 2 or !std.mem.eql(u8, resp[got - 2 .. got], "\r\n")) {
                if (got == resp.len) return error.AuthFailed;
                try c.readAll(resp[got..][0..1], 5000);
                got += 1;
            }
            if (!std.mem.startsWith(u8, resp[0..got], "AGREE_UNIX_FD")) return error.AuthFailed;
        }
        try c.writeAll("BEGIN\r\n");
    }

    /// Reads one message, waiting at most `timeout_ms` (-1: no limit).
    pub fn read(c: *Conn, timeout_ms: i32) Error!Message {
        var head: [16]u8 = undefined;
        try c.readAll(&head, timeout_ms);
        const size = try messageSize(&head);
        const raw = try c.gpa.alloc(u8, size);
        errdefer c.gpa.free(raw);
        @memcpy(raw[0..16], &head);
        try c.readAll(raw[16..], 5000);
        return Message.parse(raw);
    }

    /// Sends a message and gives its serial.
    pub fn send(c: *Conn, m: Call) Error!u32 {
        c.serial +%= 1;
        if (c.serial == 0) c.serial = 1;
        const b = try encode(c.gpa, c.serial, m);
        defer c.gpa.free(b);
        try c.writeAll(b);
        return c.serial;
    }

    /// Sends a method call and gives its reply. An error reply gives
    /// `error.CallFailed`, and `errorName` and `errorText` give its name
    /// and its text until the next call. A method call to us gets an error reply, as the
    /// specification asks of a client with no objects.
    pub fn call(c: *Conn, m: Call, timeout_ms: i32) Error!Message {
        c.clearFailed();
        const serial = try c.send(m);
        while (true) {
            const msg = try c.read(timeout_ms);
            if ((msg.type == .method_return or msg.type == .@"error") and msg.reply_serial == serial) {
                if (msg.type == .@"error") {
                    c.failed = msg;
                    return error.CallFailed;
                }
                return msg;
            }
            c.other(msg);
        }
    }

    fn clearFailed(c: *Conn) void {
        if (c.failed) |m| m.deinit(c.gpa);
        c.failed = null;
    }

    /// The D-Bus name of the error of the last call, or "".
    pub fn errorName(c: *const Conn) []const u8 {
        return if (c.failed) |m| m.error_name else "";
    }

    /// The text of the error of the last call, or "".
    pub fn errorText(c: *const Conn) []const u8 {
        const m = c.failed orelse return "";
        if (m.signature.len == 0 or m.signature[0] != 's') return "";
        var r = m.reader();
        return r.string() catch "";
    }

    /// A message that is not the reply of a call: a signal waits in
    /// `pending`, and a method call gets an error reply.
    pub fn other(c: *Conn, msg: Message) void {
        if (msg.type == .signal) {
            c.pending.append(c.gpa, msg) catch msg.deinit(c.gpa);
            return;
        }
        if (msg.type == .method_call) if (c.objects) |o| if (o.call(o.ctx, c, &msg)) {
            msg.deinit(c.gpa);
            return;
        };
        if (msg.type == .method_call and msg.raw[2] & 1 == 0) {
            _ = c.send(.{ .type = .@"error", .destination = msg.sender, .error_name = "org.freedesktop.DBus.Error.UnknownObject", .reply_serial = msg.serial, .no_reply = true }) catch {};
        }
        msg.deinit(c.gpa);
    }

    /// Gives the first signal with this path, interface, and member, from
    /// the pending list or the socket. `idle` runs each `idle_ms` while
    /// the wait goes on, so the caller can read its other sockets.
    pub fn waitSignal(c: *Conn, path: []const u8, interface: []const u8, member: []const u8, idle: ?Idle) Error!Message {
        while (true) {
            for (c.pending.items, 0..) |m, k| if (matches(m, path, interface, member)) {
                _ = c.pending.orderedRemove(k);
                return m;
            };
            if (idle) |f| {
                while (!try c.readable(f.ms)) {
                    // A spent deadline makes each wait return at once.
                    if (c.deadline_us) |end| if (nowUs() >= end) {
                        c.timed_out = true;
                        return error.Timeout;
                    };
                    f.run(f.ctx);
                }
            }
            c.other(try c.read(-1));
        }
    }

    pub const Idle = struct { ctx: *anyopaque, run: *const fn (ctx: *anyopaque) void, ms: i32 = 50 };

    fn matches(m: Message, path: []const u8, interface: []const u8, member: []const u8) bool {
        return m.type == .signal and std.mem.eql(u8, m.path, path) and std.mem.eql(u8, m.interface, interface) and std.mem.eql(u8, m.member, member);
    }

    /// Sends the reply of a method call, with a body of `sig`.
    pub fn sendReply(c: *Conn, msg: *const Message, sig: []const u8, body: []const u8) void {
        if (msg.raw[2] & 1 != 0) return;
        _ = c.send(.{ .type = .method_return, .destination = msg.sender, .reply_serial = msg.serial, .signature = sig, .body = body, .no_reply = true }) catch {};
    }

    /// Sends an error reply of a method call.
    pub fn sendError(c: *Conn, msg: *const Message, name: []const u8) void {
        if (msg.raw[2] & 1 != 0) return;
        _ = c.send(.{ .type = .@"error", .destination = msg.sender, .error_name = name, .reply_serial = msg.serial, .no_reply = true }) catch {};
    }

    /// Asks the bus to send the signals of a match rule (`AddMatch`).
    pub fn addMatch(c: *Conn, rule: []const u8) Error!void {
        var w: Writer = .{ .gpa = c.gpa };
        defer w.deinit();
        w.string(rule);
        const reply = try c.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "AddMatch", .signature = "s", .body = try w.bytes() }, 5000);
        reply.deinit(c.gpa);
    }
};

const t = std.testing;

test "dbus: a message encodes and parses again" {
    var w: Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("title");
    const a = w.beginArray(8);
    w.dictBool("multiple", true);
    w.dictString("handle_token", "ztk1");
    w.endArray(a);
    const raw = try encode(t.allocator, 7, .{ .destination = "org.freedesktop.portal.Desktop", .path = "/org/freedesktop/portal/desktop", .interface = "org.freedesktop.portal.FileChooser", .member = "OpenFile", .signature = "sa{sv}", .body = try w.bytes() });
    const m = try Message.parse(raw);
    defer m.deinit(t.allocator);
    try t.expectEqual(MsgType.method_call, m.type);
    try t.expectEqual(@as(u32, 7), m.serial);
    try t.expectEqualStrings("OpenFile", m.member);
    try t.expectEqualStrings("/org/freedesktop/portal/desktop", m.path);
    try t.expectEqualStrings("sa{sv}", m.signature);
    // The body starts at a multiple of 8.
    try t.expectEqual(@as(usize, 0), (@intFromPtr(m.body.ptr) - @intFromPtr(raw.ptr)) % 8);
    var r = m.reader();
    try t.expectEqualStrings("title", try r.string());
    const end = try r.beginArray(8);
    try r.alignTo(8);
    try t.expectEqualStrings("multiple", try r.string());
    try t.expectEqualStrings("b", try r.signature());
    try t.expect(try r.boolean());
    try r.alignTo(8);
    try t.expectEqualStrings("handle_token", try r.string());
    var k: usize = 0;
    try r.skip("v", &k);
    try t.expectEqual(end, r.pos);
}

test "dbus: skip walks nested arrays, structs, and variants" {
    var w: Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    // a(sa(us)): one filter with two patterns, then a u.
    const a = w.beginArray(8);
    w.beginStruct();
    w.string("Text");
    const b = w.beginArray(8);
    for ([_][]const u8{ "*.txt", "text/plain" }, 0..) |p, i| {
        w.beginStruct();
        w.uint(@intCast(i));
        w.string(p);
    }
    w.endArray(b);
    w.endArray(a);
    w.uint(42);
    var r: Reader = .{ .data = try w.bytes() };
    var k: usize = 0;
    try r.skip("a(sa(us))u", &k);
    try t.expectEqual(@as(usize, 9), k);
    try t.expectEqual(@as(u32, 42), try r.uint());
    try t.expectEqual(r.data.len, r.pos);
}

test "dbus: a truncated message gives BadMessage" {
    const raw = try encode(t.allocator, 1, .{ .path = "/a", .member = "M" });
    defer t.allocator.free(raw);
    const copy = try t.allocator.dupe(u8, raw[0 .. raw.len - 1]);
    defer t.allocator.free(copy);
    try t.expectError(error.BadMessage, Message.parse(copy));
}

test "dbus: Hello and GetId on the bus of DBUS_SESSION_BUS_ADDRESS" {
    // tests/dbus.sh runs this test on a private bus of dbus-run-session.
    if (!@import("builtin").link_libc) return error.SkipZigTest;
    const addr = std.c.getenv("ZTK_TEST_BUS") orelse return error.SkipZigTest;
    const c = try Conn.connect(t.allocator, std.mem.span(addr));
    defer c.deinit();
    try t.expect(std.mem.startsWith(u8, c.unique, ":"));
    const reply = try c.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "GetId" }, 5000);
    defer reply.deinit(t.allocator);
    var r = reply.reader();
    try t.expectEqual(@as(usize, 32), (try r.string()).len);
    try c.addMatch("type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged'");
    try t.expectError(error.CallFailed, c.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "NoSuchMethod" }, 5000));
}

/// The monotonic clock in microseconds.
pub fn nowUs() i64 {
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(i64, ts.sec) * std.time.us_per_s + @divTrunc(@as(i64, ts.nsec), 1000);
}

/// One limit of time for all the reads of settings at startup
/// (ztk#68): the reads share 500 ms of waiting. The time between reads
/// does not count, so a late read on a bus that answers goes on. After a
/// read timed out, or after the 500 ms, the reads give up and the caller
/// keeps its defaults.
pub const Budget = struct {
    left_us: i64 = 500 * 1000,
    timed_out: bool = false,
    started_us: i64 = 0,

    /// Starts a read: the deadline of its waits, or null when spent.
    pub fn begin(b: *Budget) ?i64 {
        if (b.spent()) return null;
        b.started_us = nowUs();
        return b.started_us + b.left_us;
    }

    /// Ends the read of `begin`, and counts its time.
    pub fn finish(b: *Budget, timed_out: bool) void {
        b.left_us -= nowUs() - b.started_us;
        if (timed_out) b.timed_out = true;
    }

    pub fn spent(b: *const Budget) bool {
        return b.timed_out or b.left_us <= 0;
    }
};

/// A bus that accepts and never answers, for the tests of the limit.
fn silentBus(path: []const u8) !i32 {
    const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
    if (isErr(rc)) return error.Socket;
    const fd: i32 = @intCast(rc);
    var addr: linux.sockaddr.un = .{ .path = @splat(0) };
    @memcpy(addr.path[0..path.len], path);
    if (isErr(linux.bind(fd, @ptrCast(&addr), @sizeOf(linux.sockaddr.un)))) return error.Bind;
    if (isErr(linux.listen(fd, 0))) return error.Listen;
    return fd;
}

test "dbus: the startup budget ends a bus that never answers" {
    var name: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&name, "/tmp/ztk-silent-{d}.sock", .{nowUs()});
    const srv = try silentBus(path);
    defer {
        _ = linux.close(srv);
        var z: [65]u8 = @splat(0);
        @memcpy(z[0..path.len], path);
        _ = linux.unlink(@ptrCast(&z));
    }
    var addr_buf: [96]u8 = undefined;
    const addr = try std.fmt.bufPrint(&addr_buf, "unix:path={s}", .{path});
    var b: Budget = .{ .left_us = 200 * 1000 };
    // The first connect waits in the auth until the deadline, within it.
    const t0 = nowUs();
    const end = b.begin().?;
    try t.expectError(error.Timeout, Conn.connectWith(t.allocator, addr, .{ .deadline_us = end }));
    b.finish(true);
    try t.expect(nowUs() - t0 < 1500 * 1000);
    try t.expect(b.spent());
    // The second read does not wait again.
    const t1 = nowUs();
    try t.expectEqual(@as(?i64, null), b.begin());
    try t.expect(nowUs() - t1 < 300 * 1000);
    // More connects fill the backlog: each ends at its deadline (EAGAIN).
    var k: usize = 0;
    while (k < 3) : (k += 1) {
        const t2 = nowUs();
        try t.expectError(error.Timeout, Conn.connectWith(t.allocator, addr, .{ .deadline_us = nowUs() + 50 * 1000 }));
        try t.expect(nowUs() - t2 < 1000 * 1000);
    }
}
