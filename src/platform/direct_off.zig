//! The direct backend on a system that is not Linux. It has the types of
//! `direct.zig`, and `init` always gives an error, because the framebuffer
//! and the event devices are Linux interfaces.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("platform.zig");
const touch = @import("touch.zig");
const console = @import("console_off.zig");

pub const Output = enum { auto, vulkan, kms, framebuffer };
pub const FrameClock = enum { vblank, timer };

pub fn outputNotes() []const u8 {
    return "";
}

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
    fb_device: []const u8 = "",
    connector: []const u8 = "",
    frame_clock: FrameClock = .vblank,
    rotation: ?touch.Rotation = null,
    scale: f32 = 1,
    touch_debounce_ms: ?u32 = null,
    session: console.Session = .{},
    tty: ?[]const u8 = null,
    unsafe_test_device: bool = false,
    gpu_trace: bool = false,
};

pub const Direct = struct {
    frames: u64 = 0,
    rows_sum: u64 = 0,
    kms: ?*Kms = null,
    lead_us: std.atomic.Value(i64) = .init(6000),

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
};
