//! The fake native views of the headless backend, for the tests of
//! `ztk::ios`, `ztk::android`, and the interface `native` of a wasm app
//! on a desktop.
//!
//! A test sets `Headless.fake_native` to `ios` or `android` before
//! `platform`. The core then loads the classes of `native/ios/` in that
//! namespace, as on a phone. Each request of `ztk::ios::_view` adds one
//! line to `log`: its words with one space between them. The fake keeps
//! a table of views with their kind and the last value of each property,
//! and acts as UIKit for the requests of a test:
//!
//! - `send` queues the event `action`, and first turns a switch.
//! - `pop` queues the event `closed` of the top screen of the stack.
//! - `reload` asks the script for the sections, the title and the rows of
//!   each section, and the cell of each row, as a table view does.
//! - `insert` and `delete` ask the rows of the section, and `insert` the
//!   cell of each new row (ztk#915).
//! - `select`, `swipe`, `press`, `pick`, `search`, and `move` ask the
//!   question of the request, as a tap does.
//!
//! The fake does not draw. Android has no `tkscreen`. The pixels of an
//! image view are `WxH@DENSITY` in the log and in the table.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("platform.zig");
const event = @import("../base/event.zig");

/// Runs the request `keepawake ?0|1?` on the state `on`: with a value it
/// sets the state, and with no value it gives the state.
pub fn keepAwake(on: *bool, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) !bool {
    if (args.len == 2) {
        on.* = std.mem.eql(u8, args[1], "1");
        return true;
    }
    if (args.len != 1) {
        try out.appendSlice(gpa, "wrong # args: should be \"keepawake ?0|1?\"");
        return false;
    }
    try out.appendSlice(gpa, if (on.*) "1" else "0");
    return true;
}

