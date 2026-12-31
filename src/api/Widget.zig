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
//! Copyright (c) 2026 Jeremy Collins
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
            const wd = if (comptime @import("event.zig").isCallback(@TypeOf(x))) try w.ui.holdValue(w, @TypeOf(x).Of, x) else try w.word(x);
            words.appendBounded(wd) catch return error.OutOfMemory;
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
    return w.runCore(calls.pack, opts);
}

/// Takes the widget out of the packing of its container (`pack forget`).
pub fn packForget(w: Widget) Error!void {
    try w.alive();
    try w.command(&.{ "pack", "forget", w.path }, .{});
}

/// Puts the widget in the grid of its container (`grid configure`).
pub fn grid(w: Widget, opts: types.Grid) Error!void {
    return w.runCore(calls.grid, opts);
}

/// Takes the widget out of the grid of its container (`grid forget`).
pub fn gridForget(w: Widget) Error!void {
    try w.alive();
    try w.command(&.{ "grid", "forget", w.path }, .{});
}

/// Sets the column `index` of the grid of this container (`grid
/// columnconfigure`).
pub fn gridSetColumn(w: Widget, index: i32, opts: types.GridLine) Error!void {
    try w.alive();
    var buf: [16]u8 = undefined;
    try w.command(&.{ "grid", "columnconfigure", w.path, std.fmt.bufPrint(&buf, "{d}", .{index}) catch unreachable }, opts);
}

/// The old name of `gridSetColumn`, for one release.
pub const gridColumnconfigure = gridSetColumn;

/// Sets the row `index` of the grid of this container (`grid
/// rowconfigure`).
pub fn gridSetRow(w: Widget, index: i32, opts: types.GridLine) Error!void {
    try w.alive();
    var buf: [16]u8 = undefined;
    try w.command(&.{ "grid", "rowconfigure", w.path, std.fmt.bufPrint(&buf, "{d}", .{index}) catch unreachable }, opts);
}

/// The old name of `gridSetRow`, for one release.
pub const gridRowconfigure = gridSetRow;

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
        .above = opts.above,
        .borderwidth = opts.borderwidth,
        .count = opts.count,
        .detail = opts.detail,
        .focus = opts.focus,
        .mode = opts.mode,
        .override = opts.override,
        .place = opts.place,
        .root = opts.root,
        .sendevent = opts.sendevent,
        .serial = opts.serial,
        .subwindow = opts.subwindow,
        .window = opts.window,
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

/// Runs the typed core function `C.f` of the call `C` on the widget with
/// the options `opts` of the model, with no words of Tcl (adapt.zig).
fn runCore(w: Widget, comptime C: type, opts: C.Options) Error!void {
    try w.alive();
    const adapt = @import("adapt.zig");
    const o = adapt.zigOptions(adapt.OptionsOf(C.f), opts, w.ui.app) catch |e| return switch (e) {
        error.Destroyed => error.Destroyed,
        error.BadArgument => error.Refused,
    };
    const n = try w.node();
    const it = w.ui.app.it;
    // One compute unit for the call, as the command of Tcl.
    if (it.compute_limit == 0) it.limitOut() catch return error.Refused;
    it.compute_limit -= 1;
    C.f(n, o) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Refused,
    };
}

/// Runs the call `C` of api/calls.zig on the widget (or on the app,
/// for a call with `target = .ui`), with `args`: a value of `C.Options`,
/// or `.{}`. It gives the value of the call.
pub fn run(w: Widget, comptime C: type, args: anytype) Error!C.Result {
    try w.alive();
    // A call with a typed core function and no options runs it, with no
    // words of Tcl (adapt.zig).
    if (comptime @TypeOf(C.f) != @TypeOf(null) and C.target == .widget and (C.Options == void or C.positional == @typeInfo(C.Options).@"struct".field_names.len)) {
        const n = try w.node();
        const it = w.ui.app.it;
        if (it.compute_limit == 0) it.limitOut() catch return error.Refused;
        it.compute_limit -= 1;
        var fa: std.meta.ArgsTuple(@TypeOf(C.f)) = undefined;
        fa[0] = n;
        if (C.Options != void) inline for (@typeInfo(C.Options).@"struct".field_names, 1..) |f, i| {
            fa[i] = @field(args, f);
        };
        const r = @call(.auto, C.f, fa) catch |e| return switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.Refused,
        };
        return if (C.Result == []const u8) try w.ui.arena.allocator().dupe(u8, r) else r;
    }
    var buf: [64]Value = undefined;
    var n: usize = 0;
    comptime var has_w = C.target == .ui;
    // A word `$1` of the head is the first positional field.
    comptime var skip = 0;
    inline for (C.head) |hw| {
        if (comptime std.mem.eql(u8, hw, "$w")) {
            has_w = true;
            buf[n] = .{ .str = w.path };
        } else if (comptime std.mem.eql(u8, hw, "$1")) {
            skip = 1;
            buf[n] = try w.word(@field(args, @typeInfo(C.Options).@"struct".field_names[0]));
        } else buf[n] = .{ .str = hw };
        n += 1;
    }
    if (!has_w) {
        buf[n] = .{ .str = w.path };
        n += 1;
    }
    if (C.Options != void) {
        const info = @typeInfo(C.Options).@"struct";
        inline for (info.field_names[skip..C.positional]) |f| {
            buf[n] = if (comptime C.once and @import("event.zig").isCallback(@TypeOf(@field(args, f))))
                try w.ui.holdValueOnce(w, @field(args, f))
            else
                try w.word(@field(args, f));
            n += 1;
        }
        // The other fields are option pairs.
        var rest: Rest(C.Options, C.positional) = .{};
        inline for (info.field_names[C.positional..]) |f| {
            if (comptime isFlag(C, f)) {
                if (@field(args, f) orelse false) {
                    buf[n] = .{ .str = "-" ++ f };
                    n += 1;
                }
            } else @field(rest, f) = @field(args, f);
        }
        n += (try w.pairs(rest, buf[n..])).len;
    }
    const r = try w.ui.call(buf[0..n]);
    if (C.Result == void) return;
    const text = w.ui.it.str(r) catch return error.Refused;
    return switch (C.Result) {
        []const u8 => try w.ui.arena.allocator().dupe(u8, text),
        // Tk 9.1 gives "" for no index, where Tk 8.6 gives -1
        // (`ttk::combobox current`).
        i64 => if (text.len == 0) -1 else std.fmt.parseInt(i64, text, 10) catch error.Refused,
        f64 => std.fmt.parseFloat(f64, text) catch error.Refused,
        bool => options.parseBool(text) orelse error.Refused,
        else => @compileError("no result " ++ @typeName(C.Result)),
    };
}

/// True for an option of the call `C` that is one word with no value.
fn isFlag(comptime C: type, comptime f: []const u8) bool {
    for (C.flags) |x| if (std.mem.eql(u8, x, f)) return true;
    return false;
}

/// The fields of `O` after the first `n`.
fn Rest(comptime O: type, comptime n: usize) type {
    const info = @typeInfo(O).@"struct";
    return @Struct(.auto, null, info.field_names[n..], info.field_types[n..], info.field_attrs[n..]);
}

/// Binds the keys of the table of shortcuts on the window (`ztk::shortcut bind`).
pub fn shortcutBind(w: Widget) Error!void {
    return w.run(calls.shortcut_bind, .{});
}

/// Shows text in a tip when the pointer rests on the widget (`ztk::tooltip`).
pub fn tooltip(w: Widget, text: []const u8) Error!void {
    return w.run(calls.tooltip, types.TextArg{ .text = text });
}

/// Shows the menu at x and y on the screen (`tk_popup`).
pub fn popup(w: Widget, x: i32, y: i32) Error!void {
    return w.run(calls.popup, types.Popup{ .x = x, .y = y });
}

const calls = @import("calls.zig");

/// Gives the keyboard focus to the widget (`focus`).
pub fn focus(w: Widget) Error!void {
    return w.run(calls.focus, .{});
}
/// Gives the keyboard focus to the widget and its window (`focus -force`).
pub fn focusForce(w: Widget) Error!void {
    return w.run(calls.focus_force, .{});
}
/// Sends the events of the app only to the widget (`grab set`).
pub fn grabSet(w: Widget) Error!void {
    return w.run(calls.grab_set, .{});
}
/// Ends the grab of the widget (`grab release`).
pub fn grabRelease(w: Widget) Error!void {
    return w.run(calls.grab_release, .{});
}
/// Puts the widget above its siblings (`raise`).
pub fn raise(w: Widget) Error!void {
    return w.run(calls.raise, .{});
}
/// Puts the widget below its siblings (`lower`).
pub fn lower(w: Widget) Error!void {
    return w.run(calls.lower, .{});
}
/// Rings the bell (`bell`).
pub fn bell(w: Widget) Error!void {
    return w.run(calls.bell, .{});
}
/// Empties the clipboard (`clipboard clear`).
pub fn clipboardClear(w: Widget) Error!void {
    return w.run(calls.clipboard_clear, .{});
}
/// Adds text to the clipboard (`clipboard append`).
pub fn clipboardAppend(w: Widget, text: []const u8) Error!void {
    return w.run(calls.clipboard_append, types.TextArg{ .text = text });
}
/// The text of the clipboard (`clipboard get`).
pub fn clipboardGet(w: Widget) Error![]const u8 {
    return w.run(calls.clipboard_get, .{});
}
/// Sets the title of the window of a toplevel (`wm title`).
pub fn wmSetTitle(w: Widget, title: []const u8) Error!void {
    return w.run(calls.wm_set_title, types.Title{ .title = title });
}

/// The title of the window of a toplevel (`wm title`).
pub fn wmGetTitle(w: Widget) Error![]const u8 {
    return w.run(calls.wm_get_title, .{});
}

/// The old name of `wmSetTitle`, for one release.
pub const wmTitle = wmSetTitle;
/// Sets the size and the place of the window (`wm geometry`).
pub fn wmSetGeometry(w: Widget, geometry: []const u8) Error!void {
    return w.run(calls.wm_set_geometry, types.Geometry{ .geometry = geometry });
}

/// The old name of `wmSetGeometry`, for one release.
pub const wmGeometry = wmSetGeometry;
/// The state of the window (`wm state`).
pub fn wmGetState(w: Widget) Error![]const u8 {
    return w.run(calls.wm_get_state, .{});
}

