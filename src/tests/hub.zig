//! Tests of the hub of the apps of a process (hub.zig): two apps on one
//! headless backend, as a parent and the Tk of a child interpreter.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const App = @import("../app.zig").App;
const t = std.testing;

/// A second app on the backend and the hub of `h`.
const Second = struct {
    it: ztcl.Interp,
    app: *App,

    fn init(s: *Second, h: *Harness) !void {
        try s.it.init(h.gpa);
        errdefer s.it.deinit();
        s.it.disableJit();
        s.app = try App.init(h.gpa, &s.it, .{ .platform = h.head.platform(), .hub = h.app.hub, .animations = false, .ember = false, .app_name = "second" });
    }

    fn deinit(s: *Second) void {
        s.app.deinit();
        s.it.deinit();
    }

    fn eval(s: *Second, script: []const u8) ![]const u8 {
        const v = try s.it.eval(script);
        return s.it.str(v);
    }
};

test "hub: one app is alone in its hub" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
}

test "hub: an event goes to the app of its window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var s: Second = undefined;
    try s.init(&h);
    defer s.deinit();
    try t.expectEqual(@as(usize, 2), h.app.hub.apps.items.len);
    _ = try h.eval("bind . <Key> {set k first}; focus -force .; update");
    _ = try s.eval("bind . <Key> {set k %K}; focus -force .; update");
    try h.head.press(s.app.window.?, "a");
    // The first app polls the backend and gives the event to the second.
    _ = try h.eval("update");
    _ = try s.eval("update");
    try t.expectEqualStrings("a", try s.eval("set k"));
    try t.expectEqualStrings("0", try h.eval("info exists k"));
}

test "hub: a wait of one app runs the timers of the other" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var s: Second = undefined;
    try s.init(&h);
    defer s.deinit();
    _ = try s.eval("after 10 {set y 1}");
    _ = try h.eval("after 30 {set x 1}; vwait x");
    try t.expectEqualStrings("1", try s.eval("set y"));
    // The second app leaves the hub when it ends.
}

test "hub: an app that ends leaves the hub" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var s: Second = undefined;
    try s.init(&h);
    s.deinit();
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    _ = try h.eval("update");
}
