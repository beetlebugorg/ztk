//! The native views of UIKit for `ztk::ios` (docs/dev/native-mobile-ui.md).
//!
//! `Views.request` runs one request of the low-level command
//! `ztk::ios::_view` (src/native/command.zig). A request is a list of
//! words:
//!
//!   new KIND ?ROOT?        makes a view or a controller, gives its handle
//!   set HANDLE PROP VALUE  sets a property (props.zig)
//!   get HANDLE PROP        gives a property
//!   add HANDLE CHILD       puts a view into a screen or a stack
//!   push NAV SCREEN        pushes a screen on a navigation stack
//!   pop NAV                pops the top screen
//!   root ?HANDLE?          shows a controller as the root of the window;
//!                          with no handle, the Tk view again
//!   send HANDLE            sends the action of a control, as a tap does
//!   destroy HANDLE         frees the view
//!
//! The files of this folder:
//!
//!   views.zig    the handles and the requests
//!   kinds.zig    the kinds of view and the UIKit object of each
//!   props.zig    the properties of each kind
//!   target.zig   the actions of the controls, as `native` events
//!   values.zig   booleans, text styles, and colors of the system
//!   msg.zig      small helpers
//!
//! Each kind, property, and value comes from the fixed tables of these
//! files, so a script reaches only these classes and selectors of UIKit:
//! `objc_msgSend` checks no type, and a wrong signature ends the app.
//!
//! A handle is an index into `entries` plus one, and a freed handle stays
//! empty, so a handle names one view for the life of the app. Each
//! request runs on the main thread: the interpreter runs there on iOS
//! (`platform/uikit.zig`).
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const kinds = @import("kinds.zig");
const props = @import("props.zig");
const target = @import("target.zig");
const msg = @import("msg.zig");

const Id = objc.Id;
const Sel = objc.Sel;
const Kind = kinds.Kind;
const Entry = kinds.Entry;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

pub const Sink = target.Sink;

const usage = "wrong # args: should be \"ztk::ios::_view new|set|get|add|push|pop|root|send|destroy ...\"";

