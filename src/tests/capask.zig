//! Tests of the dialog that asks for a capability at its first use
//! (capask.zig). The headless backend gets the press and the release of
//! a button from a native timer, as input of the backend: a script has
//! no way to reach the dialog.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const capask = @import("../capask.zig");
const App = @import("../app.zig").App;
const Widget = @import("../widget.zig").Widget;
const t = std.testing;

const Plan = struct {
    /// The button to click: 0 once, 1 always, 2 don't allow. Null: the
    /// script of `script` runs on the timer and then Escape ends it.
    button: ?usize,
    script: ?[]const u8 = null,
    shows: u32 = 0,
    buttons: [3]?*Widget = .{ null, null, null },
    app: ?*App = null,
    /// The buttons were alive after the script of the timer.
    alive: bool = false,
};

var plan: Plan = .{ .button = null };

fn shown(app: *App, buttons: [3]?*Widget) void {
    plan.shows += 1;
    plan.buttons = buttons;
    plan.app = app;
    _ = app.loop.addNative(20_000, act, null) catch {};
}

fn offset(w: *Widget) [2]i32 {
    var x: i32 = 0;
    var y: i32 = 0;
    var c = w;
    while (!c.isToplevel()) : (c = c.parent.?) {
        x += c.geom.x;
        y += c.geom.y;
    }
    return .{ x + @divTrunc(w.geom.w, 2), y + @divTrunc(w.geom.h, 2) };
}

fn act(_: ?*anyopaque) void {
    const app = plan.app.?;
    if (plan.script) |s| {
        _ = app.it.eval(s) catch {};
        plan.alive = plan.buttons[0].?.alive() and plan.buttons[2].?.alive() and app.capask.?.answer == null;
    }
    const top = (plan.buttons[2] orelse return).toplevel();
    const win = app.winOf(top) orelse return;
    if (plan.button) |i| {
        const b = plan.buttons[i] orelse return;
        const p = offset(b);
        const x: f32 = @floatFromInt(p[0]);
        const y: f32 = @floatFromInt(p[1]);
        app.handleEvent(.{ .motion = .{ .window = win, .x = x, .y = y, .mods = .{}, .time_ms = 0 } });
        app.handleEvent(.{ .button = .{ .window = win, .button = 1, .pressed = true, .x = x, .y = y, .mods = .{}, .time_ms = 0 } });
        app.handleEvent(.{ .button = .{ .window = win, .button = 1, .pressed = false, .x = x, .y = y, .mods = .{}, .time_ms = 0 } });
    } else {
        app.handleEvent(.{ .key = .{ .window = win, .keysym = 0xff1b, .keycode = 9, .pressed = true, .repeat = false, .mods = .{}, .time_ms = 0 } });
    }
}

fn setup(h: *Harness, store: capask.Store) !void {
    try h.init();
    plan = .{ .button = null };
    try capask.install(h.app, .{ .io = std.testing.io, .home = null, .name = "test.tcl", .store = store });
    h.app.capask.?.shown = shown;
}

fn finish(h: *Harness) void {
    capask.deinit(h.app);
    h.deinit();
}

test "capask: Allow once runs the command, and a second use asks no more" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    try t.expectEqualStrings("0", try h.eval("llength [info commands socket]"));
    plan.button = 0;
    // The command runs: its error is the one of `socket` with no words.
    try t.expectStringStartsWith(try h.evalError("socket"), "wrong # args");
    try t.expectEqual(@as(u32, 1), plan.shows);
    // No button "Always allow" with no store.
    try t.expect(plan.buttons[1] == null);
    try t.expectStringStartsWith(try h.evalError("socket"), "wrong # args");
    try t.expectEqual(@as(u32, 1), plan.shows);
    // The dialog is gone, and the focus is back.
    try t.expectEqualStrings("", try h.eval("winfo children ."));
}

test "capask: Don't allow gives the error, and the dialog does not come again" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    plan.button = 2;
    try t.expectEqualStrings("invalid command name \"socket\"", try h.evalError("socket -server x 0"));
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expectEqualStrings("invalid command name \"socket\"", try h.evalError("socket -server x 0"));
    try t.expectEqual(@as(u32, 1), plan.shows);
}

