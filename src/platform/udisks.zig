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
//!    read-only disk, a disk smaller than the image, and a disk that the
//!    system uses (`inUse`): a device with `HintSystem`, an unlocked
//!    encrypted device, a RAID member or an LVM physical volume, active
//!    swap, and a mount outside the paths of removable media
//!    (`media_mounts`).
//! 3. The caller asks the user. `Plan.describe` gives each partition of
//!    the disk with its size, its label, and its mount points.
//! 4. `write` reads the objects again and compares the drive and the
//!    partitions with the plan (`recheck`), and unmounts each file system
//!    of the disk (`Filesystem.Unmount`). It opens the disk with
//!    `Block.OpenDevice` and `O_EXCL`, which fails for a disk in use. The
//!    reply has the descriptor of the device with `SCM_RIGHTS`. The calls
//!    can wait for a password, so `write` compares the disk with the plan
//!    again after the open. Then it writes the image from its descriptor,
//!    syncs, reads the bytes back from the disk (`readBack`), and compares
//!    their SHA-256 with the SHA-256 of the bytes that it wrote.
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
const builtin = @import("builtin");
const linux = std.os.linux;
const dbus = @import("dbus.zig");
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const service = "org.freedesktop.UDisks2";
const root = "/org/freedesktop/UDisks2";
const iface_block = "org.freedesktop.UDisks2.Block";
const iface_part = "org.freedesktop.UDisks2.Partition";
const iface_fs = "org.freedesktop.UDisks2.Filesystem";
const iface_swap = "org.freedesktop.UDisks2.Swapspace";
const iface_loop = "org.freedesktop.UDisks2.Loop";
const iface_crypt = "org.freedesktop.UDisks2.Encrypted";
const iface_drive = "org.freedesktop.UDisks2.Drive";

/// The calls that wait for polkit, which can wait for the user.
const slow_ms = 300_000;

/// The folders of the mounts of removable media. A disk with a mount on
/// another path is never written. `/mnt` has the mounts of the
/// administrator, so it is not one of them.
const media_mounts = [_][]const u8{ "/media", "/run/media" };

