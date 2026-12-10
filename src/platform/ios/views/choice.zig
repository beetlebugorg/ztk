//! The choice of one item from a list for `ztk::ios` (ztk#916): a
//! segmented control and a picker.
//!
//! `segmented` is a `UISegmentedControl`. Its target (`target.zig`) gets
//! the value-changed event, and `selected` is `selectedSegmentIndex`, -1
//! for no segment.
//!
//! `picker` is a pop-up button: a `UIButton` with a `UIMenu` of one
//! `UIAction` for each item, `showsMenuAsPrimaryAction` and
//! `changesSelectionAsPrimaryAction`, as a picker of a form of iOS shows.
//! The button shows the title of the selected item. The actions share
//! one heap block (`sys/block.zig`) with the target of the picker. The
//! block finds the index of its action in the menu and gives the event
//! `action`. The selected item is the action with the state on.
//!
//! The items come as one word with an item on each line, as the Tcl
//! classes join `-items`. A new list keeps the selected index when it is
//! still an index of the list, and otherwise selects the first item.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const block = @import("../../../sys/block.zig");
const msg = @import("msg.zig");
const target = @import("target.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;
const Out = std.ArrayListUnmanaged(u8);

/// The data of the block of a picker: its target and its button.
const Data = extern struct { target: *target.Target, button: Id, stopped: bool = false };
const Handler = fn (*anyopaque, ?Id) callconv(.c) void;
pub const PickBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(PickBlock), .signature = "v@?@" };

/// UIMenuElementStateOff 0, On 1.
const state_on: isize = 1;

/// A new segmented control with no segment.
pub fn makeSegmented() Id {
    return objc.new(objc.class("UISegmentedControl").?);
}

/// A new pop-up button with no item. The caller keeps the reference.
pub fn makePicker() Id {
    // UIButtonTypeSystem.
    const b = objc.call(fn (Class, Sel, isize) callconv(.c) Id, objc.class("UIButton").?, "buttonWithType:", .{1});
    send(b, "setShowsMenuAsPrimaryAction:", .{true});
    send(b, "setChangesSelectionAsPrimaryAction:", .{true});
    // UIControlContentHorizontalAlignmentLeading.
    send(b, "setContentHorizontalAlignment:", .{@as(isize, 4)});
    return objc.call(fn (Id, Sel) callconv(.c) Id, b, "retain", .{});
}

/// Makes the block of a picker: a heap block, because the actions of the
/// menu hold it until the autorelease pool frees the button.
pub fn attachPicker(button: Id, t: *target.Target) !*PickBlock {
    return PickBlock.createHeap(&onPick, &descriptor, .{ .target = t, .button = button });
}

/// Gives up the block of a picker whose button is gone. Its menu may
/// still call it before the pool frees the button, so it stops there.
pub fn freePicker(b: *PickBlock) void {
    b.data.stopped = true;
    b.release();
}

/// Sends the event of the picker, as a choice in its menu does.
pub fn sendPick(b: *PickBlock) void {
    fire(b.data.target);
}

fn onPick(self: *anyopaque, _: ?Id) callconv(.c) void {
    const b: *PickBlock = @ptrCast(@alignCast(self));
    if (b.data.stopped) return;
    fire(b.data.target);
}

fn fire(t: *target.Target) void {
    if (target.quiet) return;
    t.sink.f(t.sink.ctx, .{ .native = .{ .handle = t.handle, .kind = .action } });
}

/// Sets `items` or `selected` of a segmented control. Null for another
/// property.
pub fn setSegmented(gpa: std.mem.Allocator, o: Id, prop: []const u8, value: []const u8, out: *Out) ?bool {
    if (eql(prop, "items")) {
        const old = objc.call(fn (Id, Sel) callconv(.c) isize, o, "selectedSegmentIndex", .{});
        send(o, "removeAllSegments", .{});
        var n: usize = 0;
        var it = std.mem.splitScalar(u8, value, '\n');
        if (value.len > 0) while (it.next()) |item| : (n += 1) {
            const s = objc.tempString(item);
            objc.call(fn (Id, Sel, Id, usize, bool) callconv(.c) void, o, "insertSegmentWithTitle:atIndex:animated:", .{ s, n, false });
        };
        const keep: isize = if (old >= 0 and old < n) old else if (n > 0) 0 else -1;
        send(o, "setSelectedSegmentIndex:", .{keep});
        return true;
    }
    if (eql(prop, "selected")) {
        const n: isize = @intCast(objc.call(fn (Id, Sel) callconv(.c) usize, o, "numberOfSegments", .{}));
        const i = parseIndex(value) orelse return badSelected(gpa, out, value, n, true);
        if (i == 0 and n == 0) return true;
        if (i < -1 or i >= n) return badSelected(gpa, out, value, n, true);
        send(o, "setSelectedSegmentIndex:", .{i});
        return true;
    }
    return null;
}

