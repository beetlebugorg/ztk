//! The base of the native C ABI of ztk (`ztk_*`), beside the C API of Tcl
//! and Tk that libztk also has. `src/abi_export.zig`, which makes at
//! comptime from the Zig API one C function for
//! each native call, such as `ztk_notebook_select`; this file has what those
//! functions share.
//!
//! A `ztk_ui` is the app of one interp (`Ui`). A `ztk_widget` is a handle
//! of a widget: its serial + 1, a number that the app never gives again,
//! so a handle of a destroyed widget gives `ZTK_ERR_DESTROYED`, also when
//! a new widget has the same path. 0 is no widget. The Ui keeps the path
//! of each handle and checks the serial at each call.
//!
//! A call gives 0, or the code of its error (`Code`), and keeps the
//! message for `ztk_last_error`. An option that Tk refuses gives
//! `ZTK_ERR_REFUSED` with the message of Tk.
//!
//! The options of a widget go to its option engine (src/options.zig) as
//! pairs, with no Tcl command: `create` makes a widget as its class
//! command does (`widget.make`), `configure` sets options, and `cget`
//! gives the text of one. A callback is a command of the interp that
//! calls a C function with the handle of its widget. A variable
//! (`ztk_var`) is a Tcl variable `::ztk::abi::vN`, and its handle is N.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const widget_mod = @import("widget.zig");
const options = @import("options.zig");
const api_types = @import("api/types.zig");
const api_event = @import("api/event.zig");
const natives = @import("api/natives.zig");
const event_words = api_event.max_words;
const Widget = widget_mod.Widget;
pub const Value = ztcl.Value;

/// The codes of the errors, in the order of `ZTK_ERR_*` in `ztk.h`. A new
/// error goes at the end, so the numbers of a release stay.
pub const codes = [_][]const u8{ "Destroyed", "NoWidget", "NotANotebook", "CannotManage", "NotAPage", "PageDisabled", "OutOfMemory", "BadArgument", "Refused" };

/// A handle of the ABI: the command handle of the widget, which the App
/// keeps until its end and which has no widget after the destroy, and a
/// copy of the path with a 0 at the end, for `ztk_widget_path`. With the
/// handle, a call finds its widget with one lookup of an integer and no
/// lookup of the path.
pub const Entry = struct { handle: ?*widget_mod.Handle, path: [:0]u8 };

