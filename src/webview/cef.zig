//! The Chromium engine of `ztk::webview`: CEF, the Chromium Embedded
//! Framework, from the package `chromium` of `ztk get` (ztk#1871). The
//! program holds no part of CEF: `open` finds the newest version of the
//! package in the cache of the user, and a later version of this file
//! loads its library with `dlopen`.
//!
//! This version finds the package and gives the reason when it is not
//! there. The engine itself (the offscreen frames, the input, and the
//! bridge) comes in the next step of ztk#1871, so `open` fails and the
//! widget uses the web view of the system (`engines.zig`).
//!
//! A phone has no package: an app store does not allow a download of
//! code, so `supported` is false there.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const packages = @import("../bundle/packages.zig");

pub const supported = packages.hostTarget() != null and !builtin.cpu.arch.isWasm();

var reason_buf: [512]u8 = undefined;
var reason_text: []const u8 = "the Chromium engine is not in this build";

pub fn reason() []const u8 {
    return reason_text;
}

pub fn name() []const u8 {
    return "chromium";
}

fn setReason(comptime fmt: []const u8, args: anytype) void {
    reason_text = std.fmt.bufPrint(&reason_buf, fmt, args) catch "the Chromium engine is not available";
}

/// The folder of the newest version of the package in the cache, or
/// null. The cache comes from HOME, XDG_CACHE_HOME, and LOCALAPPDATA.
pub fn packageFolder(io: std.Io, a: std.mem.Allocator) ?[]const u8 {
    if (!supported) return null;
    if (comptime !builtin.link_libc) return null;
    const target = packages.hostTarget() orelse return null;
    var env: std.process.Environ.Map = .init(a);
    inline for (.{ "HOME", "XDG_CACHE_HOME", "LOCALAPPDATA" }) |k| {
        if (std.c.getenv(k)) |v| env.put(k, std.mem.span(v)) catch return null;
    }
    const chromium = comptime packages.find("chromium").?;
    const vs = packages.installed(chromium, io, a, &env, target) catch return null;
    if (vs.len == 0) return null;
    return packages.folder(chromium, a, &env, vs[0], target) catch null;
}

pub fn open(io_or_null: ?std.Io) error{Unavailable}!void {
    const io = io_or_null orelse {
        setReason("the Chromium engine needs the I/O of the app", .{});
        return error.Unavailable;
    };
    if (!supported) {
        setReason("the Chromium engine has no package for this system", .{});
        return error.Unavailable;
    }
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const dir = packageFolder(io, arena.allocator()) orelse {
        setReason("the Chromium engine is not installed: run `ztk get chromium`", .{});
        return error.Unavailable;
    };
    setReason("the Chromium engine of {s} needs a later version of ztk", .{dir});
    return error.Unavailable;
}

pub const View = struct { id: u32 };
pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};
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