/// The old name of `wmGetState`, for one release.
pub const wmState = wmGetState;
/// Hides the window (`wm withdraw`).
pub fn wmWithdraw(w: Widget) Error!void {
    return w.run(calls.wm_withdraw, .{});
}
/// Shows the window (`wm deiconify`).
pub fn wmDeiconify(w: Widget) Error!void {
    return w.run(calls.wm_deiconify, .{});
}
/// Makes the window an icon (`wm iconify`).
pub fn wmIconify(w: Widget) Error!void {
    return w.run(calls.wm_iconify, .{});
}
/// The frame in the title bar of the toplevel, for widgets in the bar, as
/// the unified toolbar of macOS (`ztk::titlebar`).
pub fn titlebar(w: Widget) Error!Widget {
    const p = try w.run(calls.titlebar, .{});
    return .{ .ui = w.ui, .path = try w.ui.arena.allocator().dupe(u8, p) };
}
/// Moves the pointer to x y of the toplevel (`ztk::inject motion`).
pub fn injectMotion(w: Widget, a: types.PointerArgs) Error!void {
    return w.run(calls.inject_motion, a);
}
/// Presses a mouse button (`ztk::inject press`).
pub fn injectPress(w: Widget, a: types.ButtonArgs) Error!void {
    return w.run(calls.inject_press, a);
}
/// Releases a mouse button (`ztk::inject release`).
pub fn injectRelease(w: Widget, a: types.ButtonArgs) Error!void {
    return w.run(calls.inject_release, a);
}
/// Turns the wheel (`ztk::inject wheel`).
pub fn injectWheel(w: Widget, a: types.WheelArgs) Error!void {
    return w.run(calls.inject_wheel, a);
}
/// Presses and releases a key (`ztk::inject key`).
pub fn injectKey(w: Widget, a: types.KeyArgs) Error!void {
    return w.run(calls.inject_key, a);
}
/// Types text (`ztk::inject text`).
pub fn injectText(w: Widget, a: types.TypedText) Error!void {
    return w.run(calls.inject_text, a);
}
/// Opens a URL in the app (`ztk::inject url`).
pub fn injectUrl(w: Widget, url: []const u8) Error!void {
    return w.run(calls.inject_url, types.UrlArg{ .url = url });
}
/// Opens a file in the app (`ztk::inject file`).
pub fn injectFile(w: Widget, file: []const u8) Error!void {
    return w.run(calls.inject_file, types.FileArg{ .file = file });
}
/// Sets the answer of the next modal dialog, on the headless backend
/// (`ztk::inject dialog`).
pub fn injectDialog(w: Widget, answer: []const u8) Error!void {
    return w.run(calls.inject_dialog, types.AnswerArg{ .answer = answer });
}
/// Makes the next modal dialog give the answer of its cancel, on the
/// headless backend (`ztk::inject dialog`).
pub fn injectDialogCancel(w: Widget) Error!void {
    return w.run(calls.inject_dialog_cancel, .{});
}
/// Moves an option of the widget to a value over a time, and gives the
/// id of the animation (`ztk::animate`).
pub fn animate(w: Widget, a: types.AnimateArgs) Error![]const u8 {
    return w.run(calls.animate, a);
}
/// Makes the widget a flex container (`flex container`).
pub fn flexContainer(w: Widget, o: types.FlexBox) Error!void {
    return w.run(calls.flex_container, o);
}
/// Puts the widget in the flex container of its parent (`flex configure`).
pub fn flexItem(w: Widget, o: types.FlexItem) Error!void {
    return w.run(calls.flex_item, o);
}
/// Takes the widget out of its flex container (`flex forget`).
pub fn flexForget(w: Widget) Error!void {
    return w.run(calls.flex_forget, .{});
}
/// Starts a drag out of the window (`ztk::dnd drag`).
pub fn dndDrag(w: Widget, o: types.DragArgs) Error!void {
    return w.run(calls.dnd_drag, o);
}
/// The source of each option, as a list of dicts (`ztk::debug why`).
pub fn debugWhy(w: Widget) Error![]const u8 {
    return w.run(calls.debug_why, .{});
}
/// The source of an option, as a dict (`ztk::debug why`).
pub fn debugWhyOption(w: Widget, option: []const u8) Error![]const u8 {
    return w.run(calls.debug_why_option, types.OptionName{ .option = option });
}
/// Why the widget has its options and its place (`ztk::debug explain`).
pub fn debugExplain(w: Widget) Error![]const u8 {
    return w.run(calls.debug_explain, .{});
}
/// Why the widget has the value of an option (`ztk::debug explain`).
pub fn debugExplainOption(w: Widget, option: []const u8) Error![]const u8 {
    return w.run(calls.debug_explain_option, types.OptionName{ .option = option });
}
/// What a screen reader gets for the widget and all below it, as a list
/// of dicts (`ztk::debug access`).
pub fn debugAccess(w: Widget) Error![]const u8 {
    return w.run(calls.debug_access, .{});
}
/// The size and the place of the widget and why (`ztk::debug geometry`).
pub fn debugGeometry(w: Widget) Error![]const u8 {
    return w.run(calls.debug_geometry, .{});
}
/// The rules of the style of the widget (`ztk::debug style`).
pub fn debugStyle(w: Widget) Error![]const u8 {
    return w.run(calls.debug_style, .{});
}
/// The widget and the widgets under it, as lines (`ztk::debug tree`).
pub fn debugTree(w: Widget) Error![]const u8 {
    return w.run(calls.debug_tree, .{});
}
/// Clicks in the middle of the widget (`ztk::debug click`).
pub fn debugClick(w: Widget) Error!void {
    return w.run(calls.debug_click, .{});
}
/// Fits the game into the toplevel (`ztk::game view`).
pub fn gameView(w: Widget, o: types.GameView) Error!void {
    return w.run(calls.game_view, o);
}
/// Draws the backdrop of the scene (`ztk::scene backdrop`).
pub fn sceneBackdrop(w: Widget, script: []const u8) Error!void {
    return w.run(calls.scene_backdrop, types.Script{ .script = script });
}
/// Fills a rectangle of the backdrop (`ztk::scene paint`).
pub fn scenePaint(w: Widget, a: types.PaintArgs) Error!void {
    return w.run(calls.scene_paint, a);
}
/// Runs a script at each frame, and gives its id (`ztk::scene animate`).
pub fn sceneAnimate(w: Widget, a: types.SceneAnimate) Error![]const u8 {
    return w.run(calls.scene_animate, a);
}
/// The counts of the scene, as a dict (`ztk::scene info`).
pub fn sceneInfo(w: Widget) Error![]const u8 {
    return w.run(calls.scene_info, .{});
}
/// The PNG of the widget in the last frame of its toplevel, as base64
/// (`ztk::snapshot`).
pub fn snapshot(w: Widget) Error![]const u8 {
    return w.run(calls.snapshot, .{});
}
/// The file of the widget in the last frame of its toplevel, as base64
/// (`ztk::snapshot -format`).
pub fn snapshotAs(w: Widget, format: types.SnapshotFormat) Error![]const u8 {
    return w.run(calls.snapshot_as, .{ .format = format });
}
/// The widget and each widget under it, as a Tcl list (`ztk::tree`).
pub fn tree(w: Widget) Error![]const u8 {
    return w.run(calls.tree, .{});
}

/// The old name of `tree`, for one release.
pub const widgetTree = tree;
/// The binding tags of the widget, as a Tcl list (`bindtags`).
pub fn bindtagsGet(w: Widget) Error![]const u8 {
    return w.run(calls.bindtags_get, .{});
}
/// Sets the binding tags of the widget (`bindtags`).
pub fn bindtagsSet(w: Widget, tags: []const u8) Error!void {
    return w.run(calls.bindtags_set, types.Tags{ .tags = tags });
}
/// The value of the option database for the widget (`option get`).
pub fn optionGet(w: Widget, name: []const u8, class: []const u8) Error![]const u8 {
    return w.run(calls.option_get, types.OptionQuery{ .name = name, .class = class });
}
/// The data of a selection of the display (`selection get`).
pub fn selectionGet(w: Widget, opts: types.SelectionGet) Error![]const u8 {
    return w.run(calls.selection_get, opts);
}
/// Clears a selection of the display (`selection clear`).
pub fn selectionClear(w: Widget, opts: types.SelectionName) Error!void {
    return w.run(calls.selection_clear, opts);
}
/// Runs the events until the widget is destroyed (`tkwait window`).
pub fn tkwaitWindow(w: Widget) Error!void {
    return w.run(calls.tkwait_window, .{});
}
/// Runs the events until the visibility of the widget changes
/// (`tkwait visibility`).
pub fn tkwaitVisibility(w: Widget) Error!void {
    return w.run(calls.tkwait_visibility, .{});
}
/// The width of the widget on the screen (`winfo width`).
pub fn winfoWidth(w: Widget) Error!i64 {
    return w.run(calls.winfo_width, .{});
}
/// The height of the widget on the screen (`winfo height`).
pub fn winfoHeight(w: Widget) Error!i64 {
    return w.run(calls.winfo_height, .{});
}
/// The x of the widget in its parent (`winfo x`).
pub fn winfoX(w: Widget) Error!i64 {
    return w.run(calls.winfo_x, .{});
}
/// The y of the widget in its parent (`winfo y`).
pub fn winfoY(w: Widget) Error!i64 {
    return w.run(calls.winfo_y, .{});
}
/// The x of the widget on the screen (`winfo rootx`).
pub fn winfoRootx(w: Widget) Error!i64 {
    return w.run(calls.winfo_rootx, .{});
}
/// The y of the widget on the screen (`winfo rooty`).
pub fn winfoRooty(w: Widget) Error!i64 {
    return w.run(calls.winfo_rooty, .{});
}
/// The width that the widget asks for (`winfo reqwidth`).
pub fn winfoReqwidth(w: Widget) Error!i64 {
    return w.run(calls.winfo_reqwidth, .{});
}
/// The height that the widget asks for (`winfo reqheight`).
pub fn winfoReqheight(w: Widget) Error!i64 {
    return w.run(calls.winfo_reqheight, .{});
}
/// True when the widget is on the screen (`winfo ismapped`).
pub fn winfoIsmapped(w: Widget) Error!bool {
    return w.run(calls.winfo_ismapped, .{});
}
/// True when the widget and its parents are on the screen (`winfo viewable`).
pub fn winfoViewable(w: Widget) Error!bool {
    return w.run(calls.winfo_viewable, .{});
}
/// The class of the widget (`winfo class`).
pub fn winfoClass(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_class, .{});
}
/// The geometry manager of the widget (`winfo manager`).
pub fn winfoManager(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_manager, .{});
}

/// The style classes of the widget, as a Tcl list (`ztk::class`).
pub fn classNames(w: Widget) Error![]const u8 {
    return w.run(calls.class_names, .{});
}

/// The old name of `classNames`, for one release.
pub const classes = classNames;
/// The value that the style of the widget gives a CSS property, such as
/// "background-color", or a variable, such as "--accent" (`ztk::style get`).
pub fn styleGet(w: Widget, property: []const u8) Error![]const u8 {
    return w.run(calls.style_get, types.Property{ .property = property });
}
/// The color scheme that the window of the widget shows: "light" or
/// "dark" (`ztk::style scheme`).
pub fn styleGetWindowScheme(w: Widget) Error![]const u8 {
    return w.run(calls.style_get_window_scheme, .{});
}
/// Gives a window a color scheme of its own: "light", "dark", or
/// "inherit", which follows its parent window or the app again
/// (`ztk::style scheme`).
pub fn styleSetWindowScheme(w: Widget, name: []const u8) Error!void {
    return w.run(calls.style_set_window_scheme, types.Name{ .name = name });
}
/// Adds the style class `name`, so the selector `.name` matches the
/// widget (`ztk::class add`).
pub fn classAdd(w: Widget, name: []const u8) Error!void {
    return w.run(calls.class_add, types.Name{ .name = name });
}
/// Removes the style class `name` (`ztk::class remove`).
pub fn classRemove(w: Widget, name: []const u8) Error!void {
    return w.run(calls.class_remove, types.Name{ .name = name });
}
/// Removes each style class of the widget (`ztk::class set`).
pub fn classClear(w: Widget) Error!void {
    return w.run(calls.class_clear, .{});
}

/// Places the widget in its container (`place configure`).
pub fn place(w: Widget, opts: types.Place) Error!void {
    return w.runCore(calls.place, opts);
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
            try w.ui.holdValue(w, T.Of, x)
        else if (@hasDecl(T, "is_var"))
            .{ .str = x.name }
        else
            @compileError("no Tk word for " ++ @typeName(T)),
        else => @compileError("no Tk word for " ++ @typeName(T)),
    };
}

// ---- The methods of the widgets (src/api/calls.zig) ----

/// The text of an entry, a combobox, or a spinbox (get).
pub fn entryGet(w: Widget) Error![]const u8 {
    return w.run(calls.entry_get, {});
}

