//! The native views of Android for `ztk::android`
//! (docs/dev/native-mobile-ui.md), with the requests, the kinds, and the
//! properties of `ztk::ios` (`platform/ios/views/`), so the Tcl classes
//! of `src/native/ios/` serve both. A request is a list of words:
//!
//!   new KIND ?ROOT?        makes a view, gives its handle
//!   set HANDLE PROP VALUE  sets a property
//!   get HANDLE PROP        gives a property
//!   add HANDLE CHILD       puts a view into a screen or a stack
//!   push NAV SCREEN        pushes a screen on a navigation stack
//!   pop NAV                pops the top screen
//!   root ?HANDLE?          shows a screen or a navigation stack as the
//!                          content of the activity; with no handle, the
//!                          Tk surface again
//!   send HANDLE            sends the action of a control, as a tap does
//!   destroy HANDLE         frees the view
//!
//! Each request runs on the main thread of Android, where the views live:
//! the interpreter runs on the thread of ztk, and `android.zig` hands the
//! request to the main thread and waits (`requestUi`).
//!
//! The kinds, from the framework only (no library):
//!
//!   screen      a `ScrollView` with a vertical `LinearLayout` (the
//!               column) inside, with margins of 16 dp and a gap of 16 dp
//!   navigation  a vertical `LinearLayout` with a `Toolbar` and a
//!               `FrameLayout` that shows the top screen. The arrow of the
//!               toolbar and the back gesture pop the stack with no script.
//!   label       `TextView`
//!   button      `Button`, its style a tint of the accent of the theme
//!   switch      `Switch`
//!   textfield   `EditText` of one line
//!   stack       `LinearLayout`, with the gap as margins of its children
//!
//! The text styles of iOS map to the type scale of Material in sp, so a
//! label follows the font size of the system. The colors map to the
//! attributes of the theme (`textColorPrimary`, `colorAccent`), so they
//! follow the dark mode.
//!
//! A control has an `org.ztk.Listener` (`bundle/dexztk.zig`) with its
//! handle as the id. `fire` comes on the main thread: an action or a
//! change of text goes to the sink as an event of the handle, and the
//! arrow and the back of a navigation stack pop it here.
//!
//! `root` shows a screen or a stack in a window of its own over the Tk
//! surface: a `Dialog` with the theme of the device that fills the screen.
//! The window of `NativeActivity` belongs to the surface of Tk, and Android
//! gives it to the views only before the window opens, so the views need
//! a window of their own. Back of that window (`OnBackInvokedCallback` of
//! Android 13) pops the stack, or at its root sends the app to the
//! background, as Back does for a Tk app.
//!
//! A handle is an index into `entries` plus one, and a freed handle stays
//! empty, so a handle names one view for the life of the app.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");
const event = @import("../../../base/event.zig");
const What = @import("../../../bundle/dexztk.zig").What;

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

pub const Kind = enum {
    screen,
    navigation,
    label,
    button,
    @"switch",
    textfield,
    stack,

    pub fn isController(k: Kind) bool {
        return k == .screen or k == .navigation;
    }
    pub fn isControl(k: Kind) bool {
        return k == .button or k == .@"switch" or k == .textfield;
    }
};

const Align = enum { fill, leading, center, trailing };

const Entry = struct {
    /// A global reference of the view.
    obj: Obj,
    kind: Kind,
    /// The column of a screen.
    column: Obj = null,
    /// The toolbar and the place of the screens of a navigation stack.
    toolbar: Obj = null,
    host: Obj = null,
    /// The screens of a navigation stack, the root first.
    screens: std.ArrayListUnmanaged(u32) = .empty,
    /// The listener of a control or of a navigation stack.
    listener: Obj = null,
    /// The title of a screen, owned.
    title: []u8 = &.{},
    /// The gap of a screen or a stack, in dp, its axis, and its alignment.
    spacing: f32 = 8,
    vertical: bool = true,
    alignment: Align = .fill,
};

/// The receiver of the events of the views.
pub const Sink = struct {
    f: *const fn (ctx: *anyopaque, handle: u32, kind: event.NativeEvent) void,
    ctx: *anyopaque,
};

const usage = "wrong # args: should be \"ztk::android::_view new|set|get|add|push|pop|root|send|destroy ...\"";

/// The classes of `classes.dex`, from `registerNatives`.
var listener_cls: Obj = null;
var back_cls: Obj = null;
/// The views of the process, for `fire`.
var active: ?*Views = null;

