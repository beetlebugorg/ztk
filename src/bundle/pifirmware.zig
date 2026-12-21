//! The boot files of the firmware of the Raspberry Pi for the card of
//! `ztk bundle --target pi-zero2` (ztk#2446). They are closed files of
//! Broadcom under the licence `LICENCE.broadcom`, which goes on the card
//! with them. They never go in git and never in a ztk release: each user
//! downloads them once into a cache.
//!
//! The files come from one tag of the firmware repository of Raspberry
//! Pi, and each must have the size and the SHA-256 of `files`, so a
//! download gives the same bytes on each computer. The kernel of ztk
//! reads no device tree, so the card has none.
//!
//! The order of the search: the folder of `ZTK_PI_FIRMWARE`, then the
//! cache (`ztk/runtime/pi-firmware/TAG/` in the cache folder of the
//! user), then a download with the consent of the user, as a runtime
//! (`runtimes.Consent`). A file of the wrong size or hash is an error in
//! a folder and is downloaded again in the cache.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const runtimes = @import("runtimes.zig");
const https = @import("ztcl").release.https;
const Sha256 = std.crypto.hash.sha2.Sha256;

/// The tag of the firmware repository.
pub const tag = "1.20250430";

pub const File = struct { name: []const u8, size: usize, sha256: []const u8 };

/// Measured on 2026-12-21 from the files of the tag.
pub const files = [_]File{
    .{ .name = "bootcode.bin", .size = 52476, .sha256 = "b7f7faf1a1c6957e2abb79b5a5171eea7e75de60745481ab9c3890801619cef9" },
    .{ .name = "start.elf", .size = 2988128, .sha256 = "ab505256b80c54a8c34684156e2146ebd373a389cd1b95a4d6accdc54b7f93a5" },
    .{ .name = "fixup.dat", .size = 7325, .sha256 = "35b72b06f658102d1eee57c29fde503e4a590edd280a314ab69874ca9ea5233b" },
    .{ .name = "LICENCE.broadcom", .size = 1594, .sha256 = "c7283ff51f863d93a275c66e3b4cb08021a5dd4d8c1e7acc47d872fbe52d3d6b" },
};

pub fn url(a: std.mem.Allocator, f: File) ![]u8 {
    return std.fmt.allocPrint(a, "https://raw.githubusercontent.com/raspberrypi/firmware/{s}/boot/{s}", .{ tag, f.name });
}

/// True when `data` is the file `f`.
pub fn matches(f: File, data: []const u8) bool {
    if (data.len != f.size) return false;
    var d: [Sha256.digest_length]u8 = undefined;
    Sha256.hash(data, &d, .{});
    const hex = std.fmt.bytesToHex(d, .lower);
    return std.mem.eql(u8, &hex, f.sha256);
}

/// The bytes of each file of `files`, in order, or null with the reason
/// on `err`. The caller frees each.
pub fn obtain(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, consent: runtimes.Consent, err: *Io.Writer) ?[files.len][]u8 {
    var out: [files.len][]u8 = undefined;
    var n: usize = 0;
    if (env.get("ZTK_PI_FIRMWARE")) |dir| {
        for (files) |f| {
            const p = std.fs.path.join(a, &.{ dir, f.name }) catch return fail(a, &out, n);
            defer a.free(p);
            const data = Io.Dir.cwd().readFileAlloc(io, p, a, .limited(f.size + 1)) catch {
                err.print("ztk bundle: no {s} in ZTK_PI_FIRMWARE\n", .{f.name}) catch {};
                return fail(a, &out, n);
            };
            if (!matches(f, data)) {
                a.free(data);
                err.print("ztk bundle: {s} in ZTK_PI_FIRMWARE is not the file of firmware {s}\n", .{ f.name, tag }) catch {};
                return fail(a, &out, n);
            }
            out[n] = data;
            n += 1;
        }
        return out;
    }
    const base = runtimes.cacheBase(a, env) catch {
        err.print("ztk bundle: no cache folder for the firmware of the Pi\n", .{}) catch {};
        return null;
    };
    defer a.free(base);
    const dir = std.fs.path.join(a, &.{ base, "pi-firmware", tag }) catch return null;
    defer a.free(dir);
    var asked = false;
    for (files) |f| {
        const p = std.fs.path.join(a, &.{ dir, f.name }) catch return fail(a, &out, n);
        defer a.free(p);
        if (Io.Dir.cwd().readFileAlloc(io, p, a, .limited(f.size + 1))) |data| {
            if (matches(f, data)) {
                out[n] = data;
                n += 1;
                continue;
            }
            a.free(data);
        } else |_| {}
        if (!asked) {
            if (!mayDownload(io, consent, err)) return fail(a, &out, n);
            asked = true;
        }
        const u = url(a, f) catch return fail(a, &out, n);
        defer a.free(u);
        const data = https.get(io, a, u, "https", f.size + 1) catch |e| {
            err.print("ztk bundle: the download of {s} failed: {s}\n", .{ f.name, @errorName(e) }) catch {};
            return fail(a, &out, n);
        };
        if (!matches(f, data)) {
            a.free(data);
            err.print("ztk bundle: the download of {s} is not the file of firmware {s}\n", .{ f.name, tag }) catch {};
            return fail(a, &out, n);
        }
        Io.Dir.cwd().createDirPath(io, dir) catch {};
        Io.Dir.cwd().writeFile(io, .{ .sub_path = p, .data = data }) catch {};
        out[n] = data;
        n += 1;
    }
    return out;
}

fn fail(a: std.mem.Allocator, out: *[files.len][]u8, n: usize) ?[files.len][]u8 {
    for (out[0..n]) |b| a.free(b);
    return null;
}

/// The consent of the user for the download, before any request.
fn mayDownload(io: Io, consent: runtimes.Consent, err: *Io.Writer) bool {
    switch (consent) {
        .yes => return true,
        .never => {
            err.print("ztk bundle: the firmware of the Pi is not in the cache, and --offline allows no download\n", .{}) catch {};
            return false;
        },
        .ask => {},
    }
    const tty = Io.File.stdin().isTty(io) catch false;
    if (!tty) {
        err.print("ztk bundle: the card needs the boot files of the Raspberry Pi firmware {s} (about 3 MB, Broadcom licence). Give --yes or ZTK_RUNTIME_DOWNLOAD=1 to download them, or ZTK_PI_FIRMWARE=DIR for a folder with them.\n", .{tag}) catch {};
        return false;
    }
    err.print("ztk bundle: download the boot files of the Raspberry Pi firmware {s} (about 3 MB, Broadcom licence)? [y/N] ", .{tag}) catch {};
    err.flush() catch {};
    var buf: [16]u8 = undefined;
    var r = Io.File.stdin().reader(io, &buf);
    const line = r.interface.takeDelimiterExclusive('\n') catch return false;
    const t = std.mem.trim(u8, line, " \t\r");
    return t.len > 0 and (t[0] == 'y' or t[0] == 'Y');
}

test "pifirmware: matches checks the size and the hash" {
    const f: File = .{ .name = "x", .size = 3, .sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" };
    try std.testing.expect(matches(f, "abc"));
    try std.testing.expect(!matches(f, "abd"));
    try std.testing.expect(!matches(f, "ab"));
    const u = try url(std.testing.allocator, files[0]);
    defer std.testing.allocator.free(u);
    try std.testing.expectEqualStrings("https://raw.githubusercontent.com/raspberrypi/firmware/1.20250430/boot/bootcode.bin", u);
}