/// Inserts text at an index of an entry, such as end or insert (insert).
pub fn entryInsert(w: Widget, index: []const u8, text: []const u8) Error!void {
    return w.run(calls.entry_insert, types.InsertText{ .index = index, .text = text });
}

/// Deletes the characters of an entry from first up to last, last not included, such as 0 and end (delete).
pub fn entryDelete(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.entry_delete, types.Range{ .first = first, .last = last });
}

/// Puts the insertion cursor of an entry before the character at the index (icursor).
pub fn entrySetCursor(w: Widget, index: []const u8) Error!void {
    return w.run(calls.entry_set_cursor, types.IndexArg{ .index = index });
}

/// The old name of `entrySetCursor`, for one release.
pub const entryIcursor = entrySetCursor;

/// Selects the characters of an entry from first up to last (selection range).
pub fn entrySelect(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.entry_select, types.Range{ .first = first, .last = last });
}

/// Clears the selection of an entry (selection clear).
pub fn entryClearSelection(w: Widget) Error!void {
    return w.run(calls.entry_clear_selection, {});
}

/// The old name of `entryClearSelection`, for one release.
pub const entrySelectClear = entryClearSelection;

/// Makes an item of a canvas, such as a rectangle at the coordinates 10 10 80 40, and gives its id (create).
pub fn canvasCreateItem(w: Widget, o: types.CanvasItem) Error![]const u8 {
    return w.run(calls.canvas_create_item, o);
}

/// Sets the coordinates of an item of a canvas, as a Tcl list (coords).
pub fn canvasCoords(w: Widget, item: []const u8, coords: []const u8) Error!void {
    return w.run(calls.canvas_coords, types.ItemCoords{ .item = item, .coords = coords });
}

/// Sets an option of an item of a canvas, such as -fill and red (itemconfigure).
pub fn canvasSetItem(w: Widget, item: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.canvas_set_item, types.ItemOption{ .item = item, .option = option, .value = value });
}

/// The old name of `canvasSetItem`, for one release.
pub const canvasItemconfigure = canvasSetItem;

/// The value of an option of an item of a canvas, such as -fill (itemcget).
pub fn canvasGetItem(w: Widget, item: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.canvas_get_item, types.ItemLookup{ .item = item, .option = option });
}

/// The old name of `canvasGetItem`, for one release.
pub const canvasItemcget = canvasGetItem;

/// Moves the items of an id or a tag of a canvas by dx and dy (move).
pub fn canvasMove(w: Widget, item: []const u8, dx: i32, dy: i32) Error!void {
    return w.run(calls.canvas_move, types.ItemMove{ .item = item, .dx = dx, .dy = dy });
}

/// Deletes the items of an id or a tag of a canvas, or each item with all (delete).
pub fn canvasDelete(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_delete, types.Item{ .item = item });
}

/// Puts the items of an id or a tag above the others (raise).
pub fn canvasRaise(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_raise, types.Item{ .item = item });
}
/// Turns on the selection mode of a canvas (`ztk::canvas select`): a
/// click selects an item, a drag of the marquee selects items, and the
/// handles move and scale them.
pub fn canvasEditorSelect(w: Widget, opts: types.CanvasSelect) Error!void {
    return w.run(calls.canvas_editor_select, opts);
}
/// Turns off the selection mode of a canvas (`ztk::canvas select off`).
pub fn canvasEditorOff(w: Widget) Error!void {
    return w.run(calls.canvas_editor_off, .{});
}
/// The IDs of the selected items of a canvas, as a Tcl list
/// (`ztk::canvas selection`).
pub fn canvasEditorSelection(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_editor_selection, .{});
}
/// Makes the items of a list of IDs or tags the selection of a canvas;
/// an empty list clears it (`ztk::canvas selection set`).
pub fn canvasEditorSelectionSet(w: Widget, ids: []const u8) Error!void {
    return w.run(calls.canvas_editor_selection_set, types.Ids{ .ids = ids });
}

/// Makes an item of a type for each stride numbers of the coordinates,
/// each with the same options, and gives the ids of the first and the last
/// item (`bulk create`).
pub fn canvasBulkCreate(w: Widget, opts: types.CanvasBulkCreate) Error![]const u8 {
    return w.run(calls.canvas_bulk_create, opts);
}
/// Gives item K of a list of ids the value K of each list of options
/// (`bulk configure`).
pub fn canvasBulkSet(w: Widget, opts: types.CanvasBulkConfigure) Error!void {
    return w.run(calls.canvas_bulk_set, opts);
}
/// The items of a canvas as an SVG document of vectors (`svg`).
pub fn canvasSvg(w: Widget, region: types.CanvasRegion) Error![]const u8 {
    return w.run(calls.canvas_svg, region);
}
/// Reads an SVG document into items of a canvas (`svg import`).
pub fn canvasSvgImport(w: Widget, opts: types.CanvasSvgImport) Error![]const u8 {
    return w.run(calls.canvas_svg_import, opts);
}
/// The bytes of a PDF file of one page with the items of a canvas (`pdf`).
pub fn canvasPdf(w: Widget, region: types.CanvasRegion) Error![]const u8 {
    return w.run(calls.canvas_pdf, region);
}
/// Starts or stops the record of the changes of the items of a canvas
/// in steps (`history on`, `history off`).
pub fn canvasSetHistory(w: Widget, opts: types.CanvasHistory) Error!void {
    return w.run(calls.canvas_set_history, opts);
}
/// True when a canvas records its history (`history`).
pub fn canvasGetHistory(w: Widget) Error!bool {
    return w.run(calls.canvas_get_history, .{});
}
/// Removes each step of the history of a canvas (`history clear`).
pub fn canvasHistoryClear(w: Widget) Error!void {
    return w.run(calls.canvas_history_clear, .{});
}
/// Ends the current step of the history with a label (`history mark`).
pub fn canvasHistoryMark(w: Widget, label: []const u8) Error!void {
    return w.run(calls.canvas_history_mark, types.Label{ .label = label });
}
/// Undoes the last step of the history; false when there is none
/// (`history undo`).
pub fn canvasHistoryUndo(w: Widget) Error!bool {
    return w.run(calls.canvas_history_undo, .{});
}
/// Does again the last step that undo undid (`history redo`).
pub fn canvasHistoryRedo(w: Widget) Error!bool {
    return w.run(calls.canvas_history_redo, .{});
}
/// The steps of the history of a canvas, as a Tcl list (`history steps`).
pub fn canvasHistorySteps(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_history_steps, .{});
}
/// The changes of a step of the history, as a Tcl list (`history get`).
pub fn canvasHistoryGet(w: Widget, step: i32) Error![]const u8 {
    return w.run(calls.canvas_history_get, types.Step{ .step = step });
}
/// Starts or stops the record of the changes of the items, which sends
/// `<<CanvasChanged>>` (`changes on`, `changes off`).
pub fn canvasSetChanges(w: Widget, on: bool) Error!void {
    return w.run(calls.canvas_set_changes, types.Flag{ .flag = on });
}
/// True when a canvas records its changes (`changes`).
pub fn canvasGetChanges(w: Widget) Error!bool {
    return w.run(calls.canvas_get_changes, .{});
}
/// The records of the changes since the last get (`changes get`).
pub fn canvasChangesGet(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_changes_get, .{});
}
/// Moves items into a group, at the top or next to an item of the group (`group add`).
pub fn canvasGroupAdd(w: Widget, opts: types.CanvasGroupAdd) Error!void {
    return w.run(calls.canvas_group_add, opts);
}
/// Moves items out of their group, just above it (`group remove`).
pub fn canvasGroupRemove(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_group_remove, types.Item{ .item = item });
}
/// Deletes a group and keeps its items (`group ungroup`).
pub fn canvasGroupUngroup(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_group_ungroup, types.Item{ .item = item });
}
/// The ids of the items directly in a group, as a Tcl list (`group children`).
pub fn canvasGroupChildren(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_group_children, types.Item{ .item = item });
}
/// The ids of the items at each level under a group, as a Tcl list (`group descendants`).
pub fn canvasGroupDescendants(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_group_descendants, types.Item{ .item = item });
}
/// The id of the group of an item, or an empty string (`group parent`).
pub fn canvasGroupParent(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_group_parent, types.Item{ .item = item });
}
/// The id of the top item at a point, by its true shape (`pick`).
pub fn canvasPick(w: Widget, opts: types.CanvasPick) Error![]const u8 {
    return w.run(calls.canvas_pick, opts);
}
/// The best snap of a point to the items near it, as a dict (`snap`).
pub fn canvasSnap(w: Widget, opts: types.CanvasSnap) Error![]const u8 {
    return w.run(calls.canvas_snap, opts);
}
/// Makes a named artboard of a canvas (`artboard create`).
pub fn canvasArtboardCreate(w: Widget, opts: types.CanvasArtboard) Error!void {
    return w.run(calls.canvas_artboard_create, opts);
}
/// Changes the given options of an artboard (`artboard configure`).
pub fn canvasSetArtboard(w: Widget, opts: types.CanvasArtboard) Error!void {
    return w.run(calls.canvas_set_artboard, opts);
}
/// Makes a guide of a canvas and gives its name (`guide create`).
pub fn canvasGuideCreate(w: Widget, opts: types.CanvasGuide) Error![]const u8 {
    return w.run(calls.canvas_guide_create, opts);
}
/// Moves a guide of a canvas (`guide configure`).
pub fn canvasSetGuide(w: Widget, opts: types.CanvasSetGuide) Error!void {
    return w.run(calls.canvas_set_guide, opts);
}
/// Deletes a guide of a canvas (`guide delete`).
pub fn canvasGuideDelete(w: Widget, name: []const u8) Error!void {
    return w.run(calls.canvas_guide_delete, .{ .name = name });
}
/// The names of the guides of a canvas, as a Tcl list (`guide names`).
pub fn canvasGuideNames(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_guide_names, .{});
}
/// Names the layer with `-space screen` that the guides of a canvas draw
/// in, or none for an empty name (`guide layer`).
pub fn canvasSetGuideLayer(w: Widget, name: []const u8) Error!void {
    return w.run(calls.canvas_set_guide_layer, .{ .name = name });
}
/// Deletes an artboard of a canvas (`artboard delete`).
pub fn canvasArtboardDelete(w: Widget, name: []const u8) Error!void {
    return w.run(calls.canvas_artboard_delete, .{ .name = name });
}
/// The names of the artboards of a canvas, as a Tcl list (`artboard names`).
pub fn canvasArtboardNames(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_artboard_names, .{});
}

/// Calls a function of the page of a web view, such as "app.update", and
/// gives its result to the command (`call`).
pub fn webviewCall(w: Widget, opts: types.WebviewCall) Error!void {
    return w.run(calls.webview_call, opts);
}
/// Sets the command that `ztk.call` of the page runs for a name (`bind`).
pub fn webviewBind(w: Widget, opts: types.WebviewBind) Error!void {
    return w.run(calls.webview_bind, opts);
}
/// Sets the command that `ztk.emit` of the page runs for an event (`on`).
pub fn webviewOn(w: Widget, opts: types.WebviewOn) Error!void {
    return w.run(calls.webview_on, opts);
}
/// The name and the version of the web view, or "none" (`engine`).
pub fn webviewEngine(w: Widget) Error![]const u8 {
    return w.run(calls.webview_engine, .{});
}

/// Makes an item of a treeview under parent (empty for the top) at index, such as end, and gives its id (insert).
pub fn treeviewInsert(w: Widget, o: types.TreeItem) Error![]const u8 {
    return w.run(calls.treeview_insert, o);
}

/// Deletes an item of a treeview and its children (delete).
pub fn treeviewDelete(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_delete, types.Item{ .item = item });
}

/// The children of an item of a treeview (empty for the top), as a Tcl list (children).
pub fn treeviewChildren(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_children, types.Item{ .item = item });
}

