//! The kinds of native view of `ztk::ios` and the UIKit object of each.
//!
//! A screen is a `UIViewController` whose view has a vertical
//! `UIStackView` along the layout margins, so the system lays out its
//! views and keeps them in the safe area. A navigation stack is a
//! `UINavigationController` with large titles. The controls use the
//! text styles of Dynamic Type and the colors of the system, so they
//! follow the size of text and the dark mode with no script.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const values = @import("values.zig");
const send = @import("msg.zig").send;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

pub const Kind = enum {
    screen,
    navigation,
    label,
    button,
    @"switch",
    textfield,
    stack,

    /// A view controller: it goes on a navigation stack or at the root.
    pub fn isController(k: Kind) bool {
        return k == .screen or k == .navigation;
    }

    /// A control: it has actions.
    pub fn isControl(k: Kind) bool {
        return k == .button or k == .@"switch" or k == .textfield;
    }
};

/// One object of a handle. It keeps one reference to `obj`.
pub const Entry = struct {
    obj: Id,
    kind: Kind,
    /// The stack view of a screen. The view of the screen owns it.
    stack: ?Id = null,
    /// The target of the actions of a control (`target.zig`).
    target: ?Id = null,
};

/// Makes the object of a kind. `root` is the root screen of a
/// navigation stack.
pub fn make(kind: Kind, root: ?Id) Entry {
    var e: Entry = .{ .obj = undefined, .kind = kind };
    switch (kind) {
        .screen => {
            e.obj = objc.new(objc.class("UIViewController").?);
            const view = objc.call(fn (Id, Sel) callconv(.c) Id, e.obj, "view", .{});
            send(view, "setBackgroundColor:", .{values.color("systemBackground").?});
            const stack = objc.new(objc.class("UIStackView").?);
            defer objc.release(stack);
            setStack(stack, true, 16);
            send(view, "addSubview:", .{stack});
            const guide = objc.call(fn (Id, Sel) callconv(.c) Id, view, "layoutMarginsGuide", .{});
            pin(stack, guide, "topAnchor", "constraintEqualToAnchor:");
            pin(stack, guide, "leadingAnchor", "constraintEqualToAnchor:");
            pin(stack, guide, "trailingAnchor", "constraintEqualToAnchor:");
            pin(stack, guide, "bottomAnchor", "constraintLessThanOrEqualToAnchor:");
            e.stack = stack;
        },
        .navigation => {
            const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UINavigationController").?, "alloc", .{});
            e.obj = objc.call(fn (Id, Sel, Id) callconv(.c) Id, alloc, "initWithRootViewController:", .{root.?});
            const bar = objc.call(fn (Id, Sel) callconv(.c) Id, e.obj, "navigationBar", .{});
            send(bar, "setPrefersLargeTitles:", .{true});
        },
        .label => {
            e.obj = objc.new(objc.class("UILabel").?);
            send(e.obj, "setNumberOfLines:", .{@as(isize, 0)});
            values.setFont(e.obj, values.textStyle("body").?);
            send(e.obj, "setTextColor:", .{values.color("label").?});
        },
        .button => {
            const config = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIButtonConfiguration").?, "filledButtonConfiguration", .{});
            const b = objc.call(fn (Class, Sel, Id, ?Id) callconv(.c) Id, objc.class("UIButton").?, "buttonWithConfiguration:primaryAction:", .{ config, null });
            e.obj = objc.call(fn (Id, Sel) callconv(.c) Id, b, "retain", .{});
        },
        .@"switch" => e.obj = objc.new(objc.class("UISwitch").?),
        .textfield => {
            e.obj = objc.new(objc.class("UITextField").?);
            // UITextBorderStyleRoundedRect.
            send(e.obj, "setBorderStyle:", .{@as(isize, 3)});
            values.setFont(e.obj, values.textStyle("body").?);
        },
        .stack => {
            e.obj = objc.new(objc.class("UIStackView").?);
            setStack(e.obj, true, 8);
        },
    }
    return e;
}

/// Frees the object of an entry. A view leaves its superview. A
/// controller stays in its navigation stack until the stack pops it, and
/// the stack keeps a reference of its own.
pub fn free(e: Entry) void {
    if (!e.kind.isController()) send(e.obj, "removeFromSuperview", .{});
    objc.release(e.obj);
}

/// The view that `add` puts a child into: the stack of a screen, or a
/// stack itself. Null for a kind with no views.
pub fn container(e: Entry) ?Id {
    return switch (e.kind) {
        .screen => e.stack.?,
        .stack => e.obj,
        else => null,
    };
}

fn setStack(stack: Id, vertical: bool, spacing: f64) void {
    send(stack, "setTranslatesAutoresizingMaskIntoConstraints:", .{false});
    send(stack, "setAxis:", .{@as(isize, if (vertical) 1 else 0)});
    send(stack, "setSpacing:", .{spacing});
}

/// Activates a constraint between an anchor of a view and the same
/// anchor of a layout guide.
fn pin(view: Id, guide: Id, anchor: [*:0]const u8, relation: [*:0]const u8) void {
    const a = objc.call(fn (Id, Sel) callconv(.c) Id, view, anchor, .{});
    const b = objc.call(fn (Id, Sel) callconv(.c) Id, guide, anchor, .{});
    const c = objc.call(fn (Id, Sel, Id) callconv(.c) Id, a, relation, .{b});
    send(c, "setActive:", .{true});
}
