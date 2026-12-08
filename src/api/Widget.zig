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

/// Runs the call `C` of api/calls.zig on the widget (or on the app,
/// for a call with `target = .ui`), with `args`: a value of `C.Options`,
/// or `.{}`. It gives the value of the call.
pub fn run(w: Widget, comptime C: type, args: anytype) Error!C.Result {
    try w.alive();
    var buf: [64]Value = undefined;
    var n: usize = 0;
    comptime var has_w = C.target == .ui;
    inline for (C.head) |hw| {
        if (comptime std.mem.eql(u8, hw, "$w")) {
            has_w = true;
            buf[n] = .{ .str = w.path };
        } else buf[n] = .{ .str = hw };
        n += 1;
    }
    if (!has_w) {
        buf[n] = .{ .str = w.path };
        n += 1;
    }
    if (C.Options != void) {
        const info = @typeInfo(C.Options).@"struct";
        inline for (info.field_names[0..C.positional]) |f| {
            buf[n] = if (comptime C.once and @import("event.zig").isCallback(@TypeOf(@field(args, f))))
                try w.ui.holdOnce(w, @field(args, f))
            else
                try w.word(@field(args, f));
            n += 1;
        }
        // The other fields are option pairs.
        var rest: Rest(C.Options, C.positional) = .{};
        inline for (info.field_names[C.positional..]) |f| @field(rest, f) = @field(args, f);
        n += (try w.pairs(rest, buf[n..])).len;
    }
    const r = try w.ui.call(buf[0..n]);
    if (C.Result == void) return;
    const text = w.ui.it.str(r) catch return error.Refused;
    return switch (C.Result) {
        []const u8 => try w.ui.arena.allocator().dupe(u8, text),
        i64 => std.fmt.parseInt(i64, text, 10) catch error.Refused,
        f64 => std.fmt.parseFloat(f64, text) catch error.Refused,
        bool => options.parseBool(text) orelse error.Refused,
        else => @compileError("no result " ++ @typeName(C.Result)),
    };
}

/// The fields of `O` after the first `n`.
fn Rest(comptime O: type, comptime n: usize) type {
    const info = @typeInfo(O).@"struct";
    return @Struct(.auto, null, info.field_names[n..], info.field_types[n..], info.field_attrs[n..]);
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
pub fn wmTitle(w: Widget, title: []const u8) Error!void {
    return w.run(calls.wm_title, types.Title{ .title = title });
}
/// Sets the size and the place of the window (`wm geometry`).
pub fn wmGeometry(w: Widget, geometry: []const u8) Error!void {
    return w.run(calls.wm_geometry, types.Geometry{ .geometry = geometry });
}
/// The state of the window (`wm state`).
pub fn wmState(w: Widget) Error![]const u8 {
    return w.run(calls.wm_state, .{});
}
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
/// The widget and each widget under it, as a Tcl list (`ztk::tree`).
pub fn widgetTree(w: Widget) Error![]const u8 {
    return w.run(calls.widget_tree, .{});
}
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
pub fn classes(w: Widget) Error![]const u8 {
    return w.run(calls.classes, .{});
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
pub fn entryIcursor(w: Widget, index: []const u8) Error!void {
    return w.run(calls.entry_icursor, types.IndexArg{ .index = index });
}

/// Selects the characters of an entry from first up to last (selection range).
pub fn entrySelect(w: Widget, first: []const u8, last: []const u8) Error!void {
    return w.run(calls.entry_select, types.Range{ .first = first, .last = last });
}

/// Clears the selection of an entry (selection clear).
pub fn entrySelectClear(w: Widget) Error!void {
    return w.run(calls.entry_select_clear, {});
}

/// Makes an item of a canvas, such as a rectangle at the coordinates 10 10 80 40, and gives its id (create).
pub fn canvasCreateItem(w: Widget, o: types.CanvasItem) Error![]const u8 {
    return w.run(calls.canvas_create_item, o);
}

/// Sets the coordinates of an item of a canvas, as a Tcl list (coords).
pub fn canvasCoords(w: Widget, item: []const u8, coords: []const u8) Error!void {
    return w.run(calls.canvas_coords, types.ItemCoords{ .item = item, .coords = coords });
}

/// Sets an option of an item of a canvas, such as -fill and red (itemconfigure).
pub fn canvasItemconfigure(w: Widget, item: []const u8, option: []const u8, value: []const u8) Error!void {
    return w.run(calls.canvas_itemconfigure, types.ItemOption{ .item = item, .option = option, .value = value });
}

/// The value of an option of an item of a canvas, such as -fill (itemcget).
pub fn canvasItemcget(w: Widget, item: []const u8, option: []const u8) Error![]const u8 {
    return w.run(calls.canvas_itemcget, types.ItemLookup{ .item = item, .option = option });
}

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
pub fn treeviewSelection(w: Widget) Error![]const u8 {
    return w.run(calls.treeview_selection, {});
}

/// Selects the items of a treeview, a Tcl list (selection set).
pub fn treeviewSelect(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_select, types.Item{ .item = item });
}

/// Opens the parents of an item of a treeview and scrolls to it (see).
pub fn treeviewSee(w: Widget, item: []const u8) Error!void {
    return w.run(calls.treeview_see, types.Item{ .item = item });
}

/// The index of the value of a combobox in its values, or -1 (current).
pub fn comboboxCurrent(w: Widget) Error!i64 {
    return w.run(calls.combobox_current, {});
}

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

/// Adds a child widget as a pane of a panedwindow (add).
pub fn paneAdd(w: Widget, child: Widget) Error!void {
    return w.run(calls.pane_add, types.Child{ .child = child });
}