pub const Views = struct {
    gpa: std.mem.Allocator,
    sink: Sink,
    entries: std.ArrayListUnmanaged(?Entry) = .empty,
    /// The activity of the request, and the density of its screen.
    activity: Obj = null,
    density: f32 = 1,
    /// The views show in place of the Tk surface.
    native_root: bool = false,
    /// The window of the views (a `Dialog`), its root, and the back
    /// callback of that root.
    dialog: Obj = null,
    root: u32 = 0,
    back_cb: Obj = null,

    pub fn init(v: *Views) void {
        active = v;
    }

    pub fn deinit(v: *Views) void {
        if (active == v) active = null;
        for (v.entries.items) |*e| if (e.*) |*x| {
            x.screens.deinit(v.gpa);
            v.gpa.free(x.title);
        };
        v.entries.deinit(v.gpa);
    }

    /// Runs one request on the main thread, for `activity`. The result or
    /// the error message goes to `out`.
    pub fn request(v: *Views, j: J, activity: Obj, args: []const []const u8, out: *Out) bool {
        if (!j.pushFrame(64)) return fail(v.gpa, out, "out of memory", .{});
        defer j.popFrame();
        v.activity = activity;
        const metrics = j.object(j.object(activity, "getResources", "()Landroid/content/res/Resources;", &.{}), "getDisplayMetrics", "()Landroid/util/DisplayMetrics;", &.{});
        if (metrics != null) {
            v.density = @max(0.5, densityOf(j, metrics));
            j.drop(metrics);
        }
        return v.run(j, args, out) catch |err| switch (err) {
            error.OutOfMemory => fail(v.gpa, out, "out of memory", .{}),
            error.Usage => fail(v.gpa, out, usage, .{}),
        };
    }

    fn run(v: *Views, j: J, args: []const []const u8, out: *Out) error{ OutOfMemory, Usage }!bool {
        const gpa = v.gpa;
        if (args.len == 0) return error.Usage;
        const op = args[0];
        if (eql(op, "new")) return v.new(j, args, out);
        if (eql(op, "root")) {
            if (args.len == 1) return v.tkRoot(j);
            if (args.len != 2) return error.Usage;
            const e = v.lookup(args[1]) orelse return noView(gpa, out, args[1]);
            if (!e.kind.isController()) return fail(gpa, out, "\"{s}\" is not a screen or a navigation stack", .{args[1]});
            return v.showRoot(j, e, out);
        }
        if (args.len < 2) return error.Usage;
        const handle = args[1];
        const e = v.lookup(handle) orelse return noView(gpa, out, handle);
        if (eql(op, "set")) {
            if (args.len != 4) return error.Usage;
            return v.set(j, e, args[2], args[3], out);
        }
        if (eql(op, "get")) {
            if (args.len != 3) return error.Usage;
            return v.get(j, e, args[2], out);
        }
        if (eql(op, "add")) {
            if (args.len != 3) return error.Usage;
            const c = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (c.kind.isController()) return fail(gpa, out, "\"{s}\" is a screen: push it on a navigation stack", .{args[2]});
            const into = switch (e.kind) {
                .screen => e.column,
                .stack => e.obj,
                else => return fail(gpa, out, "\"{s}\" has no views: add to a screen or a stack", .{handle}),
            };
            v.addChild(j, e, into, c.obj);
            return true;
        }
        if (eql(op, "push")) {
            if (args.len != 3) return error.Usage;
            if (e.kind != .navigation) return fail(gpa, out, "\"{s}\" is not a navigation stack", .{handle});
            const s = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (s.kind != .screen) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            const h: u32 = @intCast(index(args[2]).? + 1);
            try e.screens.append(gpa, h);
            v.showTop(j, e);
            return true;
        }
        if (eql(op, "pop")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .navigation) return fail(gpa, out, "\"{s}\" is not a navigation stack", .{handle});
            v.pop(j, e);
            return true;
        }
        if (eql(op, "send")) {
            if (args.len != 2) return error.Usage;
            if (!e.kind.isControl()) return fail(gpa, out, "\"{s}\" is not a control", .{handle});
            switch (e.kind) {
                // performClick runs the listener, as a tap does.
                .button, .@"switch" => _ = j.boolean(e.obj, "performClick", "()Z", &.{}),
                else => v.sink.f(v.sink.ctx, @intCast(index(handle).? + 1), .action),
            }
            return true;
        }
        if (eql(op, "destroy")) {
            if (args.len != 2) return error.Usage;
            v.free(j, e);
            v.entries.items[index(handle).?] = null;
            return true;
        }
        return fail(gpa, out, "bad request \"{s}\": must be add, destroy, get, new, pop, push, root, send, or set", .{op});
    }

    /// `new KIND ?ROOT?`: makes a view and gives its handle.
    fn new(v: *Views, j: J, args: []const []const u8, out: *Out) error{ OutOfMemory, Usage }!bool {
        const gpa = v.gpa;
        if (args.len < 2 or args.len > 3) return error.Usage;
        const kind = std.meta.stringToEnum(Kind, args[1]) orelse
            return fail(gpa, out, "bad kind \"{s}\": must be button, label, navigation, screen, stack, switch, or textfield", .{args[1]});
        var root: ?u32 = null;
        if (kind == .navigation) {
            if (args.len != 3) return fail(gpa, out, "a navigation stack needs its root screen", .{});
            const r = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (r.kind != .screen) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            root = @intCast(index(args[2]).? + 1);
        } else if (args.len != 2) return error.Usage;
        try v.entries.ensureUnusedCapacity(gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        var e = v.make(j, kind, handle) orelse return fail(gpa, out, "Android could not make a {s}", .{@tagName(kind)});
        if (root) |r| {
            try e.screens.append(gpa, r);
        }
        v.entries.appendAssumeCapacity(e);
        if (root != null) v.showTop(j, &v.entries.items[handle - 1].?);
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    fn lookup(v: *Views, handle: []const u8) ?*Entry {
        const i = index(handle) orelse return null;
        if (i >= v.entries.items.len) return null;
        if (v.entries.items[i]) |*e| return e;
        return null;
    }

    fn entryOf(v: *Views, handle: u32) ?*Entry {
        if (handle == 0 or handle > v.entries.items.len) return null;
        if (v.entries.items[handle - 1]) |*e| return e;
        return null;
    }

    fn dp(v: *const Views, n: f32) i32 {
        return @intFromFloat(@round(n * v.density));
    }

    // ---- The kinds ----

    fn make(v: *Views, j: J, kind: Kind, handle: u32) ?Entry {
        const ctx = v.activity;
        const ctx_sig = "(Landroid/content/Context;)V";
        const c: [1]jvalue = .{.{ .l = ctx }};
        var e: Entry = .{ .obj = null, .kind = kind };
        switch (kind) {
            .screen => {
                const scroll = j.new("android/widget/ScrollView", ctx_sig, &c);
                const col = j.new("android/widget/LinearLayout", ctx_sig, &c);
                if (scroll == null or col == null) return null;
                j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
                const m = v.dp(16);
                j.call(col, "setPadding", "(IIII)V", &.{ .{ .i = m }, .{ .i = m }, .{ .i = m }, .{ .i = m } });
                addWith(j, scroll, col, -1, -2);
                e.obj = j.keep(scroll);
                e.column = j.keep(col);
                e.spacing = 16;
            },
            .navigation => {
                const col = j.new("android/widget/LinearLayout", ctx_sig, &c);
                const bar = j.new("android/widget/Toolbar", ctx_sig, &c);
                const host = j.new("android/widget/FrameLayout", ctx_sig, &c);
                if (col == null or bar == null or host == null) return null;
                j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
                addWith(j, col, bar, -1, -2);
                addWeighted(j, col, host);
                e.listener = j.keep(listenerFor(j, handle));
                j.call(bar, "setNavigationOnClickListener", "(Landroid/view/View$OnClickListener;)V", &.{.{ .l = e.listener }});
                e.obj = j.keep(col);
                e.toolbar = j.keep(bar);
                e.host = j.keep(host);
            },
            .label => {
                const t = j.new("android/widget/TextView", ctx_sig, &c) orelse return null;
                e.obj = j.keep(t);
                v.setFont(j, e.obj, "body");
                _ = v.setColor(j, e.obj, "label");
            },
            .button => {
                const b = j.new("android/widget/Button", ctx_sig, &c) orelse return null;
                e.obj = j.keep(b);
                // The text as it is written, as on iOS.
                j.call(e.obj, "setAllCaps", "(Z)V", &.{.{ .i = 0 }});
                v.setButtonStyle(j, e.obj, "filled");
            },
            .@"switch" => {
                const s = j.new("android/widget/Switch", ctx_sig, &c) orelse return null;
                e.obj = j.keep(s);
            },
            .textfield => {
                const t = j.new("android/widget/EditText", ctx_sig, &c) orelse return null;
                e.obj = j.keep(t);
                j.call(e.obj, "setSingleLine", "(Z)V", &.{.{ .i = 1 }});
                // EditorInfo.IME_ACTION_DONE: Return ends the edit.
                j.call(e.obj, "setImeOptions", "(I)V", &.{.{ .i = 6 }});
                v.setFont(j, e.obj, "body");
            },
            .stack => {
                const l = j.new("android/widget/LinearLayout", ctx_sig, &c) orelse return null;
                e.obj = j.keep(l);
                j.call(e.obj, "setOrientation", "(I)V", &.{.{ .i = 1 }});
            },
        }
        if (kind.isControl()) {
            e.listener = j.keep(listenerFor(j, handle));
            const l: [1]jvalue = .{.{ .l = e.listener }};
            switch (kind) {
                .button => j.call(e.obj, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &l),
                .@"switch" => j.call(e.obj, "setOnCheckedChangeListener", "(Landroid/widget/CompoundButton$OnCheckedChangeListener;)V", &l),
                .textfield => {
                    j.call(e.obj, "addTextChangedListener", "(Landroid/text/TextWatcher;)V", &l);
                    j.call(e.obj, "setOnEditorActionListener", "(Landroid/widget/TextView$OnEditorActionListener;)V", &l);
                },
                else => {},
            }
        }
        return e;
    }

    fn free(v: *Views, j: J, e: *Entry) void {
        if (v.root != 0 and v.entryOf(v.root) == e) _ = v.tkRoot(j);
        const parent = j.object(e.obj, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = e.obj }});
            j.drop(parent);
        }
        for ([_]Obj{ e.obj, e.column, e.toolbar, e.host, e.listener }) |o| j.dropGlobal(o);
        e.screens.deinit(v.gpa);
        v.gpa.free(e.title);
    }

    /// Puts `child` at the end of `into`, the column of a screen or a
    /// stack, with the gap of the container and its alignment.
    fn addChild(v: *Views, j: J, e: *Entry, into: Obj, child: Obj) void {
        const parent = j.object(child, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = child }});
            j.drop(parent);
        }
        j.call(into, "addView", "(Landroid/view/View;)V", &.{.{ .l = child }});
        v.layoutChildren(j, e, into);
    }

    /// Gives each child of a column or a stack its size, its gap, and its
    /// alignment: in a vertical one, the width of the container for fill;
    /// in a horizontal one, the height.
    fn layoutChildren(v: *Views, j: J, e: *const Entry, into: Obj) void {
        const n = j.int(into, "getChildCount", "()I", &.{});
        const gap = v.dp(e.spacing);
        var i: i32 = 0;
        while (i < n) : (i += 1) {
            const child = j.object(into, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }});
            defer j.drop(child);
            const fill = e.alignment == .fill;
            // MATCH_PARENT -1, WRAP_CONTENT -2.
            const w: i32 = if (e.vertical) (if (fill) -1 else -2) else -2;
            const h: i32 = if (e.vertical) -2 else (if (fill) -1 else -2);
            const lp = j.new("android/widget/LinearLayout$LayoutParams", "(II)V", &.{ .{ .i = w }, .{ .i = h } });
            defer j.drop(lp);
            const before = if (i == 0) 0 else gap;
            j.call(lp, "setMargins", "(IIII)V", &.{ .{ .i = if (e.vertical) 0 else before }, .{ .i = if (e.vertical) before else 0 }, .{ .i = 0 }, .{ .i = 0 } });
            const gravity: i32 = if (e.vertical) switch (e.alignment) {
                .fill, .leading => 0x800003,
                .center => 1,
                .trailing => 0x800005,
            } else switch (e.alignment) {
                .fill, .leading => 48,
                .center => 16,
                .trailing => 80,
            };
            j.setField(lp, "gravity", gravity);
            j.call(child, "setLayoutParams", "(Landroid/view/ViewGroup$LayoutParams;)V", &.{.{ .l = lp }});
        }
    }

    // ---- The navigation stack ----

    /// Shows the top screen in the host of the stack, with its title and
    /// the arrow of the toolbar when the stack can pop.
    fn showTop(v: *Views, j: J, nav: *Entry) void {
        const top = nav.screens.getLastOrNull() orelse return;
        const s = v.entryOf(top) orelse return;
        j.call(nav.host, "removeAllViews", "()V", &.{});
        const parent = j.object(s.obj, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = s.obj }});
            j.drop(parent);
        }
        addWith(j, nav.host, s.obj, -1, -1);
        const title = j.string(v.gpa, s.title);
        defer j.drop(title);
        j.call(nav.toolbar, "setTitle", "(Ljava/lang/CharSequence;)V", &.{.{ .l = title }});
        const can_pop = nav.screens.items.len > 1;
        const arrow: Obj = if (can_pop) j.themeDrawable(v.activity, attr(j, "homeAsUpIndicator") orelse 0) else null;
        defer j.drop(arrow);
        j.call(nav.toolbar, "setNavigationIcon", "(Landroid/graphics/drawable/Drawable;)V", &.{.{ .l = arrow }});
    }

    fn pop(v: *Views, j: J, nav: *Entry) void {
        if (nav.screens.items.len <= 1) return;
        _ = nav.screens.pop();
        v.showTop(j, nav);
    }

    /// Back of the root: a navigation stack pops while it can; at its root
    /// screen, and for a screen, the app goes to the background, as Back
    /// does for a Tk app.
    fn back(v: *Views, j: J, e: *Entry) void {
        if (e.kind == .navigation and e.screens.items.len > 1) return v.pop(j, e);
        _ = j.boolean(v.activity, "moveTaskToBack", "(Z)Z", &.{.{ .i = 1 }});
    }

    // ---- The root ----

    /// Shows a screen or a stack in place of the Tk surface. The views
    /// live in a window of their own: a `Dialog` with the theme of the
    /// device that fills the screen. `NativeActivity` keeps the surface of
    /// its own window for Tk, and that surface stays under the dialog, so
    /// `root` with no handle shows it again at once. Back goes to the
    /// callback of the dialog (`OnBackInvokedCallback`, Android 13).
    fn showRoot(v: *Views, j: J, e: *Entry, out: *Out) bool {
        if (v.dialog == null) {
            const theme = j.staticInt("android/R$style", "Theme_DeviceDefault_DayNight") orelse 0;
            const d = j.new("android/app/Dialog", "(Landroid/content/Context;I)V", &.{ .{ .l = v.activity }, .{ .i = theme } });
            if (d == null) return fail(v.gpa, out, "Android could not make the window of the views", .{});
            v.dialog = j.keep(d);
            // No title area: a stack has its own toolbar (Window.FEATURE_NO_TITLE 1).
            _ = j.boolean(v.dialog, "requestWindowFeature", "(I)Z", &.{.{ .i = 1 }});
            // Back reaches the callback, and a tap out of the views does nothing.
            j.call(v.dialog, "setCancelable", "(Z)V", &.{.{ .i = @intFromBool(back_cls == null) }});
            const win = j.object(v.dialog, "getWindow", "()Landroid/view/Window;", &.{});
            defer j.drop(win);
            // The full screen, with no dim behind it (FLAG_DIM_BEHIND 2),
            // and the window grows smaller for the keyboard (SOFT_INPUT_ADJUST_RESIZE 16).
            j.call(win, "setLayout", "(II)V", &.{ .{ .i = -1 }, .{ .i = -1 } });
            j.call(win, "clearFlags", "(I)V", &.{.{ .i = 2 }});
            j.call(win, "setSoftInputMode", "(I)V", &.{.{ .i = 16 }});
            // Back as a key, before the back callback of Android 13 takes it.
            j.call(v.dialog, "setOnKeyListener", "(Landroid/content/DialogInterface$OnKeyListener;)V", &.{.{ .l = listenerFor(j, 0) }});
        }
        const parent = j.object(e.obj, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = e.obj }});
            j.drop(parent);
        }
        // The content keeps clear of the status bar and the bar of the gesture.
        j.call(e.obj, "setFitsSystemWindows", "(Z)V", &.{.{ .i = 1 }});
        j.call(v.dialog, "setContentView", "(Landroid/view/View;)V", &.{.{ .l = e.obj }});
        if (j.failed()) return fail(v.gpa, out, "Android could not show the view", .{});
        v.setRootBack(j, @intCast(v.handleOf(e)));
        if (!j.boolean(v.dialog, "isShowing", "()Z", &.{})) j.call(v.dialog, "show", "()V", &.{});
        v.lightBars(j);
        v.native_root = true;
        return true;
    }

    /// Gives the status bar and the navigation bar over the window of the
    /// views dark icons on a light theme and light icons on a dark one
    /// (SYSTEM_UI_FLAG_LIGHT_STATUS_BAR 0x2000, LIGHT_NAVIGATION_BAR 0x10).
    fn lightBars(v: *Views, j: J) void {
        const c: u32 = @bitCast(v.color(j, "systemBackground") orelse @as(i32, -1));
        const r: f32 = @floatFromInt((c >> 16) & 0xff);
        const g: f32 = @floatFromInt((c >> 8) & 0xff);
        const b: f32 = @floatFromInt(c & 0xff);
        const light = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 >= 0.5;
        const win = j.object(v.dialog, "getWindow", "()Landroid/view/Window;", &.{});
        defer j.drop(win);
        const decor = j.object(win, "getDecorView", "()Landroid/view/View;", &.{});
        defer j.drop(decor);
        const flags = j.int(decor, "getSystemUiVisibility", "()I", &.{});
        const bits: i32 = 0x2000 | 0x10;
        j.call(decor, "setSystemUiVisibility", "(I)V", &.{.{ .i = if (light) flags | bits else flags & ~bits }});
    }

    /// Shows the Tk surface again: the window of the views goes.
    fn tkRoot(v: *Views, j: J) bool {
        if (v.dialog == null) return true;
        v.setRootBack(j, 0);
        j.call(v.dialog, "dismiss", "()V", &.{});
        v.native_root = false;
        return true;
    }

    /// The back callback of the window of the views for the root `handle`,
    /// or none for 0.
    fn setRootBack(v: *Views, j: J, handle: u32) void {
        if (back_cls == null or v.dialog == null) return;
        const dispatcher = j.object(v.dialog, "getOnBackInvokedDispatcher", "()Landroid/window/OnBackInvokedDispatcher;", &.{});
        defer j.drop(dispatcher);
        if (dispatcher == null) return;
        if (v.back_cb != null) {
            j.call(dispatcher, "unregisterOnBackInvokedCallback", "(Landroid/window/OnBackInvokedCallback;)V", &.{.{ .l = v.back_cb }});
            j.dropGlobal(v.back_cb);
            v.back_cb = null;
        }
        v.root = handle;
        if (handle == 0) return;
        v.back_cb = j.keep(j.newOf(back_cls, "(J)V", &.{.{ .j = handle }}));
        j.call(dispatcher, "registerOnBackInvokedCallback", "(ILandroid/window/OnBackInvokedCallback;)V", &.{ .{ .i = 0 }, .{ .l = v.back_cb } });
    }

    fn handleOf(v: *Views, e: *const Entry) i64 {
        for (v.entries.items, 0..) |*x, i| if (x.*) |*y| if (y == e) return @intCast(i + 1);
        return 0;
    }

    // ---- The properties ----

    fn set(v: *Views, j: J, e: *Entry, prop: []const u8, value: []const u8, out: *Out) bool {
        const gpa = v.gpa;
        const o = e.obj;
        if (!e.kind.isController()) {
            if (eql(prop, "hidden")) {
                const b = parseBool(value) orelse return badBool(gpa, out, value);
                // View.GONE 8, VISIBLE 0: a hidden view takes no room, as in a UIStackView.
                j.call(o, "setVisibility", "(I)V", &.{.{ .i = if (b) 8 else 0 }});
                return true;
            }
            if (eql(prop, "accessibilityLabel")) {
                const s = j.string(gpa, value);
                defer j.drop(s);
                j.call(o, "setContentDescription", "(Ljava/lang/CharSequence;)V", &.{.{ .l = s }});
                return true;
            }
            // Android has no hint of accessibility for a view. TalkBack
            // reads the hint of a text field (setHint), so the option
            // keeps its value with no effect.
            if (eql(prop, "accessibilityHint")) return true;
        }
        if (e.kind.isControl() and eql(prop, "enabled")) {
            const b = parseBool(value) orelse return badBool(gpa, out, value);
            j.call(o, "setEnabled", "(Z)V", &.{.{ .i = @intFromBool(b) }});
            return true;
        }
        switch (e.kind) {
            .screen => if (eql(prop, "title")) {
                const t = gpa.dupe(u8, value) catch return fail(gpa, out, "out of memory", .{});
                gpa.free(e.title);
                e.title = t;
                // A screen on top of a stack shows its new title.
                for (v.entries.items) |*x| if (x.*) |*nav| if (nav.kind == .navigation) {
                    if (nav.screens.getLastOrNull()) |top| if (v.entryOf(top) == e) v.showTop(j, nav);
                };
                return true;
            },
            // Android has no large title: the option keeps its value.
            .navigation => if (eql(prop, "largeTitles")) {
                _ = parseBool(value) orelse return badBool(gpa, out, value);
                return true;
            },
            .label => {
                if (eql(prop, "text")) return setText(j, gpa, o, value);
                if (eql(prop, "font")) {
                    if (style(value) == null) return fail(gpa, out, "bad font \"{s}\": must be body, callout, caption, caption2, footnote, headline, largeTitle, subheadline, title, title2, or title3", .{value});
                    v.setFont(j, o, value);
                    return true;
                }
                if (eql(prop, "color")) {
                    if (!v.setColor(j, o, value)) return fail(gpa, out, "bad color \"{s}\": must be a color of the system, such as label or systemBlue, or #RRGGBB", .{value});
                    return true;
                }
                if (eql(prop, "lines")) {
                    const n = std.fmt.parseInt(i32, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
                    j.call(o, "setMaxLines", "(I)V", &.{.{ .i = if (n <= 0) std.math.maxInt(i32) else n }});
                    return true;
                }
                if (eql(prop, "align")) {
                    // View.TEXT_ALIGNMENT_VIEW_START 5, CENTER 4, VIEW_END 6; left and right as on a screen of left to right.
                    const al: i32 = if (eql(value, "natural") or eql(value, "left")) 5 else if (eql(value, "center")) 4 else if (eql(value, "right")) 6 else return fail(gpa, out, "bad align \"{s}\": must be center, left, natural, or right", .{value});
                    j.call(o, "setTextAlignment", "(I)V", &.{.{ .i = al }});
                    return true;
                }
            },
            .button => {
                if (eql(prop, "text")) return setText(j, gpa, o, value);
                if (eql(prop, "style")) {
                    if (!isButtonStyle(value)) return fail(gpa, out, "bad style \"{s}\": must be bordered, filled, gray, plain, or tinted", .{value});
                    v.setButtonStyle(j, o, value);
                    return true;
                }
            },
            .@"switch" => if (eql(prop, "on")) {
                const b = parseBool(value) orelse return badBool(gpa, out, value);
                // A change from the script gives no action, as on iOS.
                j.call(o, "setOnCheckedChangeListener", "(Landroid/widget/CompoundButton$OnCheckedChangeListener;)V", &.{.{ .l = null }});
                j.call(o, "setChecked", "(Z)V", &.{.{ .i = @intFromBool(b) }});
                j.call(o, "setOnCheckedChangeListener", "(Landroid/widget/CompoundButton$OnCheckedChangeListener;)V", &.{.{ .l = e.listener }});
                return true;
            },
            .textfield => {
                if (eql(prop, "text")) return setText(j, gpa, o, value);
                if (eql(prop, "placeholder")) {
                    const s = j.string(gpa, value);
                    defer j.drop(s);
                    j.call(o, "setHint", "(Ljava/lang/CharSequence;)V", &.{.{ .l = s }});
                    return true;
                }
                if (eql(prop, "secure")) {
                    const b = parseBool(value) orelse return badBool(gpa, out, value);
                    // InputType.TYPE_CLASS_TEXT 1, with TYPE_TEXT_VARIATION_PASSWORD 0x80.
                    j.call(o, "setInputType", "(I)V", &.{.{ .i = if (b) 0x81 else 0x1 }});
                    return true;
                }
            },
            .stack => {
                if (eql(prop, "axis")) {
                    const vertical = if (eql(value, "vertical")) true else if (eql(value, "horizontal")) false else return fail(gpa, out, "bad axis \"{s}\": must be horizontal or vertical", .{value});
                    e.vertical = vertical;
                    j.call(o, "setOrientation", "(I)V", &.{.{ .i = @intFromBool(vertical) }});
                    v.layoutChildren(j, e, o);
                    return true;
                }
                if (eql(prop, "spacing")) {
                    const n = std.fmt.parseFloat(f32, value) catch return fail(gpa, out, "expected number but got \"{s}\"", .{value});
                    if (!std.math.isFinite(n)) return fail(gpa, out, "expected number but got \"{s}\"", .{value});
                    e.spacing = std.math.clamp(n, 0, 10000);
                    v.layoutChildren(j, e, o);
                    return true;
                }
                if (eql(prop, "alignment")) {
                    e.alignment = std.meta.stringToEnum(Align, value) orelse return fail(gpa, out, "bad alignment \"{s}\": must be center, fill, leading, or trailing", .{value});
                    v.layoutChildren(j, e, o);
                    return true;
                }
            },
        }
        return fail(gpa, out, "unknown property \"{s}\" of a {s}", .{ prop, @tagName(e.kind) });
    }

    fn get(v: *Views, j: J, e: *Entry, prop: []const u8, out: *Out) bool {
        const gpa = v.gpa;
        const o = e.obj;
        if (e.kind == .screen and eql(prop, "title")) {
            out.appendSlice(gpa, e.title) catch return false;
            return true;
        }
        const text_getter: ?[*:0]const u8 = switch (e.kind) {
            .label, .textfield, .button => if (eql(prop, "text")) "getText" else if (e.kind == .textfield and eql(prop, "placeholder")) "getHint" else null,
            else => null,
        };
        if (text_getter) |name| {
            const t = j.object(o, name, "()Ljava/lang/CharSequence;", &.{});
            defer j.drop(t);
            j.utf8(gpa, t, out) catch return false;
            return true;
        }
        const b: ?bool = if (e.kind == .@"switch" and eql(prop, "on"))
            j.boolean(o, "isChecked", "()Z", &.{})
        else if (!e.kind.isController() and eql(prop, "hidden"))
            j.int(o, "getVisibility", "()I", &.{}) != 0
        else if (e.kind.isControl() and eql(prop, "enabled"))
            j.boolean(o, "isEnabled", "()Z", &.{})
        else
            null;
        if (b) |x| {
            out.appendSlice(gpa, if (x) "1" else "0") catch return false;
            return true;
        }
        return fail(gpa, out, "property \"{s}\" of a {s} cannot be read", .{ prop, @tagName(e.kind) });
    }

    /// A text style of iOS as a size in sp and a weight of the type scale
    /// of Material: the size follows the font size of the system.
    fn setFont(v: *Views, j: J, o: Obj, name: []const u8) void {
        _ = v;
        const s = style(name) orelse return;
        // TypedValue.COMPLEX_UNIT_SP 2.
        j.call(o, "setTextSize", "(IF)V", &.{ .{ .i = 2 }, .{ .i = @bitCast(s.sp) } });
        const family = if (s.medium) "sans-serif-medium" else "sans-serif";
        const fam = j.string(std.heap.page_allocator, family);
        defer j.drop(fam);
        const face = j.staticObject("android/graphics/Typeface", "create", "(Ljava/lang/String;I)Landroid/graphics/Typeface;", &.{ .{ .l = fam }, .{ .i = 0 } });
        defer j.drop(face);
        j.call(o, "setTypeface", "(Landroid/graphics/Typeface;)V", &.{.{ .l = face }});
    }

    /// A color of the system of iOS as an attribute of the theme or a
    /// fixed color, or #RRGGBB. False for an unknown name.
    fn setColor(v: *Views, j: J, o: Obj, name: []const u8) bool {
        const c = v.color(j, name) orelse return false;
        j.call(o, "setTextColor", "(I)V", &.{.{ .i = c }});
        return true;
    }

    fn color(v: *Views, j: J, name: []const u8) ?i32 {
        if (name.len == 7 and name[0] == '#') {
            const rgb = std.fmt.parseInt(u32, name[1..], 16) catch return null;
            return @bitCast(0xff000000 | rgb);
        }
        const themed = [_][2][]const u8{
            .{ "label", "textColorPrimary" },          .{ "secondaryLabel", "textColorSecondary" },
            .{ "tertiaryLabel", "textColorTertiary" }, .{ "placeholderText", "textColorHint" },
            .{ "tint", "colorAccent" },                .{ "systemBackground", "colorBackground" },
            .{ "buttonNormal", "colorButtonNormal" },
        };
        for (themed) |t| if (eql(name, t[0])) {
            var buf: [32]u8 = undefined;
            const field = std.fmt.bufPrintSentinel(&buf, "{s}", .{t[1]}, 0) catch return null;
            const id = attr(j, field) orelse return null;
            return j.themeColor(v.activity, id, @bitCast(@as(u32, 0xff808080)));
        };
        const fixed = [_]struct { []const u8, u32 }{
            .{ "systemBlue", 0x007aff },   .{ "systemRed", 0xff3b30 },    .{ "systemGreen", 0x34c759 },
            .{ "systemOrange", 0xff9500 }, .{ "systemYellow", 0xffcc00 }, .{ "systemPink", 0xff2d55 },
            .{ "systemPurple", 0xaf52de }, .{ "systemTeal", 0x30b0c7 },   .{ "systemIndigo", 0x5856d6 },
            .{ "systemGray", 0x8e8e93 },   .{ "black", 0x000000 },        .{ "white", 0xffffff },
        };
        for (fixed) |f| if (eql(name, f[0])) return @bitCast(0xff000000 | f[1]);
        return null;
    }

    /// The styles of a button of iOS with the accent of the theme: filled
    /// (the accent with the text of the window), tinted (a light accent),
    /// gray and bordered (the gray of the buttons of the theme,
    /// `colorButtonNormal`), plain (only the text).
    fn setButtonStyle(v: *Views, j: J, o: Obj, name: []const u8) void {
        const accent = v.color(j, "tint") orelse @as(i32, @bitCast(@as(u32, 0xff1a73e8)));
        const text = v.color(j, "label") orelse @as(i32, @bitCast(@as(u32, 0xff000000)));
        const bg = v.color(j, "systemBackground") orelse @as(i32, @bitCast(@as(u32, 0xffffffff)));
        const gray = v.color(j, "buttonNormal") orelse @as(i32, @bitCast(@as(u32, 0xffe0e0e0)));
        const tint: ?i32, const fg: i32 = if (eql(name, "filled"))
            .{ accent, bg }
        else if (eql(name, "tinted"))
            .{ (accent & 0x00ffffff) | @as(i32, 0x33000000), accent }
        else if (eql(name, "plain"))
            .{ @as(i32, 0), accent }
        else
            .{ gray, text };
        const list: Obj = if (tint) |t| j.staticObject("android/content/res/ColorStateList", "valueOf", "(I)Landroid/content/res/ColorStateList;", &.{.{ .i = t }}) else null;
        defer j.drop(list);
        j.call(o, "setBackgroundTintList", "(Landroid/content/res/ColorStateList;)V", &.{.{ .l = list }});
        j.call(o, "setTextColor", "(I)V", &.{.{ .i = fg }});
    }
};