pub const Ui = struct {
    app: *App,
    gpa: std.mem.Allocator,
    /// The widget and the path of each handle that this Ui gave.
    paths: std.AutoHashMapUnmanaged(u64, Entry) = .empty,
    /// The message of the last error, with a 0 at the end.
    err: [256]u8 = @splat(0),
    /// The callbacks, freed with the Ui.
    holds: std.ArrayListUnmanaged(*Hold) = .empty,
    /// The count of the callback commands made: the number of the next name.
    cb_count: u64 = 0,
    /// Frees the data of a callback that goes away (`ztk_set_release`).
    release: Release = null,
    /// The count of variables and of widget names that this Ui made.
    vars: u64 = 0,
    names: u64 = 0,
    /// A buffer for the name of a variable or a callback.
    name_buf: [64]u8 = undefined,
    /// The copies of the texts of the results of `ztk_batch_run`, until
    /// the next run.
    batch_texts: std.ArrayListUnmanaged([]u8) = .empty,

    /// A C callback: `f(data, handle)`.
    pub const Callback = ?*const fn (data: ?*anyopaque, w: u64) callconv(.c) void;
    /// A C callback of `xscrollcommand`: `f(data, handle, first, last)`.
    pub const ScrollCallback = ?*const fn (data: ?*anyopaque, w: u64, first: f64, last: f64) callconv(.c) void;
    /// A C callback of the `command` of a scrollbar: `f(data, handle, view)`.
    pub const ViewCallback = ?*const fn (data: ?*anyopaque, w: u64, ev: *const View) callconv(.c) void;
    /// The words of the `command` of a scrollbar (`ztk_view`, the `View`
    /// of the API); `action` and `what` are the numbers of their enums.
    pub const View = extern struct {
        action: c_int,
        fraction: f64,
        number: c_int,
        what: c_int,
    };
    /// A C callback with text: `f(data, handle, text, len)`.
    pub const DataCallback = ?*const fn (data: ?*anyopaque, w: u64, text: [*]const u8, len: usize) callconv(.c) void;
    /// A C callback of `validatecommand`: true takes the change.
    pub const ValidateCallback = ?*const fn (data: ?*anyopaque, w: u64, ev: *const Validate) callconv(.c) bool;
    /// The fields of a validation (`ztk_validate`, the `Validate` of the API).
    pub const Validate = extern struct {
        action: c_int,
        index: c_int,
        new_text: [*:0]const u8,
        old_text: [*:0]const u8,
        change: [*:0]const u8,
        reason: [*:0]const u8,
    };
    /// A C callback of `bind`: `f(data, handle, event)`.
    pub const EventCallback = ?*const fn (data: ?*anyopaque, w: u64, ev: *const Event) callconv(.c) void;
    /// The fields of an event of `bind` (`ztk_event`, the `Event` of the API).
    pub const Event = extern struct {
        x: c_int,
        y: c_int,
        x_root: c_int,
        y_root: c_int,
        button: c_int,
        keysym: [*:0]const u8,
        chr: [*:0]const u8,
        delta: f64,
        width: c_int,
        height: c_int,
        state: c_int,
        data: [*:0]const u8,
    };
    /// The C callback type of the event `E`.
    pub fn CallbackOf(comptime E: type) type {
        return switch (E) {
            api_types.Press => Callback,
            api_types.Scroll => ScrollCallback,
            api_types.View => ViewCallback,
            api_types.Data, api_types.Action, api_types.Path => DataCallback,
            api_types.Validate => ValidateCallback,
            api_types.Event => EventCallback,
            else => @compileError("abi: no C callback for " ++ @typeName(E)),
        };
    }
    const Hold = struct { ui: *Ui, f: *const anyopaque, data: ?*anyopaque, h: u64, cmd: ?*ztcl.interp.Command = null, once: bool = false };

    /// A C function that frees the data of a callback: the binding gives
    /// it with `ztk_set_release`.
    pub const Release = ?*const fn (data: ?*anyopaque) callconv(.c) void;

    /// The delete of the command of a callback: frees the callback.
    /// Frees a hold of a callback that ran its one time.
    pub fn holdDone(hd: *Hold) void {
        const ui = hd.ui;
        for (ui.holds.items, 0..) |x, i| if (x == hd) {
            _ = ui.holds.orderedRemove(i);
            break;
        };
        if (ui.release) |rel| rel(hd.data);
        ui.gpa.destroy(hd);
    }

    pub fn init(gpa: std.mem.Allocator, app: *App) Ui {
        return .{ .app = app, .gpa = gpa };
    }

    /// Frees the texts of the results of the last `ztk_batch_run`.
    pub fn batchReset(ui: *Ui) void {
        for (ui.batch_texts.items) |s| ui.gpa.free(s);
        ui.batch_texts.clearRetainingCapacity();
    }

    /// A copy of `text` for a result of `ztk_batch_run`, which lives
    /// until the next run.
    pub fn batchText(ui: *Ui, text: []const u8) error{OutOfMemory}![]const u8 {
        try ui.batch_texts.ensureUnusedCapacity(ui.gpa, 1);
        const copy = try ui.gpa.dupe(u8, text);
        ui.batch_texts.appendAssumeCapacity(copy);
        return copy;
    }

    pub fn deinit(ui: *Ui) void {
        ui.batchReset();
        ui.batch_texts.deinit(ui.gpa);
        var it = ui.paths.valueIterator();
        while (it.next()) |p| ui.gpa.free(p.path);
        ui.paths.deinit(ui.gpa);
        for (ui.holds.items) |h| {
            if (ui.release) |r| r(h.data);
            ui.gpa.destroy(h);
        }
        ui.holds.deinit(ui.gpa);
    }

    /// Makes a widget of the class command `class` under the widget of
    /// `parent` (0 for "."), with the option pairs `pairs`.
    pub fn create(ui: *Ui, class: []const u8, parent: u64, pairs: []const Value) Error!u64 {
        const cls = ui.app.classes.get(class) orelse return error.BadArgument;
        const base = if (parent == 0) "" else blk: {
            const p = try ui.widget(parent);
            break :blk if (std.mem.eql(u8, p.path, ".")) "" else p.path;
        };
        ui.names += 1;
        const path = try std.fmt.allocPrint(ui.gpa, "{s}.z{d}", .{ base, ui.names });
        defer ui.gpa.free(path);
        const app = ui.app;
        app.enter();
        defer app.leave();
        const w = widget_mod.make(app, cls, path, pairs) catch |e| return refused(e);
        return ui.handleOf(w);
    }

    /// Sets the option pairs `pairs` of the widget of `h`.
    pub fn configure(ui: *Ui, h: u64, pairs: []const Value) Error!void {
        const w = try ui.widget(h);
        const app = ui.app;
        app.enter();
        defer app.leave();
        options.apply(w, app.it, pairs) catch |e| return refused(e);
    }

    /// Runs the Tk command of `words`, each one word with no substitution.
    pub fn run(ui: *Ui, words: []const Value) Error!void {
        const app = ui.app;
        app.enter();
        defer app.leave();
        _ = app.it.callWords(words) catch |e| return refused(e);
    }

    /// Runs the widget command of the widget of `h` with `words`, whose
    /// first word is its path, and gives the text of its result, valid
    /// until the next call. The widget comes from the handle, so the call
    /// looks up no command, as the getters and setters of the ABI do: a
    /// proc that took the name of the path does not run. With a trace of
    /// execution on, the call goes through Tcl, so the trace sees it.
    pub fn runWidgetText(ui: *Ui, h: u64, words: []const Value) Error![]const u8 {
        const it = ui.app.it;
        const w = try ui.widget(h);
        // A trace of the command or of each command sees the call only
        // through Tcl; so does a command that a script deleted.
        const cmd = (w.handle orelse return ui.runText(words)).command orelse return ui.runText(words);
        if (it.exec_hooks.items.len != 0 or cmd.traces != null) return ui.runText(words);
        const app = ui.app;
        app.enter();
        defer app.leave();
        const r = callWidget(w, it, words) catch |e| return refused(e);
        return it.str(r) catch |e| refused(e);
    }

    /// The widget of `h` for a precompiled path (abi_fast.zig), with the
    /// one compute unit of the call spent, or null when the call must go
    /// through Tcl: a trace of the command or of each command, or a
    /// command that a script deleted.
    pub fn fastWidget(ui: *Ui, h: u64) Error!?*Widget {
        const w = try ui.widget(h);
        const it = ui.app.it;
        const cmd = (w.handle orelse return null).command orelse return null;
        if (it.exec_hooks.items.len != 0 or cmd.traces != null) return null;
        if (it.compute_limit == 0) it.limitOut() catch |e| return refused(e);
        it.compute_limit -= 1;
        return w;
    }

    /// `runWidgetText` with no result.
    pub fn runWidget(ui: *Ui, h: u64, words: []const Value) Error!void {
        _ = try ui.runWidgetText(h, words);
    }

    /// `widget.runOn` with the count of one compute unit and the frame of
    /// a host, as `callWords`, `Interp.call`, and `hostNative` of ztcl do
    /// for a native command (src/interp.zig of ztcl).
    noinline fn callWidget(w: *widget_mod.Widget, it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
        if (it.compute_limit == 0) try it.limitOut();
        it.compute_limit -= 1;
        if (it.nest != 0) return widget_mod.runOn(w, it, words, null);
        it.native_base = @frameAddress();
        it.heap.scopes += 1;
        it.nest += 1;
        defer {
            it.nest -= 1;
            it.heap.scopes -= 1;
        }
        return widget_mod.runOn(w, it, words, null);
    }

    /// Runs the native command `f` with `words`, whose first word is its
    /// name, and gives the text of its result, valid until the next call.
    /// The call looks up no command (src/api/natives.zig): a proc of the
    /// same name does not run. With a trace of execution on, the call goes
    /// through Tcl, so the trace sees it.
    pub fn runNativeText(ui: *Ui, comptime f: *const natives.Native, words: []const Value) Error![]const u8 {
        const it = ui.app.it;
        if (it.exec_hooks.items.len != 0) return ui.runText(words);
        const app = ui.app;
        app.enter();
        defer app.leave();
        const r = callNative(f, it, words) catch |e| return refused(e);
        return it.str(r) catch |e| refused(e);
    }

    /// `runNativeText` with no result.
    pub fn runNative(ui: *Ui, comptime f: *const natives.Native, words: []const Value) Error!void {
        _ = try ui.runNativeText(f, words);
    }

    /// Calls `f` with the count of one compute unit and the frame of a
    /// host, as `callWidget` does.
    noinline fn callNative(comptime f: *const natives.Native, it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
        if (it.compute_limit == 0) try it.limitOut();
        it.compute_limit -= 1;
        if (it.nest != 0) return f(it, words, null);
        it.native_base = @frameAddress();
        it.heap.scopes += 1;
        it.nest += 1;
        defer {
            it.nest -= 1;
            it.heap.scopes -= 1;
        }
        return f(it, words, null);
    }

    /// Runs the Tk command of `words` and gives the text of its result,
    /// valid until the next call.
    pub fn runText(ui: *Ui, words: []const Value) Error![]const u8 {
        const app = ui.app;
        app.enter();
        defer app.leave();
        const r = app.it.callWords(words) catch |e| return refused(e);
        return app.it.str(r) catch |e| refused(e);
    }

    /// The text of the option `name` ("-text") of the widget of `h`,
    /// valid until the next call.
    pub fn cget(ui: *Ui, h: u64, name: []const u8) Error![]const u8 {
        const w = try ui.widget(h);
        const it = ui.app.it;
        // The text of the option as it is, with no value of Tcl between.
        const i = options.findFor(w, it, name) catch |e| return refused(e);
        return options.textOf(w, it, i) catch |e| refused(e);
    }

    /// Destroys the widget of `h` and its children.
    pub fn destroy(ui: *Ui, h: u64) Error!void {
        widget_mod.destroy(try ui.widget(h));
    }

    /// The value of a callback option: a command that calls `f(data, h)`.
    pub fn callback(ui: *Ui, f: Callback, data: ?*anyopaque, h: u64) Error!Value {
        return ui.callbackValueOf(api_types.Press, f, data, h);
    }

    /// The value of a callback option of a widget: a command value of
    /// ztcl (ztcl#2395) with the text ::ztk::abi::cbN, so `cget` gives
    /// a text, and no command in a namespace (ztk#2247). A
    /// callback of an event with fields is the list of the value and its
    /// field words (" %d %i"), which the run site replaces with the
    /// values of the event. The hold lives as long as the Ui.
    pub fn callbackValueOf(ui: *Ui, comptime E: type, f: CallbackOf(E), data: ?*anyopaque, h: u64) Error!Value {
        const fp = f orelse return .{ .str = "" };
        const hd = try ui.gpa.create(Hold);
        errdefer ui.gpa.destroy(hd);
        hd.* = .{ .ui = ui, .f = @ptrCast(fp), .data = data, .h = h };
        try ui.holds.append(ui.gpa, hd);
        errdefer _ = ui.holds.pop();
        const it = ui.app.it;
        ui.cb_count += 1;
        const name = try std.fmt.allocPrint(it.alloc(), "::ztk::abi::cb{d}", .{ui.cb_count});

        const cv = it.commandValue(name, Trampoline(E).call, hd) catch return error.OutOfMemory;
        hd.cmd = it.commandOfValue(cv);
        return api_event.withFields(it, cv, api_event.suffix(E));
    }

    /// `callbackValueOf` of a callback that runs one time, the command of
    /// `after`: the hold is freed after the call.
    pub fn callbackValueOnceOf(ui: *Ui, comptime E: type, f: CallbackOf(E), data: ?*anyopaque, h: u64) Error!Value {
        const v = try ui.callbackValueOf(E, f, data, h);
        if (ui.holds.items.len > 0 and f != null) ui.holds.items[ui.holds.items.len - 1].once = true;
        return v;
    }

    /// A callback that runs one time, the command of `after`: the hold
    /// is freed after the call.
    pub fn callbackOnce(ui: *Ui, f: Callback, data: ?*anyopaque, h: u64) Error!Value {
        return ui.callbackValueOnceOf(api_types.Press, f, data, h);
    }

    /// Sets what a screen reader says about the widget of `h`.
    pub fn a11y(ui: *Ui, h: u64, name: ?[*:0]const u8, description: ?[*:0]const u8) Error!void {
        if (name == null and description == null) return;
        const w = try ui.widget(h);
        const span = std.mem.span;
        @import("a11y.zig").setText(w, if (name) |s| span(s) else null, if (description) |s| span(s) else null) catch |e| return refused(e);
    }

    /// Gives the handle `h` to the callbacks from the `from`th on: the
    /// callbacks of a `create`, made before the widget had a handle.
    pub fn fixHolds(ui: *Ui, from: usize, h: u64) void {
        for (ui.holds.items[from..]) |hd| hd.h = h;
    }

    /// The name of the variable of handle `v`.
    pub fn varName(ui: *Ui, v: u64) Error![]const u8 {
        if (v == 0 or v > ui.vars) return error.BadArgument;
        return std.fmt.bufPrint(&ui.name_buf, "::ztk::abi::v{d}", .{v}) catch error.OutOfMemory;
    }

    /// Makes a variable with the text `initial`.
    pub fn varNew(ui: *Ui, initial: []const u8) Error!u64 {
        _ = try ui.app.it.internNs("ztk::abi");
        ui.vars += 1;
        errdefer ui.vars -= 1;
        try ui.varSet(ui.vars, initial);
        return ui.vars;
    }

    pub fn varSet(ui: *Ui, v: u64, text: []const u8) Error!void {
        const name = try ui.varName(v);
        const it = ui.app.it;
        const app = ui.app;
        app.enter();
        defer app.leave();
        it.setVar(name, .{ .str = try it.alloc().dupe(u8, text) }) catch |e| return refused(e);
    }

    /// The text of a variable, valid until the next call.
    pub fn varGet(ui: *Ui, v: u64) Error![]const u8 {
        const name = try ui.varName(v);
        const it = ui.app.it;
        const r = it.getVar(name) catch |e| return refused(e);
        return it.str(r) catch |e| refused(e);
    }

    /// Calls `f(data, 0)` after each write of the variable `v` (`trace
    /// add variable NAME write`), and gives the id of the watch for
    /// `varUnwatch`: the text of the command value of the callback
    /// (ztk#2247).
    pub fn varWatch(ui: *Ui, v: u64, f: Callback, data: ?*anyopaque) Error![]const u8 {
        const it = ui.app.it;
        const name = try it.alloc().dupe(u8, try ui.varName(v));
        if (f == null) return error.BadArgument;
        const cb = try ui.callbackValueOf(api_types.Press, f, data, 0);
        try ui.run(&.{ .{ .str = "trace" }, .{ .str = "add" }, .{ .str = "variable" }, .{ .str = name }, .{ .str = "write" }, cb });
        return it.alloc().dupe(u8, it.str(cb) catch |e| return refused(e)) catch error.OutOfMemory;
    }

    /// Ends the watch `id` of `varWatch` of the variable `v`, and frees
    /// its callback (ztk#2366).
    pub fn varUnwatch(ui: *Ui, v: u64, id: []const u8) Error!void {
        const it = ui.app.it;
        const name = try it.alloc().dupe(u8, try ui.varName(v));
        const cmd = try it.alloc().dupe(u8, id);
        try ui.run(&.{ .{ .str = "trace" }, .{ .str = "remove" }, .{ .str = "variable" }, .{ .str = name }, .{ .str = "write" }, .{ .str = cmd } });
        for (ui.holds.items) |hd| {
            const c = hd.cmd orelse continue;
            if (!std.mem.eql(u8, c.name, cmd)) continue;
            c.ctx = null;
            holdDone(hd);
            return;
        }
    }

    /// The handle of the widget of `path`, or 0 when there is none.
    pub fn handle(ui: *Ui, path: []const u8) error{ NoWidget, OutOfMemory }!u64 {
        const w = ui.app.find(path) orelse return error.NoWidget;
        return ui.handleOf(w);
    }

    /// The handle of `w`.
    pub fn handleOf(ui: *Ui, w: *Widget) error{OutOfMemory}!u64 {
        const h = w.serial + 1;
        const e = try ui.paths.getOrPut(ui.gpa, h);
        if (!e.found_existing) e.value_ptr.* = .{
            .handle = w.handle,
            .path = ui.gpa.dupeSentinel(u8, w.path, 0) catch |err| {
                ui.paths.removeByPtr(e.key_ptr);
                return err;
            },
        };
        return h;
    }

    /// The widget of a handle.
    pub fn widget(ui: *Ui, h: u64) error{Destroyed}!*Widget {
        const e = ui.paths.get(h) orelse return error.Destroyed;
        const w = if (e.handle) |hd| hd.widget orelse return error.Destroyed else ui.app.find(e.path) orelse return error.Destroyed;
        return if (w.serial + 1 == h) w else error.Destroyed;
    }

    /// Keeps the message of `e` and gives its code. The message of
    /// `error.Refused` is the result of the interp.
    pub fn fail(ui: *Ui, e: anyerror) c_int {
        const name = if (e == error.Refused) ui.app.it.str(ui.app.it.result) catch "Refused" else @errorName(e);
        const n = @min(name.len, ui.err.len - 1);
        @memcpy(ui.err[0..n], name[0..n]);
        ui.err[n] = 0;
        return code(e);
    }

    /// Keeps the message of a value of `cget` that the type of the getter
    /// can not hold, such as "" of `-endline` for an integer, and gives
    /// the code of `error.Refused` (ztk#1868).
    pub fn badValue(ui: *Ui, what: []const u8, s: []const u8) c_int {
        const msg = std.fmt.bufPrint(ui.err[0 .. ui.err.len - 1], "expected {s} but got \"{s}\"", .{ what, s }) catch ui.err[0 .. ui.err.len - 1];
        ui.err[msg.len] = 0;
        return code(error.Refused);
    }
};

