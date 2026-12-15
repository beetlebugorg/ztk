//! The two engines of `ztk::webview` (ztk#1871): the web view of the
//! system (`system`: WebKitGTK, WKWebView, WebView2, the iframe of the
//! web build, or none), and Chromium (`cef.zig`), the package of `ztk get`.
//!
//! `-engine chromium` asks for Chromium. When it cannot open (no
//! grant, no package, a phone, the web build), the widget uses the web
//! view of the system, and `.w engine` says which one runs: an app runs
//! with either engine with no change of its code. `-engine webkit` asks
//! for WebKit, which is the web view of the system on Linux, macOS, and
//! iOS. On the other platforms it falls back to the web view of the
//! system in the same way (ztk#2033). A `View` here holds
//! the view of one engine, and each function passes the call to it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");

/// The web view of the system of this build. Each engine has the
/// functions of `gtk.zig`.
pub const system = if (@import("gtk.zig").supported) @import("gtk.zig") else if (@import("wk.zig").supported) @import("wk.zig") else if (@import("webview2.zig").supported) @import("webview2.zig") else if (@import("android.zig").supported) @import("android.zig") else if (@import("web.zig").supported) @import("web.zig") else @import("none.zig");

/// The Chromium engine, or none in the web build.
const cef = if (builtin.cpu.arch.isWasm()) @import("none.zig") else @import("cef.zig");

pub const Kind = enum { system, chromium };

/// The values of `-engine`. `webkit` runs as `Kind.system` where that
/// is WebKit.
pub const Want = enum { system, chromium, webkit };

/// True where the web view of the system is WebKit.
pub const system_is_webkit = @import("gtk.zig").supported or @import("wk.zig").supported;

/// The reason of the fallback of `-engine webkit` where the web view of
/// the system is not WebKit.
pub const no_webkit = "WebKit is not the web view of this platform";

pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
    /// A surface of the system in place of a frame of pixels, on an
    /// engine and a backend that can (`surface`, ztk#2402).
    surface: bool = false,
};
pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

pub const View = union(Kind) {
    system: *system.View,
    chromium: *cef.View,
};

/// Opens the engine `k`. The reason of a failure is `reason(k)`.
pub fn open(k: Kind, io: ?std.Io) error{Unavailable}!void {
    return switch (k) {
        .system => system.open(),
        .chromium => if (comptime builtin.cpu.arch.isWasm()) cef.open() else cef.open(io),
    };
}

pub fn reason(k: Kind) []const u8 {
    return switch (k) {
        .system => system.reason(),
        .chromium => if (comptime builtin.cpu.arch.isWasm()) "the Chromium engine has no package for the web build" else cef.reason(),
    };
}

pub fn name(k: Kind) []const u8 {
    return switch (k) {
        .system => system.name(),
        .chromium => if (comptime builtin.cpu.arch.isWasm()) "chromium" else cef.name(),
    };
}

pub fn create(k: Kind, id: u32, o: Options) !View {
    return switch (k) {
        .system => .{ .system = try system.create(id, .{ .bridge = o.bridge, .devtools = o.devtools, .intercept = o.intercept, .background = o.background }) },
        .chromium => .{ .chromium = try cef.create(id, .{ .bridge = o.bridge, .devtools = o.devtools, .intercept = o.intercept, .background = o.background, .surface = o.surface }) },
    };
}

/// Calls the function `f` of the engine of `v` with the view and `args`.
inline fn call(v: View, comptime f: []const u8, args: anytype) void {
    switch (v) {
        .system => |s| @call(.auto, @field(system, f), .{s} ++ args),
        .chromium => |c| @call(.auto, @field(cef, f), .{c} ++ args),
    }
}

