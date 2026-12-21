//! Writes a disk image to a removable disk through udisks2 on the system
//! bus, for `ztk image write` (ztk#2446): the SD card of a Raspberry Pi
//! from `ztk bundle --target pi-zero2`. ztk itself needs no root: udisks2
//! asks polkit, and polkit asks the user.
//!
//! The steps:
//!
//! 1. `GetManagedObjects` of the object manager of udisks2 gives each
//!    block device (`Block`, `Partition`, `Filesystem`) and each drive
//!    (`Drive`). `Inventory.read` keeps the fields that the checks need.
//! 2. `choose` takes the disk: the one that the user names (its device or
//!    its preferred device), else the one removable disk. It refuses a
//!    disk of a drive that is neither removable nor of removable media, a
//!    read-only disk, a disk smaller than the image, and a disk with a
//!    partition mounted on a path of the system (`/`, `/boot`, `/usr`, and
//!    the others of `system_mounts`), and gives the labels and the
//!    mounted file systems of the disk for the question.
//! 3. The caller asks the user, with the size, the drive, and the labels.
//! 4. `write` unmounts each file system of the disk (`Filesystem.Unmount`),
//!    opens the disk (`Block.OpenForRestore`, else `Block.OpenDevice` of
//!    an older udisks2), whose reply carries the descriptor of the device
//!    with `SCM_RIGHTS`, writes the image from its descriptor, and syncs.
//! 5. `powerOff` reads the objects again, unmounts what the desktop
//!    mounted after the write, and powers the drive off (`Drive.PowerOff`)
//!    when it can, so the card can come out.
//!
//! The interfaces, methods, and properties follow the D-Bus reference of
//! udisks2 (docs/references/dbus.md). The tests answer with a fake
//! bus on a socket pair and a temporary file as the disk: no test opens
//! a real disk.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const linux = std.os.linux;
const dbus = @import("dbus.zig");

pub const service = "org.freedesktop.UDisks2";
const root = "/org/freedesktop/UDisks2";
const iface_block = "org.freedesktop.UDisks2.Block";
const iface_part = "org.freedesktop.UDisks2.Partition";
const iface_fs = "org.freedesktop.UDisks2.Filesystem";
const iface_drive = "org.freedesktop.UDisks2.Drive";

/// The calls that wait for polkit, which can wait for the user.
const slow_ms = 300_000;

/// The mount points of the system: a disk with one of them is never
/// written.
pub const system_mounts = [_][]const u8{ "/", "/boot", "/boot/efi", "/efi", "/usr", "/var", "/home", "/etc", "/opt", "/srv", "/nix", "/root" };

pub const Block = struct {
    path: []const u8,
    device: []const u8 = "",
    preferred: []const u8 = "",
    size: u64 = 0,
    drive: []const u8 = "/",
    read_only: bool = false,
    label: []const u8 = "",
    /// A partition: the object of its partition table.
    table: ?[]const u8 = null,
    has_fs: bool = false,
    mounts: std.ArrayListUnmanaged([]const u8) = .empty,
};

pub const Drive = struct {
    path: []const u8,
    removable: bool = false,
    media_removable: bool = false,
    can_power_off: bool = false,
    vendor: []const u8 = "",
    model: []const u8 = "",
};