const jvalue = @import("../../../sys/android.zig").jvalue;

/// The type scale of Material for the text styles of iOS.
const Style = struct { sp: f32, medium: bool };

fn style(name: []const u8) ?Style {
    const table = [_]struct { []const u8, Style }{
        .{ "largeTitle", .{ .sp = 32, .medium = false } }, .{ "title", .{ .sp = 28, .medium = false } },
        .{ "title2", .{ .sp = 24, .medium = false } },     .{ "title3", .{ .sp = 22, .medium = false } },
        .{ "headline", .{ .sp = 16, .medium = true } },    .{ "body", .{ .sp = 16, .medium = false } },
        .{ "callout", .{ .sp = 15, .medium = false } },    .{ "subheadline", .{ .sp = 14, .medium = false } },
        .{ "footnote", .{ .sp = 13, .medium = false } },   .{ "caption", .{ .sp = 12, .medium = false } },
        .{ "caption2", .{ .sp = 11, .medium = true } },
    };
    for (table) |t| if (eql(name, t[0])) return t[1];
    return null;
}

fn isButtonStyle(name: []const u8) bool {
    for ([_][]const u8{ "bordered", "filled", "gray", "plain", "tinted" }) |s| if (eql(name, s)) return true;
    return false;
}

/// An attribute of `android.R.attr` by name.
fn attr(j: J, name: [*:0]const u8) ?i32 {
    return j.staticInt("android/R$attr", name);
}

