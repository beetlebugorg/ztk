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
//!   snapshot               the PNG of the window of the views, as
//!                          base64, or nothing when the Tk surface is the
//!                          root (`snapshot.zig`)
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
//!   image       `ImageView` (`image.zig`)
//!   button      `Button`, its style a tint of the accent of the theme
//!   switch      `Switch`
//!   segmented   a row of buttons (`choice.zig`)
//!   picker      `Spinner` (`choice.zig`)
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
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");
const event = @import("../../../base/event.zig");
const What = @import("../../../bundle/dexztk.zig").What;
const lists = @import("list.zig");
const photos = @import("photos.zig");
const images = @import("image.zig");
const rows = @import("rows.zig");
const choice = @import("choice.zig");
const tabs = @import("tabs.zig");
const menus = @import("../menus.zig");

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

pub const Kind = enum {
    screen,
    list,
    navigation,
    label,
    /// An image view (`image.zig`).
    image,
    button,
    @"switch",
    /// A segmented control and a picker of one item (`choice.zig`).
    segmented,
    picker,
    /// A date picker: a field that opens a dialog, or the pickers of the
    /// framework in the page (`DatePicker`, `TimePicker`).
    datepicker,
    textfield,
    /// A text of many lines that grows with its text.
    textview,
    stack,
    /// An alert or an action sheet (`list.zig`).
    alert,
    /// The photo picker of the system (`photos.zig`).
    photos,
    /// A tab screen: the host of the selected tab over the tab bar
    /// (`tabs.zig`).
    tabs,

    pub fn isController(k: Kind) bool {
        return k == .screen or k == .list or k == .navigation or k == .tabs;
    }
    /// A screen of a navigation stack: a screen or a list.
    pub fn isScreen(k: Kind) bool {
        return k == .screen or k == .list;
    }
    pub fn isControl(k: Kind) bool {
        return k == .button or k == .@"switch" or k == .textfield or k == .datepicker or k == .segmented or k == .picker;
    }
};

const Align = enum { fill, leading, center, trailing };

const Entry = struct {
    /// A global reference of the view.
    obj: Obj,
    kind: Kind,
    /// The column of a screen.
    column: Obj = null,
    /// The toolbar and the place of the screens of a navigation stack; the
    /// tab bar and the place of the selected tab of a tab screen.
    toolbar: Obj = null,
    host: Obj = null,
    /// The screens of a navigation stack, the root first; the screens and
    /// the stacks of the tabs of a tab screen, in their order.
    screens: std.ArrayListUnmanaged(u32) = .empty,
    /// The index of the selected tab of a tab screen, or of the selected
    /// item of a picker.
    selected: usize = 0,
    /// The row of buttons over the keyboard of a text field or a text
    /// view (a `LinearLayout`), or null.
    accessory: Obj = null,
    /// The color of a label (empty for `label`) and the style of a button,
    /// for a change of the dark mode (`schemeChanged`).
    color_name: [16]u8 = undefined,
    color_len: u8 = 0,
    button_style: [8]u8 = undefined,
    button_style_len: u8 = 0,
    /// The date of a date picker in seconds since 1970, its mode (time 0,
    /// date 1, date and time 2), and its style (compact 0, inline 1,
    /// wheels 2, automatic 3). `column` and `host` hold its `DatePicker`
    /// and its `TimePicker` when it shows them.
    date: i64 = 0,
    date_mode: u8 = 1,
    date_style: u8 = 0,
    /// The keyboard of a text field (an index of `keyboards`), and its
    /// `-secure`: both make its input type.
    keyboard: u8 = 0,
    secure: bool = false,
    /// The search field of a list (a `SearchView`), and the editing mode.
    search: Obj = null,
    editing: bool = false,
    /// The listener of a control or of a navigation stack.
    listener: Obj = null,
    /// The title of a screen, owned.
    title: []u8 = &.{},
    /// The gap of a screen or a stack, in dp, its axis, and its alignment.
    spacing: f32 = 8,
    vertical: bool = true,
    alignment: Align = .fill,
    /// The state of a list or of an alert (`list.zig`).
    list: ?*lists.List = null,
    alert: ?*lists.Alert = null,
    /// The state of a photo picker (`photos.zig`).
    pick: ?*photos.Pick = null,
};

/// The answer of the script to a question of a view
/// (`Platform.nativeQuery`), on the thread of ztk: `android.zig` runs it
/// while the main thread waits.
pub const Asker = struct {
    f: *const fn (ctx: *anyopaque, gpa: std.mem.Allocator, handle: u32, args: []const []const u8, out: *Out) bool,
    ctx: *anyopaque,
};

/// The receiver of the events of the views.
/// True during a `send` of `invoke`: the listener runs, and its event does
/// not go to the core, because `invoke` runs the command itself.
var quiet_send: bool = false;

/// Gives an event of a view to the core, apart from the action or the
/// change of a `send` of `invoke`.
fn emit(v: anytype, handle: u32, kind: event.NativeEvent) void {
    if (quiet_send and kind != .closed) return;
    v.sink.f(v.sink.ctx, handle, kind);
}

pub const Sink = struct {
    f: *const fn (ctx: *anyopaque, handle: u32, kind: event.NativeEvent) void,
    ctx: *anyopaque,
};

const usage = "wrong # args: should be \"ztk::android::_view new|set|get|add|push|pop|root|send|destroy ...\"";

/// The classes of `classes.dex`, from `registerNatives`.
pub var listener_cls: Obj = null;
var back_cls: Obj = null;
var adapter_cls: Obj = null;
var picker_cls: Obj = null;
/// The views of the process, for `fire`.
var active: ?*Views = null;

/// True while the native views of `ztk::android` show in place of the Tk
/// surface, on the main thread: a Tk widget there has no keyboard.
pub fn coversTk() bool {
    const v = active orelse return false;
    return v.native_root and v.dialog != null;
}