/// Sets the value of a column of an item of a treeview (set).
pub fn treeviewSetCell(w: Widget, item: []const u8, column: []const u8, value: []const u8) Error!void {
    return w.run(calls.treeview_set_cell, types.TreeCell{ .item = item, .column = column, .value = value });
}

/// The selected items of a treeview, as a Tcl list (selection).
pub fn treeviewGetSelection(w: Widget) Error![]const u8 {
    return w.run(calls.treeview_get_selection, {});
}

/// The old name of `treeviewGetSelection`, for one release.
pub const treeviewSelection = treeviewGetSelection;

/// Selects the items of a treeview, a Tcl list (selection set).
pub fn treeviewSetSelection(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_set_selection, types.Item{ .item = item });
}

/// The old name of `treeviewSetSelection`, for one release.
pub const treeviewSelect = treeviewSetSelection;

/// Opens the parents of an item of a treeview and scrolls to it (see).
pub fn treeviewSee(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_see, types.Item{ .item = item });
}

/// The index of the value of a combobox in its values, or -1 (current).
pub fn comboboxGetCurrent(w: Widget) Error!i64 {
    return w.run(calls.combobox_get_current, {});
}

/// The old name of `comboboxGetCurrent`, for one release.
pub const comboboxCurrent = comboboxGetCurrent;

/// Sets the value of a combobox to the value at an index of its values (current).
pub fn comboboxSetCurrent(w: Widget, index: []const u8) Error!void {
    return w.run(calls.combobox_set_current, types.IndexArg{ .index = index });
}

/// Starts the motion of a progressbar, one step each interval milliseconds (start).
pub fn progressbarStart(w: Widget, interval: i32) Error!void {
    return w.run(calls.progressbar_start, types.Interval{ .interval = interval });
}

/// Stops the motion of a progressbar (stop).
pub fn progressbarStop(w: Widget) Error!void {
    return w.run(calls.progressbar_stop, {});
}

/// Adds amount to the value of a progressbar (step).
pub fn progressbarStep(w: Widget, amount: f64) Error!void {
    return w.run(calls.progressbar_step, types.Amount{ .amount = amount });
}

/// Adds a child widget as a pane of a panedwindow, with the options of
/// the pane (add).
pub fn panedwindowAdd(w: Widget, pane: types.PaneAdd) Error!void {
    return w.run(calls.panedwindow_add, pane);
}

/// The old name of `panedwindowAdd`, for one release.
pub const paneAdd = panedwindowAdd;

/// Changes the state flags of a ttk widget, such as disabled or !pressed, and gives the old flags (state).
pub fn widgetSetState(w: Widget, statespec: []const u8) Error![]const u8 {
    return w.run(calls.widget_set_state, types.StateSpec{ .statespec = statespec });
}

/// The old name of `widgetSetState`, for one release.
pub const ttkState = widgetSetState;

/// The state flags of a ttk widget that are on (state).
pub fn widgetGetState(w: Widget) Error![]const u8 {
    return w.run(calls.widget_get_state, .{});
}

/// The old name of `widgetGetState`, for one release.
pub const ttkStates = widgetGetState;

/// True when the state of a ttk widget matches the state spec (instate).
pub fn widgetInstate(w: Widget, statespec: []const u8) Error!bool {
    return w.run(calls.widget_instate, types.StateSpec{ .statespec = statespec });
}

/// The old name of `widgetInstate`, for one release.
pub const ttkInstate = widgetInstate;

/// The name of the element at the point x y of the widget, or an empty text (identify).
pub fn widgetIdentify(w: Widget, x: i32, y: i32) Error![]const u8 {
    return w.run(calls.widget_identify, types.Xy{ .x = x, .y = y });
}

/// The old name of `widgetIdentify`, for one release.
pub const identify = widgetIdentify;

/// Runs the command of a button, as a click does, and gives its result (invoke).
pub fn buttonInvoke(w: Widget) Error![]const u8 {
    return w.run(calls.button_invoke, .{});
}

/// Shows the button in its active colors and its normal colors, a few times (flash).
pub fn buttonFlash(w: Widget) Error!void {
    return w.run(calls.button_flash, .{});
}

/// Selects a checkbutton or a radiobutton: it sets the variable to the on value (select).
pub fn buttonSelect(w: Widget) Error!void {
    return w.run(calls.button_select, .{});
}

/// Clears the selection of a checkbutton or a radiobutton (deselect).
pub fn buttonDeselect(w: Widget) Error!void {
    return w.run(calls.button_deselect, .{});
}

/// Selects a checkbutton when it is clear, and clears it when it is selected (toggle).
pub fn checkbuttonToggle(w: Widget) Error!void {
    return w.run(calls.checkbutton_toggle, .{});
}

/// Sets the switch state of a toggleswitch, on or off, and gives the result of its command when the state changed (switchstate).
pub fn toggleswitchSetState(w: Widget, on: bool) Error![]const u8 {
    return w.run(calls.toggleswitch_set_state, types.Flag{ .flag = on });
}

/// True when a toggleswitch is on (switchstate).
pub fn toggleswitchGetState(w: Widget) Error!bool {
    return w.run(calls.toggleswitch_get_state, .{});
}

/// Turns a toggleswitch on or off, and gives the result of its command (toggle).
pub fn toggleswitchToggle(w: Widget) Error![]const u8 {
    return w.run(calls.toggleswitch_toggle, .{});
}

/// The box of the character at the index, as a list x y width height (bbox).
pub fn entryBbox(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.entry_bbox, types.IndexArg{ .index = index });
}

/// The number of the character at the index, such as end or insert (index).
pub fn entryIndex(w: Widget, index: []const u8) Error!i64 {
    return w.run(calls.entry_index, types.IndexArg{ .index = index });
}

/// The first and the last fraction of the text that the field shows (xview).
pub fn entryXview(w: Widget) Error![]const u8 {
    return w.run(calls.entry_xview, .{});
}

/// Scrolls the text of the field so that fraction of its width is at the left of the view (xview moveto).
pub fn entryXviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.entry_xview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the text of the field by number units or pages, left when negative (xview scroll).
pub fn entryXviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.entry_xview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Runs the validation command of the field, and gives its result (validate).
pub fn entryValidate(w: Widget) Error!bool {
    return w.run(calls.entry_validate, .{});
}

/// Marks the x of the pointer for a later scan dragto (scan mark).
pub fn entryScanMark(w: Widget, x: i32) Error!void {
    return w.run(calls.entry_scan_mark, types.ScanX{ .x = x });
}

/// Scrolls the text by ten times the distance from the mark of scan mark (scan dragto).
pub fn entryScanDragto(w: Widget, x: i32) Error!void {
    return w.run(calls.entry_scan_dragto, types.ScanX{ .x = x });
}

/// Sets the text of a combobox or a spinbox (set).
pub fn entrySetText(w: Widget, text: []const u8) Error!void {
    return w.run(calls.entry_set_text, types.TextArg{ .text = text });
}

/// The old name of `entrySetText`, for one release.
pub const fieldSetText = entrySetText;

/// Runs the action of an arrow of a spinbox, buttonup or buttondown, as a click does (invoke).
pub fn spinboxInvoke(w: Widget, element: []const u8) Error!void {
    return w.run(calls.spinbox_invoke, types.Element{ .element = element });
}

/// The value of a scale (get).
pub fn scaleGet(w: Widget) Error!f64 {
    return w.run(calls.scale_get, .{});
}

/// Sets the value of a scale (set).
pub fn scaleSetValue(w: Widget, value: f64) Error!void {
    return w.run(calls.scale_set_value, types.ScaleValue{ .value = value });
}

/// The point of the slider for the value of the scale, as a list x y (coords).
pub fn scaleCoords(w: Widget) Error![]const u8 {
    return w.run(calls.scale_coords, .{});
}

/// Sets the first and the last fraction of the view that the scrollbar shows (set).
pub fn scrollbarSetView(w: Widget, first: f64, last: f64) Error!void {
    return w.run(calls.scrollbar_set_view, types.Fractions{ .first = first, .last = last });
}

/// The first and the last fraction of the view that the scrollbar shows (get).
pub fn scrollbarGet(w: Widget) Error![]const u8 {
    return w.run(calls.scrollbar_get, .{});
}

/// The change of the fraction of the scrollbar for a move of the slider by dx dy pixels (delta).
pub fn scrollbarDelta(w: Widget, dx: i32, dy: i32) Error!f64 {
    return w.run(calls.scrollbar_delta, types.Delta{ .dx = dx, .dy = dy });
}

/// The fraction of the trough at the point x y, from 0 to 1 (fraction).
pub fn scrollbarFraction(w: Widget, x: i32, y: i32) Error!f64 {
    return w.run(calls.scrollbar_fraction, types.Xy{ .x = x, .y = y });
}

/// Shows an element of a scrollbar in its active colors, such as arrow1 or slider (activate).
pub fn scrollbarActivate(w: Widget, element: []const u8) Error!void {
    return w.run(calls.scrollbar_activate, types.Element{ .element = element });
}

/// The options of a tab and their values, as a list (tab).
pub fn notebookGetTab(w: Widget, tab: []const u8) Error![]const u8 {
    return w.run(calls.notebook_get_tab, types.Tab{ .tab = tab });
}

/// The old name of `notebookGetTab`, for one release.
pub const notebookTab = notebookGetTab;

/// The child widgets of the pages, in the order of their tabs (tabs).
pub fn notebookTabs(w: Widget) Error![]const u8 {
    return w.run(calls.notebook_tabs, .{});
}

/// Puts a child widget as a pane of a ttk panedwindow at a position (insert).
pub fn ttkPanedwindowInsert(w: Widget, o: types.PaneInsert) Error!void {
    return w.run(calls.ttk_panedwindow_insert, o);
}

/// The old name of `ttkPanedwindowInsert`, for one release.
pub const paneInsert = ttkPanedwindowInsert;

/// Removes a pane from a panedwindow (forget).
pub fn panedwindowForget(w: Widget, pane: []const u8) Error!void {
    return w.run(calls.panedwindow_forget, types.Pane{ .pane = pane });
}

/// The old name of `panedwindowForget`, for one release.
pub const paneForget = panedwindowForget;

/// The options of a pane of a ttk panedwindow and their values, as a list (pane).
pub fn ttkPanedwindowGetPane(w: Widget, pane: []const u8) Error![]const u8 {
    return w.run(calls.ttk_panedwindow_get_pane, types.Pane{ .pane = pane });
}

/// The old name of `ttkPanedwindowGetPane`, for one release.
pub const paneOptions = ttkPanedwindowGetPane;

/// The child widgets of the panes, in order (panes).
pub fn panedwindowPanes(w: Widget) Error![]const u8 {
    return w.run(calls.panedwindow_panes, .{});
}

/// The old name of `panedwindowPanes`, for one release.
pub const paneList = panedwindowPanes;

/// The position of a sash of a ttk panedwindow, in pixels (sashpos).
pub fn ttkPanedwindowGetSashpos(w: Widget, index: i32) Error!i64 {
    return w.run(calls.ttk_panedwindow_get_sashpos, types.SashIndex{ .index = index });
}

/// The old name of `ttkPanedwindowGetSashpos`, for one release.
pub const paneSashpos = ttkPanedwindowGetSashpos;

/// Moves a sash of a ttk panedwindow, and gives its new position (sashpos).
pub fn ttkPanedwindowSetSashpos(w: Widget, index: i32, position: i32) Error!i64 {
    return w.run(calls.ttk_panedwindow_set_sashpos, types.SashPos{ .index = index, .position = position });
}

/// The old name of `ttkPanedwindowSetSashpos`, for one release.
pub const paneSetSashpos = ttkPanedwindowSetSashpos;

