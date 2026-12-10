//! The list screen of `ztk::ios`: a `UIViewController` with a
//! `UITableView` that fills its view, and a data source in Tcl.
//!
//! The data source and the delegate of the table are one object of the
//! run-time class `ZtkListSource`. Each call of UIKit becomes a question
//! to the script (`Platform.nativeQuery`) with the handle of the list:
//!
//!   numberOfSectionsInTableView:        sections
//!   tableView:numberOfRowsInSection:    rows SECTION
//!   tableView:titleForHeaderInSection:  title SECTION
//!   tableView:cellForRowAtIndexPath:    cell SECTION ROW
//!   tableView:didSelectRowAtIndexPath:  select SECTION ROW
//!   tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:
//!                                       actions SECTION ROW
//!   tableView:canMoveRowAtIndexPath:    movable SECTION ROW
//!   tableView:moveRowAtIndexPath:toIndexPath:
//!                                       move FROMSECTION FROMROW TOSECTION TOROW
//!
//! In the editing mode of the table (the property `editing`), each row
//! that the script calls movable has a handle to drag it, and a drop asks
//! the script `move`, which changes its data: UIKit moves the row on the
//! screen. The rows show no delete control in that mode; a swipe action
//! deletes a row.
//!
//! The answer of `actions` has one line for each swipe action, the style
//! and the label with a tab between them (`list.tcl` makes it). Each
//! action is a `UIContextualAction` whose handler is a block of
//! `sys/block.zig`: a tap asks the script `swiped SECTION ROW INDEX`, and
//! the block then runs the completion handler of UIKit, which closes the
//! row. The blocks live until the views are freed: UIKit keeps an action
//! while its row is open.
//!
//! UIKit asks only for the rows on the screen, and it reuses the cells
//! that scroll out. For `cell`, the list keeps the cell and its content
//! configuration (`UIListContentConfiguration`) while the script runs,
//! and the requests `cell HANDLE PROP VALUE` change them (`setCell`).
//! After the script, the cell gets the configuration.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const values = @import("values.zig");
const msg = @import("msg.zig");
const block = @import("../../../sys/block.zig");
const Views = @import("views.zig").Views;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

const reuse_id = "ztk";

const CGRect = extern struct { x: f64 = 0, y: f64 = 0, w: f64 = 0, h: f64 = 0 };

/// The state of one list.
pub const List = struct {
    views: *Views,
    handle: u32,
    /// The cell and its configuration while the script runs `cell`.
    cell: ?Id = null,
    config: ?Id = null,
    /// The blocks of the swipe actions.
    blocks: std.ArrayListUnmanaged(*SwipeBlock) = .empty,
    /// The search controller and its results updater (`search.zig`).
    search: ?Id = null,
    updater: ?Id = null,

    pub fn deinit(l: *List) void {
        for (l.blocks.items) |b| l.views.gpa.destroy(b);
        l.blocks.deinit(l.views.gpa);
        if (l.search) |s| objc.release(s);
        if (l.updater) |u| objc.release(u);
    }
};

/// The data of the block of one swipe action.
const SwipeData = extern struct { list: *List, section: isize, row: isize, index: usize };
const SwipeHandler = fn (*anyopaque, ?Id, ?Id, *anyopaque) callconv(.c) void;
const SwipeBlock = block.Block(SwipeData, SwipeHandler);
const swipe_descriptor: block.Descriptor = .{ .size = @sizeOf(SwipeBlock), .signature = "v@?@@@?" };

/// The style of a table: `plain`, `grouped`, or `insetGrouped`.
pub fn style(name: []const u8) ?isize {
    if (eql(name, "plain")) return 0;
    if (eql(name, "grouped")) return 1;
    if (eql(name, "insetGrouped")) return 2;
    return null;
}

