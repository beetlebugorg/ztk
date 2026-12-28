//! The label class. A label shows text. The text comes from `-text`, or
//! from the global variable of `-textvariable`. A script trace on the
//! variable marks the label for a new measure and paint. The label keeps
//! a copy of the last value of the variable, so a variable that is unset
//! leaves the text as it was. The size is the size of the text plus the
//! border and the padding of the style. With `-textangle` (Tk 9.1) the
//! text turns about its middle, and the size is the box around the
//! turned text. The label keeps its text as `-wraplength` broke it
//! (`Laid`), so a paint of a long text does not measure each word again.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const options = @import("../options.zig");
const varlink = @import("../varlink.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const App = @import("../app.zig").App;
const image_mod = @import("../image.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const Font = @import("../text/font.zig").Font;
const style_mod = @import("../style.zig");
const Spec = options.Spec;
const Widget = widget.Widget;

const state_words = [_][]const u8{ "active", "disabled", "normal" };

/// A subset of the options of `wish`, in the order of `wish`.
/// The words of `-compound`, in the order of the message of `wish`.
pub const compound_words = [_][]const u8{ "bottom", "center", "left", "none", "right", "top" };

pub const specs = [_]Spec{
    .{ .name = "-activebackground", .db_name = "activeBackground", .db_class = "Foreground", .type = .color, .default = "#ececec" },
    .{ .name = "-activeforeground", .db_name = "activeForeground", .db_class = "Background", .type = .color, .default = "#000000", .allow_empty = true },
    .{ .name = "-anchor", .db_name = "anchor", .db_class = "Anchor", .type = .anchor, .default = "center" },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-bitmap", .db_name = "bitmap", .db_class = "Bitmap", .type = .bitmap, .allow_empty = true },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width, .classic = "1" },
    .{ .name = "-compound", .db_name = "compound", .db_class = "Compound", .type = .word, .default = "none", .words = &compound_words },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-disabledforeground", .db_name = "disabledForeground", .db_class = "DisabledForeground", .type = .color, .default = "#a3a3a3", .allow_empty = true },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkDefaultFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .int, .default = "0" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "0", .from_style = true, .style_prop = .focus_ring },
    .{ .name = "-image", .db_name = "image", .db_class = "Image", .type = .image, .allow_empty = true },
    .{ .name = "-justify", .db_name = "justify", .db_class = "Justify", .type = .justify, .default = "center" },
    .{ .name = "-padx", .db_name = "padX", .db_class = "Pad", .type = .pixels, .default = "0", .from_style = true, .style_prop = .padx, .classic = "1" },
    .{ .name = "-pady", .db_name = "padY", .db_class = "Pad", .type = .pixels, .default = "0", .from_style = true, .style_prop = .pady, .classic = "1" },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat", .from_style = true },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .state, .default = "normal", .words = &state_words },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    // ztk: parts of the text in the look of a CSS part (ztk#631).
    .{ .name = "-spans", .db_name = "spans", .db_class = "Spans", .type = .string, .allow_empty = true, .extra = true, .check = checkSpans },
    .{ .name = "-text", .db_name = "text", .db_class = "Text", .type = .string, .allow_empty = true },
    // Tk 9.1: the turn of the text in degrees, anticlockwise.
    .{ .name = "-textangle", .db_name = "textangle", .db_class = "Angle", .type = .double, .default = "0.0", .extra = true, .listed9 = true },
    .{ .name = "-textvariable", .db_name = "textVariable", .db_class = "Variable", .type = .variable, .allow_empty = true },
    .{ .name = "-underline", .db_name = "underline", .db_class = "Underline", .type = .int, .default = "-1", .default9 = "" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .int, .default = "0" },
    .{ .name = "-wraplength", .db_name = "wrapLength", .db_class = "WrapLength", .type = .pixels, .default = "0" },
};

pub const class: widget.Class = .{
    .command = "label",
    .tk_class = "Label",
    .role = "label",
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .configured = configured,
    .retrace = retrace,
    .trace_command = trace_command,
    .traced_var = tracedVar,
    .variable_text = variableText,
    .measure = measure,
    .paint = paintLabel,
};

pub const trace_command = "::ztk::priv::textvar";

/// The name of the variable that the label traces, or empty.
pub fn tracedVar(w: *const Widget) []const u8 {
    return dataOf(w).var_name;
}

/// The value of `-text` while a `-textvariable` supplies it.
pub fn variableText(w: *const Widget) ?[]const u8 {
    const d = dataOf(w);
    return if (d.var_name.len > 0) d.shown else null;
}

/// The data of a label.
pub const Data = struct {
    /// The name of the traced variable, or empty.
    var_name: []u8 = &.{},
    /// The last value of the variable.
    shown: []u8 = &.{},
    /// A button is armed by a press and invoked by the release.
    armed: bool = false,
    /// The binding of <Enter> put the pointer in the button, and no
    /// <Leave> took it out: a release there invokes it, as in Tk, also
    /// after the events of `event generate`.
    inside: bool = false,
    /// The data of a class that builds on the label, for example the checkbutton. That class frees it.
    ext: ?*anyopaque = null,
    /// The text with the breaks of `-wraplength`, from its last use.
    laid: ?Laid = null,
};

/// A text with its line breaks and all that they depend on. A use with
/// another text, font, width, or set of faces makes a new one, so no
/// change of an option or of the theme has to clear it.
const Laid = struct {
    /// The text with no breaks, a copy.
    src: []u8,
    /// The font for the measures. A font lives as long as `Fonts`.
    font: *const Font,
    /// `Fonts.face_serial` before the measures.
    faces: u64,
    limit: i32,
    /// For a message that took `limit` from its `-aspect`: that aspect.
    /// Else 0.
    aspect: i32 = 0,
    text: []u8,
    /// The size of `text`.
    size: geom.Size,

    fn free(l: *const Laid, gpa: std.mem.Allocator) void {
        gpa.free(l.src);
        gpa.free(l.text);
    }
};

pub fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

pub fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

pub fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = dataOf(w);
    gpa.free(d.var_name);
    gpa.free(d.shown);
    if (d.laid) |*l| l.free(gpa);
    gpa.destroy(d);
    w.data = null;
}

/// Removes the trace when the widget is deleted. A new widget with the
/// same path adds a trace with the same text, so the removal cannot wait.
pub fn teardown(w: *Widget) void {
    const d = dataOf(w);
    removeTrace(w, d);
    w.app.gpa.free(d.var_name);
    d.var_name = &.{};
}

fn traceWords(w: *const Widget, d: *const Data, verb: []const u8) [6]ztcl.Value {
    const a = w.app.it.alloc();
    const script = widget.traceScript(a, trace_command, w.path);
    // A `ttk` widget also sees the unset: it shows empty text then, as
    // VarTraceProc of Ttk_TraceVariable (ttkTrace.c) does with TCL_TRACE_UNSETS.
    const ops: []const u8 = if (w.class.ttk) "write unset" else varlink.ops;
    return .{ .{ .str = "trace" }, .{ .str = verb }, .{ .str = "variable" }, .{ .str = d.var_name }, .{ .str = ops }, .{ .str = script } };
}

fn removeTrace(w: *Widget, d: *Data) void {
    if (d.var_name.len == 0) return;
    const words = traceWords(w, d, "remove");
    _ = w.app.callTrace(&words) catch {};
}

fn textOption(w: *const Widget) []const u8 {
    const s = options.get(w, "-text");
    return if (s.set) s.text else "";
}

/// The text that the label shows.
pub fn text(w: *const Widget) []const u8 {
    const d = dataOf(w);
    return if (d.var_name.len > 0) d.shown else textOption(w);
}

/// Shows empty text and sets `-text` to it, as TextVariableChanged
/// (ttkButton.c) does for a variable that has no value.
fn clearText(w: *Widget, d: *Data) !void {
    const gpa = w.app.gpa;
    const copy = try gpa.dupe(u8, "");
    gpa.free(d.shown);
    d.shown = copy;
    if (options.maybe(w, "-text") != null) try options.store(w, options.index(w, "-text"), "", .{ .text = "" });
}

fn readVariable(w: *Widget, d: *Data) void {
    const it = w.app.it;
    const gpa = w.app.gpa;
    // A read trace can delete the widget and free `var_name`.
    const name = it.alloc().dupe(u8, d.var_name) catch return;
    const v = (it.getVarOpt(name) catch null) orelse return;
    const s = it.str(v) catch return;
    const copy = gpa.dupe(u8, s) catch return;
    gpa.free(d.shown);
    d.shown = copy;
}

/// Adds the trace again after a compact of the interpreter.
pub fn retrace(w: *Widget) void {
    const d = dataOf(w);
    if (d.var_name.len == 0) return;
    const rm = traceWords(w, d, "remove");
    _ = w.app.callTrace(&rm) catch {};
    const add = traceWords(w, d, "add");
    _ = w.app.callTrace(&add) catch {};
}

pub fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const app = w.app;
    const d = dataOf(w);
    for (changed) |i| {
        // A variable trace of an earlier option can delete the widget.
        if (w.life == .dead) return;
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-default")) {
            // The default button of a dialog: `:default` in a sheet.
            const on = std.mem.eql(u8, w.opts[i].text, "active");
            if (on != w.state.default_button) {
                w.state.default_button = on;
                w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
            }
        } else if (std.mem.eql(u8, name, "-state")) {
            w.state.disabled = w.opts[i].value == .word and w.opts[i].value.word == 1;
            // The state `active` shows the hover colors.
            const active = w.opts[i].value == .word and w.opts[i].value.word == 0;
            w.state.hover = active or app.dispatch.hover == w;
        } else if (std.mem.eql(u8, name, "-textvariable")) {
            const gpa = app.gpa;
            // Tk reads the variable in the global namespace, whatever the caller is.
            const new_name: []u8 = if (w.opts[i].text.len > 0) try widget.globalVar(gpa, w.opts[i].text) else &.{};
            defer if (new_name.len > 0) gpa.free(new_name);
            if (!std.mem.eql(u8, new_name, d.var_name)) {
                removeTrace(w, d);
                gpa.free(d.var_name);
                d.var_name = &.{};
                if (new_name.len > 0) {
                    d.var_name = try gpa.dupe(u8, new_name);
                    // A variable that does not exist gets the text of `-text`.
                    const it = app.it;
                    // Each step below can run a trace that deletes the widget.
                    // A read trace that fails counts as a missing variable, as in
                    // Tk: the app can link a variable before it defines its trace.
                    const missing = (it.getVarOpt(new_name) catch null) == null;
                    if (w.life == .dead) return;
                    // The interpreter keeps the value: a copy in its memory,
                    // so the value lives after the widget frees its options.
                    // A `ttk` widget leaves a missing variable as it is and shows `-text`.
                    if (missing and !w.class.ttk) try varlink.write(w, new_name, textOption(w));
                    if (w.life == .dead) return;
                    // BasePostConfigure (ttkButton.c) runs TextVariableChanged: a missing
                    // variable gives the empty text, and `-text` becomes empty.
                    if (missing and w.class.ttk) try clearText(w, d);
                    readVariable(w, d);
                    if (w.life == .dead) return;
                    const words = traceWords(w, d, "add");
                    _ = try app.callTrace(&words);
                }
            }
        }
    }
}