/// The options of an item and their values, as a list (item).
pub fn treeviewGetItem(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_get_item, types.Item{ .item = item });
}

/// The old name of `treeviewGetItem`, for one release.
pub const treeviewItem = treeviewGetItem;

/// Sets an option of an item, such as -text or -open (item).
pub fn treeviewSetItem(w: Widget, item: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.treeview_set_item, types.ItemOption{ .item = item, .option = option, .value = value });
}

/// The parent of an item, or an empty text for the top (parent).
pub fn treeviewParent(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_parent, types.Item{ .item = item });
}

/// The next sibling of an item, or an empty text (next).
pub fn treeviewNext(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_next, types.Item{ .item = item });
}

/// The previous sibling of an item, or an empty text (prev).
pub fn treeviewPrev(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_prev, types.Item{ .item = item });
}

/// The index of an item among its siblings (index).
pub fn treeviewIndex(w: Widget, item: []const u8) Error!i64 {
    return w.run(calls.treeview_index, types.Item{ .item = item });
}

/// True when the item is in the tree (exists).
pub fn treeviewExists(w: Widget, item: []const u8) Error!bool {
    return w.run(calls.treeview_exists, types.Item{ .item = item });
}

/// Moves an item to a parent at an index (move).
pub fn treeviewMove(w: Widget, item: []const u8, parent: []const u8, index: []const u8) Error!void {
    return w.run(calls.treeview_move, types.TreeMove{ .item = item, .parent = parent, .index = index });
}

/// Takes the items of a Tcl list out of the tree. They stay, and move puts them back (detach).
pub fn treeviewDetach(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_detach, types.Item{ .item = item });
}

/// The item with the focus of the tree, or an empty text (focus).
pub fn treeviewGetFocus(w: Widget) Error![]const u8 {
    return w.run(calls.treeview_get_focus, .{});
}

/// The old name of `treeviewGetFocus`, for one release.
pub const treeviewFocus = treeviewGetFocus;

/// Gives the focus of the tree to an item (focus).
pub fn treeviewSetFocus(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_set_focus, types.Item{ .item = item });
}

/// The box of an item that the tree shows, as a list x y width height (bbox).
pub fn treeviewBbox(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.treeview_bbox, types.Item{ .item = item });
}

/// The region, the item, the column, the row, or the element at the point x y (identify).
pub fn treeviewIdentify(w: Widget, component: []const u8, x: i32, y: i32) Error![]const u8 {
    return w.run(calls.treeview_identify, types.Identify{ .component = component, .x = x, .y = y });
}

/// The options of a column and their values, as a list (column).
pub fn treeviewGetColumn(w: Widget, column: []const u8) Error![]const u8 {
    return w.run(calls.treeview_get_column, types.Column{ .column = column });
}

/// The old name of `treeviewGetColumn`, for one release.
pub const treeviewColumn = treeviewGetColumn;

/// Sets an option of a column, such as -width (column).
pub fn treeviewSetColumn(w: Widget, column: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.treeview_set_column, types.ColumnOption{ .column = column, .option = option, .value = value });
}

/// The options of the heading of a column and their values, as a list (heading).
pub fn treeviewGetHeading(w: Widget, column: []const u8) Error![]const u8 {
    return w.run(calls.treeview_get_heading, types.Column{ .column = column });
}

/// The old name of `treeviewGetHeading`, for one release.
pub const treeviewHeading = treeviewGetHeading;

/// Sets an option of the heading of a column, such as -text (heading).
pub fn treeviewSetHeading(w: Widget, column: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.treeview_set_heading, types.ColumnOption{ .column = column, .option = option, .value = value });
}

/// Adds a tag to the items of a Tcl list (tag add).
pub fn treeviewTagAdd(w: Widget, tagname: []const u8, items: []const u8) Error!void {
    return w.run(calls.treeview_tag_add, types.TagItems{ .tagname = tagname, .items = items });
}

/// Moves a column to the x of the pointer, as a drag of its heading does (drag).
pub fn treeviewDrag(w: Widget, column: []const u8, x: i32) Error!void {
    return w.run(calls.treeview_drag, types.Drag{ .column = column, .x = x });
}

/// Ends the drag of a column (drop).
pub fn treeviewDrop(w: Widget) Error!void {
    return w.run(calls.treeview_drop, .{});
}

/// The first and the last fraction of the width that the tree shows (xview).
pub fn treeviewXview(w: Widget) Error![]const u8 {
    return w.run(calls.treeview_xview, .{});
}

/// The first and the last fraction of the height that the tree shows (yview).
pub fn treeviewYview(w: Widget) Error![]const u8 {
    return w.run(calls.treeview_yview, .{});
}

/// Scrolls the tree so that fraction of its width is at the left of the view (xview moveto).
pub fn treeviewXviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.treeview_xview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the tree by number units or pages, left when negative (xview scroll).
pub fn treeviewXviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.treeview_xview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Scrolls the tree so that fraction of its height is at the top of the view (yview moveto).
pub fn treeviewYviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.treeview_yview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the tree by number units or pages, up when negative (yview scroll).
pub fn treeviewYviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.treeview_yview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Adds a tag to the items of a search: withtag, above, or below an item (addtag).
pub fn canvasAddtag(w: Widget, tagname: []const u8, search: []const u8, item: []const u8) Error!void {
    return w.run(calls.canvas_addtag, types.AddTag{ .tagname = tagname, .search = search, .item = item });
}

/// The ids of the items of a search: withtag, above, or below an item (find).
pub fn canvasFind(w: Widget, search: []const u8, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_find, types.Find{ .search = search, .item = item });
}

/// The box of the items, as a list x1 y1 x2 y2 (bbox).
pub fn canvasBbox(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_bbox, types.Item{ .item = item });
}

/// Calls command on each event of the sequence on the items (bind).
pub fn canvasBind(w: Widget, item: []const u8, sequence: []const u8, cmd: types.Callback(types.Event)) Error!void {
    return w.run(calls.canvas_bind, types.ItemBind{ .item = item, .sequence = sequence, .command = cmd });
}

/// The x of the canvas at an x of the window (canvasx).
pub fn canvasCanvasx(w: Widget, x: i32) Error!f64 {
    return w.run(calls.canvas_canvasx, types.ScreenX{ .x = x });
}

/// The y of the canvas at a y of the window (canvasy).
pub fn canvasCanvasy(w: Widget, y: i32) Error!f64 {
    return w.run(calls.canvas_canvasy, types.ScreenY{ .y = y });
}

/// Deletes the characters or the coordinates of the items from first to last (dchars).
pub fn canvasDchars(w: Widget, item: []const u8, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.canvas_dchars, types.ItemRange{ .item = item, .first = first, .last = last });
}

/// Removes a tag from the items (dtag).
pub fn canvasDtag(w: Widget, item: []const u8, tagname: []const u8) Error!void {
    return w.run(calls.canvas_dtag, types.ItemTag{ .item = item, .tagname = tagname });
}

/// The item with the keyboard focus of the canvas, or an empty text (focus).
pub fn canvasGetFocus(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_get_focus, .{});
}

/// The old name of `canvasGetFocus`, for one release.
pub const canvasFocus = canvasGetFocus;

/// Gives the keyboard focus of the canvas to an item (focus).
pub fn canvasSetFocus(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_set_focus, types.Item{ .item = item });
}

/// The tags of the first item, as a list (gettags).
pub fn canvasGettags(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_gettags, types.Item{ .item = item });
}

/// Puts the insertion cursor of a text item before the character at the index (icursor).
pub fn canvasSetCursor(w: Widget, item: []const u8, index: []const u8) Error!void {
    return w.run(calls.canvas_set_cursor, types.ItemIndex{ .item = item, .index = index });
}

/// The old name of `canvasSetCursor`, for one release.
pub const canvasIcursor = canvasSetCursor;

/// The number of the character or the coordinate of an item at the index (index).
pub fn canvasIndex(w: Widget, item: []const u8, index: []const u8) Error!i64 {
    return w.run(calls.canvas_index, types.ItemIndex{ .item = item, .index = index });
}

/// Inserts text or coordinates in the items at the index (insert).
pub fn canvasInsert(w: Widget, item: []const u8, index: []const u8, text: []const u8) Error!void {
    return w.run(calls.canvas_insert, types.ItemInsert{ .item = item, .index = index, .text = text });
}

/// Puts the items below the other items (lower).
pub fn canvasLower(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_lower, types.Item{ .item = item });
}

/// Moves the items so that the top left corner of their box is at x y (moveto).
pub fn canvasMoveto(w: Widget, item: []const u8, x: f64, y: f64) Error!void {
    return w.run(calls.canvas_moveto, types.ItemPoint{ .item = item, .x = x, .y = y });
}

/// Moves one coordinate of the items to x y (imove).
pub fn canvasImove(w: Widget, item: []const u8, index: []const u8, x: f64, y: f64) Error!void {
    return w.run(calls.canvas_imove, types.ItemIndexPoint{ .item = item, .index = index, .x = x, .y = y });
}

/// Replaces the characters or the coordinates of the items from first to last (rchars).
pub fn canvasRchars(w: Widget, item: []const u8, first: []const u8, last: []const u8, text: []const u8) Error!void {
    return w.run(calls.canvas_rchars, types.ItemReplace{ .item = item, .first = first, .last = last, .text = text });
}

/// Scales the coordinates of the items about x0 y0 (scale).
pub fn canvasScale(w: Widget, item: []const u8, x0: f64, y0: f64, sx: f64, sy: f64) Error!void {
    return w.run(calls.canvas_scale, types.ItemScale{ .item = item, .x0 = x0, .y0 = y0, .sx = sx, .sy = sy });
}

/// Turns the coordinates of the items about x y by an angle in degrees (rotate).
pub fn canvasRotate(w: Widget, item: []const u8, x: f64, y: f64, angle: f64) Error!void {
    return w.run(calls.canvas_rotate, types.ItemRotate{ .item = item, .x = x, .y = y, .angle = angle });
}

/// Marks the point of the pointer for a later scan dragto (scan mark).
pub fn canvasScanMark(w: Widget, x: i32, y: i32) Error!void {
    return w.run(calls.canvas_scan_mark, types.Xy{ .x = x, .y = y });
}

/// Moves the nearer end of the text selection to the index of the item (select adjust).
pub fn canvasSelectAdjust(w: Widget, item: []const u8, index: []const u8) Error!void {
    return w.run(calls.canvas_select_adjust, types.ItemIndex{ .item = item, .index = index });
}

/// Clears the text selection of the canvas (select clear).
pub fn canvasClearSelection(w: Widget) Error!void {
    return w.run(calls.canvas_clear_selection, .{});
}

/// The old name of `canvasClearSelection`, for one release.
pub const canvasSelectClear = canvasClearSelection;

/// The kind of the first item, such as rectangle (type).
pub fn canvasType(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_type, types.Item{ .item = item });
}

/// Copies the picture of the canvas into a photo image (image).
pub fn canvasImage(w: Widget, name: []const u8) Error!void {
    return w.run(calls.canvas_image, types.Name{ .name = name });
}

/// The SVG path data of an item (path data).
pub fn canvasPathData(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_data, types.Item{ .item = item });
}

/// The SVG path data of an item with lines only, at most tolerance from its curves (path flatten).
pub fn canvasPathFlatten(w: Widget, item: []const u8, tolerance: f64) Error![]const u8 {
    return w.run(calls.canvas_path_flatten, types.ItemTolerance{ .item = item, .tolerance = tolerance });
}

/// Turns each path, line, and polygon of the items the other way (path reverse).
pub fn canvasPathReverse(w: Widget, item: []const u8) Error!void {
    return w.run(calls.canvas_path_reverse, types.Item{ .item = item });
}

