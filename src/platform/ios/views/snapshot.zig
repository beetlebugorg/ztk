//! The picture of the window with its native views: the request
//! `snapshot` of `ztk::ios::_view`, which `ztk::snapshot .` sends when a
//! native screen shows (src/snapshot.zig).
//!
//! UIKit draws the views of `ztk::ios`, so the CPU renderer of ztk does
//! not have them. When the root controller of the window is not the Tk
//! controller, the request draws the window with
//! `drawViewHierarchyInRect:afterScreenUpdates:YES` in a
//! `UIGraphicsImageRenderer` at the scale of the screen, and gives the PNG
//! as base64 text: the size is the window in device pixels. When the Tk
//! view is the root, it gives an empty result, and `ztk::snapshot` draws
//! the scene as before.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const block = @import("../../../sys/block.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// The data of the block that draws the window.
const DrawData = extern struct { window: Id, rect: CGRect };
const DrawHandler = fn (*anyopaque, Id) callconv(.c) void;
const DrawBlock = block.Block(DrawData, DrawHandler);
const draw_descriptor: block.Descriptor = .{ .size = @sizeOf(DrawBlock), .signature = "v@?@" };

/// Writes the PNG of `window` as base64 to `out`, or nothing when the Tk
/// controller is the root of the window. False with a message in `out`
/// when UIKit gives no picture.
pub fn take(gpa: std.mem.Allocator, window: Id, tk_controller: Id, out: *std.ArrayListUnmanaged(u8)) error{OutOfMemory}!bool {
    const root = objc.call(fn (Id, Sel) callconv(.c) ?Id, window, "rootViewController", .{});
    if (root == null or root.? == tk_controller) return true;
    const bounds = objc.callStruct(CGRect, window, "bounds");
    if (!(bounds.w > 0 and bounds.h > 0)) {
        try out.appendSlice(gpa, "the window has no size");
        return false;
    }
    // The default format has the scale of the screen of the device.
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIGraphicsImageRenderer").?, "alloc", .{});
    const renderer = objc.call(fn (Id, Sel, CGRect) callconv(.c) Id, alloc, "initWithBounds:", .{bounds});
    defer objc.release(renderer);
    // The renderer runs the block before it returns, so the block lives on
    // the stack of this call.
    var blk = DrawBlock.make(&onDraw, &draw_descriptor, .{ .window = window, .rect = bounds });
    const data = objc.call(fn (Id, Sel, *anyopaque) callconv(.c) ?Id, renderer, "PNGDataWithActions:", .{blk.id()}) orelse {
        try out.appendSlice(gpa, "UIKit gave no picture of the window");
        return false;
    };
    const len = objc.call(fn (Id, Sel) callconv(.c) usize, data, "length", .{});
    const bytes: [*]const u8 = @ptrCast(objc.call(fn (Id, Sel) callconv(.c) *const anyopaque, data, "bytes", .{}));
    const enc = std.base64.standard.Encoder;
    const start = out.items.len;
    try out.resize(gpa, start + enc.calcSize(len));
    _ = enc.encode(out.items[start..], bytes[0..len]);
    return true;
}

fn onDraw(blk: *anyopaque, _: Id) callconv(.c) void {
    const b: *DrawBlock = @ptrCast(@alignCast(blk));
    // afterScreenUpdates:YES draws the views with the changes of this
    // turn of the run loop, such as the rows of a list just reloaded.
    _ = objc.call(fn (Id, Sel, CGRect, bool) callconv(.c) bool, b.data.window, "drawViewHierarchyInRect:afterScreenUpdates:", .{ b.data.rect, true });
}
