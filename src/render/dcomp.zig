//! DirectComposition for a window of the D3D12 renderer: a visual with
//! the swapchain of the window as its content, on the target of the
//! window. A swapchain for composition has an alpha channel that DWM
//! keeps, so the system backdrop of the window (Mica, Acrylic) shows
//! where the frame is clear.
//!
//! The slots and the interface IDs follow the C forms in `dcomp.h` of
//! the Windows SDK 10.0.26100.0. `dcomp.dll` opens at run time from the
//! folder of the system; with no such DLL, `attach` gives an error and
//! the window keeps a swapchain of its own.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const com = @import("../sys/com.zig");

const GUID = com.GUID;
const HRESULT = i32;

const IID_IDCompositionDevice = GUID.parse("c37ea93a-e7aa-450d-b16f-9746cb0407f3");

const slot = struct {
    // IDCompositionDevice
    const device_commit = 3;
    const device_create_target_for_hwnd = 6;
    const device_create_visual = 7;
    // IDCompositionTarget
    const target_set_root = 3;
    // IDCompositionVisual
    const visual_set_content = 15;
};

const HMODULE = *opaque {};
extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: ?*anyopaque, flags: u32) callconv(.winapi) ?HMODULE;
extern "kernel32" fn GetProcAddress(module: HMODULE, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;

const CreateDevice = *const fn (?*anyopaque, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT;

var create_device: ?CreateDevice = null;
var loaded = false;

/// `DCompositionCreateDevice` of `dcomp.dll` from the folder of the
/// system, or null. Each window of the process uses the same function.
fn createDevice() ?CreateDevice {
    if (!loaded) {
        loaded = true;
        const m = LoadLibraryExW(std.unicode.utf8ToUtf16LeStringLiteral("dcomp.dll"), null, 0x800) orelse return null;
        create_device = @ptrCast(@alignCast(GetProcAddress(m, "DCompositionCreateDevice") orelse return null));
    }
    return create_device;
}

fn check(hr: HRESULT) !void {
    if (hr < 0) return error.DCompCall;
}

/// The device, the target, and the visual of one window.
pub const Comp = struct {
    device: *anyopaque,
    target: *anyopaque,
    visual: *anyopaque,

    /// Shows `swap` (an IDXGISwapChain1 made for composition) as the
    /// content of `hwnd`, above the client area of the window.
    pub fn attach(hwnd: *anyopaque, swap: *anyopaque) !Comp {
        const f = createDevice() orelse return error.NoDComp;
        // With no DXGI device: a swapchain as content needs none.
        var dev: ?*anyopaque = null;
        try check(f(null, &IID_IDCompositionDevice, &dev));
        errdefer com.release(dev.?);
        var target: ?*anyopaque = null;
        try check(com.call(HRESULT, dev.?, slot.device_create_target_for_hwnd, .{ hwnd, @as(c_int, 1), &target }));
        errdefer com.release(target.?);
        var visual: ?*anyopaque = null;
        try check(com.call(HRESULT, dev.?, slot.device_create_visual, .{&visual}));
        errdefer com.release(visual.?);
        try check(com.call(HRESULT, visual.?, slot.visual_set_content, .{swap}));
        try check(com.call(HRESULT, target.?, slot.target_set_root, .{visual.?}));
        try check(com.call(HRESULT, dev.?, slot.device_commit, .{}));
        return .{ .device = dev.?, .target = target.?, .visual = visual.? };
    }

    pub fn deinit(c: *Comp) void {
        com.release(c.visual);
        com.release(c.target);
        com.release(c.device);
    }
};
