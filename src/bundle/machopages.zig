//! Whole pages for the segments of an iOS program (ztk#1926).
//!
//! On an iPhone, the Trusted Execution Monitor refuses the code signature
//! of a program whose segments are not whole 16 KB pages: the signature
//! gets the limit of the executable segment from `__TEXT`. The linker
//! of the runtime gives each segment the size of its contents, and the
//! next segment starts at the next page, so the bytes of the padding are
//! already in the file.
//!
//! `pad` reads the load commands of a 64-bit Mach-O and, for each
//! `LC_SEGMENT_64` but `__PAGEZERO` and `__LINKEDIT`, rounds `vmsize` up
//! to a whole page, and `filesize` (when it is not 0) up to a whole page
//! but no more than the new `vmsize`. No byte moves. Each new end must
//! stay at or before the start of the next segment, in memory and in the
//! file; else `pad` writes no field and gives `error.SegmentOverlap`. The
//! caller signs the program after `pad`, as the old signature no longer
//! matches the header.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The page size of arm64 iOS.
pub const page: u64 = 0x4000;

const mh_magic_64: u32 = 0xfeedfacf;
const lc_segment_64: u32 = 0x19;
/// The size of `mach_header_64`.
const header_size = 32;

pub const Error = error{ NotMachO64, BadLoadCommand, SegmentOverlap };

const Seg = struct {
    /// The offset of the command in the file.
    at: usize,
    name: []const u8,
    vmaddr: u64,
    vmsize: u64,
    fileoff: u64,
    filesize: u64,
};

fn roundUp(v: u64) u64 {
    return (v + page - 1) / page * page;
}

fn segName(raw: *const [16]u8) []const u8 {
    return raw[0 .. std.mem.indexOfScalar(u8, raw, 0) orelse 16];
}

/// Rounds the segments of `exe` up to whole pages. Gives the count of
/// segments that changed.
pub fn pad(exe: []u8) Error!u32 {
    if (exe.len < header_size or std.mem.readInt(u32, exe[0..4], .little) != mh_magic_64) return error.NotMachO64;
    const ncmds = std.mem.readInt(u32, exe[16..20], .little);
    const sizeofcmds = std.mem.readInt(u32, exe[20..24], .little);
    if (header_size + @as(usize, sizeofcmds) > exe.len) return error.BadLoadCommand;
    var segs: [32]Seg = undefined;
    var n: usize = 0;
    var at: usize = header_size;
    for (0..ncmds) |_| {
        if (at + 8 > header_size + sizeofcmds) return error.BadLoadCommand;
        const cmd = std.mem.readInt(u32, exe[at..][0..4], .little);
        const size = std.mem.readInt(u32, exe[at + 4 ..][0..4], .little);
        if (size < 8 or at + size > header_size + sizeofcmds) return error.BadLoadCommand;
        if (cmd == lc_segment_64) {
            if (size < 72 or n == segs.len) return error.BadLoadCommand;
            segs[n] = .{
                .at = at,
                .name = segName(exe[at + 8 ..][0..16]),
                .vmaddr = std.mem.readInt(u64, exe[at + 24 ..][0..8], .little),
                .vmsize = std.mem.readInt(u64, exe[at + 32 ..][0..8], .little),
                .fileoff = std.mem.readInt(u64, exe[at + 40 ..][0..8], .little),
                .filesize = std.mem.readInt(u64, exe[at + 48 ..][0..8], .little),
            };
            n += 1;
        }
        at += size;
    }
    // First check each segment, then write, so an overlap writes no field.
    var new_vm: [32]u64 = undefined;
    var new_file: [32]u64 = undefined;
    var changed: u32 = 0;
    for (segs[0..n], 0..) |s, i| {
        new_vm[i] = s.vmsize;
        new_file[i] = s.filesize;
        if (std.mem.eql(u8, s.name, "__PAGEZERO") or std.mem.eql(u8, s.name, "__LINKEDIT")) continue;
        const vm = roundUp(s.vmsize);
        const file = if (s.filesize == 0) 0 else @min(roundUp(s.filesize), vm);
        if (vm == s.vmsize and file == s.filesize) continue;
        // The next segment in memory and in the file: the nearest start
        // after this one. With no segment after it, the file ends it.
        var next_vm: u64 = std.math.maxInt(u64);
        var next_file: u64 = std.math.maxInt(u64);
        for (segs[0..n], 0..) |o, j| {
            if (j == i) continue;
            if (o.vmaddr > s.vmaddr) next_vm = @min(next_vm, o.vmaddr);
            if (o.filesize > 0 and o.fileoff > s.fileoff) next_file = @min(next_file, o.fileoff);
        }
        if (next_file == std.math.maxInt(u64)) next_file = exe.len;
        if (s.vmaddr + vm > next_vm) return error.SegmentOverlap;
        if (file > 0 and s.fileoff + file > next_file) return error.SegmentOverlap;
        new_vm[i] = vm;
        new_file[i] = file;
        changed += 1;
    }
    for (segs[0..n], 0..) |s, i| {
        std.mem.writeInt(u64, exe[s.at + 32 ..][0..8], new_vm[i], .little);
        std.mem.writeInt(u64, exe[s.at + 48 ..][0..8], new_file[i], .little);
    }
    return changed;
}

