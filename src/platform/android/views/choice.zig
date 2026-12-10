//! The choice of one item from a list for `ztk::android` (ztk#916): a
//! segmented control and a picker, with the properties of `ztk::ios`
//! (`platform/ios/views/choice.zig`).
//!
//! `segmented`: the framework has no segmented control, so it is a
//! horizontal `LinearLayout` of buttons of equal width. The selected
//! button is selected (`setSelected`) and filled, the others tinted. A
//! tap comes to `Views` as a click of a child, which selects it.
//!
//! `picker` is a `Spinner` in the mode of a drop-down list, with an
//! `ArrayAdapter` of the items in the layouts of the system. Its
//! `OnItemSelectedListener` (`bundle/dexztk.zig`) gives each selection,
//! also the one of a layout after `setAdapter` and of `setSelection`.
//! So the entry keeps the selected index, and only a new index is an
//! event.
//!
//! The items come as one word with an item on each line, as the Tcl
//! classes join `-items`. A new list keeps the selected index when it is
//! still an index of the list, and otherwise selects the first item.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

/// android.R.layout.simple_spinner_item and simple_spinner_dropdown_item.
const spinner_item: i32 = 0x01090008;
const spinner_dropdown_item: i32 = 0x01090009;

/// A new segmented control with no item.
pub fn makeSegmented(j: J, ctx: Obj) Obj {
    const row = j.new("android/widget/LinearLayout", "(Landroid/content/Context;)V", &.{.{ .l = ctx }}) orelse return null;
    j.call(row, "setOrientation", "(I)V", &.{.{ .i = 0 }});
    return row;
}

/// A new drop-down picker with no item.
pub fn makePicker(j: J, ctx: Obj) Obj {
    // Spinner.MODE_DROPDOWN 1.
    return j.new("android/widget/Spinner", "(Landroid/content/Context;I)V", &.{ .{ .l = ctx }, .{ .i = 1 } });
}

/// Sets `items` or `selected` of a segmented control. `v` is the views,
/// for the context, the dp, and the styles of a button. Null for another
/// property.
pub fn setSegmented(v: anytype, j: J, o: Obj, listener: Obj, prop: []const u8, value: []const u8, out: *Out) ?bool {
    const gpa = v.gpa;
    if (eql(prop, "items")) {
        const old = segmentedSelected(j, o);
        j.call(o, "removeAllViews", "()V", &.{});
        var n: i32 = 0;
        var it = std.mem.splitScalar(u8, value, '\n');
        if (value.len > 0) while (it.next()) |item| : (n += 1) {
            const b = j.new("android/widget/Button", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }}) orelse return fail(gpa, out, "the item cannot be made", .{});
            defer j.drop(b);
            const s = j.string(gpa, item);
            defer j.drop(s);
            j.call(b, "setText", "(Ljava/lang/CharSequence;)V", &.{.{ .l = s }});
            j.call(b, "setAllCaps", "(Z)V", &.{.{ .i = 0 }});
            j.call(b, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &.{.{ .l = listener }});
            // The width of the row in equal parts, with a gap of 4 dp.
            const lp = j.new("android/widget/LinearLayout$LayoutParams", "(IIF)V", &.{ .{ .i = 0 }, .{ .i = -2 }, .{ .i = @bitCast(@as(f32, 1)) } });
            defer j.drop(lp);
            j.call(lp, "setMargins", "(IIII)V", &.{ .{ .i = if (n == 0) 0 else v.dp(4) }, .{ .i = 0 }, .{ .i = 0 }, .{ .i = 0 } });
            j.call(o, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = b }, .{ .l = lp } });
        };
        selectSegment(v, j, o, if (old >= 0 and old < n) old else if (n > 0) 0 else -1);
        return true;
    }
    if (eql(prop, "selected")) {
        const n = j.int(o, "getChildCount", "()I", &.{});
        const i = parseIndex(value) orelse return badSelected(gpa, out, value, n, true);
        if (i == 0 and n == 0) return true;
        if (i < -1 or i >= n) return badSelected(gpa, out, value, n, true);
        selectSegment(v, j, o, i);
        return true;
    }
    return null;
}

