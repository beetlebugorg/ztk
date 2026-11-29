//! VoiceOver for the Tk widgets of an iOS app (`a11y.zig`, ztk#320).
//!
//! ztk draws its own widgets, so VoiceOver sees no element in the Tk view
//! until the view gives UIKit a list. The view of the UIKit backend is an
//! accessibility container: its method `accessibilityElements` asks the
//! core for the nodes of the window (`Platform.AccessTree`) and makes an
//! element for each node with a role and a name or a value. The window
//! itself and the plain groups give no element; VoiceOver reads the
//! elements in the order of the widget tree.
//!
//! An element is an object of the run-time class `ZtkAccessElement`, a
//! subclass of `UIAccessibilityElement` whose instance variable holds the
//! id of its node. Its label is the name of the node, its value the text
//! of an entry, and its traits come from the role (`traits`). Its frame
//! is the rectangle of the node in points of the view: logical pixels
//! times the zoom of the window. A double tap of VoiceOver calls
//! `accessibilityActivate`, which runs the main action of the node: the
//! press of a button, a check box, or a radio button.
//!
//! VoiceOver follows the keyboard focus of Tk (`focus`), and after a frame
//! with a change of the nodes it reads the screen again (`afterFrame`),
//! only while it runs.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const plat = @import("../platform.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const Window = plat.Window;

extern "UIKit" const UIAccessibilityTraitButton: u64;
extern "UIKit" const UIAccessibilityTraitSelected: u64;
extern "UIKit" const UIAccessibilityTraitStaticText: u64;
extern "UIKit" const UIAccessibilityTraitNotEnabled: u64;
extern "UIKit" const UIAccessibilityTraitToggleButton: u64;
extern "UIKit" const UIAccessibilityTraitHeader: u64;
extern "UIKit" const UIAccessibilityLayoutChangedNotification: u32;
extern "UIKit" fn UIAccessibilityPostNotification(notification: u32, argument: ?Id) void;
extern "UIKit" fn UIAccessibilityIsVoiceOverRunning() bool;

/// What a view needs to make its elements: its window, the hook of the
/// core, and the zoom of the window.
pub const Ctx = struct {
    win: *Window,
    hook: plat.AccessTree,
    zoom: f32,
    gpa: std.mem.Allocator,
};

/// Gives the context of a Tk view, or null with no hook or no window.
/// The UIKit backend sets it at its start.
pub var resolve: ?*const fn (view: Id) ?Ctx = null;

const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// The traits of UIKit for a role of `a11y.zig`.
fn traits(n: plat.AccessNode) u64 {
    var t: u64 = 0;
    const r = n.role;
    if (eql(r, "button")) t |= UIAccessibilityTraitButton;
    if (eql(r, "check box") or eql(r, "radio button")) {
        t |= UIAccessibilityTraitButton | UIAccessibilityTraitToggleButton;
        if (n.selected) t |= UIAccessibilityTraitSelected;
    }
    if (eql(r, "label")) t |= UIAccessibilityTraitStaticText;
    if (eql(r, "tab") and n.selected) t |= UIAccessibilityTraitSelected;
    if (n.disabled) t |= UIAccessibilityTraitNotEnabled;
    return t;
}

/// True for a node that is an element: no window, and no group with no
/// name.
fn isElement(n: plat.AccessNode) bool {
    if (n.parent == null) return false;
    if (eql(n.role, "group") or eql(n.role, "window")) return n.name.len > 0;
    return true;
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn elementClass() Class {
    if (objc.class("ZtkAccessElement")) |c| return c;
    const b = objc.ClassBuilder.begin("UIAccessibilityElement", "ZtkAccessElement").?;
    b.method("accessibilityActivate", @ptrCast(&onActivate), "B@:");
    return b.finish();
}

/// The elements of the nodes of a view, autoreleased, or null.
pub fn elements(view: Id) ?Id {
    const f = resolve orelse return null;
    const c = f(view) orelse return null;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    const array = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    for (nodes.items) |n| {
        if (!isElement(n)) continue;
        const e = make(view, c, n);
        objc.call(fn (Id, Sel, Id) callconv(.c) void, array, "addObject:", .{e});
        objc.release(e);
    }
    return array;
}

/// Makes the element of a node, +1.
fn make(view: Id, c: Ctx, n: plat.AccessNode) Id {
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, elementClass(), "alloc", .{});
    const e = objc.call(fn (Id, Sel, Id) callconv(.c) Id, alloc, "initWithAccessibilityContainer:", .{view});
    objc.setData(e, @ptrFromInt(@as(usize, @truncate(n.id)) | 1));
    send(e, "setIsAccessibilityElement:", .{true});
    if (n.name.len > 0) setString(e, "setAccessibilityLabel:", n.name);
    if (c.hook.value) |value| if (value(c.hook.ctx, c.win, n.id, c.gpa)) |v| {
        defer c.gpa.free(v.text);
        if (!v.password) setString(e, "setAccessibilityValue:", v.text);
    };
    objc.call(fn (Id, Sel, u64) callconv(.c) void, e, "setAccessibilityTraits:", .{traits(n)});
    const z: f64 = c.zoom;
    const r: CGRect = .{
        .x = @as(f64, @floatFromInt(n.rect.x)) * z,
        .y = @as(f64, @floatFromInt(n.rect.y)) * z,
        .w = @as(f64, @floatFromInt(n.rect.w)) * z,
        .h = @as(f64, @floatFromInt(n.rect.h)) * z,
    };
    send(e, "setAccessibilityFrameInContainerSpace:", .{r});
    return e;
}

