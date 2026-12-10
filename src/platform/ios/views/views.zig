//! The native views of UIKit for `ztk::ios` (docs/dev/native-mobile-ui.md).
//!
//! `Views.request` runs one request of the low-level command
//! `ztk::ios::_view` (src/native/command.zig). A request is a list of
//! words:
//!
//!   new KIND ?ARG ...?     makes a view or a controller, gives its handle;
//!                          the root screen of a navigation stack, the
//!                          style of a list, or the style, the title, and
//!                          the message of an alert, or the limit, the
//!                          filter, and the format of a photo picker
//!   set HANDLE PROP VALUE  sets a property (props.zig)
//!   get HANDLE PROP        gives a property
//!   add HANDLE CHILD       puts a view into a screen or a stack
//!   push NAV SCREEN        pushes a screen on a navigation stack
//!   pop NAV                pops the top screen
//!   root ?HANDLE?          shows a controller as the root of the window;
//!                          with no handle, the Tk view again
//!   send HANDLE            sends the action of a control, as a tap does
//!   reload HANDLE          asks the script again for the rows of a list
//!   insert HANDLE SECTION ROW ...  shows new rows of a list with the
//!                          animation of the system (`rows.zig`)
//!   delete HANDLE SECTION ROW ...  removes rows from of a list, the same way
//!   cell HANDLE PROP VALUE changes the cell that the script fills
//!   select HANDLE SECTION ROW  asks the script about a tap on a row
//!   swipeactions HANDLE SECTION ROW  gives the number of swipe actions
//!   swipe HANDLE SECTION ROW INDEX   asks the script about a swipe action
//!   tab HANDLE CHILD TITLE SYMBOL  puts a screen or a stack in the next tab
//!   set HANDLE accessory LABELS    the row of buttons over the keyboard
//!   focus HANDLE / blur HANDLE     gives or takes the keyboard focus
//!   search HANDLE TEXT             types TEXT in the search field of a list
//!   move HANDLE FS FR TS TR        asks the script about a move of a row
//!   button HANDLE LABEL STYLE  adds a button to an alert
//!   present HANDLE         shows an alert or a photo picker
//!   pick HANDLE PATH ...   closes a photo picker as a pick of the files
//!                          PATH does
//!   press HANDLE INDEX     closes an alert as a tap on a button does
//!   snapshot               the PNG of the window with its native views,
//!                          as base64, or nothing when the Tk view is the
//!                          root (`snapshot.zig`)
//!   destroy HANDLE         frees the view
//!
//! The files of this folder:
//!
//!   views.zig    the handles and the requests
//!   kinds.zig    the kinds of view and the UIKit object of each
//!   list.zig     the list screen and its data source in Tcl
//!   nav.zig      the screens that leave a navigation stack
//!   alert.zig    alerts and action sheets
//!   photos.zig   the photo picker
//!   tabs.zig     the tab screen
//!   textinput.zig  the text view, the row over the keyboard, the focus
//!   search.zig   the search field of a list
//!   props.zig    the properties of each kind
//!   target.zig   the actions of the controls, as `native` events
//!   values.zig   booleans, text styles, and colors of the system
//!   snapshot.zig the picture of the window with its native views
//!   msg.zig      small helpers
//!
//! Each kind, property, and value comes from the fixed tables of these
//! files, so a script reaches only these classes and selectors of UIKit:
//! `objc_msgSend` checks no type, and a wrong signature ends the app.
//!
//! A handle is an index into `entries` plus one, and a freed handle stays
//! empty, so a handle names one view for the life of the app. Each
//! request runs on the main thread: the interpreter runs there on iOS
//! (`platform/ios/uikit.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const kinds = @import("kinds.zig");
const props = @import("props.zig");
const choice = @import("choice.zig");
const rows = @import("rows.zig");
const target = @import("target.zig");
const list = @import("list.zig");
const nav = @import("nav.zig");
const alert = @import("alert.zig");
const photos = @import("photos.zig");
const tabs = @import("tabs.zig");
const textinput = @import("textinput.zig");
const search = @import("search.zig");
const msg = @import("msg.zig");
const snapshot = @import("snapshot.zig");
const NativeQuery = @import("../../platform.zig").NativeQuery;