pub const Fake = struct {
    gpa: std.mem.Allocator,
    /// `ios` or `android`.
    ns: []const u8,
    /// One line for each request.
    log: std.ArrayListUnmanaged(u8) = .empty,
    views: std.ArrayListUnmanaged(?View) = .empty,
    query: ?plat.NativeQuery = null,
    /// The events that `send` and `pop` make, for the queue of the backend.
    events: std.ArrayListUnmanaged(event.Event) = .empty,
    /// The state of `keepawake`: the idle timer of iOS, the flag
    /// FLAG_KEEP_SCREEN_ON of Android.
    keep_awake: bool = false,

    const View = struct {
        kind: []const u8,
        /// The name and the value of each property, in pairs.
        props: std.ArrayListUnmanaged([]u8) = .empty,
        /// The screens of a navigation stack, from the root.
        stack: std.ArrayListUnmanaged(u32) = .empty,
    };

    const kinds = [_][]const u8{ "screen", "list", "tkscreen", "navigation", "tabs", "label", "image", "button", "switch", "segmented", "picker", "slider", "datepicker", "textfield", "textview", "stack", "alert", "photos" };

    pub fn deinit(f: *Fake) void {
        for (f.views.items) |*v| if (v.*) |*x| f.freeView(x);
        f.views.deinit(f.gpa);
        f.log.deinit(f.gpa);
        f.events.deinit(f.gpa);
    }

    fn freeView(f: *Fake, v: *View) void {
        for (v.props.items) |p| f.gpa.free(p);
        v.props.deinit(f.gpa);
        v.stack.deinit(f.gpa);
    }

    fn view(f: *Fake, word: []const u8) ?*View {
        const h = std.fmt.parseInt(u32, word, 10) catch return null;
        if (h == 0 or h > f.views.items.len) return null;
        if (f.views.items[h - 1]) |*v| return v;
        return null;
    }

    fn prop(v: *View, name: []const u8) ?[]const u8 {
        var i: usize = 0;
        while (i + 1 < v.props.items.len) : (i += 2) {
            if (std.mem.eql(u8, v.props.items[i], name)) return v.props.items[i + 1];
        }
        return null;
    }

    fn setProp(f: *Fake, v: *View, name: []const u8, value: []const u8) !void {
        var i: usize = 0;
        while (i + 1 < v.props.items.len) : (i += 2) {
            if (std.mem.eql(u8, v.props.items[i], name)) {
                const dup = try f.gpa.dupe(u8, value);
                f.gpa.free(v.props.items[i + 1]);
                v.props.items[i + 1] = dup;
                return;
            }
        }
        try v.props.ensureUnusedCapacity(f.gpa, 2);
        const n = try f.gpa.dupe(u8, name);
        errdefer f.gpa.free(n);
        const d = try f.gpa.dupe(u8, value);
        v.props.appendAssumeCapacity(n);
        v.props.appendAssumeCapacity(d);
    }

    /// Asks the script a question of the view `h`. The answer goes to
    /// `out`, which the caller frees.
    fn ask(f: *Fake, h: []const u8, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) void {
        const q = f.query orelse return;
        out.clearRetainingCapacity();
        const n = std.fmt.parseInt(u32, h, 10) catch return;
        _ = q.f(q.ctx, f.gpa, n, args, out);
    }

    fn askInt(f: *Fake, h: []const u8, args: []const []const u8, default: usize) usize {
        var out: std.ArrayListUnmanaged(u8) = .empty;
        defer out.deinit(f.gpa);
        f.ask(h, args, &out);
        return std.fmt.parseInt(usize, out.items, 10) catch default;
    }

    fn pushEvent(f: *Fake, h: u32, kind: event.NativeEvent) !void {
        try f.events.append(f.gpa, .{ .native = .{ .handle = h, .kind = kind } });
    }

    /// Runs one request: the result or the error message goes to `out`.
    pub fn request(f: *Fake, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        return f.run(gpa, args, out) catch |e| {
            out.clearRetainingCapacity();
            out.appendSlice(gpa, @errorName(e)) catch {};
            return false;
        };
    }

    fn fail(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), comptime fmt: []const u8, a: anytype) !bool {
        try out.print(gpa, fmt, a);
        return false;
    }

    fn run(f: *Fake, gpa: std.mem.Allocator, args_in: []const []const u8, out: *std.ArrayListUnmanaged(u8)) !bool {
        // The pixels of an image view are in the log and in the table as
        // `WxH@DENSITY`, or as `bad` for a word of no image.
        var size_buf: [48]u8 = undefined;
        var shown: [4][]const u8 = undefined;
        var args = args_in;
        // The fake does not draw: ztk::snapshot draws the Tk scene, and
        // the request is not in the log of the views.
        if (args.len == 1 and std.mem.eql(u8, args[0], "snapshot")) return true;
        if (args.len == 4 and std.mem.eql(u8, args[0], "set") and std.mem.eql(u8, args[2], "image") and args[3].len > 0) {
            @memcpy(&shown, args);
            shown[3] = if (plat.NativeImage.parse(args[3])) |im| try std.fmt.bufPrint(&size_buf, "{d}x{d}@{d}", .{ im.width, im.height, im.density }) else "bad";
            args = &shown;
        }
        for (args, 0..) |w, i| {
            if (i > 0) try f.log.append(f.gpa, ' ');
            try f.log.appendSlice(f.gpa, w);
        }
        try f.log.append(f.gpa, '\n');
        if (args.len == 0) return fail(gpa, out, "no request", .{});
        const op = args[0];
        const eql = std.mem.eql;
        if (eql(u8, op, "new")) {
            if (args.len < 2) return fail(gpa, out, "no kind", .{});
            const kind = for (kinds) |k| {
                if (eql(u8, k, args[1])) break k;
            } else return fail(gpa, out, "bad kind \"{s}\"", .{args[1]});
            if (eql(u8, f.ns, "android") and eql(u8, kind, "tkscreen"))
                return fail(gpa, out, "bad kind \"{s}\"", .{kind});
            var v: View = .{ .kind = kind };
            if (eql(u8, kind, "navigation")) {
                const root = if (args.len > 2) std.fmt.parseInt(u32, args[2], 10) catch 0 else 0;
                try v.stack.append(f.gpa, root);
            }
            try f.views.append(f.gpa, v);
            try out.print(gpa, "{d}", .{f.views.items.len});
            return true;
        }
        if (eql(u8, op, "root")) return true;
        if (eql(u8, op, "keepawake")) return keepAwake(&f.keep_awake, gpa, args, out);
        if (args.len < 2) return fail(gpa, out, "no handle", .{});
        const v = f.view(args[1]) orelse return fail(gpa, out, "no view \"{s}\"", .{args[1]});
        const h = std.fmt.parseInt(u32, args[1], 10) catch unreachable;
        if (eql(u8, op, "set") and args.len == 4) {
            try f.setProp(v, args[2], args[3]);
            return true;
        }
        if (eql(u8, op, "get") and args.len == 3) {
            try out.appendSlice(gpa, prop(v, args[2]) orelse "");
            return true;
        }
        // send HANDLE ?quiet?: the action of the control, as a tap; with
        // quiet the state changes and no event comes, because `invoke` runs
        // the command itself.
        if (eql(u8, op, "send") and (args.len == 2 or (args.len == 3 and eql(u8, args[2], "quiet")))) {
            if (eql(u8, v.kind, "switch")) {
                const on = prop(v, "on") orelse "0";
                try f.setProp(v, "on", if (eql(u8, on, "1")) "0" else "1");
            }
            if (args.len == 2) try f.pushEvent(h, .action);
            return true;
        }
        if (eql(u8, op, "push") and args.len == 3) {
            try v.stack.append(f.gpa, std.fmt.parseInt(u32, args[2], 10) catch 0);
            return true;
        }
        if (eql(u8, op, "pop")) {
            if (v.stack.items.len > 1) try f.pushEvent(v.stack.pop().?, .closed);
            return true;
        }
        var reply: std.ArrayListUnmanaged(u8) = .empty;
        defer reply.deinit(f.gpa);
        if (eql(u8, op, "reload")) {
            var buf: [2][16]u8 = undefined;
            const sections = f.askInt(args[1], &.{"sections"}, 1);
            for (0..sections) |s| {
                const sw = try std.fmt.bufPrint(&buf[0], "{d}", .{s});
                f.ask(args[1], &.{ "title", sw }, &reply);
                const rows = f.askInt(args[1], &.{ "rows", sw }, 0);
                for (0..rows) |r| {
                    const rw = try std.fmt.bufPrint(&buf[1], "{d}", .{r});
                    f.ask(args[1], &.{ "cell", sw, rw }, &reply);
                }
            }
            return true;
        }
        // insert and delete of rows (ztk#915): the count of the section,
        // and the cell of each new row, as a table asks after the change.
        if ((eql(u8, op, "insert") or eql(u8, op, "delete")) and args.len >= 3) {
            _ = f.askInt(args[1], &.{ "rows", args[2] }, 0);
            if (eql(u8, op, "insert")) for (args[3..]) |r| f.ask(args[1], &.{ "cell", args[2], r }, &reply);
            return true;
        }
        if (eql(u8, op, "select") and args.len == 4) {
            f.ask(args[1], &.{ "select", args[2], args[3] }, &reply);
            return true;
        }
        if (eql(u8, op, "swipe") and args.len == 5) {
            f.ask(args[1], &.{ "actions", args[2], args[3] }, &reply);
            f.ask(args[1], &.{ "swiped", args[2], args[3], args[4] }, &reply);
            return true;
        }
        if (eql(u8, op, "press") and args.len == 3) {
            f.ask(args[1], &.{ "button", args[2] }, &reply);
            return true;
        }
        if (eql(u8, op, "pick")) {
            const words = try f.gpa.alloc([]const u8, args.len - 1);
            defer f.gpa.free(words);
            words[0] = "picked";
            @memcpy(words[1..], args[2..]);
            f.ask(args[1], words, &reply);
            return true;
        }
        if (eql(u8, op, "search") and args.len == 3) {
            try f.setProp(v, "searchText", args[2]);
            f.ask(args[1], &.{ "search", args[2] }, &reply);
            return true;
        }
        if (eql(u8, op, "move") and args.len == 6) {
            f.ask(args[1], &.{ "move", args[2], args[3], args[4], args[5] }, &reply);
            return true;
        }
        if (eql(u8, op, "destroy")) {
            f.freeView(v);
            f.views.items[h - 1] = null;
            return true;
        }
        // add, tab, cell, button, present, focus, blur: the fake keeps no state of them.
        return true;
    }
};
