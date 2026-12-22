//! Tk in a child interpreter (`load {} Tk child`), from the plan in
//! docs/dev/tk-child-interp.md. The child gets an `App` of its own, with
//! its own `.`, widgets, bindings, and option database, on the backend
//! and the hub of its parent. The memory of the app comes through the
//! counter of the child, so the memory limit of the child covers it, and
//! the app has no capability that its parent lacks. `interp delete` of
//! the child ends the app (`Interp.on_deinit`), and the end of the first
//! app ends the apps of its children first.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;

/// The interpreter of the path `path` below `it`, or null.
pub fn childOf(it: *ztcl.Interp, path: []const ztcl.Value) ztcl.Error!?*ztcl.Interp {
    var cur = it;
    for (path) |w| {
        const c = cur.children.get(try it.str(w)) orelse return null;
        cur = c.it;
    }
    return cur;
}

/// The class of `.` for the name of an app: the name with a capital
/// letter, as Tk gives.
fn className(buf: []u8, name: []const u8) []const u8 {
    const n = @min(name.len, buf.len);
    @memcpy(buf[0..n], name[0..n]);
    if (n > 0) buf[0] = std.ascii.toUpper(buf[0]);
    return buf[0..n];
}

/// Makes the Tk app of the child interpreter `child`, named `name`.
/// The heap owner before `chargeTo`.
pub const Charge = @FieldType(@typeInfo(@FieldType(ztcl.Interp, "heap")).pointer.child, "own");

/// Makes the interpreter of `app` the owner of the values that the heap
/// gives from here: the children share the heap of the first app, so
/// without this the work of a child app (its library, its events, its
/// frames) counts against its parent and not against the memory limit
/// of the child (ztk#2449). `restore` puts the owner back.
pub fn chargeTo(it: *ztcl.Interp) Charge {
    const prev = it.heap.own;
    it.heap.setOwner(it.mem_own);
    return prev;
}

pub fn restore(it: *ztcl.Interp, prev: Charge) void {
    it.heap.setOwner(prev);
}

pub fn load(parent: *App, child: *ztcl.Interp, name: []const u8, use: ?i64) ztcl.Error!void {
    const prev = chargeTo(child);
    defer restore(child, prev);
    var cbuf: [64]u8 = undefined;
    const app = App.init(child.counter.allocator(), child, .{
        .platform = parent.platform,
        .hub = parent.hub,
        .app_name = name,
        .root_class = className(&cbuf, name),
        .err_output = parent.err_output,
        .io = parent.io,
        .on_exit = parent.on_exit,
        // No capability that the parent lacks.
        .hotkeys = parent.hotkeys_allowed,
        .webview = parent.webview_allowed,
        .chromium = parent.chromium_allowed,
        .animations = parent.animations,
        .record = parent.record,
        .dark = parent.env.dark,
    }) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => parent.it.fail("couldn't load Tk into the child: {s}", .{@errorName(e)}),
    };
    // The child has the keyboard only when a container of its toplevel
    // gets the focus, or the platform gives a window of the child the focus.
    app.focus.window_focused = false;
    child.on_deinit = childGone;
    parent.hub.collect_due = true;
    // `-use ID` in the argv of the child: its `.` goes in that container.
    if (use) |id| if (app.root) |root| {
        if (!try @import("widgets/frame.zig").useRoot(root, id)) return parent.it.fail("couldn't create child of window \"{d}\"", .{id});
    };
    // On a shared display the app of the child has a name of its own,
    // for `send` and `winfo interps`.
    if (parent.shared_display) |sh| if (sh.vt.peer) |peer| {
        app.shared_display = peer(sh.ctx, app.gpa, app.sharedHost()) catch null;
        if (app.shared_display != null) _ = child.eval("tk appname [tk appname]") catch {};
    };
}

/// True after `interp delete` of the interpreter or of one above it. It
/// stays until the last call out of it ends, and runs no more scripts.
pub fn deleted(it: *const ztcl.Interp) bool {
    var cur: ?*const ztcl.Interp = it;
    while (cur) |c| : (cur = c.parent) if (c.doomed) return true;
    return false;
}

/// Runs one pass of the app `a` in the loop of `from`. A script of the
/// pass can delete the interpreter of `a`, for example a handler of
/// `interp bgerror` that is an alias into the parent. The pass counts as
/// a call into the interpreter, so ztcl keeps it, and the app, until the
/// pass is over.
pub fn pass(from: *App, a: *App) ztcl.Error!bool {
    const x = a.it;
    if (x.parent == null) return a.passCharged();
    x.active += 1;
    const r = a.passCharged();
    x.active -= 1;
    if (x.active == 0 and deleted(x)) {
        // The end of a call into a deleted interpreter frees it, and an
        // empty script is such a call.
        const saved = from.it.result;
        _ = ztcl.event.runGlobal(from.it, x, "") catch {};
        from.it.result = saved;
    }
    return r;
}

/// `interp delete` of the child: its app ends, with its windows.
fn childGone(it: *ztcl.Interp) void {
    const p = it.user orelse return;
    const app: *App = @ptrCast(@alignCast(p));
    app.hub.collect_due = true;
    app.hub.trim_due = true;
    end(app);
}

/// Ends the app of a child and its place on the shared display.
fn end(app: *App) void {
    const sh = app.shared_display;
    app.deinit();
    if (sh) |d| if (d.vt.close) |close| close(d.ctx);
}

/// For the end of the first app: the apps of the children end first.
pub fn endOthers(owner: *App) void {
    while (owner.hub.apps.items.len > 1) {
        const a = owner.hub.apps.items[owner.hub.apps.items.len - 1];
        a.it.on_deinit = null;
        end(a);
    }
}
