//! The app of the Zig API: an interpreter, a backend, and an `App`.
//!
//! `Ui` must stay at its address from `init` to `deinit`: each `Widget`
//! points to it. The names of the widgets and of the callbacks live in
//! the arena of the `Ui`, so a handle stays valid memory until `deinit`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const backend = @import("../backend.zig");
const Backend = backend.Backend;
const Platform = @import("../platform/platform.zig").Platform;
const types = @import("types.zig");
const event = @import("event.zig");
const Widget = @import("Widget.zig");
const Var = @import("Var.zig").Var;
const Value = ztcl.Value;
const Error = types.Error;

const Ui = @This();

gpa: std.mem.Allocator,
/// The names of the widgets and of the callbacks.
arena: std.heap.ArenaAllocator,
it: ztcl.Interp,
app: *App,
/// The backend that `init` opened, when the caller gave none.
own: ?Backend = null,
next_name: u32 = 0,
/// The count of the variables of `variable`, for their names.
next_var: u32 = 0,
/// The callbacks that live as Tcl commands.
holds: std.ArrayList(*Hold) = .empty,

/// A callback that lives as a Tcl command: its data and how to free it.
pub const Hold = struct { data: *anyopaque, free: *const fn (std.mem.Allocator, *anyopaque) void };

pub const Options = struct {
    io: std.Io,
    /// The environment of the process (`init.environ_map`): with no
    /// `platform`, `init` picks the backend of the system from it, as
    /// libztk does (src/backend.zig).
    environ_map: ?*const std.process.Environ.Map = null,
    /// No window on the screen: for tests and servers.
    headless: bool = false,
    /// A backend that the caller made.
    platform: ?Platform = null,
    dark: bool = false,
};

pub const InitError = error{ NoPlatform, OutOfMemory } || backend.Error || ztcl.Error;

pub fn init(ui: *Ui, gpa: std.mem.Allocator, opts: Options) !void {
    ui.* = .{ .gpa = gpa, .arena = .init(gpa), .it = undefined, .app = undefined };
    errdefer ui.arena.deinit();
    try ui.it.init(gpa);
    errdefer ui.it.deinit();
    const platform = opts.platform orelse blk: {
        var env: backend.Env = if (opts.environ_map) |m| .fromMap(m) else .{};
        if (opts.headless) env.headless = true;
        if (!env.headless and opts.environ_map == null) return error.NoPlatform;
        ui.own = try backend.open(gpa, env, false);
        break :blk ui.own.?.platform();
    };
    errdefer if (ui.own) |b| b.deinit();
    ui.app = try App.init(gpa, &ui.it, .{ .platform = platform, .dark = opts.dark, .io = opts.io, .render_mode = .inline_draw, .animations = false });
}

pub fn deinit(ui: *Ui) void {
    ui.app.deinit();
    if (ui.own) |b| b.deinit();
    for (ui.holds.items) |h| {
        h.free(ui.gpa, h.data);
        ui.gpa.destroy(h);
    }
    ui.holds.deinit(ui.gpa);
    ui.it.deinit();
    ui.arena.deinit();
}

/// The main window, `.`.
pub fn root(ui: *Ui) Widget {
    return .{ .ui = ui, .path = "." };
}

/// Runs the event loop until the main window closes.
pub fn run(ui: *Ui) Error!void {
    ui.app.run() catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.Refused;
}

/// Runs the pending events and draws the frame, as `update` does.
pub fn update(ui: *Ui) Error!void {
    _ = try ui.call(&.{.{ .str = "update" }});
}

/// Sets the title of the main window.
pub fn title(ui: *Ui, text: []const u8) Error!void {
    _ = try ui.call(&.{ .{ .str = "wm" }, .{ .str = "title" }, .{ .str = "." }, .{ .str = text } });
}

/// The message of the last refused call. Valid until the next call.
pub fn lastError(ui: *Ui) []const u8 {
    return ui.it.str(ui.it.result) catch "";
}

/// Runs one Tk command. Each value is one word, with no substitution.
pub fn call(ui: *Ui, words: []const Value) Error!Value {
    return ui.it.callWords(words) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Refused,
    };
}

/// Runs the call `C` of api/calls.zig on the app (`Widget.run`).
pub fn runCall(ui: *Ui, comptime C: type, args: anytype) Error!C.Result {
    return ui.root().run(C, args);
}

const calls = @import("calls.zig");

/// Shows a short message at the bottom of the window (`ztk::toast`), and
/// gives the path of its label.
pub fn toast(ui: *Ui, opts: types.Toast) Error![]const u8 {
    return ui.runCall(calls.toast, opts);
}

/// True when the system and the backend have `feature`, such as "tray"
/// (`ztk::has`).
pub fn has(ui: *Ui, feature: []const u8) Error!bool {
    return ui.runCall(calls.has, types.Feature{ .feature = feature });
}

/// The system of the program, such as "macos" (`ztk::platform os`).
pub fn platformOs(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.platform_os, .{});
}

