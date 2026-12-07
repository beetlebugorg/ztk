//! The Zig API of ztk: the main entry point (docs/dev/zig-api.md).
//!
//! `Ui` owns an interpreter, a backend, and an `App`. A widget is a
//! `Widget` handle: the `Ui` and the path of the widget. A typed handle,
//! such as `Frame` or `Label`, wraps one `Widget` and has the options of
//! its class as a struct with defaults.
//!
//! Stage 1 of the plan: a call turns the fields of an option struct into
//! the words of the Tk command of the class, at comptime, and runs the
//! command with `callWords`. The field `text` gives `-text`, an enum
//! gives its tag name, and a null field gives no word, so `set` changes
//! only the fields that it names. A `Callback` becomes a Tcl command that
//! holds the context in its `ctx`, and calls the Zig function. Later
//! stages move the logic of each widget under this API, and the Tcl
//! command becomes the thin layer, in the shape of the C layer of Tk.
//!
//! A handle stays valid memory after `destroy`: each call on it then
//! gives `error.Destroyed`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const Headless = @import("../platform/headless.zig").Headless;
const Platform = @import("../platform/platform.zig").Platform;
const Value = ztcl.Value;
const a11y_mod = @import("../a11y.zig");

pub const Error = error{
    /// The widget of the handle was destroyed.
    Destroyed,
    /// Tk refused a call: `Ui.lastError` gives the message.
    Refused,
    OutOfMemory,
};

/// A function and its context, called on an event.
pub fn Callback(comptime Event: type) type {
    return struct {
        f: *const fn (ctx: ?*anyopaque, ev: Event) void,
        ctx: ?*anyopaque = null,

        /// A callback that calls `method(state, ev)`.
        pub fn from(state: anytype, comptime method: fn (@TypeOf(state), Event) void) @This() {
            const S = @TypeOf(state);
            return .{ .ctx = @ptrCast(state), .f = struct {
                fn call(ctx: ?*anyopaque, ev: Event) void {
                    method(@as(S, @ptrCast(@alignCast(ctx.?))), ev);
                }
            }.call };
        }
    };
}

/// The event of a button press: the widget that has it.
pub const Press = struct { widget: Widget };

/// What a screen reader says about a widget.
pub const A11y = struct {
    /// The name, when the widget shows no text, such as a button with
    /// only an icon.
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
};

pub const Side = enum { top, bottom, left, right };
pub const Fill = enum { none, x, y, both };
pub const Anchor = enum { n, ne, e, se, s, sw, w, nw, center };
pub const Relief = enum { flat, raised, sunken, groove, ridge, solid };

/// The options of `pack`.
pub const Pack = struct {
    side: ?Side = null,
    fill: ?Fill = null,
    expand: ?bool = null,
    anchor: ?Anchor = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
};

/// The options of `grid`.
pub const Grid = struct {
    row: ?i32 = null,
    column: ?i32 = null,
    rowspan: ?i32 = null,
    columnspan: ?i32 = null,
    /// A sticky text of the sides, such as "nsew".
    sticky: ?[]const u8 = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
};

pub const InitOptions = struct {
    /// No window on the screen: for tests and servers.
    headless: bool = false,
    /// A backend that the caller made. Null with `headless` makes one.
    platform: ?Platform = null,
    dark: bool = false,
    io: std.Io,
};

