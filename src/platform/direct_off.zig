//! The direct backend on a system that is not Linux. It has the types of
//! `direct.zig`, and `init` always gives an error, because the framebuffer
//! and the event devices are Linux interfaces.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("platform.zig");
const touch = @import("touch.zig");
const geom = @import("../base/geom.zig");
const console = @import("console_off.zig");

pub const Output = enum { auto, vulkan, kms, framebuffer };
pub const Rotation = touch.Rotation;
pub const Renderer = enum { auto, cpu, vulkan };

/// `ztk direct list` lists the screens and input devices of Linux.
pub fn list(_: std.mem.Allocator, _: *std.Io.Writer) !void {
    return error.DirectNeedsLinux;
}
pub const FrameClock = enum { vblank, timer };

/// The statistics of the KMS output that main.zig prints; never made here.
pub const Kms = struct {
    flip_timeouts: u32 = 0,
    period_us: std.atomic.Value(i64) = .init(16_667),
    shown_us: [1024]i64 = undefined,
    shown_count: u32 = 0,

    pub fn name(_: *const Kms) []const u8 {
        return "";
    }
};

pub const Options = struct {
    output: Output = .auto,
    renderer: Renderer = .auto,
    fb_device: []const u8 = "",
    connector: []const u8 = "",
    frame_clock: FrameClock = .vblank,
    rotation: ?touch.Rotation = null,
    scale: f32 = 1,
    scale_auto: bool = false,
    input: []const []const u8 = &.{},
    touch_debounce_ms: ?u32 = null,
    touch_rotation: touch.Rotation = .r0,
    session: console.Session = .{},
    tty: ?[]const u8 = null,
    unsafe_test_device: bool = false,
};

pub const Direct = struct {
    frames: u64 = 0,
    rows_sum: u64 = 0,
    scan_frames: u64 = 0,
    kms: ?*Kms = null,
    lead_us: std.atomic.Value(i64) = .init(6000),
    part_us: [3][0]i64 = .{ .{}, .{}, .{} },
    part_count: u32 = 0,
    logical: geom.Size = .{ .w = 0, .h = 0 },
    gpu_note: []const u8 = "",

    pub fn init(_: std.mem.Allocator, _: Options) !*Direct {
        return error.DirectNeedsLinux;
    }

    pub fn deinit(_: *Direct) void {}

    pub fn platform(_: *Direct) plat.Platform {
        unreachable;
    }

    pub fn outputName(_: *const Direct) []const u8 {
        return "none";
    }

    pub fn rendererName(_: *const Direct) []const u8 {
        return "none";
    }
};