/// Makes the controller of a list with its table. Gives the controller
/// and the table: the view of the controller owns the table.
pub fn make(table_style: isize) struct { controller: Id, table: Id } {
    const controller = objc.new(objc.class("UIViewController").?);
    const view = objc.call(fn (Id, Sel) callconv(.c) Id, controller, "view", .{});
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UITableView").?, "alloc", .{});
    const table = objc.call(fn (Id, Sel, CGRect, isize) callconv(.c) Id, alloc, "initWithFrame:style:", .{ CGRect{}, table_style });
    defer objc.release(table);
    send(table, "setTranslatesAutoresizingMaskIntoConstraints:", .{false});
    objc.call(fn (Id, Sel, Class, Id) callconv(.c) void, table, "registerClass:forCellReuseIdentifier:", .{ objc.class("UITableViewCell").?, objc.nsString(reuse_id) });
    send(view, "addSubview:", .{table});
    for ([_][*:0]const u8{ "topAnchor", "bottomAnchor", "leadingAnchor", "trailingAnchor" }) |anchor| {
        const a = objc.call(fn (Id, Sel) callconv(.c) Id, table, anchor, .{});
        const b = objc.call(fn (Id, Sel) callconv(.c) Id, view, anchor, .{});
        send(objc.call(fn (Id, Sel, Id) callconv(.c) Id, a, "constraintEqualToAnchor:", .{b}), "setActive:", .{true});
    }
    return .{ .controller = controller, .table = table };
}

/// Makes the data source of a table and gives it to the table. The table
/// keeps no reference to its data source, so the caller keeps the result.
pub fn attach(table: Id, data: *List) Id {
    const source = objc.new(sourceClass());
    objc.setData(source, data);
    send(table, "setDataSource:", .{source});
    send(table, "setDelegate:", .{source});
    return source;
}

/// `cell HANDLE PROP VALUE`: changes the cell that the script fills.
pub fn setCell(gpa: std.mem.Allocator, data: *List, prop: []const u8, value: []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    const cell = data.cell orelse return fail(gpa, out, "no cell to change: change a cell in the method cell of the list", .{});
    const config = data.config.?;
    if (eql(prop, "text") or eql(prop, "detail")) {
        const s = objc.nsString(value);
        defer objc.release(s);
        send(config, if (eql(prop, "text")) "setText:" else "setSecondaryText:", .{s});
        return true;
    }
    if (eql(prop, "indent")) {
        const n = std.fmt.parseInt(isize, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
        send(cell, "setIndentationLevel:", .{n});
        return true;
    }
    if (eql(prop, "accessory")) {
        // UITableViewCellAccessoryType.
        const t: isize = if (eql(value, "none")) 0 else if (eql(value, "disclosure")) 1 else if (eql(value, "checkmark")) 3 else if (eql(value, "detail")) 4 else return fail(gpa, out, "bad accessory \"{s}\": must be checkmark, detail, disclosure, or none", .{value});
        send(cell, "setAccessoryType:", .{t});
        return true;
    }
    if (eql(prop, "symbol")) {
        if (value.len == 0) {
            send(config, "setImage:", .{@as(?Id, null)});
            return true;
        }
        const s = objc.nsString(value);
        defer objc.release(s);
        const image = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("UIImage").?, "systemImageNamed:", .{s}) orelse
            return fail(gpa, out, "no symbol \"{s}\" of the system", .{value});
        send(config, "setImage:", .{image});
        return true;
    }
    return fail(gpa, out, "unknown property \"{s}\" of a cell", .{prop});
}

