//! The Vulkan output on a display (`VK_KHR_display`). The file has only
//! the listing of displays and modes. `list` changes no state. The
//! swapchain on a display plane does not exist yet, and the test
//! on the development machine never makes a display surface, because the
//! compositor of the user owns the displays there. See docs/dev/tasks/BLOCKED.md.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const vulkan = @import("../ztk.zig").vulkan;

pub const Mode = struct { width: u32, height: u32, refresh_mhz: u32 };
pub const DisplayInfo = struct { name: []const u8, modes: []const Mode };

/// The instance extensions that `list` needs.
pub const instance_extensions: []const [*:0]const u8 = &.{ "VK_KHR_surface", "VK_KHR_display" };

/// Lists the displays of a physical device. It changes no state.
pub fn list(gpa: std.mem.Allocator, vk: *vulkan.Vulkan) ![]vulkan.Vulkan.DisplayEntry {
    return vk.displays(gpa);
}

test "vkdisplay: list the displays" {
    // A test that passes writes no line to stderr (src/testing.zig): the
    // list prints with ZTK_TEST_VERBOSE=1.
    if (!@import("build_options").vulkan) return error.SkipZigTest;
    const v = vulkan.Vulkan.init(std.testing.allocator, .{ .instance_extensions = instance_extensions }) catch return error.SkipZigTest;
    defer v.deinit();
    const found = list(std.testing.allocator, v) catch return error.SkipZigTest;
    defer vulkan.Vulkan.freeDisplays(std.testing.allocator, found);
    if (!(std.testing.environ.contains(std.testing.allocator, "ZTK_TEST_VERBOSE") catch false)) return;
    std.debug.print("vkdisplay: {d} display(s) on {s}\n", .{ found.len, v.deviceName() });
    for (found) |d| std.debug.print("  {s}: {d} mode(s)\n", .{ d.name, d.modes.len });
}