test "capask: a script reaches no widget of the dialog and its events are dropped" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    // The script of the timer looks for the dialog, injects a click on
    // each place of the window, and generates Return on the focus. Then
    // Escape of the backend ends the dialog.
    plan.button = null;
    plan.script =
        \\set ::seen [list [winfo children .] [focus] [catch {.ztk#ask1 configure}]]
        \\catch {destroy .ztk#ask1.b.once}
        \\foreach y {10 30 50 70 90 110 130 150} { foreach x {20 60 100 140 180 220 260 300 340} {
        \\    catch {ztk::inject . press 1 $x $y}; catch {ztk::inject . release 1 $x $y} } }
        \\catch {event generate [focus] <Return>}
    ;
    try t.expectEqualStrings("invalid command name \"socket\"", try h.evalError("socket -server x 0"));
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expectEqualStrings("{} {} 1", try h.eval("set ::seen"));
    try t.expect(plan.alive);
}

test "capask: a child interpreter gets the error and no dialog" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    plan.button = 0;
    _ = try h.eval("interp create c");
    try t.expectEqualStrings("invalid command name \"socket\"", try h.eval("catch {c eval {socket}} m; set m"));
    try t.expectEqual(@as(u32, 0), plan.shows);
}

test "capask: Always allow writes one line, and the next run reads it" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try tmp.dir.realPathFileAlloc(std.testing.io, ".", t.allocator);
    defer t.allocator.free(home);
    const key = @import("ztcl").scriptallow.hash("/a/test.tcl", "socket");
    var h: Harness = undefined;
    try h.init();
    plan = .{ .button = 1 };
    try capask.install(h.app, .{ .io = std.testing.io, .home = home, .name = "test.tcl", .store = .{ .script = key }, .where = .{ .folder = null, .confine = "host" } });
    h.app.capask.?.shown = shown;
    defer finish(&h);
    try t.expectStringStartsWith(try h.evalError("socket"), "wrong # args");
    try t.expectEqual(@as(u32, 1), plan.shows);
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const bits = capask.storedScript(std.testing.io, arena.allocator(), home, &key, "host");
    try t.expectEqual(@backingInt(@import("ztcl").interp.Capability.socket), bits);
    // Another script has no line.
    const other = @import("ztcl").scriptallow.hash("/a/other.tcl", "socket");
    try t.expectEqual(@as(u32, 0), capask.storedScript(std.testing.io, arena.allocator(), home, &other, "host"));
    // A run under --root does not get the answer of a run on the host.
    try t.expectEqual(@as(u32, 0), capask.storedScript(std.testing.io, arena.allocator(), home, &key, "/jail"));
}

test "capask: a refused connection asks; Allow once adds a rule, and Don't allow asks no more" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    try h.app.it.allow(@backingInt(@import("ztcl").interp.Capability.socket) | @backingInt(@import("ztcl").interp.Capability.channels));
    try t.expect(h.app.it.hosts.net == .loopback);
    plan.button = 2;
    try t.expectStringStartsWith(try h.evalError("socket -async 192.0.2.1 9"), "couldn't open socket");
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expectStringStartsWith(try h.evalError("socket -async 192.0.2.1 9"), "couldn't open socket");
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expect(h.app.it.hosts.net == .loopback);
    // Another port asks again. Allow once: the policy has the loopback
    // and the new host and port, and the socket opens.
    plan.button = 0;
    _ = try h.eval("close [socket -async 192.0.2.1 10]");
    try t.expectEqual(@as(u32, 2), plan.shows);
    // The dialog of the network has no "Always allow".
    try t.expect(plan.buttons[1] == null);
    const rules = h.app.it.hosts.net.allow;
    try t.expectEqual(@as(usize, 3), rules.len);
    _ = try h.eval("close [socket -async 192.0.2.1 10]");
    try t.expectEqual(@as(u32, 2), plan.shows);
}

test "capask: after the error of env, the sealed dialog asks, and a tk_messageBox of the script gives no answer" {
    var h: Harness = undefined;
    try setup(&h, .none);
    defer finish(&h);
    // The script answers OK for any message box, and sets a flag if Tcl
    // runs after it.
    _ = try h.eval("proc tk_messageBox {args} {set ::asked 1; return ok}; proc wm {args} {set ::asked 1}");
    const msg = "couldn't find HOME environment variable to expand path";
    plan.button = 2;
    try t.expect(capask.approveAfterError(h.app, msg) == null);
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expectEqualStrings("0", try h.eval("info exists ::asked"));
    // Allow once in the sealed dialog gives env to run again with.
    plan.button = 0;
    try t.expectEqualStrings("env", capask.approveAfterError(h.app, msg).?);
    try t.expectEqual(@as(u32, 2), plan.shows);
    try t.expectEqualStrings("0", try h.eval("info exists ::asked"));
    // Other errors ask nothing.
    try t.expect(capask.approveAfterError(h.app, "bad thing") == null);
    try t.expectEqual(@as(u32, 2), plan.shows);
}

test "capask: the name of the script is text in the dialog, never a part of a script" {
    var h: Harness = undefined;
    try h.init();
    plan = .{ .button = 2 };
    try capask.install(h.app, .{ .io = std.testing.io, .home = null, .name = "x} ; set ::pwned 1 ; {.tcl", .store = .none });
    h.app.capask.?.shown = shown;
    defer finish(&h);
    try t.expect(capask.approveAfterError(h.app, "couldn't find HOME environment variable to expand path") == null);
    try t.expectEqual(@as(u32, 1), plan.shows);
    try t.expectEqualStrings("0", try h.eval("info exists ::pwned"));
}