fn densityOf(j: J, metrics: Obj) f32 {
    return j.floatField(metrics, "density");
}

/// A new `org.ztk.Listener` with the handle as its id.
fn listenerFor(j: J, handle: u32) Obj {
    if (listener_cls == null) return null;
    return j.newOf(listener_cls, "(J)V", &.{.{ .j = handle }});
}

/// Adds `child` to `group` with a width and a height (-1 match, -2 wrap).
fn addWith(j: J, group: Obj, child: Obj, w: i32, h: i32) void {
    j.call(group, "addView", "(Landroid/view/View;II)V", &.{ .{ .l = child }, .{ .i = w }, .{ .i = h } });
}

/// Adds `child` to a vertical `LinearLayout` with the rest of its height.
fn addWeighted(j: J, group: Obj, child: Obj) void {
    const lp = j.new("android/widget/LinearLayout$LayoutParams", "(IIF)V", &.{ .{ .i = -1 }, .{ .i = 0 }, .{ .i = @bitCast(@as(f32, 1)) } });
    defer j.drop(lp);
    j.call(group, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = child }, .{ .l = lp } });
}

fn setText(j: J, gpa: std.mem.Allocator, o: Obj, value: []const u8) bool {
    const s = j.string(gpa, value);
    defer j.drop(s);
    j.call(o, "setText", "(Ljava/lang/CharSequence;)V", &.{.{ .l = s }});
    return true;
}

