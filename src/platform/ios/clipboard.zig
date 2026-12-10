//! The clipboard of Tk on iOS: the general pasteboard of UIKit
//! (`UIPasteboard`).
//!
//! The core gives the text of the type `STRING` at each change of its
//! store (`clipboard.zig`), and `set` puts it on the pasteboard. `get`
//! gives the text of the pasteboard only when another app put it there
//! after the last `set`: the `changeCount` of the pasteboard tells, and it
//! needs no read of the text. So an app that reads its own text shows no
//! prompt of iOS. A read of the text of another app shows the prompt
//! "Allow Paste" of iOS, as in each app that reads the pasteboard in code.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

/// The `changeCount` of the pasteboard after the last `set`, or null
/// before the first one.
var last_count: ?isize = null;

fn general() ?Id {
    const cls = objc.class("UIPasteboard") orelse return null;
    return objc.call(fn (Class, Sel) callconv(.c) ?Id, cls, "generalPasteboard", .{});
}

/// Puts the text `data` on the pasteboard. Only the type `STRING` goes to
/// the system.
pub fn set(typ: []const u8, data: []const u8) void {
    if (!std.mem.eql(u8, typ, "STRING")) return;
    const pool = objc.Pool.push();
    defer pool.pop();
    const pb = general() orelse return;
    const s = objc.nsString(data);
    defer objc.release(s);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, pb, "setString:", .{s});
    last_count = objc.call(fn (Id, Sel) callconv(.c) isize, pb, "changeCount", .{});
}

/// The text of the pasteboard when another app put it there last, in
/// memory of `gpa`, or null.
pub fn get(gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
    if (!std.mem.eql(u8, typ, "STRING")) return null;
    const pool = objc.Pool.push();
    defer pool.pop();
    const pb = general() orelse return null;
    const count = objc.call(fn (Id, Sel) callconv(.c) isize, pb, "changeCount", .{});
    if (last_count) |c| if (c == count) return null;
    if (!objc.call(fn (Id, Sel) callconv(.c) bool, pb, "hasStrings", .{})) return null;
    const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, pb, "string", .{}) orelse return null;
    return gpa.dupe(u8, objc.utf8(s)) catch null;
}
