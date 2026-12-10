//! The time zones of `clock`: the TZif data of a zone name and of the zone
//! of the system, which ztcl reads through `clock_host` (`clock.Host`).
//!
//! On macOS and iOS with the backend of AppKit or UIKit, `NSTimeZone`
//! gives both: its `data` is the TZif data of the zone, so no file path
//! of the system is needed, and an app in the sandbox of iOS gets the
//! zone that the Settings app picked. On the other systems, and in a
//! macOS build with the headless backend alone, a name is a file of `/usr/share/zoneinfo`, and the zone
//! of the system is `/etc/localtime`. Windows has neither, so its local
//! zone is UTC.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const objc = @import("objc.zig");

const build_options = @import("build_options");

/// NSTimeZone needs the runtime of Objective-C, which only the AppKit and
/// the UIKit backends link: a macOS build with the headless backend alone
/// reads the files of the system, as Linux does.
const apple = (builtin.os.tag == .macos or builtin.os.tag == .ios) and (build_options.appkit or build_options.uikit);

/// The TZif data of a zone name, or null. ztcl checks the name.
pub fn named(io: std.Io, name: []const u8, a: std.mem.Allocator) ?[]const u8 {
    const path = std.fmt.allocPrint(a, "/usr/share/zoneinfo/{s}", .{name}) catch return null;
    defer a.free(path);
    if (std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(1 << 20))) |b| return b else |_| {}
    if (comptime apple) {
        const s = objc.nsString(name);
        defer objc.release(s);
        const zone = objc.call(fn (objc.Class, objc.Sel, objc.Id) callconv(.c) ?objc.Id, objc.class("NSTimeZone").?, "timeZoneWithName:", .{s}) orelse return null;
        return dataOf(zone, a);
    }
    return null;
}

/// The TZif data of the zone of the system, or null.
pub fn system(io: std.Io, a: std.mem.Allocator) ?[]const u8 {
    if (comptime apple) {
        const zone = objc.call(fn (objc.Class, objc.Sel) callconv(.c) objc.Id, objc.class("NSTimeZone").?, "systemTimeZone", .{});
        return dataOf(zone, a);
    }
    if (builtin.os.tag == .windows) return null;
    return std.Io.Dir.cwd().readFileAlloc(io, "/etc/localtime", a, .limited(1 << 20)) catch null;
}

/// A copy of the TZif data of an NSTimeZone.
fn dataOf(zone: objc.Id, a: std.mem.Allocator) ?[]const u8 {
    const data = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, zone, "data", .{}) orelse return null;
    const n = objc.call(fn (objc.Id, objc.Sel) callconv(.c) usize, data, "length", .{});
    const p = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?[*]const u8, data, "bytes", .{}) orelse return null;
    return a.dupe(u8, p[0..n]) catch null;
}
