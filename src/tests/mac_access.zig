//! Tests of the elements of the accessibility API of macOS
//! (`platform/macos/access.zig`) for the widgets of Tk and ttk: the role,
//! the label, and the enabled state of each element (ztk#1227). A plain
//! `NSView` with no window stands for the view of a window: the resolver
//! of the test gives it the nodes of a window of the headless backend, so
//! the test opens no window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../sys/objc.zig");
const access = @import("../platform/macos/access.zig");
const plat = @import("../platform/platform.zig");
const a11y = @import("../a11y.zig");
const shared = @import("a11y.zig");
const Harness = @import("../testing.zig").Harness;
const App = @import("../app.zig").App;
const t = std.testing;

const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

var harness: ?*Harness = null;
var test_view: ?Id = null;

fn collect(ctx: *anyopaque, _: *plat.Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
    const app: *App = @ptrCast(@alignCast(ctx));
    a11y.collect(gpa, app.root.?, out) catch out.clearRetainingCapacity();
}

// The cache of the elements in access.zig lives for the process, so the
// context takes the C allocator, not the testing one.
fn resolveTest(view: Id) ?access.Ctx {
    const h = harness orelse return null;
    if (view != test_view) return null;
    return .{ .win = h.win, .hook = .{ .ctx = h.app, .call = collect }, .gpa = std.heap.c_allocator };
}

const Element = struct { role: []const u8, label: []const u8, help: []const u8, enabled: bool };

/// The element of the node of `path` in the list of the view, or null.
fn elementOf(list: Id, path: []const u8) ?Element {
    const want = @as(usize, @truncate(a11y.idOf(path))) | 1;
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, list, "count", .{});
    for (0..n) |i| {
        const e = objc.call(fn (Id, Sel, usize) callconv(.c) Id, list, "objectAtIndex:", .{i});
        if (@intFromPtr(objc.getData(e)) != want) continue;
        const r = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "accessibilityRole", .{});
        const l = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "accessibilityLabel", .{});
        const d = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "accessibilityHelp", .{});
        return .{
            .role = if (r) |s| objc.utf8(s) else "",
            .label = if (l) |s| objc.utf8(s) else "",
            .help = if (d) |s| objc.utf8(s) else "",
            .enabled = objc.call(fn (Id, Sel) callconv(.c) bool, e, "isAccessibilityEnabled", .{}),
        };
    }
    return null;
}

// The role of each widget for VoiceOver, by the command of the widget.
// A frame, a panedwindow, and a ttk::frame have no text: a plain group
// gives no element. The check below keeps the rows in the order of
// `shared.widgets`, so a widget added there needs its row here.
const roles = [_]struct { []const u8, []const u8 }{
    .{ "button", "AXButton" },
    .{ "checkbutton", "AXCheckBox" },
    .{ "radiobutton", "AXRadioButton" },
    .{ "label", "AXStaticText" },
    .{ "message", "AXStaticText" },
    .{ "menubutton", "AXButton" },
    .{ "labelframe", "AXGroup" },
    .{ "frame", "" },
    .{ "entry", "AXTextField" },
    .{ "spinbox", "AXIncrementor" },
    .{ "scale", "AXSlider" },
    .{ "scrollbar", "AXScrollBar" },
    .{ "listbox", "AXList" },
    .{ "text", "AXTextArea" },
    .{ "canvas", "AXGroup" },
    .{ "panedwindow", "" },
    .{ "ttk::button", "AXButton" },
    .{ "ttk::checkbutton", "AXCheckBox" },
    .{ "ttk::radiobutton", "AXRadioButton" },
    .{ "ttk::label", "AXStaticText" },
    .{ "ttk::menubutton", "AXButton" },
    .{ "ttk::labelframe", "AXGroup" },
    .{ "ttk::frame", "" },
    .{ "ttk::entry", "AXTextField" },
    .{ "ttk::spinbox", "AXIncrementor" },
    .{ "ttk::combobox", "AXComboBox" },
    .{ "ttk::scale", "AXSlider" },
    .{ "ttk::scrollbar", "AXScrollBar" },
    .{ "ttk::progressbar", "AXProgressIndicator" },
    .{ "ttk::notebook", "AXTabGroup" },
    .{ "ttk::treeview", "AXOutline" },
    .{ "ttk::separator", "AXSplitter" },
    .{ "ttk::panedwindow", "" },
};

comptime {
    std.debug.assert(roles.len == shared.widgets.len);
    for (roles, shared.widgets) |r, wd| {
        if (!std.mem.eql(u8, r[0], wd.cmd)) @compileError("the row of " ++ r[0] ++ " is not the row of " ++ wd.cmd);
    }
}

test "mac access: each widget has its role, its label, and its enabled state" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try shared.makeWidgets(&h);

    const pool = objc.Pool.push();
    defer pool.pop();
    const view = objc.new(objc.class("NSView").?);
    defer objc.release(view);
    harness = &h;
    test_view = view;
    const old = access.resolve;
    access.resolve = resolveTest;
    defer {
        access.forget(view);
        access.resolve = old;
        harness = null;
        test_view = null;
    }

    var buf: [16]u8 = undefined;
    var bad: u32 = 0;
    var list = access.children(view) orelse return error.NoList;
    for (shared.widgets, roles, 0..) |wd, row, i| {
        const want = row[1];
        const path = try std.fmt.bufPrint(&buf, ".w{d}", .{i});
        const e = elementOf(list, path) orelse {
            if (want.len > 0) {
                std.debug.print("{s}: no element\n", .{wd.cmd});
                bad += 1;
            }
            continue;
        };
        if (want.len == 0) {
            std.debug.print("{s}: an element, wants none\n", .{wd.cmd});
            bad += 1;
            continue;
        }
        if (!std.mem.eql(u8, e.role, want)) {
            std.debug.print("{s}: role {s}, wants {s}\n", .{ wd.cmd, e.role, want });
            bad += 1;
        }
        var lbuf: [16]u8 = undefined;
        if (wd.text and !std.mem.eql(u8, e.label, try std.fmt.bufPrint(&lbuf, "T{d}", .{i}))) {
            std.debug.print("{s}: label \"{s}\"\n", .{ wd.cmd, e.label });
            bad += 1;
        }
        if (!e.enabled) {
            std.debug.print("{s}: not enabled\n", .{wd.cmd});
            bad += 1;
        }
    }
    try t.expectEqual(@as(u32, 0), bad);

    // A disabled widget gives an element that is not enabled.
    _ = try h.eval(".w0 configure -state disabled; .w16 state disabled; .w23 state disabled; update");
    list = access.children(view) orelse return error.NoList;
    for ([_][]const u8{ ".w0", ".w16", ".w23" }) |path| {
        const e = elementOf(list, path) orelse return error.NoElement;
        try t.expect(!e.enabled);
    }
    try t.expect(elementOf(list, ".w1").?.enabled);

    // The description of `ztk::accessible` is the help text.
    _ = try h.eval("ztk::accessible .w1 -description {Not connected}; update");
    list = access.children(view) orelse return error.NoList;
    try t.expectEqualStrings("Not connected", elementOf(list, ".w1").?.help);
    try t.expectEqualStrings("", elementOf(list, ".w2").?.help);
}