/// Selects the button `i` of a segmented control, or none for -1.
pub fn selectSegment(v: anytype, j: J, o: Obj, i: i32) void {
    const n = j.int(o, "getChildCount", "()I", &.{});
    var k: i32 = 0;
    while (k < n) : (k += 1) {
        const b = j.object(o, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = k }});
        defer j.drop(b);
        j.call(b, "setSelected", "(Z)V", &.{.{ .i = @intFromBool(k == i) }});
        v.setButtonStyle(j, b, if (k == i) "filled" else "tinted");
    }
}

/// The index of the selected button of a segmented control, or -1.
pub fn segmentedSelected(j: J, o: Obj) i32 {
    const n = j.int(o, "getChildCount", "()I", &.{});
    var k: i32 = 0;
    while (k < n) : (k += 1) {
        const b = j.object(o, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = k }});
        defer j.drop(b);
        if (j.boolean(b, "isSelected", "()Z", &.{})) return k;
    }
    return -1;
}

/// Sets `items` or `selected` of a picker. `selected` is the index that
/// the entry keeps. Null for another property.
pub fn setPicker(v: anytype, j: J, o: Obj, selected: *usize, prop: []const u8, value: []const u8, out: *Out) ?bool {
    const gpa = v.gpa;
    if (eql(prop, "items")) {
        var items: std.ArrayListUnmanaged([]const u8) = .empty;
        defer items.deinit(gpa);
        var it = std.mem.splitScalar(u8, value, '\n');
        if (value.len > 0) while (it.next()) |item| items.append(gpa, item) catch return fail(gpa, out, "out of memory", .{});
        const arr = j.strings(gpa, items.items);
        defer j.drop(arr);
        const adapter = j.new("android/widget/ArrayAdapter", "(Landroid/content/Context;I[Ljava/lang/Object;)V", &.{ .{ .l = v.activity }, .{ .i = spinner_item }, .{ .l = arr } }) orelse return fail(gpa, out, "the items cannot be made", .{});
        defer j.drop(adapter);
        j.call(adapter, "setDropDownViewResource", "(I)V", &.{.{ .i = spinner_dropdown_item }});
        j.call(o, "setAdapter", "(Landroid/widget/SpinnerAdapter;)V", &.{.{ .l = adapter }});
        if (selected.* >= items.items.len) selected.* = 0;
        if (items.items.len > 0) j.call(o, "setSelection", "(IZ)V", &.{ .{ .i = @intCast(selected.*) }, .{ .i = 0 } });
        return true;
    }
    if (eql(prop, "selected")) {
        const n = j.int(o, "getCount", "()I", &.{});
        const i = parseIndex(value) orelse return badSelected(gpa, out, value, n, false);
        if (i == 0 and n == 0) return true;
        if (i < 0 or i >= n) return badSelected(gpa, out, value, n, false);
        selected.* = @intCast(i);
        j.call(o, "setSelection", "(IZ)V", &.{ .{ .i = i }, .{ .i = 0 } });
        return true;
    }
    return null;
}

/// A selection of the spinner at `position`: true when it is new, and
/// then the entry keeps it.
pub fn pickerSelected(selected: *usize, position: i64) bool {
    if (position < 0 or position == selected.*) return false;
    selected.* = @intCast(position);
    return true;
}

fn parseIndex(value: []const u8) ?i32 {
    return std.fmt.parseInt(i32, std.mem.trim(u8, value, " "), 10) catch null;
}

fn badSelected(gpa: std.mem.Allocator, out: *Out, value: []const u8, n: i32, none: bool) bool {
    if (n == 0) return fail(gpa, out, "bad selected \"{s}\": the list of items is empty", .{value});
    if (none) return fail(gpa, out, "bad selected \"{s}\": must be -1 or an index from 0 to {d}", .{ value, n - 1 });
    return fail(gpa, out, "bad selected \"{s}\": must be an index from 0 to {d}", .{ value, n - 1 });
}

fn eql(x: []const u8, y: []const u8) bool {
    return std.mem.eql(u8, x, y);
}

fn fail(gpa: std.mem.Allocator, out: *Out, comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}
