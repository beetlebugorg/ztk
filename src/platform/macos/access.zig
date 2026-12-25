//! VoiceOver and the accessibility API of macOS for the Tk widgets of a
//! window (`a11y.zig`, ztk#320).
//!
//! ztk draws its own widgets, so VoiceOver and the other clients of the
//! accessibility API of macOS see no element in the view of a window
//! until the view gives a list. The view of the AppKit backend answers
//! `accessibilityChildren` with an element for each node of the core
//! (`Platform.AccessTree`) that has a role and is no plain group; the
//! window itself is the view. The list is flat, in the order of the widget
//! tree.
//!
//! An element is an object of the run-time class `ZtkMacAccessElement`, a
//! subclass of `NSAccessibilityElement`. The view keeps one element for
//! each node id while the node lives, so VoiceOver keeps its place on an
//! element across the changes of the window; each call of
//! `accessibilityChildren` sets the role, the label, the value, and the
//! frame again, and drops the elements of the nodes that are gone. The
//! frame is the rectangle of the node in the space of the view with its
//! origin at the bottom left, as AppKit reads it also for a flipped view.
//! `accessibilityPerformPress` runs the main action of the node:
//! the press of a button, a check box, or a radio button.
//!
//! VoiceOver follows the keyboard focus of Tk (`focus`), and while it runs,
//! a change of the nodes after a frame posts a layout change
//! (`afterFrame`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const plat = @import("../platform.zig");
const shared = @import("../apple/access.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const Window = plat.Window;

extern "AppKit" const NSAccessibilityFocusedUIElementChangedNotification: Id;
extern "AppKit" const NSAccessibilityLayoutChangedNotification: Id;
extern "AppKit" fn NSAccessibilityPostNotification(element: Id, notification: Id) void;
extern "AppKit" const NSAccessibilityAnnouncementRequestedNotification: Id;
extern "AppKit" const NSAccessibilityAnnouncementKey: Id;
extern "AppKit" const NSAccessibilityPriorityKey: Id;
extern "AppKit" fn NSAccessibilityPostNotificationWithUserInfo(element: Id, notification: Id, info: Id) void;

/// What a view needs for its elements: its window, the hook of the core,
/// and the allocator of the backend.
pub const Ctx = struct {
    win: *Window,
    hook: plat.AccessTree,
    gpa: std.mem.Allocator,
};

/// Gives the context of a view, or null with no hook. The AppKit backend
/// sets it at its start.
pub var resolve: ?*const fn (view: Id) ?Ctx = null;

/// The element of each node id, +1 each. One app has few windows, so the
/// key mixes the address of the view into the id.
var cache: std.AutoHashMapUnmanaged(u64, Id) = .empty;

const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// The role of the accessibility API of macOS for a role of `a11y.zig`.
/// A tree is an outline, as NSOutlineView; a separator is a splitter, as
/// WebKit gives a rule between parts; a canvas, which draws its own items,
/// is a group.
pub fn role(r: []const u8) [*:0]const u8 {
    const table = .{
        .{ "button", "AXButton" },
        .{ "check box", "AXCheckBox" },
        .{ "radio button", "AXRadioButton" },
        .{ "label", "AXStaticText" },
        .{ "text field", "AXTextField" },
        .{ "text area", "AXTextArea" },
        .{ "terminal", "AXTextArea" },
        .{ "spin button", "AXIncrementor" },
        .{ "combo box", "AXComboBox" },
        .{ "slider", "AXSlider" },
        .{ "listbox", "AXList" },
        .{ "tablist", "AXTabGroup" },
        .{ "scroll bar", "AXScrollBar" },
        .{ "progress bar", "AXProgressIndicator" },
        .{ "tree", "AXOutline" },
        .{ "separator", "AXSplitter" },
        .{ "menu", "AXMenu" },
        .{ "group", "AXGroup" },
        .{ "canvas", "AXGroup" },
        .{ "window", "AXWindow" },
    };
    inline for (table) |row| if (eql(r, row[0])) return row[1];
    return "AXUnknown";
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn elementClass() Class {
    if (objc.class("ZtkMacAccessElement")) |c| return c;
    const b = objc.ClassBuilder.begin("NSAccessibilityElement", "ZtkMacAccessElement").?;
    b.method("accessibilityPerformPress", @ptrCast(&onPress), "c@:");
    return b.finish();
}

/// The elements of the nodes of a view, autoreleased, or null.
pub fn children(view: Id) ?Id {
    const f = resolve orelse return null;
    const c = f(view) orelse return null;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    const array = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    var live: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer live.deinit(c.gpa);
    for (nodes.items) |n| {
        if (!shared.isElement(n)) continue;
        const key = shared.keyOf(view, n.id);
        live.put(c.gpa, key, {}) catch {};
        const e = element(view, key, n.id, c.gpa) orelse continue;
        update(view, e, c, n);
        objc.call(fn (Id, Sel, Id) callconv(.c) void, array, "addObject:", .{e});
    }
    // The elements of the nodes that are gone, of this view.
    var it = cache.iterator();
    var gone: std.ArrayListUnmanaged(u64) = .empty;
    defer gone.deinit(c.gpa);
    while (it.next()) |kv| {
        const parent = objc.call(fn (Id, Sel) callconv(.c) ?Id, kv.value_ptr.*, "accessibilityParent", .{});
        if (parent == view and !live.contains(kv.key_ptr.*)) gone.append(c.gpa, kv.key_ptr.*) catch {};
    }
    for (gone.items) |k| if (cache.fetchRemove(k)) |kv| objc.release(kv.value);
    return array;
}

/// The cached element of a node, or a new one.
fn element(view: Id, key: u64, id: u64, gpa: std.mem.Allocator) ?Id {
    if (cache.get(key)) |e| return e;
    const e = objc.new(elementClass());
    objc.setData(e, @ptrFromInt(@as(usize, @truncate(id)) | 1));
    objc.call(fn (Id, Sel, Id) callconv(.c) void, e, "setAccessibilityParent:", .{view});
    cache.put(gpa, key, e) catch {
        objc.release(e);
        return null;
    };
    return e;
}

fn update(view: Id, e: Id, c: Ctx, n: plat.AccessNode) void {
    setString(e, "setAccessibilityRole:", std.mem.span(role(n.role)));
    setString(e, "setAccessibilityLabel:", n.name);
    // The help text (`AXHelp`), which VoiceOver says after the name.
    setString(e, "setAccessibilityHelp:", n.description);
    objc.call(fn (Id, Sel, bool) callconv(.c) void, e, "setAccessibilityEnabled:", .{!n.disabled});
    if (eql(n.role, "check box") or eql(n.role, "radio button")) {
        const num = objc.call(fn (Class, Sel, isize) callconv(.c) Id, objc.class("NSNumber").?, "numberWithInteger:", .{@as(isize, @intFromBool(n.selected))});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, e, "setAccessibilityValue:", .{num});
    } else if (c.hook.value) |value| if (value(c.hook.ctx, c.win, n.id, c.gpa)) |v| {
        defer c.gpa.free(v.text);
        setString(e, "setAccessibilityValue:", if (v.password) "" else v.text);
    };
    // The parent space of an element has its origin at the bottom left
    // of the view, also for a flipped view.
    const bounds = objc.callStruct(CGRect, view, "bounds");
    const h: f64 = @floatFromInt(n.rect.h);
    const r: CGRect = .{
        .x = @floatFromInt(n.rect.x),
        .y = bounds.h - @as(f64, @floatFromInt(n.rect.y)) - h,
        .w = @floatFromInt(n.rect.w),
        .h = h,
    };
    objc.call(fn (Id, Sel, CGRect) callconv(.c) void, e, "setAccessibilityFrameInParentSpace:", .{r});
}

fn onPress(e: Id, _: Sel) callconv(.c) bool {
    const view = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "accessibilityParent", .{}) orelse return false;
    const id: usize = @intFromPtr(objc.getData(e) orelse return false);
    const f = resolve orelse return false;
    const c = f(view) orelse return false;
    const act = c.hook.act orelse return false;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    for (nodes.items) |n| if ((@as(usize, @truncate(n.id)) | 1) == id) return act(c.hook.ctx, c.win, n.id);
    return false;
}

