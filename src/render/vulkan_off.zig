//! The Vulkan renderer that the build option `-Dvulkan=false` leaves
//! out. `init` always gives `error.NoVulkan`, so the program uses the CPU
//! renderer. The file has no C import and no library.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const available = false;

pub const drm_format_xbgr8888: u32 = 0x34324258;
pub const drm_mod_linear: u64 = 0;

/// The cause of `error.NoVulkan`.
pub fn deviceInfo(_: std.mem.Allocator, w: *std.Io.Writer) !bool {
    try w.print("vulkan: none: {s}\n", .{reason()});
    return false;
}

pub fn reason() []const u8 {
    return "the build has no Vulkan renderer";
}

pub const Options = struct {
    device_index: ?u32 = null,
    library_name: []const u8 = "libvulkan.so.1",
    instance_extensions: []const [*:0]const u8 = &.{},
    swapchain: bool = false,
    validate: bool = false,
    drm_device: ?u64 = null,
};

pub const Vulkan = struct {
    pub fn init(_: std.mem.Allocator, _: Options) !*Vulkan {
        return error.NoVulkan;
    }
    pub fn deinit(_: *Vulkan) void {}
    pub fn deviceName(_: *const Vulkan) []const u8 {
        return "";
    }
    pub fn attachAndroid(_: *Vulkan, _: *anyopaque) !void {
        return error.NoVulkan;
    }
    pub fn detach(_: *Vulkan) void {}
    pub fn attached(_: *const Vulkan) bool {
        return false;
    }
    pub fn turns(_: *const Vulkan) u32 {
        return 0;
    }
    pub fn syncExternals(_: *Vulkan, _: anytype) void {}
    pub fn present(_: *Vulkan, _: anytype, _: anytype) !void {
        return error.NoVulkan;
    }
};
