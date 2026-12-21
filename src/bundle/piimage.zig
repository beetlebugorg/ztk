//! The SD card image of `ztk bundle --target pi-zero2` (ztk#2446): one
//! MBR with one FAT32 partition of 64 MiB, which the boot ROM of the
//! Raspberry Pi reads. A person writes the file to a card with any tool.
//!
//! The partition holds the boot files of the firmware, `config.txt`, the
//! kernel `ztk.img`, the app as `APP.ZIP`, and the two files of the A/B
//! boot of TclOS: `NEXT.IMG` of 32 MiB, the kernel to try, and
//! `BOOT.TXT`, one line of state padded to 64 bytes (`abboot.zig` of the
//! ztcl kernel writes both in place, so they keep their size). With
//! Wi-Fi, `WIFI.TXT` holds the name and the password of the network (the
//! form of `wifiset.zig` of the ztcl kernel: `wifi 1 SSIDHEX PASSHEX`
//! padded with spaces to 256 bytes), and `WIFIFW.BIN`, `WIFINV.TXT`, and
//! `WIFICLM.BIN` the firmware of the chip. The kernel reads each of them
//! by a fixed name, and the app of the card reaches none.
//!
//! The writers of ztcl make the bytes (`ztcl.image.mbr`, `image.fat`).
//! The same files give the same image: the volume ID and the disk ID
//! come from a hash of the files, and each entry has the one time 1980.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const fat = ztcl.image.fat;
const mbr = ztcl.image.mbr;

/// The size of the boot partition. TclOS adds a data partition on the
/// rest of the card later.
pub const partition_size: u64 = 64 << 20;
/// The size of `NEXT.IMG`, the largest kernel that the A/B boot takes.
pub const next_size: usize = 32 << 20;
/// The size of `BOOT.TXT`.
pub const boot_txt_size: usize = 64;

/// The screen of `config.txt`: the size of an HDMI panel in pixels, or
/// null for the mode that the screen asks for.
/// The file of the network on the card, and its size.
pub const wifi_file = "WIFI.TXT";
pub const wifi_file_size = 256;
pub const max_ssid = 32;
pub const max_pass = 63;

/// The firmware of the Wi-Fi chip: the name in the folder of `--wifi`
/// and the name on the card that `src/pi.zig` reads.
pub const wifi_chip_files = [_]struct { source: []const u8, card: []const u8 }{
    .{ .source = "43430b0.bin", .card = "WIFIFW.BIN" },
    .{ .source = "43430b0.txt", .card = "WIFINV.TXT" },
    .{ .source = "43430b0.clm_blob", .card = "WIFICLM.BIN" },
};

/// The text of `WIFI.TXT`: `wifi 1 `, the name and the password in
/// lowercase hex, padded with spaces, and a newline at the end. Null when
/// the name is empty or a field is too long.
pub fn wifiText(ssid: []const u8, pass: []const u8) ?[wifi_file_size]u8 {
    if (ssid.len == 0 or ssid.len > max_ssid or pass.len > max_pass) return null;
    var out: [wifi_file_size]u8 = @splat(' ');
    const head = "wifi 1 ";
    @memcpy(out[0..head.len], head);
    var w: usize = head.len;
    const hex = "0123456789abcdef";
    for (ssid) |b| {
        out[w] = hex[b >> 4];
        out[w + 1] = hex[b & 15];
        w += 2;
    }
    w += 1;
    for (pass) |b| {
        out[w] = hex[b >> 4];
        out[w + 1] = hex[b & 15];
        w += 2;
    }
    out[wifi_file_size - 1] = '\n';
    return out;
}

pub const Screen = struct { w: u32, h: u32 };

pub const Input = struct {
    /// The boot files of the firmware, by name (`bootcode.bin`,
    /// `start.elf`, `fixup.dat`, `LICENCE.broadcom`).
    firmware: []const fat.File,
    /// The kernel, `ztk.img`.
    kernel: []const u8,
    /// The zip of the app (`tools/pi-app.tcl` form).
    app: []const u8,
    screen: ?Screen = null,
    /// The Wi-Fi files (`wifiText`, `wifi_chip_files`), or none.
    wifi: []const fat.File = &.{},
};