pub const Views = struct {
    gpa: std.mem.Allocator,
    sink: Sink,
    entries: std.ArrayListUnmanaged(?Entry) = .empty,
    /// The data of the targets, freed at `deinit`: a late action of UIKit
    /// can reach a target after its view is gone.
    targets: std.ArrayListUnmanaged(*target.Target) = .empty,

    pub fn deinit(v: *Views) void {
        for (v.entries.items) |e| if (e) |entry| free(entry);
        v.entries.deinit(v.gpa);
        for (v.targets.items) |t| v.gpa.destroy(t);
        v.targets.deinit(v.gpa);
    }

    /// Runs one request. `window` is the `UIWindow` of the app, and
    /// `tk_controller` is the controller of the Tk view. The result or
    /// the error message goes to `out`.
    pub fn request(v: *Views, gpa: std.mem.Allocator, window: Id, tk_controller: Id, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const pool = objc.Pool.push();
        defer pool.pop();
        return v.run(gpa, window, tk_controller, args, out) catch |err| switch (err) {
            error.OutOfMemory => fail(gpa, out, "out of memory", .{}),
            error.Usage => fail(gpa, out, usage, .{}),
        };
    }

    fn run(v: *Views, gpa: std.mem.Allocator, window: Id, tk_controller: Id, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) error{ OutOfMemory, Usage }!bool {
        if (args.len == 0) return error.Usage;
        const op = args[0];
        if (eql(op, "new")) return v.new(gpa, args, out);
        if (eql(op, "root")) {
            if (args.len == 1) {
                send(window, "setRootViewController:", .{tk_controller});
                return true;
            }
            if (args.len != 2) return error.Usage;
            const e = v.lookup(args[1]) orelse return noView(gpa, out, args[1]);
            if (!e.kind.isController()) return fail(gpa, out, "\"{s}\" is not a screen or a navigation stack", .{args[1]});
            send(window, "setRootViewController:", .{e.obj});
            return true;
        }
        if (args.len < 2) return error.Usage;
        const handle = args[1];
        const e = v.lookup(handle) orelse return noView(gpa, out, handle);
        if (eql(op, "set")) {
            if (args.len != 4) return error.Usage;
            return props.set(gpa, e, args[2], args[3], out);
        }
        if (eql(op, "get")) {
            if (args.len != 3) return error.Usage;
            return props.get(gpa, e, args[2], out);
        }
        if (eql(op, "add")) {
            if (args.len != 3) return error.Usage;
            const c = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (c.kind.isController()) return fail(gpa, out, "\"{s}\" is a screen: push it on a navigation stack", .{args[2]});
            const into = kinds.container(e) orelse return fail(gpa, out, "\"{s}\" has no views: add to a screen or a stack", .{handle});
            send(into, "addArrangedSubview:", .{c.obj});
            return true;
        }
        if (eql(op, "push")) {
            if (args.len != 3) return error.Usage;
            if (e.kind != .navigation) return fail(gpa, out, "\"{s}\" is not a navigation stack", .{handle});
            const s = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (s.kind != .screen) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, e.obj, "pushViewController:animated:", .{ s.obj, true });
            return true;
        }
        if (eql(op, "pop")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .navigation) return fail(gpa, out, "\"{s}\" is not a navigation stack", .{handle});
            _ = objc.call(fn (Id, Sel, bool) callconv(.c) ?Id, e.obj, "popViewControllerAnimated:", .{true});
            return true;
        }
        if (eql(op, "send")) {
            if (args.len != 2) return error.Usage;
            if (!e.kind.isControl()) return fail(gpa, out, "\"{s}\" is not a control", .{handle});
            target.sendAction(e.obj, e.kind);
            return true;
        }
        if (eql(op, "destroy")) {
            if (args.len != 2) return error.Usage;
            free(e);
            v.entries.items[index(handle).?] = null;
            return true;
        }
        return fail(gpa, out, "bad request \"{s}\": must be add, destroy, get, new, pop, push, root, send, or set", .{op});
    }

    /// `new KIND ?ROOT?`: makes a view and gives its handle.
    fn new(v: *Views, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) error{ OutOfMemory, Usage }!bool {
        if (args.len < 2 or args.len > 3) return error.Usage;
        const kind = std.meta.stringToEnum(Kind, args[1]) orelse
            return fail(gpa, out, "bad kind \"{s}\": must be button, label, navigation, screen, stack, switch, or textfield", .{args[1]});
        var root: ?Id = null;
        if (kind == .navigation) {
            if (args.len != 3) return fail(gpa, out, "a navigation stack needs its root screen", .{});
            const e = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (e.kind != .screen) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            root = e.obj;
        } else if (args.len != 2) return error.Usage;
        try v.entries.ensureUnusedCapacity(v.gpa, 1);
        try v.targets.ensureUnusedCapacity(v.gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        var e = kinds.make(kind, root);
        if (kind.isControl()) {
            const t = try v.gpa.create(target.Target);
            t.* = .{ .sink = v.sink, .handle = handle };
            v.targets.appendAssumeCapacity(t);
            e.target = target.attach(e.obj, kind, t);
        }
        v.entries.appendAssumeCapacity(e);
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    fn lookup(v: *Views, handle: []const u8) ?Entry {
        const i = index(handle) orelse return null;
        if (i >= v.entries.items.len) return null;
        return v.entries.items[i];
    }
};

/// The index of a handle in `entries`.
fn index(handle: []const u8) ?usize {
    const n = std.fmt.parseInt(usize, handle, 10) catch return null;
    if (n == 0) return null;
    return n - 1;
}

fn free(e: Entry) void {
    if (e.target) |t| target.detach(e.obj, t);
    kinds.free(e);
}

fn noView(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), handle: []const u8) bool {
    return fail(gpa, out, "no native view \"{s}\"", .{handle});
}