/// The photo of the option `name`, for a class that has the option.
pub fn photoNamed(w: *const Widget, comptime name: []const u8) ?*const image_mod.Photo {
    const slot = options.maybe(w, name) orelse return null;
    if (!slot.set or slot.text.len == 0) return null;
    return w.app.images.find(options.imageName(w, slot.text));
}

/// The photo of `-image`.
fn photoOf(w: *const Widget) ?*const image_mod.Photo {
    return photoNamed(w, "-image");
}

const bitmaps = @import("../canvas/bitmaps.zig");

/// The bitmap of `-bitmap`, when the widget has no `-image`: a built-in
/// bitmap of Tk, or an `@file` bitmap that the application read.
pub fn bitmapOf(w: *const Widget) ?*const bitmaps.Bitmap {
    if (photoOf(w) != null) return null;
    const slot = options.maybe(w, "-bitmap") orelse return null;
    if (!slot.set or slot.text.len == 0) return null;
    return @import("../canvas/create.zig").findBitmap(w.app, slot.text);
}

/// Draws the 1 bits of a bitmap in `color`, one box for each run of a row.
/// The 0 bits stay the background of the widget, as in Tk.
pub fn drawBitmap(b: *scene.Builder, bm: *const bitmaps.Bitmap, x: i32, y: i32, color: geom.Color, opacity: f32) !void {
    const stride = (bm.w + 7) / 8;
    var row: u32 = 0;
    while (row < bm.h) : (row += 1) {
        var col: u32 = 0;
        while (col < bm.w) {
            if (!bitOn(bm, stride, row, col)) {
                col += 1;
                continue;
            }
            var end = col + 1;
            while (end < bm.w and bitOn(bm, stride, row, end)) end += 1;
            try b.box(.{ .x = x + @as(i32, @intCast(col)), .y = y + @as(i32, @intCast(row)), .w = @intCast(end - col), .h = 1 }, .{ .fill = color, .opacity = opacity });
            col = end;
        }
    }
}

