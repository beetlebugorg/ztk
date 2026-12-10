//! The actions of the native controls of `ztk::ios`.
//!
//! Each control has one target object of the run-time class
//! `ZtkViewTarget`, whose Zig data is a `Target` with the handle of the
//! control. UIKit sends `ztkAction:` or `ztkChanged:` to the target, and
//! the target gives a `native` event with the handle to the backend. The
//! events of each kind:
//!
//!   button     touch up inside     action
//!   switch     value changed       action
//!   datepicker value changed       action
//!   slider     value changed       action
//!              touch up, cancel    changed (the end of a drag)
//!   textfield  did end on exit     action (Return)
//!              editing changed     changed
//!
//! `sendAction` sends the action of a control as a tap does, for the
//! method `invoke` and the tests.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const event = @import("../../../base/event.zig");
const Kind = @import("kinds.zig").Kind;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

// The control events of UIKit (UIControlEvents).
const touch_up_inside: usize = 1 << 6;
const touch_up_outside: usize = 1 << 7;
const touch_cancel: usize = 1 << 8;
const value_changed: usize = 1 << 12;
const editing_changed: usize = 1 << 17;
const editing_did_end_on_exit: usize = 1 << 19;

/// Gives an event to the backend.
pub const Sink = struct {
    f: *const fn (ctx: *anyopaque, e: event.Event) void,
    ctx: *anyopaque,
};

/// The Zig data of a target.
pub const Target = struct { sink: Sink, handle: u32 };

/// Makes the target of a control and adds it to the control. The control
/// keeps no reference to its target, so the caller keeps the result and
/// releases it with `detach`.
pub fn attach(control: Id, kind: Kind, data: *Target) Id {
    const target = objc.new(targetClass());
    objc.setData(target, data);
    switch (kind) {
        .button => add(control, target, "ztkAction:", touch_up_inside),
        .@"switch", .datepicker, .segmented => add(control, target, "ztkAction:", value_changed),
        .slider => {
            add(control, target, "ztkAction:", value_changed);
            add(control, target, "ztkChanged:", touch_up_inside | touch_up_outside | touch_cancel);
        },
        .textfield => {
            add(control, target, "ztkAction:", editing_did_end_on_exit);
            add(control, target, "ztkChanged:", editing_changed);
        },
        else => unreachable,
    }
    return target;
}

/// Removes the target from its control and releases it.
pub fn detach(control: Id, target: Id) void {
    objc.call(fn (Id, Sel, Id, ?Sel, usize) callconv(.c) void, control, "removeTarget:action:forControlEvents:", .{ target, null, std.math.maxInt(usize) });
    objc.release(target);
}

/// Sends the action of a control, as a tap does. A switch changes its
/// state first.
pub fn sendAction(control: Id, kind: Kind) void {
    const ev: usize = switch (kind) {
        .button => touch_up_inside,
        .@"switch", .datepicker, .segmented, .slider => value_changed,
        .textfield => editing_did_end_on_exit,
        else => unreachable,
    };
    if (kind == .@"switch") {
        const on = objc.call(fn (Id, Sel) callconv(.c) bool, control, "isOn", .{});
        objc.call(fn (Id, Sel, bool, bool) callconv(.c) void, control, "setOn:animated:", .{ !on, true });
    }
    objc.call(fn (Id, Sel, usize) callconv(.c) void, control, "sendActionsForControlEvents:", .{ev});
}

fn add(control: Id, target: Id, action: [*:0]const u8, events: usize) void {
    objc.call(fn (Id, Sel, Id, Sel, usize) callconv(.c) void, control, "addTarget:action:forControlEvents:", .{ target, objc.sel(action), events });
}

fn targetClass() Class {
    if (objc.class("ZtkViewTarget")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkViewTarget").?;
    b.method("ztkAction:", @ptrCast(&onAction), "v@:@");
    b.method("ztkChanged:", @ptrCast(&onChanged), "v@:@");
    return b.finish();
}

/// True during a `send` of `invoke`: the action runs, and its event does
/// not go to the core, because `invoke` runs the command itself. UIKit
/// calls the targets inside `sendActionsForControlEvents:`.
pub var quiet: bool = false;

fn fire(target: Id, kind: event.NativeEvent) void {
    if (quiet) return;
    const t: *Target = @ptrCast(@alignCast(objc.getData(target) orelse return));
    t.sink.f(t.sink.ctx, .{ .native = .{ .handle = t.handle, .kind = kind } });
}

fn onAction(target: Id, _: Sel, _: Id) callconv(.c) void {
    fire(target, .action);
}

fn onChanged(target: Id, _: Sel, _: Id) callconv(.c) void {
    fire(target, .changed);
}
