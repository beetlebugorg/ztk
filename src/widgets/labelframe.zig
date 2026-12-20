//! The labelframe class: a frame with a title. The modern theme draws the
//! title above the box of the frame, in the part `::label`, and the box
//! below it. The title adds its height to the top inset of the frame, so
//! `grid`, `pack`, and `place` keep the content below it. The first letter
//! of `-labelanchor` is the side of the title: `n` above the box, `s`
//! below it, `w` at its left, and `e` at its right. The rest is the place
//! along that side: `nw`, `n`, and `ne` the left, the center, and the
//! right; `wn`, `w`, and `ws` the top, the center, and the bottom.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const layout = @import("../layout.zig");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const style_mod = @import("../style.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;

pub const anchor_words = [_][]const u8{ "e", "en", "es", "n", "ne", "nw", "s", "se", "sw", "w", "wn", "ws" };

/// The options of `wish` 8.6.16 for `labelframe`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width, .classic = "2" },
    .{ .name = "-class", .db_name = "class", .db_class = "Class", .type = .string, .default = "Labelframe", .create_only = true },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkDefaultFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-labelanchor", .db_name = "labelAnchor", .db_class = "LabelAnchor", .type = .word, .default = "nw", .words = &anchor_words },
    .{ .name = "-labelwidget", .db_name = "labelWidget", .db_class = "LabelWidget", .type = .string, .allow_empty = true, .check = options.checkLabelWidget },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "groove", .from_style = true },
    .{ .name = "-text", .db_name = "text", .db_class = "Text", .type = .string, .allow_empty = true },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background, .allow_empty = true },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-colormap", .db_name = "colormap", .db_class = "Colormap", .type = .string, .allow_empty = true, .create_only = true },
    .{ .name = "-container", .db_name = "container", .db_class = "Container", .type = .boolean, .default = "0", .create_only = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "0" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "0", .from_style = true, .style_prop = .focus_ring },
    .{ .name = "-padx", .db_name = "padX", .db_class = "Pad", .type = .pixels, .default = "0", .from_style = true, .style_prop = .padx },
    .{ .name = "-pady", .db_name = "padY", .db_class = "Pad", .type = .pixels, .default = "0", .from_style = true, .style_prop = .pady },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    .{ .name = "-visual", .db_name = "visual", .db_class = "Visual", .type = .string, .allow_empty = true, .create_only = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "0" },
};

pub const class: widget.Class = .{ .command = "labelframe", .tk_class = "Labelframe", .role = "group", .specs = &specs, .configured = configured, .measure = measure, .req_floor = reqFloor, .paint = paintFrame, .extra_insets = extraInsets, .arrange_extra = arrangeLabel, .deinit = deinit };

fn text(w: *const Widget) []const u8 {
    const s = options.get(w, "-text");
    return if (s.set) s.text else "";
}

fn labelStyle(w: *Widget) style_mod.Style {
    w.app.ensureStyle(w);
    var st = w.app.styles.compute(w, "label", &w.style, w.app.env);
    // A -font or -foreground of the script is the font and the color of the title.
    const f = options.get(w, "-font");
    if (f.set) if (@import("../fontcmd.zig").parse(w.app, f.text, st.font)) |d| {
        st.font = d;
    };
    const c = options.get(w, "-foreground");
    if (c.set and c.value == .color) st.color = c.value.color;
    return st;
}

/// The gap between the title and the border along the side, as
/// LABELMARGIN of tkFrame.c.
const label_margin: i32 = 4;

/// The size of the title: labelReqWidth and labelReqHeight of
/// FrameWorldChanged (generic/tkFrame.c, tag core-8-6-16). The title is
/// the widget of `-labelwidget`, which asks for its own size, else the
/// text with the insets of the part `::label` (in the classic theme
/// 1 pixel at each side, LABELSPACING in Tk). Zero with no title.
fn titleSize(w: *Widget) geom.Size {
    const lw = labelWidget(w);
    if (lw == null and text(w).len == 0) return .{ .w = 0, .h = 0 };
    if (lw) |c| return c.req;
    const st = labelStyle(w);
    const ins = paint.insets(&st);
    const ts = paint.textSize(w.app, text(w), st.font);
    return .{ .w = ts.w + ins.horizontal(), .h = ts.h + ins.vertical() };
}

