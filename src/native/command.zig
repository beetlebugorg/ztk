//! The commands of the native views of a phone (docs/dev/native-mobile-ui.md).
//!
//! Two layers make the API. The low-level command `ztk::ios::_view`, or
//! `ztk::android::_view` on Android, passes each request as a list of
//! words to `Platform.native`, and the backend checks each word against
//! its fixed tables of kinds and properties (`platform/ios/views/`,
//! `platform/android/views/`). A request names a view by its handle, a
//! positive integer. The TclOO classes of `native/ios/` wrap the handles,
//! keep the `-command` scripts, and free a view at `destroy`;
//! docs/commands/ios/ and docs/commands/android/ are their reference.
//!
//! The two platforms have the same classes, options, and requests, so
//! Android loads the scripts of `native/ios/` with the namespace
//! `ztk::android` in place of `ztk::ios`. A script for both has one UI
//! file for each platform, and each file uses the names of the other.
//!
//! A question of a view, such as the number of rows of a list, needs its
//! answer at once: `answer` runs `::ztk::ios::_query HANDLE WORD ...` and
//! gives the result to the backend. An error goes to `bgerror`, and the
//! view uses its default.
//!
//! An event of a view comes from the backend as a `native` event with
//! the handle and the kind. The core calls `App.on_native`, which this
//! file sets, and `handleEvent` runs `::ztk::ios::_event` (or
//! `::ztk::android::_event`) in the global frame, as a binding of Tk
//! runs. The classes find the object of the handle and run its `-command`.
//!
//! The paths of the files of a request `pick` and of the answer
//! `picked` change between the script and the host (`scriptpaths.zig`).
//!
//! The namespace exists only with a backend that has native views, so a
//! script on a desktop finds no `ztk::ios` or `ztk::android` command and
//! checks `namespace exists ztk::ios`. The target gives the namespace. On
//! a desktop, the fake native views of the headless backend give it for a
//! test (`Platform.fake_native`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const paths = @import("../scriptpaths.zig");
const Value = ztcl.Value;
const App = @import("../app.zig").App;
const event = @import("../base/event.zig");
const NativeImage = @import("../platform/platform.zig").NativeImage;

/// The namespace of the native views of this target, or empty for a
/// target with none.
const os_name: []const u8 = if (builtin.target.os.tag == .ios) "ios" else if (builtin.target.abi.isAndroid()) "android" else "";

/// The scripts of the classes, in the order of their load: each
/// file uses the classes of the files before it.
const ios_library = [_][]const u8{
    @embedFile("ios/object.tcl"),
    @embedFile("ios/controls.tcl"),
    @embedFile("ios/container.tcl"),
    @embedFile("ios/screen.tcl"),
    @embedFile("ios/navigation.tcl"),
    @embedFile("ios/list.tcl"),
    @embedFile("ios/alert.tcl"),
    @embedFile("ios/photos.tcl"),
    @embedFile("ios/tabs.tcl"),
    @embedFile("ios/tkscreen.tcl"),
    @embedFile("ios/app.tcl"),
};

/// Registers the low-level command and loads the classes, when the
/// backend has native views.
pub fn register(app: *App) !void {
    if (app.platform.vtable.native == null) return;
    // The browser build has no file layer for the paths of `pick`, so it
    // gets no native views, also no fake ones.
    if (comptime builtin.target.cpu.arch.isWasm()) return;
    const ns = if (comptime os_name.len > 0) os_name else app.platform.fake_native;
    if (ns.len == 0) return;
    app.native_ns = ns;
    const it = app.it;
    // The interpreter keeps the name, so it is a literal.
    try it.register(if (std.mem.eql(u8, ns, "ios")) "ztk::ios::_view" else "ztk::android::_view", cmdView);
    app.on_native = handleEvent;
    if (app.platform.vtable.nativeQuery) |f| f(app.platform.ptr, .{ .f = answer, .ctx = app });
    for (ios_library) |script| {
        const text = try forOs(app.gpa, script, ns);
        defer app.gpa.free(text);
        _ = it.eval(text) catch @panic("a script of src/native/ios/ failed");
    }
}