fn bitOn(bm: *const bitmaps.Bitmap, stride: u32, row: u32, col: u32) bool {
    return (bm.bits[row * stride + col / 8] >> @intCast(col % 8)) & 1 == 1;
}

const Compound = enum { none, text, image, center, top, bottom, left, right };

fn compoundOf(w: *const Widget) Compound {
    const slot = options.maybe(w, "-compound") orelse return .none;
    return std.meta.stringToEnum(Compound, slot.text) orelse .none;
}

/// The space between the image and the text of `-compound`.
const image_gap = 4;

/// The size of the image and the text together, and the size of each one.
pub fn contentSize(w: *Widget, st: *const style_mod.Style) struct { all: geom.Size, img: geom.Size, txt: geom.Size, show_text: bool, show_image: bool } {
    const app = w.app;
    const shown_size = wrapped(w, st).size;
    var txt = shown_size;
    var wd = options.get(w, "-width").value;
    const ht = options.get(w, "-height").value;
    // The `-width` of a `ttk` widget is a string, as in Tk.
    if (wd == .text) wd = if (std.fmt.parseInt(i64, std.mem.trim(u8, wd.text, " "), 10)) |n| .{ .int = n } else |_| .none;
    if (wd == .int and wd.int > 0) txt.w = num.px(@min(wd.int, 10000) * paint.zeroWidth(app, st.font));
    // A negative `-width` of a `ttk` widget is a minimum.
    if (w.class.ttk and wd == .int and wd.int < 0) txt.w = @max(txt.w, num.px(@min(-wd.int, 10000) * paint.zeroWidth(app, st.font)));
    if (ht == .int and ht.int > 0) txt.h = num.px(@min(ht.int, 10000) * paint.lineHeight(app, st.font));
    const img: geom.Size = if (photoOf(w)) |ph|
        .{ .w = @intCast(@min(ph.logicalWidth(), 10000)), .h = @intCast(@min(ph.logicalHeight(), 10000)) }
    else if (bitmapOf(w)) |bm|
        .{ .w = @intCast(bm.w), .h = @intCast(bm.h) }
    else
        return .{ .all = txt, .img = .{}, .txt = txt, .show_text = true, .show_image = false };
    const c = compoundOf(w);
    // Beside an image the `-width` and the `-height` of a classic widget
    // are pixels of both together, and `measure` has them.
    if (!w.class.ttk and c != .text) txt = shown_size;
    return switch (c) {
        .none, .image => .{ .all = img, .img = img, .txt = txt, .show_text = false, .show_image = true },
        .text => .{ .all = txt, .img = img, .txt = txt, .show_text = true, .show_image = false },
        .center => .{ .all = .{ .w = @max(img.w, txt.w), .h = @max(img.h, txt.h) }, .img = img, .txt = txt, .show_text = true, .show_image = true },
        .top, .bottom => .{ .all = .{ .w = @max(img.w, txt.w), .h = img.h + image_gap + txt.h }, .img = img, .txt = txt, .show_text = true, .show_image = true },
        .left, .right => .{ .all = .{ .w = img.w + image_gap + txt.w, .h = @max(img.h, txt.h) }, .img = img, .txt = txt, .show_text = true, .show_image = true },
    };
}

