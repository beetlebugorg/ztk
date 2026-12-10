//! The screens that leave a navigation stack of `ztk::ios`.
//!
//! The back button, a swipe from the edge, and a pop all take a screen
//! off a `UINavigationController`, and only the first two come from the
//! user. The delegate of each navigation stack, an object of the
//! run-time class `ZtkNavDelegate`, hears each
//! `navigationController:didShowViewController:animated:`. It compares
//! the screens that the script pushed with the controllers of the stack,
//! and gives a `closed` event for each pushed screen that is gone. A
//! swipe that the user cancels shows the same screen again, so it gives
//! no event.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const msg = @import("msg.zig");
const Views = @import("views.zig").Views;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

/// The state of one navigation stack.
pub const Nav = struct {
    views: *Views,
    /// The handles of the screens of `push`, in their order.
    pushed: std.ArrayListUnmanaged(u32) = .empty,

    pub fn deinit(n: *Nav) void {
        n.pushed.deinit(n.views.gpa);
    }
};

/// Makes the delegate of a navigation controller. The controller keeps
/// no reference to its delegate, so the caller keeps the result.
pub fn attach(controller: Id, data: *Nav) Id {
    const delegate = objc.new(delegateClass());
    objc.setData(delegate, data);
    msg.send(controller, "setDelegate:", .{delegate});
    return delegate;
}

/// Notes a pushed screen.
pub fn pushed(n: *Nav, handle: u32) void {
    for (n.pushed.items) |h| if (h == handle) return;
    n.pushed.append(n.views.gpa, handle) catch {};
}

fn delegateClass() Class {
    if (objc.class("ZtkNavDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkNavDelegate").?;
    _ = b.protocol("UINavigationControllerDelegate");
    b.method("navigationController:didShowViewController:animated:", @ptrCast(&onDidShow), "v@:@@B");
    return b.finish();
}

fn onDidShow(delegate: Id, _: Sel, controller: Id, _: Id, _: bool) callconv(.c) void {
    const n: *Nav = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    const stack = objc.call(fn (Id, Sel) callconv(.c) Id, controller, "viewControllers", .{});
    const count = objc.call(fn (Id, Sel) callconv(.c) usize, stack, "count", .{});
    var i: usize = 0;
    while (i < n.pushed.items.len) {
        const h = n.pushed.items[i];
        const obj = n.views.objectOf(h) orelse {
            _ = n.pushed.orderedRemove(i);
            continue;
        };
        var found = false;
        var j: usize = 0;
        while (j < count) : (j += 1) {
            const c = objc.call(fn (Id, Sel, usize) callconv(.c) Id, stack, "objectAtIndex:", .{j});
            if (c == obj) {
                found = true;
                break;
            }
        }
        if (found) {
            i += 1;
            continue;
        }
        _ = n.pushed.orderedRemove(i);
        n.views.sink.f(n.views.sink.ctx, .{ .native = .{ .handle = h, .kind = .closed } });
    }
}