/// `ztk::ios::_view WORD ?WORD ...?`: one request of the backend. The
/// result is the text of the backend, or its error.
fn cmdView(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::{s}::_view request ?arg ...?\"", .{app.native_ns});
    const f = app.platform.vtable.native.?;
    const words = try it.alloc().alloc([]const u8, argv.len - 1);
    for (argv[1..], 0..) |v, i| words[i] = try it.str(v);
    // The files of a pick are paths of the host for the backend.
    if (std.mem.eql(u8, words[0], "pick") and words.len > 2) {
        for (words[2..]) |*w| w.* = try paths.toHost(it, w.*);
    }
    // The photo of an image view goes to the backend as its pixels.
    if (std.mem.eql(u8, words[0], "set") and words.len == 4 and std.mem.eql(u8, words[2], "image") and words[3].len > 0) {
        const p = app.images.find(words[3]) orelse return it.fail("image \"{s}\" doesn't exist", .{words[3]});
        if (p.width == 0 or p.height == 0) return it.fail("image \"{s}\" is empty", .{words[3]});
        words[3] = NativeImage.encode(it.alloc(), p.width, p.height, p.density, p.pixels) catch return error.OutOfMemory;
    }
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(app.gpa);
    const ok = f(app.platform.ptr, app.gpa, words, &out);
    if (!ok) return it.fail("{s}", .{out.items});
    return .{ .str = try it.alloc().dupe(u8, out.items) };
}

/// Answers a question of a native view with the result of
/// `::ztk::ios::_query HANDLE WORD ...`, run in the global frame.
fn answer(ctx: *anyopaque, gpa: std.mem.Allocator, handle: u32, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    const app: *App = @ptrCast(@alignCast(ctx));
    const it = app.it;
    const words = it.alloc().alloc(Value, args.len + 2) catch return false;
    var num: [16]u8 = undefined;
    words[0] = .{ .str = std.fmt.allocPrint(it.alloc(), "::ztk::{s}::_query", .{app.native_ns}) catch return false };
    words[1] = .{ .str = std.fmt.bufPrint(&num, "{d}", .{handle}) catch return false };
    // Copies in the memory of the interpreter: the views free their text,
    // such as the paths of a pick, and a script can keep each word.
    for (args, 0..) |a, i| words[i + 2] = .{ .str = it.alloc().dupe(u8, a) catch return false };
    // The files of a pick are paths of the script.
    if (args.len > 1 and std.mem.eql(u8, args[0], "picked")) {
        for (args[1..], 0..) |a, i| words[i + 3] = .{ .str = it.alloc().dupe(u8, paths.toScript(it, a) catch return false) catch return false };
    }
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
    const v = it.callWords(words) catch |e| {
        app.backgroundError(e);
        return false;
    };
    out.appendSlice(gpa, it.str(v) catch return false) catch return false;
    return true;
}

/// Runs `::ztk::ios::_event HANDLE KIND` for an event of a native view.
fn handleEvent(app: *App, handle: u32, kind: event.NativeEvent) void {
    var buf: [64]u8 = undefined;
    const script = std.fmt.bufPrint(&buf, "::ztk::{s}::_event {d} {s}", .{ app.native_ns, handle, @tagName(kind) }) catch return;
    app.callback(script);
}

/// A script of `native/ios/` for this target: the names of `ztk::ios` and
/// the error codes `ZTK IOS` become those of the target.
fn forOs(gpa: std.mem.Allocator, script: []const u8, ns: []const u8) ![]u8 {
    if (std.mem.eql(u8, ns, "ios")) return gpa.dupe(u8, script);
    return rename(gpa, script);
}

fn rename(gpa: std.mem.Allocator, script: []const u8) ![]u8 {
    const a = try std.mem.replaceOwned(u8, gpa, script, "ztk::ios", "ztk::android");
    defer gpa.free(a);
    return std.mem.replaceOwned(u8, gpa, a, "ZTK IOS", "ZTK ANDROID");
}

test "native: the scripts of iOS name the namespace and the errors of Android" {
    const a = std.testing.allocator;
    const r = try rename(a, "proc ztk::ios::app {} {error {ZTK IOS NONAV}}");
    defer a.free(r);
    try std.testing.expectEqualStrings("proc ztk::android::app {} {error {ZTK ANDROID NONAV}}", r);
}