/// The value of an option as `cget` gives it, with the value of the
/// theme for an option that the script did not set.
fn shownOpt(w: *Widget, name: []const u8) []const u8 {
    for (w.class.specs, 0..) |sp, i| {
        if (std.mem.eql(u8, sp.name, name)) return options.textOf(w, w.app.it, i) catch "";
    }
    return "";
}

/// The value in pixels of a pixel option as `cget` gives it, or 0.
fn pixelOpt(w: *Widget, name: []const u8) i32 {
    return @max(options.parsePixels(shownOpt(w, name), 1) orelse 0, 0);
}

/// The size of a classic label, button, checkbutton, radiobutton, or
/// menubutton that shows only an image or a bitmap, by the rules of Tk
/// on X11 that unixButton.test checks: `-padx` and `-pady` do not count,
/// a `-width` or a `-height` above 0 is in pixels, and the border and the
/// highlight count with each relief. A button has one
/// more pixel on each side, and 5 more when `-default` is not `disabled`.
/// On Windows a check or radio button has one more pixel, and a button
/// one more only when `-default` is not `disabled`.
/// The indicator of a check or radio button comes in `check.measure`.
pub fn imageOnlySize(w: *Widget, img: geom.Size) ?geom.Size {
    if (w.class.ttk) return null;
    const cmd = w.class.command;
    const eql = std.mem.eql;
    const is_button = eql(u8, cmd, "button");
    if (!is_button and !eql(u8, cmd, "checkbutton") and !eql(u8, cmd, "radiobutton") and !eql(u8, cmd, "label") and !eql(u8, cmd, "menubutton")) return null;
    var side = pixelOpt(w, "-borderwidth") + pixelOpt(w, "-highlightthickness");
    if (eql(u8, @import("../wm.zig").windowingOf(w.app), "win32")) {
        // Tk on Windows (winButton.test): `-default` adds no space around
        // the image of a button, and a check or radio button has one more
        // pixel on each side.
        if (eql(u8, cmd, "checkbutton") or eql(u8, cmd, "radiobutton")) side += 1;
    } else if (is_button) {
        side += 1;
        const d = shownOpt(w, "-default");
        if (d.len > 0 and !eql(u8, d, "disabled")) side += 5;
    }
    // With an image or a bitmap, `-width` and `-height` are pixels, as in Tk.
    var sz = img;
    const wd = options.get(w, "-width").value;
    const ht = options.get(w, "-height").value;
    if (wd == .int and wd.int > 0) sz.w = @intCast(@min(wd.int, 10000));
    if (ht == .int and ht.int > 0) sz.h = @intCast(@min(ht.int, 10000));
    return .{ .w = num.add(sz.w, 2 * side), .h = num.add(sz.h, 2 * side) };
}

