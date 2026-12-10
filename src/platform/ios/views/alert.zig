//! The alerts and the action sheets of `ztk::ios`: a `UIAlertController`
//! with a button for each `button` request.
//!
//! Each button is a `UIAlertAction` whose handler is a block of
//! `sys/block.zig` with the handle of the alert and the index of the
//! button. A tap closes the alert, and the block asks the script
//! `button INDEX` (`Platform.nativeQuery`). The blocks live until the
//! alert is freed.
//!
//! `present` shows the alert over the top controller of the window: the
//! Tk view or a native screen. An action sheet on an iPad is a popover,
//! so it points at the middle of the view under it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const block = @import("../../../sys/block.zig");
const msg = @import("msg.zig");
const Views = @import("views.zig").Views;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

/// The data of the block of one button.
const Data = extern struct { alert: *Alert, index: usize };
/// The function of the block. Its first argument is the block.
const Handler = fn (*anyopaque, ?Id) callconv(.c) void;
const ButtonBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(ButtonBlock), .signature = "v@?@" };

/// The state of one alert.
pub const Alert = struct {
    views: *Views,
    handle: u32,
    blocks: std.ArrayListUnmanaged(*ButtonBlock) = .empty,

    pub fn deinit(a: *Alert) void {
        for (a.blocks.items) |b| a.views.gpa.destroy(b);
        a.blocks.deinit(a.views.gpa);
    }
};

/// Makes the controller of an alert. `style` is `alert` or `sheet`.
pub fn make(style: []const u8, title: []const u8, message: []const u8) ?Id {
    // UIAlertControllerStyle: actionSheet 0, alert 1.
    const s: isize = if (eql(style, "alert")) 1 else if (eql(style, "sheet")) 0 else return null;
    const t = if (title.len > 0) objc.nsString(title) else null;
    defer if (t) |x| objc.release(x);
    const m = if (message.len > 0) objc.nsString(message) else null;
    defer if (m) |x| objc.release(x);
    const c = objc.call(fn (Class, Sel, ?Id, ?Id, isize) callconv(.c) Id, objc.class("UIAlertController").?, "alertControllerWithTitle:message:preferredStyle:", .{ t, m, s });
    return objc.call(fn (Id, Sel) callconv(.c) Id, c, "retain", .{});
}

/// `button HANDLE LABEL STYLE`: adds a button. `STYLE` is `default`,
/// `cancel`, or `destructive`.
pub fn addButton(gpa: std.mem.Allocator, a: *Alert, controller: Id, label: []const u8, style: []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    // UIAlertActionStyle: default 0, cancel 1, destructive 2.
    const s: isize = if (eql(style, "default")) 0 else if (eql(style, "cancel")) 1 else if (eql(style, "destructive")) 2 else return fail(gpa, out, "bad button style \"{s}\": must be cancel, default, or destructive", .{style});
    a.blocks.ensureUnusedCapacity(a.views.gpa, 1) catch return fail(gpa, out, "out of memory", .{});
    const b = ButtonBlock.create(a.views.gpa, &onButton, &descriptor, .{ .alert = a, .index = a.blocks.items.len }) catch return fail(gpa, out, "out of memory", .{});
    a.blocks.appendAssumeCapacity(b);
    const t = objc.nsString(label);
    defer objc.release(t);
    const action = objc.call(fn (Class, Sel, Id, isize, *anyopaque) callconv(.c) Id, objc.class("UIAlertAction").?, "actionWithTitle:style:handler:", .{ t, s, b.id() });
    send(controller, "addAction:", .{action});
    return true;
}

/// Shows the alert over the top controller of the window.
pub fn present(window: Id, controller: Id) void {
    var top = objc.call(fn (Id, Sel) callconv(.c) Id, window, "rootViewController", .{});
    // A controller that is closing cannot present: stop under it.
    while (objc.call(fn (Id, Sel) callconv(.c) ?Id, top, "presentedViewController", .{})) |p| {
        if (objc.call(fn (Id, Sel) callconv(.c) bool, p, "isBeingDismissed", .{})) break;
        top = p;
    }
    if (objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "popoverPresentationController", .{})) |pop| {
        const view = objc.call(fn (Id, Sel) callconv(.c) Id, top, "view", .{});
        const bounds = objc.callStruct(CGRect, view, "bounds");
        send(pop, "setSourceView:", .{view});
        send(pop, "setSourceRect:", .{CGRect{ .x = bounds.w / 2, .y = bounds.h / 2 }});
        // No arrow: the sheet is in the middle of the view.
        send(pop, "setPermittedArrowDirections:", .{@as(usize, 0)});
    }
    objc.call(fn (Id, Sel, Id, bool, ?*anyopaque) callconv(.c) void, top, "presentViewController:animated:completion:", .{ controller, true, null });
}

/// Closes the alert, as a tap on a button does, and asks the script about
/// the button `index` (for the method `invoke` and the tests). UIKit runs
/// the handler of a tap after the alert is gone, so `press` closes it
/// with no animation first: the script can then show another alert.
pub fn press(gpa: std.mem.Allocator, a: *Alert, controller: Id, index: usize, out: *std.ArrayListUnmanaged(u8)) bool {
    if (index >= a.blocks.items.len) return fail(gpa, out, "no button {d}", .{index});
    dismiss(controller, false);
    answer(a, index);
    return true;
}

/// Closes the alert if it shows.
pub fn dismiss(controller: Id, animated: bool) void {
    if (objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "presentingViewController", .{}) != null)
        objc.call(fn (Id, Sel, bool, ?*anyopaque) callconv(.c) void, controller, "dismissViewControllerAnimated:completion:", .{ animated, null });
}

const CGRect = extern struct { x: f64 = 0, y: f64 = 0, w: f64 = 0, h: f64 = 0 };

fn answer(a: *Alert, index: usize) void {
    var buf: [24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(a.views.gpa);
    _ = a.views.ask(a.handle, &.{ "button", std.fmt.bufPrint(&buf, "{d}", .{index}) catch "0" }, &out);
}

fn onButton(blk: *anyopaque, _: ?Id) callconv(.c) void {
    const b: *ButtonBlock = @ptrCast(@alignCast(blk));
    answer(b.data.alert, b.data.index);
}