/// The text of `config.txt`. The keys follow the config.txt of the ztcl
/// kernel (`src/uk/pi/config.txt`): AArch64, the kernel at 0x80000, the
/// clock of the PL011 UART, and the memory of the GPU.
pub fn configText(a: std.mem.Allocator, screen: ?Screen) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try out.appendSlice(a,
        \\# The config.txt of a TclOS card of ztk bundle (ztk#2446).
        \\arm_64bit=1
        \\kernel=ztk.img
        \\kernel_address=0x80000
        \\init_uart_clock=48000000
        \\enable_uart=1
        \\gpu_mem=64
        \\
    );
    if (screen) |s| try out.print(a,
        \\# A panel of {d} by {d} pixels on HDMI.
        \\hdmi_group=2
        \\hdmi_mode=87
        \\hdmi_cvt={d} {d} 60 6 0 0 0
        \\hdmi_drive=1
        \\
    , .{ s.w, s.h, s.w, s.h });
    return out.toOwnedSlice(a);
}

/// The bytes of `BOOT.TXT`: `none` padded with spaces.
pub fn bootTxt() [boot_txt_size]u8 {
    var b: [boot_txt_size]u8 = @splat(' ');
    @memcpy(b[0..4], "none");
    b[boot_txt_size - 1] = '\n';
    return b;
}

/// The whole disk image. The caller frees it.
pub fn write(a: std.mem.Allocator, in: Input) ![]u8 {
    const config = try configText(a, in.screen);
    defer a.free(config);
    const next = try a.alloc(u8, next_size);
    defer a.free(next);
    @memset(next, 0);
    const boot = bootTxt();
    var files: std.ArrayList(fat.File) = .empty;
    defer files.deinit(a);
    try files.appendSlice(a, in.firmware);
    try files.appendSlice(a, &.{
        .{ .path = "config.txt", .data = config },
        .{ .path = "ztk.img", .data = in.kernel },
        .{ .path = "APP.ZIP", .data = in.app },
        .{ .path = "NEXT.IMG", .data = next },
        .{ .path = "BOOT.TXT", .data = &boot },
    });
    for (in.wifi) |f| try files.append(a, f);
    // The IDs come from the files, so the same files give the same bytes.
    var h = std.hash.Wyhash.init(0x2446);
    for (files.items) |f| {
        h.update(f.path);
        h.update(f.data);
    }
    const id = h.final();
    const part = try fat.write(a, .{ .size = partition_size, .volume_id = @truncate(id), .label = "TCLOS", .hidden = mbr.alignment }, files.items);
    defer a.free(part);
    return mbr.disk(a, @truncate(id >> 32), &.{.{ .type = .fat32_lba, .data = part }});
}

// ------------------------------------------------------------- the tests

/// The data of a file of the root folder by its 8.3 name, such as
/// `BOOTCODEBIN`: a small reader for the tests, which follows the FAT.
fn rootFile(img: []const u8, short: *const [11]u8) ?[]const u8 {
    var ents: [4]mbr.Entry = undefined;
    const parts = mbr.read(img[0..512], &ents) catch return null;
    const base: usize = @as(usize, parts[0].start) * 512;
    const v = img[base..];
    const per: usize = v[13];
    const reserved: usize = std.mem.readInt(u16, v[14..16], .little);
    const nfats: usize = v[16];
    const fat_sectors: usize = std.mem.readInt(u32, v[36..40], .little);
    const root: u32 = std.mem.readInt(u32, v[44..48], .little);
    const data = (reserved + nfats * fat_sectors) * 512;
    const table = v[reserved * 512 ..][0 .. fat_sectors * 512];
    const at = struct {
        fn f(d: usize, p: usize, c: u32) usize {
            return d + (@as(usize, c) - 2) * p * 512;
        }
    }.f;
    var c = root;
    while (c < 0x0ffffff8) : (c = std.mem.readInt(u32, table[c * 4 ..][0..4], .little) & 0x0fffffff) {
        const dir = v[at(data, per, c)..][0 .. per * 512];
        var k: usize = 0;
        while (k < dir.len) : (k += 32) {
            const e = dir[k..][0..32];
            if (e[0] == 0) return null;
            if (e[11] == 0x0f or !std.mem.eql(u8, e[0..11], short)) continue;
            const size = std.mem.readInt(u32, e[28..32], .little);
            const first = (@as(u32, std.mem.readInt(u16, e[20..22], .little)) << 16) | std.mem.readInt(u16, e[26..28], .little);
            var out = std.ArrayList(u8).empty;
            var cc = first;
            while (out.items.len < size and cc >= 2 and cc < 0x0ffffff8) : (cc = std.mem.readInt(u32, table[cc * 4 ..][0..4], .little) & 0x0fffffff) {
                out.appendSlice(std.testing.allocator, v[at(data, per, cc)..][0 .. per * 512]) catch return null;
            }
            defer out.deinit(std.testing.allocator);
            if (out.items.len < size) return null;
            // The data lies in the image in runs; the test compares a copy.
            return std.testing.allocator.dupe(u8, out.items[0..size]) catch null;
        }
    }
    return null;
}

