//! The commands of the native views of a phone (docs/dev/native-mobile-ui.md).
//!
//! Two layers make the API. The low-level command `ztk::ios::_view`
//! passes each request as a list of words to `Platform.native`, and the
//! backend checks each word against its fixed tables of kinds and
//! properties (`platform/ios/views/`). A request names a view by its
//! handle, a positive integer. The TclOO classes of `native/ios/` wrap
//! the handles, keep the `-command` scripts, and free a view at
//! `destroy`; docs/commands/ios.md is their reference.
//!
//! A question of a view, such as the number of rows of a list, needs its
//! answer at once: `answer` runs `::ztk::ios::_query HANDLE WORD ...` and
//! gives the result to the backend. An error goes to `bgerror`, and the
//! view uses its default.
//!
//! An event of a view comes from the backend as a `native` event with
//! the handle and the kind. The core calls `App.on_native`, which this
//! file sets, and `handleEvent` runs `::ztk::ios::_event` in the global
//! frame, as a binding of Tk runs. The classes find the object of the
//! handle and run its `-command`.
//!
//! The namespace exists only with a backend that has native views, so a
//! script on a desktop finds no `ztk::ios` command and checks
//! `namespace exists ztk::ios`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const App = @import("../app.zig").App;
const event = @import("../base/event.zig");

/// The scripts of the classes of iOS, in the order of their load: each
/// file uses the classes of the files before it.
const ios_library = [_][]const u8{
    @embedFile("ios/object.tcl"),
    @embedFile("ios/controls.tcl"),
    @embedFile("ios/container.tcl"),
    @embedFile("ios/screen.tcl"),
    @embedFile("ios/navigation.tcl"),
    @embedFile("ios/list.tcl"),
    @embedFile("ios/alert.tcl"),
    @embedFile("ios/app.tcl"),
};

/// Registers the low-level command and loads the classes, when the
/// backend has native views.
pub fn register(app: *App) !void {
    if (app.platform.vtable.native == null) return;
    // Android gets its namespace and its classes with its backend.
    if (comptime builtin.target.os.tag != .ios) return;
    const it = app.it;
    try it.register("ztk::ios::_view", cmdView);
    app.on_native = handleEvent;
    if (app.platform.vtable.nativeQuery) |f| f(app.platform.ptr, .{ .f = answer, .ctx = app });
    for (ios_library) |script| {
        _ = it.eval(script) catch @panic("a script of src/native/ios/ failed");
    }
}

/// `ztk::ios::_view WORD ?WORD ...?`: one request of the backend. The
/// result is the text of the backend, or its error.
fn cmdView(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::ios::_view request ?arg ...?");
    const f = app.platform.vtable.native.?;
    var words: [8][]const u8 = undefined;
    if (argv.len - 1 > words.len) return it.fail("too many words in a request of ztk::ios::_view", .{});
    for (argv[1..], 0..) |v, i| words[i] = try it.str(v);
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(app.gpa);
    const ok = f(app.platform.ptr, app.gpa, words[0 .. argv.len - 1], &out);
    if (!ok) return it.fail("{s}", .{out.items});
    return .{ .str = try it.alloc().dupe(u8, out.items) };
}

/// Answers a question of a native view with the result of
/// `::ztk::ios::_query HANDLE WORD ...`, run in the global frame.
fn answer(ctx: *anyopaque, gpa: std.mem.Allocator, handle: u32, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    const app: *App = @ptrCast(@alignCast(ctx));
    const it = app.it;
    var words: [10]Value = undefined;
    if (args.len + 2 > words.len) return false;
    var num: [16]u8 = undefined;
    words[0] = .{ .str = "::ztk::ios::_query" };
    words[1] = .{ .str = std.fmt.bufPrint(&num, "{d}", .{handle}) catch return false };
    for (args, 0..) |a, i| words[i + 2] = .{ .str = a };
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    const saved_result = it.result;
    it.frame = &it.global;
    it.ns = "";
    app.enter();
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
        it.result = saved_result;
        app.leave();
    }
    const v = it.callWords(words[0 .. args.len + 2]) catch |e| {
        app.backgroundError(e);
        return false;
    };
    out.appendSlice(gpa, it.str(v) catch return false) catch return false;
    return true;
}

/// Runs `::ztk::ios::_event HANDLE KIND` for an event of a native view.
fn handleEvent(app: *App, handle: u32, kind: event.NativeEvent) void {
    var buf: [64]u8 = undefined;
    const script = std.fmt.bufPrint(&buf, "::ztk::ios::_event {d} {s}", .{ handle, @tagName(kind) }) catch return;
    app.callback(script);
}
