//! The share sheet of iOS for `ztk::share::sheet` (ztk#903): a
//! `UIActivityViewController` with the items of `apple/share.zig`, over
//! the top controller of the window.
//!
//! On an iPad the sheet is a popover, which needs a source: the box of
//! the widget in the view of the window. On an iPhone it is a sheet from
//! the bottom, and the box has no use.
//!
//! The completion handler of the controller (a block of
//! `sys/block.zig`) gets the type of the activity, such as
//! `com.apple.UIKit.activity.Mail`, and whether the activity completed.
//! A completed activity is `done` with its type, and any other end is
//! `cancelled`. One sheet is open at a time, so the block is one global
//! value.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const block = @import("../../sys/block.zig");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
const items_of = @import("../apple/share.zig").array;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const CGRect = extern struct { x: f64 = 0, y: f64 = 0, w: f64 = 0, h: f64 = 0 };

/// The end of the sheet: the type of the activity, or null.
pub const OnEnd = *const fn (data: *anyopaque, service: ?[]const u8) void;

const Data = extern struct { unused: usize = 0 };
const Handler = fn (blk: *anyopaque, kind: ?Id, completed: bool, returned: ?Id, err: ?Id) callconv(.c) void;
const EndBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(EndBlock), .signature = "v@?@B@@" };

var end_block: EndBlock = EndBlock.make(&onEnd, &descriptor, .{});
/// The receiver of the open sheet.
var pending: ?struct { data: *anyopaque, on_end: OnEnd } = null;

/// Shows the sheet over the top controller of `window`, next to `anchor`.
pub fn show(window: Id, anchor: geom.Rect, items: plat.ShareItems, data: *anyopaque, on_end: OnEnd) bool {
    if (pending != null) return false;
    const pool = objc.Pool.push();
    defer pool.pop();
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIActivityViewController").?, "alloc", .{});
    const controller = objc.call(fn (Id, Sel, Id, ?Id) callconv(.c) Id, alloc, "initWithActivityItems:applicationActivities:", .{ items_of(items), null });
    defer objc.release(controller);
    pending = .{ .data = data, .on_end = on_end };
    objc.send(controller, "setCompletionWithItemsHandler:", .{end_block.id()});
    var top = objc.call(fn (Id, Sel) callconv(.c) Id, window, "rootViewController", .{});
    while (objc.call(fn (Id, Sel) callconv(.c) ?Id, top, "presentedViewController", .{})) |p| {
        if (objc.call(fn (Id, Sel) callconv(.c) bool, p, "isBeingDismissed", .{})) break;
        top = p;
    }
    if (objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "popoverPresentationController", .{})) |pop| {
        const view = objc.call(fn (Id, Sel) callconv(.c) Id, top, "view", .{});
        objc.send(pop, "setSourceView:", .{view});
        objc.send(pop, "setSourceRect:", .{CGRect{
            .x = @floatFromInt(anchor.x),
            .y = @floatFromInt(anchor.y),
            .w = @floatFromInt(@max(anchor.w, 1)),
            .h = @floatFromInt(@max(anchor.h, 1)),
        }});
    }
    objc.call(fn (Id, Sel, Id, bool, ?*anyopaque) callconv(.c) void, top, "presentViewController:animated:completion:", .{ controller, true, null });
    return true;
}

fn onEnd(_: *anyopaque, kind: ?Id, completed: bool, _: ?Id, _: ?Id) callconv(.c) void {
    const p = pending orelse return;
    pending = null;
    const service: ?[]const u8 = if (completed) (if (kind) |k| objc.utf8(k) else "") else null;
    p.on_end(p.data, service);
}