/// The objects of udisks2. The strings point into the reply, which lives
/// as long as the inventory.
pub const Inventory = struct {
    gpa: std.mem.Allocator,
    reply: dbus.Message,
    blocks: std.ArrayListUnmanaged(Block) = .empty,
    drives: std.ArrayListUnmanaged(Drive) = .empty,

    pub fn read(gpa: std.mem.Allocator, c: *dbus.Conn) !Inventory {
        const reply = try c.call(.{ .destination = service, .path = root, .interface = "org.freedesktop.DBus.ObjectManager", .member = "GetManagedObjects" }, 10_000);
        var inv: Inventory = .{ .gpa = gpa, .reply = reply };
        errdefer inv.deinit();
        try inv.parse();
        return inv;
    }

    pub fn deinit(inv: *Inventory) void {
        for (inv.blocks.items) |*b| b.mounts.deinit(inv.gpa);
        inv.blocks.deinit(inv.gpa);
        inv.drives.deinit(inv.gpa);
        inv.reply.deinit(inv.gpa);
    }

    /// The body `a{oa{sa{sv}}}`.
    fn parse(inv: *Inventory) !void {
        var r = inv.reply.reader();
        const end = try r.beginArray(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const path = try r.string();
            var block: ?Block = null;
            var drive: ?Drive = null;
            const iend = try r.beginArray(8);
            while (r.pos < iend) {
                try r.alignTo(8);
                const iface = try r.string();
                const pend = try r.beginArray(8);
                const kind: enum { block, part, fs, drive, other } = if (std.mem.eql(u8, iface, iface_block)) .block else if (std.mem.eql(u8, iface, iface_part)) .part else if (std.mem.eql(u8, iface, iface_fs)) .fs else if (std.mem.eql(u8, iface, iface_drive)) .drive else .other;
                if (kind != .other and kind != .drive and block == null) block = .{ .path = path };
                if (kind == .drive) drive = .{ .path = path };
                if (kind == .fs) block.?.has_fs = true;
                while (r.pos < pend) {
                    try r.alignTo(8);
                    const key = try r.string();
                    const sig = try r.signature();
                    const v: Value = .{ .r = &r, .sig = sig };
                    switch (kind) {
                        .block => {
                            const b = &block.?;
                            if (eq(key, "Device")) b.device = try v.bytes() else if (eq(key, "PreferredDevice")) b.preferred = try v.bytes() else if (eq(key, "Size")) b.size = try v.u64v() else if (eq(key, "Drive")) b.drive = try v.str("o") else if (eq(key, "ReadOnly")) b.read_only = try v.boolean() else if (eq(key, "IdLabel")) b.label = try v.str("s") else try v.skip();
                        },
                        .part => if (eq(key, "Table")) {
                            block.?.table = try v.str("o");
                        } else try v.skip(),
                        .fs => if (eq(key, "MountPoints") and eq(sig, "aay")) {
                            const aend = try r.beginArray(4);
                            while (r.pos < aend) try block.?.mounts.append(inv.gpa, try readBytes(&r));
                        } else try v.skip(),
                        .drive => {
                            const d = &drive.?;
                            if (eq(key, "Removable")) d.removable = try v.boolean() else if (eq(key, "MediaRemovable")) d.media_removable = try v.boolean() else if (eq(key, "CanPowerOff")) d.can_power_off = try v.boolean() else if (eq(key, "Vendor")) d.vendor = try v.str("s") else if (eq(key, "Model")) d.model = try v.str("s") else try v.skip();
                        },
                        .other => try v.skip(),
                    }
                }
            }
            if (block) |b| try inv.blocks.append(inv.gpa, b);
            if (drive) |d| try inv.drives.append(inv.gpa, d);
        }
    }

    pub fn driveOf(inv: *const Inventory, b: *const Block) ?*const Drive {
        for (inv.drives.items) |*d| if (eq(d.path, b.drive)) return d;
        return null;
    }

    /// The disk, if the block is a whole disk that can take an image.
    fn removable(inv: *const Inventory, b: *const Block) bool {
        if (b.table != null) return false;
        const d = inv.driveOf(b) orelse return false;
        return d.removable or d.media_removable;
    }
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The value of a variant: it reads the types that the checks need, and
/// skips a value of another type.
const Value = struct {
    r: *dbus.Reader,
    sig: []const u8,

    fn skip(v: Value) !void {
        var i: usize = 0;
        try v.r.skip(v.sig, &i);
    }
    fn boolean(v: Value) !bool {
        if (!eq(v.sig, "b")) {
            try v.skip();
            return false;
        }
        return v.r.boolean();
    }
    fn u64v(v: Value) !u64 {
        if (!eq(v.sig, "t")) {
            try v.skip();
            return 0;
        }
        return v.r.uint64();
    }
    fn str(v: Value, want: []const u8) ![]const u8 {
        if (!eq(v.sig, want)) {
            try v.skip();
            return "";
        }
        return v.r.string();
    }
    fn bytes(v: Value) ![]const u8 {
        if (!eq(v.sig, "ay")) {
            try v.skip();
            return "";
        }
        return readBytes(v.r);
    }
};

/// An `ay` that holds a path with its 0 byte at the end.
fn readBytes(r: *dbus.Reader) ![]const u8 {
    const end = try r.beginArray(1);
    const s = r.data[r.pos..end];
    r.pos = end;
    return std.mem.trimEnd(u8, s, "\x00");
}

/// The disk to write and what the question shows.
pub const Plan = struct {
    disk: *const Block,
    drive: *const Drive,
    /// The labels of the file systems on the disk.
    labels: std.ArrayListUnmanaged([]const u8) = .empty,
    /// The objects of the mounted file systems of the disk.
    mounted: std.ArrayListUnmanaged([]const u8) = .empty,

    pub fn deinit(p: *Plan, gpa: std.mem.Allocator) void {
        p.labels.deinit(gpa);
        p.mounted.deinit(gpa);
    }
};

fn isSystemMount(m: []const u8) bool {
    for (system_mounts) |s| if (eq(m, s)) return true;
    return false;
}

/// The removable disks of the inventory, for a list.
pub fn candidates(gpa: std.mem.Allocator, inv: *const Inventory) ![]*const Block {
    var out: std.ArrayListUnmanaged(*const Block) = .empty;
    for (inv.blocks.items) |*b| if (inv.removable(b) and b.size > 0) try out.append(gpa, b);
    return out.toOwnedSlice(gpa);
}

/// Takes the disk for an image of `image_size` bytes: DEV, or the one
/// removable disk. Null with the reason in `why`.
pub fn choose(gpa: std.mem.Allocator, inv: *const Inventory, dev: ?[]const u8, image_size: u64, why: *[]const u8) !?Plan {
    var disk: ?*const Block = null;
    if (dev) |name| {
        for (inv.blocks.items) |*b| if (eq(b.device, name) or (b.preferred.len > 0 and eq(b.preferred, name))) {
            disk = b;
        };
        const b = disk orelse {
            why.* = "udisks2 knows no such device";
            return null;
        };
        if (b.table != null) {
            why.* = "it is a partition: give the whole disk";
            return null;
        }
        if (!inv.removable(b)) {
            why.* = "it is not a removable disk";
            return null;
        }
    } else {
        const list = try candidates(gpa, inv);
        defer gpa.free(list);
        if (list.len == 0) {
            why.* = "no removable disk: put the card in a reader";
            return null;
        }
        if (list.len > 1) {
            why.* = "more than one removable disk: name one";
            return null;
        }
        disk = list[0];
    }
    const b = disk.?;
    if (b.read_only) {
        why.* = "the disk is read-only (the switch of the card?)";
        return null;
    }
    if (b.size < image_size) {
        why.* = "the disk is smaller than the image";
        return null;
    }
    var p: Plan = .{ .disk = b, .drive = inv.driveOf(b).? };
    errdefer p.deinit(gpa);
    for (inv.blocks.items) |*o| {
        const on_disk = o == b or (o.table != null and eq(o.table.?, b.path));
        if (!on_disk) continue;
        for (o.mounts.items) |m| if (isSystemMount(m)) {
            why.* = "a partition of the disk is mounted on a path of the system";
            p.deinit(gpa);
            return null;
        };
        if (o.label.len > 0) try p.labels.append(gpa, o.label);
        if (o.has_fs and o.mounts.items.len > 0) try p.mounted.append(gpa, o.path);
    }
    return p;
}

/// An empty `a{sv}`.
fn noOptions(w: *dbus.Writer) void {
    const a = w.beginArray(8);
    w.endArray(a);
}

fn unmount(c: *dbus.Conn, gpa: std.mem.Allocator, path: []const u8) !void {
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    noOptions(&w);
    const m = try c.call(.{ .destination = service, .path = path, .interface = iface_fs, .member = "Unmount", .signature = "a{sv}", .body = try w.bytes() }, slow_ms);
    m.deinit(gpa);
}

/// Opens the disk for a write: a descriptor of the device.
fn open(c: *dbus.Conn, gpa: std.mem.Allocator, path: []const u8) !i32 {
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    noOptions(&w);
    const m = c.call(.{ .destination = service, .path = path, .interface = iface_block, .member = "OpenForRestore", .signature = "a{sv}", .body = try w.bytes() }, slow_ms) catch |e| switch (e) {
        error.CallFailed => blk: {
            // udisks2 before 2.7.3 has only OpenDevice.
            var w2: dbus.Writer = .{ .gpa = gpa };
            defer w2.deinit();
            w2.string("w");
            noOptions(&w2);
            break :blk try c.call(.{ .destination = service, .path = path, .interface = iface_block, .member = "OpenDevice", .signature = "sa{sv}", .body = try w2.bytes() }, slow_ms);
        },
        else => return e,
    };
    m.deinit(gpa);
    return c.takeFd() orelse error.CallFailed;
}

pub const Progress = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, done: u64, total: u64) void,
};

