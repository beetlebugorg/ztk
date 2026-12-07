//! A widget of any class: the `Ui` and the Tk path of the widget. A
//! typed handle (`Handle`) wraps one.
//!
//! A call turns the fields of an options struct into the words of a Tk
//! command at comptime: the field `text` gives `-text`, an enum gives its
//! tag, a `Callback` gives the name of a Tcl command that calls it, and a
//! null field gives no word. Each call on a destroyed widget gives
//! `error.Destroyed`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const a11y = @import("../a11y.zig");
const types = @import("types.zig");
const Ui = @import("Ui.zig");
const Value = ztcl.Value;
const Error = types.Error;

const Widget = @This();

ui: *Ui,
path: []const u8,

/// The widget of `x`: a `Widget`, or a typed handle with the field
/// `widget`.
pub fn of(x: anytype) Widget {
    return if (@TypeOf(x) == Widget) x else x.widget;
}

pub fn exists(w: Widget) bool {
    const r = w.ui.it.callWords(&.{ .{ .str = "winfo" }, .{ .str = "exists" }, .{ .str = w.path } }) catch return false;
    return std.mem.eql(u8, w.ui.it.str(r) catch "0", "1");
}

/// Runs the widget command with `words` after the path, such as
/// `.{ .{ .str = "size" } }`, and gives its result. The text is valid
/// until the next call on the `Ui`.
pub fn op(w: Widget, words: []const Value) Error![]const u8 {
    try w.alive();
    var buf: [8]Value = undefined;
    const all: []Value = if (words.len < buf.len) buf[0 .. words.len + 1] else try w.ui.arena.allocator().alloc(Value, words.len + 1);
    all[0] = .{ .str = w.path };
    @memcpy(all[1..], words);
    const r = try w.ui.call(all);
    return w.ui.it.str(r) catch error.Refused;
}

/// Changes the fields of `opts` that are not null.
pub fn configure(w: Widget, opts: anytype) Error!void {
    try w.alive();
    try w.command(&.{ w.path, "configure" }, opts);
    try w.applyA11y(opts);
}

/// The value of an option as Tk gives it, such as `cget("text")`. Valid
/// until the next call on the `Ui`.
pub fn cget(w: Widget, option: []const u8) Error![]const u8 {
    try w.alive();
    var buf: [64]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "-{s}", .{option}) catch return error.Refused;
    const r = try w.ui.call(&.{ .{ .str = w.path }, .{ .str = "cget" }, .{ .str = name } });
    return w.ui.it.str(r) catch error.Refused;
}

/// Sets what a screen reader says about the widget.
pub fn accessible(w: Widget, a: types.A11y) Error!void {
    const node = w.ui.app.find(w.path) orelse return error.Destroyed;
    try a11y.setText(node, a.name, a.description);
}

pub fn pack(w: Widget, opts: types.Pack) Error!void {
    try w.alive();
    try w.command(&.{ "pack", w.path }, opts);
}

pub fn grid(w: Widget, opts: types.Grid) Error!void {
    try w.alive();
    try w.command(&.{ "grid", w.path }, opts);
}

/// Destroys the widget and its children.
/// Runs the action of the widget as a click would: the command of a
/// button, a checkbutton, or a radiobutton. A disabled widget does
/// nothing.
pub fn invoke(w: Widget) Error!void {
    try w.alive();
    _ = try w.ui.call(&.{ .{ .str = w.path }, .{ .str = "invoke" } });
}

pub fn destroy(w: Widget) Error!void {
    try w.alive();
    _ = try w.ui.call(&.{ .{ .str = "destroy" }, .{ .str = w.path } });
}

fn alive(w: Widget) Error!void {
    if (!w.exists()) return error.Destroyed;
}

/// Runs the command of the words `head` and the options of `opts`.
pub fn command(w: Widget, head: []const []const u8, opts: anytype) Error!void {
    var buf: [64]Value = undefined;
    var words: std.ArrayList(Value) = .initBuffer(&buf);
    for (head) |h| words.appendBounded(.{ .str = h }) catch return error.OutOfMemory;
    const info = @typeInfo(@TypeOf(opts)).@"struct";
    inline for (info.field_names) |name| {
        if (comptime std.mem.eql(u8, name, "a11y")) continue;
        const v = @field(opts, name);
        if (@typeInfo(@TypeOf(v)) != .optional or v != null) {
            const x = if (@typeInfo(@TypeOf(v)) == .optional) v.? else v;
            words.appendBounded(.{ .str = "-" ++ name }) catch return error.OutOfMemory;
            words.appendBounded(try w.word(x)) catch return error.OutOfMemory;
        }
    }
    _ = try w.ui.call(words.items);
}

pub fn applyA11y(w: Widget, opts: anytype) Error!void {
    if (@hasField(@TypeOf(opts), "a11y")) {
        if (opts.a11y.name != null or opts.a11y.description != null) try w.accessible(opts.a11y);
    }
}

fn word(w: Widget, x: anytype) Error!Value {
    const T = @TypeOf(x);
    return switch (@typeInfo(T)) {
        .int, .comptime_int => .{ .int = @intCast(x) },
        .float, .comptime_float => .{ .double = @floatCast(x) },
        .bool => .{ .int = @intFromBool(x) },
        .@"enum" => .{ .str = @tagName(x) },
        .pointer => .{ .str = x },
        .@"struct" => if (T == types.Callback(types.Press))
            try w.ui.hold(w, x)
        else if (@hasDecl(T, "is_var"))
            .{ .str = x.name }
        else
            @compileError("no Tk word for " ++ @typeName(T)),
        else => @compileError("no Tk word for " ++ @typeName(T)),
    };
}