pub const Ui = struct {
    gpa: std.mem.Allocator,
    it: ztcl.Interp,
    app: *App,
    head: ?*Headless = null,
    next_name: u32 = 0,
    /// The callbacks that live as Tcl commands, freed by `deinit`.
    holds: std.ArrayList(*Hold) = .empty,

    const Hold = struct { f: *const fn (ctx: ?*anyopaque, ev: Press) void, ctx: ?*anyopaque, ui: *Ui, path: []const u8 };

    /// Makes the app. `ui` must stay at its address until `deinit`.
    pub fn init(ui: *Ui, gpa: std.mem.Allocator, opts: InitOptions) !void {
        ui.* = .{ .gpa = gpa, .it = undefined, .app = undefined };
        try ui.it.init(gpa);
        errdefer ui.it.deinit();
        const platform = opts.platform orelse blk: {
            if (!opts.headless) return error.NoPlatform;
            ui.head = try Headless.init(gpa);
            break :blk ui.head.?.platform();
        };
        errdefer if (ui.head) |h| h.deinit();
        ui.app = try App.init(gpa, &ui.it, .{ .platform = platform, .dark = opts.dark, .io = opts.io, .render_mode = .inline_draw, .animations = false });
    }

    pub fn deinit(ui: *Ui) void {
        ui.app.deinit();
        if (ui.head) |h| h.deinit();
        for (ui.holds.items) |h| {
            ui.gpa.free(h.path);
            ui.gpa.destroy(h);
        }
        ui.holds.deinit(ui.gpa);
        ui.it.deinit();
    }

    /// The main window, `.`.
    pub fn root(ui: *Ui) Widget {
        return .{ .ui = ui, .path = "." };
    }

    /// Runs the event loop until the main window closes.
    pub fn run(ui: *Ui) !void {
        ui.app.run() catch return ui.refused();
    }

    /// Runs the pending events and draws the frame, as `update` does.
    pub fn update(ui: *Ui) Error!void {
        _ = ui.it.eval("update") catch return ui.refused();
    }

    /// The message of the last refused call.
    pub fn lastError(ui: *Ui) []const u8 {
        return ui.it.str(ui.it.result) catch "";
    }

    /// Sets the title of the main window.
    pub fn title(ui: *Ui, text: []const u8) Error!void {
        _ = try ui.call(&.{ .{ .str = "wm" }, .{ .str = "title" }, .{ .str = "." }, .{ .str = text } });
    }

    pub fn frame(ui: *Ui, parent: Widget, opts: Frame.Options) Error!Frame {
        return .{ .w = try ui.make("frame", parent, opts) };
    }

    pub fn label(ui: *Ui, parent: Widget, opts: Label.Options) Error!Label {
        return .{ .w = try ui.make("label", parent, opts) };
    }

    fn refused(ui: *Ui) Error {
        _ = ui;
        return error.Refused;
    }

    fn call(ui: *Ui, words: []const Value) Error!Value {
        return ui.it.callWords(words) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.Refused,
        };
    }

    /// Makes a widget of the class `command` with a new name under
    /// `parent`, and the options of `opts`.
    pub fn make(ui: *Ui, command: []const u8, parent: Widget, opts: anytype) Error!Widget {
        const base = if (std.mem.eql(u8, parent.path, ".")) "" else parent.path;
        ui.next_name += 1;
        const path = try std.fmt.allocPrint(ui.it.alloc(), "{s}.w{d}", .{ base, ui.next_name });
        var words: std.ArrayList(Value) = .empty;
        try words.append(ui.it.alloc(), .{ .str = command });
        try words.append(ui.it.alloc(), .{ .str = path });
        const w: Widget = .{ .ui = ui, .path = path };
        try w.optionWords(&words, opts);
        _ = try ui.call(words.items);
        try w.applyA11y(opts);
        return w;
    }
};