pub const WriteError = error{ ReadFailed, WriteFailed, SyncFailed } || dbus.Error;

/// Unmounts the file systems of the plan, opens the disk, copies `size`
/// bytes of `src` to it, and syncs.
pub fn write(c: *dbus.Conn, gpa: std.mem.Allocator, p: *const Plan, src: i32, size: u64, progress: ?Progress) WriteError!void {
    for (p.mounted.items) |m| try unmount(c, gpa, m);
    const fd = try open(c, gpa, p.disk.path);
    defer _ = linux.close(fd);
    const buf = try gpa.alloc(u8, 4 << 20);
    defer gpa.free(buf);
    var done: u64 = 0;
    while (done < size) {
        const want: usize = @intCast(@min(buf.len, size - done));
        var got: usize = 0;
        while (got < want) {
            const rc = linux.pread(src, buf[got..].ptr, want - got, @intCast(done + got));
            if (bad(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.ReadFailed;
            }
            if (rc == 0) return error.ReadFailed;
            got += rc;
        }
        var put: usize = 0;
        while (put < want) {
            const rc = linux.pwrite(fd, buf[put..].ptr, want - put, @intCast(done + put));
            if (bad(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.WriteFailed;
            }
            put += rc;
        }
        done += want;
        if (progress) |pr| pr.f(pr.ctx, done, size);
    }
    if (bad(linux.fsync(fd))) return error.SyncFailed;
}

fn bad(rc: usize) bool {
    return @as(isize, @bitCast(rc)) < 0;
}

/// After the write: unmounts what the desktop mounted from the new
/// partitions, and powers the drive off. False when the drive cannot
/// power off or udisks2 refuses: the data is on the disk all the same.
pub fn powerOff(c: *dbus.Conn, gpa: std.mem.Allocator, disk_path: []const u8) bool {
    var inv = Inventory.read(gpa, c) catch return false;
    defer inv.deinit();
    var drive: ?*const Drive = null;
    for (inv.blocks.items) |*b| {
        if (eq(b.path, disk_path)) drive = inv.driveOf(b);
        const on_disk = eq(b.path, disk_path) or (b.table != null and eq(b.table.?, disk_path));
        if (on_disk and b.has_fs and b.mounts.items.len > 0) unmount(c, gpa, b.path) catch return false;
    }
    const d = drive orelse return false;
    if (!d.can_power_off) return false;
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    noOptions(&w);
    const m = c.call(.{ .destination = service, .path = d.path, .interface = iface_drive, .member = "PowerOff", .signature = "a{sv}", .body = w.bytes() catch return false }, slow_ms) catch return false;
    m.deinit(gpa);
    return true;
}

// ------------------------------------------------------------- the tests

const t = std.testing;

/// A disk for the fake bus.
const FakeDisk = struct {
    name: []const u8,
    size: u64,
    removable: bool,
    /// The mount point of its one partition, or "".
    mount: []const u8 = "",
    label: []const u8 = "OLD",
};

const Fake = struct {
    disks: []const FakeDisk,
    /// The file that OpenForRestore gives.
    target: i32 = -1,
    /// The members of the calls, in order.
    calls: [16][32]u8 = undefined,
    lens: [16]usize = undefined,
    n: usize = 0,

    fn call(f: *const Fake, k: usize) []const u8 {
        return f.calls[k][0..f.lens[k]];
    }
};

fn prop(w: *dbus.Writer, key: []const u8, sig: []const u8) void {
    w.beginStruct();
    w.string(key);
    w.variant(sig);
}

fn objects(w: *dbus.Writer, disks: []const FakeDisk) void {
    var pbuf: [4][96]u8 = undefined;
    const top = w.beginArray(8);
    for (disks, 0..) |d, k| {
        const drive = std.fmt.bufPrint(&pbuf[0], root ++ "/drives/d{d}", .{k}) catch unreachable;
        const disk = std.fmt.bufPrint(&pbuf[1], root ++ "/block_devices/{s}", .{d.name[5..]}) catch unreachable;
        const part = std.fmt.bufPrint(&pbuf[2], root ++ "/block_devices/{s}1", .{d.name[5..]}) catch unreachable;
        const pdev = std.fmt.bufPrint(&pbuf[3], "{s}1", .{d.name}) catch unreachable;
        // The drive.
        w.beginStruct();
        w.string(drive);
        var ifs = w.beginArray(8);
        w.beginStruct();
        w.string(iface_drive);
        var ps = w.beginArray(8);
        prop(w, "Removable", "b");
        w.boolean(d.removable);
        prop(w, "MediaRemovable", "b");
        w.boolean(d.removable);
        prop(w, "CanPowerOff", "b");
        w.boolean(true);
        prop(w, "Model", "s");
        w.string("Card Reader");
        prop(w, "Rotation", "i");
        w.int(0);
        w.endArray(ps);
        w.endArray(ifs);
        // The whole disk.
        w.beginStruct();
        w.string(disk);
        ifs = w.beginArray(8);
        w.beginStruct();
        w.string(iface_block);
        ps = w.beginArray(8);
        prop(w, "Device", "ay");
        w.byteString(d.name);
        prop(w, "Size", "t");
        w.uint64(d.size);
        prop(w, "Drive", "o");
        w.string(drive);
        prop(w, "ReadOnly", "b");
        w.boolean(false);
        w.endArray(ps);
        w.beginStruct();
        w.string("org.freedesktop.UDisks2.PartitionTable");
        ps = w.beginArray(8);
        prop(w, "Type", "s");
        w.string("dos");
        w.endArray(ps);
        w.endArray(ifs);
        // Its partition, with a file system.
        w.beginStruct();
        w.string(part);
        ifs = w.beginArray(8);
        w.beginStruct();
        w.string(iface_block);
        ps = w.beginArray(8);
        prop(w, "Device", "ay");
        w.byteString(pdev);
        prop(w, "Size", "t");
        w.uint64(d.size - (1 << 20));
        prop(w, "Drive", "o");
        w.string(drive);
        prop(w, "IdLabel", "s");
        w.string(d.label);
        w.endArray(ps);
        w.beginStruct();
        w.string(iface_part);
        ps = w.beginArray(8);
        prop(w, "Table", "o");
        w.string(disk);
        w.endArray(ps);
        w.beginStruct();
        w.string(iface_fs);
        ps = w.beginArray(8);
        prop(w, "MountPoints", "aay");
        const mp = w.beginArray(4);
        if (d.mount.len > 0) w.byteString(d.mount);
        w.endArray(mp);
        w.endArray(ps);
        w.endArray(ifs);
    }
    w.endArray(top);
}

/// Sends a reply with one descriptor (`SCM_RIGHTS`).
fn sendWithFd(fd: i32, msg: []const u8, pass: i32) void {
    var iov = [1]std.posix.iovec_const{.{ .base = msg.ptr, .len = msg.len }};
    var ctl: [24]u8 align(8) = @splat(0);
    std.mem.writeInt(usize, ctl[0..8], 20, .little);
    std.mem.writeInt(i32, ctl[8..12], linux.SOL.SOCKET, .little);
    std.mem.writeInt(i32, ctl[12..16], 1, .little);
    std.mem.writeInt(i32, ctl[16..20], pass, .little);
    const mh: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &ctl, .controllen = ctl.len, .flags = 0 };
    _ = linux.sendmsg(fd, &mh, 0);
}

fn fakeBus(fd: i32, f: *Fake) void {
    var line: [256]u8 = undefined;
    var got: usize = 0;
    var state: u8 = 0;
    while (std.mem.indexOf(u8, line[0..got], "BEGIN\r\n") == null) {
        if (got == line.len) return;
        const rc = linux.read(fd, line[got..].ptr, 1);
        if (@as(isize, @bitCast(rc)) <= 0) return;
        got += rc;
        if (std.mem.endsWith(u8, line[0..got], "\r\n")) {
            if (state == 0) _ = linux.write(fd, "OK 0123456789abcdef\r\n", 21);
            if (state == 1 and std.mem.indexOf(u8, line[0..got], "NEGOTIATE_UNIX_FD") != null) _ = linux.write(fd, "AGREE_UNIX_FD\r\n", 15);
            state += 1;
        }
    }
    var c: dbus.Conn = .{ .gpa = t.allocator, .fd = fd };
    while (true) {
        const m = c.read(5000) catch return;
        defer m.deinit(t.allocator);
        var w: dbus.Writer = .{ .gpa = t.allocator };
        defer w.deinit();
        if (f.n < f.calls.len and m.member.len <= 32) {
            @memcpy(f.calls[f.n][0..m.member.len], m.member);
            f.lens[f.n] = m.member.len;
            f.n += 1;
        }
        if (eq(m.member, "Hello")) {
            w.string(":1.9");
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "s", .body = w.bytes() catch return }) catch return;
        } else if (eq(m.member, "GetManagedObjects")) {
            objects(&w, f.disks);
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "a{oa{sa{sv}}}", .body = w.bytes() catch return }) catch return;
        } else if (eq(m.member, "OpenForRestore")) {
            w.uint(0);
            c.serial += 1;
            const b = dbus.encode(t.allocator, c.serial, .{ .type = .method_return, .reply_serial = m.serial, .signature = "h", .body = w.bytes() catch return }) catch return;
            defer t.allocator.free(b);
            sendWithFd(fd, b, f.target);
        } else if (eq(m.member, "PowerOff")) {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
            return;
        } else {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
        }
    }
}

