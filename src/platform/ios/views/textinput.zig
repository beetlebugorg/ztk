//! Text input of `ztk::ios`: the text view, the row of buttons over the
//! soft keyboard, and the focus.
//!
//! A text view is a `UITextView` with no scrolling of its own: it grows
//! with its text in the column of its screen, which scrolls. It is no
//! control, so its delegate, an object of the run-time class
//! `ZtkTextViewDelegate` with a `target.Target`, gives a `changed` event
//! at each change of the text by the user.
//!
//! The row of buttons is the `inputAccessoryView` of a text field or a
//! text view: a `UIToolbar` with a `UIBarButtonItem` for each label, and
//! a flexible space before the last one, so a button such as Done is at
//! the right edge. Each item has its index as its tag. A tap reaches an
//! object of the run-time class `ZtkAccessoryTarget`, which asks the
//! script `accessory INDEX` (`Platform.nativeQuery`) at once.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const target = @import("target.zig");
const values = @import("values.zig");
const msg = @import("msg.zig");
const Views = @import("views.zig").Views;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;

/// The data of the target of a row of buttons.
pub const Accessory = struct { views: *Views, handle: u32 };

/// Makes a text view.
pub fn makeTextView() Id {
    const v = objc.new(objc.class("UITextView").?);
    send(v, "setScrollEnabled:", .{false});
    values.setFont(v, values.textStyle("body").?);
    send(v, "setBackgroundColor:", .{values.color("secondarySystemBackground").?});
    const layer = objc.call(fn (Id, Sel) callconv(.c) Id, v, "layer", .{});
    send(layer, "setCornerRadius:", .{@as(f64, 8)});
    send(v, "setTextContainerInset:", .{Insets{ .top = 8, .left = 4, .bottom = 8, .right = 4 }});
    return v;
}

const Insets = extern struct { top: f64, left: f64, bottom: f64, right: f64 };

/// Makes the delegate of a text view. The text view keeps no reference to
/// its delegate, so the caller keeps the result.
pub fn attachDelegate(view: Id, data: *target.Target) Id {
    const delegate = objc.new(delegateClass());
    objc.setData(delegate, data);
    send(view, "setDelegate:", .{delegate});
    return delegate;
}

/// Gives a text field or a text view a row of buttons over the keyboard,
/// one for each line of `labels`, or no row for an empty text. The
/// result is the target of the buttons, which the caller keeps, or null.
pub fn setAccessory(view: Id, labels: []const u8, data: *Accessory) ?Id {
    if (labels.len == 0) {
        send(view, "setInputAccessoryView:", .{@as(?Id, null)});
        send(view, "reloadInputViews", .{});
        return null;
    }
    const tgt = objc.new(accessoryClass());
    objc.setData(tgt, data);
    var items: [16]Id = undefined;
    var n: usize = 0;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, labels, '\n');
    while (it.next()) |_| count += 1;
    it = std.mem.splitScalar(u8, labels, '\n');
    var index: isize = 0;
    while (it.next()) |label| : (index += 1) {
        if (n + 2 > items.len) break;
        if (count > 1 and index == count - 1) {
            // UIBarButtonSystemItemFlexibleSpace.
            const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIBarButtonItem").?, "alloc", .{});
            items[n] = objc.call(fn (Id, Sel, isize, ?Id, ?Sel) callconv(.c) Id, alloc, "initWithBarButtonSystemItem:target:action:", .{ 5, null, null });
            n += 1;
        }
        const title = objc.nsString(label);
        defer objc.release(title);
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIBarButtonItem").?, "alloc", .{});
        // UIBarButtonItemStylePlain.
        const item = objc.call(fn (Id, Sel, Id, isize, Id, Sel) callconv(.c) Id, alloc, "initWithTitle:style:target:action:", .{ title, 0, tgt, objc.sel("ztkItem:") });
        send(item, "setTag:", .{index});
        items[n] = item;
        n += 1;
    }
    const bar = objc.new(objc.class("UIToolbar").?);
    defer objc.release(bar);
    const array = objc.call(fn (Class, Sel, [*]const Id, usize) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObjects:count:", .{ &items, n });
    send(bar, "setItems:", .{array});
    for (items[0..n]) |item| objc.release(item);
    send(bar, "sizeToFit", .{});
    send(view, "setInputAccessoryView:", .{bar});
    send(view, "reloadInputViews", .{});
    return tgt;
}

/// Gives the keyboard focus to a text field or a text view, or takes it.
pub fn focus(view: Id, on: bool) void {
    _ = objc.call(fn (Id, Sel) callconv(.c) bool, view, if (on) "becomeFirstResponder" else "resignFirstResponder", .{});
}

/// Asks the script about a tap on the button `index` of a row.
pub fn tapped(data: *Accessory, index: isize) void {
    var buf: [24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{ "accessory", std.fmt.bufPrint(&buf, "{d}", .{index}) catch "0" }, &out);
}

fn delegateClass() Class {
    if (objc.class("ZtkTextViewDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkTextViewDelegate").?;
    _ = b.protocol("UITextViewDelegate");
    b.method("textViewDidChange:", @ptrCast(&onChange), "v@:@");
    return b.finish();
}

fn onChange(delegate: Id, _: Sel, _: Id) callconv(.c) void {
    const t: *target.Target = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    t.sink.f(t.sink.ctx, .{ .native = .{ .handle = t.handle, .kind = .changed } });
}

fn accessoryClass() Class {
    if (objc.class("ZtkAccessoryTarget")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkAccessoryTarget").?;
    b.method("ztkItem:", @ptrCast(&onItem), "v@:@");
    return b.finish();
}

fn onItem(tgt: Id, _: Sel, item: Id) callconv(.c) void {
    const data: *Accessory = @ptrCast(@alignCast(objc.getData(tgt) orelse return));
    tapped(data, objc.call(fn (Id, Sel) callconv(.c) isize, item, "tag", .{}));
}