fn voiceOver() bool {
    const ws = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSWorkspace").?, "sharedWorkspace", .{});
    return objc.call(fn (Id, Sel) callconv(.c) bool, ws, "isVoiceOverEnabled", .{});
}

/// VoiceOver follows the keyboard focus to the node `id`.
pub fn focus(view: Id, id: u64) void {
    if (!voiceOver()) return;
    const e = cache.get(shared.keyOf(view, id)) orelse return;
    NSAccessibilityPostNotification(e, NSAccessibilityFocusedUIElementChangedNotification);
}

/// Says `text` with an announcement of NSAccessibility on the app
/// (ztk#2466): NSAccessibilityPriorityMedium (50) when polite, High (90)
/// when assertive, which stops what VoiceOver says.
pub fn announce(text: []const u8, politeness: plat.Politeness) void {
    if (!voiceOver()) return;
    const app = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSApplication").?, "sharedApplication", .{});
    const s = objc.nsString(text);
    defer objc.release(s);
    const prio: isize = if (politeness == .assertive) 90 else 50;
    const num = objc.call(fn (Class, Sel, isize) callconv(.c) Id, objc.class("NSNumber").?, "numberWithInteger:", .{prio});
    const keys = [_]Id{ NSAccessibilityAnnouncementKey, NSAccessibilityPriorityKey };
    const values = [_]Id{ s, num };
    const info = objc.call(fn (Class, Sel, [*]const Id, [*]const Id, usize) callconv(.c) Id, objc.class("NSDictionary").?, "dictionaryWithObjects:forKeys:count:", .{ &values, &keys, 2 });
    NSAccessibilityPostNotificationWithUserInfo(app, NSAccessibilityAnnouncementRequestedNotification, info);
}

