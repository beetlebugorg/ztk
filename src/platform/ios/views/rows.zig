//! The insert and the delete of rows of a list screen of `ztk::ios`
//! (ztk#915), with the animation of the system.
//!
//! The script changes its data first, then calls `insertRows` or
//! `deleteRows`. `UITableView` checks that the count of rows of the data
//! source equals the count before the change, plus the inserted rows, or
//! less the deleted ones, and throws an exception otherwise, which ends
//! the app. So this file asks the script the count of sections and of the
//! rows of the section first, and checks each index. With counts that do
//! not fit the change, the table loads its rows again with no animation,
//! and the request succeeds: the screen shows the data. With a bad index,
//! the table loads again, and the request fails.
//!
//! The count of the table before the change is `numberOfRowsInSection:`
//! of the table: its cache since the last load. A table that never
//! showed has no cache and asks the data source, so its count is already
//! the new one, and it loads with no animation, as nobody sees it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const msg = @import("msg.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const fail = msg.fail;
const Out = std.ArrayListUnmanaged(u8);

/// UITableViewRowAnimationAutomatic.
const automatic: isize = 100;

/// The counts of the data source after the change: the sections, and the
/// rows of the section of the change.
pub const Counts = struct { sections: isize, rows: isize };

/// Inserts (`insert`) or deletes the rows `words` of `section` in
/// `table`. `answers` are the counts of the script.
pub fn change(gpa: std.mem.Allocator, table: Id, insert: bool, section_word: []const u8, words: []const []const u8, answers: Counts, out: *Out) bool {
    const section = std.fmt.parseInt(isize, section_word, 10) catch -1;
    if (section < 0) return fail(gpa, out, "bad section \"{s}\": must be 0 or more", .{section_word});
    // Each index once, and 0 or more, before any change of the table.
    for (words, 0..) |w, i| {
        const row = std.fmt.parseInt(isize, w, 10) catch -1;
        if (row < 0) return fail(gpa, out, "bad row \"{s}\": must be 0 or more", .{w});
        for (words[0..i]) |x| {
            if (std.mem.eql(u8, x, w)) return fail(gpa, out, "row \"{s}\" is twice in the list", .{w});
        }
    }
    const sections = objc.call(fn (Id, Sel) callconv(.c) isize, table, "numberOfSections", .{});
    if (section >= sections or section >= answers.sections)
        return fail(gpa, out, "bad section \"{s}\": must be from 0 to {d}", .{ section_word, @min(sections, answers.sections) - 1 });
    const before = objc.call(fn (Id, Sel, isize) callconv(.c) isize, table, "numberOfRowsInSection:", .{section});
    const n: isize = @intCast(words.len);
    const after = if (insert) before + n else before - n;
    if (answers.sections != sections or answers.rows != after) {
        send(table, "reloadData", .{});
        return true;
    }
    // The indexes are rows after the change for an insert, and before it
    // for a delete.
    const limit = if (insert) after else before;
    const paths = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    for (words) |w| {
        const row = std.fmt.parseInt(isize, w, 10) catch unreachable;
        if (row >= limit) {
            send(table, "reloadData", .{});
            return fail(gpa, out, "bad row \"{s}\": must be from 0 to {d}", .{ w, limit - 1 });
        }
        const p = objc.call(fn (Class, Sel, isize, isize) callconv(.c) Id, objc.class("NSIndexPath").?, "indexPathForRow:inSection:", .{ row, section });
        send(paths, "addObject:", .{p});
    }
    const sel: [*:0]const u8 = if (insert) "insertRowsAtIndexPaths:withRowAnimation:" else "deleteRowsAtIndexPaths:withRowAnimation:";
    objc.call(fn (Id, Sel, Id, isize) callconv(.c) void, table, sel, .{ paths, automatic });
    return true;
}

/// The count of rows of each section that the table shows, as a list.
pub fn counts(gpa: std.mem.Allocator, table: Id, out: *Out) bool {
    const sections = objc.call(fn (Id, Sel) callconv(.c) isize, table, "numberOfSections", .{});
    var s: isize = 0;
    while (s < sections) : (s += 1) {
        const n = objc.call(fn (Id, Sel, isize) callconv(.c) isize, table, "numberOfRowsInSection:", .{s});
        out.print(gpa, "{s}{d}", .{ if (s > 0) " " else "", n }) catch return false;
    }
    return true;
}