pub const Block = struct {
    path: []const u8,
    device: []const u8 = "",
    preferred: []const u8 = "",
    size: u64 = 0,
    drive: []const u8 = "/",
    label: []const u8 = "",
    id: []const u8 = "",
    uuid: []const u8 = "",
    // Null is a property that the reply does not have, or that has
    // another type. A disk with one of them is not written.
    read_only: ?bool = null,
    usage: ?[]const u8 = null,
    /// `HintSystem`: a device of the system.
    system: ?bool = null,
    /// The encrypted device under this unlocked device, or "/".
    crypto_backing: ?[]const u8 = null,
    /// The RAID array that this device is a member of, or "/".
    raid: ?[]const u8 = null,
    has_swap: bool = false,
    swap_active: ?bool = null,
    has_crypt: bool = false,
    /// The unlocked device on this encrypted device, or "/".
    cleartext: ?[]const u8 = null,
    has_mounts: bool = false,
    is_loop: bool = false,
    /// The file or the device under this loop device, or "" for none.
    backing: ?[]const u8 = null,
    /// `DeviceNumber`: the `dev_t` of the device, or 0.
    number: u64 = 0,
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
    serial: []const u8 = "",
    id: []const u8 = "",
    /// The times when udisks2 found the drive and its medium.
    detected: u64 = 0,
    media_detected: u64 = 0,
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
                const kind: enum { block, part, fs, swap, crypt, loop, drive, other } = if (std.mem.eql(u8, iface, iface_block)) .block else if (std.mem.eql(u8, iface, iface_part)) .part else if (std.mem.eql(u8, iface, iface_fs)) .fs else if (std.mem.eql(u8, iface, iface_swap)) .swap else if (std.mem.eql(u8, iface, iface_crypt)) .crypt else if (std.mem.eql(u8, iface, iface_loop)) .loop else if (std.mem.eql(u8, iface, iface_drive)) .drive else .other;
                if (kind != .other and kind != .drive and block == null) block = .{ .path = path };
                if (kind == .drive) drive = .{ .path = path };
                if (kind == .fs) block.?.has_fs = true;
                if (kind == .swap) block.?.has_swap = true;
                if (kind == .crypt) block.?.has_crypt = true;
                if (kind == .loop) block.?.is_loop = true;
                while (r.pos < pend) {
                    try r.alignTo(8);
                    const key = try r.string();
                    const sig = try r.signature();
                    const v: Value = .{ .r = &r, .sig = sig };
                    switch (kind) {
                        .block => {
                            const b = &block.?;
                            if (eq(key, "Device")) b.device = try v.bytes() else if (eq(key, "PreferredDevice")) b.preferred = try v.bytes() else if (eq(key, "Size")) b.size = try v.u64v() else if (eq(key, "DeviceNumber")) b.number = try v.u64v() else if (eq(key, "Drive")) b.drive = try v.str("o") else if (eq(key, "ReadOnly")) b.read_only = try v.maybe(bool) else if (eq(key, "IdLabel")) b.label = try v.str("s") else if (eq(key, "Id")) b.id = try v.str("s") else if (eq(key, "IdUUID")) b.uuid = try v.str("s") else if (eq(key, "IdUsage")) b.usage = try v.maybe([]const u8) else if (eq(key, "HintSystem")) b.system = try v.maybe(bool) else if (eq(key, "CryptoBackingDevice")) b.crypto_backing = try v.maybe([]const u8) else if (eq(key, "MDRaidMember")) b.raid = try v.maybe([]const u8) else try v.skip();
                        },
                        .part => if (eq(key, "Table")) {
                            block.?.table = try v.str("o");
                        } else try v.skip(),
                        .fs => if (eq(key, "MountPoints") and eq(sig, "aay")) {
                            block.?.has_mounts = true;
                            const aend = try r.beginArray(4);
                            while (r.pos < aend) try block.?.mounts.append(inv.gpa, try readBytes(&r));
                        } else try v.skip(),
                        .swap => if (eq(key, "Active")) {
                            block.?.swap_active = try v.maybe(bool);
                        } else try v.skip(),
                        .crypt => if (eq(key, "CleartextDevice")) {
                            block.?.cleartext = try v.maybe([]const u8);
                        } else try v.skip(),
                        .loop => if (eq(key, "BackingFile") and eq(sig, "ay")) {
                            block.?.backing = try v.bytes();
                        } else try v.skip(),
                        .drive => {
                            const d = &drive.?;
                            if (eq(key, "Removable")) d.removable = try v.boolean() else if (eq(key, "MediaRemovable")) d.media_removable = try v.boolean() else if (eq(key, "CanPowerOff")) d.can_power_off = try v.boolean() else if (eq(key, "Vendor")) d.vendor = try v.str("s") else if (eq(key, "Model")) d.model = try v.str("s") else if (eq(key, "Serial")) d.serial = try v.str("s") else if (eq(key, "Id")) d.id = try v.str("s") else if (eq(key, "TimeDetected")) d.detected = try v.u64v() else if (eq(key, "TimeMediaDetected")) d.media_detected = try v.u64v() else try v.skip();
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
    /// Null for a value of another type.
    fn maybe(v: Value, comptime T: type) !?T {
        const ok = if (T == bool) eq(v.sig, "b") else eq(v.sig, "s") or eq(v.sig, "o");
        if (!ok) {
            try v.skip();
            return null;
        }
        return if (T == bool) try v.r.boolean() else try v.r.string();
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
    /// The disk itself and each of its partitions.
    parts: std.ArrayListUnmanaged(*const Block) = .empty,
    /// The objects of the mounted file systems of the disk.
    mounted: std.ArrayListUnmanaged([]const u8) = .empty,

    pub fn deinit(p: *Plan, gpa: std.mem.Allocator) void {
        p.parts.deinit(gpa);
        p.mounted.deinit(gpa);
    }

    /// One line for each partition, and for a file system on the whole
    /// disk: the device, the size, the label, and the mount points.
    pub fn describe(p: *const Plan, w: *std.Io.Writer) !void {
        for (p.parts.items) |b| {
            if (b == p.disk and !b.has_fs and b.label.len == 0) continue;
            var sb: [32]u8 = undefined;
            try w.print("  on it now: {s}  {s}  {s}", .{ b.device, human(&sb, b.size), if (b.label.len > 0) b.label else "(no label)" });
            for (b.mounts.items, 0..) |m, k| try w.print("{s}{s}", .{ if (k == 0) "  mounted on " else ", ", m });
            try w.writeAll("\n");
        }
    }

    /// The other plan has the same drive, medium, and partitions.
    fn same(p: *const Plan, o: *const Plan) bool {
        const d = p.drive;
        const e = o.drive;
        if (!eq(d.path, e.path) or !eq(d.serial, e.serial) or !eq(d.id, e.id) or !eq(d.vendor, e.vendor) or !eq(d.model, e.model)) return false;
        if (d.detected != e.detected or d.media_detected != e.media_detected) return false;
        if (!eq(p.disk.path, o.disk.path) or p.parts.items.len != o.parts.items.len) return false;
        // The order of the objects in a reply is free.
        for (p.parts.items) |b| {
            for (o.parts.items) |n| {
                if (eq(b.path, n.path)) {
                    if (b.size != n.size or b.number != n.number or !eq(b.device, n.device) or !eq(b.id, n.id) or !eq(b.label, n.label) or !eq(b.uuid, n.uuid)) return false;
                    break;
                }
            } else return false;
        }
        return true;
    }
};

/// A size in MiB or GiB with one decimal.
pub fn human(buf: []u8, n: u64) []const u8 {
    const gib: f64 = @as(f64, @floatFromInt(n)) / (1 << 30);
    if (gib >= 1) return std.fmt.bufPrint(buf, "{d:.1} GiB", .{gib}) catch "?";
    return std.fmt.bufPrint(buf, "{d} MiB", .{n >> 20}) catch "?";
}

/// The reason why a disk is not written.
pub const Refusal = struct {
    text: []const u8 = "",
    /// The device or the path that the text is about. It points into the
    /// inventory, or into `buf` after `keep`.
    at: []const u8 = "",
    buf: [256]u8 = undefined,

    /// Copies `at`, so that the reason lives longer than the inventory. A
    /// second call is safe: `at` is then `buf`.
    fn keep(r: *Refusal) void {
        const n = @min(r.at.len, r.buf.len);
        @memmove(r.buf[0..n], r.at[0..n]);
        r.at = r.buf[0..n];
    }

    pub fn format(r: Refusal, w: *std.Io.Writer) std.Io.Writer.Error!void {
        if (r.at.len > 0) try w.print("{s}: ", .{r.at});
        try w.writeAll(r.text);
    }
};

fn isMediaMount(m: []const u8) bool {
    for (media_mounts) |s| if (std.mem.startsWith(u8, m, s) and (m.len == s.len or m[s.len] == '/')) return true;
    return false;
}

const crypt_text = "it is encrypted, and udisks2 before 2.8.0 does not tell if it is unlocked";
const unknown_text = "udisks2 does not tell if the system uses it";

/// The reason why the system uses the disk or the partition `b`.
fn inUse(inv: *const Inventory, b: *const Block) ?Refusal {
    const unknown: Refusal = .{ .at = b.device, .text = unknown_text };
    const usage = b.usage orelse return unknown;
    const raid = b.raid orelse return unknown;
    if (b.has_fs and !b.has_mounts) return unknown;
    if (b.system orelse return unknown) return .{ .at = b.device, .text = "it is a device of the system" };
    if (b.has_swap and (b.swap_active orelse return unknown)) return .{ .at = b.device, .text = "it is active swap space" };
    // udisks2 does not give the state of an LVM physical volume without
    // its LVM module, so each one counts as in use.
    if (!eq(raid, "/") or eq(usage, "raid")) return .{ .at = b.device, .text = "it is a RAID member or an LVM physical volume" };
    const unlocked: Refusal = .{ .at = b.device, .text = "it is an unlocked encrypted device: lock it first" };
    if (b.has_crypt and !eq(b.cleartext orelse return .{ .at = b.device, .text = crypt_text }, "/")) return unlocked;
    for (inv.blocks.items) |*o| if (eq(o.crypto_backing orelse return unknown, b.path)) return unlocked;
    for (inv.blocks.items) |*o| if (o.is_loop) {
        const f = o.backing orelse return unknown;
        // An unused loop device has no file and no size.
        if (f.len == 0 and o.size > 0) return unknown;
        if (!std.mem.startsWith(u8, f, "/dev/") or std.mem.startsWith(u8, f, "/dev/shm/")) continue;
        for (inv.blocks.items) |*x| {
            if (x != b and (eq(x.device, f) or (x.preferred.len > 0 and eq(x.preferred, f)))) break;
        } else return .{ .at = b.device, .text = "a loop device can use it: detach the loop device first (losetup -d)" };
    };
    for (b.mounts.items) |m| if (!isMediaMount(m)) return .{ .at = m, .text = "a file system of the disk is mounted there: unmount it first" };
    return null;
}

/// The removable disks of the inventory, for a list.
pub fn candidates(gpa: std.mem.Allocator, inv: *const Inventory) ![]*const Block {
    var out: std.ArrayListUnmanaged(*const Block) = .empty;
    for (inv.blocks.items) |*b| if (inv.removable(b) and b.size > 0) try out.append(gpa, b);
    return out.toOwnedSlice(gpa);
}

/// Takes the disk for an image of `image_size` bytes: DEV, or the one
/// removable disk. Null with the reason in `why`.
pub fn choose(gpa: std.mem.Allocator, inv: *const Inventory, dev: ?[]const u8, image_size: u64, why: *Refusal) std.mem.Allocator.Error!?Plan {
    var disk: ?*const Block = null;
    if (dev) |name| {
        for (inv.blocks.items) |*b| if (eq(b.device, name) or (b.preferred.len > 0 and eq(b.preferred, name))) {
            disk = b;
        };
        const b = disk orelse {
            why.* = .{ .text = "udisks2 knows no such device" };
            return null;
        };
        if (b.table != null) {
            why.* = .{ .text = "it is a partition: give the whole disk" };
            return null;
        }
        if (!inv.removable(b)) {
            why.* = .{ .text = "it is not a removable disk" };
            return null;
        }
    } else {
        const list = try candidates(gpa, inv);
        defer gpa.free(list);
        if (list.len == 0) {
            why.* = .{ .text = "no removable disk: put the card in a reader" };
            return null;
        }
        if (list.len > 1) {
            why.* = .{ .text = "more than one removable disk: name one" };
            return null;
        }
        disk = list[0];
    }
    const b = disk.?;
    // The time of the medium shows a card that changed in the reader.
    if (b.read_only == null or inv.driveOf(b).?.media_detected == 0) {
        why.* = .{ .at = b.device, .text = "udisks2 does not give the state of its medium" };
        return null;
    }
    if (b.read_only.?) {
        why.* = .{ .text = "the disk is read-only (the switch of the card?)" };
        return null;
    }
    if (b.size < image_size) {
        why.* = .{ .text = "the disk is smaller than the image" };
        return null;
    }
    var p: Plan = .{ .disk = b, .drive = inv.driveOf(b).? };
    errdefer p.deinit(gpa);
    for (inv.blocks.items) |*o| {
        const on_disk = o == b or (o.table != null and eq(o.table.?, b.path));
        if (!on_disk) continue;
        if (inUse(inv, o)) |r| {
            why.* = r;
            p.deinit(gpa);
            return null;
        }
        try p.parts.append(gpa, o);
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

/// The flags of the open. `O_EXCL` makes the open of a block device fail
/// when the system uses the device or one of its partitions.
const open_flags: linux.O = .{ .EXCL = true, .SYNC = true, .DSYNC = true, .CLOEXEC = true };

/// Opens the disk for a write that no other user of the disk shares: a
/// descriptor of the device. Each error is final, so a busy disk stays
/// closed. A udisks2 before 2.7.3 has no OpenDevice, and gives an error.
fn open(c: *dbus.Conn, gpa: std.mem.Allocator, path: []const u8) !i32 {
    // A descriptor of an earlier message is not the disk.
    while (c.takeFd()) |old| _ = linux.close(old);
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    // The write reads the bytes back.
    w.string("rw");
    const opts = w.beginArray(8);
    w.beginStruct();
    w.string("flags");
    w.variant("i");
    w.int(@bitCast(open_flags));
    w.endArray(opts);
    const m = try c.call(.{ .destination = service, .path = path, .interface = iface_block, .member = "OpenDevice", .signature = "sa{sv}", .body = try w.bytes() }, slow_ms);
    m.deinit(gpa);
    return c.takeFd() orelse error.CallFailed;
}

/// The tests write to a file. Only a test build has the variable.
const for_tests = if (builtin.is_test) struct {
    var plain_file: bool = false;
} else struct {
    const plain_file = false;
};

/// The descriptor is the block device with the number `dev` of udisks2.
fn isDisk(fd: i32, dev: u64) bool {
    if (for_tests.plain_file) return true;
    var st: linux.Statx = undefined;
    if (bad(linux.statx(fd, "", linux.AT.EMPTY_PATH, .{ .TYPE = true }, &st)) or !st.mask.TYPE) return false;
    return isDevice(st.mode, st.rdev_major, st.rdev_minor, dev);
}

/// `dev` is a `dev_t`: bits 8 to 19 and 44 to 63 are the major number,
/// and bits 0 to 7 and 20 to 43 the minor number.
fn isDevice(mode: u16, major: u32, minor: u32, dev: u64) bool {
    if (dev == 0 or !linux.S.ISBLK(mode)) return false;
    return major == ((dev >> 8) & 0xfff) | ((dev >> 32) & 0xffff_f000) and minor == (dev & 0xff) | ((dev >> 12) & 0xffff_ff00);
}

pub const Progress = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, step: Step, done: u64, total: u64) void,

    pub const Step = enum { write, check };
};

/// The bytes 510 and 511 of a disk image are 55 AA: the signature of a
/// master boot record, which a disk with a GPT has too.
pub fn hasMbr(src: i32) bool {
    var b: [2]u8 = undefined;
    return linux.pread(src, &b, 2, 510) == 2 and b[0] == 0x55 and b[1] == 0xaa;
}

/// `partial` gives the errors that can come after a part of the image is
/// on the disk. With each other error, no byte is written.
/// `UnmountFailed` and `OpenFailed` are error replies of udisks2, with
/// their name and text in the connection.
pub const WriteError = error{ Refused, UnmountFailed, OpenFailed, ReadFailed, WriteFailed, SyncFailed, ReadBackFailed, VerifyFailed } || dbus.Error;

pub fn partial(e: WriteError) bool {
    return switch (e) {
        error.ReadFailed, error.WriteFailed, error.SyncFailed, error.ReadBackFailed, error.VerifyFailed => true,
        else => false,
    };
}

/// Compares the disk of the inventory with the plan of the question:
/// the new plan, or `error.Refused` with the reason in `why`.
fn recheck(gpa: std.mem.Allocator, inv: *const Inventory, old: *const Plan, size: u64, why: *Refusal) WriteError!Plan {
    var p = (try choose(gpa, inv, old.disk.device, size, why)) orelse {
        if (why.at.len == 0) why.at = old.disk.device;
        why.keep();
        return error.Refused;
    };
    if (p.same(old)) return p;
    p.deinit(gpa);
    why.* = .{ .at = old.disk.device, .text = "the disk is not the disk of the question: it changed" };
    return error.Refused;
}

/// Compares the disk with the plan, unmounts its file systems, opens it,
/// compares it again, copies `size` bytes of `src` to it, syncs, and reads
/// them back. Gives the SHA-256 of the bytes, which is the same for both.
/// `unmounted` is true after the first unmount.
pub fn write(c: *dbus.Conn, gpa: std.mem.Allocator, p: *const Plan, src: i32, size: u64, progress: ?Progress, why: *Refusal, unmounted: *bool) WriteError![32]u8 {
    {
        var inv = try Inventory.read(gpa, c);
        defer inv.deinit();
        var now = try recheck(gpa, &inv, p, size, why);
        defer now.deinit(gpa);
        for (now.mounted.items) |m| {
            unmount(c, gpa, m) catch |e| return if (e == error.CallFailed) error.UnmountFailed else e;
            unmounted.* = true;
        }
    }
    const fd = open(c, gpa, p.disk.path) catch |e| return if (e == error.CallFailed) error.OpenFailed else e;
    defer _ = linux.close(fd);
    if (!isDisk(fd, p.disk.number)) {
        why.* = .{ .at = p.disk.device, .text = "udisks2 opened another device" };
        return error.Refused;
    }
    {
        var inv = try Inventory.read(gpa, c);
        defer inv.deinit();
        var now = try recheck(gpa, &inv, p, size, why);
        now.deinit(gpa);
    }
    const buf = try gpa.alignedAlloc(u8, .fromByteUnits(io_align), 4 << 20);
    defer gpa.free(buf);
    var hash = Sha256.init(.{});
    var done: u64 = 0;
    while (done < size) {
        const want: usize = @intCast(@min(buf.len, size - done));
        var got: usize = 0;
        while (got < want) got += count(linux.pread(src, buf[got..].ptr, want - got, @intCast(done + got))) orelse return error.ReadFailed;
        hash.update(buf[0..want]);
        var put: usize = 0;
        while (put < want) put += count(linux.pwrite(fd, buf[put..].ptr, want - put, @intCast(done + put))) orelse return error.WriteFailed;
        done += want;
        if (progress) |pr| pr.f(pr.ctx, .write, done, size);
    }
    if (bad(linux.fsync(fd))) return error.SyncFailed;
    const want = hash.finalResult();
    const got = try readBack(fd, buf, size, progress);
    return if (std.mem.eql(u8, &want, &got)) got else error.VerifyFailed;
}

/// The alignment of the reads with `O_DIRECT`.
const io_align = 4096;

/// The SHA-256 of the first `size` bytes of the disk. The kernel keeps the
/// bytes of the write in its page cache. `POSIX_FADV_DONTNEED` drops them,
/// and `O_DIRECT` reads past the cache where the file has it, so the bytes
/// come from the disk.
fn readBack(fd: i32, buf: []align(io_align) u8, size: u64, progress: ?Progress) WriteError![32]u8 {
    _ = linux.fadvise(fd, 0, 0, linux.POSIX_FADV.DONTNEED);
    const fl = linux.fcntl(fd, linux.F.GETFL, 0);
    if (!bad(fl)) _ = linux.fcntl(fd, linux.F.SETFL, fl | @as(u32, @bitCast(linux.O{ .DIRECT = true })));
    var hash = Sha256.init(.{});
    var done: u64 = 0;
    while (done < size) {
        const want: usize = @intCast(@min(buf.len, size - done));
        // A direct read has a length of whole blocks, so the last one can
        // read past the end of the image.
        const ask = std.mem.alignForward(usize, want, io_align);
        var got: usize = 0;
        while (got < want) got += count(linux.pread(fd, buf[got..].ptr, ask - got, @intCast(done + got))) orelse return error.ReadBackFailed;
        hash.update(buf[0..want]);
        done += want;
        if (progress) |pr| pr.f(pr.ctx, .check, done, size);
    }
    return hash.finalResult();
}

/// The bytes of one read or write: 0 after a signal, to try again. Null
/// is an error, also a call that moved no byte, which has no end.
fn count(rc: usize) ?usize {
    if (bad(rc)) return if (linux.errno(rc) == .INTR) 0 else null;
    return if (rc == 0) null else rc;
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
    serial: []const u8 = "S1",
    media_detected: u64 = 1,
    /// `HintSystem` of the disk, and of its partition.
    system: bool = false,
    part_system: bool = false,
    /// `IdUsage` and `MDRaidMember` of the partition.
    usage: []const u8 = "filesystem",
    raid: []const u8 = "/",
    /// The partition is swap space, and the value of `Active`.
    swap: ?bool = null,
    /// An unlocked device on the partition, in `CryptoBackingDevice` of
    /// that device or in `CleartextDevice` of the partition.
    unlocked: bool = false,
    cleartext: ?[]const u8 = null,
    /// `BackingFile` of a loop device of the size `loop_size`.
    loop: ?[]const u8 = null,
    loop_size: u64 = 1 << 20,
    /// A property that the reply does not have.
    without: []const u8 = "",
};

const Fake = struct {
    disks: []const FakeDisk,
    /// The disks from the read `after_reads` on.
    after: []const FakeDisk = &.{},
    after_reads: usize = 0,
    reads: usize = 0,
    /// The file that OpenDevice gives.
    target: i32 = -1,
    /// The error name of the reply to OpenDevice.
    device_error: []const u8 = "",
    /// The error name of the reply to Unmount.
    unmount_error: []const u8 = "",
    /// The mode and the option `flags` of OpenDevice.
    mode_rw: bool = false,
    flags: ?u32 = null,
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
        prop(w, "Serial", "s");
        w.string(d.serial);
        prop(w, "TimeMediaDetected", "t");
        w.uint64(d.media_detected);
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
        if (!eq(d.without, "ReadOnly")) {
            prop(w, "ReadOnly", "b");
            w.boolean(false);
        }
        prop(w, "HintSystem", "b");
        w.boolean(d.system);
        prop(w, "CryptoBackingDevice", "o");
        w.string("/");
        prop(w, "IdUsage", "s");
        w.string("");
        prop(w, "MDRaidMember", "o");
        w.string("/");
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
        if (!eq(d.without, "HintSystem")) {
            prop(w, "HintSystem", "b");
            w.boolean(d.part_system);
        }
        if (!eq(d.without, "IdUsage")) {
            prop(w, "IdUsage", "s");
            w.string(d.usage);
        }
        if (!eq(d.without, "MDRaidMember")) {
            prop(w, "MDRaidMember", "o");
            w.string(d.raid);
        }
        if (!eq(d.without, "CryptoBackingDevice")) {
            prop(w, "CryptoBackingDevice", "o");
            w.string("/");
        }
        w.endArray(ps);
        if (d.swap) |on| {
            w.beginStruct();
            w.string(iface_swap);
            ps = w.beginArray(8);
            if (!eq(d.without, "Active")) {
                prop(w, "Active", "b");
                w.boolean(on);
            }
            w.endArray(ps);
        }
        if (d.cleartext) |c| {
            w.beginStruct();
            w.string(iface_crypt);
            ps = w.beginArray(8);
            if (!eq(d.without, "CleartextDevice")) {
                prop(w, "CleartextDevice", "o");
                w.string(c);
            }
            w.endArray(ps);
        }
        w.beginStruct();
        w.string(iface_part);
        ps = w.beginArray(8);
        prop(w, "Table", "o");
        w.string(disk);
        w.endArray(ps);
        w.beginStruct();
        w.string(iface_fs);
        ps = w.beginArray(8);
        if (!eq(d.without, "MountPoints")) {
            prop(w, "MountPoints", "aay");
            const mp = w.beginArray(4);
            if (d.mount.len > 0) w.byteString(d.mount);
            w.endArray(mp);
        }
        w.endArray(ps);
        w.endArray(ifs);
        if (d.loop) |file| {
            w.beginStruct();
            w.string(root ++ "/block_devices/loop0");
            ifs = w.beginArray(8);
            w.beginStruct();
            w.string(iface_block);
            ps = w.beginArray(8);
            prop(w, "Device", "ay");
            w.byteString("/dev/loop0");
            prop(w, "Size", "t");
            w.uint64(d.loop_size);
            prop(w, "CryptoBackingDevice", "o");
            w.string("/");
            w.endArray(ps);
            w.beginStruct();
            w.string(iface_loop);
            ps = w.beginArray(8);
            if (!eq(d.without, "BackingFile")) {
                prop(w, "BackingFile", "ay");
                w.byteString(file);
            }
            w.endArray(ps);
            w.endArray(ifs);
        }
        if (d.unlocked) {
            w.beginStruct();
            w.string(root ++ "/block_devices/dm_2d0");
            ifs = w.beginArray(8);
            w.beginStruct();
            w.string(iface_block);
            ps = w.beginArray(8);
            prop(w, "Device", "ay");
            w.byteString("/dev/dm-0");
            prop(w, "CryptoBackingDevice", "o");
            w.string(part);
            w.endArray(ps);
            w.endArray(ifs);
        }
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
            objects(&w, if (f.after.len > 0 and f.reads >= f.after_reads) f.after else f.disks);
            f.reads += 1;
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "a{oa{sa{sv}}}", .body = w.bytes() catch return }) catch return;
        } else if (eq(m.member, "OpenDevice")) {
            f.flags = null;
            readOpen(f, &m) catch return;
            // An open without O_EXCL gets the device, as on a busy disk.
            if (f.device_error.len > 0 and (f.flags orelse 0) & @as(u32, @bitCast(linux.O{ .EXCL = true })) != 0) {
                w.string("Error opening the device: Device or resource busy");
                _ = c.send(.{ .type = .@"error", .error_name = f.device_error, .reply_serial = m.serial, .signature = "s", .body = w.bytes() catch return }) catch return;
                continue;
            }
            w.uint(0);
            c.serial += 1;
            const b = dbus.encode(t.allocator, c.serial, .{ .type = .method_return, .reply_serial = m.serial, .signature = "h", .body = w.bytes() catch return }) catch return;
            defer t.allocator.free(b);
            sendWithFd(fd, b, f.target);
        } else if (eq(m.member, "Unmount") and f.unmount_error.len > 0) {
            w.string("target is busy");
            _ = c.send(.{ .type = .@"error", .error_name = f.unmount_error, .reply_serial = m.serial, .signature = "s", .body = w.bytes() catch return }) catch return;
        } else if (eq(m.member, "PowerOff")) {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
            return;
        } else {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
        }
    }
}