/// The id of the node of an element. The low bit is always set, so the
/// id of a node matches with that bit set.
fn idOf(e: Id) usize {
    return @intFromPtr(objc.getData(e) orelse return 0);
}

fn onActivate(e: Id, _: Sel) callconv(.c) bool {
    const view = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "accessibilityContainer", .{}) orelse return false;
    return activate(view, idOf(e));
}

/// Runs the main action of the node whose id, with the low bit set, is
/// `id`.
fn activate(view: Id, id: usize) bool {
    const f = resolve orelse return false;
    const c = f(view) orelse return false;
    const act = c.hook.act orelse return false;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    for (nodes.items) |n| if ((@as(usize, @truncate(n.id)) | 1) == id) return act(c.hook.ctx, c.win, n.id);
    return false;
}

/// VoiceOver follows the keyboard focus to the node `id`.
pub fn focus(view: Id, id: u64) void {
    if (!UIAccessibilityIsVoiceOverRunning()) return;
    const f = resolve orelse return;
    const c = f(view) orelse return;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    for (nodes.items) |n| if (n.id == id and isElement(n)) {
        const e = make(view, c, n);
        defer objc.release(e);
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, e);
        return;
    };
}

/// The hash of the nodes of the last frame, to see a change.
var last_hash: u64 = 0;

/// After a frame: while VoiceOver runs, a change of the nodes makes it
/// read the elements again.
pub fn afterFrame(view: Id) void {
    if (!UIAccessibilityIsVoiceOverRunning()) return;
    const f = resolve orelse return;
    const c = f(view) orelse return;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(c.gpa);
    c.hook.call(c.hook.ctx, c.win, c.gpa, &nodes);
    var h = std.hash.Wyhash.init(0);
    for (nodes.items) |n| {
        h.update(std.mem.asBytes(&n.id));
        h.update(n.name);
        h.update(std.mem.asBytes(&n.rect));
        h.update(&.{ @intFromBool(n.selected), @intFromBool(n.disabled) });
    }
    const v = h.final();
    if (v == last_hash) return;
    last_hash = v;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, null);
}

/// `ZTK_TEST_A11Y` of the environment: writes one line for each element
/// of the view to the standard error, `a11y: LABEL|VALUE|TRAITS|X,Y,W,H`,
/// and with `ZTK_TEST_A11Y_ACTIVATE=LABEL` activates the element of that
/// label, as a double tap of VoiceOver does (for the tests).
pub fn testDump(view: Id) void {
    const list = elements(view) orelse return;
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, list, "count", .{});
    var buf: [512]u8 = undefined;
    const want = if (std.c.getenv("ZTK_TEST_A11Y_ACTIVATE")) |s| std.mem.span(s) else "";
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const e = objc.call(fn (Id, Sel, usize) callconv(.c) Id, list, "objectAtIndex:", .{i});
        const label = text(e, "accessibilityLabel");
        const value = text(e, "accessibilityValue");
        const t = objc.call(fn (Id, Sel) callconv(.c) u64, e, "accessibilityTraits", .{});
        const r = objc.call(fn (Id, Sel) callconv(.c) CGRect, e, "accessibilityFrameInContainerSpace", .{});
        const line = std.fmt.bufPrint(&buf, "a11y: {s}|{s}|{d}|{d},{d},{d},{d}\n", .{ label, value, t, @as(i64, @intFromFloat(r.x)), @as(i64, @intFromFloat(r.y)), @as(i64, @intFromFloat(r.w)), @as(i64, @intFromFloat(r.h)) }) catch continue;
        _ = std.c.write(2, line.ptr, line.len);
        if (want.len > 0 and eql(label, want)) {
            const ok = objc.call(fn (Id, Sel) callconv(.c) bool, e, "accessibilityActivate", .{});
            const msg = if (ok) "a11y: activated\n" else "a11y: no action\n";
            _ = std.c.write(2, msg.ptr, msg.len);
        }
    }
}

fn text(e: Id, getter: [*:0]const u8) []const u8 {
    const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, e, getter, .{}) orelse return "";
    return objc.utf8(s);
}

fn setString(e: Id, setter: [*:0]const u8, value: []const u8) void {
    const s = objc.nsString(value);
    defer objc.release(s);
    send(e, setter, .{s});
}

fn send(target: Id, selector: [*:0]const u8, args: anytype) void {
    const Fn = switch (args.len) {
        1 => fn (Id, Sel, @TypeOf(args[0])) callconv(.c) void,
        else => @compileError("send takes one argument"),
    };
    objc.call(Fn, target, selector, args);
}