var last_hash: u64 = 0;

/// After a frame: while VoiceOver runs, a change of the nodes posts a
/// layout change.
pub fn afterFrame(view: Id) void {
    if (!voiceOver()) return;
    const f = resolve orelse return;
    const c = f(view) orelse return;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    var h = std.hash.Wyhash.init(@intFromPtr(view));
    for (nodes.items) |n| {
        h.update(std.mem.asBytes(&n.id));
        h.update(n.name);
        h.update(n.description);
        h.update(std.mem.asBytes(&n.rect));
        h.update(&.{ @intFromBool(n.selected), @intFromBool(n.disabled) });
    }
    const v = h.final();
    if (v == last_hash) return;
    last_hash = v;
    NSAccessibilityPostNotification(view, NSAccessibilityLayoutChangedNotification);
}

/// Frees the elements of a view that closes.
pub fn forget(view: Id) void {
    var it = cache.iterator();
    var buf: [256]u64 = undefined;
    var n: usize = 0;
    while (it.next()) |kv| {
        const parent = objc.call(fn (Id, Sel) callconv(.c) ?Id, kv.value_ptr.*, "accessibilityParent", .{});
        if (parent == view and n < buf.len) {
            buf[n] = kv.key_ptr.*;
            n += 1;
        }
    }
    for (buf[0..n]) |k| if (cache.fetchRemove(k)) |kv| objc.release(kv.value);
}

fn setString(e: Id, setter: [*:0]const u8, value: []const u8) void {
    const s = objc.nsString(value);
    defer objc.release(s);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, e, setter, .{s});
}
