//! The list screen and the alerts of `ztk::android`, with the requests
//! and the questions of `platform/ios/views/list.zig` and `alert.zig`.
//!
//! A list screen is a `ListView` with an `org.ztk.Adapter`
//! (`bundle/dexztk.zig`). The adapter asks native code for the count and
//! for the view of each row, on the main thread, and each of these asks
//! the script (`Views.ask`, which `android.zig` runs on the thread of
//! ztk while the main thread waits):
//!
//!   getCount   sections, then title SECTION and rows SECTION of each
//!   getView    title SECTION for the row of a title, cell SECTION ROW
//!   a tap      select SECTION ROW
//!   a long tap actions SECTION ROW, then swiped SECTION ROW INDEX
//!
//! The list keeps the order of its rows from the last `getCount`: one row
//! for the title of each section with a title, and one for each row. The
//! script fills a row in its method `cell`, with the requests `cell
//! HANDLE PROP VALUE` (`setCell`), and the view of the row comes from
//! them after the answer: the text, the detail under it, the indent, and
//! the accessory at the right edge.
//!
//! Android has no swipe on a row of a `ListView` (that is
//! `ItemTouchHelper`, a library), so the swipe actions of a row show in a
//! menu at a long tap on the row, the action of Android for the commands
//! of a row.
//!
//! An alert is an `AlertDialog`. With up to two buttons besides the
//! cancel button, each one is a button of the dialog: the last one on the
//! right, the cancel one on the left. More buttons, and an action sheet,
//! show as a list of items in the dialog, with the cancel button under
//! them. A destructive button is red. A tap asks the script `button
//! INDEX`, as on iOS.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");
const jvalue = @import("../../../sys/android.zig").jvalue;
const JNIEnv = @import("../../../sys/android.zig").JNIEnv;

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

pub const Accessory = enum { none, disclosure, checkmark, detail };

/// A row of the list: a section and a row, or row -1 for the title of the section.
pub const Pos = struct { section: i32, row: i32 };

pub const List = struct {
    handle: u32,
    /// The adapter of the `ListView` (global).
    adapter: Obj = null,
    rows: std.ArrayListUnmanaged(Pos) = .empty,
    /// True when `rows` has the answers of the script since the last
    /// `reload`, so `getCount` does not ask again.
    counted: bool = false,
    /// True while the script fills a cell, and the content of the cell.
    filling: bool = false,
    text: std.ArrayListUnmanaged(u8) = .empty,
    detail: std.ArrayListUnmanaged(u8) = .empty,
    indent: i32 = 0,
    accessory: Accessory = .none,
    /// The row of the open menu of actions.
    menu: Pos = .{ .section = -1, .row = -1 },
    /// The inserted rows that fade in when the list draws them, and a
    /// delete that waits for the fade of its rows (`rows.zig`).
    appear: std.ArrayListUnmanaged(Pos) = .empty,
    pending: bool = false,

    pub fn deinit(l: *List, gpa: std.mem.Allocator) void {
        l.rows.deinit(gpa);
        l.appear.deinit(gpa);
        l.text.deinit(gpa);
        l.detail.deinit(gpa);
    }

    pub fn posAt(l: *const List, position: i64) ?Pos {
        if (position < 0 or position >= l.rows.items.len) return null;
        return l.rows.items[@intCast(position)];
    }
};

pub const ButtonStyle = enum { default, cancel, destructive };

pub const Alert = struct {
    handle: u32,
    sheet: bool,
    title: []u8,
    message: []u8,
    labels: std.ArrayListUnmanaged([]u8) = .empty,
    styles: std.ArrayListUnmanaged(ButtonStyle) = .empty,
    /// The index of the button of each button of the dialog (positive,
    /// negative, neutral), and of each item.
    positive: ?usize = null,
    negative: ?usize = null,
    neutral: ?usize = null,
    items: std.ArrayListUnmanaged(usize) = .empty,
    dialog: Obj = null,

    pub fn deinit(al: *Alert, gpa: std.mem.Allocator) void {
        for (al.labels.items) |s| gpa.free(s);
        al.labels.deinit(gpa);
        al.styles.deinit(gpa);
        al.items.deinit(gpa);
        gpa.free(al.title);
        gpa.free(al.message);
    }

    /// The button of a click of the dialog: `which` is -1, -2, -3 for its
    /// buttons, or the index of an item.
    pub fn buttonOf(al: *const Alert, which: i64) ?usize {
        return switch (which) {
            -1 => al.positive,
            -2 => al.negative,
            -3 => al.neutral,
            else => if (which >= 0 and which < al.items.items.len) al.items.items[@intCast(which)] else null,
        };
    }
};

