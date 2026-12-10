//! The tab screen of `ztk::ios`: a `UITabBarController` with a tab bar at
//! the bottom of an iPhone, or a sidebar or a bar at the top of an iPad.
//!
//! `addTab` puts a screen or a navigation stack in the next tab, with a
//! title and a symbol of SF Symbols for its `UITabBarItem`. The delegate
//! of the controller, an object of the run-time class `ZtkTabDelegate`
//! with a `target.Target` as its data, gives a `changed` event at each
//! tap on a tab. A change of `selectedIndex` by the script gives no event,
//! as in UIKit.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const target = @import("target.zig");
const msg = @import("msg.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const fail = msg.fail;

/// Makes a tab bar controller with no tab.
pub fn make() Id {
    return objc.new(objc.class("UITabBarController").?);
}

/// Makes the delegate of a tab bar controller. The controller keeps no
/// reference to its delegate, so the caller keeps the result.
pub fn attach(controller: Id, data: *target.Target) Id {
    const delegate = objc.new(delegateClass());
    objc.setData(delegate, data);
    send(controller, "setDelegate:", .{delegate});
    return delegate;
}

/// `tab HANDLE CHILD TITLE SYMBOL`: puts `child` in the next tab.
pub fn addTab(gpa: std.mem.Allocator, controller: Id, child: Id, title: []const u8, symbol: []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    var image: ?Id = null;
    if (symbol.len > 0) {
        const s = objc.nsString(symbol);
        defer objc.release(s);
        image = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("UIImage").?, "systemImageNamed:", .{s}) orelse
            return fail(gpa, out, "no symbol \"{s}\" of the system", .{symbol});
    }
    const t = objc.nsString(title);
    defer objc.release(t);
    const tabs = objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "viewControllers", .{});
    const n: isize = if (tabs) |a| @intCast(objc.call(fn (Id, Sel) callconv(.c) usize, a, "count", .{})) else 0;
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UITabBarItem").?, "alloc", .{});
    const item = objc.call(fn (Id, Sel, Id, ?Id, isize) callconv(.c) Id, alloc, "initWithTitle:image:tag:", .{ t, image, n });
    defer objc.release(item);
    send(child, "setTabBarItem:", .{item});
    const all = if (tabs) |a|
        objc.call(fn (Id, Sel, Id) callconv(.c) Id, a, "arrayByAddingObject:", .{child})
    else
        objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObject:", .{child});
    objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, controller, "setViewControllers:animated:", .{ all, false });
    return true;
}

/// The number of tabs.
pub fn count(controller: Id) usize {
    const tabs = objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "viewControllers", .{}) orelse return 0;
    return objc.call(fn (Id, Sel) callconv(.c) usize, tabs, "count", .{});
}

fn delegateClass() Class {
    if (objc.class("ZtkTabDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkTabDelegate").?;
    _ = b.protocol("UITabBarControllerDelegate");
    b.method("tabBarController:didSelectViewController:", @ptrCast(&onSelect), "v@:@@");
    return b.finish();
}

fn onSelect(delegate: Id, _: Sel, _: Id, _: Id) callconv(.c) void {
    const t: *target.Target = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    t.sink.f(t.sink.ctx, .{ .native = .{ .handle = t.handle, .kind = .changed } });
}
