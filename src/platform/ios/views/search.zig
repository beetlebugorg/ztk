//! The search field of a list screen of `ztk::ios`.
//!
//! `-search 1` gives the list a `UISearchController` in its navigation
//! item: a search field under the large title, which stays while the list
//! scrolls. The list stays visible under the field, so the script filters
//! the rows of the list itself. The results updater of the controller, an
//! object of the run-time class `ZtkSearchUpdater` with the `List` as its
//! data, asks the script `search TEXT` at each change of the text
//! (`Platform.nativeQuery`), and the script calls `reload`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const msg = @import("msg.zig");
const List = @import("list.zig").List;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;

/// Gives a list controller a search field, or takes it away.
pub fn set(controller: Id, data: *List, on: bool) void {
    const item = objc.call(fn (Id, Sel) callconv(.c) Id, controller, "navigationItem", .{});
    if (!on) {
        send(item, "setSearchController:", .{@as(?Id, null)});
        if (data.search) |s| objc.release(s);
        if (data.updater) |u| objc.release(u);
        data.search = null;
        data.updater = null;
        return;
    }
    if (data.search != null) return;
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UISearchController").?, "alloc", .{});
    const search = objc.call(fn (Id, Sel, ?Id) callconv(.c) Id, alloc, "initWithSearchResultsController:", .{null});
    const updater = objc.new(updaterClass());
    objc.setData(updater, data);
    send(search, "setSearchResultsUpdater:", .{updater});
    send(search, "setObscuresBackgroundDuringPresentation:", .{false});
    send(item, "setSearchController:", .{search});
    send(item, "setHidesSearchBarWhenScrolling:", .{false});
    data.search = search;
    data.updater = updater;
}

/// Puts `value` in the search field and asks the script, as typing does.
pub fn enter(data: *List, value: []const u8) void {
    const search = data.search orelse return;
    const bar = objc.call(fn (Id, Sel) callconv(.c) Id, search, "searchBar", .{});
    const s = objc.nsString(value);
    defer objc.release(s);
    send(bar, "setText:", .{s});
    ask(data, value);
}

/// The text of the search field, or an empty string.
pub fn text(data: *List) []const u8 {
    const search = data.search orelse return "";
    const bar = objc.call(fn (Id, Sel) callconv(.c) Id, search, "searchBar", .{});
    const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, bar, "text", .{}) orelse return "";
    return objc.utf8(s);
}

fn ask(data: *List, t: []const u8) void {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(data.views.gpa);
    _ = data.views.ask(data.handle, &.{ "search", t }, &out);
}

fn updaterClass() Class {
    if (objc.class("ZtkSearchUpdater")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkSearchUpdater").?;
    _ = b.protocol("UISearchResultsUpdating");
    b.method("updateSearchResultsForSearchController:", @ptrCast(&onUpdate), "v@:@");
    return b.finish();
}

fn onUpdate(updater: Id, _: Sel, controller: Id) callconv(.c) void {
    const data: *List = @ptrCast(@alignCast(objc.getData(updater) orelse return));
    const bar = objc.call(fn (Id, Sel) callconv(.c) Id, controller, "searchBar", .{});
    const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, bar, "text", .{});
    ask(data, if (s) |x| objc.utf8(x) else "");
}