/// Sets a property of the cell that the script fills.
pub fn setCell(gpa: std.mem.Allocator, l: *List, prop: []const u8, value: []const u8, out: *Out) bool {
    if (!l.filling) return fail(gpa, out, "no cell to change: change a cell in the method cell of the list", .{});
    if (eql(prop, "text") or eql(prop, "detail")) {
        const buf = if (eql(prop, "text")) &l.text else &l.detail;
        buf.clearRetainingCapacity();
        buf.appendSlice(gpa, value) catch return fail(gpa, out, "out of memory", .{});
        return true;
    }
    if (eql(prop, "indent")) {
        const n = std.fmt.parseInt(i32, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
        l.indent = std.math.clamp(n, 0, 20);
        return true;
    }
    if (eql(prop, "accessory")) {
        l.accessory = std.meta.stringToEnum(Accessory, value) orelse return fail(gpa, out, "bad accessory \"{s}\": must be checkmark, detail, disclosure, or none", .{value});
        return true;
    }
    // An SF Symbol of iOS has no image of the same name on Android, so
    // the option keeps no value and has no effect.
    if (eql(prop, "symbol")) return true;
    return fail(gpa, out, "unknown property \"{s}\" of a cell", .{prop});
}

/// Parses the integer answer of a question, or `default`.
pub fn answerInt(text: []const u8, default: i32, max: i32) i32 {
    const n = std.fmt.parseInt(i32, std.mem.trim(u8, text, " \t\r\n"), 10) catch return default;
    return std.math.clamp(n, 0, max);
}

/// The swipe actions of a row from the answer of `actions`: one line for
/// each, the style and the label with a tab between them.
pub fn actionLabels(gpa: std.mem.Allocator, answer: []const u8, labels: *std.ArrayListUnmanaged([]const u8)) !void {
    try actionItems(gpa, answer, labels, null);
}

/// The labels of the actions of `answer`, and for each one, true when its
/// style is destructive.
pub fn actionItems(gpa: std.mem.Allocator, answer: []const u8, labels: *std.ArrayListUnmanaged([]const u8), red: ?*std.ArrayListUnmanaged(bool)) !void {
    var it = std.mem.splitScalar(u8, answer, '\n');
    while (it.next()) |line| {
        if (line.len == 0) continue;
        const tab = std.mem.indexOfScalar(u8, line, '\t') orelse continue;
        try labels.append(gpa, line[tab + 1 ..]);
        if (red) |r| try r.append(gpa, std.mem.eql(u8, line[0..tab], "destructive"));
    }
}

/// The buttons of the dialog for the buttons of an alert. An alert with
/// at most two buttons besides cancel has them as buttons of the dialog;
/// an action sheet, or more buttons, as items.
pub fn layoutButtons(gpa: std.mem.Allocator, al: *Alert) !void {
    al.positive = null;
    al.negative = null;
    al.neutral = null;
    al.items.clearRetainingCapacity();
    var others: std.ArrayListUnmanaged(usize) = .empty;
    defer others.deinit(gpa);
    for (al.styles.items, 0..) |s, i| {
        if (s == .cancel and al.negative == null) al.negative = i else try others.append(gpa, i);
    }
    if (!al.sheet and others.items.len <= 2) {
        if (others.items.len >= 1) al.positive = others.items[others.items.len - 1];
        if (others.items.len == 2) al.neutral = others.items[0];
        return;
    }
    try al.items.appendSlice(gpa, others.items);
}

fn eql(x: []const u8, y: []const u8) bool {
    return std.mem.eql(u8, x, y);
}

fn fail(gpa: std.mem.Allocator, out: *Out, comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}

const testing = std.testing;

test "android list: the cell takes its properties only in the method cell" {
    const a = testing.allocator;
    var l: List = .{ .handle = 1 };
    defer l.deinit(a);
    var out: Out = .empty;
    defer out.deinit(a);
    try testing.expect(!setCell(a, &l, "text", "x", &out));
    try testing.expectEqualStrings("no cell to change: change a cell in the method cell of the list", out.items);
    l.filling = true;
    try testing.expect(setCell(a, &l, "text", "Apples", &out));
    try testing.expect(setCell(a, &l, "accessory", "disclosure", &out));
    try testing.expect(setCell(a, &l, "symbol", "leaf", &out));
    try testing.expectEqualStrings("Apples", l.text.items);
    try testing.expectEqual(Accessory.disclosure, l.accessory);
    try testing.expect(!setCell(a, &l, "accessory", "arrow", &out));
}

test "android list: the actions, the answers, and the buttons of an alert" {
    const a = testing.allocator;
    var labels: std.ArrayListUnmanaged([]const u8) = .empty;
    defer labels.deinit(a);
    try actionLabels(a, "destructive\tDelete\nnormal\tFlag", &labels);
    var red: std.ArrayListUnmanaged(bool) = .empty;
    defer red.deinit(a);
    var labels2: std.ArrayListUnmanaged([]const u8) = .empty;
    defer labels2.deinit(a);
    try actionItems(a, "destructive\tDelete\nnormal\tFlag", &labels2, &red);
    try std.testing.expectEqualSlices(bool, &.{ true, false }, red.items);
    try testing.expectEqual(@as(usize, 2), labels.items.len);
    try testing.expectEqualStrings("Flag", labels.items[1]);
    try testing.expectEqual(@as(i32, 3), answerInt(" 3\n", 0, 100));
    try testing.expectEqual(@as(i32, 0), answerInt("x", 0, 100));
    var al: Alert = .{ .handle = 2, .sheet = false, .title = &.{}, .message = &.{} };
    defer al.items.deinit(a);
    defer al.styles.deinit(a);
    try al.styles.appendSlice(a, &.{ .cancel, .destructive });
    try layoutButtons(a, &al);
    try testing.expectEqual(@as(?usize, 1), al.positive);
    try testing.expectEqual(@as(?usize, 0), al.negative);
    try testing.expectEqual(@as(?usize, 0), al.buttonOf(-2));
    al.sheet = true;
    try layoutButtons(a, &al);
    try testing.expectEqual(@as(usize, 1), al.items.items.len);
    try testing.expectEqual(@as(?usize, 1), al.buttonOf(0));
}
