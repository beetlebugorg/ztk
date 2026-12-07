//! The base of the native C ABI of ztk (`ztk_*`), beside the C API of Tcl
//! and Tk that libztk also has. `bindings/c/abi_gen.zig`, which
//! `tools/api-gen.zig` writes from the Zig API, has one C function for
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
//! message for `ztk_last_error`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

/// The codes of the errors, in the order of `ZTK_ERR_*` in `ztk.h`. A new
/// error goes at the end, so the numbers of a release stay.
pub const codes = [_][]const u8{ "Destroyed", "NoWidget", "NotANotebook", "CannotManage", "NotAPage", "PageDisabled", "OutOfMemory", "BadArgument" };

pub const Ui = struct {
    app: *App,
    gpa: std.mem.Allocator,
    /// The path of each handle that this Ui gave.
    paths: std.AutoHashMapUnmanaged(u64, []u8) = .empty,
    /// The message of the last error, with a 0 at the end.
    err: [256]u8 = @splat(0),

    pub fn init(gpa: std.mem.Allocator, app: *App) Ui {
        return .{ .app = app, .gpa = gpa };
    }

    pub fn deinit(ui: *Ui) void {
        var it = ui.paths.valueIterator();
        while (it.next()) |p| ui.gpa.free(p.*);
        ui.paths.deinit(ui.gpa);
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
        if (!e.found_existing) e.value_ptr.* = ui.gpa.dupe(u8, w.path) catch |err| {
            ui.paths.removeByPtr(e.key_ptr);
            return err;
        };
        return h;
    }

    /// The widget of a handle.
    pub fn widget(ui: *Ui, h: u64) error{Destroyed}!*Widget {
        const path = ui.paths.get(h) orelse return error.Destroyed;
        const w = ui.app.find(path) orelse return error.Destroyed;
        return if (w.serial + 1 == h) w else error.Destroyed;
    }

    /// Keeps the message of `e` and gives its code.
    pub fn fail(ui: *Ui, e: anyerror) c_int {
        const name = @errorName(e);
        const n = @min(name.len, ui.err.len - 1);
        @memcpy(ui.err[0..n], name[0..n]);
        ui.err[n] = 0;
        return code(e);
    }
};

/// The code of an error: its place in `codes` + 1.
pub fn code(e: anyerror) c_int {
    const name = @errorName(e);
    inline for (codes, 1..) |c, i| if (std.mem.eql(u8, name, c)) return i;
    return codes.len + 1;
}