test "piimage: one FAT32 partition of 64 MiB with the boot files, the app, and the A/B files" {
    const a = std.testing.allocator;
    const fw = [_]fat.File{
        .{ .path = "bootcode.bin", .data = "boot rom stage" },
        .{ .path = "start.elf", .data = "gpu firmware" },
        .{ .path = "fixup.dat", .data = "fixup" },
        .{ .path = "LICENCE.broadcom", .data = "licence" },
    };
    const img = try write(a, .{ .firmware = &fw, .kernel = "kernel bytes", .app = "PK app", .screen = .{ .w = 800, .h = 480 } });
    defer a.free(img);
    var ents: [4]mbr.Entry = undefined;
    const parts = try mbr.read(img[0..512], &ents);
    try std.testing.expectEqual(@as(usize, 1), parts.len);
    try std.testing.expectEqual(mbr.Type.fat32_lba, parts[0].type);
    try std.testing.expectEqual(@as(u32, mbr.alignment), parts[0].start);
    try std.testing.expectEqual(@as(u32, partition_size / 512), parts[0].sectors);
    try std.testing.expectEqual(@as(usize, mbr.alignment * 512 + partition_size), img.len);
    const cases = .{
        .{ "BOOTCODEBIN", "boot rom stage" }, .{ "START   ELF", "gpu firmware" },
        .{ "FIXUP   DAT", "fixup" },          .{ "ZTK     IMG", "kernel bytes" },
        .{ "APP     ZIP", "PK app" },
    };
    inline for (cases) |c| {
        const got = rootFile(img, c[0]) orelse return error.TestUnexpectedResult;
        defer a.free(got);
        try std.testing.expectEqualStrings(c[1], got);
    }
    const cfg = rootFile(img, "CONFIG  TXT") orelse return error.TestUnexpectedResult;
    defer a.free(cfg);
    try std.testing.expect(std.mem.indexOf(u8, cfg, "kernel=ztk.img\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, cfg, "hdmi_cvt=800 480 60") != null);
    const next = rootFile(img, "NEXT    IMG") orelse return error.TestUnexpectedResult;
    defer a.free(next);
    try std.testing.expectEqual(next_size, next.len);
    const boot = rootFile(img, "BOOT    TXT") orelse return error.TestUnexpectedResult;
    defer a.free(boot);
    try std.testing.expectEqual(boot_txt_size, boot.len);
    try std.testing.expect(std.mem.startsWith(u8, boot, "none "));
    // The same files give the same bytes.
    const again = try write(a, .{ .firmware = &fw, .kernel = "kernel bytes", .app = "PK app", .screen = .{ .w = 800, .h = 480 } });
    defer a.free(again);
    try std.testing.expect(std.mem.eql(u8, img, again));
}

test "piimage: WIFI.TXT holds the network in hex in the form of the kernel" {
    const t = wifiText("My Net", "pa ss").?;
    try std.testing.expectEqualStrings("wifi 1 4d79204e6574 7061207373 ", t[0..29]);
    try std.testing.expectEqual(@as(u8, '\n'), t[wifi_file_size - 1]);
    try std.testing.expect(wifiText("", "x") == null);
    try std.testing.expect(wifiText("n", &@as([64]u8, @splat('p'))) == null);
    try std.testing.expect(wifiText(&@as([32]u8, @splat('n')), &@as([63]u8, @splat('p'))) != null);
}