/// The highlight width and the border width of the frame, in pixels.
fn hlBw(w: *Widget) struct { hl: i32, bw: i32 } {
    w.app.ensureStyle(w);
    const h = options.get(w, "-highlightthickness").value;
    var bw: i32 = 0;
    for (w.style.border_width) |v| bw = @max(bw, paint.ceilPx(v));
    return .{ .hl = if (h == .pixels) @max(h.pixels, 0) else 0, .bw = bw };
}

/// The room along the side that the title keeps from the corner: padding
/// of ComputeFrameGeometry (generic/tkFrame.c): the highlight width, and
/// with a border, the border width and LABELMARGIN.
fn alongPad(w: *Widget) i32 {
    const v = hlBw(w);
    return v.hl + if (v.bw > 0) v.bw + label_margin else 0;
}

// ---- The widget of -labelwidget ----
//
// As in Tk (LabelframePlaceContent of generic/ttk/ttkFrame.c, tag
// core-8-6-16), the labelframe is the geometry
// manager of its label widget: `winfo manager` gives `labelframe`, the
// widget goes in the place of the text, and the frame forgets it when
// another manager takes it or when it is deleted.

pub const label_manager: layout.Manager = .{
    .name = "labelframe",
    .measure = noop,
    .arrange = noop,
    .forget = forgetLabel,
    .release = noop,
    .container_of = frameOf,
};

fn noop(_: *Widget) void {}

fn frameOf(c: *const Widget) ?*Widget {
    return @ptrCast(@alignCast(c.manager_data orelse return null));
}

/// The widget of `-labelwidget` that the frame manages, or null.
pub fn labelWidget(w: *const Widget) ?*Widget {
    const name = options.get(w, "-labelwidget").text;
    if (name.len == 0) return null;
    const c = w.app.find(name) orelse return null;
    if (c.manager != &label_manager or frameOf(c) != w) return null;
    return c;
}

/// Another manager takes the label widget, or it is deleted: the frame
/// lets it go and clears its `-labelwidget`.
fn forgetLabel(c: *Widget) void {
    const f = frameOf(c) orelse return;
    c.manager = null;
    c.manager_data = null;
    if (!f.alive()) return;
    options.setOne(f, f.app.it, options.index(f, "-labelwidget"), "", .{ .style = false, .measure = true, .layout = true, .paint = true }) catch {};
}

