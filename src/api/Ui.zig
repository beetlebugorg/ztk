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

pub const Hold = struct { cb: types.Callback(types.Press), widget: Widget };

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
    for (ui.holds.items) |h| ui.gpa.destroy(h);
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

/// A Tcl command that calls `cb` with `w`: the value of an option such as
/// `-command`.
pub fn hold(ui: *Ui, w: Widget, cb: types.Callback(types.Press)) Error!Value {
    const h = try ui.gpa.create(Hold);
    errdefer ui.gpa.destroy(h);
    h.* = .{ .cb = cb, .widget = w };
    try ui.holds.append(ui.gpa, h);
    const name = try std.fmt.allocPrint(ui.arena.allocator(), "ztk::api::cb{d}", .{ui.holds.items.len});
    ui.it.register(name, trampoline) catch return error.OutOfMemory;
    ui.it.commands.get(name).?.ctx = h;
    return .{ .str = name };
}

fn trampoline(it: *ztcl.Interp, argv: []const Value, site: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const c: ?*ztcl.interp.Command = it.findCommand(try it.str(argv[0])) orelse if (site) |s| s.resolved else null;
    const h: *Hold = @ptrCast(@alignCast((c orelse return Value.empty).ctx orelse return Value.empty));
    h.cb.f(h.cb.ctx, .{ .widget = h.widget });
    return Value.empty;
}