/// A widget of any class.
pub const Widget = struct {
    ui: *Ui,
    path: []const u8,

    pub fn exists(w: Widget) bool {
        const r = w.ui.it.callWords(&.{ .{ .str = "winfo" }, .{ .str = "exists" }, .{ .str = w.path } }) catch return false;
        return std.mem.eql(u8, w.ui.it.str(r) catch "0", "1");
    }

    fn alive(w: Widget) Error!void {
        if (!w.exists()) return error.Destroyed;
    }

    /// Changes the options of `opts` that are not null.
    pub fn set(w: Widget, opts: anytype) Error!void {
        try w.alive();
        var words: std.ArrayList(Value) = .empty;
        try words.append(w.ui.it.alloc(), .{ .str = w.path });
        try words.append(w.ui.it.alloc(), .{ .str = "configure" });
        try w.optionWords(&words, opts);
        _ = try w.ui.call(words.items);
        try w.applyA11y(opts);
    }

    /// Sets what a screen reader says about the widget.
    pub fn accessible(w: Widget, a: A11y) Error!void {
        const node = w.ui.app.find(w.path) orelse return error.Destroyed;
        try a11y_mod.setText(node, a.name, a.description);
    }

    fn applyA11y(w: Widget, opts: anytype) Error!void {
        if (@hasField(@TypeOf(opts), "a11y")) {
            if (opts.a11y.name != null or opts.a11y.description != null) try w.accessible(opts.a11y);
        }
    }

    /// The value of one option as text, such as `get("text")`.
    pub fn get(w: Widget, comptime option: []const u8) Error![]const u8 {
        try w.alive();
        const r = try w.ui.call(&.{ .{ .str = w.path }, .{ .str = "cget" }, .{ .str = "-" ++ option } });
        return w.ui.it.str(r) catch error.Refused;
    }

    pub fn pack(w: Widget, opts: Pack) Error!void {
        try w.place("pack", opts);
    }

    pub fn grid(w: Widget, opts: Grid) Error!void {
        try w.place("grid", opts);
    }

    fn place(w: Widget, comptime manager: []const u8, opts: anytype) Error!void {
        try w.alive();
        var words: std.ArrayList(Value) = .empty;
        try words.append(w.ui.it.alloc(), .{ .str = manager });
        try words.append(w.ui.it.alloc(), .{ .str = w.path });
        try w.optionWords(&words, opts);
        _ = try w.ui.call(words.items);
    }

    pub fn destroy(w: Widget) Error!void {
        try w.alive();
        _ = try w.ui.call(&.{ .{ .str = "destroy" }, .{ .str = w.path } });
    }

    /// The words of the fields of `opts` that are not null.
    fn optionWords(w: Widget, words: *std.ArrayList(Value), opts: anytype) Error!void {
        const a = w.ui.it.alloc();
        const info = @typeInfo(@TypeOf(opts)).@"struct";
        inline for (info.field_names, info.field_types) |name, FT| {
            const v = @field(opts, name);
            if (comptime std.mem.eql(u8, name, "a11y")) {
                // `applyA11y` sets it after the command.
            } else if (comptime @typeInfo(FT) == .optional) {
                if (v) |x| {
                    try words.append(a, .{ .str = "-" ++ name });
                    try words.append(a, try w.word(x));
                }
            } else {
                try words.append(a, .{ .str = "-" ++ name });
                try words.append(a, try w.word(v));
            }
        }
    }

    fn word(w: Widget, x: anytype) Error!Value {
        const T = @TypeOf(x);
        return switch (@typeInfo(T)) {
            .int, .comptime_int => .{ .int = @intCast(x) },
            .bool => .{ .int = @intFromBool(x) },
            .@"enum" => .{ .str = @tagName(x) },
            .pointer => .{ .str = x },
            .@"struct" => if (T == Callback(Press)) try w.hold(x) else @compileError("no Tk word for " ++ @typeName(T)),
            else => @compileError("no Tk word for " ++ @typeName(T)),
        };
    }

    /// A Tcl command that calls the Zig callback `cb`.
    fn hold(w: Widget, cb: Callback(Press)) Error!Value {
        const ui = w.ui;
        const h = try ui.gpa.create(Hold);
        errdefer ui.gpa.destroy(h);
        h.* = .{ .f = cb.f, .ctx = cb.ctx, .ui = ui, .path = try ui.gpa.dupe(u8, w.path) };
        try ui.holds.append(ui.gpa, h);
        const name = try std.fmt.allocPrint(ui.it.alloc(), "::ztk::api::cb{d}", .{ui.holds.items.len});
        try ui.it.register(name, trampoline);
        ui.it.commands.get(name).?.ctx = h;
        return .{ .str = name };
    }

    const Hold = Ui.Hold;

    fn trampoline(_: *ztcl.Interp, _: []const Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!Value {
        const h: *Hold = @ptrCast(@alignCast(cmd.?.ctx.?));
        h.f(h.ctx, .{ .widget = .{ .ui = h.ui, .path = h.path } });
        return Value.empty;
    }
};

/// A frame: a box for other widgets.
pub const Frame = struct {
    w: Widget,

    pub const Options = struct {
        width: ?i32 = null,
        height: ?i32 = null,
        relief: ?Relief = null,
        borderwidth: ?i32 = null,
        background: ?[]const u8 = null,
        a11y: A11y = .{},
    };

    pub fn set(f: Frame, opts: Options) Error!void {
        return f.w.set(opts);
    }
};

/// A label: a line of text or an image that the user does not edit.
pub const Label = struct {
    w: Widget,

    pub const Options = struct {
        text: ?[]const u8 = null,
        anchor: ?Anchor = null,
        wraplength: ?i32 = null,
        foreground: ?[]const u8 = null,
        background: ?[]const u8 = null,
        a11y: A11y = .{},
    };

    pub fn set(l: Label, opts: Options) Error!void {
        return l.w.set(opts);
    }

    pub fn text(l: Label) Error![]const u8 {
        return l.w.get("text");
    }
};
