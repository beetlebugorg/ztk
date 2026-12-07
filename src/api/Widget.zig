//! A widget of any class: the `Ui` and the Tk path of the widget. A
//! typed handle (`Handle`) wraps one.
//!
//! A call turns the fields of an options struct into option pairs at
//! comptime: the field `text` gives `-text`, an enum gives its tag, a
//! `Callback` gives the name of a Tcl command that calls it, and a null
//! field gives no pair. `create`, `configure`, and `cget` give the pairs
//! to the option engine of the widget (src/options.zig) with no Tcl
//! command. Each call on a destroyed widget gives `error.Destroyed`.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const a11y = @import("../a11y.zig");
const options = @import("../options.zig");
const node_mod = @import("../widget.zig");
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
    const n = try w.node();
    var buf: [256]Value = undefined;
    const ps = try w.pairs(opts, &buf);
    const app = w.ui.app;
    app.enter();
    defer app.leave();
    options.apply(n, app.it, ps) catch |e| return refused(e);
    try w.applyA11y(opts);
}

/// The value of an option as Tk gives it, such as `cget("text")`. Valid
/// until the next call on the `Ui`.
pub fn cget(w: Widget, option: []const u8) Error![]const u8 {
    const n = try w.node();
    var buf: [64]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "-{s}", .{option}) catch return error.Refused;
    const it = w.ui.app.it;
    const r = options.cget(n, it, .{ .str = name }) catch |e| return refused(e);
    return it.str(r) catch error.Refused;
}

/// The widget of the path, or `error.Destroyed`.
pub fn node(w: Widget) Error!*node_mod.Widget {
    return w.ui.app.find(w.path) orelse error.Destroyed;
}

/// The error of the API for an error of the interpreter: its message
/// stays in the result for `Ui.lastError`.
pub fn refused(e: ztcl.Error) Error {
    return if (e == error.OutOfMemory) error.OutOfMemory else error.Refused;
}

/// The first field of a pad for its second field: "padx" for "padx_right".
pub fn padBase(comptime name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "padx_right")) return "padx";
    if (std.mem.eql(u8, name, "pady_bottom")) return "pady";
    return null;
}

/// The second field of a pad of `O`, for its first field.
pub fn padSecond(comptime O: type, comptime name: []const u8) ?[]const u8 {
    const s = if (std.mem.eql(u8, name, "padx")) "padx_right" else if (std.mem.eql(u8, name, "pady")) "pady_bottom" else return null;
    return if (@hasField(O, s)) s else null;
}

/// The option pairs of the fields of `opts` that are not null, in `buf`.
pub fn pairs(w: Widget, opts: anytype, buf: []Value) Error![]const Value {
    var words: std.ArrayList(Value) = .initBuffer(buf);
    const info = @typeInfo(@TypeOf(opts)).@"struct";
    inline for (info.field_names) |name| {
        if (comptime std.mem.eql(u8, name, "a11y")) continue;
        // The second value of a pad goes with the first (types.Pack).
        if (comptime padBase(name) != null) continue;
        const second = comptime padSecond(@TypeOf(opts), name);
        const two = if (second) |s| @field(opts, s) != null else false;
        if (two) {
            const right = @field(opts, second.?).?;
            words.appendBounded(.{ .str = "-" ++ name }) catch return error.OutOfMemory;
            const text = try std.fmt.allocPrint(w.ui.arena.allocator(), "{d} {d}", .{ @field(opts, name) orelse 0, right });
            words.appendBounded(.{ .str = text }) catch return error.OutOfMemory;
        }
        const v = if (two) null else @field(opts, name);
        if (@typeInfo(@TypeOf(v)) != .optional or v != null) {
            const x = if (@typeInfo(@TypeOf(v)) == .optional) v.? else v;
            words.appendBounded(.{ .str = "-" ++ comptime @import("spec.zig").tkName(name) }) catch return error.OutOfMemory;
            words.appendBounded(try w.word(x)) catch return error.OutOfMemory;
        }
    }
    return words.items;
}

/// Sets what a screen reader says about the widget.
pub fn accessible(w: Widget, a: types.A11y) Error!void {
    try a11y.setText(try w.node(), a.name, a.description);
}

/// Packs the widget in its container (`pack configure`).
pub fn pack(w: Widget, opts: types.Pack) Error!void {
    try w.alive();
    try w.command(&.{ "pack", "configure", w.path }, opts);
}

/// Takes the widget out of the packing of its container (`pack forget`).
pub fn packForget(w: Widget) Error!void {
    try w.alive();
    try w.command(&.{ "pack", "forget", w.path }, .{});
}