fn sourceClass() Class {
    if (objc.class("ZtkListSource")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkListSource").?;
    _ = b.protocol("UITableViewDataSource");
    _ = b.protocol("UITableViewDelegate");
    b.method("numberOfSectionsInTableView:", @ptrCast(&onSections), "q@:@");
    b.method("tableView:numberOfRowsInSection:", @ptrCast(&onRows), "q@:@q");
    b.method("tableView:titleForHeaderInSection:", @ptrCast(&onTitle), "@@:@q");
    b.method("tableView:cellForRowAtIndexPath:", @ptrCast(&onCell), "@@:@@");
    b.method("tableView:didSelectRowAtIndexPath:", @ptrCast(&onSelect), "v@:@@");
    b.method("tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:", @ptrCast(&onSwipe), "@@:@@");
    b.method("tableView:canMoveRowAtIndexPath:", @ptrCast(&onCanMove), "B@:@@");
    b.method("tableView:moveRowAtIndexPath:toIndexPath:", @ptrCast(&onMove), "v@:@@@");
    b.method("tableView:editingStyleForRowAtIndexPath:", @ptrCast(&onEditingStyle), "q@:@@");
    b.method("tableView:shouldIndentWhileEditingRowAtIndexPath:", @ptrCast(&onNo), "B@:@@");
    return b.finish();
}

fn listOf(source: Id) *List {
    return @ptrCast(@alignCast(objc.getData(source).?));
}

/// Asks the script and gives the answer as an integer, or `default`.
fn askInt(data: *List, args: []const []const u8, default: isize) isize {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    if (!data.views.ask(data.handle, args, &out)) return default;
    const n = std.fmt.parseInt(isize, std.mem.trim(u8, out.items, " "), 10) catch return default;
    return @max(n, 0);
}

fn onSections(source: Id, _: Sel, _: Id) callconv(.c) isize {
    return askInt(listOf(source), &.{"sections"}, 1);
}

fn onRows(source: Id, _: Sel, _: Id, section: isize) callconv(.c) isize {
    var buf: [24]u8 = undefined;
    return askInt(listOf(source), &.{ "rows", std.fmt.bufPrint(&buf, "{d}", .{section}) catch "0" }, 0);
}

fn onTitle(source: Id, _: Sel, _: Id, section: isize) callconv(.c) ?Id {
    const data = listOf(source);
    var buf: [24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    if (!data.views.ask(data.handle, &.{ "title", std.fmt.bufPrint(&buf, "{d}", .{section}) catch "0" }, &out)) return null;
    if (out.items.len == 0) return null;
    const s = objc.nsString(out.items);
    return objc.call(fn (Id, Sel) callconv(.c) Id, s, "autorelease", .{});
}

fn indexWords(path: Id, buf: *[48]u8) [2][]const u8 {
    const section = objc.call(fn (Id, Sel) callconv(.c) isize, path, "section", .{});
    const row = objc.call(fn (Id, Sel) callconv(.c) isize, path, "row", .{});
    const s = std.fmt.bufPrint(buf[0..24], "{d}", .{section}) catch "0";
    const r = std.fmt.bufPrint(buf[24..], "{d}", .{row}) catch "0";
    return .{ s, r };
}

fn onCell(source: Id, _: Sel, table: Id, path: Id) callconv(.c) Id {
    const data = listOf(source);
    const cell = objc.call(fn (Id, Sel, Id, Id) callconv(.c) Id, table, "dequeueReusableCellWithIdentifier:forIndexPath:", .{ objc.nsString(reuse_id), path });
    const config = objc.call(fn (Id, Sel) callconv(.c) Id, cell, "defaultContentConfiguration", .{});
    // A reused cell starts with no accessory and no indent.
    send(cell, "setAccessoryType:", .{@as(isize, 0)});
    send(cell, "setIndentationLevel:", .{@as(isize, 0)});
    data.cell = cell;
    data.config = config;
    defer {
        data.cell = null;
        data.config = null;
    }
    var buf: [48]u8 = undefined;
    const w = indexWords(path, &buf);
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{ "cell", w[0], w[1] }, &out);
    send(cell, "setContentConfiguration:", .{config});
    return cell;
}

fn onSelect(source: Id, _: Sel, table: Id, path: Id) callconv(.c) void {
    const data = listOf(source);
    objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, table, "deselectRowAtIndexPath:animated:", .{ path, true });
    var buf: [48]u8 = undefined;
    const w = indexWords(path, &buf);
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{ "select", w[0], w[1] }, &out);
}