/// The form of the device: desktop, phone, or tablet (`ztk::platform form`).
pub fn platformForm(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.platform_form, .{});
}

/// Shows a message and gives the name of the button (`tk_messageBox`).
pub fn messageBox(ui: *Ui, opts: types.MessageBox) Error![]const u8 {
    return ui.runCall(calls.message_box, opts);
}

/// Shows the color chooser and gives the color (`tk_chooseColor`).
pub fn chooseColor(ui: *Ui, opts: types.ChooseColor) Error![]const u8 {
    return ui.runCall(calls.choose_color, opts);
}

/// Shows the chooser to open a file and gives its path (`tk_getOpenFile`).
pub fn getOpenFile(ui: *Ui, opts: types.FileDialog) Error![]const u8 {
    return ui.runCall(calls.get_open_file, opts);
}

/// Shows the chooser to save a file and gives its path (`tk_getSaveFile`).
pub fn getSaveFile(ui: *Ui, opts: types.FileDialog) Error![]const u8 {
    return ui.runCall(calls.get_save_file, opts);
}

/// Shows the folder chooser and gives its path (`tk_chooseDirectory`).
pub fn chooseDirectory(ui: *Ui, opts: types.ChooseDirectory) Error![]const u8 {
    return ui.runCall(calls.choose_directory, opts);
}

/// Makes a variable with the value `initial`, for the `textvariable` or
/// the `variable` of a widget (`Var.zig`).
pub fn variable(ui: *Ui, comptime T: type, initial: T) Error!Var(T) {
    ui.next_var += 1;
    if (ui.next_var == 1) _ = try ui.call(&.{ .{ .str = "namespace" }, .{ .str = "eval" }, .{ .str = "::ztk::api" }, .{ .str = "" } });
    const v: Var(T) = .{ .ui = ui, .name = try std.fmt.allocPrint(ui.arena.allocator(), "::ztk::api::v{d}", .{ui.next_var}) };
    try v.set(initial);
    return v;
}

/// Makes a widget of the Tk class command `class` under `parent`, with
/// a new name, and sets `opts`.
pub fn create(ui: *Ui, comptime class: []const u8, parent: Widget, opts: anytype) Error!Widget {
    const base = if (std.mem.eql(u8, parent.path, ".")) "" else parent.path;
    ui.next_name += 1;
    const path = try std.fmt.allocPrint(ui.arena.allocator(), "{s}.w{d}", .{ base, ui.next_name });
    const w: Widget = .{ .ui = ui, .path = path };
    const cls = ui.app.classes.get(class) orelse return error.Refused;
    var buf: [256]Value = undefined;
    const ps = try w.pairs(opts, &buf);
    ui.app.enter();
    defer ui.app.leave();
    _ = @import("../widget.zig").make(ui.app, cls, path, ps) catch |e| return Widget.refused(e);
    try w.applyA11y(opts);
    return w;
}

/// A Tcl command that calls `cb` with `w` and the words of Tk
/// (event.zig): the value of an option such as `-command` or
/// `-xscrollcommand`.
pub fn hold(ui: *Ui, w: Widget, comptime E: type, cb: types.Callback(E)) Error!Value {
    const On = struct {
        cb: types.Callback(E),
        widget: Widget,

        fn free(gpa: std.mem.Allocator, p: *anyopaque) void {
            gpa.destroy(@as(*@This(), @ptrCast(@alignCast(p))));
        }

        fn call(it: *ztcl.Interp, argv: []const Value, site: ?*ztcl.interp.Cmd) ztcl.Error!Value {
            const c: ?*ztcl.interp.Command = it.findCommand(try it.str(argv[0])) orelse if (site) |s| s.resolved else null;
            const h: *Hold = @ptrCast(@alignCast((c orelse return Value.empty).ctx orelse return Value.empty));
            const on: *@This() = @ptrCast(@alignCast(h.data));
            var words: [event.max_words][]const u8 = undefined;
            const n = @min(argv.len - 1, words.len);
            for (argv[1..][0..n], 0..) |a, i| words[i] = try it.str(a);
            var ev = event.parse(E, words[0..n]) orelse return Value.empty;
            ev.widget = on.widget;
            const r = on.cb.f(on.cb.ctx, ev);
            return if (@TypeOf(r) == bool) .{ .int = @intFromBool(r) } else Value.empty;
        }
    };
    const on = try ui.gpa.create(On);
    errdefer ui.gpa.destroy(on);
    on.* = .{ .cb = cb, .widget = w };
    const h = try ui.gpa.create(Hold);
    errdefer ui.gpa.destroy(h);
    h.* = .{ .data = on, .free = On.free };
    try ui.holds.append(ui.gpa, h);
    const name = try std.fmt.allocPrint(ui.arena.allocator(), "ztk::api::cb{d}", .{ui.holds.items.len});
    ui.it.register(name, On.call) catch return error.OutOfMemory;
    ui.it.commands.get(name).?.ctx = h;
    return .{ .str = try std.mem.concat(ui.arena.allocator(), u8, &.{ name, event.suffix(E) }) };
}