pub const Views = struct {
    gpa: std.mem.Allocator,
    sink: Sink,
    entries: std.ArrayListUnmanaged(?Entry) = .empty,
    /// The activity of the request, and the density of its screen.
    activity: Obj = null,
    density: f32 = 1,
    /// The views show in place of the Tk surface.
    native_root: bool = false,
    /// The screen stays on: FLAG_KEEP_SCREEN_ON on the window of the
    /// activity and on the window of the views
    /// (`ztk::android::app configure -keepawake 1`).
    keep_awake: bool = false,
    /// The window of the views (a `Dialog`), its root, and the back
    /// callback of that root.
    dialog: Obj = null,
    root: u32 = 0,
    back_cb: Obj = null,
    /// The questions to the script, from `Platform.nativeQuery`.
    asker: ?Asker = null,
    /// The content of the window of the views: the root over the place
    /// of the row of buttons over the keyboard, and the text view or the
    /// text field whose row shows there.
    frame: Obj = null,
    slot: Obj = null,
    accessory_place: Obj = null,
    accessory_owner: u32 = 0,
    /// The photo picker that shows (its handle, or 0), the activity
    /// `org.ztk.Picker` while it runs, and the root folder of the file
    /// commands, where the picked files go (`photos.zig`).
    picking: u32 = 0,
    picker_act: Obj = null,
    photo_root: ?[]u8 = null,
    /// The background of the theme when the views last took their colors.
    scheme_bg: i32 = 0,
    /// True while a request types in a search field: its listener asks
    /// no question.
    typing: bool = false,
    /// True while the adapter asks: the asker waits a short time for the
    /// thread of ztk, and sets `missed` when it gives up.
    limit: bool = false,
    missed: bool = false,

    pub fn init(v: *Views) void {
        active = v;
    }

    /// Asks the script a question of the view `handle`, such as `{rows 0}`.
    /// False when the script has no answer.
    pub fn ask(v: *Views, handle: u32, args: []const []const u8, out: *Out) bool {
        const q = v.asker orelse return false;
        return q.f(q.ctx, v.gpa, handle, args, out);
    }

    /// A question of the adapter, with the limit of time of the asker.
    fn askRow(v: *Views, handle: u32, args: []const []const u8, out: *Out) bool {
        v.limit = true;
        defer v.limit = false;
        return v.ask(handle, args, out);
    }

    pub fn deinit(v: *Views) void {
        if (active == v) active = null;
        for (v.entries.items) |*e| if (e.*) |*x| {
            x.screens.deinit(v.gpa);
            v.gpa.free(x.title);
        };
        v.entries.deinit(v.gpa);
        if (v.photo_root) |r| v.gpa.free(r);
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
        if (eql(op, "snapshot")) {
            if (args.len != 1) return error.Usage;
            // With the Tk surface as the root, ztk::snapshot draws the scene.
            if (!v.native_root or v.dialog == null) return true;
            return @import("snapshot.zig").take(j, gpa, v.dialog, out);
        }
        if (eql(op, "keepawake")) {
            if (args.len == 1) {
                try out.appendSlice(gpa, if (v.keep_awake) "1" else "0");
                return true;
            }
            if (args.len != 2) return error.Usage;
            v.keep_awake = eql(args[1], "1");
            v.applyKeepAwake(j, v.activity);
            v.applyKeepAwake(j, v.dialog);
            return true;
        }
        if (eql(op, "root")) {
            if (args.len == 1) return v.tkRoot(j);
            if (args.len != 2) return error.Usage;
            const e = v.lookup(args[1]) orelse return noView(gpa, out, args[1]);
            if (!e.kind.isController()) return fail(gpa, out, "\"{s}\" is not a screen, a navigation stack, or a tab screen", .{args[1]});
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
            if (!s.kind.isScreen()) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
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
        // send HANDLE ?quiet?: with quiet, no event goes to the core (`quiet_send`),
        // because `invoke` runs the command itself. performClick runs the
        // listener on this thread, inside the send.
        if (eql(op, "send")) {
            if (args.len != 2 and !(args.len == 3 and eql(args[2], "quiet"))) return error.Usage;
            if (!e.kind.isControl()) return fail(gpa, out, "\"{s}\" is not a control", .{handle});
            quiet_send = args.len == 3;
            defer quiet_send = false;
            switch (e.kind) {
                // performClick runs the listener, as a tap does.
                .button, .@"switch" => _ = j.boolean(e.obj, "performClick", "()Z", &.{}),
                // A click of the selected item of a segmented control.
                .segmented => {
                    const i = choice.segmentedSelected(j, e.obj);
                    const b = if (i >= 0) j.object(e.obj, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }}) else null;
                    defer j.drop(b);
                    if (b != null) {
                        _ = j.boolean(b, "performClick", "()Z", &.{});
                    } else emit(v, @intCast(index(handle).? + 1), .action);
                },
                else => emit(v, @intCast(index(handle).? + 1), .action),
            }
            return true;
        }
        const h32: u32 = @intCast(index(handle).? + 1);
        if (eql(op, "insert") or eql(op, "delete")) {
            if (args.len < 3) return error.Usage;
            const l = e.list orelse return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            return rows.change(gpa, j, l, e.column, e.listener, eql(op, "insert"), args[2], args[3..], out);
        }
        if (eql(op, "reload")) {
            if (args.len != 2) return error.Usage;
            const l = e.list orelse return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            l.counted = false;
            j.call(l.adapter, "notifyDataSetChanged", "()V", &.{});
            return true;
        }
        if (eql(op, "select")) {
            if (args.len != 4) return error.Usage;
            if (e.list == null) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            var reply: Out = .empty;
            defer reply.deinit(gpa);
            _ = v.ask(h32, &.{ "select", args[2], args[3] }, &reply);
            return true;
        }
        if (eql(op, "swipeactions") or eql(op, "swipe")) {
            const want: usize = if (eql(op, "swipe")) 5 else 4;
            if (args.len != want) return error.Usage;
            if (e.list == null) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            for (args[2..]) |a| _ = std.fmt.parseInt(i32, a, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{a});
            var reply: Out = .empty;
            defer reply.deinit(gpa);
            if (want == 5) {
                _ = v.ask(h32, &.{ "swiped", args[2], args[3], args[4] }, &reply);
                return true;
            }
            _ = v.ask(h32, &.{ "actions", args[2], args[3] }, &reply);
            var labels: std.ArrayListUnmanaged([]const u8) = .empty;
            defer labels.deinit(gpa);
            try lists.actionLabels(gpa, reply.items, &labels);
            try out.print(gpa, "{d}", .{labels.items.len});
            return true;
        }
        if (eql(op, "cell")) {
            if (args.len != 4) return error.Usage;
            const l = e.list orelse return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            return lists.setCell(gpa, l, args[2], args[3], out);
        }
        if (e.kind == .photos and (eql(op, "present") or eql(op, "pick"))) {
            const pk = e.pick.?;
            if (eql(op, "present")) {
                if (args.len != 2) return error.Usage;
                if (picker_cls == null) return fail(gpa, out, "the APK has no photo picker", .{});
                v.closePicker(j);
                v.picking = h32;
                const intent = j.new("android/content/Intent", "(Landroid/content/Context;Ljava/lang/Class;)V", &.{ .{ .l = v.activity }, .{ .l = picker_cls } });
                j.call(v.activity, "startActivity", "(Landroid/content/Intent;)V", &.{.{ .l = intent }});
                return true;
            }
            if (pk.done) return fail(gpa, out, "the picker has closed", .{});
            if (v.picking == h32) v.closePicker(j);
            const root = v.photoRoot(j) orelse return fail(gpa, out, "no folder for the photos", .{});
            for (args[2..]) |path| {
                if (pk.full()) break;
                photos.takeFile(j, gpa, root, pk, path);
            }
            v.postAnswer(j, e);
            return true;
        }
        if (eql(op, "button") or eql(op, "present") or eql(op, "press")) {
            const al = e.alert orelse return fail(gpa, out, "\"{s}\" is not an alert", .{handle});
            if (eql(op, "button")) {
                if (args.len != 4) return error.Usage;
                const bstyle = std.meta.stringToEnum(lists.ButtonStyle, args[3]) orelse return fail(gpa, out, "bad button style \"{s}\": must be cancel, default, or destructive", .{args[3]});
                const label = try gpa.dupe(u8, args[2]);
                errdefer gpa.free(label);
                try al.labels.append(gpa, label);
                try al.styles.append(gpa, bstyle);
                return true;
            }
            if (eql(op, "present")) {
                if (args.len != 2) return error.Usage;
                return v.present(j, al, out);
            }
            if (args.len != 3) return error.Usage;
            const i = std.fmt.parseInt(usize, args[2], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[2]});
            if (al.dialog != null) j.call(al.dialog, "dismiss", "()V", &.{});
            var reply: Out = .empty;
            defer reply.deinit(gpa);
            var num: [24]u8 = undefined;
            _ = v.ask(h32, &.{ "button", std.fmt.bufPrint(&num, "{d}", .{i}) catch unreachable }, &reply);
            return true;
        }
        if (eql(op, "search") or eql(op, "move")) {
            if (e.list == null) return fail(gpa, out, "\"{s}\" is not a list", .{handle});
            var reply: Out = .empty;
            defer reply.deinit(gpa);
            if (eql(op, "search")) {
                if (args.len != 3) return error.Usage;
                // The text goes in the field with its listener quiet, and
                // the script gets one question.
                const t = j.string(gpa, args[2]);
                defer j.drop(t);
                v.typing = true;
                j.call(e.search, "setQuery", "(Ljava/lang/CharSequence;Z)V", &.{ .{ .l = t }, .{ .i = 0 } });
                v.typing = false;
                _ = v.ask(h32, &.{ "search", args[2] }, &reply);
                return true;
            }
            if (args.len != 6) return error.Usage;
            for (args[2..6]) |a| _ = std.fmt.parseInt(i32, a, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{a});
            _ = v.ask(h32, &.{ "move", args[2], args[3], args[4], args[5] }, &reply);
            return true;
        }
        if (eql(op, "focus") or eql(op, "blur")) {
            if (args.len != 2) return error.Usage;
            if (e.kind != .textfield and e.kind != .textview) return fail(gpa, out, "\"{s}\" is not a text field or a text view", .{handle});
            v.focus(j, e.obj, eql(op, "focus"));
            return true;
        }
        if (eql(op, "tab")) {
            if (args.len != 5) return error.Usage;
            if (e.kind != .tabs) return fail(gpa, out, "\"{s}\" is not a tab screen", .{handle});
            const c = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (c.kind != .screen and c.kind != .list and c.kind != .navigation)
                return fail(gpa, out, "\"{s}\" is not a screen or a navigation stack", .{args[2]});
            try e.screens.append(gpa, @intCast(index(args[2]).? + 1));
            v.addTabItem(j, e, args[3], args[4]);
            return true;
        }
        if (eql(op, "destroy")) {
            if (args.len != 2) return error.Usage;
            v.free(j, e);
            v.entries.items[index(handle).?] = null;
            return true;
        }
        return fail(gpa, out, "bad request \"{s}\": must be add, blur, button, cell, destroy, focus, get, move, new, pick, pop, present, press, push, reload, root, search, select, send, set, swipe, swipeactions, or tab", .{op});
    }

    /// `new KIND ?ROOT?`, `new list STYLE`, `new alert STYLE TITLE
    /// MESSAGE`: makes a view and gives its handle.
    fn new(v: *Views, j: J, args: []const []const u8, out: *Out) error{ OutOfMemory, Usage }!bool {
        const gpa = v.gpa;
        if (args.len >= 2 and eql(args[1], "alert")) return v.newAlert(args, out);
        if (args.len >= 2 and eql(args[1], "photos")) return v.newPhotos(j, args, out);
        if (args.len < 2 or args.len > 3) return error.Usage;
        const kind = std.meta.stringToEnum(Kind, args[1]) orelse
            return fail(gpa, out, "bad kind \"{s}\": must be alert, button, datepicker, label, list, navigation, photos, screen, stack, switch, tabs, textfield, or textview", .{args[1]});
        var root: ?u32 = null;
        if (kind == .navigation) {
            if (args.len != 3) return fail(gpa, out, "a navigation stack needs its root screen", .{});
            const r = v.lookup(args[2]) orelse return noView(gpa, out, args[2]);
            if (!r.kind.isScreen()) return fail(gpa, out, "\"{s}\" is not a screen", .{args[2]});
            root = @intCast(index(args[2]).? + 1);
        } else if (kind == .list) {
            // The style of a table of iOS: a list of Android has one look.
            if (args.len != 3) return error.Usage;
            if (!eql(args[2], "grouped") and !eql(args[2], "insetGrouped") and !eql(args[2], "plain"))
                return fail(gpa, out, "bad style \"{s}\": must be grouped, insetGrouped, or plain", .{args[2]});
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

    pub fn dp(v: *const Views, n: f32) i32 {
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
            .image => {
                const im = images.make(j, ctx) orelse return null;
                e.obj = j.keep(im);
            },
            .segmented => {
                const row = choice.makeSegmented(j, ctx) orelse return null;
                e.obj = j.keep(row);
            },
            .picker => {
                const p = choice.makePicker(j, ctx) orelse return null;
                e.obj = j.keep(p);
            },
            .textfield => {
                const t = j.new("android/widget/EditText", ctx_sig, &c) orelse return null;
                e.obj = j.keep(t);
                j.call(e.obj, "setSingleLine", "(Z)V", &.{.{ .i = 1 }});
                // EditorInfo.IME_ACTION_DONE: Return ends the edit.
                j.call(e.obj, "setImeOptions", "(I)V", &.{.{ .i = 6 }});
                v.setFont(j, e.obj, "body");
            },
            .datepicker => {
                const col = j.new("android/widget/LinearLayout", ctx_sig, &c) orelse return null;
                e.obj = j.keep(col);
                j.call(e.obj, "setOrientation", "(I)V", &.{.{ .i = 1 }});
                e.date = nowSeconds(j);
            },
            .textview => {
                const t = j.new("android/widget/EditText", ctx_sig, &c) orelse return null;
                e.obj = j.keep(t);
                // InputType.TYPE_CLASS_TEXT 1, TYPE_TEXT_FLAG_MULTI_LINE
                // 0x20000, TYPE_TEXT_FLAG_CAP_SENTENCES 0x4000: Return
                // starts a new line.
                j.call(e.obj, "setInputType", "(I)V", &.{.{ .i = 0x24001 }});
                j.call(e.obj, "setSingleLine", "(Z)V", &.{.{ .i = 0 }});
                // Gravity.TOP | START: the text starts at the top.
                j.call(e.obj, "setGravity", "(I)V", &.{.{ .i = 48 | 0x800003 }});
                v.setFont(j, e.obj, "body");
                e.listener = j.keep(listenerFor(j, handle));
                const l: [1]jvalue = .{.{ .l = e.listener }};
                j.call(e.obj, "addTextChangedListener", "(Landroid/text/TextWatcher;)V", &l);
                j.call(e.obj, "setOnFocusChangeListener", "(Landroid/view/View$OnFocusChangeListener;)V", &l);
            },
            .stack => {
                const l = j.new("android/widget/LinearLayout", ctx_sig, &c) orelse return null;
                e.obj = j.keep(l);
                j.call(e.obj, "setOrientation", "(I)V", &.{.{ .i = 1 }});
            },
            .list => {
                if (adapter_cls == null) return null;
                // A column: the search field (gone with -search 0) over
                // the ListView.
                const col = j.new("android/widget/LinearLayout", ctx_sig, &c);
                const sv = j.new("android/widget/SearchView", ctx_sig, &c);
                const lv = j.new("android/widget/ListView", ctx_sig, &c);
                if (col == null or sv == null or lv == null) return null;
                const st = v.gpa.create(lists.List) catch return null;
                st.* = .{ .handle = handle, .adapter = j.keep(j.newOf(adapter_cls, "(J)V", &.{.{ .j = handle }})) };
                j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
                j.call(sv, "setIconifiedByDefault", "(Z)V", &.{.{ .i = 0 }});
                j.call(sv, "setVisibility", "(I)V", &.{.{ .i = 8 }});
                addWith(j, col, sv, -1, -2);
                addWeighted(j, col, lv);
                e.obj = j.keep(col);
                e.column = j.keep(lv);
                e.search = j.keep(sv);
                e.list = st;
                e.listener = j.keep(listenerFor(j, handle));
                j.call(e.search, "setOnQueryTextListener", "(Landroid/widget/SearchView$OnQueryTextListener;)V", &.{.{ .l = e.listener }});
                j.call(e.column, "setAdapter", "(Landroid/widget/ListAdapter;)V", &.{.{ .l = st.adapter }});
                j.call(e.column, "setOnItemClickListener", "(Landroid/widget/AdapterView$OnItemClickListener;)V", &.{.{ .l = e.listener }});
                j.call(e.column, "setOnItemLongClickListener", "(Landroid/widget/AdapterView$OnItemLongClickListener;)V", &.{.{ .l = e.listener }});
            },
            .tabs => {
                const col = j.new("android/widget/LinearLayout", ctx_sig, &c);
                const host = j.new("android/widget/FrameLayout", ctx_sig, &c);
                const line = j.new("android/view/View", ctx_sig, &c);
                const bar = j.new("android/widget/LinearLayout", ctx_sig, &c);
                if (col == null or host == null or line == null or bar == null) return null;
                j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
                addWeighted(j, col, host);
                // A line of the secondary color over the bar.
                const sec: u32 = @bitCast(v.color(j, "secondaryLabel") orelse @as(i32, -8355712));
                j.call(line, "setBackgroundColor", "(I)V", &.{.{ .i = @bitCast((sec & 0xffffff) | 0x33000000) }});
                addWith(j, col, line, -1, @max(1, v.dp(0.5)));
                j.call(bar, "setPadding", "(IIII)V", &.{ .{ .i = 0 }, .{ .i = v.dp(6) }, .{ .i = 0 }, .{ .i = v.dp(6) } });
                addWith(j, col, bar, -1, -2);
                e.listener = j.keep(listenerFor(j, handle));
                e.obj = j.keep(col);
                e.host = j.keep(host);
                e.toolbar = j.keep(bar);
            },
            .alert, .photos => return null,
        }
        if (kind.isControl()) {
            e.listener = j.keep(listenerFor(j, handle));
            const l: [1]jvalue = .{.{ .l = e.listener }};
            switch (kind) {
                .button => j.call(e.obj, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &l),
                .@"switch" => j.call(e.obj, "setOnCheckedChangeListener", "(Landroid/widget/CompoundButton$OnCheckedChangeListener;)V", &l),
                .datepicker => v.buildPicker(j, &e),
                .picker => j.call(e.obj, "setOnItemSelectedListener", "(Landroid/widget/AdapterView$OnItemSelectedListener;)V", &l),
                .textfield => {
                    j.call(e.obj, "addTextChangedListener", "(Landroid/text/TextWatcher;)V", &l);
                    j.call(e.obj, "setOnEditorActionListener", "(Landroid/widget/TextView$OnEditorActionListener;)V", &l);
                    j.call(e.obj, "setOnFocusChangeListener", "(Landroid/view/View$OnFocusChangeListener;)V", &l);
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
        if (v.accessory_owner != 0 and v.entryOf(v.accessory_owner) == e) v.showAccessory(j, null, 0);
        for ([_]Obj{ e.obj, e.column, e.toolbar, e.host, e.listener, e.accessory, e.search }) |o| j.dropGlobal(o);
        e.screens.deinit(v.gpa);
        v.gpa.free(e.title);
        if (e.list) |l| {
            j.dropGlobal(l.adapter);
            l.deinit(v.gpa);
            v.gpa.destroy(l);
        }
        if (e.pick) |pk| {
            pk.closed = true;
            if (v.picking == pk.handle) v.closePicker(j);
            pk.deinit(v.gpa);
            v.gpa.destroy(pk);
        }
        if (e.alert) |al| {
            if (al.dialog != null) {
                j.call(al.dialog, "dismiss", "()V", &.{});
                j.dropGlobal(al.dialog);
            }
            al.deinit(v.gpa);
            v.gpa.destroy(al);
        }
    }

    // ---- Lists and alerts (list.zig) ----

    // ---- The photo picker (photos.zig) ----

    /// `new photos LIMIT FILTER FORMAT`: a picker with no activity yet;
    /// it starts at `present`.
    fn newPhotos(v: *Views, j: J, args: []const []const u8, out: *Out) error{ OutOfMemory, Usage }!bool {
        const gpa = v.gpa;
        if (args.len != 5) return error.Usage;
        const png = if (eql(args[4], "png")) true else if (eql(args[4], "original")) false else return fail(gpa, out, "bad format \"{s}\": must be original or png", .{args[4]});
        const limit = std.fmt.parseInt(u32, args[2], 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{args[2]});
        const filter = std.meta.stringToEnum(photos.Filter, args[3]) orelse return fail(gpa, out, "bad filter \"{s}\": must be any, images, or videos", .{args[3]});
        try v.entries.ensureUnusedCapacity(gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        const pk = try gpa.create(photos.Pick);
        pk.* = .{ .handle = handle, .limit = limit, .filter = filter, .png = png };
        v.entries.appendAssumeCapacity(.{ .obj = null, .kind = .photos, .pick = pk, .listener = j.keep(listenerFor(j, handle)) });
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    /// The root folder of the file commands, where the picked files go.
    fn photoRoot(v: *Views, j: J) ?[]const u8 {
        if (v.photo_root == null) v.photo_root = photos.root(j, v.gpa, v.activity);
        return v.photo_root;
    }

    /// Ends the picker of the system and the activity `org.ztk.Picker`, if
    /// they show. The script gets no answer from them.
    fn closePicker(v: *Views, j: J) void {
        v.picking = 0;
        if (v.picker_act == null) return;
        j.call(v.picker_act, "finishActivity", "(I)V", &.{.{ .i = 1 }});
        j.call(v.picker_act, "finish", "()V", &.{});
        j.dropGlobal(v.picker_act);
        v.picker_act = null;
    }

    /// Gives the script `picked PATH ...` from the queue of the main
    /// thread, after the request or the activity that made the paths: the
    /// command of the script destroys the picker.
    fn postAnswer(v: *Views, j: J, e: *Entry) void {
        _ = v;
        const looper = j.staticObject("android/os/Looper", "getMainLooper", "()Landroid/os/Looper;", &.{});
        defer j.drop(looper);
        const handler = j.new("android/os/Handler", "(Landroid/os/Looper;)V", &.{.{ .l = looper }});
        defer j.drop(handler);
        _ = j.boolean(handler, "post", "(Ljava/lang/Runnable;)Z", &.{.{ .l = e.listener }});
    }

    /// The answer of a picker: `picked PATH ...`, once.
    fn answerPick(v: *Views, e: *Entry, handle: u32) void {
        const pk = e.pick orelse return;
        if (pk.done or pk.closed) return;
        pk.done = true;
        var words: std.ArrayListUnmanaged([]const u8) = .empty;
        defer words.deinit(v.gpa);
        words.append(v.gpa, "picked") catch return;
        for (pk.paths.items) |x| words.append(v.gpa, x) catch return;
        var reply: Out = .empty;
        defer reply.deinit(v.gpa);
        _ = v.ask(handle, words.items, &reply);
    }

    /// `org.ztk.Picker.onCreate`: starts the picker of the system for the
    /// picker that shows.
    fn pickerStart(v: *Views, j: J, act: Obj) void {
        const e = v.entryOf(v.picking) orelse return j.call(act, "finish", "()V", &.{});
        const pk = e.pick orelse return j.call(act, "finish", "()V", &.{});
        j.dropGlobal(v.picker_act);
        // keep frees the local reference of act: the calls after it use
        // the global one.
        v.picker_act = j.keep(act);
        const intent = photos.intent(j, pk);
        defer j.drop(intent);
        if (intent != null) j.call(v.picker_act, "startActivityForResult", "(Landroid/content/Intent;I)V", &.{ .{ .l = intent }, .{ .i = 1 } });
        if (intent == null) {
            // No picker on this device: an empty pick, as Cancel.
            v.closePicker(j);
            v.postAnswer(j, e);
        }
    }

    /// `org.ztk.Picker.onActivityResult`: the picked items become files,
    /// the activity ends, and the script gets their paths.
    fn pickerResult(v: *Views, j: J, act: Obj, code: i32, data: Obj) void {
        const e = v.entryOf(v.picking) orelse return j.call(act, "finish", "()V", &.{});
        const pk = e.pick orelse return;
        // Activity.RESULT_OK -1.
        if (code == -1) if (v.photoRoot(j)) |root| {
            var uris: std.ArrayListUnmanaged(Obj) = .empty;
            defer uris.deinit(v.gpa);
            photos.items(j, v.gpa, data, &uris);
            for (uris.items) |uri| {
                if (!pk.full()) photos.takeUri(j, v.gpa, act, root, pk, uri);
                j.drop(uri);
            }
        };
        j.call(act, "finish", "()V", &.{});
        j.dropGlobal(v.picker_act);
        v.picker_act = null;
        v.picking = 0;
        v.postAnswer(j, e);
    }

    /// `new alert STYLE TITLE MESSAGE`: an alert with no view yet; the
    /// dialog comes at `present`.
    fn newAlert(v: *Views, args: []const []const u8, out: *Out) error{ OutOfMemory, Usage }!bool {
        const gpa = v.gpa;
        if (args.len != 5) return error.Usage;
        const sheet = if (eql(args[2], "sheet")) true else if (eql(args[2], "alert")) false else return fail(gpa, out, "bad style \"{s}\": must be alert or sheet", .{args[2]});
        try v.entries.ensureUnusedCapacity(gpa, 1);
        const handle: u32 = @intCast(v.entries.items.len + 1);
        const al = try gpa.create(lists.Alert);
        errdefer gpa.destroy(al);
        const title = try gpa.dupe(u8, args[3]);
        errdefer gpa.free(title);
        al.* = .{ .handle = handle, .sheet = sheet, .title = title, .message = try gpa.dupe(u8, args[4]) };
        v.entries.appendAssumeCapacity(.{ .obj = null, .kind = .alert, .alert = al });
        try out.print(gpa, "{d}", .{handle});
        return true;
    }

    /// Shows an alert as an `AlertDialog` over the window of the views or
    /// over the Tk window.
    fn present(v: *Views, j: J, al: *lists.Alert, out: *Out) bool {
        const gpa = v.gpa;
        lists.layoutButtons(gpa, al) catch return fail(gpa, out, "out of memory", .{});
        const b = j.new("android/app/AlertDialog$Builder", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        if (b == null) return fail(gpa, out, "Android could not make the alert", .{});
        const listener = listenerFor(j, al.handle);
        const lsig = "(Ljava/lang/CharSequence;Landroid/content/DialogInterface$OnClickListener;)Landroid/app/AlertDialog$Builder;";
        if (al.title.len > 0) {
            const t = j.string(gpa, al.title);
            _ = j.object(b, "setTitle", "(Ljava/lang/CharSequence;)Landroid/app/AlertDialog$Builder;", &.{.{ .l = t }});
        }
        if (al.items.items.len > 0) {
            var labels: std.ArrayListUnmanaged([]const u8) = .empty;
            defer labels.deinit(gpa);
            var red: std.ArrayListUnmanaged(bool) = .empty;
            defer red.deinit(gpa);
            for (al.items.items) |i| {
                labels.append(gpa, al.labels.items[i]) catch return fail(gpa, out, "out of memory", .{});
                red.append(gpa, al.styles.items[i] == .destructive) catch return fail(gpa, out, "out of memory", .{});
            }
            const arr = v.itemArray(j, labels.items, red.items);
            _ = j.object(b, "setItems", "([Ljava/lang/CharSequence;Landroid/content/DialogInterface$OnClickListener;)Landroid/app/AlertDialog$Builder;", &.{ .{ .l = arr }, .{ .l = listener } });
        } else if (al.message.len > 0) {
            const m = j.string(gpa, al.message);
            _ = j.object(b, "setMessage", "(Ljava/lang/CharSequence;)Landroid/app/AlertDialog$Builder;", &.{.{ .l = m }});
        }
        const buttons = [_]struct { ?usize, [*:0]const u8 }{
            .{ al.positive, "setPositiveButton" },
            .{ al.negative, "setNegativeButton" },
            .{ al.neutral, "setNeutralButton" },
        };
        for (buttons) |bt| if (bt[0]) |i| {
            const s = j.string(gpa, al.labels.items[i]);
            _ = j.object(b, bt[1], lsig, &.{ .{ .l = s }, .{ .l = listener } });
        };
        // A tap out of the alert does not close it: the script waits for a button.
        _ = j.object(b, "setCancelable", "(Z)Landroid/app/AlertDialog$Builder;", &.{.{ .i = 0 }});
        const d = j.object(b, "create", "()Landroid/app/AlertDialog;", &.{});
        if (d == null) return fail(gpa, out, "Android could not make the alert", .{});
        al.dialog = j.keep(d);
        j.call(al.dialog, "show", "()V", &.{});
        // A destructive button is red (DialogInterface.BUTTON_POSITIVE -1, BUTTON_NEUTRAL -3).
        const red = v.color(j, "systemRed") orelse 0;
        for ([_]struct { ?usize, i32 }{ .{ al.positive, -1 }, .{ al.neutral, -3 } }) |bt| if (bt[0]) |i| {
            if (al.styles.items[i] != .destructive) continue;
            const button = j.object(al.dialog, "getButton", "(I)Landroid/widget/Button;", &.{.{ .i = bt[1] }});
            j.call(button, "setTextColor", "(I)V", &.{.{ .i = red }});
            j.drop(button);
        };
        return true;
    }

    /// The items of a list of choices: a destructive one in red, as an
    /// action sheet of iOS shows it.
    fn itemArray(v: *Views, j: J, labels: []const []const u8, red: []const bool) Obj {
        const arr = j.stringArray(v.gpa, labels);
        if (arr == null) return null;
        const red_color = v.color(j, "systemRed") orelse return arr;
        for (labels, red, 0..) |label, r, i| {
            if (!r) continue;
            const s = j.string(v.gpa, label);
            defer j.drop(s);
            const span = j.new("android/text/SpannableString", "(Ljava/lang/CharSequence;)V", &.{.{ .l = s }});
            defer j.drop(span);
            const fg = j.new("android/text/style/ForegroundColorSpan", "(I)V", &.{.{ .i = red_color }});
            defer j.drop(fg);
            if (span == null or fg == null) continue;
            const n = j.int(span, "length", "()I", &.{});
            // Spanned.SPAN_EXCLUSIVE_EXCLUSIVE 33.
            j.call(span, "setSpan", "(Ljava/lang/Object;III)V", &.{ .{ .l = fg }, .{ .i = 0 }, .{ .i = n }, .{ .i = 33 } });
            j.setElement(arr, @intCast(i), span);
        }
        return arr;
    }

    /// A tap on a button of an alert: the script runs `button INDEX`.
    fn alertClick(v: *Views, al: *lists.Alert, which: i64) void {
        const i = al.buttonOf(which) orelse return;
        var reply: Out = .empty;
        defer reply.deinit(v.gpa);
        var num: [24]u8 = undefined;
        _ = v.ask(al.handle, &.{ "button", std.fmt.bufPrint(&num, "{d}", .{i}) catch unreachable }, &reply);
    }

    /// A tap on a row of a list: `select SECTION ROW`.
    fn listSelect(v: *Views, l: *lists.List, position: i64) void {
        const p = l.posAt(position) orelse return;
        if (p.row < 0) return;
        var reply: Out = .empty;
        defer reply.deinit(v.gpa);
        var b1: [16]u8 = undefined;
        var b2: [16]u8 = undefined;
        _ = v.ask(l.handle, &.{ "select", fmtInt(&b1, p.section), fmtInt(&b2, p.row) }, &reply);
    }

    /// A long tap on a row: a menu of its swipe actions, or false when it has none.
    fn listActions(v: *Views, j: J, l: *lists.List, position: i64) bool {
        const gpa = v.gpa;
        const p = l.posAt(position) orelse return false;
        if (p.row < 0) return false;
        var reply: Out = .empty;
        defer reply.deinit(gpa);
        var b1: [16]u8 = undefined;
        var b2: [16]u8 = undefined;
        if (!v.ask(l.handle, &.{ "actions", fmtInt(&b1, p.section), fmtInt(&b2, p.row) }, &reply)) return false;
        var labels: std.ArrayListUnmanaged([]const u8) = .empty;
        defer labels.deinit(gpa);
        var red: std.ArrayListUnmanaged(bool) = .empty;
        defer red.deinit(gpa);
        lists.actionItems(gpa, reply.items, &labels, &red) catch return false;
        if (labels.items.len == 0) return false;
        l.menu = p;
        const b = j.new("android/app/AlertDialog$Builder", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        const arr = v.itemArray(j, labels.items, red.items);
        _ = j.object(b, "setItems", "([Ljava/lang/CharSequence;Landroid/content/DialogInterface$OnClickListener;)Landroid/app/AlertDialog$Builder;", &.{ .{ .l = arr }, .{ .l = listenerFor(j, l.handle) } });
        _ = j.object(b, "show", "()Landroid/app/AlertDialog;", &.{});
        return true;
    }

    /// A tap on an action of the menu of a row: `swiped SECTION ROW INDEX`.
    fn listSwiped(v: *Views, l: *lists.List, which: i64) void {
        if (which < 0 or l.menu.row < 0) return;
        var reply: Out = .empty;
        defer reply.deinit(v.gpa);
        var b1: [16]u8 = undefined;
        var b2: [16]u8 = undefined;
        var b3: [16]u8 = undefined;
        _ = v.ask(l.handle, &.{ "swiped", fmtInt(&b1, l.menu.section), fmtInt(&b2, l.menu.row), fmtInt(&b3, @intCast(which)) }, &reply);
        l.menu = .{ .section = -1, .row = -1 };
    }

    /// `getCount` of the adapter: the rows of each section, and a row for
    /// the title of each section with a title.
    fn listCount(v: *Views, l: *lists.List) i32 {
        if (l.counted) return @intCast(l.rows.items.len);
        const gpa = v.gpa;
        l.rows.clearRetainingCapacity();
        v.missed = false;
        var reply: Out = .empty;
        defer reply.deinit(gpa);
        if (!v.askRow(l.handle, &.{"sections"}, &reply)) return 0;
        const n = lists.answerInt(reply.items, 0, 1000);
        var s: i32 = 0;
        while (s < n) : (s += 1) {
            var b: [16]u8 = undefined;
            reply.clearRetainingCapacity();
            _ = v.askRow(l.handle, &.{ "title", fmtInt(&b, s) }, &reply);
            if (reply.items.len > 0) l.rows.append(gpa, .{ .section = s, .row = -1 }) catch return 0;
            reply.clearRetainingCapacity();
            _ = v.askRow(l.handle, &.{ "rows", fmtInt(&b, s) }, &reply);
            const m = lists.answerInt(reply.items, 0, 100000);
            var r: i32 = 0;
            while (r < m) : (r += 1) l.rows.append(gpa, .{ .section = s, .row = r }) catch return 0;
        }
        // After a question with no answer in time, the late reload of the
        // asker counts again.
        l.counted = !v.missed;
        return @intCast(l.rows.items.len);
    }

    /// `getView` of the adapter: the view of the title of a section, or of a
    /// row that the script fills in its method `cell`.
    fn listView(v: *Views, j: J, l: *lists.List, position: i64, old: Obj) Obj {
        const gpa = v.gpa;
        const p = l.posAt(position) orelse return null;
        var b1: [16]u8 = undefined;
        var b2: [16]u8 = undefined;
        // A view of the list that scrolled out, of the same kind: a
        // `TextView` for a title, and a `LinearLayout` for a row.
        const is_row = old != null and j.isInstance(old, "android/widget/LinearLayout");
        if (p.row < 0) {
            var title: Out = .empty;
            defer title.deinit(gpa);
            _ = v.askRow(l.handle, &.{ "title", fmtInt(&b1, p.section) }, &title);
            if (old != null and !is_row) {
                _ = setText(j, gpa, old, title.items);
                _ = v.setColor(j, old, "secondaryLabel");
                return old;
            }
            const t = v.textView(j, title.items, "subheadline", "secondaryLabel");
            const m = v.dp(16);
            j.call(t, "setPadding", "(IIII)V", &.{ .{ .i = m }, .{ .i = m }, .{ .i = m }, .{ .i = v.dp(6) } });
            return t;
        }
        l.text.clearRetainingCapacity();
        l.detail.clearRetainingCapacity();
        l.indent = 0;
        l.accessory = .none;
        l.filling = true;
        var reply: Out = .empty;
        defer reply.deinit(gpa);
        _ = v.askRow(l.handle, &.{ "cell", fmtInt(&b1, p.section), fmtInt(&b2, p.row) }, &reply);
        l.filling = false;
        // Each row has a column (the text and the detail) and the mark at
        // the end, with the detail and the mark gone when empty, so a row
        // that scrolled out takes the content of the next one.
        const row = if (is_row) old else v.newRow(j);
        if (row == null) return null;
        j.call(row, "setPadding", "(IIII)V", &.{ .{ .i = v.dp(16 + 16 * @as(f32, @floatFromInt(l.indent))) }, .{ .i = v.dp(8) }, .{ .i = v.dp(16) }, .{ .i = v.dp(8) } });
        const child_sig = "(I)Landroid/view/View;";
        const col = j.object(row, "getChildAt", child_sig, &.{.{ .i = 0 }});
        defer j.drop(col);
        const text = j.object(col, "getChildAt", child_sig, &.{.{ .i = 0 }});
        defer j.drop(text);
        const detail = j.object(col, "getChildAt", child_sig, &.{.{ .i = 1 }});
        defer j.drop(detail);
        const mark_view = j.object(row, "getChildAt", child_sig, &.{.{ .i = 1 }});
        defer j.drop(mark_view);
        _ = setText(j, gpa, text, l.text.items);
        _ = setText(j, gpa, detail, l.detail.items);
        _ = v.setColor(j, text, "label");
        _ = v.setColor(j, detail, "secondaryLabel");
        // View.VISIBLE 0, View.GONE 8.
        j.call(detail, "setVisibility", "(I)V", &.{.{ .i = if (l.detail.items.len > 0) 0 else 8 }});
        const mark: ?struct { []const u8, []const u8 } = switch (l.accessory) {
            .none => null,
            .disclosure => .{ "\u{203a}", "secondaryLabel" },
            .checkmark => .{ "\u{2713}", "tint" },
            .detail => .{ "\u{24d8}", "tint" },
        };
        if (mark) |mk| {
            _ = setText(j, gpa, mark_view, mk[0]);
            _ = v.setColor(j, mark_view, mk[1]);
        }
        j.call(mark_view, "setVisibility", "(I)V", &.{.{ .i = if (mark != null) 0 else 8 }});
        rows.appearIn(j, l, p, row);
        return row;
    }

    /// The views of an empty row of a list (`listView`).
    fn newRow(v: *Views, j: J) Obj {
        const ctx_sig = "(Landroid/content/Context;)V";
        const row = j.new("android/widget/LinearLayout", ctx_sig, &.{.{ .l = v.activity }});
        if (row == null) return null;
        // Gravity.CENTER_VERTICAL 16.
        j.call(row, "setGravity", "(I)V", &.{.{ .i = 16 }});
        j.call(row, "setMinimumHeight", "(I)V", &.{.{ .i = v.dp(56) }});
        const col = j.new("android/widget/LinearLayout", ctx_sig, &.{.{ .l = v.activity }});
        j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
        addWith(j, col, v.textView(j, "", "body", "label"), -1, -2);
        addWith(j, col, v.textView(j, "", "subheadline", "secondaryLabel"), -1, -2);
        const lp = j.new("android/widget/LinearLayout$LayoutParams", "(IIF)V", &.{ .{ .i = 0 }, .{ .i = -2 }, .{ .i = @bitCast(@as(f32, 1)) } });
        j.call(row, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = col }, .{ .l = lp } });
        addWith(j, row, v.textView(j, "", "title3", "secondaryLabel"), -2, -2);
        return row;
    }

    /// A `TextView` with a text, a text style, and a color.
    fn textView(v: *Views, j: J, text: []const u8, font: []const u8, color_name: []const u8) Obj {
        const t = j.new("android/widget/TextView", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        if (t == null) return null;
        _ = setText(j, v.gpa, t, text);
        v.setFont(j, t, font);
        _ = v.setColor(j, t, color_name);
        return t;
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
            var h: i32 = if (e.vertical) -2 else (if (fill) -1 else -2);
            // An image view with a height (`image.zig`) keeps it.
            if (j.isInstance(child, "android/widget/ImageView")) {
                const fixed = j.int(child, "getMinimumHeight", "()I", &.{});
                if (fixed > 0) h = fixed;
            }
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
        relayout(j, s.obj);
        const title = j.string(v.gpa, s.title);
        defer j.drop(title);
        j.call(nav.toolbar, "setTitle", "(Ljava/lang/CharSequence;)V", &.{.{ .l = title }});
        const can_pop = nav.screens.items.len > 1;
        const arrow: Obj = if (can_pop) j.themeDrawable(v.activity, attr(j, "homeAsUpIndicator") orelse 0) else null;
        defer j.drop(arrow);
        j.call(nav.toolbar, "setNavigationIcon", "(Landroid/graphics/drawable/Drawable;)V", &.{.{ .l = arrow }});
    }

    /// Shows the screen under the top one. The top screen gets the event
    /// `closed`: its method closed runs, and the script destroys it.
    fn pop(v: *Views, j: J, nav: *Entry) void {
        if (nav.screens.items.len <= 1) return;
        const gone = nav.screens.pop().?;
        v.showTop(j, nav);
        emit(v, gone, .closed);
    }

    /// Back of the root: a navigation stack pops while it can, and a tab
    /// screen gives Back to its selected tab; at the root screen of a
    /// stack, and for a screen, the app goes to the background, as Back
    /// does for a Tk app.
    fn back(v: *Views, j: J, root: *Entry) void {
        var e = root;
        if (e.kind == .tabs and e.selected < e.screens.items.len) {
            if (v.entryOf(e.screens.items[e.selected])) |t| e = t;
        }
        if (e.kind == .navigation and e.screens.items.len > 1) return v.pop(j, e);
        _ = j.boolean(v.activity, "moveTaskToBack", "(Z)Z", &.{.{ .i = 1 }});
    }

    // ---- The dark mode ----

    /// A change of the dark mode of the system, on the main thread: the
    /// views take the colors of the theme of the new mode that ztk sets
    /// itself: the window, the bars, the texts, the buttons, the toolbars,
    /// the tab bars, and the rows. The colors that a view of the framework
    /// takes from the theme when it is made, such as the line under a text
    /// field or the track of a switch, stay as they were.
    pub fn schemeChanged(v: *Views, j: J) void {
        if (!v.native_root or v.dialog == null or v.activity == null) return;
        if (!j.pushFrame(64)) return;
        defer j.popFrame();
        // The background of the theme tells a change of the mode from
        // another change of the configuration, such as a rotation.
        const bg = v.color(j, "systemBackground") orelse -1;
        if (bg == v.scheme_bg) return;
        v.scheme_bg = bg;
        const win = j.object(v.dialog, "getWindow", "()Landroid/view/Window;", &.{});
        const drawable = j.new("android/graphics/drawable/ColorDrawable", "(I)V", &.{.{ .i = bg }});
        j.call(win, "setBackgroundDrawable", "(Landroid/graphics/drawable/Drawable;)V", &.{.{ .l = drawable }});
        v.lightBars(j);
        for (v.entries.items) |*x| if (x.*) |*e| {
            if (!j.pushFrame(16)) return;
            defer j.popFrame();
            switch (e.kind) {
                .label => _ = v.setColor(j, e.obj, if (e.color_len > 0) e.color_name[0..e.color_len] else "label"),
                .button => v.setButtonStyle(j, e.obj, if (e.button_style_len > 0) e.button_style[0..e.button_style_len] else "filled"),
                .textfield, .textview => {
                    _ = v.setColor(j, e.obj, "label");
                    if (v.color(j, "placeholderText")) |c| j.call(e.obj, "setHintTextColor", "(I)V", &.{.{ .i = c }});
                },
                .navigation => {
                    if (v.color(j, "label")) |c| j.call(e.toolbar, "setTitleTextColor", "(I)V", &.{.{ .i = c }});
                    v.showTop(j, e);
                },
                .tabs => {
                    const line = j.object(e.obj, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = 1 }});
                    const sec: u32 = @bitCast(v.color(j, "secondaryLabel") orelse @as(i32, -8355712));
                    j.call(line, "setBackgroundColor", "(I)V", &.{.{ .i = @bitCast((sec & 0xffffff) | 0x33000000) }});
                    v.paintTabs(j, e);
                },
                .list => if (e.list) |l| j.call(l.adapter, "notifyDataSetChanged", "()V", &.{}),
                else => {},
            }
            if (e.accessory != null) {
                j.call(e.accessory, "setBackgroundColor", "(I)V", &.{.{ .i = bg }});
                const n = j.int(e.accessory, "getChildCount", "()I", &.{});
                var i: i32 = 0;
                while (i < n) : (i += 1) _ = v.setColor(j, j.object(e.accessory, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }}), "tint");
            }
        };
    }

    // ---- Text input ----

    /// Gives the keyboard focus to `o` and opens the keyboard, or takes the
    /// focus and closes the keyboard.
    fn focus(v: *Views, j: J, o: Obj, on: bool) void {
        const name = j.string(v.gpa, "input_method");
        defer j.drop(name);
        const imm = j.object(v.activity, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = name }});
        defer j.drop(imm);
        if (on) {
            _ = j.boolean(o, "requestFocus", "()Z", &.{});
            if (imm != null) _ = j.boolean(imm, "showSoftInput", "(Landroid/view/View;I)Z", &.{ .{ .l = o }, .{ .i = 0 } });
            return;
        }
        const token = j.object(o, "getWindowToken", "()Landroid/os/IBinder;", &.{});
        defer j.drop(token);
        j.call(o, "clearFocus", "()V", &.{});
        if (imm != null and token != null) _ = j.boolean(imm, "hideSoftInputFromWindow", "(Landroid/os/IBinder;I)Z", &.{ .{ .l = token }, .{ .i = 0 } });
    }

    /// `set H accessory LABELS`: the row of buttons over the keyboard of a
    /// text field or a text view, one button for each line of `labels`.
    /// The row shows under the views while the view has the focus.
    fn setAccessory(v: *Views, j: J, e: *Entry, labels: []const u8) void {
        const h: u32 = @intCast(v.handleOf(e));
        const shown = v.accessory_owner == h;
        if (shown) v.showAccessory(j, null, 0);
        j.dropGlobal(e.accessory);
        e.accessory = null;
        if (labels.len == 0) return;
        const ctx_sig = "(Landroid/content/Context;)V";
        const row = j.new("android/widget/LinearLayout", ctx_sig, &.{.{ .l = v.activity }});
        if (row == null) return;
        // Gravity.END | CENTER_VERTICAL.
        j.call(row, "setGravity", "(I)V", &.{.{ .i = 0x800005 | 16 }});
        const bg = v.color(j, "systemBackground") orelse -1;
        j.call(row, "setBackgroundColor", "(I)V", &.{.{ .i = bg }});
        j.call(row, "setPadding", "(IIII)V", &.{ .{ .i = v.dp(8) }, .{ .i = 0 }, .{ .i = v.dp(8) }, .{ .i = 0 } });
        var it = std.mem.splitScalar(u8, labels, '\n');
        while (it.next()) |label| {
            // The borderless button of the theme: a text in the accent.
            const b = j.new("android/widget/Button", "(Landroid/content/Context;Landroid/util/AttributeSet;I)V", &.{ .{ .l = v.activity }, .{ .l = null }, .{ .i = attr(j, "borderlessButtonStyle") orelse 0 } });
            if (b == null) continue;
            defer j.drop(b);
            j.call(b, "setAllCaps", "(Z)V", &.{.{ .i = 0 }});
            _ = setText(j, v.gpa, b, label);
            _ = v.setColor(j, b, "tint");
            j.call(b, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &.{.{ .l = e.listener }});
            addWith(j, row, b, -2, -2);
        }
        e.accessory = j.keep(row);
        if (shown or j.boolean(e.obj, "hasFocus", "()Z", &.{})) v.showAccessory(j, e, h);
    }

    /// Shows the row of buttons of `e` under the views, or no row for null.
    fn showAccessory(v: *Views, j: J, e: ?*Entry, h: u32) void {
        if (v.accessory_place == null) return;
        j.call(v.accessory_place, "removeAllViews", "()V", &.{});
        v.accessory_owner = 0;
        const x = e orelse return;
        if (x.accessory == null) return;
        const parent = j.object(x.accessory, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = x.accessory }});
            j.drop(parent);
        }
        addWith(j, v.accessory_place, x.accessory, -1, v.dp(44));
        v.accessory_owner = h;
    }

    // ---- The date picker ----

    /// Makes the views of a date picker for its mode and its style: a
    /// compact one is a button with the date that opens the pickers in a
    /// dialog; an inline one shows the calendar and the clock of the
    /// framework; wheels show their spinners. The automatic style of iOS
    /// is compact on a phone.
    fn buildPicker(v: *Views, j: J, e: *Entry) void {
        j.call(e.obj, "removeAllViews", "()V", &.{});
        j.dropGlobal(e.column);
        e.column = null;
        j.dropGlobal(e.host);
        e.host = null;
        if (e.date_style == 0 or e.date_style == 3) {
            const b = j.new("android/widget/Button", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
            if (b == null) return;
            defer j.drop(b);
            j.call(b, "setAllCaps", "(Z)V", &.{.{ .i = 0 }});
            v.setButtonStyle(j, b, "gray");
            j.call(b, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &.{.{ .l = e.listener }});
            addWith(j, e.obj, b, -2, -2);
            v.dateText(j, e);
            return;
        }
        v.addPickers(j, e, e.obj, e.date_style == 2);
    }

    /// Puts the `DatePicker` and the `TimePicker` of the mode of `e` in
    /// `into`, with the date of `e`.
    fn addPickers(v: *Views, j: J, e: *Entry, into: Obj, wheels: bool) void {
        const sig4 = "(Landroid/content/Context;Landroid/util/AttributeSet;II)V";
        if (e.date_mode != 0) {
            // Widget.DatePicker has the spinners; the theme gives the calendar.
            const d = if (wheels)
                j.new("android/widget/DatePicker", sig4, &.{ .{ .l = v.activity }, .{ .l = null }, .{ .i = 0 }, .{ .i = j.staticInt("android/R$style", "Widget_DatePicker") orelse 0 } })
            else
                j.new("android/widget/DatePicker", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
            if (d != null) {
                addWith(j, into, d, -2, -2);
                // keep frees the local reference.
                e.column = j.keep(d);
            }
        }
        if (e.date_mode != 1) {
            const t = if (wheels)
                j.new("android/widget/TimePicker", sig4, &.{ .{ .l = v.activity }, .{ .l = null }, .{ .i = 0 }, .{ .i = j.staticInt("android/R$style", "Widget_TimePicker") orelse 0 } })
            else
                j.new("android/widget/TimePicker", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
            if (t != null) {
                addWith(j, into, t, -2, -2);
                // keep frees the local reference.
                e.host = j.keep(t);
            }
        }
        v.showDate(j, e);
        if (e.column != null) j.call(e.column, "setOnDateChangedListener", "(Landroid/widget/DatePicker$OnDateChangedListener;)V", &.{.{ .l = e.listener }});
        if (e.host != null) j.call(e.host, "setOnTimeChangedListener", "(Landroid/widget/TimePicker$OnTimeChangedListener;)V", &.{.{ .l = e.listener }});
    }

    /// Shows the date of `e` in its pickers and its button, with their
    /// listeners quiet: a change by the script runs no `-command`.
    fn showDate(v: *Views, j: J, e: *Entry) void {
        const cal = calendar(j, e.date);
        defer j.drop(cal);
        if (cal == null) return;
        const quiet = v.typing;
        v.typing = true;
        defer v.typing = quiet;
        if (e.column != null) j.call(e.column, "updateDate", "(III)V", &.{ .{ .i = calGet(j, cal, 1) }, .{ .i = calGet(j, cal, 2) }, .{ .i = calGet(j, cal, 5) } });
        if (e.host != null) {
            j.call(e.host, "setHour", "(I)V", &.{.{ .i = calGet(j, cal, 11) }});
            j.call(e.host, "setMinute", "(I)V", &.{.{ .i = calGet(j, cal, 12) }});
        }
        if (e.date_style == 0 or e.date_style == 3) v.dateText(j, e);
    }

    /// The text of the button of a compact date picker: the date in the
    /// medium form of the locale, the time in the form of the settings
    /// (12 or 24 hours), or both.
    fn dateText(v: *Views, j: J, e: *Entry) void {
        const b = j.object(e.obj, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = 0 }});
        defer j.drop(b);
        if (b == null) return;
        const date = j.new("java/util/Date", "(J)V", &.{.{ .j = e.date * 1000 }});
        defer j.drop(date);
        var text: Out = .empty;
        defer text.deinit(v.gpa);
        const fsig = "(Ljava/util/Date;)Ljava/lang/String;";
        if (e.date_mode != 0) {
            // java.text.DateFormat.MEDIUM 2.
            const f = j.staticObject("java/text/DateFormat", "getDateInstance", "(I)Ljava/text/DateFormat;", &.{.{ .i = 2 }});
            defer j.drop(f);
            const s = j.object(f, "format", fsig, &.{.{ .l = date }});
            defer j.drop(s);
            j.utf8(v.gpa, s, &text) catch return;
        }
        if (e.date_mode != 1) {
            const f = j.staticObject("android/text/format/DateFormat", "getTimeFormat", "(Landroid/content/Context;)Ljava/text/DateFormat;", &.{.{ .l = v.activity }});
            defer j.drop(f);
            const s = j.object(f, "format", fsig, &.{.{ .l = date }});
            defer j.drop(s);
            if (text.items.len > 0) text.appendSlice(v.gpa, "  ") catch return;
            j.utf8(v.gpa, s, &text) catch return;
        }
        _ = setText(j, v.gpa, b, text.items);
    }

    /// A tap on the button of a compact date picker: the pickers in a
    /// dialog. A change there sets the date at once, as on iOS.
    fn openPickers(v: *Views, j: J, e: *Entry) void {
        const col = j.new("android/widget/LinearLayout", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        if (col == null) return;
        defer j.drop(col);
        j.call(col, "setOrientation", "(I)V", &.{.{ .i = 1 }});
        // Gravity.CENTER_HORIZONTAL 1.
        j.call(col, "setGravity", "(I)V", &.{.{ .i = 1 }});
        j.dropGlobal(e.column);
        e.column = null;
        j.dropGlobal(e.host);
        e.host = null;
        v.addPickers(j, e, col, false);
        const scroll = j.new("android/widget/ScrollView", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        defer j.drop(scroll);
        addWith(j, scroll, col, -1, -2);
        const b = j.new("android/app/AlertDialog$Builder", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        defer j.drop(b);
        _ = j.object(b, "setView", "(Landroid/view/View;)Landroid/app/AlertDialog$Builder;", &.{.{ .l = scroll }});
        const ok = j.staticInt("android/R$string", "ok") orelse 0;
        _ = j.object(b, "setPositiveButton", "(ILandroid/content/DialogInterface$OnClickListener;)Landroid/app/AlertDialog$Builder;", &.{ .{ .i = ok }, .{ .l = null } });
        _ = j.object(b, "show", "()Landroid/app/AlertDialog;", &.{});
    }

    /// A change of a picker by the user: the date takes the fields of the
    /// pickers, and the script gets the event `action`.
    fn pickerChanged(v: *Views, j: J, e: *Entry, handle: u32) void {
        const cal = calendar(j, e.date);
        defer j.drop(cal);
        if (cal == null) return;
        if (e.column != null) {
            calSet(j, cal, 1, j.int(e.column, "getYear", "()I", &.{}));
            calSet(j, cal, 2, j.int(e.column, "getMonth", "()I", &.{}));
            calSet(j, cal, 5, j.int(e.column, "getDayOfMonth", "()I", &.{}));
        }
        if (e.host != null) {
            calSet(j, cal, 11, j.int(e.host, "getHour", "()I", &.{}));
            calSet(j, cal, 12, j.int(e.host, "getMinute", "()I", &.{}));
        }
        e.date = @divFloor(j.long(cal, "getTimeInMillis", "()J", &.{}), 1000);
        if (e.date_style == 0 or e.date_style == 3) v.dateText(j, e);
        emit(v, handle, .action);
    }

    // ---- The tab screen ----

    /// Puts the item of the last tab in the tab bar: its icon over its
    /// title. The first tab shows at once.
    fn addTabItem(v: *Views, j: J, e: *Entry, title: []const u8, symbol: []const u8) void {
        const item = j.new("android/widget/TextView", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
        if (item == null) return;
        defer j.drop(item);
        // Gravity.CENTER 17.
        j.call(item, "setGravity", "(I)V", &.{.{ .i = 17 }});
        _ = setText(j, v.gpa, item, title);
        v.setFont(j, item, "caption2");
        j.call(item, "setMinimumHeight", "(I)V", &.{.{ .i = v.dp(48) }});
        if (tabs.drawableName(symbol)) |name| v.setTabIcon(j, item, name);
        j.call(item, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", &.{.{ .l = e.listener }});
        const desc = j.string(v.gpa, title);
        defer j.drop(desc);
        j.call(item, "setContentDescription", "(Ljava/lang/CharSequence;)V", &.{.{ .l = desc }});
        const lp = j.new("android/widget/LinearLayout$LayoutParams", "(IIF)V", &.{ .{ .i = 0 }, .{ .i = -2 }, .{ .i = @bitCast(@as(f32, 1)) } });
        defer j.drop(lp);
        j.call(e.toolbar, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = item }, .{ .l = lp } });
        if (e.screens.items.len == 1) v.showTab(j, e, 0) else v.paintTabs(j, e);
    }

    /// The icon `name` of the framework over the title of a tab, at 24 dp.
    fn setTabIcon(v: *Views, j: J, item: Obj, name: []const u8) void {
        const res = j.object(v.activity, "getResources", "()Landroid/content/res/Resources;", &.{});
        defer j.drop(res);
        const n = j.string(v.gpa, name);
        defer j.drop(n);
        const kind = j.string(v.gpa, "drawable");
        defer j.drop(kind);
        const pkg = j.string(v.gpa, "android");
        defer j.drop(pkg);
        const id = j.int(res, "getIdentifier", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)I", &.{ .{ .l = n }, .{ .l = kind }, .{ .l = pkg } });
        if (id == 0) return;
        const d = j.object(v.activity, "getDrawable", "(I)Landroid/graphics/drawable/Drawable;", &.{.{ .i = id }});
        defer j.drop(d);
        if (d == null) return;
        const size = v.dp(24);
        j.call(d, "setBounds", "(IIII)V", &.{ .{ .i = 0 }, .{ .i = 0 }, .{ .i = size }, .{ .i = size } });
        const sig = "(Landroid/graphics/drawable/Drawable;Landroid/graphics/drawable/Drawable;Landroid/graphics/drawable/Drawable;Landroid/graphics/drawable/Drawable;)V";
        j.call(item, "setCompoundDrawables", sig, &.{ .{ .l = null }, .{ .l = d }, .{ .l = null }, .{ .l = null } });
        j.call(item, "setCompoundDrawablePadding", "(I)V", &.{.{ .i = v.dp(2) }});
    }

    /// Shows the tab `n` in the host of the tab screen, with no event.
    fn showTab(v: *Views, j: J, e: *Entry, n: usize) void {
        e.selected = n;
        j.call(e.host, "removeAllViews", "()V", &.{});
        if (n < e.screens.items.len) if (v.entryOf(e.screens.items[n])) |c| {
            const parent = j.object(c.obj, "getParent", "()Landroid/view/ViewParent;", &.{});
            if (parent != null) {
                j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = c.obj }});
                j.drop(parent);
            }
            addWith(j, e.host, c.obj, -1, -1);
            relayout(j, c.obj);
        };
        v.paintTabs(j, e);
    }

    /// Gives the selected tab the accent of the theme, and the others the
    /// secondary color, for the title and the icon.
    fn paintTabs(v: *Views, j: J, e: *Entry) void {
        const on = v.color(j, "tint") orelse @as(i32, @bitCast(@as(u32, 0xff1a73e8)));
        const off = v.color(j, "secondaryLabel") orelse @as(i32, @bitCast(@as(u32, 0xff808080)));
        const n = j.int(e.toolbar, "getChildCount", "()I", &.{});
        var i: i32 = 0;
        while (i < n) : (i += 1) {
            const item = j.object(e.toolbar, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }});
            defer j.drop(item);
            const col = if (i == e.selected) on else off;
            j.call(item, "setTextColor", "(I)V", &.{.{ .i = col }});
            const list = j.staticObject("android/content/res/ColorStateList", "valueOf", "(I)Landroid/content/res/ColorStateList;", &.{.{ .i = col }});
            defer j.drop(list);
            j.call(item, "setCompoundDrawableTintList", "(Landroid/content/res/ColorStateList;)V", &.{.{ .l = list }});
            j.call(item, "setSelected", "(Z)V", &.{.{ .i = @intFromBool(i == e.selected) }});
        }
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
            // Back reaches the callback, and a tap out of the views closes no window.
            j.call(v.dialog, "setCancelable", "(Z)V", &.{.{ .i = @intFromBool(back_cls == null) }});
            const win = j.object(v.dialog, "getWindow", "()Landroid/view/Window;", &.{});
            defer j.drop(win);
            // The full screen, with no dim behind it (FLAG_DIM_BEHIND 2),
            // and the window grows smaller for the keyboard (SOFT_INPUT_ADJUST_RESIZE 16).
            j.call(win, "setLayout", "(II)V", &.{ .{ .i = -1 }, .{ .i = -1 } });
            j.call(win, "clearFlags", "(I)V", &.{.{ .i = 2 }});
            j.call(win, "setSoftInputMode", "(I)V", &.{.{ .i = 16 }});
            if (v.keep_awake) v.applyKeepAwake(j, v.dialog);
            // Back as a key, before the back callback of Android 13 takes it.
            j.call(v.dialog, "setOnKeyListener", "(Landroid/content/DialogInterface$OnKeyListener;)V", &.{.{ .l = listenerFor(j, 0) }});
        }
        if (v.frame == null) {
            // The content: the root, and under it the place of the row of
            // buttons over the keyboard (adjustResize keeps it over the
            // keyboard).
            const ctx_sig = "(Landroid/content/Context;)V";
            const frame = j.new("android/widget/LinearLayout", ctx_sig, &.{.{ .l = v.activity }});
            const slot = j.new("android/widget/FrameLayout", ctx_sig, &.{.{ .l = v.activity }});
            const place = j.new("android/widget/FrameLayout", ctx_sig, &.{.{ .l = v.activity }});
            if (frame == null or slot == null or place == null) return fail(v.gpa, out, "Android could not make the window of the views", .{});
            j.call(frame, "setOrientation", "(I)V", &.{.{ .i = 1 }});
            addWeighted(j, frame, slot);
            addWith(j, frame, place, -1, -2);
            // The content keeps clear of the status bar and the bar of the gesture.
            j.call(frame, "setFitsSystemWindows", "(Z)V", &.{.{ .i = 1 }});
            v.frame = j.keep(frame);
            v.slot = j.keep(slot);
            v.accessory_place = j.keep(place);
            j.call(v.dialog, "setContentView", "(Landroid/view/View;)V", &.{.{ .l = v.frame }});
        }
        j.call(v.slot, "removeAllViews", "()V", &.{});
        const parent = j.object(e.obj, "getParent", "()Landroid/view/ViewParent;", &.{});
        if (parent != null) {
            j.call(parent, "removeView", "(Landroid/view/View;)V", &.{.{ .l = e.obj }});
            j.drop(parent);
        }
        addWith(j, v.slot, e.obj, -1, -1);
        relayout(j, e.obj);
        if (j.failed()) return fail(v.gpa, out, "Android could not show the view", .{});
        if (!j.boolean(v.dialog, "isShowing", "()Z", &.{})) j.call(v.dialog, "show", "()V", &.{});
        // After show: the dialog registers its own back callback when it
        // shows, and the views take Back before it.
        v.setRootBack(j, @intCast(v.handleOf(e)));
        v.lightBars(j);
        v.scheme_bg = v.color(j, "systemBackground") orelse -1;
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
    /// Sets or clears FLAG_KEEP_SCREEN_ON (128) on the window of `owner`,
    /// an activity or a dialog, from `keep_awake`.
    fn applyKeepAwake(v: *Views, j: J, owner: Obj) void {
        if (owner == null) return;
        const win = j.object(owner, "getWindow", "()Landroid/view/Window;", &.{});
        defer j.drop(win);
        if (win == null) return;
        j.call(win, if (v.keep_awake) "addFlags" else "clearFlags", "(I)V", &.{.{ .i = 128 }});
    }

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
        // OnBackInvokedDispatcher.PRIORITY_OVERLAY: before the callback of the dialog.
        j.call(dispatcher, "registerOnBackInvokedCallback", "(ILandroid/window/OnBackInvokedCallback;)V", &.{ .{ .i = 1000000 }, .{ .l = v.back_cb } });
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
        if ((e.kind == .textfield or e.kind == .textview) and eql(prop, "accessory")) {
            v.setAccessory(j, e, value);
            return true;
        }
        if (e.kind == .list and eql(prop, "search")) {
            const b = parseBool(value) orelse return badBool(gpa, out, value);
            j.call(e.search, "setVisibility", "(I)V", &.{.{ .i = if (b) 0 else 8 }});
            return true;
        }
        // A ListView has no reorder of rows: the mode keeps its value, and
        // the request move asks the script as a drop does on iOS.
        if (e.kind == .list and eql(prop, "editing")) {
            e.editing = parseBool(value) orelse return badBool(gpa, out, value);
            return true;
        }
        if (e.kind == .datepicker) {
            if (eql(prop, "date")) {
                const secs = std.fmt.parseFloat(f64, value) catch return fail(gpa, out, "expected a number of seconds but got \"{s}\"", .{value});
                if (!std.math.isFinite(secs) or @abs(secs) > 1e13) return fail(gpa, out, "expected a number of seconds but got \"{s}\"", .{value});
                e.date = @intFromFloat(@floor(secs));
                v.showDate(j, e);
                return true;
            }
            if (eql(prop, "mode")) {
                e.date_mode = if (eql(value, "time")) 0 else if (eql(value, "date")) 1 else if (eql(value, "dateAndTime")) 2 else return fail(gpa, out, "bad mode \"{s}\": must be date, dateAndTime, or time", .{value});
                v.buildPicker(j, e);
                return true;
            }
            if (eql(prop, "style")) {
                e.date_style = if (eql(value, "compact")) 0 else if (eql(value, "inline")) 1 else if (eql(value, "wheels")) 2 else if (eql(value, "automatic")) 3 else return fail(gpa, out, "bad style \"{s}\": must be automatic, compact, inline, or wheels", .{value});
                v.buildPicker(j, e);
                return true;
            }
            if (eql(prop, "enabled")) {
                const b = parseBool(value) orelse return badBool(gpa, out, value);
                const n = j.int(e.obj, "getChildCount", "()I", &.{});
                var i: i32 = 0;
                while (i < n) : (i += 1) j.call(j.object(e.obj, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }}), "setEnabled", "(Z)V", &.{.{ .i = @intFromBool(b) }});
                return true;
            }
        }
        if (e.kind.isControl() and eql(prop, "enabled")) {
            const b = parseBool(value) orelse return badBool(gpa, out, value);
            j.call(o, "setEnabled", "(Z)V", &.{.{ .i = @intFromBool(b) }});
            return true;
        }
        switch (e.kind) {
            .screen, .list => if (eql(prop, "title")) {
                const t = gpa.dupe(u8, value) catch return fail(gpa, out, "out of memory", .{});
                gpa.free(e.title);
                e.title = t;
                // A screen on top of a stack shows its new title.
                for (v.entries.items) |*x| if (x.*) |*nav| if (nav.kind == .navigation) {
                    if (nav.screens.getLastOrNull()) |top| if (v.entryOf(top) == e) v.showTop(j, nav);
                };
                return true;
            },
            .textview => {
                if (eql(prop, "text")) return setText(j, gpa, o, value);
                if (eql(prop, "font")) {
                    if (style(value) == null) return fail(gpa, out, "bad font \"{s}\": must be body, callout, caption, caption2, footnote, headline, largeTitle, subheadline, title, title2, or title3", .{value});
                    v.setFont(j, o, value);
                    return true;
                }
                if (eql(prop, "editable")) {
                    const b = parseBool(value) orelse return badBool(gpa, out, value);
                    if (b) j.call(o, "setFocusableInTouchMode", "(Z)V", &.{.{ .i = 1 }}) else j.call(o, "setFocusable", "(Z)V", &.{.{ .i = 0 }});
                    j.call(o, "setCursorVisible", "(Z)V", &.{.{ .i = @intFromBool(b) }});
                    return true;
                }
            },
            .tabs => if (eql(prop, "selected")) {
                const n = std.fmt.parseInt(usize, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
                if (n >= e.screens.items.len) return fail(gpa, out, "no tab {d}: the tab screen has {d} tabs", .{ n, e.screens.items.len });
                v.showTab(j, e, n);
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
                    const n = @min(value.len, e.color_name.len);
                    @memcpy(e.color_name[0..n], value[0..n]);
                    e.color_len = @intCast(n);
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
                    const n = @min(value.len, e.button_style.len);
                    @memcpy(e.button_style[0..n], value[0..n]);
                    e.button_style_len = @intCast(n);
                    return true;
                }
            },
            .datepicker, .photos => {},
            .image => if (images.set(j, gpa, o, v.density, prop, value, out)) |r| return r,
            .segmented => if (choice.setSegmented(v, j, o, e.listener, prop, value, out)) |r| return r,
            .picker => if (choice.setPicker(v, j, o, &e.selected, prop, value, out)) |r| return r,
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
                    e.secure = parseBool(value) orelse return badBool(gpa, out, value);
                    j.call(o, "setInputType", "(I)V", &.{.{ .i = inputType(e.keyboard, e.secure) }});
                    return true;
                }
                if (eql(prop, "keyboard")) {
                    const k = for (keyboards, 0..) |k, i| {
                        if (eql(k.name, value)) break i;
                    } else return fail(gpa, out, "bad keyboard \"{s}\": must be decimal, email, number, text, or url", .{value});
                    e.keyboard = @intCast(k);
                    j.call(o, "setInputType", "(I)V", &.{.{ .i = inputType(e.keyboard, e.secure) }});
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
            .alert => {},
        }
        return fail(gpa, out, "unknown property \"{s}\" of a {s}", .{ prop, @tagName(e.kind) });
    }

    fn get(v: *Views, j: J, e: *Entry, prop: []const u8, out: *Out) bool {
        const gpa = v.gpa;
        const o = e.obj;
        if (e.kind.isScreen() and eql(prop, "title")) {
            out.appendSlice(gpa, e.title) catch return false;
            return true;
        }
        if (e.kind == .tabs and eql(prop, "selected")) {
            out.print(gpa, "{d}", .{e.selected}) catch return false;
            return true;
        }
        if (e.kind == .datepicker and eql(prop, "date")) {
            out.print(gpa, "{d}", .{e.date}) catch return false;
            return true;
        }
        if (e.kind == .list and eql(prop, "searchText")) {
            const q = j.object(e.search, "getQuery", "()Ljava/lang/CharSequence;", &.{});
            defer j.drop(q);
            j.utf8(gpa, q, out) catch return false;
            return true;
        }
        if (e.kind == .list and eql(prop, "rows")) return rows.counts(gpa, e.list.?, out);
        if (e.kind == .list and eql(prop, "editing")) {
            out.appendSlice(gpa, if (e.editing) "1" else "0") catch return false;
            return true;
        }
        if (e.kind == .textfield and eql(prop, "keyboard")) {
            const t = j.int(o, "getInputType", "()I", &.{});
            for (keyboards) |k| if (k.input == t) {
                out.appendSlice(gpa, k.name) catch return false;
                return true;
            };
            return true;
        }
        if ((e.kind == .segmented or e.kind == .picker) and eql(prop, "selected")) {
            const i = if (e.kind == .picker) j.int(o, "getSelectedItemPosition", "()I", &.{}) else choice.segmentedSelected(j, o);
            out.print(gpa, "{d}", .{i}) catch return false;
            return true;
        }
        const text_getter: ?[*:0]const u8 = switch (e.kind) {
            .label, .textfield, .textview, .button => if (eql(prop, "text")) "getText" else if (e.kind == .textfield and eql(prop, "placeholder")) "getHint" else null,
            else => null,
        };
        if (text_getter) |name| {
            const t = j.object(o, name, "()Ljava/lang/CharSequence;", &.{});
            defer j.drop(t);
            j.utf8(gpa, t, out) catch return false;
            return true;
        }
        if (e.kind == .image) {
            if (images.get(j, gpa, o, v.density, prop, out)) |r| return r;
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
    pub fn setButtonStyle(v: *Views, j: J, o: Obj, name: []const u8) void {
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

/// A new `org.ztk.Listener` with `id`: a handle of a view, or the
/// negative handle of a fix of ztcl::location (`location.zig`).
/// True when the classes of classes.dex loaded: the listeners work.
pub fn ready() bool {
    return listener_cls != null;
}

pub fn listenerOf(j: J, id: i64) Obj {
    if (listener_cls == null) return null;
    return j.newOf(listener_cls, "(J)V", &.{.{ .j = id }});
}

/// A new `org.ztk.Listener` with the handle as its id.
fn listenerFor(j: J, handle: u32) Obj {
    if (listener_cls == null) return null;
    return j.newOf(listener_cls, "(J)V", &.{.{ .j = handle }});
}

/// Asks a layout of `view` and of each view in it. A view that comes back
/// with its old size gets no layout from its parent, and a `ListView`
/// that comes back takes no tap until its next layout (it marks its data
/// as changed when it is attached again).
fn relayout(j: J, view: Obj) void {
    j.call(view, "requestLayout", "()V", &.{});
    if (!j.isInstance(view, "android/view/ViewGroup")) return;
    // A list lays out its rows itself.
    if (j.isInstance(view, "android/widget/AdapterView")) return;
    const n = j.int(view, "getChildCount", "()I", &.{});
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const child = j.object(view, "getChildAt", "(I)Landroid/view/View;", &.{.{ .i = i }});
        defer j.drop(child);
        relayout(j, child);
    }
}

/// A `java.util.Calendar` in the time zone of the device at `secs`
/// seconds since 1970.
fn calendar(j: J, secs: i64) Obj {
    const cal = j.staticObject("java/util/Calendar", "getInstance", "()Ljava/util/Calendar;", &.{});
    if (cal != null) j.call(cal, "setTimeInMillis", "(J)V", &.{.{ .j = secs *| 1000 }});
    return cal;
}

fn calGet(j: J, cal: Obj, field: i32) i32 {
    return j.int(cal, "get", "(I)I", &.{.{ .i = field }});
}

fn calSet(j: J, cal: Obj, field: i32, value: i32) void {
    j.call(cal, "set", "(II)V", &.{ .{ .i = field }, .{ .i = value } });
}

/// The time now, in seconds since 1970.
fn nowSeconds(j: J) i64 {
    const cal = j.staticObject("java/util/Calendar", "getInstance", "()Ljava/util/Calendar;", &.{});
    defer j.drop(cal);
    return @divFloor(j.long(cal, "getTimeInMillis", "()J", &.{}), 1000);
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
    const ad = loadClass(j, loader, "org.ztk.Adapter");
    const adapter_natives = [_]jni.Native{
        .{ .name = "count", .sig = "(J)I", .f = @ptrCast(&adapterCount) },
        .{ .name = "view", .sig = "(JILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;", .f = @ptrCast(&adapterView) },
    };
    if (ad != null and j.register(ad, &adapter_natives)) adapter_cls = ad else j.dropGlobal(ad);
    const pc = loadClass(j, loader, "org.ztk.Picker");
    const picker_natives = [_]jni.Native{
        .{ .name = "start", .sig = "(Landroid/app/Activity;)V", .f = @ptrCast(&pickerStartNative) },
        .{ .name = "result", .sig = "(Landroid/app/Activity;IILandroid/content/Intent;)V", .f = @ptrCast(&pickerResultNative) },
    };
    if (pc != null and j.register(pc, &picker_natives)) picker_cls = pc else j.dropGlobal(pc);
    const location = @import("../location.zig");
    const pm = loadClass(j, loader, "org.ztk.Permit");
    const permit_natives = [_]jni.Native{
        .{ .name = "start", .sig = "(Landroid/app/Activity;)V", .f = @ptrCast(&location.permitStart) },
        .{ .name = "result", .sig = "(Landroid/app/Activity;)V", .f = @ptrCast(&location.permitResult) },
    };
    if (pm != null and j.register(pm, &permit_natives)) location.permit_cls = pm else j.dropGlobal(pm);
    const playback = @import("../playback.zig");
    const pb = loadClass(j, loader, "org.ztk.Playback");
    if (pb != null and j.register(pb, &playback.natives)) playback.cls = pb else j.dropGlobal(pb);
    const ime = @import("../ime.zig");
    const fc = loadClass(j, loader, "org.ztk.Field");
    if (fc != null and j.register(fc, &ime.field_natives)) ime.field_cls = fc else j.dropGlobal(fc);
    const ic = loadClass(j, loader, "org.ztk.Input");
    if (ic != null and j.register(ic, &ime.input_natives)) ime.input_cls = ic else j.dropGlobal(ic);
    // The engine of ztk::webview registers the natives of WebClient.
    web_client_cls = loadClass(j, loader, "org.ztk.WebClient");
    web_chrome_cls = loadClass(j, loader, "org.ztk.WebChrome");
    return true;
}

/// The classes of the web views of `ztk::webview` (src/webview/android.zig),
/// global references, or null.
pub var web_client_cls: Obj = null;
pub var web_chrome_cls: Obj = null;
/// The touches of a web view: `src/webview/android.zig` sets it, and the
/// ids of its listeners have the bit `web_id`.
pub var web_touch: ?*const fn (j: J, id: i64, event: Obj) void = null;
pub const web_id: i64 = 1 << 48;

fn pickerStartNative(env: *@import("../../../sys/android.zig").JNIEnv, _: Obj, act: Obj) callconv(.c) void {
    const j: J = .{ .env = env };
    const v = active orelse return j.call(act, "finish", "()V", &.{});
    v.pickerStart(j, act);
}

fn pickerResultNative(env: *@import("../../../sys/android.zig").JNIEnv, _: Obj, act: Obj, _: i32, code: i32, data: Obj) callconv(.c) void {
    const j: J = .{ .env = env };
    const v = active orelse return j.call(act, "finish", "()V", &.{});
    v.pickerResult(j, act, code, data);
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
    const w = std.enums.fromInt(What, what) orelse return false;
    // A touch of a web view: the default of the view goes on.
    if (w == .touch) {
        if (id & web_id != 0) if (web_touch) |f| f(j, id, obj);
        return false;
    }
    // A tap or the dismiss of a native menu (`menus.zig`).
    if (id == menus.listener_id) return menus.fire(j, w, obj);
    // A fix of ztcl::location, with no native view.
    if (id < 0) {
        if (w == .location) @import("../location.zig").fix(j, id, obj);
        return false;
    }
    const v = active orelse return false;
    // A key of the window of the views: Back (KEYCODE_BACK 4) goes to the
    // root at its release (KeyEvent.ACTION_UP 1), and both of its events stay here.
    if (w == .dialog_key) {
        // On Android 13 and later Back goes to the back callback of the
        // window (target SDK 36), and the key also comes here: one of them.
        if (n != 4 or back_cls != null) return false;
        if (j.int(obj, "getAction", "()I", &.{}) == 1) {
            if (v.entryOf(v.root)) |root| v.back(j, root);
        }
        return true;
    }
    if (id <= 0 or id > std.math.maxInt(u32)) return false;
    const handle: u32 = @intCast(id);
    const e = v.entryOf(handle) orelse return false;
    // The answer of a photo picker, from the queue of the main thread.
    if (e.kind == .photos) {
        if (w == .run) v.answerPick(e, handle);
        return false;
    }
    // The back of the root window: pop, or the app to the background.
    if (w == .back) {
        v.back(j, e);
        return true;
    }
    // The search field of a list: each change asks the script search.
    if (e.list != null and (w == .query_change or w == .query_submit)) {
        if (w == .query_submit) {
            j.call(e.search, "clearFocus", "()V", &.{});
            return true;
        }
        if (v.typing) return true;
        var text: Out = .empty;
        defer text.deinit(v.gpa);
        j.utf8(v.gpa, obj, &text) catch return true;
        var reply: Out = .empty;
        defer reply.deinit(v.gpa);
        _ = v.ask(handle, &.{ "search", text.items }, &reply);
        return true;
    }
    // A text field or a text view: the focus shows its row of buttons over
    // the keyboard, and a tap on one of them asks the script accessory.
    if (e.kind == .textfield or e.kind == .textview) {
        if (w == .focus_change) {
            if (n != 0) {
                v.showAccessory(j, e, handle);
            } else if (v.accessory_owner == handle) v.showAccessory(j, null, 0);
            return false;
        }
        if (w == .click and e.accessory != null) {
            const i = j.int(e.accessory, "indexOfChild", "(Landroid/view/View;)I", &.{.{ .l = obj }});
            if (i < 0) return false;
            var b: [16]u8 = undefined;
            var reply: Out = .empty;
            defer reply.deinit(v.gpa);
            _ = v.ask(handle, &.{ "accessory", fmtInt(&b, i) }, &reply);
            return false;
        }
    }
    // A tap on an item of a segmented control selects it; a new item of
    // a picker. Each gives the event action.
    if (e.kind == .segmented) {
        if (w != .click) return false;
        const i = j.int(e.obj, "indexOfChild", "(Landroid/view/View;)I", &.{.{ .l = obj }});
        if (i < 0) return false;
        choice.selectSegment(v, j, e.obj, i);
        emit(v, handle, .action);
        return false;
    }
    if (e.kind == .picker) {
        if (w == .item_selected and choice.pickerSelected(&e.selected, n)) emit(v, handle, .action);
        return false;
    }
    // A date picker: a tap on its button opens the pickers, and a change
    // of a picker sets the date.
    if (e.kind == .datepicker) {
        switch (w) {
            .click => v.openPickers(j, e),
            .date_changed, .time_changed => if (!v.typing) v.pickerChanged(j, e, handle),
            else => {},
        }
        return false;
    }
    // A tap, a long tap, and a menu of a list; a button of an alert.
    if (e.list) |l| switch (w) {
        .run => {
            rows.run(j, l);
            return false;
        },
        .item_click => {
            v.listSelect(l, n);
            return false;
        },
        .item_long_click => return v.listActions(j, l, n),
        .dialog_click => {
            v.listSwiped(l, n);
            return false;
        },
        else => {},
    };
    if (e.alert) |al| {
        if (w == .dialog_click) v.alertClick(al, n);
        return false;
    }
    // A tap on a tab shows it, and gives the event changed.
    if (e.kind == .tabs) {
        if (w != .click) return false;
        const i = j.int(e.toolbar, "indexOfChild", "(Landroid/view/View;)I", &.{.{ .l = obj }});
        if (i < 0) return false;
        v.showTab(j, e, @intCast(i));
        emit(v, handle, .changed);
        return false;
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
    if (kind) |k| emit(v, handle, k);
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

/// The kinds of keyboard of `-keyboard` and their input types: the class
/// TYPE_CLASS_TEXT 1 or TYPE_CLASS_NUMBER 2, with
/// TYPE_NUMBER_FLAG_DECIMAL 0x2000, TYPE_TEXT_VARIATION_EMAIL_ADDRESS
/// 0x20, or TYPE_TEXT_VARIATION_URI 0x10.
const keyboards = [_]struct { name: []const u8, input: i32 }{
    .{ .name = "text", .input = 0x1 },
    .{ .name = "number", .input = 0x2 },
    .{ .name = "decimal", .input = 0x2002 },
    .{ .name = "email", .input = 0x21 },
    .{ .name = "url", .input = 0x11 },
};

/// The input type of a text field. A secure number adds
/// TYPE_NUMBER_VARIATION_PASSWORD 0x10; another secure field is a text
/// password (TYPE_TEXT_VARIATION_PASSWORD 0x80), as Android has no
/// password variation of an address.
fn inputType(keyboard: u8, secure: bool) i32 {
    const k = keyboards[keyboard];
    if (!secure) return k.input;
    return if (k.input & 0xf == 2) k.input | 0x10 else 0x81;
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

fn fmtInt(buf: []u8, n: i32) []const u8 {
    return std.fmt.bufPrint(buf, "{d}", .{n}) catch "0";
}

// ---- The native methods of org.ztk.Adapter ----

fn adapterCount(_: *@import("../../../sys/android.zig").JNIEnv, _: Obj, id: i64) callconv(.c) i32 {
    const v = active orelse return 0;
    if (id <= 0 or id > std.math.maxInt(u32)) return 0;
    const e = v.entryOf(@intCast(id)) orelse return 0;
    const l = e.list orelse return 0;
    return v.listCount(l);
}

fn adapterView(env: *@import("../../../sys/android.zig").JNIEnv, _: Obj, id: i64, position: i32, old: Obj, _: Obj) callconv(.c) Obj {
    const v = active orelse return null;
    if (id <= 0 or id > std.math.maxInt(u32)) return null;
    const e = v.entryOf(@intCast(id)) orelse return null;
    const l = e.list orelse return null;
    const view = v.listView(.{ .env = env }, l, position, old);
    if (view != null) return view;
    // A view of no row, so the list never gets null.
    return (J{ .env = env }).new("android/view/View", "(Landroid/content/Context;)V", &.{.{ .l = v.activity }});
}