/// The point at a fraction of the length of an item, from 0 to 1, as a list x y angle with the angle in degrees (path point).
pub fn canvasPathPoint(w: Widget, item: []const u8, fraction: f64) Error![]const u8 {
    return w.run(calls.canvas_path_point, types.ItemFraction{ .item = item, .fraction = fraction });
}

/// Makes a path item of the stroke of each item, and gives the list of their ids (path outline).
pub fn canvasPathOutline(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_outline, types.Item{ .item = item });
}

/// Makes a path item of the letters of each text item, and gives the list of their ids (path fromtext).
pub fn canvasPathFromtext(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_fromtext, types.Item{ .item = item });
}

/// Replaces the items with one path item of all their regions, and gives its id (path unite).
pub fn canvasPathUnite(w: Widget, ids: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_unite, types.Ids{ .ids = ids });
}

/// Replaces the items with one path item of the region of the lowest item without the others, and gives its id, or an empty text when no area is left (path subtract).
pub fn canvasPathSubtract(w: Widget, ids: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_subtract, types.Ids{ .ids = ids });
}

/// Replaces the items with one path item of the region that is in each of them, and gives its id, or an empty text when no area is left (path intersect).
pub fn canvasPathIntersect(w: Widget, ids: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_intersect, types.Ids{ .ids = ids });
}

/// Replaces the items with one path item of the regions that are in an odd count of them, and gives its id, or an empty text when no area is left (path exclude).
pub fn canvasPathExclude(w: Widget, ids: []const u8) Error![]const u8 {
    return w.run(calls.canvas_path_exclude, types.Ids{ .ids = ids });
}

/// Makes a named paint of the canvas (paint create).
pub fn canvasPaintCreate(w: Widget, name: []const u8) Error![]const u8 {
    return w.run(calls.canvas_paint_create, types.Name{ .name = name });
}

/// The transform of an item, as a list of six numbers (transform).
pub fn canvasTransform(w: Widget, item: []const u8) Error![]const u8 {
    return w.run(calls.canvas_transform, types.Item{ .item = item });
}

/// The zoom factor of the view of the canvas (view zoom).
pub fn canvasViewZoom(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_view_zoom, .{});
}

/// The PostScript of the items that the canvas shows (postscript).
pub fn canvasPostscript(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_postscript, .{});
}

/// The first and the last fraction of the width that the canvas shows (xview).
pub fn canvasXview(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_xview, .{});
}

/// The first and the last fraction of the height that the canvas shows (yview).
pub fn canvasYview(w: Widget) Error![]const u8 {
    return w.run(calls.canvas_yview, .{});
}

/// Scrolls the canvas so that fraction of its width is at the left of the view (xview moveto).
pub fn canvasXviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.canvas_xview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the canvas by number units or pages, left when negative (xview scroll).
pub fn canvasXviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.canvas_xview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Scrolls the canvas so that fraction of its height is at the top of the view (yview moveto).
pub fn canvasYviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.canvas_yview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the canvas by number units or pages, up when negative (yview scroll).
pub fn canvasYviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.canvas_yview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// The box of the character or the line at the index, as a list x y width height (bbox).
pub fn textBbox(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.text_bbox, types.IndexArg{ .index = index });
}

/// True when the relation op of the two indexes is true (compare).
pub fn textCompare(w: Widget, index1: []const u8, relation: []const u8, index2: []const u8) Error!bool {
    return w.run(calls.text_compare, types.Compare{ .index1 = index1, .op = relation, .index2 = index2 });
}

/// The count of the characters from first to last (count).
pub fn textCount(w: Widget, first: []const u8, last: []const u8) Error!i64 {
    return w.run(calls.text_count, types.Range{ .first = first, .last = last });
}

/// True when the checks of the data structure of the text are on (debug).
pub fn textDebug(w: Widget) Error!bool {
    return w.run(calls.text_debug, .{});
}

/// Deletes the characters, the lines, or the entries from first to last (delete).
pub fn textDelete(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.text_delete, types.Range{ .first = first, .last = last });
}

/// The box and the baseline of the line at the index, as a list (dlineinfo).
pub fn textDlineinfo(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.text_dlineinfo, types.IndexArg{ .index = index });
}

/// The text, the marks, the tags, and the embedded windows from first to last, as a list (dump).
pub fn textDump(w: Widget, first: []const u8, last: []const u8) Error![]const u8 {
    return w.run(calls.text_dump, types.Range{ .first = first, .last = last });
}

/// True when the undo stack has a change to redo (edit canredo).
pub fn textEditCanredo(w: Widget) Error!bool {
    return w.run(calls.text_edit_canredo, .{});
}

/// Undoes the last change (edit undo).
pub fn textEditUndo(w: Widget) Error!void {
    return w.run(calls.text_edit_undo, .{});
}

/// Does again the last change that undo undid (edit redo).
pub fn textEditRedo(w: Widget) Error!void {
    return w.run(calls.text_edit_redo, .{});
}

/// Clears the undo and redo stacks (edit reset).
pub fn textEditReset(w: Widget) Error!void {
    return w.run(calls.text_edit_reset, .{});
}

/// The text or the items from first to last (get).
pub fn textGet(w: Widget, first: []const u8, last: []const u8) Error![]const u8 {
    return w.run(calls.text_get, types.Range{ .first = first, .last = last });
}

/// The value of an option of the embedded image at the index (image cget).
pub fn textGetImage(w: Widget, index: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.text_get_image, types.IndexOption{ .index = index, .option = option });
}

/// The old name of `textGetImage`, for one release.
pub const textImageCget = textGetImage;

/// The index in the form line.char, such as 1.0 (index).
pub fn textIndex(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.text_index, types.IndexArg{ .index = index });
}

/// Inserts text or an item at the index (insert).
pub fn textInsert(w: Widget, index: []const u8, text: []const u8) Error!void {
    return w.run(calls.text_insert, types.InsertText{ .index = index, .text = text });
}

/// The side of a mark: left or right (mark gravity).
pub fn textGetMarkGravity(w: Widget, mark: []const u8) Error![]const u8 {
    return w.run(calls.text_get_mark_gravity, types.Mark{ .mark = mark });
}

/// Sets the side of a mark, left or right: the side of the text that the
/// mark keeps when text goes in at it (mark gravity).
pub fn textSetMarkGravity(w: Widget, mark: []const u8, gravity: []const u8) Error!void {
    return w.run(calls.text_set_mark_gravity, types.MarkGravity{ .mark = mark, .gravity = gravity });
}

/// Puts a mark at the index (mark set).
pub fn textMarkSet(w: Widget, mark: []const u8, index: []const u8) Error!void {
    return w.run(calls.text_mark_set, types.MarkSet{ .mark = mark, .index = index });
}

/// Makes a peer text widget at the path, with the same text (peer create).
pub fn textPeerCreate(w: Widget, newpath: []const u8) Error!void {
    return w.run(calls.text_peer_create, types.PathArg{ .newpath = newpath });
}

/// True when the line metrics are not up to date (pendingsync).
pub fn textPendingsync(w: Widget) Error!bool {
    return w.run(calls.text_pendingsync, .{});
}

/// Replaces the characters from first to last with the text (replace).
pub fn textReplace(w: Widget, first: []const u8, last: []const u8, text: []const u8) Error!void {
    return w.run(calls.text_replace, types.Replace{ .first = first, .last = last, .text = text });
}

/// Marks the point of the pointer for a later scan dragto (scan mark).
pub fn textScanMark(w: Widget, x: i32, y: i32) Error!void {
    return w.run(calls.text_scan_mark, types.Xy{ .x = x, .y = y });
}

/// The index of the first match of the pattern after the index, or an empty text (search).
pub fn textSearch(w: Widget, pattern: []const u8, index: []const u8) Error![]const u8 {
    return w.run(calls.text_search, types.Search{ .pattern = pattern, .index = index });
}

/// Scrolls the widget so that the index is in view (see).
pub fn textSee(w: Widget, index: []const u8) Error!void {
    return w.run(calls.text_see, types.IndexArg{ .index = index });
}

/// Brings the line metrics up to date (sync).
pub fn textSync(w: Widget) Error!void {
    return w.run(calls.text_sync, .{});
}

/// Adds a tag to the characters from first to last (tag add).
pub fn textTagAdd(w: Widget, tagname: []const u8, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.text_tag_add, types.TagRange{ .tagname = tagname, .first = first, .last = last });
}

/// Sets the options of a tag of a text widget (tag configure).
pub fn textSetTag(w: Widget, tag: types.TextTag) Error!void {
    return w.run(calls.text_set_tag, tag);
}

/// Inserts text at the index with the tags, a Tcl list (insert).
pub fn textInsertTagged(w: Widget, index: []const u8, text: []const u8, tags: []const u8) Error!void {
    return w.run(calls.text_insert_tagged, types.TaggedText{ .index = index, .text = text, .tags = tags });
}

/// Calls cmd on each event of the sequence on the text of the tag (tag bind).
pub fn textTagBind(w: Widget, tagname: []const u8, sequence: []const u8, cmd: types.Callback(types.Event)) Error!void {
    return w.run(calls.text_tag_bind, types.TagBind{ .tagname = tagname, .sequence = sequence, .command = cmd });
}

/// The value of an option of the embedded window at the index (window cget).
pub fn textGetWindow(w: Widget, index: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.text_get_window, types.IndexOption{ .index = index, .option = option });
}

/// The old name of `textGetWindow`, for one release.
pub const textWindowCget = textGetWindow;

/// The first and the last fraction of the width that the widget shows (xview).
pub fn textXview(w: Widget) Error![]const u8 {
    return w.run(calls.text_xview, .{});
}

/// The first and the last fraction of the height that the widget shows (yview).
pub fn textYview(w: Widget) Error![]const u8 {
    return w.run(calls.text_yview, .{});
}

/// Scrolls the widget so that fraction of its width is at the left of the view (xview moveto).
pub fn textXviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.text_xview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the widget by number units or pages, left when negative (xview scroll).
pub fn textXviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.text_xview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Scrolls the widget so that fraction of its height is at the top of the view (yview moveto).
pub fn textYviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.text_yview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the widget by number units or pages, up when negative (yview scroll).
pub fn textYviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.text_yview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Makes the item or the entry at the index the active one (activate).
pub fn listboxActivate(w: Widget, index: []const u8) Error!void {
    return w.run(calls.listbox_activate, types.IndexArg{ .index = index });
}

/// The indexes of the selected items, as a list (curselection).
pub fn listboxGetSelection(w: Widget) Error![]const u8 {
    return w.run(calls.listbox_get_selection, .{});
}

/// The old name of `listboxGetSelection`, for one release.
pub const listboxCurselection = listboxGetSelection;

/// The number of the item at the index, such as end or active (index).
pub fn listboxIndex(w: Widget, index: []const u8) Error!i64 {
    return w.run(calls.listbox_index, types.IndexArg{ .index = index });
}

/// The value of an option of the item at the index (itemcget).
pub fn listboxGetItem(w: Widget, index: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.listbox_get_item, types.IndexOption{ .index = index, .option = option });
}

/// The old name of `listboxGetItem`, for one release.
pub const listboxItemcget = listboxGetItem;

/// Sets an option of the item at the index, such as -background (itemconfigure).
pub fn listboxSetItem(w: Widget, index: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.listbox_set_item, types.IndexOptionValue{ .index = index, .option = option, .value = value });
}

/// The old name of `listboxSetItem`, for one release.
pub const listboxItemconfigure = listboxSetItem;

/// The index of the item nearest to the y of the window (nearest).
pub fn listboxNearest(w: Widget, y: i32) Error!i64 {
    return w.run(calls.listbox_nearest, types.YArg{ .y = y });
}