// ---- The native methods of org.ztk.Listener ----

/// Loads the classes of `classes.dex` with the class loader of the
/// activity and registers `fire` and `fireZ`. On the main thread, at the
/// creation of the activity. Gives false for an APK with no dex.
pub fn registerNatives(j: J, activity: Obj) bool {
    if (listener_cls != null) return true;
    const loader = j.object(activity, "getClassLoader", "()Ljava/lang/ClassLoader;", &.{});
    defer j.drop(loader);
    const cls = loadClass(j, loader, "org.ztk.Listener");
    if (cls == null) return false;
    const natives = [_]jni.Native{
        .{ .name = "fire", .sig = "(JILjava/lang/Object;J)V", .f = @ptrCast(&fire) },
        .{ .name = "fireZ", .sig = "(JILjava/lang/Object;J)Z", .f = @ptrCast(&fireZ) },
    };
    if (!j.register(cls, &natives)) {
        j.dropGlobal(cls);
        return false;
    }
    listener_cls = cls;
    if ((j.staticInt("android/os/Build$VERSION", "SDK_INT") orelse 0) >= 33) back_cls = loadClass(j, loader, "org.ztk.Back");
    return true;
}

fn loadClass(j: J, loader: Obj, name: []const u8) Obj {
    const s = j.string(std.heap.page_allocator, name);
    defer j.drop(s);
    const c = j.object(loader, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;", &.{.{ .l = s }});
    if (c == null) return null;
    return j.keep(c);
}

fn fire(env: *@import("../../../sys/android.zig").JNIEnv, _: Obj, id: i64, what: i32, obj: Obj, n: i64) callconv(.c) void {
    _ = handleFire(.{ .env = env }, id, what, obj, n);
}

/// The result of a listener method that returns a boolean: true when ztk
/// handled the event (Back in the window of the views). Else the default
/// of the view goes on: Return closes the keyboard.
fn fireZ(env: *@import("../../../sys/android.zig").JNIEnv, _: Obj, id: i64, what: i32, obj: Obj, n: i64) callconv(.c) u8 {
    return @intFromBool(handleFire(.{ .env = env }, id, what, obj, n));
}

/// An event of a listener, on the main thread: Back and the arrow of a
/// navigation stack pop it, and the events of the controls go to the sink
/// of the views. Gives true when the event is handled here.
fn handleFire(j: J, id: i64, what: i32, obj: Obj, n: i64) bool {
    const v = active orelse return false;
    const w = std.enums.fromInt(What, what) orelse return false;
    // A key of the window of the views: Back (KEYCODE_BACK 4) goes to the
    // root at its release (KeyEvent.ACTION_UP 1), and both of its events stay here.
    if (w == .dialog_key) {
        if (n != 4) return false;
        if (j.int(obj, "getAction", "()I", &.{}) == 1) {
            if (v.entryOf(v.root)) |root| v.back(j, root);
        }
        return true;
    }
    if (id <= 0 or id > std.math.maxInt(u32)) return false;
    const handle: u32 = @intCast(id);
    const e = v.entryOf(handle) orelse return false;
    // The back of the root window: pop, or the app to the background.
    if (w == .back) {
        v.back(j, e);
        return true;
    }
    // The arrow of the toolbar of a navigation stack.
    if (e.kind == .navigation) {
        if (w == .click) v.pop(j, e);
        return true;
    }
    const kind: ?event.NativeEvent = switch (w) {
        .click, .checked, .editor_action => .action,
        .text_after => .changed,
        else => null,
    };
    if (kind) |k| v.sink.f(v.sink.ctx, handle, k);
    // The default of the view goes on: the done key closes the keyboard.
    return false;
}

// ---- Small helpers ----

fn eql(x: []const u8, y: []const u8) bool {
    return std.mem.eql(u8, x, y);
}

fn index(handle: []const u8) ?usize {
    const n = std.fmt.parseInt(usize, handle, 10) catch return null;
    if (n == 0) return null;
    return n - 1;
}

fn parseBool(s: []const u8) ?bool {
    for ([_][]const u8{ "1", "true", "yes", "on" }) |t| if (std.ascii.eqlIgnoreCase(s, t)) return true;
    for ([_][]const u8{ "0", "false", "no", "off" }) |f| if (std.ascii.eqlIgnoreCase(s, f)) return false;
    return null;
}

fn fail(gpa: std.mem.Allocator, out: *Out, comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}

fn badBool(gpa: std.mem.Allocator, out: *Out, value: []const u8) bool {
    return fail(gpa, out, "expected boolean value but got \"{s}\"", .{value});
}

fn noView(gpa: std.mem.Allocator, out: *Out, handle: []const u8) bool {
    return fail(gpa, out, "no native view \"{s}\"", .{handle});
}

test "android views: the text styles and the button styles of iOS" {
    try std.testing.expectEqual(@as(f32, 16), style("body").?.sp);
    try std.testing.expect(style("headline").?.medium);
    try std.testing.expect(style("display") == null);
    try std.testing.expect(isButtonStyle("tinted"));
    try std.testing.expect(!isButtonStyle("outlined"));
    try std.testing.expectEqual(@as(?bool, true), parseBool("yes"));
    try std.testing.expectEqual(@as(?usize, 2), index("3"));
    try std.testing.expect(index("0") == null);
}