const Pair = struct {
    fds: [2]i32,
    th: std.Thread,
    conn: *dbus.Conn,

    fn start(f: *Fake) !Pair {
        var fds: [2]i32 = undefined;
        if (bad(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) return error.SkipZigTest;
        const th = try std.Thread.spawn(.{}, fakeBus, .{ fds[1], f });
        const conn = try dbus.Conn.fromFdWith(t.allocator, fds[0], .{ .unix_fds = true });
        return .{ .fds = fds, .th = th, .conn = conn };
    }
    fn stop(p: *Pair) void {
        p.conn.deinit();
        p.th.join();
        _ = linux.close(p.fds[1]);
    }
};

fn memFile(data: []const u8) !i32 {
    const rc = linux.memfd_create("udisks-test", linux.MFD.CLOEXEC);
    if (bad(rc)) return error.SkipZigTest;
    const fd: i32 = @intCast(rc);
    if (data.len > 0 and linux.write(fd, data.ptr, data.len) != data.len) return error.SkipZigTest;
    return fd;
}

test "udisks: the image goes to the one removable disk, after an unmount, and the drive powers off" {
    var f: Fake = .{ .disks = &.{
        .{ .name = "/dev/nvme0n1", .size = 512 << 30, .removable = false, .mount = "/", .label = "root" },
        .{ .name = "/dev/sdz", .size = 32 << 20, .removable = true, .mount = "/media/u/OLD" },
    } };
    var image: [3 << 20]u8 = undefined;
    for (&image, 0..) |*b, k| b.* = @truncate(k *% 31);
    const src = try memFile(&image);
    defer _ = linux.close(src);
    f.target = try memFile("");
    defer _ = linux.close(f.target);
    var p = try Pair.start(&f);
    defer p.stop();
    var inv = try Inventory.read(t.allocator, p.conn);
    defer inv.deinit();
    var why: []const u8 = "";
    var plan = (try choose(t.allocator, &inv, null, image.len, &why)) orelse return error.TestUnexpectedResult;
    defer plan.deinit(t.allocator);
    try t.expectEqualStrings("/dev/sdz", plan.disk.device);
    try t.expectEqualStrings("Card Reader", plan.drive.model);
    try t.expectEqual(@as(usize, 1), plan.labels.items.len);
    try t.expectEqualStrings("OLD", plan.labels.items[0]);
    try write(p.conn, t.allocator, &plan, src, image.len, null);
    var got: [image.len]u8 = undefined;
    try t.expectEqual(image.len, linux.pread(f.target, &got, got.len, 0));
    try t.expectEqualSlices(u8, &image, &got);
    try t.expect(powerOff(p.conn, t.allocator, plan.disk.path));
    const want = [_][]const u8{ "Hello", "GetManagedObjects", "Unmount", "OpenForRestore", "GetManagedObjects", "Unmount", "PowerOff" };
    try t.expectEqual(want.len, f.n);
    for (want, 0..) |a, k| try t.expectEqualStrings(a, f.call(k));
}

test "udisks: a fixed disk, a partition, a small disk, and a disk with a system mount are refused" {
    var f: Fake = .{ .disks = &.{
        .{ .name = "/dev/nvme0n1", .size = 512 << 30, .removable = false },
        .{ .name = "/dev/sdy", .size = 1 << 20 << 10, .removable = true, .mount = "/boot" },
        .{ .name = "/dev/sdz", .size = 32 << 20, .removable = true },
    } };
    var p = try Pair.start(&f);
    defer p.stop();
    var inv = try Inventory.read(t.allocator, p.conn);
    defer inv.deinit();
    var why: []const u8 = "";
    try t.expect(try choose(t.allocator, &inv, "/dev/nvme0n1", 1, &why) == null);
    try t.expectEqualStrings("it is not a removable disk", why);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdz1", 1, &why) == null);
    try t.expectEqualStrings("it is a partition: give the whole disk", why);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdz", 64 << 20, &why) == null);
    try t.expectEqualStrings("the disk is smaller than the image", why);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdy", 1, &why) == null);
    try t.expectEqualStrings("a partition of the disk is mounted on a path of the system", why);
    try t.expect(try choose(t.allocator, &inv, null, 1, &why) == null);
    try t.expectEqualStrings("more than one removable disk: name one", why);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdx", 1, &why) == null);
    var plan = (try choose(t.allocator, &inv, "/dev/sdz", 1, &why)).?;
    plan.deinit(t.allocator);
    // The fake bus stops at a PowerOff.
    try t.expect(powerOff(p.conn, t.allocator, plan.disk.path));
}