/// Keeps the arguments `sa{sv}` of OpenDevice.
fn readOpen(f: *Fake, m: *const dbus.Message) !void {
    var r = m.reader();
    f.mode_rw = eq(try r.string(), "rw");
    const end = try r.beginArray(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.signature();
        if (eq(key, "flags") and eq(sig, "i")) f.flags = try r.uint() else {
            var k: usize = 0;
            try r.skip(sig, &k);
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
    var why: Refusal = .{};
    var plan = (try choose(t.allocator, &inv, null, image.len, &why)) orelse return error.TestUnexpectedResult;
    defer plan.deinit(t.allocator);
    try t.expectEqualStrings("/dev/sdz", plan.disk.device);
    try t.expectEqualStrings("Card Reader", plan.drive.model);
    var unmounted = false;
    // A descriptor of an earlier message, which is not the disk.
    try p.conn.fds.append(t.allocator, try memFile(""));
    for_tests.plain_file = true;
    defer for_tests.plain_file = false;
    const sum = try write(p.conn, t.allocator, &plan, src, image.len, null, &why, &unmounted);
    var want_sum: [32]u8 = undefined;
    Sha256.hash(&image, &want_sum, .{});
    try t.expectEqualSlices(u8, &want_sum, &sum);
    try t.expect(unmounted);
    // O_EXCL, O_SYNC, and O_CLOEXEC.
    try t.expect(f.mode_rw);
    try t.expectEqual(@as(?u32, @bitCast(open_flags)), f.flags);
    var got: [image.len]u8 = undefined;
    try t.expectEqual(image.len, linux.pread(f.target, &got, got.len, 0));
    try t.expectEqualSlices(u8, &image, &got);
    try t.expect(powerOff(p.conn, t.allocator, plan.disk.path));
    const want = [_][]const u8{ "Hello", "GetManagedObjects", "GetManagedObjects", "Unmount", "OpenDevice", "GetManagedObjects", "GetManagedObjects", "Unmount", "PowerOff" };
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
    var why: Refusal = .{};
    try t.expect(try choose(t.allocator, &inv, "/dev/nvme0n1", 1, &why) == null);
    try t.expectEqualStrings("it is not a removable disk", why.text);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdz1", 1, &why) == null);
    try t.expectEqualStrings("it is a partition: give the whole disk", why.text);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdz", 64 << 20, &why) == null);
    try t.expectEqualStrings("the disk is smaller than the image", why.text);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdy", 1, &why) == null);
    try t.expectEqualStrings("/boot", why.at);
    try t.expect(try choose(t.allocator, &inv, null, 1, &why) == null);
    try t.expectEqualStrings("more than one removable disk: name one", why.text);
    try t.expect(try choose(t.allocator, &inv, "/dev/sdx", 1, &why) == null);
    var plan = (try choose(t.allocator, &inv, "/dev/sdz", 1, &why)).?;
    plan.deinit(t.allocator);
    // The fake bus stops at a PowerOff.
    try t.expect(powerOff(p.conn, t.allocator, plan.disk.path));
}

const old_bytes = "the bytes of the disk";
const new_bytes = "the bytes of an image";

/// Runs `write` on /dev/sdz of the fake bus with a file as the disk. The
/// error, or null after a write. A file with other bytes than `old_bytes`
/// after an error, and other bytes than `new_bytes` with none, fails.
fn tryWrite(f: *Fake, why: *Refusal, name: ?*[64]u8) !?WriteError {
    for_tests.plain_file = true;
    defer for_tests.plain_file = false;
    var unmounted = false;
    return tryWriteTo(f, why, name, &unmounted);
}

fn tryWriteTo(f: *Fake, why: *Refusal, name: ?*[64]u8, unmounted: *bool) !?WriteError {
    const src = try memFile(new_bytes);
    defer _ = linux.close(src);
    f.target = try memFile(old_bytes);
    defer _ = linux.close(f.target);
    var p = try Pair.start(f);
    defer p.stop();
    // The fake bus stops at the end of the connection.
    defer _ = linux.shutdown(p.fds[0], linux.SHUT.RDWR);
    var inv = try Inventory.read(t.allocator, p.conn);
    defer inv.deinit();
    var plan = (try choose(t.allocator, &inv, "/dev/sdz", new_bytes.len, why)) orelse return error.TestUnexpectedResult;
    defer plan.deinit(t.allocator);
    var res: ?WriteError = null;
    if (write(p.conn, t.allocator, &plan, src, new_bytes.len, null, why, unmounted)) |_| {} else |e| res = e;
    why.keep();
    if (name) |n| {
        n.* = @splat(0);
        const e = p.conn.errorName();
        @memcpy(n[0..e.len], e);
    }
    var got: [old_bytes.len]u8 = undefined;
    try t.expectEqual(got.len, linux.pread(f.target, &got, got.len, 0));
    try t.expectEqualStrings(if (res == null) new_bytes else old_bytes, &got);
    return res;
}

const card: FakeDisk = .{ .name = "/dev/sdz", .size = 32 << 20, .removable = true, .mount = "/media/u/OLD" };

test "udisks: a busy disk is an error with no second open and no byte written" {
    var why: Refusal = .{};
    var name: [64]u8 = undefined;
    var f: Fake = .{ .disks = &.{card}, .device_error = "org.freedesktop.UDisks2.Error.Failed" };
    try t.expectEqual(@as(?WriteError, error.OpenFailed), try tryWrite(&f, &why, &name));
    try t.expectEqualStrings("org.freedesktop.UDisks2.Error.Failed", std.mem.sliceTo(&name, 0));
    try t.expectEqual(@as(usize, 5), f.n);
    try t.expectEqualStrings("OpenDevice", f.call(4));
}

test "udisks: a udisks2 with no OpenDevice is an error with no other open" {
    var why: Refusal = .{};
    var name: [64]u8 = undefined;
    var f: Fake = .{ .disks = &.{card}, .device_error = "org.freedesktop.DBus.Error.UnknownMethod" };
    try t.expectEqual(@as(?WriteError, error.OpenFailed), try tryWrite(&f, &why, &name));
    try t.expectEqualStrings("org.freedesktop.DBus.Error.UnknownMethod", std.mem.sliceTo(&name, 0));
    try t.expectEqual(@as(usize, 5), f.n);
    try t.expectEqualStrings("OpenDevice", f.call(4));
}

test "udisks: a disk that changes during the question or the open is not written" {
    var others: [5]FakeDisk = @splat(card);
    others[0].serial = "S2";
    others[1].size = 64 << 20;
    others[2].label = "PHOTOS";
    others[3].media_detected = 2;
    others[4].mount = "/var/lib/x";
    for (&others) |*o| for ([_]usize{ 1, 2 }) |reads| {
        var why: Refusal = .{};
        var f: Fake = .{ .disks = &.{card}, .after = o[0..1], .after_reads = reads };
        try t.expectEqual(@as(?WriteError, error.Refused), try tryWrite(&f, &why, null));
        if (o.mount.len != card.mount.len) try t.expectEqualStrings("/var/lib/x", why.at);
        // A change during the question also unmounts nothing.
        try t.expectEqualStrings(if (reads == 1) "GetManagedObjects" else "OpenDevice", f.call(if (reads == 1) f.n - 1 else f.n - 2));
        try t.expectEqual(@as(usize, if (reads == 1) 3 else 6), f.n);
    };
}

test "udisks: a disk that the system uses is refused" {
    const Case = struct { d: FakeDisk, text: []const u8 };
    var cases: [27]Case = @splat(.{ .d = card, .text = "" });
    cases[0].d.system = true;
    cases[0].text = "/dev/sdz: it is a device of the system";
    cases[1].d.part_system = true;
    cases[1].text = "/dev/sdz1: it is a device of the system";
    cases[2].d.unlocked = true;
    cases[2].text = "/dev/sdz1: it is an unlocked encrypted device: lock it first";
    cases[3].d.usage = "raid";
    cases[3].text = "/dev/sdz1: it is a RAID member or an LVM physical volume";
    cases[4].d.raid = root ++ "/mdraid/a";
    cases[4].text = "/dev/sdz1: it is a RAID member or an LVM physical volume";
    cases[5].d.swap = true;
    cases[5].text = "/dev/sdz1: it is active swap space";
    cases[6].d.mount = "/var/lib/x";
    cases[6].text = "/var/lib/x: a file system of the disk is mounted there: unmount it first";
    cases[7].d.mount = "/mediatheque";
    cases[7].text = "/mediatheque: a file system of the disk is mounted there: unmount it first";
    // Swap space that is not active is free to write.
    cases[8].d.swap = false;
    cases[9].d.cleartext = root ++ "/block_devices/dm_2d0";
    cases[9].text = cases[2].text;
    // A locked encrypted device too.
    cases[10].d.cleartext = "/";
    // A property that the reply does not have is a refusal.
    for (cases[11..16], [_][]const u8{ "HintSystem", "IdUsage", "MDRaidMember", "CryptoBackingDevice", "MountPoints" }) |*k, name| {
        k.d.without = name;
        k.text = "/dev/sdz1: " ++ unknown_text;
    }
    // Each block of the reply needs this one, the disk first.
    cases[14].text = "/dev/sdz: " ++ unknown_text;
    cases[16].d.swap = true;
    cases[16].d.without = "Active";
    cases[16].text = "/dev/sdz1: " ++ unknown_text;
    const loop_text = ": a loop device can use it: detach the loop device first (losetup -d)";
    cases[17].d.loop = "/dev/sdz1";
    cases[17].text = "/dev/sdz1" ++ loop_text;
    cases[18].d.loop = "/dev/sdz";
    cases[18].text = "/dev/sdz" ++ loop_text;
    // A device that no block of the reply has can be a name of the disk.
    cases[19].d.loop = "/dev/disk/by-id/x";
    cases[19].text = "/dev/sdz" ++ loop_text;
    cases[20].d.loop = "";
    cases[20].text = "/dev/sdz: " ++ unknown_text;
    // An unused loop device, and one of a file.
    cases[21].d.loop = "";
    cases[21].d.loop_size = 0;
    cases[22].d.loop = "/var/lib/snapd/a.snap";
    cases[23].d.without = "ReadOnly";
    cases[23].text = "/dev/sdz: udisks2 does not give the state of its medium";
    cases[24].d.media_detected = 0;
    cases[24].text = cases[23].text;
    cases[25].d.cleartext = "/";
    cases[25].d.without = "CleartextDevice";
    cases[25].text = "/dev/sdz1: " ++ crypt_text;
    cases[26].d.mount = "/mnt/backup";
    cases[26].text = "/mnt/backup: a file system of the disk is mounted there: unmount it first";
    for (&cases) |*k| {
        var f: Fake = .{ .disks = (&k.d)[0..1] };
        var p = try Pair.start(&f);
        defer p.stop();
        defer _ = linux.shutdown(p.fds[0], linux.SHUT.RDWR);
        var inv = try Inventory.read(t.allocator, p.conn);
        defer inv.deinit();
        var why: Refusal = .{};
        var plan = try choose(t.allocator, &inv, null, 1, &why);
        defer if (plan) |*pl| pl.deinit(t.allocator);
        try t.expectEqual(k.text.len == 0, plan != null);
        var buf: [160]u8 = undefined;
        try t.expectEqualStrings(k.text, try std.fmt.bufPrint(&buf, "{f}", .{why}));
    }
}

test "udisks: the question has each partition and each mount point" {
    var bare = card;
    bare.label = "";
    var f: Fake = .{ .disks = &.{bare} };
    var p = try Pair.start(&f);
    defer p.stop();
    defer _ = linux.shutdown(p.fds[0], linux.SHUT.RDWR);
    var inv = try Inventory.read(t.allocator, p.conn);
    defer inv.deinit();
    var why: Refusal = .{};
    var plan = (try choose(t.allocator, &inv, null, 1, &why)).?;
    defer plan.deinit(t.allocator);
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    try plan.describe(&w);
    try t.expectEqualStrings("  on it now: /dev/sdz1  31 MiB  (no label)  mounted on /media/u/OLD\n", w.buffered());
}

test "udisks: a read or a write of 0 bytes is an error" {
    try t.expectEqual(@as(?usize, null), count(0));
    try t.expectEqual(@as(?usize, 7), count(7));
    try t.expectEqual(@as(?usize, 0), count(@bitCast(-@as(isize, @backingInt(linux.E.INTR)))));
    try t.expectEqual(@as(?usize, null), count(@bitCast(-@as(isize, @backingInt(linux.E.NOSPC)))));
}

test "udisks: a descriptor of another device is not written" {
    var why: Refusal = .{};
    var unmounted = false;
    // The file of the fake bus is no block device.
    var f: Fake = .{ .disks = &.{card} };
    try t.expectEqual(@as(?WriteError, error.Refused), try tryWriteTo(&f, &why, null, &unmounted));
    try t.expectEqualStrings("udisks2 opened another device", why.text);
    try t.expect(unmounted);
    const blk = linux.S.IFBLK | 0o660;
    try t.expect(isDevice(blk, 8, 32, 0x820));
    try t.expect(!isDevice(blk, 8, 33, 0x820));
    try t.expect(!isDevice(blk, 9, 32, 0x820));
    try t.expect(!isDevice(blk, 0, 0, 0));
    try t.expect(!isDevice(linux.S.IFCHR | 0o660, 8, 32, 0x820));
    // A minor number of more than 8 bits.
    try t.expect(isDevice(blk, 259, 0x12345, 0x12310345));
}

test "udisks: a failed unmount stops before the open" {
    var why: Refusal = .{};
    var unmounted = false;
    var f: Fake = .{ .disks = &.{card}, .unmount_error = "org.freedesktop.UDisks2.Error.DeviceBusy" };
    try t.expectEqual(@as(?WriteError, error.UnmountFailed), try tryWriteTo(&f, &why, null, &unmounted));
    try t.expectEqualStrings("Unmount", f.call(f.n - 1));
    try t.expect(!unmounted);
}

test "udisks: other bytes on the disk after the write are an error" {
    var image: [9000]u8 = @splat('i');
    const src = try memFile(&image);
    defer _ = linux.close(src);
    var f: Fake = .{ .disks = &.{card} };
    f.target = try memFile("");
    defer _ = linux.close(f.target);
    var p = try Pair.start(&f);
    defer p.stop();
    defer _ = linux.shutdown(p.fds[0], linux.SHUT.RDWR);
    var inv = try Inventory.read(t.allocator, p.conn);
    defer inv.deinit();
    var why: Refusal = .{};
    var plan = (try choose(t.allocator, &inv, null, image.len, &why)).?;
    defer plan.deinit(t.allocator);
    for_tests.plain_file = true;
    defer for_tests.plain_file = false;
    // A bad card: the last byte changes after the write.
    const Bad = struct {
        fn step(ctx: *anyopaque, at: Progress.Step, done: u64, total: u64) void {
            const fd: *i32 = @ptrCast(@alignCast(ctx));
            if (at == .write and done == total) _ = linux.pwrite(fd.*, "x", 1, @intCast(total - 1));
        }
    };
    var unmounted = false;
    try t.expectError(error.VerifyFailed, write(p.conn, t.allocator, &plan, src, image.len, .{ .ctx = &f.target, .f = Bad.step }, &why, &unmounted));
    try t.expect(partial(error.VerifyFailed));
    try t.expect(!partial(error.OpenFailed));
}

test "udisks: an image has the signature of a master boot record" {
    var b: [512]u8 = @splat(0);
    const none = try memFile(&b);
    defer _ = linux.close(none);
    try t.expect(!hasMbr(none));
    b[510] = 0x55;
    b[511] = 0xaa;
    const mbr = try memFile(&b);
    defer _ = linux.close(mbr);
    try t.expect(hasMbr(mbr));
    const short = try memFile("just a text file");
    defer _ = linux.close(short);
    try t.expect(!hasMbr(short));
}