/// A Mach-O of 64 bits with the given segments, for the tests.
fn testImage(a: std.mem.Allocator, segs: []const struct { []const u8, u64, u64, u64, u64 }, file_len: usize) ![]u8 {
    const exe = try a.alloc(u8, file_len);
    @memset(exe, 0);
    std.mem.writeInt(u32, exe[0..4], mh_magic_64, .little);
    std.mem.writeInt(u32, exe[16..20], @intCast(segs.len), .little);
    std.mem.writeInt(u32, exe[20..24], @intCast(segs.len * 72), .little);
    for (segs, 0..) |s, i| {
        const at = header_size + i * 72;
        std.mem.writeInt(u32, exe[at..][0..4], lc_segment_64, .little);
        std.mem.writeInt(u32, exe[at + 4 ..][0..4], 72, .little);
        @memcpy(exe[at + 8 ..][0..s[0].len], s[0]);
        std.mem.writeInt(u64, exe[at + 24 ..][0..8], s[1], .little);
        std.mem.writeInt(u64, exe[at + 32 ..][0..8], s[2], .little);
        std.mem.writeInt(u64, exe[at + 40 ..][0..8], s[3], .little);
        std.mem.writeInt(u64, exe[at + 48 ..][0..8], s[4], .little);
    }
    return exe;
}

fn sizesOf(exe: []const u8, i: usize) [2]u64 {
    const at = header_size + i * 72;
    return .{ std.mem.readInt(u64, exe[at + 32 ..][0..8], .little), std.mem.readInt(u64, exe[at + 48 ..][0..8], .little) };
}

test "machopages: the segments of the runtime of beta.16 get whole pages" {
    const a = std.testing.allocator;
    // The layout of ztk#1926: __TEXT 0xd39764, __DATA_CONST 0x408,
    // __DATA 0xee8e0, each next segment at the next page.
    const text_end: u64 = 0xd3c000;
    const exe = try testImage(a, &.{
        .{ "__PAGEZERO", 0, 0x100000000, 0, 0 },
        .{ "__TEXT", 0x100000000, 0xd39764, 0, 13866852 },
        .{ "__DATA_CONST", 0x100000000 + text_end, 0x408, text_end, 1032 },
        .{ "__DATA", 0x100000000 + text_end + 0x4000, 0xee8e0, text_end + 0x4000, 626833 },
        .{ "__LINKEDIT", 0x100000000 + text_end + 0x4000 + 0xf0000, 0x1234, text_end + 0x4000 + 0xf0000, 0x1234 },
    }, 0x1000);
    defer a.free(exe);
    try std.testing.expectEqual(@as(u32, 3), try pad(exe));
    try std.testing.expectEqual([2]u64{ 0x100000000, 0 }, sizesOf(exe, 0));
    try std.testing.expectEqual([2]u64{ 0xd3c000, 13877248 }, sizesOf(exe, 1));
    try std.testing.expectEqual([2]u64{ 0x4000, 16384 }, sizesOf(exe, 2));
    try std.testing.expectEqual([2]u64{ 0xf0000, 638976 }, sizesOf(exe, 3));
    try std.testing.expectEqual([2]u64{ 0x1234, 0x1234 }, sizesOf(exe, 4));
    // A second run rounds no segment.
    try std.testing.expectEqual(@as(u32, 0), try pad(exe));
}

test "machopages: a segment that reaches the next one after the round is left as it is" {
    const a = std.testing.allocator;
    const exe = try testImage(a, &.{
        .{ "__TEXT", 0x100000000, 0x5000, 0, 0x5000 },
        .{ "__DATA", 0x100006000, 0x100, 0x6000, 0x100 },
    }, 0x1000);
    defer a.free(exe);
    try std.testing.expectError(error.SegmentOverlap, pad(exe));
    try std.testing.expectEqual([2]u64{ 0x5000, 0x5000 }, sizesOf(exe, 0));
    try std.testing.expectError(error.NotMachO64, pad(exe[4..]));
}