pub fn measure(w: *Widget) geom.Size {
    const app = w.app;
    app.ensureStyle(w);
    const st = &w.style;
    const cs = contentSize(w, st);
    if (cs.show_image and !cs.show_text) {
        if (imageOnlySize(w, cs.img)) |sz| return sz;
    }
    const deg = textAngle(w);
    var size = if (deg != 0 and cs.show_text and !cs.show_image) paint.turnedSize(cs.all, deg) else cs.all;
    // With an image and a text, `-width` and `-height` are pixels, as in Tk.
    if (!w.class.ttk and cs.show_image and cs.show_text) {
        const wd = options.get(w, "-width").value;
        const ht = options.get(w, "-height").value;
        if (wd == .int and wd.int > 0) size.w = @intCast(@min(wd.int, 10000));
        if (ht == .int and ht.int > 0) size.h = @intCast(@min(ht.int, 10000));
    }
    const ins = paint.insets(st);
    // The ring of a -highlightthickness of the script is outside the box, as in Tk.
    const hl = 2 * paint.highlightWidth(w);
    return .{
        .w = @max(num.add(size.w, ins.horizontal() + hl), st.min_width),
        .h = @max(num.add(size.h, ins.vertical() + hl), st.min_height),
    };
}

pub fn paintLabel(w: *Widget, b: *scene.Builder) anyerror!void {
    const st = anim.shown(w.app, w);
    const inner = try paint.highlightRing(w, b, st, .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
    try paint.boxIn(w, b, st, inner);
    const hl = paint.highlightWidth(w);
    const content = paint.contentRect(w, st).inset(.{ .top = hl, .right = hl, .bottom = hl, .left = hl });
    const an = options.get(w, "-anchor").value;
    const ju = options.get(w, "-justify").value;
    // An empty `-anchor` or `-justify` of a ttk widget (Tk 9.1) takes the
    // place of the ttk label element: west and left.
    const anchor: options.Anchor = if (an == .anchor) an.anchor else if (w.class.ttk) .w else .center;
    const justify: options.Justify = if (ju == .justify) ju.justify else if (w.class.ttk) .left else .center;
    const deg = textAngle(w);
    if (deg != 0 and !contentSize(w, st).show_image) {
        const shown_text = wrapped(w, st);
        return paint.labelTurned(w, b, content, shown_text.text, st, anchor, justify, deg);
    }
    try paintContent(w, b, content, st, anchor, justify, photoOf(w));
}

/// The turn of the text in degrees from 0 to 360 (`-textangle` of Tk
/// 9.1, in each release of ztk), or 0 with no option or an empty value.
pub fn textAngle(w: *const Widget) f64 {
    const i = for (w.class.specs, 0..) |sp, k| {
        if (std.mem.eql(u8, sp.name, "-textangle")) break k;
    } else return 0;
    const o = w.opts[i];
    const v: f64 = switch (o.value) {
        .double => |d| d,
        else => std.fmt.parseFloat(f64, std.mem.trim(u8, o.text, " ")) catch 0,
    };
    if (!std.math.isFinite(v)) return 0;
    return @mod(v, 360);
}

/// Draws the image and the text of a label in `rect`. The block of the
/// image and the text goes to `anchor`, and each part has its place in it.
pub fn paintContent(w: *Widget, b: *scene.Builder, rect: geom.Rect, st: *const style_mod.Style, anchor: options.Anchor, justify: options.Justify, photo: ?*const image_mod.Photo) !void {
    const cs = contentSize(w, st);
    const shown_text = wrapped(w, st);
    var span_buf: [max_spans]paint.TextSpan = undefined;
    const spans = spansOf(w, st, shown_text.text, &span_buf);
    if (!cs.show_image) return paint.labelSpans(w, b, rect, shown_text.text, shown_text.size, st, anchor, justify, paint.underlineOf(w), spans);
    const blk = anchored(rect, cs.all, anchor);
    const c = compoundOf(w);
    var img_at: geom.Rect = .{ .x = blk.x + @divTrunc(blk.w - cs.img.w, 2), .y = blk.y + @divTrunc(blk.h - cs.img.h, 2), .w = cs.img.w, .h = cs.img.h };
    var txt_at: geom.Rect = .{ .x = blk.x, .y = blk.y, .w = blk.w, .h = blk.h };
    switch (c) {
        .top => {
            img_at.y = blk.y;
            txt_at = .{ .x = blk.x, .y = blk.y + cs.img.h + image_gap, .w = blk.w, .h = cs.txt.h };
        },
        .bottom => {
            img_at.y = blk.y + blk.h - cs.img.h;
            txt_at = .{ .x = blk.x, .y = blk.y, .w = blk.w, .h = cs.txt.h };
        },
        .left => {
            img_at.x = blk.x;
            txt_at = .{ .x = blk.x + cs.img.w + image_gap, .y = blk.y, .w = cs.txt.w, .h = blk.h };
        },
        .right => {
            img_at.x = blk.x + blk.w - cs.img.w;
            txt_at = .{ .x = blk.x, .y = blk.y, .w = cs.txt.w, .h = blk.h };
        },
        else => {},
    }
    if (photo) |ph| {
        try drawImage(b, w.app.atlas, ph, img_at.x, img_at.y, st.opacity, st.color);
    } else if (bitmapOf(w)) |bm| try drawBitmap(b, bm, img_at.x, img_at.y, st.color, st.opacity);
    if (cs.show_text) try paint.labelSpans(w, b, txt_at, shown_text.text, shown_text.size, st, .center, justify, paint.underlineOf(w), spans);
}

/// The most spans that a label draws; the rest draw as plain text.
pub const max_spans = 64;

/// The words of a value of `-spans` as a Tcl list, in `a`, or null when
/// the value is not a list of groups of a start, an end, and a part.
fn spanWords(a: std.mem.Allocator, value: []const u8) ?[]const ztcl.Value {
    const words = ztcl.value.parseList(a, value) catch return null;
    if (words.len % 3 != 0) return null;
    for (words, 0..) |v, n| {
        const word = v.str;
        const ok = if (n % 3 == 2) partName(word) else if (std.fmt.parseInt(i64, std.mem.trim(u8, word, " \t"), 10)) |x| x >= 0 else |_| false;
        if (!ok) return null;
    }
    return words;
}

/// Checks a value of `-spans`: a list of groups of three words, a start,
/// an end, and the name of a part.
pub fn checkSpans(w: *const Widget, it: *ztcl.Interp, value: []const u8) ztcl.Error!void {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    if (spanWords(arena.allocator(), value) == null) return it.failCode("TK VALUE SPANS", "bad span list \"{s}\": must be start end part ?start end part ...?", .{value});
}

/// Whether `word` is the name of a CSS part: letters, digits, `-`, and `_`.
fn partName(word: []const u8) bool {
    if (word.len == 0 or std.ascii.isDigit(word[0])) return false;
    for (word) |c| if (!(std.ascii.isAlphanumeric(c) or c == '-' or c == '_')) return false;
    return true;
}

/// The index in `shown` of the code point `k` of `orig`, where `shown` is
/// `orig` with line breaks put in and the spaces at a break taken out
/// (`paint.wrapText`). A code point that went away maps to the next one
/// that stays.
fn shownIndex(orig: []const u8, shown: []const u8, k: i64) i64 {
    if (orig.ptr == shown.ptr) return k;
    var o: usize = 0;
    var s: usize = 0;
    var n: i64 = 0;
    var out: i64 = 0;
    while (n < k and o < orig.len) {
        const ol = std.unicode.utf8ByteSequenceLength(orig[o]) catch 1;
        if (s < shown.len and std.mem.eql(u8, orig[o..@min(o + ol, orig.len)], shown[s..@min(s + ol, shown.len)])) {
            s += ol;
            out += 1;
            o += ol;
            n += 1;
        } else if (s < shown.len and shown[s] == '\n') {
            s += 1;
            out += 1;
        } else {
            o += ol;
            n += 1;
        }
    }
    // A break that the wrap put in before code point k.
    while (s < shown.len and shown[s] == '\n' and (o >= orig.len or orig[o] != '\n')) {
        s += 1;
        out += 1;
    }
    return out +| (k - n);
}

/// The spans of `-spans` of `w` on the text `shown`, each with the style
/// of its part on the style `st` of the label. A class with no `-spans`
/// has none.
pub fn spansOf(w: *Widget, st: *const style_mod.Style, shown: []const u8, buf: []paint.TextSpan) []const paint.TextSpan {
    const slot = options.maybe(w, "-spans") orelse return &.{};
    if (slot.text.len == 0) return &.{};
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const words = spanWords(arena.allocator(), slot.text) orelse return &.{};
    const orig = text(w);
    var n: usize = 0;
    var k: usize = 0;
    while (k + 3 <= words.len and n < buf.len) : (k += 3) {
        const start = std.fmt.parseInt(i64, std.mem.trim(u8, words[k].str, " \t"), 10) catch continue;
        const end = std.fmt.parseInt(i64, std.mem.trim(u8, words[k + 1].str, " \t"), 10) catch continue;
        if (end <= start) continue;
        buf[n] = .{ .start = shownIndex(orig, shown, start), .end = shownIndex(orig, shown, end), .style = w.app.styles.compute(w, words[k + 2].str, st, w.app.env) };
        n += 1;
    }
    return buf[0..n];
}

/// The text of the widget with a line break where a line gets longer
/// than `-wraplength`, and its size. With no `-wraplength`, the text is
/// the text of the widget. The text belongs to the label, and is good
/// until the next call or the next change of the label.
pub fn wrapped(w: *const Widget, st: *const style_mod.Style) struct { text: []const u8, size: geom.Size } {
    const app = w.app;
    const t = text(w);
    const limit: i32 = if (options.maybe(w, "-wraplength")) |slot| switch (slot.value) {
        .pixels => |p| p,
        .int => |n| @intCast(std.math.clamp(n, 0, 1 << 20)),
        else => 0,
    } else 0;
    if (limit > 0) if (laidOut(w, t, st, limit) catch null) |l| return .{ .text = l.text, .size = l.size };
    return .{ .text = t, .size = paint.textSize(app, t, st.font) };
}

/// The kept line breaks of the label, made again when `t`, the font, the
/// faces, or `limit` differ. Null with no font.
fn laidOut(w: *const Widget, t: []const u8, st: *const style_mod.Style, limit: i32) !?*const Laid {
    const app = w.app;
    const gpa = app.gpa;
    const d = dataOf(w);
    const font = paint.measureFont(app, st.font) orelse return null;
    // A measure can read a new face. The number from before it does not
    // match at the next use, which then breaks the lines again.
    const faces = app.fonts.face_serial;
    if (d.laid) |*l| if (l.font == font and l.faces == faces and l.limit == limit and std.mem.eql(u8, l.src, t)) return l;
    const src = try gpa.dupe(u8, t);
    errdefer gpa.free(src);
    const out = try paint.wrapText(app, gpa, t, st.font, limit);
    if (d.laid) |*l| l.free(gpa);
    d.laid = .{ .src = src, .font = font, .faces = faces, .limit = limit, .text = out, .size = paint.textSize(app, out, st.font) };
    return &d.laid.?;
}

/// The kept lines of a message at most `limit` wide, joined with newlines,
/// and their size. A message measures and paints with the same lines, so
/// it breaks a long text one time for both. Null with no font.
/// `aspect` is the `-aspect` that gave `limit`, or 0 for a `-width`.
pub fn laidLines(w: *const Widget, t: []const u8, st: *const style_mod.Style, limit: i32, aspect: i32) !?*const Laid {
    const app = w.app;
    const gpa = app.gpa;
    const d = dataOf(w);
    const font = paint.measureFont(app, st.font) orelse return null;
    // The number from before the measures, as in `laidOut`.
    const faces = app.fonts.face_serial;
    if (d.laid) |*l| if (l.font == font and l.faces == faces and l.limit == limit and l.aspect == aspect and std.mem.eql(u8, l.src, t)) return l;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const lines = try paint.wrapLines(app, arena.allocator(), t, st.font, limit);
    const size = paint.linesSize(app, lines, st.font);
    const src = try gpa.dupe(u8, t);
    errdefer gpa.free(src);
    const out = try std.mem.join(gpa, "\n", lines);
    if (d.laid) |*l| l.free(gpa);
    d.laid = .{ .src = src, .font = font, .faces = faces, .limit = limit, .aspect = aspect, .text = out, .size = size };
    return &d.laid.?;
}

/// The line width that the kept lines of a message got from `aspect`, when
/// the text and the font are still the same. A message looks for that width
/// with up to 24 wraps of its text, so it asks here first.
pub fn laidLimit(w: *const Widget, t: []const u8, st: *const style_mod.Style, aspect: i32) ?i32 {
    const l = &(dataOf(w).laid orelse return null);
    const font = paint.measureFont(w.app, st.font) orelse return null;
    if (aspect == 0 or l.aspect != aspect or l.font != font or l.faces != w.app.fonts.face_serial) return null;
    return if (std.mem.eql(u8, l.src, t)) l.limit else null;
}

/// A rectangle of a size at an anchor in a rectangle.
fn anchored(r: geom.Rect, size: geom.Size, anchor: options.Anchor) geom.Rect {
    const dx = r.w - size.w;
    const dy = r.h - size.h;
    const x = switch (anchor) {
        .w, .nw, .sw => r.x,
        .e, .ne, .se => r.x + dx,
        else => r.x + @divTrunc(dx, 2),
    };
    const y = switch (anchor) {
        .n, .nw, .ne => r.y,
        .s, .sw, .se => r.y + dy,
        else => r.y + @divTrunc(dy, 2),
    };
    return .{ .x = x, .y = y, .w = size.w, .h = size.h };
}

/// Draws an image at its size in logical pixels: an icon in its own
/// color or in `color`, the color of the text of the widget, and a photo
/// or a bitmap in its pixels.
pub fn drawImage(b: *scene.Builder, atlas: *Atlas, ph: *const image_mod.Photo, x: i32, y: i32, opacity: f32, color: geom.Color) !void {
    if (ph.icon != null) return @import("../icon.zig").paint(b, ph, x, y, color, opacity);
    return drawPhoto(b, atlas, ph, x, y, opacity);
}

/// Draws a photo at its size in logical pixels. The pixels go in the
/// image page of the atlas once for each version, and the photo is one
/// image quad, or tiles of the page for a photo larger than the page
/// (`scene.Builder.imageTiles`). When the other images of the frame leave
/// no room for its tiles, the photo is boxes of runs of pixels.
pub fn drawPhoto(b: *scene.Builder, atlas: *Atlas, ph: *const image_mod.Photo, x: i32, y: i32, opacity: f32) !void {
    if (ph.width == 0 or ph.height == 0) return;
    const key = (@as(u64, ph.serial) << 32) | ph.version;
    const r: geom.Rect = .{ .x = x, .y = y, .w = @intCast(ph.logicalWidth()), .h = @intCast(ph.logicalHeight()) };
    if (try b.imageTiles(atlas, .{ .key = key, .width = ph.width, .height = ph.height, .rgba = ph.pixels }, b.deviceRect(r), opacity, false)) return;
    // One box for each logical pixel: a photo of a density above 1 gives
    // the first pixel of each block of pixels.
    const dn: u32 = ph.density;
    const lw = ph.logicalWidth();
    var row: u32 = 0;
    while (row < ph.logicalHeight()) : (row += 1) {
        const prow = @as(usize, @min(row * dn, ph.height - 1)) * ph.width;
        var col: u32 = 0;
        while (col < lw) {
            const px = ph.pixels[(prow + @min(col * dn, ph.width - 1)) * 4 ..][0..4];
            var end = col + 1;
            while (end < lw and std.mem.eql(u8, ph.pixels[(prow + @min(end * dn, ph.width - 1)) * 4 ..][0..4], px)) end += 1;
            if (px[3] > 0) try b.box(.{ .x = x + @as(i32, @intCast(col)), .y = y + @as(i32, @intCast(row)), .w = @intCast(end - col), .h = 1 }, .{ .fill = .{ .r = px[0], .g = px[1], .b = px[2], .a = px[3] }, .opacity = opacity });
            col = end;
        }
    }
}

/// `::ztk::priv::textvar path`: the variable of a label changed.
pub fn cmdTextvar(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return ztcl.Value.empty;
    const w = app.find(try it.str(argv[1])) orelse return ztcl.Value.empty;
    if (w.class.traced_var != tracedVar) return ztcl.Value.empty;
    const d = dataOf(w);
    if (!w.class.ttk and varlink.isUnset(it, argv)) {
        // Tk makes the variable again, with the text that the label shows.
        varlink.revive(w, d.var_name, trace_command);
        if (w.life != .alive or app.closing) return ztcl.Value.empty;
        const name = it.alloc().dupe(u8, d.var_name) catch return ztcl.Value.empty;
        const shown = it.alloc().dupe(u8, d.shown) catch return ztcl.Value.empty;
        varlink.write(w, name, shown) catch {};
        return ztcl.Value.empty;
    }
    readVariable(w, d);
    // A `ttk` widget shows empty text for a variable that is unset, and
    // traces it again: Tcl drops the traces of an unset variable, and
    // VarTraceProc of Ttk_TraceVariable (ttkTrace.c) adds the trace on
    // TCL_TRACE_DESTROYED.
    if (w.class.ttk and d.var_name.len > 0 and (it.getVarOpt(d.var_name) catch null) == null) {
        clearText(w, d) catch {};
        const add = traceWords(w, d, "add");
        _ = app.callTrace(&add) catch {};
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return ztcl.Value.empty;
}
