//! The kinds of native view of `ztk::ios` and the UIKit object of each.
//!
//! A screen is a `UIViewController` whose view has a `UIScrollView` with a
//! vertical `UIStackView` along the layout margins, so the system lays
//! out its views and keeps them in the safe area. The scroll view ends at
//! the top of the soft keyboard (`keyboardLayoutGuide`), so a text field
//! stays in view, and a column longer than the screen scrolls. A list
//! screen is in `list.zig`. A navigation stack is a
//! `UINavigationController` with large titles. The controls use the
//! text styles of Dynamic Type and the colors of the system, so they
//! follow the size of text and the dark mode with no script.
//! Copyright (c) 2026 Jeremy Collins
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
    list,
    /// The Tk window of the app as a screen: the view controller of the
    /// Tk view of the backend, which a navigation stack or a tab screen
    /// can hold.
    tkscreen,
    navigation,
    /// A tab screen (`tabs.zig`).
    tabs,
    label,
    /// An image view (`image.zig`).
    image,
    button,
    @"switch",
    /// A segmented control and a picker of one item (`choice.zig`).
    segmented,
    picker,
    /// A slider (`UISlider`): a value from `from` to `to`.
    slider,
    /// A date picker (`UIDatePicker`).
    datepicker,
    textfield,
    /// A text view of many lines (`textinput.zig`).
    textview,
    stack,
    /// An alert or an action sheet (`alert.zig`).
    alert,
    /// The photo picker (`photos.zig`).
    photos,

    /// A view controller: it goes on a navigation stack or at the root.
    pub fn isController(k: Kind) bool {
        return k == .screen or k == .list or k == .tkscreen or k == .navigation or k == .tabs;
    }

    /// A kind that goes on a navigation stack or in a tab.
    pub fn isScreen(k: Kind) bool {
        return k == .screen or k == .list or k == .tkscreen;
    }

    /// A control: it has actions.
    pub fn isControl(k: Kind) bool {
        return k == .button or k == .@"switch" or k == .textfield or k == .datepicker or k == .segmented or k == .picker or k == .slider;
    }
};

/// One object of a handle. It keeps one reference to `obj`.
pub const Entry = struct {
    obj: Id,
    kind: Kind,
    /// The stack view of a screen, or the table view of a list. The view
    /// of the controller owns it.
    stack: ?Id = null,
    /// The object that UIKit calls for the entry: the target of a
    /// control (`target.zig`), the data source of a list (`list.zig`), or
    /// the delegate of a navigation stack (`nav.zig`) or of a tab screen
    /// (`tabs.zig`).
    target: ?Id = null,
    /// The Zig state of a list or a navigation stack.
    data: ?*anyopaque = null,
    /// The target of the row of buttons over the keyboard of a text field
    /// or a text view (`textinput.zig`).
    accessory: ?Id = null,
};

/// Makes the object of a kind. `root` is the root screen of a
/// navigation stack. A list comes from `list.zig`.
pub fn make(kind: Kind, root: ?Id) Entry {
    var e: Entry = .{ .obj = undefined, .kind = kind };
    switch (kind) {
        .screen => {
            e.obj = objc.new(objc.class("UIViewController").?);
            const view = objc.call(fn (Id, Sel) callconv(.c) Id, e.obj, "view", .{});
            send(view, "setBackgroundColor:", .{values.color("systemBackground").?});
            const scroll = objc.new(objc.class("UIScrollView").?);
            defer objc.release(scroll);
            send(scroll, "setTranslatesAutoresizingMaskIntoConstraints:", .{false});
            send(scroll, "setAlwaysBounceVertical:", .{true});
            // UIScrollViewKeyboardDismissModeInteractive.
            send(scroll, "setKeyboardDismissMode:", .{@as(isize, 2)});
            send(view, "addSubview:", .{scroll});
            pin(scroll, view, "topAnchor", 0);
            pin(scroll, view, "leadingAnchor", 0);
            pin(scroll, view, "trailingAnchor", 0);
            const keyboard = objc.call(fn (Id, Sel) callconv(.c) Id, view, "keyboardLayoutGuide", .{});
            pin(scroll, keyboard, "bottomAnchor:topAnchor", 0);
            const stack = objc.new(objc.class("UIStackView").?);
            defer objc.release(stack);
            setStack(stack, true, 16);
            send(scroll, "addSubview:", .{stack});
            const content = objc.call(fn (Id, Sel) callconv(.c) Id, scroll, "contentLayoutGuide", .{});
            const frame = objc.call(fn (Id, Sel) callconv(.c) Id, scroll, "frameLayoutGuide", .{});
            const margins = objc.call(fn (Id, Sel) callconv(.c) Id, view, "layoutMarginsGuide", .{});
            pin(stack, content, "topAnchor", 8);
            pin(stack, content, "bottomAnchor", -20);
            pin(stack, margins, "leadingAnchor", 0);
            pin(stack, margins, "trailingAnchor", 0);
            // The content has the width of the scroll view: no scroll across.
            pin(content, frame, "widthAnchor", 0);
            e.stack = stack;
        },
        .list, .alert, .photos, .tabs, .textview, .tkscreen => unreachable,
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
        .image => e.obj = @import("image.zig").make(),
        .segmented => e.obj = @import("choice.zig").makeSegmented(),
        .picker => e.obj = @import("choice.zig").makePicker(),
        .slider => e.obj = objc.new(objc.class("UISlider").?),
        .datepicker => {
            e.obj = objc.new(objc.class("UIDatePicker").?);
            // UIDatePickerModeDate and UIDatePickerStyleCompact.
            send(e.obj, "setDatePickerMode:", .{@as(isize, 1)});
            send(e.obj, "setPreferredDatePickerStyle:", .{@as(isize, 2)});
        },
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

/// Activates a constraint between an anchor of `view` and an anchor of
/// `other` (a view or a layout guide), with a constant in points. The
/// anchor `a:b` pins anchor a of the view to anchor b of the other.
fn pin(view: Id, other: Id, anchor: []const u8, constant: f64) void {
    var buf_a: [32]u8 = undefined;
    var buf_b: [32]u8 = undefined;
    const colon = std.mem.indexOfScalar(u8, anchor, ':');
    const name_a = std.mem.printSentinel(&buf_a, "{s}", .{if (colon) |c| anchor[0..c] else anchor}, 0) catch unreachable;
    const name_b = std.mem.printSentinel(&buf_b, "{s}", .{if (colon) |c| anchor[c + 1 ..] else anchor}, 0) catch unreachable;
    const a = objc.call(fn (Id, Sel) callconv(.c) Id, view, name_a, .{});
    const b = objc.call(fn (Id, Sel) callconv(.c) Id, other, name_b, .{});
    const c = objc.call(fn (Id, Sel, Id, f64) callconv(.c) Id, a, "constraintEqualToAnchor:constant:", .{ b, constant });
    send(c, "setActive:", .{true});
}