/// Sets `items` or `selected` of a picker. Null for another property.
pub fn setPicker(gpa: std.mem.Allocator, b: *PickBlock, prop: []const u8, value: []const u8, out: *Out) ?bool {
    const o = b.data.button;
    if (eql(prop, "items")) {
        const old = pickerSelected(o);
        const arr = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
        var it = std.mem.splitScalar(u8, value, '\n');
        if (value.len > 0) while (it.next()) |item| {
            const a = objc.call(fn (Class, Sel, Id, ?Id, ?Id, *anyopaque) callconv(.c) Id, objc.class("UIAction").?, "actionWithTitle:image:identifier:handler:", .{ objc.tempString(item), null, null, b.id() });
            send(arr, "addObject:", .{a});
        };
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, arr, "count", .{});
        const keep: isize = if (old >= 0 and old < n) old else 0;
        if (n > 0) {
            const a = objc.call(fn (Id, Sel, usize) callconv(.c) Id, arr, "objectAtIndex:", .{@as(usize, @intCast(keep))});
            send(a, "setState:", .{state_on});
        }
        const menu = objc.call(fn (Class, Sel, Id, Id) callconv(.c) Id, objc.class("UIMenu").?, "menuWithTitle:children:", .{ objc.tempString(""), arr });
        send(o, "setMenu:", .{menu});
        return true;
    }
    if (eql(prop, "selected")) {
        const kids = children(o);
        const n: isize = @intCast(if (kids) |k| count(k) else 0);
        const i = parseIndex(value) orelse return badSelected(gpa, out, value, n, false);
        if (n == 0 and i == 0) return true;
        if (i < 0 or i >= n) return badSelected(gpa, out, value, n, false);
        var k: usize = 0;
        while (k < n) : (k += 1) {
            const a = objc.call(fn (Id, Sel, usize) callconv(.c) Id, kids.?, "objectAtIndex:", .{k});
            send(a, "setState:", .{@as(isize, if (k == i) state_on else 0)});
        }
        // The button shows the title of the selected action again.
        const menu = objc.call(fn (Id, Sel) callconv(.c) Id, o, "menu", .{});
        const copy = objc.call(fn (Id, Sel, Id) callconv(.c) Id, menu, "menuByReplacingChildren:", .{kids.?});
        send(o, "setMenu:", .{copy});
        return true;
    }
    return null;
}

/// Reads `selected` of a segmented control or a picker, -1 with no item.
pub fn getSelected(gpa: std.mem.Allocator, o: Id, picker: bool, out: *Out) bool {
    const i = if (picker) pickerSelected(o) else objc.call(fn (Id, Sel) callconv(.c) isize, o, "selectedSegmentIndex", .{});
    out.print(gpa, "{d}", .{i}) catch return false;
    return true;
}

fn children(button: Id) ?Id {
    const menu = objc.call(fn (Id, Sel) callconv(.c) ?Id, button, "menu", .{}) orelse return null;
    return objc.call(fn (Id, Sel) callconv(.c) Id, menu, "children", .{});
}

fn count(arr: Id) usize {
    return objc.call(fn (Id, Sel) callconv(.c) usize, arr, "count", .{});
}

/// The index of the action with the state on, or -1.
fn pickerSelected(button: Id) isize {
    const kids = children(button) orelse return -1;
    var k: usize = 0;
    while (k < count(kids)) : (k += 1) {
        const a = objc.call(fn (Id, Sel, usize) callconv(.c) Id, kids, "objectAtIndex:", .{k});
        if (objc.call(fn (Id, Sel) callconv(.c) isize, a, "state", .{}) == state_on) return @intCast(k);
    }
    return -1;
}

fn parseIndex(value: []const u8) ?isize {
    return std.fmt.parseInt(isize, std.mem.trim(u8, value, " "), 10) catch null;
}

fn badSelected(gpa: std.mem.Allocator, out: *Out, value: []const u8, n: isize, none: bool) bool {
    if (n == 0) return fail(gpa, out, "bad selected \"{s}\": the list of items is empty", .{value});
    if (none) return fail(gpa, out, "bad selected \"{s}\": must be -1 or an index from 0 to {d}", .{ value, n - 1 });
    return fail(gpa, out, "bad selected \"{s}\": must be an index from 0 to {d}", .{ value, n - 1 });
}