pub fn destroy(v: View) void {
    call(v, "destroy", .{});
}
pub fn resize(v: View, w: u32, h: u32, zoom: f32) void {
    call(v, "resize", .{ w, h, zoom });
}
pub fn load(v: View, url: []const u8) void {
    call(v, "load", .{url});
}
pub fn html(v: View, text: []const u8, base: []const u8) void {
    call(v, "html", .{ text, base });
}
pub fn run(v: View, js: []const u8) void {
    call(v, "run", .{js});
}
pub fn back(v: View) void {
    call(v, "back", .{});
}
pub fn forward(v: View) void {
    call(v, "forward", .{});
}
pub fn reload(v: View) void {
    call(v, "reload", .{});
}
pub fn stop(v: View) void {
    call(v, "stop", .{});
}
pub fn setIntercept(v: View, on: bool) void {
    call(v, "setIntercept", .{on});
}
/// `.w traffic on|off`. False where the engine has no traffic.
pub fn setTraffic(v: View, on: bool) bool {
    switch (v) {
        .system => |s| if (comptime @hasDecl(system, "setTraffic")) system.setTraffic(s, on) else return false,
        .chromium => |c| if (comptime @hasDecl(cef, "setTraffic")) cef.setTraffic(c, on) else return false,
    }
    return true;
}
/// Sends a call of the DevTools Protocol. False where the engine has
/// no DevTools Protocol.
pub fn devtoolsCall(v: View, id: u32, msg: []const u8) bool {
    switch (v) {
        .system => |s| if (comptime @hasDecl(system, "devtoolsCall")) system.devtoolsCall(s, id, msg) else return false,
        .chromium => |c| if (comptime @hasDecl(cef, "devtoolsCall")) cef.devtoolsCall(c, id, msg) else return false,
    }
    return true;
}
/// `-request` on or off. False where the engine has no control of the
/// requests.
pub fn setControl(v: View, on: bool) bool {
    switch (v) {
        .system => |s| if (comptime @hasDecl(system, "setControl")) system.setControl(s, on) else return false,
        .chromium => |c| if (comptime @hasDecl(cef, "setControl")) cef.setControl(c, on) else return false,
    }
    return true;
}
/// The answer of `-request` for the request of `token`. The engine
/// copies the texts.
pub const Answer = struct {
    token: u64,
    /// The request stops.
    block: bool = false,
    /// A new URL, or empty.
    url: []const u8 = "",
    /// Name and value of each header to set, each after a byte 0x1f.
    headers: []const u8 = "",
    /// A response of Tcl in place of the network.
    serve: bool = false,
    status: i32 = 200,
    mime: []const u8 = "",
    body: []const u8 = "",
};
pub fn decideRequest(v: View, d: Answer) void {
    switch (v) {
        .system => {},
        .chromium => |c| if (comptime @hasDecl(cef, "decideRequest")) cef.decideRequest(c, d),
    }
}
/// `-downloads`: the folder of the downloads, or empty to block them.
/// False where the engine has no downloads.
pub fn setDownloads(v: View, dir: []const u8) bool {
    switch (v) {
        .system => |s| if (comptime @hasDecl(system, "setDownloads")) system.setDownloads(s, dir) else return false,
        .chromium => |c| if (comptime @hasDecl(cef, "setDownloads")) cef.setDownloads(c, dir) else return false,
    }
    return true;
}
pub fn setDevtools(v: View, on: bool) void {
    call(v, "setDevtools", .{on});
}
pub fn decide(v: View, token: u64, allow: bool) void {
    call(v, "decide", .{ token, allow });
}
pub fn pointer(v: View, kind: PointerKind, x: f32, y: f32, button: u8, count: u8, mods: Mods) void {
    switch (v) {
        .system => |s| system.pointer(s, @fromBackingInt(@intCast(@backingInt(kind))), x, y, button, count, @bitCast(mods)),
        .chromium => |c| cef.pointer(c, @fromBackingInt(@intCast(@backingInt(kind))), x, y, button, count, @bitCast(mods)),
    }
}
pub fn scroll(v: View, x: f32, y: f32, dx: f32, dy: f32, mods: Mods) void {
    switch (v) {
        .system => |s| system.scroll(s, x, y, dx, dy, @bitCast(mods)),
        .chromium => |c| cef.scroll(c, x, y, dx, dy, @bitCast(mods)),
    }
}
pub fn key(v: View, press: bool, keysym: u32, text: []const u8, mods: Mods) void {
    switch (v) {
        .system => |s| system.key(s, press, keysym, text, @bitCast(mods)),
        .chromium => |c| cef.key(c, press, keysym, text, @bitCast(mods)),
    }
}
/// True when the engine of the system shows the page in a window or an
/// element of its own (Android), so the widget gives it its place after
/// each frame.
pub const places = @hasDecl(system, "place");

/// The place of the content box and the part of it that the parents
/// show, in logical pixels of the window of `.` (`widget.Place` with no
/// id), at `scale` device pixels for each.
pub fn place(v: View, p: [8]i32, scale: f32) void {
    switch (v) {
        .system => |s| if (comptime places) system.place(s, p, scale),
        .chromium => {},
    }
}

pub fn focus(v: View, on: bool) void {
    call(v, "focus", .{on});
}
pub fn takeFrame(v: View, out: *std.ArrayListUnmanaged(u8), alloc: std.mem.Allocator) ?[2]u32 {
    return switch (v) {
        .system => |s| system.takeFrame(s, out, alloc),
        .chromium => |c| cef.takeFrame(c, out, alloc),
    };
}

/// Waits up to `timeout_ms` for a frame of `w` by `h` device pixels, for
/// a live resize. Only Chromium on macOS waits; the others give false.
pub fn awaitSize(v: View, w: u32, h: u32, timeout_ms: u32) bool {
    return switch (v) {
        .system => false,
        .chromium => |c| cef.awaitSize(c, w, h, timeout_ms),
    };
}

/// The surfaces of the system of a view with `Options.surface`, or null.
pub const Surface = struct { page: *anyopaque, popup: ?*anyopaque, popup_rect: [4]i32 };
pub fn surface(v: View) ?Surface {
    return switch (v) {
        .chromium => |c| if (cef.surface(c)) |x| .{ .page = x.page, .popup = x.popup, .popup_rect = x.popup_rect } else null,
        else => null,
    };
}

/// The part (x, y, w, h) of the frame that the last `takeFrame` changed,
/// or null for all of it. Only Chromium gives the parts that changed.
pub fn lastDirty(v: View) ?[4]u32 {
    return switch (v) {
        .system => null,
        .chromium => |c| cef.lastDirty(c),
    };
}

/// The engine that a value of `-engine` asks for, or null for a bad
/// value.
pub fn wantOf(text: []const u8) ?Want {
    if (text.len == 0 or std.mem.eql(u8, text, "system")) return .system;
    if (std.mem.eql(u8, text, "chromium")) return .chromium;
    if (std.mem.eql(u8, text, "webkit")) return .webkit;
    return null;
}

test "engines: the values of -engine" {
    try std.testing.expectEqual(Want.system, wantOf("").?);
    try std.testing.expectEqual(Want.system, wantOf("system").?);
    try std.testing.expectEqual(Want.chromium, wantOf("chromium").?);
    try std.testing.expectEqual(Want.webkit, wantOf("webkit").?);
    try std.testing.expect(wantOf("blink") == null);
    try std.testing.expectEqual(builtin.os.tag == .linux or builtin.os.tag == .macos or builtin.os.tag == .ios, system_is_webkit);
}