/// Puts the widget in the grid of its container (`grid configure`).
pub fn grid(w: Widget, opts: types.Grid) Error!void {
    try w.alive();
    try w.command(&.{ "grid", "configure", w.path }, opts);
}

/// Takes the widget out of the grid of its container (`grid forget`).
pub fn gridForget(w: Widget) Error!void {
    try w.alive();
    try w.command(&.{ "grid", "forget", w.path }, .{});
}

/// Sets the column `index` of the grid of this container (`grid
/// columnconfigure`).
pub fn gridColumnconfigure(w: Widget, index: i32, opts: types.GridLine) Error!void {
    try w.alive();
    var buf: [16]u8 = undefined;
    try w.command(&.{ "grid", "columnconfigure", w.path, std.fmt.bufPrint(&buf, "{d}", .{index}) catch unreachable }, opts);
}

/// Sets the row `index` of the grid of this container (`grid
/// rowconfigure`).
pub fn gridRowconfigure(w: Widget, index: i32, opts: types.GridLine) Error!void {
    try w.alive();
    var buf: [16]u8 = undefined;
    try w.command(&.{ "grid", "rowconfigure", w.path, std.fmt.bufPrint(&buf, "{d}", .{index}) catch unreachable }, opts);
}

/// Calls `cb` on each event of `sequence` in the widget, such as
/// "<Button-1>" or "<Key-Return>" (`bind`). It takes the place of the
/// binding of the same sequence.
pub fn bind(w: Widget, sequence: []const u8, cb: types.Callback(types.Event)) Error!void {
    try w.alive();
    _ = try w.ui.call(&.{ .{ .str = "bind" }, .{ .str = w.path }, .{ .str = sequence }, try w.word(cb) });
}

/// Sends the event of `opts.sequence` to the widget (`event generate`).
pub fn eventGenerate(w: Widget, opts: types.EventGenerate) Error!void {
    try w.alive();
    var buf: [64]Value = undefined;
    buf[0] = .{ .str = "event" };
    buf[1] = .{ .str = "generate" };
    buf[2] = .{ .str = w.path };
    buf[3] = .{ .str = opts.sequence };
    const ps = try w.pairs(OptionsOf(types.EventGenerate){
        .x = opts.x,
        .y = opts.y,
        .rootx = opts.rootx,
        .rooty = opts.rooty,
        .button = opts.button,
        .keysym = opts.keysym,
        .delta = opts.delta,
        .state = opts.state,
        .width = opts.width,
        .height = opts.height,
        .data = opts.data,
        .when = opts.when,
        .warp = opts.warp,
    }, buf[4..]);
    _ = try w.ui.call(buf[0 .. 4 + ps.len]);
}

/// The fields of `T` with no `sequence`: the pairs of `event generate`.
fn OptionsOf(comptime T: type) type {
    const std_ = std;
    const info = @typeInfo(T).@"struct";
    comptime var names: []const [:0]const u8 = &.{};
    comptime var tys: []const type = &.{};
    comptime var attrs: []const std_.builtin.Type.Struct.FieldAttributes = &.{};
    inline for (info.field_names, info.field_types, info.field_attrs) |n, FT, a| {
        if (comptime std_.mem.eql(u8, n, "sequence")) continue;
        names = names ++ .{n};
        tys = tys ++ .{FT};
        attrs = attrs ++ .{a};
    }
    return @Struct(.auto, null, names, tys, attrs);
}

/// Places the widget in its container (`place configure`).
pub fn place(w: Widget, opts: types.Place) Error!void {
    try w.alive();
    try w.command(&.{ "place", "configure", w.path }, opts);
}

/// Takes the widget out of the placing of its container (`place forget`).
pub fn placeForget(w: Widget) Error!void {
    try w.alive();
    try w.command(&.{ "place", "forget", w.path }, .{});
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
    var buf: [256]Value = undefined;
    for (head, 0..) |h, i| buf[i] = .{ .str = h };
    const ps = try w.pairs(opts, buf[head.len..]);
    _ = try w.ui.call(buf[0 .. head.len + ps.len]);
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
        .@"struct" => if (T == Widget)
            .{ .str = x.path }
        else if (comptime @import("event.zig").isCallback(T))
            try w.ui.hold(w, T.Of, x)
        else if (@hasDecl(T, "is_var"))
            .{ .str = x.name }
        else
            @compileError("no Tk word for " ++ @typeName(T)),
        else => @compileError("no Tk word for " ++ @typeName(T)),
    };
}
