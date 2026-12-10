//! The share sheet of macOS for `ztk::share::sheet` (ztk#903): an
//! `NSSharingServicePicker`, the menu of the services of the system
//! (Mail, Messages, AirDrop, Notes, and the extensions of other apps),
//! next to the box of the widget.
//!
//! The picker shows a menu, so the view needs a box: the box of the
//! widget in the flipped view, with the menu under it. The delegate of
//! this file hears the choice (`sharingServicePicker:
//! didChooseSharingService:`): a service, or nil when the user closes
//! the menu. The service then runs on its own, as its window, and the
//! picker gives no word of its end, so `done` means the pick. The name
//! of a service is its title, such as "Mail".
//!
//! One picker is open at a time, as the core allows one sheet. The
//! picker and its delegate live until the choice.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
const items_of = @import("../apple/share.zig").array;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const NSPoint = extern struct { x: f64, y: f64 };
const NSSize = extern struct { w: f64, h: f64 };
const NSRect = extern struct { origin: NSPoint, size: NSSize };

/// The end of the sheet: the title of the service, or null.
pub const OnEnd = *const fn (data: *anyopaque, service: ?[]const u8) void;

const Open = struct {
    picker: Id,
    delegate: Id,
    data: *anyopaque,
    on_end: OnEnd,
};

var open: ?Open = null;

/// Shows the picker next to `anchor` in `view`. False when a picker is
/// open.
pub fn show(view: Id, anchor: geom.Rect, items: plat.ShareItems, data: *anyopaque, on_end: OnEnd) bool {
    if (open != null) return false;
    const pool = objc.Pool.push();
    defer pool.pop();
    const picker = objc.call(fn (Id, Sel, Id) callconv(.c) Id, objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSSharingServicePicker").?, "alloc", .{}), "initWithItems:", .{items_of(items)});
    const delegate = objc.new(delegateClass());
    objc.send(picker, "setDelegate:", .{delegate});
    open = .{ .picker = picker, .delegate = delegate, .data = data, .on_end = on_end };
    const rect: NSRect = .{
        .origin = .{ .x = @floatFromInt(anchor.x), .y = @floatFromInt(anchor.y) },
        .size = .{ .w = @floatFromInt(@max(anchor.w, 1)), .h = @floatFromInt(@max(anchor.h, 1)) },
    };
    // NSMaxYEdge: the bottom of the box in the flipped view.
    objc.call(fn (Id, Sel, NSRect, Id, usize) callconv(.c) void, picker, "showRelativeToRect:ofView:preferredEdge:", .{ rect, view, 3 });
    return true;
}

fn onChoose(_: Id, _: Sel, _: Id, service: ?Id) callconv(.c) void {
    const o = open orelse return;
    open = null;
    const title: ?[]const u8 = if (service) |s|
        objc.utf8(objc.call(fn (Id, Sel) callconv(.c) Id, s, "title", .{}))
    else
        null;
    o.on_end(o.data, title);
    objc.send(o.picker, "setDelegate:", .{@as(?Id, null)});
    objc.call(fn (Id, Sel) callconv(.c) void, o.picker, "autorelease", .{});
    objc.call(fn (Id, Sel) callconv(.c) void, o.delegate, "autorelease", .{});
}

fn delegateClass() Class {
    if (objc.class("ZtkSharePicker")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkSharePicker").?;
    _ = b.protocol("NSSharingServicePickerDelegate");
    b.method("sharingServicePicker:didChooseSharingService:", @ptrCast(&onChoose), "v@:@@");
    return b.finish();
}