/// Selects the items from first to last (selection set).
pub fn listboxSetSelection(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.listbox_set_selection, types.Range{ .first = first, .last = last });
}

/// The old name of `listboxSetSelection`, for one release.
pub const listboxSelectionSet = listboxSetSelection;

/// The count of the items (size).
pub fn listboxSize(w: Widget) Error!i64 {
    return w.run(calls.listbox_size, .{});
}

/// Inserts an item before the item at the index, or at the end with end (insert).
pub fn listboxInsert(w: Widget, index: []const u8, text: []const u8) Error!void {
    return w.run(calls.listbox_insert, types.InsertText{ .index = index, .text = text });
}

/// Deletes the items from first to last, both included (delete).
pub fn listboxDelete(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.listbox_delete, types.Range{ .first = first, .last = last });
}

/// The text of the item at the index (get).
pub fn listboxGet(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.listbox_get, types.IndexArg{ .index = index });
}

/// The first and the last fraction of the items that the listbox shows (yview).
pub fn listboxYview(w: Widget) Error![]const u8 {
    return w.run(calls.listbox_yview, .{});
}

/// Scrolls the listbox so that fraction of its items is at the top of the view (yview moveto).
pub fn listboxYviewMoveto(w: Widget, fraction: f64) Error!void {
    return w.run(calls.listbox_yview_moveto, types.ViewMoveto{ .fraction = fraction });
}

/// Scrolls the listbox by number items or pages, up when negative (yview scroll).
pub fn listboxYviewScroll(w: Widget, number: i32, what: types.ScrollUnit) Error!void {
    return w.run(calls.listbox_yview_scroll, types.ViewScroll{ .number = number, .what = what });
}

/// Adds an entry of a kind to the end of a menu, such as command or separator (add).
pub fn menuAdd(w: Widget, o: types.MenuEntry) Error!void {
    return w.run(calls.menu_add, o);
}

/// Puts an entry of a kind in a menu at the index (insert).
pub fn menuInsert(w: Widget, o: types.MenuInsert) Error!void {
    return w.run(calls.menu_insert, o);
}

/// Makes a copy of the menu at the path (clone).
pub fn menuClone(w: Widget, newpath: []const u8) Error!void {
    return w.run(calls.menu_clone, types.PathArg{ .newpath = newpath });
}

/// The value of an option of the entry at the index (entrycget).
pub fn menuGetEntry(w: Widget, index: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.menu_get_entry, types.IndexOption{ .index = index, .option = option });
}

/// The old name of `menuGetEntry`, for one release.
pub const menuEntrycget = menuGetEntry;

/// Sets an option of the entry at the index, such as -label (entryconfigure).
pub fn menuSetEntry(w: Widget, index: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.menu_set_entry, types.IndexOptionValue{ .index = index, .option = option, .value = value });
}

/// The old name of `menuSetEntry`, for one release.
pub const menuEntryconfigure = menuSetEntry;

/// The number of the entry at the index, or none (index).
pub fn menuIndex(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.menu_index, types.IndexArg{ .index = index });
}

/// Runs the action of the entry at the index, as a click does (invoke).
pub fn menuInvoke(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.menu_invoke, types.IndexArg{ .index = index });
}

/// Shows the menu at the point x y of the screen (post).
pub fn menuPost(w: Widget, x: i32, y: i32) Error!void {
    return w.run(calls.menu_post, types.Xy{ .x = x, .y = y });
}

/// Shows the submenu of the cascade entry at the index (postcascade).
pub fn menuPostcascade(w: Widget, index: []const u8) Error!void {
    return w.run(calls.menu_postcascade, types.IndexArg{ .index = index });
}

/// The kind of the entry at the index, such as command (type).
pub fn menuType(w: Widget, index: []const u8) Error![]const u8 {
    return w.run(calls.menu_type, types.IndexArg{ .index = index });
}

/// Hides the menu (unpost).
pub fn menuUnpost(w: Widget) Error!void {
    return w.run(calls.menu_unpost, .{});
}

/// The x of the entry at the index in the menu, in pixels (xposition).
pub fn menuXposition(w: Widget, index: []const u8) Error!i64 {
    return w.run(calls.menu_xposition, types.IndexArg{ .index = index });
}

/// The y of the entry at the index in the menu, in pixels (yposition).
pub fn menuYposition(w: Widget, index: []const u8) Error!i64 {
    return w.run(calls.menu_yposition, types.IndexArg{ .index = index });
}

/// The value of an option of a pane (panecget).
pub fn panedwindowGetPane(w: Widget, pane: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.panedwindow_get_pane, types.PaneOption{ .pane = pane, .option = option });
}

/// The old name of `panedwindowGetPane`, for one release.
pub const panedwindowPanecget = panedwindowGetPane;

/// Sets an option of a pane, such as -minsize (paneconfigure).
pub fn panedwindowSetPane(w: Widget, pane: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.panedwindow_set_pane, types.PaneSet{ .pane = pane, .option = option, .value = value });
}

/// The old name of `panedwindowSetPane`, for one release.
pub const panedwindowPaneconfigure = panedwindowSetPane;

/// The point of the proxy of a sash, as a list x y (proxy coord).
pub fn panedwindowProxyCoord(w: Widget) Error![]const u8 {
    return w.run(calls.panedwindow_proxy_coord, .{});
}

/// The point of a sash, as a list x y (sash coord).
pub fn panedwindowSashCoord(w: Widget, index: i32) Error![]const u8 {
    return w.run(calls.panedwindow_sash_coord, types.SashIndex{ .index = index });
}

/// Sets the limits of the aspect ratio of the window (wm aspect).
pub fn wmSetAspect(w: Widget, minnumer: i32, mindenom: i32, maxnumer: i32, maxdenom: i32) Error!void {
    return w.run(calls.wm_set_aspect, types.Aspect{ .minnumer = minnumer, .mindenom = mindenom, .maxnumer = maxnumer, .maxdenom = maxdenom });
}

/// The attributes of the window and their values, as a list (wm attributes).
pub fn wmAttributes(w: Widget) Error![]const u8 {
    return w.run(calls.wm_attributes, .{});
}

/// The name of the host of the window for the window manager (wm client).
pub fn wmClient(w: Widget) Error![]const u8 {
    return w.run(calls.wm_client, .{});
}

/// The windows with their own color maps, as a list (wm colormapwindows).
pub fn wmColormapwindows(w: Widget) Error![]const u8 {
    return w.run(calls.wm_colormapwindows, .{});
}

/// The command that started the app, for the window manager (wm command).
pub fn wmCommand(w: Widget) Error![]const u8 {
    return w.run(calls.wm_command, .{});
}

/// Sets the focus model of the window: active or passive (wm focusmodel).
pub fn wmSetFocusmodel(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_focusmodel, types.Word{ .value = value });
}

/// Makes a toplevel window a widget in its parent again (wm forget).
pub fn wmForget(w: Widget) Error!void {
    return w.run(calls.wm_forget, .{});
}

/// The id of the outer frame of the window (wm frame).
pub fn wmFrame(w: Widget) Error![]const u8 {
    return w.run(calls.wm_frame, .{});
}

/// Makes the window resize in steps of a grid (wm grid).
pub fn wmSetGrid(w: Widget, basewidth: i32, baseheight: i32, widthinc: i32, heightinc: i32) Error!void {
    return w.run(calls.wm_set_grid, types.WmGrid{ .basewidth = basewidth, .baseheight = baseheight, .widthinc = widthinc, .heightinc = heightinc });
}

/// Puts the window in the group of the leader window (wm group).
pub fn wmSetGroup(w: Widget, other: Widget) Error!void {
    return w.run(calls.wm_set_group, types.Other{ .other = other });
}

/// Sets the bitmap of the icon of the window (wm iconbitmap).
pub fn wmSetIconbitmap(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_iconbitmap, types.Word{ .value = value });
}

/// Sets the mask bitmap of the icon of the window (wm iconmask).
pub fn wmSetIconmask(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_iconmask, types.Word{ .value = value });
}

/// Sets the name of the icon of the window (wm iconname).
pub fn wmSetIconname(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_iconname, types.Word{ .value = value });
}

/// Sets a photo image as the icon of the window (wm iconphoto).
pub fn wmSetIconphoto(w: Widget, image: []const u8) Error!void {
    return w.run(calls.wm_set_iconphoto, types.ImageName{ .image = image });
}

/// Sets the place of the icon of the window (wm iconposition).
pub fn wmSetIconposition(w: Widget, x: i32, y: i32) Error!void {
    return w.run(calls.wm_set_iconposition, types.Xy{ .x = x, .y = y });
}

/// Uses a window as the icon of the window (wm iconwindow).
pub fn wmSetIconwindow(w: Widget, other: Widget) Error!void {
    return w.run(calls.wm_set_iconwindow, types.Other{ .other = other });
}

/// Makes a frame widget a toplevel window (wm manage).
pub fn wmManage(w: Widget) Error!void {
    return w.run(calls.wm_manage, .{});
}

/// Sets the largest size of the window (wm maxsize).
pub fn wmSetMaxsize(w: Widget, width: i32, height: i32) Error!void {
    return w.run(calls.wm_set_maxsize, types.Size{ .width = width, .height = height });
}

/// Sets the smallest size of the window (wm minsize).
pub fn wmSetMinsize(w: Widget, width: i32, height: i32) Error!void {
    return w.run(calls.wm_set_minsize, types.Size{ .width = width, .height = height });
}

/// Removes the frame of the window manager from the window, or puts it back (wm overrideredirect).
pub fn wmSetOverrideredirect(w: Widget, flag: bool) Error!void {
    return w.run(calls.wm_set_overrideredirect, types.Flag{ .flag = flag });
}

/// Sets the source of the place of the window: program or user (wm positionfrom).
pub fn wmSetPositionfrom(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_positionfrom, types.Word{ .value = value });
}

/// Calls command for a protocol of the window manager, such as WM_DELETE_WINDOW (wm protocol).
pub fn wmSetProtocol(w: Widget, name: []const u8, cmd: types.Callback(types.Press)) Error!void {
    return w.run(calls.wm_set_protocol, types.Protocol{ .name = name, .command = cmd });
}

/// Sets if the user can change the width and the height of the window (wm resizable).
pub fn wmSetResizable(w: Widget, width: bool, height: bool) Error!void {
    return w.run(calls.wm_set_resizable, types.Resizable{ .width = width, .height = height });
}

/// Sets the source of the size of the window: program or user (wm sizefrom).
pub fn wmSetSizefrom(w: Widget, value: []const u8) Error!void {
    return w.run(calls.wm_set_sizefrom, types.Word{ .value = value });
}

/// The toplevel windows from the bottom to the top, as a list (wm stackorder).
pub fn wmStackorder(w: Widget) Error![]const u8 {
    return w.run(calls.wm_stackorder, .{});
}

/// Makes the window a transient window of a container window, such as a dialog (wm transient).
pub fn wmSetTransient(w: Widget, other: Widget) Error!void {
    return w.run(calls.wm_set_transient, types.Other{ .other = other });
}

/// The count of the cells of the color map of the widget (winfo cells).
pub fn winfoCells(w: Widget) Error!i64 {
    return w.run(calls.winfo_cells, .{});
}

/// The children of the widget, as a list (winfo children).
pub fn winfoChildren(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_children, .{});
}

/// True when the color map of the widget is full (winfo colormapfull).
pub fn winfoColormapfull(w: Widget) Error!bool {
    return w.run(calls.winfo_colormapfull, .{});
}

/// The bits of each pixel of the widget (winfo depth).
pub fn winfoDepth(w: Widget) Error!i64 {
    return w.run(calls.winfo_depth, .{});
}