/// The precompiled paths of the calls (abi_fast.zig).
pub const fast = @import("abi_fast.zig");
/// The adapter of the calls with a typed core function (`ztkCall`).
pub const adapt = @import("api/adapt.zig");
/// The C exports of the native API, made at comptime (libztk only).
pub const exports = @import("abi_export.zig");

pub const Error = error{ Destroyed, NoWidget, BadArgument, Refused, OutOfMemory };

pub fn refused(e: ztcl.Error) Error {
    return if (e == error.OutOfMemory) error.OutOfMemory else error.Refused;
}

/// The Tcl command of a C callback of the event `E`: it reads the words
/// of Tk (api/event.zig) and calls the C function.
fn Trampoline(comptime E: type) type {
    return struct {
        fn call(it: *ztcl.Interp, argv: []const Value, site: ?*ztcl.interp.Cmd) ztcl.Error!Value {
            const c: ?*ztcl.interp.Command = it.findCommand(try it.str(argv[0])) orelse if (site) |s| s.resolved else null;
            const h: *Ui.Hold = @ptrCast(@alignCast((c orelse return Value.empty).ctx orelse return Value.empty));
            var words: [event_words][]const u8 = undefined;
            const n = @min(argv.len - 1, words.len);
            for (argv[1..][0..n], 0..) |a, i| words[i] = try it.str(a);
            const ev = api_event.parse(E, words[0..n]) orelse return Value.empty;
            const f: @typeInfo(Ui.CallbackOf(E)).optional.child = @ptrCast(@alignCast(h.f));
            switch (E) {
                api_types.Press => {
                    f(h.data, h.h);
                    if (h.once) {
                        Ui.holdDone(h);
                        c.?.ctx = null;
                    }
                },
                api_types.Scroll => f(h.data, h.h, ev.first, ev.last),
                api_types.View => {
                    const v: Ui.View = .{ .action = @backingInt(ev.action), .fraction = ev.fraction, .number = ev.number, .what = @backingInt(ev.what) };
                    f(h.data, h.h, &v);
                },
                api_types.Data, api_types.Action, api_types.Path => f(h.data, h.h, ev.data.ptr, ev.data.len),
                api_types.Validate => {
                    const a = it.alloc();
                    const v: Ui.Validate = .{
                        .action = ev.action,
                        .index = ev.index,
                        .new_text = try a.dupeSentinel(u8, ev.new, 0),
                        .old_text = try a.dupeSentinel(u8, ev.old, 0),
                        .change = try a.dupeSentinel(u8, ev.change, 0),
                        .reason = try a.dupeSentinel(u8, ev.reason, 0),
                    };
                    return .{ .int = @intFromBool(f(h.data, h.h, &v)) };
                },
                api_types.Event => {
                    const a = it.alloc();
                    const v: Ui.Event = .{
                        .x = ev.x,
                        .y = ev.y,
                        .x_root = ev.x_root,
                        .y_root = ev.y_root,
                        .button = ev.button,
                        .keysym = try a.dupeSentinel(u8, ev.keysym, 0),
                        .chr = try a.dupeSentinel(u8, ev.char, 0),
                        .delta = ev.delta,
                        .width = ev.width,
                        .height = ev.height,
                        .state = ev.state,
                        .data = try a.dupeSentinel(u8, ev.data, 0),
                    };
                    f(h.data, h.h, &v);
                },
                else => comptime unreachable,
            }
            return Value.empty;
        }
    };
}

/// A boolean of Tk: 1, 0, true, false, yes, no, on, off.
pub const parseBool = options.parseBool;

/// The code of an error: its place in `codes` + 1.
pub fn code(e: anyerror) c_int {
    const name = @errorName(e);
    inline for (codes, 1..) |c, i| if (std.mem.eql(u8, name, c)) return i;
    return codes.len + 1;
}
