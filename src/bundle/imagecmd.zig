//! `ztk image list` and `ztk image write IMAGE [DEVICE]` (ztk#2446): the
//! removable disks, and the write of a disk image, such as the SD card of
//! `ztk bundle --target pi-zero2`, to one of them. The command runs as
//! the user. It talks to udisks2 on the system bus
//! (`platform/udisks.zig`), and udisks2 asks polkit for the right to open
//! the disk.
//!
//! The order of `write`: it reads the objects of udisks2, takes the disk
//! (DEVICE, else the one removable disk) and refuses a disk that is not
//! removable or that has a partition on a path of the system, shows the
//! disk, its size, its drive, and the labels on it, and asks for `yes`.
//! Then it unmounts the disk, writes the image with its progress, syncs,
//! and powers the drive off. `--yes` answers the question, but only with
//! a DEVICE, so a script never writes a disk that it did not name.
//!
//! `write` is off in this release (`write_ready`): it could overwrite a
//! disk that is in use (ztk#2446). It prints an error and exits with 1
//! before it opens the image or the bus.
//!
//! Linux only: the other systems print a message and exit with 1.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const is_linux = builtin.os.tag == .linux;
const linux = std.os.linux;
const udisks = if (is_linux) @import("../platform/udisks.zig") else struct {};
const dbus = if (is_linux) @import("../platform/dbus.zig") else struct {};

/// False while `write` can overwrite a disk that is in use (ztk#2446).
const write_ready = false;

pub const usage =
    \\usage: ztk image list
    \\       ztk image write [--yes] IMAGE [DEVICE]
    \\
    \\`write` is not in this release: it prints an error and writes nothing.
    \\Use a card tool, such as Raspberry Pi Imager. In a later release:
    \\
    \\`write` writes a disk image, such as the SD card of
    \\`ztk bundle --target pi-zero2 -o app.img`, to a removable disk: an SD
    \\card in a reader, or a USB stick. With no DEVICE it takes the one
    \\removable disk. It shows the disk, its size, and the labels on it, and
    \\asks before it erases it. It never writes a disk that is not removable
    \\or that has a partition mounted on a path of the system. After the
    \\write it syncs and powers the drive off, so the card can come out.
    \\`list` gives the removable disks.
    \\
    \\It uses udisks2 on the system bus, which asks for the password of an
    \\administrator when the system wants it. Linux only.
    \\
    \\Options:
    \\  --yes   answer yes to the question; only with a DEVICE
    \\
;

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, out: *Io.Writer, err: *Io.Writer) !u8 {
    if (args.len == 0) {
        try out.writeAll(usage);
        return 0;
    }
    if (!is_linux) {
        try err.writeAll("ztk image: this system has no udisks2: the command is for Linux. Write the image with a card tool, such as Raspberry Pi Imager.\n");
        return 1;
    }
    var yes = false;
    var words: std.ArrayListUnmanaged([]const u8) = .empty;
    for (args[1..]) |w| {
        if (std.mem.eql(u8, w, "--yes")) yes = true else if (w.len > 0 and w[0] == '-') {
            try err.print("ztk image: unknown option {s}\n", .{w});
            return 2;
        } else try words.append(a, w);
    }
    const cmd = args[0];
    if (std.mem.eql(u8, cmd, "list")) {
        if (words.items.len != 0) return usageErr(err);
        return list(a, env, out, err);
    }
    if (std.mem.eql(u8, cmd, "write")) {
        if (words.items.len < 1 or words.items.len > 2) return usageErr(err);
        const dev: ?[]const u8 = if (words.items.len == 2) words.items[1] else null;
        if (yes and dev == null) {
            try err.writeAll("ztk image: --yes needs a DEVICE, so a script names the disk that it erases\n");
            return 2;
        }
        if (!write_ready) {
            try err.writeAll("ztk image: write is not in this release. Nothing was written. Write the image with a card tool, such as Raspberry Pi Imager.\n");
            return 1;
        }
        return write(io, a, env, words.items[0], dev, yes, err);
    }
    try err.print("ztk image: unknown command {s}\n", .{cmd});
    return usageErr(err);
}

fn usageErr(err: *Io.Writer) !u8 {
    try err.writeAll(usage);
    return 2;
}

fn connect(a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer) !?*dbus.Conn {
    const addr = env.get("DBUS_SYSTEM_BUS_ADDRESS") orelse "unix:path=/run/dbus/system_bus_socket";
    return dbus.Conn.connectWith(a, addr, .{ .unix_fds = true }) catch |e| {
        try err.print("ztk image: no system bus for udisks2 ({s})\n", .{@errorName(e)});
        return null;
    };
}

fn readInventory(a: std.mem.Allocator, c: *dbus.Conn, err: *Io.Writer) !?udisks.Inventory {
    return udisks.Inventory.read(a, c) catch |e| {
        try err.print("ztk image: udisks2 does not answer ({s}): install and start udisks2\n", .{@errorName(e)});
        return null;
    };
}

/// A size in MiB or GiB with one decimal.
fn human(buf: []u8, n: u64) []const u8 {
    const gib: f64 = @as(f64, @floatFromInt(n)) / (1 << 30);
    if (gib >= 1) return std.fmt.bufPrint(buf, "{d:.1} GiB", .{gib}) catch "?";
    return std.fmt.bufPrint(buf, "{d} MiB", .{n >> 20}) catch "?";
}