/// True when the widget exists (winfo exists).
pub fn winfoExists(w: Widget) Error!bool {
    return w.run(calls.winfo_exists, .{});
}

/// The pixels of a distance, such as 2c, as a decimal number (winfo fpixels).
pub fn winfoFpixels(w: Widget, distance: []const u8) Error!f64 {
    return w.run(calls.winfo_fpixels, types.Distance{ .distance = distance });
}

/// The size and the place of the widget, such as 200x100+10+20 (winfo geometry).
pub fn winfoGeometry(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_geometry, .{});
}

/// The id of the window of the widget (winfo id).
pub fn winfoId(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_id, .{});
}

/// The last part of the path of the widget (winfo name).
pub fn winfoName(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_name, .{});
}

/// The path of the parent of the widget (winfo parent).
pub fn winfoParent(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_parent, .{});
}

/// The pixels of a distance, such as 2c, rounded (winfo pixels).
pub fn winfoPixels(w: Widget, distance: []const u8) Error!i64 {
    return w.run(calls.winfo_pixels, types.Distance{ .distance = distance });
}

/// The x of the pointer on the screen (winfo pointerx).
pub fn winfoPointerx(w: Widget) Error!i64 {
    return w.run(calls.winfo_pointerx, .{});
}

/// The x and the y of the pointer on the screen, as a list (winfo pointerxy).
pub fn winfoPointerxy(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_pointerxy, .{});
}

/// The y of the pointer on the screen (winfo pointery).
pub fn winfoPointery(w: Widget) Error!i64 {
    return w.run(calls.winfo_pointery, .{});
}

/// The red, the green, and the blue of a color, from 0 to 65535, as a list (winfo rgb).
pub fn winfoRgb(w: Widget, color: []const u8) Error![]const u8 {
    return w.run(calls.winfo_rgb, types.Color{ .color = color });
}

/// The name of the screen of the widget (winfo screen).
pub fn winfoScreen(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_screen, .{});
}

/// The count of the cells of the default color map of the screen (winfo screencells).
pub fn winfoScreencells(w: Widget) Error!i64 {
    return w.run(calls.winfo_screencells, .{});
}

/// The bits of each pixel of the screen (winfo screendepth).
pub fn winfoScreendepth(w: Widget) Error!i64 {
    return w.run(calls.winfo_screendepth, .{});
}

/// The height of the screen, in pixels (winfo screenheight).
pub fn winfoScreenheight(w: Widget) Error!i64 {
    return w.run(calls.winfo_screenheight, .{});
}

/// The height of the screen, in millimeters (winfo screenmmheight).
pub fn winfoScreenmmheight(w: Widget) Error!i64 {
    return w.run(calls.winfo_screenmmheight, .{});
}

/// The width of the screen, in millimeters (winfo screenmmwidth).
pub fn winfoScreenmmwidth(w: Widget) Error!i64 {
    return w.run(calls.winfo_screenmmwidth, .{});
}

/// The class of the default visual of the screen, such as truecolor (winfo screenvisual).
pub fn winfoScreenvisual(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_screenvisual, .{});
}

/// The width of the screen, in pixels (winfo screenwidth).
pub fn winfoScreenwidth(w: Widget) Error!i64 {
    return w.run(calls.winfo_screenwidth, .{});
}

/// The name and the version of the display server (winfo server).
pub fn winfoServer(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_server, .{});
}

/// The path of the toplevel of the widget (winfo toplevel).
pub fn winfoToplevel(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_toplevel, .{});
}

/// The class of the visual of the widget, such as truecolor (winfo visual).
pub fn winfoVisual(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_visual, .{});
}

/// The id of the visual of the widget (winfo visualid).
pub fn winfoVisualid(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_visualid, .{});
}

/// The visuals of the screen, as a list (winfo visualsavailable).
pub fn winfoVisualsavailable(w: Widget) Error![]const u8 {
    return w.run(calls.winfo_visualsavailable, .{});
}

/// The height of the virtual root window (winfo vrootheight).
pub fn winfoVrootheight(w: Widget) Error!i64 {
    return w.run(calls.winfo_vrootheight, .{});
}

/// The width of the virtual root window (winfo vrootwidth).
pub fn winfoVrootwidth(w: Widget) Error!i64 {
    return w.run(calls.winfo_vrootwidth, .{});
}

/// The x of the virtual root window (winfo vrootx).
pub fn winfoVrootx(w: Widget) Error!i64 {
    return w.run(calls.winfo_vrootx, .{});
}

/// The y of the virtual root window (winfo vrooty).
pub fn winfoVrooty(w: Widget) Error!i64 {
    return w.run(calls.winfo_vrooty, .{});
}

/// Takes the widget out of the grid, and keeps its grid options for a later grid (grid remove).
pub fn gridRemove(w: Widget) Error!void {
    return w.run(calls.grid_remove, .{});
}

/// The grid options of the widget, as a list (grid info).
pub fn gridInfo(w: Widget) Error![]const u8 {
    return w.run(calls.grid_info, .{});
}

/// The widgets in the grid of this container, as a list (grid slaves).
pub fn gridSlaves(w: Widget) Error![]const u8 {
    return w.run(calls.grid_slaves, .{});
}

/// The widgets in the grid of this container, as a list (grid content).
pub fn gridContent(w: Widget) Error![]const u8 {
    return w.run(calls.grid_content, .{});
}

/// The count of the columns and the rows of the grid of this container, as a list (grid size).
pub fn gridSize(w: Widget) Error![]const u8 {
    return w.run(calls.grid_size, .{});
}

/// The box of the grid of this container, as a list x y width height (grid bbox).
pub fn gridBbox(w: Widget) Error![]const u8 {
    return w.run(calls.grid_bbox, .{});
}

/// The column and the row of the grid at the point x y, as a list (grid location).
pub fn gridLocation(w: Widget, x: i32, y: i32) Error![]const u8 {
    return w.run(calls.grid_location, types.Xy{ .x = x, .y = y });
}

/// Sets the place of the grid in a container that is too large, such as nw or center (grid anchor).
pub fn gridSetAnchor(w: Widget, value: []const u8) Error!void {
    return w.run(calls.grid_set_anchor, types.Word{ .value = value });
}

/// Sets if the grid sets the size of this container (grid propagate).
pub fn gridSetPropagate(w: Widget, flag: bool) Error!void {
    return w.run(calls.grid_set_propagate, types.Flag{ .flag = flag });
}

/// The pack options of the widget, as a list (pack info).
pub fn packInfo(w: Widget) Error![]const u8 {
    return w.run(calls.pack_info, .{});
}

/// Sets if pack sets the size of this container (pack propagate).
pub fn packSetPropagate(w: Widget, flag: bool) Error!void {
    return w.run(calls.pack_set_propagate, types.Flag{ .flag = flag });
}

/// The packed widgets of this container, in order, as a list (pack slaves).
pub fn packSlaves(w: Widget) Error![]const u8 {
    return w.run(calls.pack_slaves, .{});
}

/// The packed widgets of this container, in order, as a list (pack content).
pub fn packContent(w: Widget) Error![]const u8 {
    return w.run(calls.pack_content, .{});
}

/// Packs a widget at the end of this container, in the old form of pack (pack append).
pub fn packAppend(w: Widget, other: Widget) Error!void {
    return w.run(calls.pack_append, types.Other{ .other = other });
}

/// Packs the widget before another widget, in the old form of pack (pack before).
pub fn packBefore(w: Widget, other: Widget) Error!void {
    return w.run(calls.pack_before, types.Other{ .other = other });
}

/// Packs the widget after another widget, in the old form of pack (pack after).
pub fn packAfter(w: Widget, other: Widget) Error!void {
    return w.run(calls.pack_after, types.Other{ .other = other });
}

/// Takes the widget out of the packing of its container, in the old form of pack (pack unpack).
pub fn packUnpack(w: Widget) Error!void {
    return w.run(calls.pack_unpack, .{});
}

/// The place options of the widget, as a list (place info).
pub fn placeInfo(w: Widget) Error![]const u8 {
    return w.run(calls.place_info, .{});
}

/// The placed widgets of this container, as a list (place slaves).
pub fn placeSlaves(w: Widget) Error![]const u8 {
    return w.run(calls.place_slaves, .{});
}

/// The placed widgets of this container, as a list (place content).
pub fn placeContent(w: Widget) Error![]const u8 {
    return w.run(calls.place_content, .{});
}

/// The accessible role of the widget (tk accessible role).
pub fn tkAccessibleRole(w: Widget) Error![]const u8 {
    return w.run(calls.tk_accessible_role, .{});
}

/// The insets of the safe area of the window, as a list (tk insets).
pub fn tkInsets(w: Widget) Error![]const u8 {
    return w.run(calls.tk_insets, .{});
}

/// Makes the window busy: it takes no input of the mouse or the keys (tk busy).
pub fn tkBusy(w: Widget, o: types.Busy) Error!void {
    return w.run(calls.tk_busy, o);
}

/// Sets the place of the text cursor of the window for the input methods (tk caret).
pub fn tkSetCaret(w: Widget, o: types.Caret) Error!void {
    return w.run(calls.tk_set_caret, o);
}

/// Shows the font chooser of the system (tk fontchooser show).
pub fn tkFontchooserShow(w: Widget) Error!void {
    return w.run(calls.tk_fontchooser_show, .{});
}

/// The grab of the widget: none, local, or global (grab status).
pub fn grabStatus(w: Widget) Error![]const u8 {
    return w.run(calls.grab_status, .{});
}

/// Gives the script that makes the PRIMARY selection when the widget owns it (selection handle).
pub fn selectionHandle(w: Widget, script: []const u8) Error!void {
    return w.run(calls.selection_handle, types.Script{ .script = script });
}

/// Destroys the widget and its children (destroy).
pub fn destroyWidget(w: Widget) Error!void {
    return w.run(calls.destroy_widget, .{});
}

/// Sets the accessible name, the description, the role, and the live region of the widget (ztk::accessible).
pub fn accessibleName(w: Widget, o: types.Accessible) Error!void {
    return w.run(calls.accessible_name, o);
}

/// Shows the definition of a word at x y of the window (ztk::mac::lookup).
pub fn macLookup(w: Widget, text: []const u8, x: i32, y: i32) Error!void {
    return w.run(calls.mac_lookup, types.Lookup{ .text = text, .x = x, .y = y });
}

/// Sets the tab mode and the tab group of the window (ztk::mac::tabbing).
pub fn macTabbing(w: Widget, o: types.Tabbing) Error!void {
    return w.run(calls.mac_tabbing, o);
}

/// Sets the look of the title bar of the window (ztk::mac::titlebar).
pub fn macTitlebar(w: Widget, o: types.MacTitlebar) Error!void {
    return w.run(calls.mac_titlebar, o);
}

/// Makes the widget a target of drops of the kinds of data (tkdnd::drop_target register).
pub fn dropTargetRegister(w: Widget, kinds: []const u8) Error!void {
    return w.run(calls.drop_target_register, types.DropTypes{ .kinds = kinds });
}

/// Stops the drops on the widget (tkdnd::drop_target unregister).
pub fn dropTargetUnregister(w: Widget) Error!void {
    return w.run(calls.drop_target_unregister, .{});
}

/// Sets the backdrop of the window, such as mica or acrylic (ztk::win::backdrop).
pub fn winBackdrop(w: Widget, kind: []const u8) Error!void {
    return w.run(calls.win_backdrop, types.Backdrop{ .kind = kind });
}

/// Sets the buttons of the thumbnail bar of the window, as a list (ztk::win::thumbbar).
pub fn winThumbbar(w: Widget, list: []const u8) Error!void {
    return w.run(calls.win_thumbbar, types.ListArg{ .list = list });
}
