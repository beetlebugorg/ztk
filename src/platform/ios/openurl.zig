//! `ztcl::open` on iOS: the host of the capability `launch` of ztcl
//! (`Interp.hosts.launch`).
//!
//! ztcl checks the target first: a URL with the scheme `http`, `https`,
//! or `mailto` and no control character, or the full path of a file of
//! the root folder. iOS opens a URL with `openURL:options:completionHandler:`
//! of `UIApplication`: Safari or the app of the link, or Mail. iOS has no
//! default app for a file, so a file gives false, and `ztcl::open` its
//! error.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

/// Opens the URL `target`. False for a file, or a URL that iOS refuses.
pub fn open(_: ?*anyopaque, target: []const u8) bool {
    if (target.len == 0 or target[0] == '/') return false;
    const pool = objc.Pool.push();
    defer pool.pop();
    const s = objc.nsString(target);
    defer objc.release(s);
    const url = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("NSURL").?, "URLWithString:", .{s}) orelse return false;
    const app = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIApplication").?, "sharedApplication", .{});
    if (!objc.call(fn (Id, Sel, Id) callconv(.c) bool, app, "canOpenURL:", .{url})) return false;
    const opts = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSDictionary").?, "dictionary", .{});
    objc.call(fn (Id, Sel, Id, Id, ?*anyopaque) callconv(.c) void, app, "openURL:options:completionHandler:", .{ url, opts, null });
    return true;
}
