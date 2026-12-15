//! The engine of `ztk::webview` for a build with no web view: `open`
//! fails, so the widget is a placeholder on the headless backend and an
//! error on each other backend (ztk#1809). The other functions have the
//! signatures of `gtk.zig` and do nothing.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const supported = false;

pub fn reason() []const u8 {
    return "no web view in this build";
}

pub fn name() []const u8 {
    return "none";
}

pub fn open() error{Unavailable}!void {
    return error.Unavailable;
}

pub const View = struct { id: u32 };
pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
    surface: bool = false,
};

/// No engine, so no surface of the system (`cef.surface`).
pub fn surface(_: *View) ?struct { page: *anyopaque, popup: ?*anyopaque, popup_rect: [4]i32 } {
    return null;
}
pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

pub fn create(_: u32, _: Options) !*View {
    return error.Unavailable;
}
pub fn destroy(_: *View) void {}
pub fn resize(_: *View, _: u32, _: u32, _: f32) void {}
pub fn load(_: *View, _: []const u8) void {}
pub fn html(_: *View, _: []const u8, _: []const u8) void {}
pub fn run(_: *View, _: []const u8) void {}
pub fn back(_: *View) void {}
pub fn forward(_: *View) void {}
pub fn reload(_: *View) void {}
pub fn stop(_: *View) void {}
pub fn setIntercept(_: *View, _: bool) void {}
pub fn setDevtools(_: *View, _: bool) void {}
pub fn decide(_: *View, _: u64, _: bool) void {}
pub fn pointer(_: *View, _: PointerKind, _: f32, _: f32, _: u8, _: u8, _: Mods) void {}
pub fn scroll(_: *View, _: f32, _: f32, _: f32, _: f32, _: Mods) void {}
pub fn key(_: *View, _: bool, _: u32, _: []const u8, _: Mods) void {}
pub fn focus(_: *View, _: bool) void {}
pub fn takeFrame(_: *View, _: *std.ArrayListUnmanaged(u8), _: std.mem.Allocator) ?[2]u32 {
    return null;
}

/// No frame comes, so no wait (`cef.awaitSize`).
pub fn awaitSize(_: *View, _: u32, _: u32, _: u32) bool {
    return false;
}

/// No frame, so no part of one changed (`cef.lastDirty`).
pub fn lastDirty(_: *View) ?[4]u32 {
    return null;
}