/// Asks the script for the swipe actions of a row, and gives the
/// configuration of UIKit, or null for a row with none. `count` gets the
/// number of actions.
pub fn swipeActions(data: *List, section: isize, row: isize, count: *usize) ?Id {
    count.* = 0;
    var sb: [24]u8 = undefined;
    var rb: [24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    const s = std.fmt.bufPrint(&sb, "{d}", .{section}) catch return null;
    const r = std.fmt.bufPrint(&rb, "{d}", .{row}) catch return null;
    if (!data.views.ask(data.handle, &.{ "actions", s, r }, &out)) return null;
    var actions: [8]Id = undefined;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, out.items, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or n == actions.len) continue;
        const tab = std.mem.indexOfScalar(u8, line, '\t') orelse continue;
        // UIContextualActionStyle: normal 0, destructive 1.
        const action_style: isize = if (eql(line[0..tab], "destructive")) 1 else 0;
        data.blocks.ensureUnusedCapacity(data.views.gpa, 1) catch return null;
        const b = SwipeBlock.create(data.views.gpa, &onSwipeAction, &swipe_descriptor, .{ .list = data, .section = section, .row = row, .index = n }) catch return null;
        data.blocks.appendAssumeCapacity(b);
        const title = objc.nsString(line[tab + 1 ..]);
        defer objc.release(title);
        actions[n] = objc.call(fn (Class, Sel, isize, Id, *anyopaque) callconv(.c) Id, objc.class("UIContextualAction").?, "contextualActionWithStyle:title:handler:", .{ action_style, title, b.id() });
        n += 1;
    }
    count.* = n;
    if (n == 0) return null;
    const array = objc.call(fn (Class, Sel, [*]const Id, usize) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObjects:count:", .{ &actions, n });
    return objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("UISwipeActionsConfiguration").?, "configurationWithActions:", .{array});
}

/// Asks the script about a tap on a swipe action.
pub fn swiped(data: *List, section: isize, row: isize, index: usize) void {
    var sb: [24]u8 = undefined;
    var rb: [24]u8 = undefined;
    var ib: [24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{
        "swiped",
        std.fmt.bufPrint(&sb, "{d}", .{section}) catch "0",
        std.fmt.bufPrint(&rb, "{d}", .{row}) catch "0",
        std.fmt.bufPrint(&ib, "{d}", .{index}) catch "0",
    }, &out);
}

fn onSwipe(source: Id, _: Sel, _: Id, path: Id) callconv(.c) ?Id {
    const section = objc.call(fn (Id, Sel) callconv(.c) isize, path, "section", .{});
    const row = objc.call(fn (Id, Sel) callconv(.c) isize, path, "row", .{});
    var n: usize = 0;
    return swipeActions(listOf(source), section, row, &n);
}

fn onSwipeAction(blk: *anyopaque, _: ?Id, _: ?Id, completion: *anyopaque) callconv(.c) void {
    const b: *SwipeBlock = @ptrCast(@alignCast(blk));
    swiped(b.data.list, b.data.section, b.data.row, b.data.index);
    block.call(void, completion, .{true});
}

/// Asks the script about a move of a row, as a drop does.
pub fn moved(data: *List, from: [2]isize, to: [2]isize) void {
    var b: [4][24]u8 = undefined;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{
        "move",
        std.fmt.bufPrint(&b[0], "{d}", .{from[0]}) catch "0",
        std.fmt.bufPrint(&b[1], "{d}", .{from[1]}) catch "0",
        std.fmt.bufPrint(&b[2], "{d}", .{to[0]}) catch "0",
        std.fmt.bufPrint(&b[3], "{d}", .{to[1]}) catch "0",
    }, &out);
}

fn pathOf(path: Id) [2]isize {
    return .{
        objc.call(fn (Id, Sel) callconv(.c) isize, path, "section", .{}),
        objc.call(fn (Id, Sel) callconv(.c) isize, path, "row", .{}),
    };
}

fn onCanMove(source: Id, _: Sel, _: Id, path: Id) callconv(.c) bool {
    var buf: [48]u8 = undefined;
    const w = indexWords(path, &buf);
    return askInt(listOf(source), &.{ "movable", w[0], w[1] }, 0) != 0;
}

fn onMove(source: Id, _: Sel, _: Id, from: Id, to: Id) callconv(.c) void {
    moved(listOf(source), pathOf(from), pathOf(to));
}

/// No delete control in the editing mode: UITableViewCellEditingStyleNone.
/// Out of it, the style delete keeps the swipe actions.
fn onEditingStyle(_: Id, _: Sel, table: Id, _: Id) callconv(.c) isize {
    return if (objc.call(fn (Id, Sel) callconv(.c) bool, table, "isEditing", .{})) 0 else 1;
}

fn onNo(_: Id, _: Sel, _: Id, _: Id) callconv(.c) bool {
    return false;
}