const Id = objc.Id;
const Class = objc.Class;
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
    /// The state of each list and each navigation stack, freed at `deinit`.
    lists: std.ArrayListUnmanaged(*list.List) = .empty,
    navs: std.ArrayListUnmanaged(*nav.Nav) = .empty,
    alerts: std.ArrayListUnmanaged(*alert.Alert) = .empty,
    picks: std.ArrayListUnmanaged(*photos.Pick) = .empty,
    accessories: std.ArrayListUnmanaged(*textinput.Accessory) = .empty,
    /// The folder of the app data, the root folder of the file commands
    /// of an app of `ztk bundle` (`photos.zig` copies the picked files
    /// there).
    root: []const u8 = "",
    /// The first appearance of the Tk controller has ended. Before it, a
    /// new root waits in `pending_root`: UIKit warns of unbalanced calls
    /// of the appearance of a controller that leaves the window during
    /// its appearance.
    tk_appeared: bool = false,
    pending_root: ?Id = null,
    /// The idle timer of the app is off: the screen does not dim or lock
    /// (`ztk::ios::app configure -keepawake 1`).
    keep_awake: bool = false,
    /// Answers the questions of the lists (`Platform.nativeQuery`).
    query: ?NativeQuery = null,

    pub fn deinit(v: *Views) void {
        for (v.entries.items) |e| if (e) |entry| free(entry);
        v.entries.deinit(v.gpa);
        for (v.targets.items) |t| v.gpa.destroy(t);
        v.targets.deinit(v.gpa);
        for (v.lists.items) |l| {
            l.deinit();
            v.gpa.destroy(l);
        }
        v.lists.deinit(v.gpa);
        for (v.navs.items) |n| {
            n.deinit();
            v.gpa.destroy(n);
        }
        v.navs.deinit(v.gpa);
        for (v.alerts.items) |a| {
            a.deinit();
            v.gpa.destroy(a);
        }
        v.alerts.deinit(v.gpa);
        for (v.picks.items) |p| {
            p.deinit();
            v.gpa.destroy(p);
        }
        v.picks.deinit(v.gpa);
        for (v.accessories.items) |x| v.gpa.destroy(x);
        v.accessories.deinit(v.gpa);
    }

    /// The first appearance of the Tk controller has ended: the root that
    /// waits replaces it.
    pub fn appeared(v: *Views, window: Id, tk_controller: Id) void {
        if (v.tk_appeared) return;
        v.tk_appeared = true;
        const p = v.pending_root orelse return;
        v.pending_root = null;
        defer objc.release(p);
        const now = objc.call(fn (Id, Sel) callconv(.c) ?Id, window, "rootViewController", .{});
        if (now == tk_controller) send(window, "setRootViewController:", .{p});
    }

    /// Asks the script a question of the view `handle`. The answer goes
    /// to `out`, which uses `gpa` of the views. False: no answer.
    pub fn ask(v: *Views, handle: u32, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const q = v.query orelse return false;
        return q.f(q.ctx, v.gpa, handle, args, out);
    }

    /// The UIKit object of a handle, or null for a freed handle.
    pub fn objectOf(v: *Views, handle: u32) ?Id {
        if (handle == 0 or handle > v.entries.items.len) return null;
        const e = v.entries.items[handle - 1] orelse return null;
        return e.obj;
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
        if (eql(op, "new")) return v.new(gpa, window, tk_controller, args, out);
        if (eql(op, "snapshot")) {
            if (args.len != 1) return error.Usage;
            return snapshot.take(gpa, window, tk_controller, out);
        }
        if (eql(op, "keepawake")) {
            if (args.len == 1) {
                try out.appendSlice(gpa, if (v.keep_awake) "1" else "0");
                return true;
            }
            if (args.len != 2) return error.Usage;
            v.keep_awake = eql(args[1], "1");
            const app = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIApplication").?, "sharedApplication", .{});
            objc.call(fn (Id, Sel, bool) callconv(.c) void, app, "setIdleTimerDisabled:", .{v.keep_awake});
            return true;
        }
        if (eql(op, "root")) {
            if (args.len == 1) {
                if (v.pending_root) |p| {
                    objc.release(p);
                    v.pending_root = null;
                }
                // The Tk controller in a navigation stack or a tab screen
                // (a Tk screen) leaves it first: a controller has one parent.
                if (objc.call(fn (Id, Sel) callconv(.c) ?Id, tk_controller, "parentViewController", .{})) |parent| {
                    const empty = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSArray").?, "array", .{});
                    objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, parent, "setViewControllers:animated:", .{ empty, false });
                }
                send(window, "setRootViewController:", .{tk_controller});
                return true;
            }
            if (args.len != 2) return error.Usage;
            const e = v.lookup(args[1]) orelse return noView(gpa, out, args[1]);
            if (!e.kind.isController()) return fail(gpa, out, "\"{s}\" is not a screen, a navigation stack, or a tab screen", .{args[1]});
            const now = objc.call(fn (Id, Sel) callconv(.c) ?Id, window, "rootViewController", .{});
            if (!v.tk_appeared and now == tk_controller) {
                if (v.pending_root) |p| objc.release(p);
                v.pending_root = objc.call(fn (Id, Sel) callconv(.c) Id, e.obj, "retain", .{});
                return true;
            }
            send(window, "setRootViewController:", .{e.obj});
            return true;
        }
        if (args.len < 2) return error.Usage;
        const handle = args[1];
        const e = v.lookup(handle) orelse return noView(gpa, out, handle);
        if (eql(op, "set")) {
            if (args.len != 4) return error.Usage;
            if (eql(args[2], "accessory") and (e.kind == .textfield or e.kind == .textview)) {
                try v.accessories.ensureUnusedCapacity(v.gpa, 1);
                const x = try v.gpa.create(textinput.Accessory);
                x.* = .{ .views = v, .handle = @intCast(index(handle).? + 1) };
                v.accessories.appendAssumeCapacity(x);
                const i = index(handle).?;
                if (v.entries.items[i].?.accessory) |old| objc.release(old);
                v.entries.items[i].?.accessory = textinput.setAccessory(e.obj, args[3], x);
                return true;
            }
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
            if (!s.kind.isScreen()) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            leaveRoot(window, s.obj);
            objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, e.obj, "pushViewController:animated:", .{ s.obj, true });
            nav.pushed(@ptrCast(@alignCast(e.data.?)), @intCast(index(args[2]).? + 1));
            return true;
        }
        if (eql(op, "pop")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .navigation) return fail(gpa, out, "\"{s}\" is not a navigation stack", .{handle});
            _ = objc.call(fn (Id, Sel, bool) callconv(.c) ?Id, e.obj, "popViewControllerAnimated:", .{true});
            return true;
        }
        // send HANDLE ?quiet?: with quiet, no event (target.quiet).
        if (eql(op, "send")) {
            if (args.len != 2 and !(args.len == 3 and eql(args[2], "quiet"))) return error.Usage;
            if (!e.kind.isControl()) return fail(gpa, out, "\"{s}\" is not a control", .{handle});
            target.quiet = args.len == 3;
            defer target.quiet = false;
            if (e.kind == .picker) {
                choice.sendPick(@ptrCast(@alignCast(e.data.?)));
                return true;
            }
            target.sendAction(e.obj, e.kind);
            return true;
        }
        if (eql(op, "reload")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            send(e.stack.?, "reloadData", .{});
            return true;
        }
        if (eql(op, "insert") or eql(op, "delete")) {
            if (args.len < 3) return error.Usage;
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            const h: u32 = @intCast(index(handle).? + 1);
            var reply: std.ArrayListUnmanaged(u8) = .empty;
            defer reply.deinit(v.gpa);
            const counts: rows.Counts = .{
                .sections = if (v.ask(h, &.{"sections"}, &reply)) std.fmt.parseInt(isize, std.mem.trim(u8, reply.items, " "), 10) catch 1 else 1,
                .rows = blk: {
                    reply.clearRetainingCapacity();
                    if (!v.ask(h, &.{ "rows", args[2] }, &reply)) break :blk -1;
                    break :blk std.fmt.parseInt(isize, std.mem.trim(u8, reply.items, " "), 10) catch -1;
                },
            };
            return rows.change(gpa, e.stack.?, eql(op, "insert"), args[2], args[3..], counts, out);
        }
        if (eql(op, "select")) {
            if (args.len != 4) return error.Usage;
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            var reply: std.ArrayListUnmanaged(u8) = .empty;
            defer reply.deinit(v.gpa);
            _ = v.ask(@intCast(index(handle).? + 1), &.{ "select", args[2], args[3] }, &reply);
            return true;
        }
        if (eql(op, "swipeactions") or eql(op, "swipe")) {
            const want: usize = if (eql(op, "swipe")) 5 else 4;
            if (args.len != want) return error.Usage;
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            const section = std.fmt.parseInt(isize, args[2], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[2]});
            const row = std.fmt.parseInt(isize, args[3], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[3]});
            const l: *list.List = @ptrCast(@alignCast(e.data.?));
            if (want == 5) {
                const i = std.fmt.parseInt(usize, args[4], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[4]});
                list.swiped(l, section, row, i);
                return true;
            }
            var n: usize = 0;
            _ = list.swipeActions(l, section, row, &n);
            try out.print(gpa, "{d}", .{n});
            return true;
        }
        if (e.kind == .photos and (eql(op, "present") or eql(op, "pick"))) {
            const p: *photos.Pick = @ptrCast(@alignCast(e.data.?));
            if (eql(op, "present")) {
                if (args.len != 2) return error.Usage;
                photos.present(window, e.obj);
                return true;
            }
            return photos.pick(gpa, p, e.obj, args[2..], out);
        }
        if (eql(op, "button") or eql(op, "present") or eql(op, "press")) {
            if (e.kind != .alert) return fail(gpa, out, "\"{s}\" is not an alert", .{handle});
            const a: *alert.Alert = @ptrCast(@alignCast(e.data.?));
            if (eql(op, "button")) {
                if (args.len != 4) return error.Usage;
                return alert.addButton(gpa, a, e.obj, args[2], args[3], out);
            }
            if (eql(op, "present")) {
                if (args.len != 2) return error.Usage;
                alert.present(window, e.obj);
                return true;
            }
            if (args.len != 3) return error.Usage;
            const i = std.fmt.parseInt(usize, args[2], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[2]});
            return alert.press(gpa, a, e.obj, i, out);
        }
        if (eql(op, "search") or eql(op, "move")) {
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            const l: *list.List = @ptrCast(@alignCast(e.data.?));
            if (eql(op, "search")) {
                if (args.len != 3) return error.Usage;
                search.enter(l, args[2]);
                return true;
            }
            if (args.len != 6) return error.Usage;
            var n: [4]isize = undefined;
            for (args[2..6], &n) |w, *x| x.* = std.fmt.parseInt(isize, w, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{w});
            list.moved(l, .{ n[0], n[1] }, .{ n[2], n[3] });
            return true;
        }
        if (eql(op, "focus") or eql(op, "blur")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .textfield and e.kind != .textview) return fail(gpa, out, "\"{s}\" is not a text field or a text view", .{handle});
            textinput.focus(e.obj, eql(op, "focus"));
            return true;
        }
        if (eql(op, "tab")) {
            if (args.len != 5) return error.Usage;
            if (e.kind != .tabs) return fail(gpa, out, "\"{s}\" is not a tab screen", .{handle});
            const c = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (!c.kind.isScreen() and c.kind != .navigation)
                return fail(gpa, out, "\"{s}\" is not a screen or a navigation stack", .{args[2]});
            leaveRoot(window, c.obj);
            return tabs.addTab(gpa, e.obj, c.obj, args[3], args[4], out);
        }
        if (eql(op, "cell")) {
            if (args.len != 4) return error.Usage;
            if (e.kind != .list) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            return list.setCell(gpa, @ptrCast(@alignCast(e.data.?)), args[2], args[3], out);
        }
        if (eql(op, "destroy")) {
            if (args.len != 2) return error.Usage;
            free(e);
            v.entries.items[index(handle).?] = null;
            return true;
        }
        return fail(gpa, out, "bad request \"{s}\": must be add, blur, button, cell, destroy, focus, get, move, new, pick, pop, present, press, push, reload, root, search, select, send, set, swipe, swipeactions, or tab", .{op});
    }

    /// `new KIND ?ROOT?`: makes a view and gives its handle.
    fn new(v: *Views, gpa: std.mem.Allocator, window: Id, tk_controller: Id, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) error{ OutOfMemory, Usage }!bool {
        if (args.len >= 2 and eql(args[1], "alert")) return v.newAlert(gpa, args, out);
        if (args.len >= 2 and eql(args[1], "photos")) return v.newPhotos(gpa, args, out);
        if (args.len < 2 or args.len > 3) return error.Usage;
        const kind = std.meta.stringToEnum(Kind, args[1]) orelse
            return fail(gpa, out, "bad kind \"{s}\": must be alert, button, datepicker, label, list, navigation, photos, screen, slider, stack, switch, tabs, textfield, textview, or tkscreen", .{args[1]});
        var root: ?Id = null;
        var table_style: isize = 2;
        if (kind == .navigation) {
            if (args.len != 3) return fail(gpa, out, "a navigation stack needs its root screen", .{});
            const e = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (!e.kind.isScreen()) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            leaveRoot(window, e.obj);
            root = e.obj;
        } else if (kind == .list) {
            if (args.len == 3) table_style = list.style(args[2]) orelse
                return fail(gpa, out, "bad style \"{s}\": must be grouped, insetGrouped, or plain", .{args[2]});
        } else if (args.len != 2) return error.Usage;
        try v.entries.ensureUnusedCapacity(v.gpa, 1);
        try v.targets.ensureUnusedCapacity(v.gpa, 1);
        try v.lists.ensureUnusedCapacity(v.gpa, 1);
        try v.navs.ensureUnusedCapacity(v.gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        var e: Entry = undefined;
        if (kind == .list) {
            const made = list.make(table_style);
            e = .{ .obj = made.controller, .kind = .list, .stack = made.table };
            const l = try v.gpa.create(list.List);
            l.* = .{ .views = v, .handle = handle };
            v.lists.appendAssumeCapacity(l);
            e.data = l;
            e.target = list.attach(made.table, l);
        } else if (kind == .tkscreen) {
            // The app has one Tk window, so one Tk screen at a time.
            for (v.entries.items) |x| if (x) |y| if (y.kind == .tkscreen)
                return fail(gpa, out, "the Tk window is in a Tk screen already", .{});
            e = .{ .obj = objc.call(fn (Id, Sel) callconv(.c) Id, tk_controller, "retain", .{}), .kind = .tkscreen };
        } else if (kind == .tabs) {
            e = .{ .obj = tabs.make(), .kind = .tabs };
        } else if (kind == .textview) {
            e = .{ .obj = textinput.makeTextView(), .kind = .textview };
        } else e = kinds.make(kind, root);
        if (kind == .navigation) {
            const n = try v.gpa.create(nav.Nav);
            n.* = .{ .views = v };
            v.navs.appendAssumeCapacity(n);
            e.data = n;
            e.target = nav.attach(e.obj, n);
        }
        if (kind == .textview) {
            const t = try v.gpa.create(target.Target);
            t.* = .{ .sink = v.sink, .handle = handle };
            v.targets.appendAssumeCapacity(t);
            e.target = textinput.attachDelegate(e.obj, t);
        }
        if (kind == .tabs) {
            const t = try v.gpa.create(target.Target);
            t.* = .{ .sink = v.sink, .handle = handle };
            v.targets.appendAssumeCapacity(t);
            e.target = tabs.attach(e.obj, t);
        }
        if (kind.isControl()) {
            const t = try v.gpa.create(target.Target);
            t.* = .{ .sink = v.sink, .handle = handle };
            v.targets.appendAssumeCapacity(t);
            if (kind == .picker) {
                // The actions of its menu call a block, with no target.
                e.data = try choice.attachPicker(e.obj, t);
            } else e.target = target.attach(e.obj, kind, t);
        }
        v.entries.appendAssumeCapacity(e);
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    /// `new alert STYLE TITLE MESSAGE`.
    fn newAlert(v: *Views, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) error{ OutOfMemory, Usage }!bool {
        if (args.len != 5) return error.Usage;
        const controller = alert.make(args[2], args[3], args[4]) orelse
            return fail(gpa, out, "bad style \"{s}\": must be alert or sheet", .{args[2]});
        try v.entries.ensureUnusedCapacity(v.gpa, 1);
        try v.alerts.ensureUnusedCapacity(v.gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        const a = v.gpa.create(alert.Alert) catch |err| {
            objc.release(controller);
            return err;
        };
        a.* = .{ .views = v, .handle = handle };
        v.alerts.appendAssumeCapacity(a);
        v.entries.appendAssumeCapacity(.{ .obj = controller, .kind = .alert, .data = a });
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    /// `new photos LIMIT FILTER FORMAT`.
    fn newPhotos(v: *Views, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) error{ OutOfMemory, Usage }!bool {
        if (args.len != 5) return error.Usage;
        const png = if (eql(args[4], "png")) true else if (eql(args[4], "original")) false else return fail(gpa, out, "bad format \"{s}\": must be original or png", .{args[4]});
        const limit = std.fmt.parseInt(usize, args[2], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[2]});
        const controller = photos.make(limit, args[3]) orelse
            return fail(gpa, out, "bad filter \"{s}\": must be any, images, or videos", .{args[3]});
        try v.entries.ensureUnusedCapacity(v.gpa, 1);
        try v.picks.ensureUnusedCapacity(v.gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        const p = v.gpa.create(photos.Pick) catch |err| {
            objc.release(controller);
            return err;
        };
        p.* = .{ .views = v, .handle = handle, .png = png };
        v.picks.appendAssumeCapacity(p);
        const delegate = photos.attach(controller, p);
        v.entries.appendAssumeCapacity(.{ .obj = controller, .kind = .photos, .data = p, .target = delegate });
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    fn lookup(v: *Views, handle: []const u8) ?Entry {
        const i = index(handle) orelse return null;
        if (i >= v.entries.items.len) return null;
        return v.entries.items[i];
    }
};

/// A controller that is the root of the window, such as the Tk controller
/// of a Tk screen at the start, cannot join a navigation stack or a tab
/// screen. So the window gets an empty controller as its root first, and
/// the `root` request of the script replaces it.
fn leaveRoot(window: Id, controller: Id) void {
    const root = objc.call(fn (Id, Sel) callconv(.c) ?Id, window, "rootViewController", .{}) orelse return;
    if (root != controller) return;
    const empty = objc.new(objc.class("UIViewController").?);
    defer objc.release(empty);
    send(window, "setRootViewController:", .{empty});
}

/// The index of a handle in `entries`.
fn index(handle: []const u8) ?usize {
    const n = std.fmt.parseInt(usize, handle, 10) catch return null;
    if (n == 0) return null;
    return n - 1;
}

fn free(e: Entry) void {
    if (e.accessory) |x| objc.release(x);
    if (e.target) |t| switch (e.kind) {
        .list => {
            send(e.stack.?, "setDataSource:", .{@as(?Id, null)});
            send(e.stack.?, "setDelegate:", .{@as(?Id, null)});
            objc.release(t);
        },
        .navigation, .tabs, .textview => {
            send(e.obj, "setDelegate:", .{@as(?Id, null)});
            objc.release(t);
        },
        .alert => {},
        .photos => {
            photos.close(@ptrCast(@alignCast(e.data.?)), e.obj);
            send(e.obj, "setDelegate:", .{@as(?Id, null)});
            objc.release(t);
        },
        else => target.detach(e.obj, t),
    };
    if (e.kind == .picker) {
        // The button goes first, then the block that its menu calls.
        kinds.free(e);
        choice.freePicker(@ptrCast(@alignCast(e.data.?)));
        return;
    }
    if (e.kind == .alert or e.kind == .photos) {
        alert.dismiss(e.obj, true);
        objc.release(e.obj);
        return;
    }
    kinds.free(e);
}

fn noView(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), handle: []const u8) bool {
    return fail(gpa, out, "no native view \"{s}\"", .{handle});
}