fn list(a: std.mem.Allocator, env: *const std.process.Environ.Map, out: *Io.Writer, err: *Io.Writer) !u8 {
    const c = (try connect(a, env, err)) orelse return 1;
    defer c.deinit();
    var inv = (try readInventory(a, c, err)) orelse return 1;
    defer inv.deinit();
    const disks = try udisks.candidates(a, &inv);
    if (disks.len == 0) try out.writeAll("No removable disk.\n");
    for (disks) |b| {
        var sb: [32]u8 = undefined;
        const d = inv.driveOf(b).?;
        try out.print("{s}  {s}  {s} {s}\n", .{ b.device, human(&sb, b.size), d.vendor, d.model });
    }
    return 0;
}

const Bar = struct {
    err: *Io.Writer,
    last: u64 = 101,
    fn step(ctx: *anyopaque, done: u64, total: u64) void {
        const b: *Bar = @ptrCast(@alignCast(ctx));
        const pc = done * 100 / @max(total, 1);
        if (pc == b.last) return;
        b.last = pc;
        b.err.print("\rztk image: {d}%", .{pc}) catch {};
        b.err.flush() catch {};
    }
};

fn write(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, image: []const u8, dev: ?[]const u8, yes: bool, err: *Io.Writer) !u8 {
    const path = try a.dupeSentinel(u8, image, 0);
    const orc = linux.open(path, .{ .CLOEXEC = true }, 0);
    if (@as(isize, @bitCast(orc)) < 0) {
        try err.print("ztk image: {s}: cannot open it\n", .{image});
        return 1;
    }
    const src: i32 = @intCast(orc);
    defer _ = linux.close(src);
    const end = linux.lseek(src, 0, linux.SEEK.END);
    if (@as(isize, @bitCast(end)) <= 0) {
        try err.print("ztk image: {s}: an empty file\n", .{image});
        return 1;
    }
    const size: u64 = end;
    const c = (try connect(a, env, err)) orelse return 1;
    defer c.deinit();
    var inv = (try readInventory(a, c, err)) orelse return 1;
    defer inv.deinit();
    var why: []const u8 = "";
    var plan = (try udisks.choose(a, &inv, dev, size, &why)) orelse {
        try err.print("ztk image: {s}: {s}\n", .{ dev orelse "no disk", why });
        if (dev == null) {
            const disks = try udisks.candidates(a, &inv);
            for (disks) |b| {
                var sb: [32]u8 = undefined;
                try err.print("  {s}  {s}\n", .{ b.device, human(&sb, b.size) });
            }
        }
        return 1;
    };
    defer plan.deinit(a);
    var sb: [32]u8 = undefined;
    var ib: [32]u8 = undefined;
    try err.print("ztk image: write {s} ({s}) to {s}: {s} {s}, {s}\n", .{ image, human(&ib, size), plan.disk.device, plan.drive.vendor, plan.drive.model, human(&sb, plan.disk.size) });
    if (plan.labels.items.len > 0) {
        try err.writeAll("  on it now:");
        for (plan.labels.items) |l| try err.print(" {s}", .{l});
        try err.writeAll("\n");
    }
    if (!yes) {
        if (!(Io.File.stdin().isTty(io) catch false)) {
            try err.writeAll("ztk image: no terminal for the question: give the DEVICE and --yes\n");
            return 1;
        }
        try err.print("This erases each file on {s}. Type yes to write: ", .{plan.disk.device});
        try err.flush();
        var line: [16]u8 = undefined;
        var n: usize = 0;
        while (n < line.len) {
            const rc = linux.read(0, line[n..].ptr, 1);
            if (@as(isize, @bitCast(rc)) <= 0 or line[n] == '\n') break;
            n += 1;
        }
        if (!std.mem.eql(u8, std.mem.trim(u8, line[0..n], " \r"), "yes")) {
            try err.writeAll("ztk image: nothing written\n");
            return 1;
        }
    }
    var bar: Bar = .{ .err = err };
    udisks.write(c, a, &plan, src, size, .{ .ctx = &bar, .f = Bar.step }) catch |e| {
        try err.print("\nztk image: the write to {s} stopped: {s}\n", .{ plan.disk.device, switch (e) {
            error.CallFailed => "udisks2 refused it (no right from polkit, or the disk is busy)",
            else => @errorName(e),
        } });
        return 1;
    };
    try err.writeAll("\n");
    if (udisks.powerOff(c, a, plan.disk.path)) {
        try err.print("ztk image: {s} is written and powered off: take the card out\n", .{plan.disk.device});
    } else {
        try err.print("ztk image: {s} is written and synced: eject it before you take the card out\n", .{plan.disk.device});
    }
    return 0;
}

test "image write is off and writes nothing (ztk#2446)" {
    if (!is_linux) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    // An address with no bus: a connect gives another error text.
    var env: std.process.Environ.Map = .init(gpa);
    defer env.deinit();
    try env.put("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent/bus");
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var err: Io.Writer.Allocating = .init(gpa);
    defer err.deinit();
    const code = try run(std.testing.io, arena.allocator(), &env, &.{ "write", "--yes", "/dev/null", "/dev/sdz" }, &out.writer, &err.writer);
    try std.testing.expectEqual(1, code);
    try std.testing.expect(std.mem.startsWith(u8, err.written(), "ztk image: write is not in this release."));
}
