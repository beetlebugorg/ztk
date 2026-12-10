//! The insert and the delete of rows of a list screen of `ztk::android`
//! (ztk#915), with the requests of `platform/ios/views/rows.zig`.
//!
//! A `ListView` has no animation of its rows (that is `RecyclerView`, a
//! library), so this file makes the fades of the item animator of
//! Android:
//!
//!   delete  each deleted row on the screen fades out (200 ms). Then a
//!           run of the listener of the list (`postDelayed`) tells the
//!           adapter that the data changed, and the rows close the gap.
//!           With no deleted row on the screen, the adapter hears at once.
//!   insert  the adapter hears at once. The list keeps the new rows in
//!           `appear`, and the view of each one starts transparent and
//!           fades in (250 ms) when the list draws it (`appearIn`). A
//!           later run empties `appear`, so a row that was off the screen
//!           shows with no fade when it scrolls in.
//!
//! The list knows the rows of the screen from its last count (`List.rows`),
//! so the indexes of a delete are the indexes before the change, as on
//! iOS. The adapter asks the script again only after the change: a
//! request runs on the main thread while the thread of ztk waits, so it
//! cannot ask the script.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");
const lists = @import("list.zig");

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

const fade_out_ms = 200;
const fade_in_ms = 250;
/// The time after an insert for the first draw of the new rows.
const appear_ms = 600;

/// Inserts or deletes the rows `words` of `section` of the list `l` of
/// the `ListView` `lv`, whose listener `listener` is a `Runnable`.
pub fn change(gpa: std.mem.Allocator, j: J, l: *lists.List, lv: Obj, listener: Obj, insert: bool, section_word: []const u8, words: []const []const u8, out: *Out) bool {
    const section = std.fmt.parseInt(i32, section_word, 10) catch -1;
    if (section < 0) return fail(gpa, out, "bad section \"{s}\": must be 0 or more", .{section_word});
    var rows: std.ArrayListUnmanaged(i32) = .empty;
    defer rows.deinit(gpa);
    for (words) |w| {
        const r = std.fmt.parseInt(i32, w, 10) catch -1;
        if (r < 0) return fail(gpa, out, "bad row \"{s}\": must be 0 or more", .{w});
        if (std.mem.indexOfScalar(i32, rows.items, r) != null) return fail(gpa, out, "row \"{s}\" is twice in the list", .{w});
        rows.append(gpa, r) catch return fail(gpa, out, "out of memory", .{});
    }
    if (insert) {
        for (rows.items) |r| l.appear.append(gpa, .{ .section = section, .row = r }) catch {};
        notify(j, l);
        post(j, lv, listener, appear_ms);
        return true;
    }
    const first = j.int(lv, "getFirstVisiblePosition", "()I", &.{});
    const headers = j.int(lv, "getHeaderViewsCount", "()I", &.{});
    const shown = j.int(lv, "getChildCount", "()I", &.{});
    var faded = false;
    for (rows.items) |r| {
        const pos = for (l.rows.items, 0..) |p, i| {
            if (p.section == section and p.row == r) break @as(i32, @intCast(i));
        } else continue;
        const k = pos + headers - first;
        if (k < 0 or k >= shown) continue;
        const v = j.object(lv, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = k }});
        defer j.drop(v);
        fade(j, v, 0, fade_out_ms);
        faded = true;
    }
    if (!faded) {
        notify(j, l);
        return true;
    }
    l.pending = true;
    post(j, lv, listener, fade_out_ms);
    return true;
}

/// The run of the listener after a change: the adapter hears of a delete,
/// and the rows that did not show lose their fade.
pub fn run(j: J, l: *lists.List) void {
    if (l.pending) {
        l.pending = false;
        notify(j, l);
    }
    l.appear.clearRetainingCapacity();
}

/// The view `row` of the row `p` that the list draws: a new row fades
/// in, and each other row is opaque, also a view of a deleted row that
/// the list uses again.
pub fn appearIn(j: J, l: *lists.List, p: lists.Pos, row: Obj) void {
    const anim = j.object(row, "animate", "()Landroid/view/ViewPropertyAnimator;", &.{});
    j.call(anim, "cancel", "()V", &.{});
    j.drop(anim);
    for (l.appear.items, 0..) |a, i| {
        if (a.section != p.section or a.row != p.row) continue;
        _ = l.appear.swapRemove(i);
        j.call(row, "setAlpha", "(F)V", &.{.{ .f = 0 }});
        fade(j, row, 1, fade_in_ms);
        return;
    }
    j.call(row, "setAlpha", "(F)V", &.{.{ .f = 1 }});
}

/// The count of rows of each section from the last count of the list, as
/// a list.
pub fn counts(gpa: std.mem.Allocator, l: *const lists.List, out: *Out) bool {
    var n: [64]u32 = @splat(0);
    var sections: usize = 0;
    for (l.rows.items) |p| {
        if (p.section < 0 or p.section >= n.len) continue;
        const s: usize = @intCast(p.section);
        sections = @max(sections, s + 1);
        if (p.row >= 0) n[s] += 1;
    }
    for (n[0..sections], 0..) |c, s| out.print(gpa, "{s}{d}", .{ if (s > 0) " " else "", c }) catch return false;
    return true;
}

fn notify(j: J, l: *lists.List) void {
    l.counted = false;
    j.call(l.adapter, "notifyDataSetChanged", "()V", &.{});
}

fn fade(j: J, v: Obj, to: f32, ms: i64) void {
    const a = j.object(v, "animate", "()Landroid/view/ViewPropertyAnimator;", &.{});
    defer j.drop(a);
    const b = j.object(a, "alpha", "(F)Landroid/view/ViewPropertyAnimator;", &.{.{ .f = to }});
    defer j.drop(b);
    const c = j.object(a, "setDuration", "(J)Landroid/view/ViewPropertyAnimator;", &.{.{ .j = ms }});
    j.drop(c);
}

fn post(j: J, lv: Obj, listener: Obj, ms: i64) void {
    _ = j.boolean(lv, "postDelayed", "(Ljava/lang/Runnable;J)Z", &.{ .{ .l = listener }, .{ .j = ms } });
}

fn fail(gpa: std.mem.Allocator, out: *Out, comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}