/// Manages the widget of `-labelwidget` after a change of the option, and
/// lets go of the one before.
fn setLabel(w: *Widget) void {
    const name = options.get(w, "-labelwidget").text;
    const new: ?*Widget = if (name.len > 0) w.app.find(name) else null;
    var vi = w.app.widgets.valueIterator();
    while (vi.next()) |cp| {
        const c = cp.*;
        if (c == new or c.manager != &label_manager or frameOf(c) != w) continue;
        c.manager = null;
        c.manager_data = null;
        layout.setMapped(c, false);
    }
    if (new) |c| if (c.manager != &label_manager or frameOf(c) != w) {
        if (c.manager) |m| m.forget(c);
        c.manager = &label_manager;
        c.manager_data = w;
        raiseAbove(c, w);
    };
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// Puts the label widget just above the frame, or above the ancestor of
/// the frame that is its sibling, in the stacking order, as
/// RaiseLabelWidget of ttkFrame.c does.
fn raiseAbove(c: *Widget, w: *Widget) void {
    const parent = c.parent orelse return;
    var sib: ?*Widget = w;
    while (sib) |x| : (sib = x.parent) if (x.parent == parent) break;
    const s = sib orelse return;
    if (s == c) return;
    const list = &parent.children;
    const from = std.mem.indexOfScalar(*Widget, list.items, c) orelse return;
    _ = list.orderedRemove(from);
    const k = std.mem.indexOfScalar(*Widget, list.items, s).?;
    list.insertAssumeCapacity(k + 1, c);
}

/// Places the label widget in the band of the title.
fn arrangeLabel(w: *Widget) void {
    const c = labelWidget(w) orelse return;
    const r = titleRect(w, c.req);
    _ = layout.setGeomIn(w, c, .{ .x = w.geom.x + r.x, .y = w.geom.y + r.y, .w = r.w, .h = r.h }, w.mapped);
}

fn deinit(w: *Widget) void {
    const c = labelWidget(w) orelse return;
    c.manager = null;
    c.manager_data = null;
    layout.setMapped(c, false);
}

/// The place of a title of size `size` in the frame, by `-labelanchor`.
/// A widget of `-labelwidget` follows ComputeFrameGeometry (generic/
/// tkFrame.c): it sits `hl` from the edge across the side, and
/// `alongPad` from the corner along it.
fn titleRect(w: *Widget, size: geom.Size) geom.Rect {
    const ts = titleSize(w);
    const gw = w.geom.w;
    const gh = w.geom.h;
    const word = anchorWord(w);
    const band: geom.Rect = switch (word[0]) {
        's' => .{ .x = 0, .y = gh - ts.h, .w = gw, .h = ts.h },
        'w' => .{ .x = 0, .y = 0, .w = ts.w, .h = gh },
        'e' => .{ .x = gw - ts.w, .y = 0, .w = ts.w, .h = gh },
        else => .{ .x = 0, .y = 0, .w = gw, .h = ts.h },
    };
    const hb = hlBw(w);
    const ap = alongPad(w);
    const inner: geom.Rect = switch (word[0]) {
        'w', 'e' => .{ .x = band.x + hb.hl, .y = band.y + ap, .w = band.w - 2 * hb.hl, .h = band.h - 2 * ap },
        else => .{ .x = band.x + ap, .y = band.y + hb.hl, .w = band.w - 2 * ap, .h = band.h - 2 * hb.hl },
    };
    const along: u8 = if (word.len > 1) word[1] else 'c';
    var r: geom.Rect = .{ .x = inner.x, .y = inner.y, .w = size.w, .h = size.h };
    switch (word[0]) {
        'w', 'e' => r.y = switch (along) {
            'n' => inner.y,
            's' => inner.y + inner.h - size.h,
            else => inner.y + @divTrunc(inner.h - size.h, 2),
        },
        else => r.x = switch (along) {
            'w' => inner.x,
            'e' => inner.x + inner.w - size.w,
            else => inner.x + @divTrunc(inner.w - size.w, 2),
        },
    }
    return r;
}

/// The word of `-labelanchor`.
fn anchorWord(w: *const Widget) []const u8 {
    const v = options.get(w, "-labelanchor").value;
    return if (v == .word) anchor_words[v.word] else "nw";
}

/// The side of the box with the title: the first letter of the anchor.
fn side(w: *const Widget) u8 {
    return anchorWord(w)[0];
}

/// The title sits on the border, so the border width counts in its band.
fn extraInsets(w: *Widget) geom.Insets {
    // The widget of -labelwidget takes its own size on its side and
    // shares the room of the border (place.test 13.1).
    if (labelWidget(w)) |lw| {
        const bs = w.style.border_width;
        const own = lw.req;
        return switch (side(w)) {
            's' => .{ .bottom = @max(own.h - @as(i32, @intFromFloat(@ceil(bs[2]))), 0) },
            'w' => .{ .left = @max(own.w - @as(i32, @intFromFloat(@ceil(bs[3]))), 0) },
            'e' => .{ .right = @max(own.w - @as(i32, @intFromFloat(@ceil(bs[1]))), 0) },
            else => .{ .top = @max(own.h - @as(i32, @intFromFloat(@ceil(bs[0]))), 0) },
        };
    }
    // A text label keeps its whole box on its side: the ztk look puts the
    // text box beside the border. Tk (ComputeFrameGeometry in tkFrame.c)
    // takes the border from the label size for text too; the look differs.
    const ts = titleSize(w);
    w.app.ensureStyle(w);
    const bw = w.style.border_width;
    return switch (side(w)) {
        's' => .{ .bottom = @max(ts.h - paint.ceilPx(bw[2]), 0) },
        'w' => .{ .left = @max(ts.w - paint.ceilPx(bw[3]), 0) },
        'e' => .{ .right = @max(ts.w - paint.ceilPx(bw[1]), 0) },
        else => .{ .top = @max(ts.h - paint.ceilPx(bw[0]), 0) },
    };
}

fn measure(w: *Widget) geom.Size {
    const wd = options.get(w, "-width").value;
    const ht = options.get(w, "-height").value;
    const size: geom.Size = .{ .w = if (wd == .pixels) wd.pixels else 0, .h = if (ht == .pixels) ht.pixels else 0 };
    if (!@import("../layout.zig").hasContent(w)) return size;
    const fl = floor(w);
    return .{ .w = @max(size.w, fl.w), .h = @max(size.h, fl.h) };
}

/// The floor of the request. As in Tk, the least size counts only in the
/// request of a geometry manager: a frame with no content asks for -width
/// and -height.
fn reqFloor(w: *Widget) geom.Size {
    if (!@import("../layout.zig").hasContent(w)) return .{};
    return floor(w);
}

/// The least size of the frame: SetMinimumRequestSize at the end of
/// FrameWorldChanged (generic/tkFrame.c, tag core-8-6-16). The title and
/// twice `alongPad` along its side, and the title and `hl + bw` across.
/// The padx and pady of the style do not count.
fn floor(w: *Widget) geom.Size {
    var ts = titleSize(w);
    if (ts.w == 0 and ts.h == 0) return .{};
    const hb = hlBw(w);
    const pad = 2 * alongPad(w);
    // FrameWorldChanged raises the size across the title to the border
    // width, so a small title keeps room for a thick border.
    switch (side(w)) {
        'w', 'e' => ts.w = @max(ts.w, hb.bw),
        else => ts.h = @max(ts.h, hb.bw),
    }
    return switch (side(w)) {
        'w', 'e' => .{ .w = num.add(ts.w, hb.hl + hb.bw), .h = num.add(ts.h, pad) },
        else => .{ .w = num.add(ts.w, pad), .h = num.add(ts.h, hb.hl + hb.bw) },
    };
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    try @import("frame.zig").checkCreate(w, changed);
    for (changed) |i| {
        if (std.mem.eql(u8, w.class.specs[i].name, "-class")) w.tk_class = w.opts[i].text;
        if (std.mem.eql(u8, w.class.specs[i].name, "-labelwidget")) setLabel(w);
    }
}

fn paintFrame(w: *Widget, b: *scene.Builder) anyerror!void {
    const st = anim.shown(w.app, w);
    const ts = titleSize(w);
    const gw = w.geom.w;
    const gh = w.geom.h;
    const word = anchorWord(w);
    // The box, and the band of the title at its side.
    const box: geom.Rect, const band: geom.Rect = switch (word[0]) {
        's' => .{ .{ .x = 0, .y = 0, .w = gw, .h = gh - ts.h }, .{ .x = 0, .y = gh - ts.h, .w = gw, .h = ts.h } },
        'w' => .{ .{ .x = ts.w, .y = 0, .w = gw - ts.w, .h = gh }, .{ .x = 0, .y = 0, .w = ts.w, .h = gh } },
        'e' => .{ .{ .x = 0, .y = 0, .w = gw - ts.w, .h = gh }, .{ .x = gw - ts.w, .y = 0, .w = ts.w, .h = gh } },
        else => .{ .{ .x = 0, .y = ts.h, .w = gw, .h = gh - ts.h }, .{ .x = 0, .y = 0, .w = gw, .h = ts.h } },
    };
    try paint.styledBox(b, box, st);
    _ = try paint.highlightRing(w, b, st, .{ .x = 0, .y = 0, .w = gw, .h = gh });
    if (ts.h == 0 or labelWidget(w) != null) return;
    const ls = labelStyle(w);
    const ins = paint.insets(&ls);
    var tr: geom.Rect = .{ .x = band.x + ins.left, .y = band.y + ins.top, .w = band.w - ins.horizontal(), .h = band.h - ins.vertical() };
    // The place along the side: the second letter, or the center.
    const along: u8 = if (word.len > 1) word[1] else 'c';
    const anchor: options.Anchor = switch (word[0]) {
        'w', 'e' => blk: {
            const th = ts.h - ins.vertical();
            tr.y = switch (along) {
                'n' => tr.y,
                's' => tr.y + tr.h - th,
                else => tr.y + @divTrunc(tr.h - th, 2),
            };
            tr.h = th;
            break :blk .w;
        },
        else => switch (along) {
            'e' => .e,
            'w' => .w,
            else => .center,
        },
    };
    try paint.label(w, b, tr, text(w), &ls, anchor, .left);
}

pub fn register(app: *App) !void {
    try app.it.register("labelframe", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::labelframe`.
    try app.it.register("tk::labelframe", widget.classCommand(&class));
    try app.classes.put(app.gpa, "labelframe", &class);
}
