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

const anchor_words = [_][]const u8{ "e", "en", "es", "n", "ne", "nw", "s", "se", "sw", "w", "wn", "ws" };

/// The options of `wish` 8.6.16 for `labelframe`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width },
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

pub const class: widget.Class = .{ .command = "labelframe", .tk_class = "Labelframe", .role = "group", .specs = &specs, .configured = configured, .measure = measure, .paint = paintFrame, .extra_insets = extraInsets };

fn text(w: *const Widget) []const u8 {
    const s = options.get(w, "-text");
    return if (s.set) s.text else "";
}

fn labelStyle(w: *Widget) style_mod.Style {
    w.app.ensureStyle(w);
    var st = w.app.styles.compute(w, "label", &w.style, w.app.env);
    // A -font or -foreground of the script is the font and the color of the title.
    const f = options.get(w, "-font");
    if (f.set) if (@import("../text/font.zig").Fonts.parseTk(f.text, st.font, w.app.scaling)) |d| {
        st.font = d;
    };
    const c = options.get(w, "-foreground");
    if (c.set and c.value == .color) st.color = c.value.color;
    return st;
}

/// The size of the title with its insets, or zero with no title.
fn titleSize(w: *Widget) geom.Size {
    if (text(w).len == 0) return .{ .w = 0, .h = 0 };
    const st = labelStyle(w);
    const ins = paint.insets(&st);
    const ts = paint.textSize(w.app, text(w), st.font);
    return .{ .w = ts.w + ins.horizontal(), .h = ts.h + ins.vertical() };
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

fn extraInsets(w: *Widget) geom.Insets {
    const ts = titleSize(w);
    return switch (side(w)) {
        's' => .{ .bottom = ts.h },
        'w' => .{ .left = ts.w },
        'e' => .{ .right = ts.w },
        else => .{ .top = ts.h },
    };
}

fn measure(w: *Widget) geom.Size {
    const wd = options.get(w, "-width").value;
    const ht = options.get(w, "-height").value;
    var size: geom.Size = .{ .w = if (wd == .pixels) wd.pixels else 0, .h = if (ht == .pixels) ht.pixels else 0 };
    // The title fits in the width of a title above or below the box, and
    // in the height of a title at its side.
    if (text(w).len > 0) {
        const ts = titleSize(w);
        switch (side(w)) {
            'w', 'e' => size.h = @max(size.h, num.add(ts.h, paint.insets(&w.style).vertical())),
            else => size.w = @max(size.w, num.add(ts.w, paint.insets(&w.style).horizontal())),
        }
    }
    return size;
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    try @import("frame.zig").checkCreate(w, changed);
    for (changed) |i| {
        if (std.mem.eql(u8, w.class.specs[i].name, "-class")) w.tk_class = w.opts[i].text;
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
    if (ts.h == 0) return;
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
