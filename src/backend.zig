//! The backend of the system, for a program with no backend options of
//! its own: libztk (`Tk_Init`) and the Zig API (`api.Ui`). The runner
//! has its own choice in main.zig, with its flags.
//!
//! The choice, in order: the headless backend with `ZTK_HEADLESS=1`,
//! AppKit on macOS, Win32 on Windows, then on Linux Wayland with
//! `WAYLAND_DISPLAY`, else X11 with `DISPLAY`. The environment comes
//! from the caller as an `Env`, so the choice reads no global state.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztk = @import("ztk.zig");
const Platform = @import("platform/platform.zig").Platform;

/// The variables of the environment that the choice reads.
pub const Env = struct {
    headless: bool = false,
    wayland_display: ?[]const u8 = null,
    display: ?[]const u8 = null,
    xauthority: ?[]const u8 = null,
    home: ?[]const u8 = null,
    runtime_dir: ?[]const u8 = null,
    bus_address: ?[]const u8 = null,
    /// ZTK_RENDERER: cpu, vulkan, or auto on Linux; cpu, d3d12, or warp
    /// on Windows.
    renderer: ?[]const u8 = null,
    /// The name of the program for the desktop, on Linux: the app id of Wayland
    /// and the WM_CLASS of X11. The desktop finds NAME.desktop with it, and so
    /// the icon in the task bar. It must live as long as the backend.
    app_id: []const u8 = "ztk",

    pub fn fromMap(m: *const std.process.Environ.Map) Env {
        return .{
            .headless = if (m.get("ZTK_HEADLESS")) |v| std.mem.eql(u8, v, "1") else false,
            .wayland_display = m.get("WAYLAND_DISPLAY"),
            .display = m.get("DISPLAY"),
            .xauthority = m.get("XAUTHORITY"),
            .home = m.get("HOME"),
            .runtime_dir = m.get("XDG_RUNTIME_DIR"),
            .bus_address = m.get("DBUS_SESSION_BUS_ADDRESS"),
            .renderer = m.get("ZTK_RENDERER"),
        };
    }
};

pub const Backend = union(enum) {
    headless: *ztk.headless.Headless,
    wayland: if (ztk.wayland_enabled) *ztk.wayland.Wayland else void,
    x11: if (ztk.wayland_enabled) *ztk.x11.X11 else void,
    appkit: if (ztk.appkit_enabled) *ztk.appkit.AppKit else void,
    win32: if (ztk.windows_enabled) *ztk.windows.Win32 else void,

    pub fn platform(b: Backend) Platform {
        return switch (b) {
            .headless => |h| h.platform(),
            .wayland => |w| if (ztk.wayland_enabled) w.platform() else unreachable,
            .x11 => |x| if (ztk.wayland_enabled) x.platform() else unreachable,
            .appkit => |m| if (ztk.appkit_enabled) m.platform() else unreachable,
            .win32 => |w| if (ztk.windows_enabled) w.platform() else unreachable,
        };
    }

    pub fn deinit(b: Backend) void {
        switch (b) {
            .headless => |h| h.deinit(),
            .wayland => |w| if (ztk.wayland_enabled) w.deinit(),
            .x11 => |x| if (ztk.wayland_enabled) x.deinit(),
            .appkit => |m| if (ztk.appkit_enabled) m.deinit(),
            .win32 => |w| if (ztk.windows_enabled) w.deinit(),
        }
    }
};

pub const Error = error{ NoDisplay, OutOfMemory, BackendFailed };

/// Opens the backend of the system. `real_clock`: the headless backend
/// follows the clock of the process, so `after 300` waits 300 ms.
pub fn open(gpa: std.mem.Allocator, env: Env, real_clock: bool) Error!Backend {
    if (env.headless) {
        const h = try ztk.headless.Headless.init(gpa);
        h.real_clock = real_clock;
        return .{ .headless = h };
    }
    if (ztk.appkit_enabled) {
        return .{ .appkit = ztk.appkit.AppKit.init(gpa) catch return error.BackendFailed };
    }
    if (ztk.windows_enabled) {
        var o: ztk.windows.Options = .{};
        if (env.renderer) |v| {
            if (std.mem.eql(u8, v, "warp")) {
                o.renderer = .d3d12;
                o.warp = true;
            } else if (std.meta.stringToEnum(ztk.windows.Renderer, v)) |r| o.renderer = r;
        }
        return .{ .win32 = ztk.windows.Win32.init(gpa, o) catch return error.BackendFailed };
    }
    if (ztk.wayland_enabled) {
        if (env.wayland_display != null) {
            return .{ .wayland = ztk.wayland.Wayland.init(gpa, .{
                .runtime_dir = env.runtime_dir,
                .display = env.wayland_display,
                .bus_address = env.bus_address,
                .app_id = env.app_id,
                .renderer = if (env.renderer) |r| std.meta.stringToEnum(ztk.wayland.Renderer, r) orelse .auto else .auto,
            }) catch return error.BackendFailed };
        }
        if (env.display) |d| {
            var auth_buf: [4096]u8 = undefined;
            const authority = env.xauthority orelse if (env.home) |h| std.fmt.bufPrint(&auth_buf, "{s}/.Xauthority", .{h}) catch null else null;
            return .{ .x11 = ztk.x11.X11.init(gpa, .{ .display = d, .authority = authority, .app_id = env.app_id, .bus_address = env.bus_address }) catch return error.BackendFailed };
        }
    }
    return error.NoDisplay;
}
