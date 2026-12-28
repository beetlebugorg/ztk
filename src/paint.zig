//! Painting helpers for the widget classes. `box` adds the shadow, the
//! background, the border, and the focus outline of a widget from its
//! computed style. `label` adds lines of text in a rectangle with an
//! anchor and a justification. A line is positioned by its measured width
//! at the scale 1, so the layout does not depend on the scale of the
//! window. `textSize` gives the size of lines of text for `measure`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const num = @import("base/num.zig");
const geom = @import("base/geom.zig");
const scene = @import("scene.zig");
const options = @import("options.zig");
const style_mod = @import("style.zig");
const font_mod = @import("text/font.zig");
const shape = @import("text/shape.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Style = style_mod.Style;

pub fn ceilPx(v: f32) i32 {
    return num.pxCeil(@max(v, 0));
}

/// The half of a logical pixel that `@divTrunc(space, 2)` drops when it
/// puts a line box in the middle of `space`: 0.5 for an odd space, -0.5
/// for an odd negative one, else 0. A lift less this rest puts the
/// capitals in the middle on the device pixels of a scale of 2 or more.
pub fn centerRest(space: i32) f32 {
    return @as(f32, @floatFromInt(space)) / 2 - @as(f32, @floatFromInt(@divTrunc(space, 2)));
}

/// The border and the padding as insets, rounded up to whole pixels.
pub fn insets(style: *const Style) geom.Insets {
    return .{
        .top = ceilPx(style.border_width[0]) + style.padding.top,
        .right = ceilPx(style.border_width[1]) + style.padding.right,
        .bottom = ceilPx(style.border_width[2]) + style.padding.bottom,
        .left = ceilPx(style.border_width[3]) + style.padding.left,
    };
}

/// The space inside the border and the padding.
pub fn contentRect(w: *const Widget, style: *const Style) geom.Rect {
    const r: geom.Rect = .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h };
    return r.inset(insets(style));
}

/// How far the shadow and the outline reach outside the box, in whole pixels.
pub fn overflow(style: *const Style) i32 {
    var n: f32 = 0;
    if (style.outline_width > 0 and style.outline_color.a > 0) n = @max(n, style.outline_offset + style.outline_width);
    if (style.shadow) |sh| {
        if (sh.color.a > 0 and !sh.inset) n = @max(n, @max(@abs(sh.dx), @abs(sh.dy)) + sh.blur + @max(sh.spread, 0));
    }
    n = @max(n, style.flare);
    return ceilPx(n);
}

/// How far the widget paints outside its box: its own shadow and outline,
/// and those of its parts.
pub fn reach(w: *Widget, style: *const Style) i32 {
    const own = overflow(style);
    const f = w.class.part_overflow orelse return own;
    return @max(own, f(w));
}

/// The corner radii in logical pixels. A negative number is a percentage of the smaller side.
fn radii(w: *const Widget, style: *const Style) [4]f32 {
    var out: [4]f32 = undefined;
    const side: f32 = @floatFromInt(@min(w.geom.w, w.geom.h));
    for (style.radius, 0..) |r, i| out[i] = if (r < 0) side * (-r) / 100 else r;
    return out;
}

/// The light and the dark shade of a 3D border on a background, as
/// `TkpGetShadows` of Tk on X11 computes them.
pub fn shades(bg: geom.Color) [2]geom.Color {
    const r: u32 = bg.r;
    const g: u32 = bg.g;
    const bl: u32 = bg.b;
    if (r * r / 2 + g * g + bl * bl * 28 / 100 < 255 * 255 / 20) {
        // A very dark background: Tk mixes toward white for both shades.
        return .{
            .{ .r = @intCast((255 + 3 * r) / 4), .g = @intCast((255 + 3 * g) / 4), .b = @intCast((255 + 3 * bl) / 4), .a = 255 },
            .{ .r = @intCast((255 + r) / 2), .g = @intCast((255 + g) / 2), .b = @intCast((255 + bl) / 2), .a = 255 },
        };
    }
    const light = struct {
        fn f(c: u32) u8 {
            return @intCast(@min(255, @max(c * 14 / 10, (255 + c) / 2)));
        }
    }.f;
    return .{
        .{ .r = light(r), .g = light(g), .b = light(bl), .a = 255 },
        .{ .r = @intCast(r * 60 / 100), .g = @intCast(g * 60 / 100), .b = @intCast(bl * 60 / 100), .a = 255 },
    };
}

/// The fill of a box and a solid border of widths `bw`. A gradient of
/// more than two stops is one box for each pair of stops, each with a
/// window of the gradient line (#753). Each box has the border widths,
/// so its fill stays inside the border, and only the first draws the
/// border.
fn fill(b: *scene.Builder, r: geom.Rect, style: *const Style, rad: [4]f32, bw: [4]f32) !void {
    const n = style.grad_n;
    if (n < 2) {
        try b.box(r, .{ .fill = style.background, .fill2 = style.background2, .gradient_angle_deg = style.gradient_angle_deg, .border = bw, .border_color = style.border_color, .radii = rad, .smooth = style.corner_smooth, .step = style.corner_step, .opacity = style.opacity });
        return;
    }
    const s = style.grad_stops[0..n];
    var last: usize = 0;
    for (0..n - 1) |i| {
        if (s[i + 1].offset > s[i].offset) last = i;
    }
    var first = true;
    for (0..n - 1) |i| {
        // A hard stop: two stops at one offset have no part between them.
        if (!(s[i + 1].offset > s[i].offset)) continue;
        const clear: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        try b.box(r, .{
            .fill = s[i].color,
            .fill2 = s[i + 1].color,
            .gradient_angle_deg = style.gradient_angle_deg,
            .border = bw,
            .border_color = if (first) style.border_color else clear,
            .radii = rad,
            .smooth = style.corner_smooth,
            .step = style.corner_step,
            .opacity = style.opacity,
            .window = .{ s[i].offset, s[i + 1].offset, if (i == last) 1 else 0 },
        });
        first = false;
    }
}

/// The fill and the border of a box. A relief other than `solid` with
/// square corners draws the border as four strips in two shades. The
/// CSS styles `dashed`, `dotted`, and `double` draw strips in the border
/// color: dashes of 3 widths with gaps of 2 widths, square dots of one
/// width with gaps of one width, and two lines of a third of the width.
/// `none` draws no border. A box with round corners draws these solid.
fn fillAndBorder(b: *scene.Builder, r: geom.Rect, style: *const Style, rad: [4]f32) !void {
    const bw = style.border_width;
    const square = rad[0] == 0 and rad[1] == 0 and rad[2] == 0 and rad[3] == 0;
    if (style.relief == .solid or !square or (bw[0] <= 0 and bw[1] <= 0 and bw[2] <= 0 and bw[3] <= 0)) {
        try fill(b, r, style, rad, bw);
        return;
    }
    try fill(b, r, style, rad, .{ 0, 0, 0, 0 });
    switch (style.relief) {
        .none => return,
        .dashed, .dotted, .double => return cssLines(b, r, style),
        else => {},
    }
    // The shades come from the background, as Tk computes them from the color of the 3D border,
    // which is the -background of the widget. A border color of the theme is darker than the
    // background, and its two shades were two dark grays: `raised` and `sunken` looked the same
    // (ztk#821). With no opaque background, the border color is the base.
    const base = if (style.background.a == 255) style.background else if (style.border_color.a > 0) style.border_color else style.background;
    const sh = shades(base);
    const t = ceilPx(bw[0]);
    const ri = ceilPx(bw[1]);
    const bo = ceilPx(bw[2]);
    const le = ceilPx(bw[3]);
    switch (style.relief) {
        .raised => try bevel(b, r, .{ t, ri, bo, le }, sh[0], sh[1], style.opacity),
        .sunken => try bevel(b, r, .{ t, ri, bo, le }, sh[1], sh[0], style.opacity),
        .groove, .ridge => {
            const outer: [4]i32 = .{ @divTrunc(t + 1, 2), @divTrunc(ri + 1, 2), @divTrunc(bo + 1, 2), @divTrunc(le + 1, 2) };
            const a = if (style.relief == .groove) sh[1] else sh[0];
            const c = if (style.relief == .groove) sh[0] else sh[1];
            try bevel(b, r, outer, a, c, style.opacity);
            const inner: geom.Rect = .{ .x = r.x + outer[3], .y = r.y + outer[0], .w = r.w - outer[1] - outer[3], .h = r.h - outer[0] - outer[2] };
            try bevel(b, inner, .{ t - outer[0], ri - outer[1], bo - outer[2], le - outer[3] }, c, a, style.opacity);
        },
        .solid, .dashed, .dotted, .double, .none => {},
    }
}

/// The border of `dashed`, `dotted`, and `double`, as strips in the
/// border color. Each side runs the full length of the box; a dash that
/// would pass the end of a side is cut there.
fn cssLines(b: *scene.Builder, r: geom.Rect, style: *const Style) !void {
    const o = style.opacity;
    const c = style.border_color;
    const w: [4]i32 = .{ ceilPx(style.border_width[0]), ceilPx(style.border_width[1]), ceilPx(style.border_width[2]), ceilPx(style.border_width[3]) };
    // The strip of each side: top, right, bottom, left.
    const sides = [4]geom.Rect{
        .{ .x = r.x, .y = r.y, .w = r.w, .h = w[0] },
        .{ .x = r.x + r.w - w[1], .y = r.y, .w = w[1], .h = r.h },
        .{ .x = r.x, .y = r.y + r.h - w[2], .w = r.w, .h = w[2] },
        .{ .x = r.x, .y = r.y, .w = w[3], .h = r.h },
    };
    for (sides, 0..) |s, i| {
        const t = w[i];
        if (t <= 0) continue;
        const across = i == 0 or i == 2;
        if (style.relief == .double) {
            const line = @max(@divTrunc(t, 3), 1);
            if (t < 3) {
                try b.box(s, .{ .fill = c, .opacity = o });
                continue;
            }
            var a = s;
            var z = s;
            if (across) {
                a.h = line;
                z.h = line;
                z.y = s.y + s.h - line;
            } else {
                a.w = line;
                z.w = line;
                z.x = s.x + s.w - line;
            }
            try b.box(a, .{ .fill = c, .opacity = o });
            try b.box(z, .{ .fill = c, .opacity = o });
            continue;
        }
        const on: i32 = if (style.relief == .dashed) 3 * t else t;
        const off: i32 = if (style.relief == .dashed) 2 * t else t;
        const len = if (across) s.w else s.h;
        var p: i32 = 0;
        while (p < len) : (p += on + off) {
            const n = @min(on, len - p);
            const seg: geom.Rect = if (across) .{ .x = s.x + p, .y = s.y, .w = n, .h = s.h } else .{ .x = s.x, .y = s.y + p, .w = s.w, .h = n };
            try b.box(seg, .{ .fill = c, .opacity = o });
        }
    }
}

/// Four strips: the top and the left in `tl`, the bottom and the right in `br`.
fn bevel(b: *scene.Builder, r: geom.Rect, w: [4]i32, tl: geom.Color, br: geom.Color, opacity: f32) !void {
    const o = opacity;
    if (w[0] > 0) try b.box(.{ .x = r.x, .y = r.y, .w = r.w, .h = w[0] }, .{ .fill = tl, .opacity = o });
    if (w[3] > 0) try b.box(.{ .x = r.x, .y = r.y + w[0], .w = w[3], .h = r.h - w[0] }, .{ .fill = tl, .opacity = o });
    if (w[2] > 0) try b.box(.{ .x = r.x + w[3], .y = r.y + r.h - w[2], .w = r.w - w[3], .h = w[2] }, .{ .fill = br, .opacity = o });
    if (w[1] > 0) try b.box(.{ .x = r.x + r.w - w[1], .y = r.y + w[0], .w = w[1], .h = r.h - w[0] - w[2] }, .{ .fill = br, .opacity = o });
}

/// Adds the shadow, the background, the border, and the focus outline.
pub fn box(w: *const Widget, b: *scene.Builder, style: *const Style) !void {
    try boxIn(w, b, style, .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
}

/// The ring of -highlightthickness of a classic widget, as Tk draws it: the outer pixels of the widget in -highlightcolor with
/// the focus, else in -highlightbackground (#763). Gives the rect inside
/// the ring, for the box. A ttk widget, a width of 0, and the default
/// width draw no ring.
pub fn highlightRing(w: *const Widget, b: *scene.Builder, st: *const Style, r: geom.Rect) !geom.Rect {
    const n = highlightWidth(w);
    if (n <= 0 or r.w <= 2 * n or r.h <= 2 * n) return r;
    const name = if (w.state.focus) "-highlightcolor" else "-highlightbackground";
    const c = optSlot(w, name) orelse return r;
    if (c.value != .color) return r;
    const ln: Style = .{ .background = c.value.color, .opacity = st.opacity };
    try styledBox(b, .{ .x = r.x, .y = r.y, .w = r.w, .h = n }, &ln);
    try styledBox(b, .{ .x = r.x, .y = r.y + r.h - n, .w = r.w, .h = n }, &ln);
    try styledBox(b, .{ .x = r.x, .y = r.y + n, .w = n, .h = r.h - 2 * n }, &ln);
    try styledBox(b, .{ .x = r.x + r.w - n, .y = r.y + n, .w = n, .h = r.h - 2 * n }, &ln);
    return r.inset(.{ .top = n, .right = n, .bottom = n, .left = n });
}

/// The width of the ring of `highlightRing`: a -highlightthickness that
/// the script set on a classic widget, else 0. A value equal to the
/// default draws no ring unless the script set a color of the ring. The theme draws the
/// focus ring of the default.
pub fn highlightWidth(w: *const Widget) i32 {
    if (w.class.ttk) return 0;
    const t = optSlot(w, "-highlightthickness") orelse return 0;
    if (t.value != .pixels or !t.set) return 0;
    // A thickness equal to the default with the colors of the default
    // is the look of the theme; a color of the script asks for the ring
    // of Tk, as with `-highlightthickness 2` when the theme has 2.
    if (!options.differsFromDefault(w, "-highlightthickness") and
        !options.differsFromDefault(w, "-highlightbackground") and
        !options.differsFromDefault(w, "-highlightcolor")) return 0;
    return @max(t.value.pixels, 0);
}

/// The slot of an option, or null when the class does not have it.
fn optSlot(w: *const Widget, name: []const u8) ?*const options.Slot {
    for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return &w.opts[i];
    return null;
}

/// `box` in the rectangle `r` of the widget, such as the box inside the
/// margin of a combobox.
pub fn boxIn(w: *const Widget, b: *scene.Builder, style: *const Style, r: geom.Rect) !void {
    const rad = radii(w, style);
    if (style.shadow) |sh0| {
        var sh = sh0;
        sh.smooth = style.corner_smooth;
        sh.step = style.corner_step;
        if (!sh.inset) try b.shadow(r, rad, sh);
    }
    if (style.backdrop != .none and b.materials) {
        // The material of the system shows in place of the background:
        // the background is the look of a backend with no materials.
        try b.hole(r, rad, style.backdrop);
        var st = style.*;
        st.background = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        st.background2 = null;
        try fillAndBorder(b, r, &st, rad);
    } else try fillAndBorder(b, r, style, rad);
    if (style.shadow) |sh0| {
        var sh = sh0;
        sh.smooth = style.corner_smooth;
        sh.step = style.corner_step;
        if (sh.inset) try b.insetShadow(r, rad, style.border_width, sh);
    }
    try flares(b, r, style);
    try outlineIn(w, b, style, r);
}

/// The two flares of `corner-flare` at the bottom corners of the box `r`.
/// The surface below has its edge `off` above the bottom of the box. Each
/// flare is a quarter circle of radius F, tangent to the side of the box
/// and to the edge of the surface, with three bands around one center: a
/// spread shadow of the box (the ring) from F - spread to F, the side
/// border from F to F + border, and the background past it. The bands are
/// exact offsets of one curve, so the ring and the line stay parallel.
fn flares(b: *scene.Builder, r: geom.Rect, style: *const Style) !void {
    const f = style.flare;
    if (f <= 0) return;
    const fx: f32 = @floatFromInt(r.x);
    const fy: f32 = @floatFromInt(r.y);
    const fw: f32 = @floatFromInt(r.w);
    const fh: f32 = @floatFromInt(r.h);
    for ([_]bool{ false, true }) |right| {
        if (!right and style.flare_no_left) continue;
        const bw = if (right) style.border_width[1] else style.border_width[3];
        const off = if (style.flare_off < 0) bw else style.flare_off;
        const ys = fy + fh - off;
        const side = if (right) fx + fw else fx;
        const cx = if (right) side + f else side - f;
        const c: [2]f32 = .{ cx, ys - f };
        const x0 = if (right) side - bw else cx;
        const band: geom.Rect = .{
            .x = @intFromFloat(@floor(x0)),
            .y = @intFromFloat(@floor(ys - f)),
            .w = @intFromFloat(@ceil(f + bw)),
            .h = @intFromFloat(@ceil(f + bw)),
        };
        if (style.shadow) |sh| if (!sh.inset and sh.spread > 0 and sh.blur == 0) {
            try b.flareBand(band, c, f - sh.spread, f, sh.color);
        };
        if (bw > 0) try b.flareBand(band, c, f, f + bw, style.border_color);
        try b.flareBand(band, c, f + bw, -1, style.background);
    }
}

/// True when the style draws a focus outline.
pub fn hasOutline(style: *const Style) bool {
    return style.outline_width > 0 and style.outline_color.a > 0;
}

/// The color of the focus of a widget, also while it shows none: a theme
/// has its ring clear at rest. A field of some themes shows its focus with
/// its border alone.
pub fn focusColor(w: *const Widget) geom.Color {
    if (w.style.outline_color.a > 0) return w.style.outline_color;
    var probe = w.*;
    probe.state.focus = true;
    probe.state.focus_visible = true;
    const parent: ?*const Style = if (w.parent) |p| &p.style else null;
    const st = w.app.styles.compute(&probe, null, parent, w.app.env);
    return if (st.outline_color.a > 0) st.outline_color else st.border_color;
}

/// How far the outer edge of the outline is outside the box, in whole
/// pixels. It is negative for a ring inside the box: `outline-offset: -4px`
/// with a width of 2.
fn outlineGrow(style: *const Style) i32 {
    return num.pxCeil(style.outline_offset + style.outline_width);
}

/// Adds the focus outline of the widget, around its box, at the offset
/// of the builder.
pub fn outline(w: *const Widget, b: *scene.Builder, style: *const Style) !void {
    try outlineIn(w, b, style, .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
}

fn outlineIn(w: *const Widget, b: *scene.Builder, style: *const Style, r: geom.Rect) !void {
    if (!hasOutline(style)) return;
    const rad = radii(w, style);
    const grow = outlineGrow(style);
    var rr: [4]f32 = undefined;
    for (rad, 0..) |v, i| rr[i] = @max(v + @as(f32, @floatFromInt(grow)), 0);
    const ow = style.outline_width;
    try b.box(.{ .x = r.x - grow, .y = r.y - grow, .w = r.w + 2 * grow, .h = r.h + 2 * grow }, .{
        .border = .{ ow, ow, ow, ow },
        .border_color = style.outline_color,
        .radii = rr,
        .smooth = style.corner_smooth,
        .step = style.corner_step,
        .opacity = style.opacity,
        .outside = true,
    });
}

/// The font at the scale 1, for measures that do not depend on the window.
pub fn measureFont(app: *App, desc: font_mod.FontDesc) ?*font_mod.Font {
    return app.fonts.get(desc, 1) catch null;
}

/// The ascent, the descent, and the line height of a font, in logical pixels.
pub fn fontMetrics(app: *App, desc: font_mod.FontDesc) font_mod.Metrics {
    const font = measureFont(app, desc) orelse return .{ .ascent = 0, .descent = 0, .line_height = 0 };
    return font_mod.Fonts.metrics(font);
}

/// The x offset before each character of one line of text and after the
/// last one, in logical pixels from one shape at the scale 1.
pub fn charXs(app: *App, a: std.mem.Allocator, text: []const u8, desc: font_mod.FontDesc) ![]f32 {
    var n: usize = 0;
    for (text) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    const out = try a.alloc(f32, n + 1);
    const font = measureFont(app, desc) orelse {
        @memset(out, 0);
        return out;
    };
    // The cache of shaped lines: a text widget measures the lines in its
    // window at each paint, and a scroll keeps most of them (ztk#2321).
    const run = try shape.cached(&app.fonts, font, text);
    // A run with right-to-left glyphs has its glyphs in the order of the
    // screen: each character advances by the width of its box, so the
    // offsets grow in the order of the text (ztk#1036).
    if (hasRtl(run.glyphs)) {
        const boxes = try boxesOf(a, text, n, run.glyphs, run.end_x, font.scale);
        out[0] = 0;
        for (boxes, 0..) |bx, i| out[i + 1] = out[i] + (bx.r - bx.l);
        return out;
    }
    // One glyph for each code point, in the order of the text.
    const k = @min(run.glyphs.len, n);
    for (run.glyphs[0..k], 0..) |g, i| out[i] = g.x / font.scale;
    for (out[k..]) |*x| x.* = run.end_x / font.scale;
    return out;
}

/// The box of a character on the screen: its left and right edges in
/// logical pixels from the start of the text, and its direction.
pub const CharBox = struct { l: f32, r: f32, rtl: bool = false };

/// The box on the screen of each character of one line of text, from
/// one shape at the scale 1. In text with a right-to-left run the boxes
/// are in the order of the text but their places follow the screen, so
/// the box of the first Hebrew letter of a word is at its right end.
pub fn charBoxes(app: *App, a: std.mem.Allocator, text: []const u8, desc: font_mod.FontDesc) ![]CharBox {
    var n: usize = 0;
    for (text) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    const font = measureFont(app, desc) orelse {
        const out = try a.alloc(CharBox, n);
        @memset(out, .{ .l = 0, .r = 0 });
        return out;
    };
    const run = try shape.cached(&app.fonts, font, text);
    return boxesOf(a, text, n, run.glyphs, run.end_x, font.scale);
}

fn hasRtl(glyphs: []const shape.Glyph) bool {
    for (glyphs) |g| if (g.rtl) return true;
    return false;
}

/// The boxes of the `n` characters of `text` from its glyphs in the
/// order of the screen. A glyph spans from its x to the x of the next
/// glyph. A character with no glyph of its own (a mark of a cluster)
/// has an empty box at the trailing edge of the character before it.
fn boxesOf(a: std.mem.Allocator, text: []const u8, n: usize, glyphs: []const shape.Glyph, end_x: f32, scale: f32) ![]CharBox {
    const out = try a.alloc(CharBox, n);
    const seen = try a.alloc(bool, n);
    defer a.free(seen);
    @memset(seen, false);
    // The index of the character of each byte that starts one.
    const char_of = try a.alloc(u32, text.len + 1);
    defer a.free(char_of);
    var ci: u32 = 0;
    for (text, 0..) |c, b| {
        if (c & 0xC0 != 0x80 and b > 0) ci += 1;
        char_of[b] = ci;
    }
    char_of[text.len] = @intCast(n);
    for (glyphs, 0..) |g, k| {
        if (g.cluster >= text.len) continue;
        const i = char_of[g.cluster];
        if (i >= n) continue;
        const l = g.x / scale;
        const r = (if (k + 1 < glyphs.len) glyphs[k + 1].x else end_x) / scale;
        const lo = @min(l, r);
        const hi = @max(l, r);
        if (seen[i]) {
            out[i].l = @min(out[i].l, lo);
            out[i].r = @max(out[i].r, hi);
        } else {
            out[i] = .{ .l = lo, .r = hi, .rtl = g.rtl };
            seen[i] = true;
        }
    }
    var prev: CharBox = .{ .l = 0, .r = 0 };
    for (out, seen) |*bx, ok| {
        if (!ok) {
            const edge = if (prev.rtl) prev.l else prev.r;
            bx.* = .{ .l = edge, .r = edge, .rtl = prev.rtl };
        }
        prev = bx.*;
    }
    return out;
}

/// Draws one line of text with its baseline at `baseline`.
pub fn textAt(app: *App, b: *scene.Builder, x: i32, baseline: i32, text: []const u8, desc: font_mod.FontDesc, color: geom.Color) !void {
    return textAtFrac(app, b, x, 0, baseline, text, desc, color);
}

/// `textAt` with the text `dx` logical pixels to the right, a fraction of
/// a pixel too.
pub fn textAtFrac(app: *App, b: *scene.Builder, x: i32, dx: f32, baseline: i32, text: []const u8, desc: font_mod.FontDesc, color: geom.Color) !void {
    if (text.len == 0) return;
    const pfont = try app.fonts.get(desc, b.scale);
    const run = try shape.cached(&app.fonts, pfont, text);
    try b.textPlaced(app.atlas, &run, x, baseline, dx, 0, color);
}

/// The distance between two tab stops: eight times the width of "0",
/// as in Tk.
fn tabWidth(app: *App, font: *font_mod.Font) i32 {
    return @max(1, 8 * shape.measure(&app.fonts, font, "0"));
}

/// The width of one line of text. A tab moves to the next tab stop.
/// The spaces at the end of the line have no width.
fn lineWidth(app: *App, font: *font_mod.Font, line_in: []const u8) i32 {
    return lineAdvance(app, font, std.mem.trimEnd(u8, line_in, " "));
}

/// The width of a line with each of its spaces, also the trailing ones.
fn lineAdvance(app: *App, font: *font_mod.Font, line: []const u8) i32 {
    if (std.mem.indexOfScalar(u8, line, '\t') == null) return shape.measure(&app.fonts, font, line);
    const tw = tabWidth(app, font);
    var x: i32 = 0;
    var parts = std.mem.splitScalar(u8, line, '\t');
    var first = true;
    while (parts.next()) |seg| {
        if (!first) x = @divTrunc(x + tw, tw) * tw;
        first = false;
        x += shape.measure(&app.fonts, font, seg);
    }
    return x;
}

/// The width of the widest line of `text`, with each space: the result
/// of `font measure`, as Tk_TextWidth counts the trailing spaces too.
pub fn textAdvance(app: *App, text: []const u8, desc: font_mod.FontDesc) i32 {
    const font = measureFont(app, desc) orelse return 0;
    var width: i32 = 0;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| width = @max(width, lineAdvance(app, font, line));
    return width;
}

/// The lines of a text of a label or a canvas, as Tk_ComputeTextLayout of
/// Tk divides it: a newline and a carriage return each end a line. A
/// newline at the end starts an empty line, and a carriage return there
/// does not.
pub const TextLines = struct {
    rest: ?[]const u8,

    pub fn next(l: *TextLines) ?[]const u8 {
        const text = l.rest orelse return null;
        const k = std.mem.indexOfAny(u8, text, "\n\r") orelse {
            l.rest = null;
            return text;
        };
        l.rest = if (text[k] == '\r' and k + 1 == text.len) null else text[k + 1 ..];
        return text[0..k];
    }
};

pub fn textLines(text: []const u8) TextLines {
    return .{ .rest = text };
}

test "paint: the lines of a text end at a newline and at a carriage return (ztk#2492)" {
    const t = std.testing;
    // The numbers of lines of wish 8.6.14 and 9.1.0.
    for ([_]struct { []const u8, []const []const u8 }{
        .{ "", &.{""} },
        .{ "ab", &.{"ab"} },
        .{ "a\nb", &.{ "a", "b" } },
        .{ "a\rb", &.{ "a", "b" } },
        .{ "a\r\nb", &.{ "a", "", "b" } },
        .{ "a\n\rb", &.{ "a", "", "b" } },
        .{ "a\n", &.{ "a", "" } },
        .{ "a\r", &.{"a"} },
        .{ "\r", &.{""} },
        .{ "a\r\n", &.{ "a", "", "" } },
        .{ "a\r\r", &.{ "a", "" } },
    }) |c| {
        var it = textLines(c[0]);
        for (c[1]) |line| try t.expectEqualStrings(line, it.next() orelse return error.TooFewLines);
        try t.expectEqual(@as(?[]const u8, null), it.next());
    }
}

/// The size of lines of text in a font. A newline or a carriage return
/// starts a new line (`TextLines`).
pub fn textSize(app: *App, text: []const u8, desc: font_mod.FontDesc) geom.Size {
    const font = measureFont(app, desc) orelse return .{};
    const m = font_mod.Fonts.metrics(font);
    var width: i32 = 0;
    var lines: i64 = 0;
    var it = textLines(text);
    // The spaces at the end of a line count, as in Tk_ComputeTextLayout:
    // a break of `wrapText` has already dropped those of a wrap.
    while (it.next()) |line| {
        width = @max(width, lineAdvance(app, font, line));
        lines += 1;
    }
    return .{ .w = width, .h = num.px(@as(i64, lines) * m.line_height) };
}

/// The text with a line break where a line gets wider than `limit`
/// logical pixels. A break goes at a space when the line has one. A word
/// that is wider than the line breaks after a hyphen of it, or at a
/// zero-width space (U+200B), which goes away there, and else between
/// two characters. As in Tk, a break at a space drops the
/// spaces around it, so a line ends with its last word and the next line
/// starts with its first word, and a break at the end of the text adds
/// no empty line. The caller frees the result with `gpa`.
pub fn wrapText(app: *App, gpa: std.mem.Allocator, text: []const u8, desc: font_mod.FontDesc, limit: i32) ![]u8 {
    const font = measureFont(app, desc) orelse return gpa.dupe(u8, text);
    return wrapTextWith(gpa, text, LineWidths{ .app = app, .font = font }, limit);
}

/// The widths of `wrapText`: lines in one font, with tab stops.
const LineWidths = struct {
    app: *App,
    font: *font_mod.Font,

    pub fn advance(m: LineWidths, line: []const u8) i32 {
        return lineAdvance(m.app, m.font, line);
    }

    pub fn slack(m: LineWidths) i32 {
        return 2 * font_mod.Fonts.metrics(m.font).line_height;
    }
};

/// The byte at `at` or the first byte of its character: a place to cut.
fn charStart(text: []const u8, at: usize) usize {
    var i = @min(at, text.len);
    while (i > 0 and i < text.len and text[i] & 0xC0 == 0x80) i -= 1;
    return i;
}

/// The length of a start of `text` that is no wider than `bar`, and long:
/// the search for the end of a line begins there, and does not measure each
/// shorter start. `bar` is the limit of the line less a slack of two line
/// heights, as a shorter start can be wider by the join of two letters, and
/// by no more. `hint` is the result for the line before, which is mostly
/// near. `wide(ctx, START)` is the width.
fn fittingStart(text: []const u8, bar: i32, hint: usize, ctx: anytype, comptime wide: fn (@TypeOf(ctx), []const u8) i32) usize {
    if (bar <= 0 or text.len == 0) return 0;
    var lo: usize = 0;
    var hi = charStart(text, @max(hint -| hint / 8, 16));
    var step: usize = 8;
    while (hi > lo) {
        const w = wide(ctx, text[0..hi]);
        if (w > bar) break;
        lo = hi;
        if (hi == text.len) return lo;
        // The next try: where the mean width of a byte so far puts the bar,
        // less a little, and some bytes on at least.
        // It is at most four times as long, as a start with many letters of
        // no width puts the bar far too late.
        const guess: u64 = if (w > 0) @as(u64, hi) * @as(u64, @intCast(bar - @divTrunc(bar, 32))) / @as(u64, @intCast(w)) else 0;
        hi = charStart(text, @max(@min(guess, 4 *| hi), hi +| step));
        step *|= 2;
    }
    if (hi <= lo) return lo;
    while (hi - lo > 4) {
        const mid = charStart(text, lo + (hi - lo) / 2);
        if (mid <= lo) break;
        if (wide(ctx, text[0..mid]) > bar) hi = mid else lo = mid;
    }
    return lo;
}

/// The search for the first start of `text` that is wider than `limit`, one
/// character after the other, so each break is exact. No start up to `fits`
/// is too wide, and `over` measures none of them.
///
/// Letters with no width, such as accents, joiners, and zero-width spaces,
/// bring the line no nearer to its end. With thousands of them, a measure of
/// each start took seconds. So after `max_tries` starts that fit, `over` looks
/// for the end by halves, and goes on with single starts just before it.
fn LineEnd(comptime Ctx: type, comptime wide: fn (Ctx, []const u8) i32) type {
    return struct {
        text: []const u8,
        ctx: Ctx,
        limit: i32,
        fits: usize,
        tries: u32 = 0,

        const max_tries = 64;
        /// The bytes before the end that `over` still measures one by one:
        /// more than the letters of a join.
        const near = 32;

        fn tooWide(e: *const @This(), end: usize) bool {
            return wide(e.ctx, e.text[0..end]) > e.limit;
        }

        /// True when the start of the text up to `next` is too wide.
        fn over(e: *@This(), next: usize) bool {
            if (next <= e.fits) return false;
            if (e.tooWide(next)) return true;
            e.tries += 1;
            if (e.tries == max_tries) {
                e.tries = 0;
                e.fits = charStart(e.text, e.lastFit(next) -| near);
            }
            return false;
        }

        /// The length of a long start that fits, and at most four bytes
        /// before one that does not. The start up to `from` fits.
        fn lastFit(e: *const @This(), from: usize) usize {
            var lo = from;
            var hi = from;
            while (true) {
                hi = charStart(e.text, hi *| 2);
                if (hi <= lo) return lo;
                if (e.tooWide(hi)) break;
                lo = hi;
            }
            while (hi - lo > 4) {
                const mid = charStart(e.text, lo + (hi - lo) / 2);
                if (mid <= lo) break;
                if (e.tooWide(mid)) hi = mid else lo = mid;
            }
            return lo;
        }
    };
}

/// The slack of `fittingStart` for the widths `m`, or a bar of zero: then the
/// search measures each start, as for a text of several fonts.
fn barOf(m: anytype, limit: i32) i32 {
    return if (@hasDecl(@TypeOf(m), "slack")) limit -| m.slack() else 0;
}

/// When a start of a text is wider than the limit, the whole text is wider
/// too, so nobody has to measure it: more text makes a line no narrower.
/// Only the join of two letters can take a pixel away, so a text that is not
/// much longer than that start is measured. `rest` is the length of the text
/// and `start` the length of the start that is too wide, in bytes. Without
/// this, a wrap measured the rest of the text for each line, and a label with
/// 100,000 letters held the window for 13 s.
fn measuredRest(rest: usize, start: usize) bool {
    return rest <= 2 * start + 64;
}

/// `wrapText` with the widths of `m.advance(LINE)` in logical pixels, where
/// LINE is a slice of `text` and each of its spaces counts.
fn wrapTextWith(gpa: std.mem.Allocator, text: []const u8, m: anytype, limit: i32) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    const Trimmed = struct {
        fn wide(w: @TypeOf(m), start: []const u8) i32 {
            return w.advance(std.mem.trimEnd(u8, start, " "));
        }
    };
    const bar = barOf(m, limit);
    var hint: usize = 0;
    var lines = textLines(text);
    var first_line = true;
    while (lines.next()) |line_in| {
        if (!first_line) try out.append(gpa, '\n');
        first_line = false;
        var line = line_in;
        while (true) {
            // The longest start of the line that fits. A break goes at a
            // space (the spaces around it go away) or after a tab. A tab
            // can pass the limit: the line then ends after it.
            var cut: usize = 0;
            var last_space: ?usize = null;
            var tab_end: ?usize = null;
            // A place inside of a word where it can break: the end of the
            // first part, and where the next part starts.
            var soft: ?[2]usize = null;
            // The length of the first start of the line that is too wide.
            var over: ?usize = null;
            // No start up to here is too wide, so the loop measures none.
            const fits = fittingStart(line, bar, hint, m, Trimmed.wide);
            hint = fits;
            var end: LineEnd(@TypeOf(m), Trimmed.wide) = .{ .text = line, .ctx = m, .limit = limit, .fits = fits };
            var i: usize = 0;
            while (i < line.len) {
                const n = std.unicode.utf8ByteSequenceLength(line[i]) catch 1;
                const next = @min(i + n, line.len);
                // A zero-width space has no width, so it is a break also
                // when the part before it fills the line.
                if (i > 0 and next < line.len and std.mem.eql(u8, line[i..next], "\u{200B}")) soft = .{ i, next };
                if (end.over(next)) {
                    if (line[i] == '\t') tab_end = next;
                    over = next;
                    break;
                }
                // After a hyphen between two letters, as in a name of two parts.
                if (line[i] == '-' and i > 0 and next < line.len and wordByte(line[i - 1]) and wordByte(line[next])) soft = .{ next, next };
                if (line[i] == ' ') last_space = i;
                if (line[i] == '\t') tab_end = next;
                i = next;
                cut = i;
            }
            // The line breaks only when all of it is too wide. The last start
            // of the loop above is the whole line, so a line with no start
            // that is too wide fits.
            const start = over orelse break;
            if (measuredRest(line.len, start) and m.advance(std.mem.trimEnd(u8, line, " ")) <= limit) break;
            const tab_cut: ?usize = if (tab_end) |te| (if (te < line.len) te else null) else null;
            const sp_cut: ?usize = if (last_space) |sp| (if (sp > 0) sp else null) else null;
            if (tab_cut != null and (sp_cut == null or tab_cut.? > sp_cut.?)) {
                try out.appendSlice(gpa, line[0..tab_cut.?]);
                try out.append(gpa, '\n');
                line = line[tab_cut.?..];
                continue;
            }
            if (sp_cut) |sp| {
                try out.appendSlice(gpa, std.mem.trimEnd(u8, line[0..sp], " "));
                line = std.mem.trimStart(u8, line[sp + 1 ..], " ");
                if (line.len == 0) break;
                try out.append(gpa, '\n');
                continue;
            }
            if (tab_end != null and tab_cut == null) break;
            if (soft) |s| {
                try out.appendSlice(gpa, line[0..s[0]]);
                try out.append(gpa, '\n');
                line = line[s[1]..];
                continue;
            }
            if (cut == 0) cut = @min(line.len, std.unicode.utf8ByteSequenceLength(line[0]) catch 1);
            try out.appendSlice(gpa, line[0..cut]);
            line = line[cut..];
            if (line.len == 0) break;
            try out.append(gpa, '\n');
        }
        // The spaces at the end of the line stay when the whole line fits,
        // and else go away, as in wish.
        if (m.advance(line) > limit) line = std.mem.trimEnd(u8, line, " ");
        try out.appendSlice(gpa, line);
    }
    return out.toOwnedSlice(gpa);
}

/// True for a byte of a word: no space, no tab, and no hyphen.
fn wordByte(c: u8) bool {
    return c != ' ' and c != '\t' and c != '-';
}

/// The width of a space.
pub fn spaceWidth(app: *App, desc: font_mod.FontDesc) i32 {
    const font = measureFont(app, desc) orelse return 0;
    return shape.measure(&app.fonts, font, " ");
}

/// The width of the character "0", for the option `-width` of text widgets.
pub fn zeroWidth(app: *App, desc: font_mod.FontDesc) i32 {
    const font = measureFont(app, desc) orelse return 0;
    return shape.measure(&app.fonts, font, "0");
}

/// The advance of "0" in logical pixels, with its fraction: the cell
/// width of a terminal, which rounds it in device pixels.
pub fn zeroAdvance(app: *App, desc: font_mod.FontDesc) f32 {
    const font = measureFont(app, desc) orelse return 0;
    var run = shape.shape(app.gpa, font, "0") catch return 0;
    defer run.deinit(app.gpa);
    return run.end_x / font.scale;
}

pub fn lineHeight(app: *App, desc: font_mod.FontDesc) i32 {
    const font = measureFont(app, desc) orelse return 0;
    return font_mod.Fonts.metrics(font).line_height;
}

/// Draws lines of text in a rectangle with an anchor and a justification.
pub fn label(w: *const Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, style: *const Style, anchor: options.Anchor, justify: options.Justify) !void {
    return labelUnderline(w, b, r, text, style, anchor, justify, -1);
}

/// The `-underline` of `w`: the index of the character with a line
/// under it, or -1 with no option or no index.
pub fn underlineOf(w: *const Widget) i64 {
    for (w.class.specs, 0..) |sp, k| {
        if (!std.mem.eql(u8, sp.name, "-underline")) continue;
        const o = w.opts[k];
        return switch (o.value) {
            .int => |n| n,
            else => std.fmt.parseInt(i64, std.mem.trim(u8, o.text, " "), 0) catch -1,
        };
    }
    return -1;
}

/// `label` with a line under the character at index `under` of `text`
/// (`-underline` of Tk), counted across the lines. A negative index
/// draws no line.
pub fn labelUnderline(w: *const Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, style: *const Style, anchor: options.Anchor, justify: options.Justify, under: i64) !void {
    return labelSpans(w, b, r, text, textSize(w.app, text, style.font), style, anchor, justify, under, &.{});
}

/// A span of the text of a label (`-spans` of ztk, ztk#631): the
/// characters from `start` up to `end`, counted across the lines, with
/// the color, the background, and the `text-decoration` of `style`.
pub const TextSpan = struct {
    start: i64,
    end: i64,
    style: Style,
};

/// The most boxes of spans on one line: a span across runs of both
/// directions has a box for each piece.
const max_span_boxes = 128;

/// A box of a span on a line: x from the start of the line, in logical
/// pixels, and the span.
const SpanBox = struct { x0: i32, x1: i32, span: *const TextSpan };

/// The byte at code point `k` of `line`, or the length of the line.
fn byteAt(line: []const u8, k: i64) usize {
    if (k <= 0) return 0;
    var view = std.unicode.Utf8View.init(line) catch return @min(@as(usize, @intCast(k)), line.len);
    var cps = view.iterator();
    var n: i64 = 0;
    var at: usize = 0;
    while (cps.nextCodepointSlice()) |cs| : (n += 1) {
        if (n == k) return at;
        at += cs.len;
    }
    return line.len;
}

/// The boxes of the spans of a line from the shaped run of the whole
/// line, so the glyphs keep their shape and place. The start moves back
/// to the start of its grapheme cluster, and the end on to the end of its
/// cluster. `keep` is the count of bytes of the
/// text of the line before an ellipsis: no span covers the ellipsis.
fn spanBoxes(run: *const shape.Run, line: []const u8, keep: usize, first: i64, spans: []const TextSpan, out: []SpanBox) usize {
    var n: usize = 0;
    for (spans) |*sp| {
        if (sp.end <= sp.start) continue;
        const lo = clusterStart(run, @min(byteAt(line, sp.start - first), keep));
        const hi = clusterEnd(run, @min(byteAt(line, sp.end - first), keep), keep);
        if (hi <= lo) continue;
        var buf: [8][2]i32 = undefined;
        const k = run.rangeSpans(line, lo, hi, &buf);
        for (buf[0..k]) |bx| {
            if (n == out.len or bx[1] <= bx[0]) break;
            out[n] = .{ .x0 = bx[0], .x1 = bx[1], .span = sp };
            n += 1;
        }
    }
    return n;
}

/// The start of the grapheme cluster with byte `at`: the largest cluster
/// of the run at or before it.
fn clusterStart(run: *const shape.Run, at: usize) usize {
    var best: usize = 0;
    var end = true;
    for (run.glyphs) |g| {
        if (g.cluster <= at and g.cluster >= best) best = g.cluster;
        if (g.cluster >= at) end = false;
    }
    return if (end) at else best;
}

/// The end of the grapheme cluster with byte `at`: `at` at the start of
/// a cluster, else the start of the next cluster, or `limit`.
fn clusterEnd(run: *const shape.Run, at: usize, limit: usize) usize {
    var next: usize = limit;
    for (run.glyphs) |g| {
        if (g.cluster == at) return at;
        if (g.cluster > at and g.cluster < next) next = g.cluster;
    }
    return @max(next, at);
}

/// The text of a line with spans: the run of the whole line once in the
/// color of the label outside the boxes of the spans, and once in the
/// color of each span inside its box, with its `text-decoration`. Where
/// two spans overlap, only the later one draws.
fn spanText(app: *App, b: *scene.Builder, run: *const shape.Run, m: font_mod.Metrics, boxes: []const SpanBox, lx: i32, y: i32, lw: i32, lift: f32, style: *const Style) !void {
    const top = y - 2 * m.line_height;
    const tall = 4 * m.line_height;
    // The gaps between the boxes, from far left to far right.
    var xs: [max_span_boxes][2]i32 = undefined;
    for (boxes, 0..) |bx, k| xs[k] = .{ bx.x0, bx.x1 };
    sort.stable([2]i32, xs[0..boxes.len], {}, struct {
        fn lt(_: void, p: [2]i32, q: [2]i32) bool {
            return p[0] < q[0];
        }
    }.lt);
    var from: i32 = -lw - 4 * m.line_height;
    for (xs[0..boxes.len]) |x| {
        if (x[0] > from) try clipped(app, b, run, .{ .x = lx + from, .y = top, .w = x[0] - from, .h = tall }, lx, y, lift, ink(style));
        from = @max(from, x[1]);
    }
    try clipped(app, b, run, .{ .x = lx + from, .y = top, .w = 2 * lw + 8 * m.line_height, .h = tall }, lx, y, lift, ink(style));
    for (boxes, 0..) |bx, k| {
        const st = &bx.span.style;
        var at = bx.x0;
        while (freePart(boxes[k + 1 ..], &at, bx.x1)) |w| : (at += w) {
            try decorate(b, st, m, lx + at, y - @as(i32, @intFromFloat(@round(lift))), w);
            try clipped(app, b, run, .{ .x = lx + at, .y = top, .w = w, .h = tall }, lx, y, lift, ink(st));
        }
    }
}

/// The width of the next part of a box, from `at` up to `end`, that no box
/// of `later` covers. It moves `at` to the start of the part. Null at the
/// end of the box. So each letter is drawn one time: a letter drawn twice
/// has edges that are too dark, and shows two colors there.
fn freePart(later: []const SpanBox, at: *i32, end: i32) ?i32 {
    var stop = end;
    var k: usize = 0;
    while (k < later.len) {
        const bx = later[k];
        k += 1;
        if (bx.x1 <= at.* or bx.x0 >= bx.x1) continue;
        if (bx.x0 <= at.*) {
            // The boxes that begin after the new start count again.
            at.* = bx.x1;
            stop = end;
            k = 0;
        } else stop = @min(stop, bx.x0);
    }
    return if (at.* < end) stop - at.* else null;
}

fn clipped(app: *App, b: *scene.Builder, run: *const shape.Run, clip: geom.Rect, x: i32, y: i32, lift: f32, color: geom.Color) !void {
    if (clip.w <= 0) return;
    b.pushClip(clip);
    defer b.popClip();
    try b.textLifted(app.atlas, run, x, y, lift, color);
}

/// Whether a span of `spans` has a character from `a` up to `z`.
fn hasSpan(spans: []const TextSpan, a: i64, z: i64) bool {
    for (spans) |sp| if (sp.start < z and sp.end > a and sp.start < sp.end) return true;
    return false;
}

/// The lines of text that can show in the clip of a Builder. A label with
/// a long text in a view that scrolls has most of its lines outside, and
/// a line that is not drawn is also not in the recording of the widget,
/// so a replay is short too.
const Shown = struct {
    top: f32,
    bottom: f32,
    /// The room for ink outside the box of its line, and the room of one
    /// more mark of a stack, in device pixels.
    room: f32,
    mark: f32,

    /// Ink can leave the box of its line: a tall glyph of a fallback face,
    /// or a `line-height` below the size of the font. So the room is four
    /// times the larger of the two, and more for stacked marks.
    fn of(b: *const scene.Builder, font: *const font_mod.Font, m: font_mod.Metrics) ?Shown {
        // Each set of an animation needs the same quads (`App.paintStops`).
        if (!b.cull) return null;
        const em = @max(font.size, @as(f32, @floatFromInt(@max(m.line_height, m.ascent + m.descent)))) * b.scale;
        return .{ .top = b.clip[1], .bottom = b.clip[1] + b.clip[3], .room = 4 * em, .mark = em };
    }

    /// True when no pixel of `line` can be in the clip. `y` is the top of
    /// the line and `h` its height, in logical pixels.
    fn misses(s: Shown, b: *const scene.Builder, line: []const u8, y: i32, h: i32) bool {
        const y0 = @as(f32, @floatFromInt(y +| b.off.y)) * b.scale;
        const y1 = y0 + @as(f32, @floatFromInt(h)) * b.scale;
        const gap = @max(s.top - y1, y0 - s.bottom) - s.room;
        if (gap <= 0) return false;
        return gap > s.mark * @as(f32, @floatFromInt(shape.stackedMarks(line)));
    }
};

/// `labelUnderline` for a caller that has the size of `text` (`textSize`).
pub fn labelSized(w: *const Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, text_size: geom.Size, style: *const Style, anchor: options.Anchor, justify: options.Justify, under: i64) !void {
    return labelSpans(w, b, r, text, text_size, style, anchor, justify, under, &.{});
}

/// `labelUnderline` with the spans of `spans`. A line with a tab, or
/// with no span, draws as a label with no spans does.
pub fn labelSpans(w: *const Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, text_size: geom.Size, style: *const Style, anchor: options.Anchor, justify: options.Justify, under: i64, spans: []const TextSpan) !void {
    const app = w.app;
    if (text.len == 0 or r.w <= 0 or r.h <= 0) return;
    const win_scale: f32 = b.scale;
    const mfont = measureFont(app, style.font) orelse return;
    const pfont = try app.fonts.get(style.font, win_scale);
    const m = font_mod.Fonts.metrics(mfont);
    var size = text_size;
    // With `text-overflow: ellipsis`, a line wider than the box ends with
    // an ellipsis in the box. The block of the text then has the width of
    // its widest line as shown, so the anchor and the justification place
    // the shown lines.
    var buf: [ellipsis_max]u8 = undefined;
    const cut = style.text_overflow == .ellipsis and size.w > r.w;
    if (cut) {
        size.w = 0;
        var lines = textLines(text);
        while (lines.next()) |whole| size.w = @max(size.w, lineAdvance(app, mfont, fitLine(app, mfont, whole, r.w, &buf)));
    }
    var bx: i32 = r.x;
    var by: i32 = r.y;
    switch (anchor) {
        .n, .center, .s => bx += @divTrunc(r.w - size.w, 2),
        .ne, .e, .se => bx += r.w - size.w,
        .nw, .w, .sw => {},
    }
    // Text in the middle of the box has its capitals in the middle
    // (`Metrics.lift`).
    var lift: f32 = 0;
    switch (anchor) {
        .w, .center, .e => {
            by += @divTrunc(r.h - size.h, 2);
            lift = m.lift - centerRest(r.h - size.h);
        },
        .sw, .s, .se => by += r.h - size.h,
        .nw, .n, .ne => {},
    }
    const shown = Shown.of(b, mfont, m);
    var i: i32 = 0;
    // The index of the first character of the line, for `under`.
    var first_char: i64 = 0;
    var it = textLines(text);
    while (it.next()) |whole| : (i += 1) {
        const line_chars: i64 = @intCast(std.unicode.utf8CountCodepoints(whole) catch whole.len);
        defer first_char += line_chars + 1;
        if (whole.len == 0) continue;
        if (shown) |s| if (s.misses(b, whole, by +| i *| m.line_height, m.line_height)) continue;
        const line = if (cut) fitLine(app, mfont, whole, r.w, &buf) else whole;
        const lw = lineWidth(app, mfont, line);
        const lx = bx + switch (justify) {
            .left => 0,
            .center => @divTrunc(size.w - lw, 2),
            .right => size.w - lw,
        };
        const tabbed = std.mem.indexOfScalar(u8, line, '\t') != null;
        const base = by + i * m.line_height + m.ascent;
        // The spans of the line, from the run of the whole line. Their
        // backgrounds go under the mark of `-underline` and the lines of
        // `text-decoration`.
        var boxes: [max_span_boxes]SpanBox = undefined;
        var n_boxes: usize = 0;
        if (!tabbed and spans.len > 0 and hasSpan(spans, first_char, first_char + line_chars)) {
            const rs = try shape.cached(&app.fonts, pfont, line);
            const keep = if (line.ptr != whole.ptr) line.len - ellipsis.len else line.len;
            n_boxes = spanBoxes(&rs, line, keep, first_char, spans, &boxes);
            for (boxes[0..n_boxes]) |sb| {
                const st = &sb.span.style;
                if (st.background.a == 0) continue;
                const bg: Style = .{ .background = st.background, .opacity = st.opacity };
                try styledBox(b, .{ .x = lx + sb.x0, .y = base - m.ascent, .w = sb.x1 - sb.x0, .h = m.line_height }, &bg);
            }
        }
        if (under >= first_char and under < first_char + line_chars and !tabbed) {
            if (charSpan(line, under - first_char)) |sp| {
                const x0 = shape.measure(&app.fonts, mfont, line[0..sp[0]]);
                const cw = shape.measure(&app.fonts, mfont, line[sp[0]..sp[1]]);
                const y = base + m.underline.y - @as(i32, @intFromFloat(@round(lift)));
                const ln: Style = .{ .background = style.color, .opacity = style.opacity };
                try styledBox(b, .{ .x = lx + x0, .y = y, .w = @max(cw, 1), .h = m.underline.h }, &ln);
            }
        }
        try decorate(b, style, m, lx, base - @as(i32, @intFromFloat(@round(lift))), lw);
        if (!tabbed) {
            if (n_boxes > 0) {
                // The run again: a measure since may have dropped it from the cache.
                var rs = try shape.cached(&app.fonts, pfont, line);
                try spanText(app, b, &rs, m, boxes[0..n_boxes], lx, base, lw, lift, style);
                continue;
            }
            var run = try shape.cached(&app.fonts, pfont, line);
            try b.textLifted(app.atlas, &run, lx, base, lift, ink(style));
            continue;
        }
        // The parts between tabs start at the tab stops.
        const tw = tabWidth(app, mfont);
        var x: i32 = 0;
        var parts = std.mem.splitScalar(u8, line, '\t');
        var first = true;
        while (parts.next()) |seg| {
            if (!first) x = @divTrunc(x + tw, tw) * tw;
            first = false;
            if (seg.len == 0) continue;
            var run = try shape.cached(&app.fonts, pfont, seg);
            try b.textLifted(app.atlas, &run, lx + x, by + i * m.line_height + m.ascent, lift, ink(style));
            x += shape.measure(&app.fonts, mfont, seg);
        }
    }
}

/// The lines of `text-decoration` across a line of text `w` wide, with
/// its base line at `base`: one under the base line, and one through
/// the lower case letters, at the places and with the thickness that the
/// face gives (`Metrics`).
fn decorate(b: *scene.Builder, style: *const Style, m: font_mod.Metrics, x: i32, base: i32, w: i32) !void {
    const d = style.text_decoration;
    if (!d.underline and !d.line_through) return;
    const ln: Style = .{ .background = style.color, .opacity = style.opacity };
    if (d.underline) try styledBox(b, .{ .x = x, .y = base + m.underline.y, .w = @max(w, 1), .h = m.underline.h }, &ln);
    if (d.line_through) try styledBox(b, .{ .x = x, .y = base + m.strikeout.y, .w = @max(w, 1), .h = m.strikeout.h }, &ln);
}

/// The bytes of the character at index `k` of `line`, or null past its end.
fn charSpan(line: []const u8, k: i64) ?[2]usize {
    var view = std.unicode.Utf8View.init(line) catch return null;
    var cps = view.iterator();
    var n: i64 = 0;
    var at: usize = 0;
    while (cps.nextCodepointSlice()) |cs| : (n += 1) {
        if (n == k) return .{ at, at + cs.len };
        at += cs.len;
    }
    return null;
}

/// The size of a block of `size` turned by `deg` degrees: the box around it.
pub fn turnedSize(size: geom.Size, deg: f64) geom.Size {
    const r = std.math.degreesToRadians(deg);
    const c = @abs(@cos(r));
    const sn = @abs(@sin(r));
    const fw: f64 = @floatFromInt(size.w);
    const fh: f64 = @floatFromInt(size.h);
    return .{ .w = @intFromFloat(@round(fw * c + fh * sn)), .h = @intFromFloat(@round(fw * sn + fh * c)) };
}

/// Draws lines of text turned by `deg` degrees anticlockwise (the
/// `-textangle` of Tk 9.1) about the middle of the block. The box around
/// the turned block goes to `anchor` in `r`. Each line is a run turned in
/// the atlas (`Builder.textTurned`); a run with a font of the system or
/// a color glyph keeps its level glyphs at the turned pen.
pub fn labelTurned(w: *const Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, style: *const Style, anchor: options.Anchor, justify: options.Justify, deg: f64) !void {
    const app = w.app;
    if (text.len == 0 or r.w <= 0 or r.h <= 0) return;
    const mfont = measureFont(app, style.font) orelse return;
    const pfont = try app.fonts.get(style.font, b.scale);
    const m = font_mod.Fonts.metrics(mfont);
    const size = textSize(app, text, style.font);
    const ts = turnedSize(size, deg);
    var bx: f64 = @floatFromInt(r.x);
    var by: f64 = @floatFromInt(r.y);
    switch (anchor) {
        .n, .center, .s => bx += @as(f64, @floatFromInt(r.w - ts.w)) / 2,
        .ne, .e, .se => bx += @floatFromInt(r.w - ts.w),
        .nw, .w, .sw => {},
    }
    switch (anchor) {
        .w, .center, .e => by += @as(f64, @floatFromInt(r.h - ts.h)) / 2,
        .sw, .s, .se => by += @floatFromInt(r.h - ts.h),
        .nw, .n, .ne => {},
    }
    // The middle of the block, in logical pixels of the window.
    const cx = bx + @as(f64, @floatFromInt(ts.w)) / 2 + @as(f64, @floatFromInt(b.off.x));
    const cy = by + @as(f64, @floatFromInt(ts.h)) / 2 + @as(f64, @floatFromInt(b.off.y));
    const rad = std.math.degreesToRadians(deg);
    const cs = @cos(rad);
    const sn = @sin(rad);
    const turn = scene.Builder.turnOf(cs, -sn);
    const sc: f64 = b.scale;
    const hw = @as(f64, @floatFromInt(size.w)) / 2;
    const hh = @as(f64, @floatFromInt(size.h)) / 2;
    var i: i32 = 0;
    var it = textLines(text);
    while (it.next()) |line| : (i += 1) {
        if (line.len == 0) continue;
        const lw = lineWidth(app, mfont, line);
        const lx: f64 = @floatFromInt(switch (justify) {
            .left => 0,
            .center => @divTrunc(size.w - lw, 2),
            .right => size.w - lw,
        });
        // The pen at the left end of the base line, from the middle, turned.
        const x = lx - hw;
        const y = @as(f64, @floatFromInt(i * m.line_height + m.ascent)) - hh;
        const px = cx + x * cs + y * sn;
        const py = cy - x * sn + y * cs;
        var run = try shape.cached(&app.fonts, pfont, line);
        if (!try b.textTurned(app.atlas, &run, px * sc, py * sc, turn, ink(style))) {
            try b.text(app.atlas, &run, @as(i32, @intFromFloat(@round(px))) - b.off.x, @as(i32, @intFromFloat(@round(py))) - b.off.y, ink(style));
        }
    }
}

/// The color of the text of a style, with its opacity, as the boxes of
/// the style have it (ztk#2410).
fn ink(style: *const Style) geom.Color {
    var c = style.color;
    if (style.opacity < 1) c.a = @intFromFloat(@round(@as(f32, @floatFromInt(c.a)) * std.math.clamp(style.opacity, 0, 1)));
    return c;
}

/// The most bytes of a line that `fitLine` shortened, with the ellipsis.
pub const ellipsis_max = 1024;
pub const ellipsis = "\u{2026}";

/// The line itself when it fits in `max_w`, else its longest start, at a
/// character boundary and with no space at its end, followed by an
/// ellipsis, that fits; only the ellipsis when no character fits. A line
/// longer than `ellipsis_max` bytes keeps at most that many. The text goes
/// into `buf`.
pub fn fitLine(app: *App, font: *font_mod.Font, line: []const u8, max_w: i32, buf: *[ellipsis_max]u8) []const u8 {
    if (lineAdvance(app, font, line) <= max_w) return line;
    // A binary search over the byte ends, each moved back to the start of
    // its character: the width grows with the length of the start.
    var lo: usize = 0;
    var hi: usize = @min(line.len, buf.len - ellipsis.len);
    while (hi > 0 and hi < line.len and (line[hi] & 0xC0) == 0x80) hi -= 1;
    while (lo < hi) {
        var mid = lo + (hi - lo + 1) / 2;
        while (mid > 0 and mid < line.len and (line[mid] & 0xC0) == 0x80) mid -= 1;
        if (mid <= lo) {
            hi = lo;
            break;
        }
        const t = withEllipsis(std.mem.trimEnd(u8, line[0..mid], " \t"), buf);
        if (lineAdvance(app, font, t) <= max_w) lo = mid else hi = mid - 1;
    }
    return withEllipsis(std.mem.trimEnd(u8, line[0..lo], " \t"), buf);
}

fn withEllipsis(start: []const u8, buf: *[ellipsis_max]u8) []const u8 {
    @memcpy(buf[0..start.len], start);
    @memcpy(buf[start.len..][0..ellipsis.len], ellipsis);
    return buf[0 .. start.len + ellipsis.len];
}

const path = @import("path.zig");
const anim = @import("anim.zig");
const draw = @import("draw/draw.zig");

/// Fills a shape whose points are logical pixels from the origin of the
/// builder. The points change to device pixels in place.
pub fn fillShape(b: *scene.Builder, s: *path.Shape, color: geom.Color, opacity: f32) !void {
    if (b.failed) return error.NestingTooDeep;
    for (s.pts.items) |*p| {
        p.x = (p.x + @as(f32, @floatFromInt(b.off.x))) * b.scale;
        p.y = (p.y + @as(f32, @floatFromInt(b.off.y))) * b.scale;
    }
    const c = [4]f32{
        @as(f32, @floatFromInt(color.r)) / 255,
        @as(f32, @floatFromInt(color.g)) / 255,
        @as(f32, @floatFromInt(color.b)) / 255,
        @as(f32, @floatFromInt(color.a)) / 255,
    };
    var m: draw.Mesh = .{};
    defer m.deinit(b.gpa);
    try path.mesh(b.gpa, s, &m);
    try b.meshDevice(&m, c, opacity, 0, b.clip);
}

/// A box in a rectangle with a style: the shadow, the fill, the border,
/// and the outline, as `box` draws them for a widget.
pub fn styledBox(b: *scene.Builder, r: geom.Rect, style: *const Style) !void {
    var rad: [4]f32 = undefined;
    const side: f32 = @floatFromInt(@min(r.w, r.h));
    for (style.radius, 0..) |v, i| rad[i] = if (v < 0) side * (-v) / 100 else v;
    if (style.shadow) |sh0| {
        var sh = sh0;
        sh.smooth = style.corner_smooth;
        sh.step = style.corner_step;
        if (!sh.inset) try b.shadow(r, rad, sh);
    }
    if (style.backdrop != .none and b.materials) {
        // The material of the system shows in place of the background,
        // as in `boxIn`: the list of a combobox and a tooltip (#2414).
        try b.hole(r, rad, style.backdrop);
        var st = style.*;
        st.background = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        st.background2 = null;
        try fillAndBorder(b, r, &st, rad);
    } else try fillAndBorder(b, r, style, rad);
    if (style.shadow) |sh0| {
        var sh = sh0;
        sh.smooth = style.corner_smooth;
        sh.step = style.corner_step;
        if (sh.inset) try b.insetShadow(r, rad, style.border_width, sh);
    }
    try flares(b, r, style);
    if (style.outline_width > 0 and style.outline_color.a > 0) {
        const grow = outlineGrow(style);
        var rr: [4]f32 = undefined;
        for (rad, 0..) |v, i| rr[i] = @max(v + @as(f32, @floatFromInt(grow)), 0);
        const ow = style.outline_width;
        try b.box(.{ .x = r.x - grow, .y = r.y - grow, .w = r.w + 2 * grow, .h = r.h + 2 * grow }, .{ .border = .{ ow, ow, ow, ow }, .border_color = style.outline_color, .radii = rr, .opacity = style.opacity, .outside = true });
    }
}

/// The animation state of one part of a widget (for example
/// `::indicator`). A class keeps one in its data for each part.
pub const PartAnim = struct {
    from: Style = .{},
    to: Style = .{},
    start_us: i64 = 0,
    valid: bool = false,
    /// The longest timing of the properties that move.
    spec: style_mod.TransSpec = .{},
    /// The computed style of the part, and the facts it came from: the
    /// state bits, the style generation with the count of its changes of a
    /// size, and the style of the widget.
    cache: ?struct { target: Style, state: u16, gen: u32, base: Style, classes: usize } = null,
};

/// The computed style of a part, from the cache of `slot` while the
/// state, the styles, the classes, and the style of the widget stay.
pub fn partTarget(w: *Widget, part: []const u8, slot: *PartAnim) Style {
    const app = w.app;
    const bits: u16 = @bitCast(w.state);
    const hit = if (slot.cache) |c| c.state == bits and c.gen == app.styles.generation +% app.styles.size_gen and c.classes == w.classes.items.len and c.base.eql(&w.style) else false;
    if (!hit) slot.cache = .{ .target = app.styles.compute(w, part, &w.style, app.env), .state = bits, .gen = app.styles.generation +% app.styles.size_gen, .base = w.style, .classes = w.classes.items.len };
    return slot.cache.?.target;
}

/// The shown style of a part and the progress of its move. When the
/// computed style of the part changes, the part moves from the shown
/// style to the new one with the longest timing of the `transition` of
/// the part. A running move asks for the next frame.
pub fn partStyle(w: *Widget, part: []const u8, slot: *PartAnim) struct { style: Style, t: f32 } {
    const app = w.app;
    const target = partTarget(w, part, slot);
    const now = app.platform.nowUs();
    if (!slot.valid or anim.reduced(app) or !target.transition.any()) {
        // A part with no change is at the end of its move: its start is long ago.
        slot.from = target;
        slot.to = target;
        slot.spec = .{};
        slot.start_us = now - (1 << 40);
        slot.valid = true;
        return .{ .style = target, .t = 1 };
    }
    if (!target.eql(&slot.to)) {
        const p_old = slot.spec.progress(now - slot.start_us);
        const shown = anim.mix(&slot.from, &slot.to, p_old);
        // Only the properties that the transition of the new style names move.
        slot.from = anim.settle(&shown, &target, &target.transition);
        slot.to = target;
        slot.spec = anim.longest(&anim.moving(&slot.from, &slot.to, &target.transition));
        slot.start_us = now;
    }
    const spec = slot.spec;
    const since = now - slot.start_us;
    if (since >= spec.totalUs() or app.part_end) return .{ .style = slot.to, .t = 1 };
    app.anim_more = true;
    const p = spec.progress(since);
    app.notePartMove(slot.start_us, spec, p);
    return .{ .style = anim.mix(&slot.from, &slot.to, p), .t = p };
}

/// Breaks text into lines no wider than `max_w` logical pixels, at spaces.
/// A newline always breaks. A word that is wider than `max_w` stays on
/// its own line. The lines are slices of `text`.
pub fn wrapLines(app: *App, a: std.mem.Allocator, text: []const u8, desc: font_mod.FontDesc, max_w: i32) ![]const []const u8 {
    const font = measureFont(app, desc) orelse return &.{};
    return wrapWith(a, text, FontWidths{ .fonts = &app.fonts, .font = font }, max_w);
}

/// The widths of `wrapLines`: text in one font.
const FontWidths = struct {
    fonts: *font_mod.Fonts,
    font: *font_mod.Font,

    pub fn width(m: FontWidths, line: []const u8) i32 {
        return shape.measure(m.fonts, m.font, line);
    }

    pub fn slack(m: FontWidths) i32 {
        return 2 * font_mod.Fonts.metrics(m.font).line_height;
    }
};

/// `wrapLines` with the widths of `m.width(LINE)` in logical pixels, where
/// LINE is a slice of `text`: a text of several fonts has its own.
pub fn wrapWith(a: std.mem.Allocator, text: []const u8, m: anytype, max_w: i32) ![]const []const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    const Whole = struct {
        fn wide(w: @TypeOf(m), start: []const u8) i32 {
            return w.width(start);
        }
    };
    const bar = barOf(m, max_w);
    var hint: usize = 0;
    var paras = textLines(text);
    while (paras.next()) |para| {
        // Each line is the longest run of whole words that fits.
        var line_start: usize = 0;
        var line_end: usize = 0;
        var pos: usize = 0;
        // The spaces at the start of a paragraph stay, as in Tk
        // (Tk_ComputeTextLayout of generic/tkFont.c); a wrapped line
        // starts at its first word.
        var first = true;
        // No start of the line from `fit_from` that ends at or before
        // `fit_end` is too wide, so nobody measures it.
        var fit_from: usize = std.math.maxInt(usize);
        var fit_end: usize = 0;
        while (pos < para.len) {
            while (pos < para.len and para[pos] == ' ') pos += 1;
            if (pos >= para.len) break;
            const ws = pos;
            while (pos < para.len and para[pos] != ' ') pos += 1;
            const we = pos;
            if (line_end > line_start) {
                if (fit_from != line_start) {
                    hint = fittingStart(para[line_start..], bar, hint, m, Whole.wide);
                    fit_from = line_start;
                    fit_end = line_start + hint;
                }
                if (we > fit_end and m.width(para[line_start..we]) > max_w) {
                    try out.append(a, para[line_start..line_end]);
                    line_start = ws;
                    first = false;
                }
            } else if (!first) line_start = ws;
            line_end = we;
            // A word wider than the line breaks between characters: each
            // line takes the most characters that fit, and one at least.
            while (line_end > line_start) {
                if (fit_from != line_start) {
                    hint = fittingStart(para[line_start..], bar, hint, m, Whole.wide);
                    fit_from = line_start;
                    fit_end = line_start + hint;
                }
                if (line_end <= fit_end) break;
                // A line that is not much longer than the start that fits is
                // measured, and mostly fits. A longer one is too wide when
                // one of its starts is, see `measuredRest`.
                const short = !@hasDecl(@TypeOf(m), "slack") or measuredRest(line_end - line_start, fit_end - line_start);
                if (short and m.width(para[line_start..line_end]) <= max_w) break;
                var cut = line_start + (std.unicode.utf8ByteSequenceLength(para[line_start]) catch 1);
                var k = cut;
                var end: LineEnd(@TypeOf(m), Whole.wide) = .{ .text = para[line_start..line_end], .ctx = m, .limit = max_w, .fits = fit_end - line_start };
                while (k < line_end) {
                    const next = k + (std.unicode.utf8ByteSequenceLength(para[k]) catch 1);
                    if (next > line_end or end.over(next - line_start)) break;
                    k = next;
                    cut = k;
                }
                // All of the line fits: its last start is the whole line.
                if (cut >= line_end) {
                    fit_end = line_end;
                    break;
                }
                if (!short and measuredRest(line_end - line_start, cut - line_start) and m.width(para[line_start..line_end]) <= max_w) break;
                try out.append(a, para[line_start..cut]);
                line_start = cut;
                first = false;
            }
        }
        try out.append(a, para[line_start..line_end]);
    }
    return out.items;
}

/// The size of wrapped lines.
pub fn linesSize(app: *App, lines: []const []const u8, desc: font_mod.FontDesc) geom.Size {
    const font = measureFont(app, desc) orelse return .{};
    var w: i32 = 0;
    for (lines) |l| w = @max(w, shape.measure(&app.fonts, font, l));
    return .{ .w = w, .h = num.px(@as(i64, @intCast(lines.len)) * font_mod.Fonts.metrics(font).line_height) };
}

/// `wrapTextWith` as it was before ztk measured only as much as a line
/// needs: the definition of the breaks, for the test below.
fn slowWrapText(gpa: std.mem.Allocator, text: []const u8, m: anytype, limit: i32) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var lines = textLines(text);
    var first_line = true;
    while (lines.next()) |line_in| {
        if (!first_line) try out.append(gpa, '\n');
        first_line = false;
        var line = line_in;
        while (m.advance(std.mem.trimEnd(u8, line, " ")) > limit) {
            // The longest start of the line that fits. A break goes at a
            // space (the spaces around it go away) or after a tab. A tab
            // can pass the limit: the line then ends after it.
            var cut: usize = 0;
            var last_space: ?usize = null;
            var tab_end: ?usize = null;
            // A place inside of a word where it can break: the end of the
            // first part, and where the next part starts.
            var soft: ?[2]usize = null;
            var i: usize = 0;
            while (i < line.len) {
                const n = std.unicode.utf8ByteSequenceLength(line[i]) catch 1;
                const next = @min(i + n, line.len);
                // A zero-width space has no width, so it is a break also
                // when the part before it fills the line.
                if (i > 0 and next < line.len and std.mem.eql(u8, line[i..next], "\u{200B}")) soft = .{ i, next };
                if (m.advance(std.mem.trimEnd(u8, line[0..next], " ")) > limit) {
                    if (line[i] == '\t') tab_end = next;
                    break;
                }
                // After a hyphen between two letters, as in a name of two parts.
                if (line[i] == '-' and i > 0 and next < line.len and wordByte(line[i - 1]) and wordByte(line[next])) soft = .{ next, next };
                if (line[i] == ' ') last_space = i;
                if (line[i] == '\t') tab_end = next;
                i = next;
                cut = i;
            }
            const tab_cut: ?usize = if (tab_end) |te| (if (te < line.len) te else null) else null;
            const sp_cut: ?usize = if (last_space) |sp| (if (sp > 0) sp else null) else null;
            if (tab_cut != null and (sp_cut == null or tab_cut.? > sp_cut.?)) {
                try out.appendSlice(gpa, line[0..tab_cut.?]);
                try out.append(gpa, '\n');
                line = line[tab_cut.?..];
                continue;
            }
            if (sp_cut) |sp| {
                try out.appendSlice(gpa, std.mem.trimEnd(u8, line[0..sp], " "));
                line = std.mem.trimStart(u8, line[sp + 1 ..], " ");
                if (line.len == 0) break;
                try out.append(gpa, '\n');
                continue;
            }
            if (tab_end != null and tab_cut == null) break;
            if (soft) |s| {
                try out.appendSlice(gpa, line[0..s[0]]);
                try out.append(gpa, '\n');
                line = line[s[1]..];
                continue;
            }
            if (cut == 0) cut = @min(line.len, std.unicode.utf8ByteSequenceLength(line[0]) catch 1);
            try out.appendSlice(gpa, line[0..cut]);
            line = line[cut..];
            if (line.len == 0) break;
            try out.append(gpa, '\n');
        }
        // The spaces at the end of the line stay when the whole line fits,
        // and else go away, as in wish.
        if (m.advance(line) > limit) line = std.mem.trimEnd(u8, line, " ");
        try out.appendSlice(gpa, line);
    }
    return out.toOwnedSlice(gpa);
}

/// `wrapWith` as it was before, for the same test.
fn slowWrapWith(a: std.mem.Allocator, text: []const u8, m: anytype, max_w: i32) ![]const []const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    var paras = textLines(text);
    while (paras.next()) |para| {
        // Each line is the longest run of whole words that fits.
        var line_start: usize = 0;
        var line_end: usize = 0;
        var pos: usize = 0;
        // The spaces at the start of a paragraph stay, as in Tk
        // (Tk_ComputeTextLayout of generic/tkFont.c); a wrapped line
        // starts at its first word.
        var first = true;
        while (pos < para.len) {
            while (pos < para.len and para[pos] == ' ') pos += 1;
            if (pos >= para.len) break;
            const ws = pos;
            while (pos < para.len and para[pos] != ' ') pos += 1;
            const we = pos;
            if (line_end > line_start and m.width(para[line_start..we]) > max_w) {
                try out.append(a, para[line_start..line_end]);
                line_start = ws;
                first = false;
            } else if (line_end == line_start and !first) line_start = ws;
            line_end = we;
            // A word wider than the line breaks between characters: each
            // line takes the most characters that fit, and one at least.
            while (line_end - line_start > 0 and m.width(para[line_start..line_end]) > max_w) {
                var cut = line_start + (std.unicode.utf8ByteSequenceLength(para[line_start]) catch 1);
                var k = cut;
                while (k < line_end) {
                    const next = k + (std.unicode.utf8ByteSequenceLength(para[k]) catch 1);
                    if (next > line_end or m.width(para[line_start..next]) > max_w) break;
                    k = next;
                    cut = k;
                }
                if (cut >= line_end) break;
                try out.append(a, para[line_start..cut]);
                line_start = cut;
                first = false;
            }
        }
        try out.append(a, para[line_start..line_end]);
    }
    return out.items;
}

/// Widths for the tests of the wraps: a width for each byte, tab stops, and
/// two pairs of letters that are narrower together, as a font has them.
const TestWidths = struct {
    /// The bytes that the wrap asked to measure.
    measured: *usize,

    fn of(c: u8) i32 {
        return switch (c) {
            ' ' => 4,
            'i' => 3,
            'm' => 11,
            '-' => 5,
            0x80...0xBF => 0, // a later byte of a character
            0xE2 => 0, // the zero-width space, the only character of three bytes here
            0xCC => 0, // an accent on the letter before
            else => 8,
        };
    }

    fn plain(seg: []const u8) i32 {
        var x: i32 = 0;
        for (seg, 0..) |c, i| {
            x += of(c);
            if (i > 0 and seg[i - 1] == 'A' and c == 'V') x -= 2;
            if (i > 0 and seg[i - 1] == 'f' and c == 'i') x -= 5; // narrower than the "f" alone
        }
        return x;
    }

    pub fn advance(m: TestWidths, line: []const u8) i32 {
        m.measured.* += line.len;
        var x: i32 = 0;
        var parts = std.mem.splitScalar(u8, line, '\t');
        var first = true;
        while (parts.next()) |seg| {
            if (!first) x = @divTrunc(x + 56, 56) * 56;
            first = false;
            x += plain(seg);
        }
        return x;
    }

    pub fn width(m: TestWidths, line: []const u8) i32 {
        m.measured.* += line.len;
        return plain(line);
    }

    /// More than a pair of letters can take away.
    pub fn slack(_: TestWidths) i32 {
        return 8;
    }
};

test "paint: a wrap that measures only what a line needs breaks as the wrap that measures all" {
    const gpa = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    var measured: usize = 0;
    const m: TestWidths = .{ .measured = &measured };
    const parts = [_][]const u8{ "m", "m", "i", "i", " ", " ", "A", "V", "f", "-", "\t", "\n", "\r", "\u{200B}", "\u{E9}", "  " };
    var prng = std.Random.DefaultPrng.init(0x77726170);
    const r = prng.random();
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    defer buf.deinit(gpa);
    for (0..4000) |_| {
        buf.clearRetainingCapacity();
        const n = r.uintLessThan(usize, 160);
        // Some texts have long words, and some have many spaces.
        const letters = r.uintLessThan(usize, 4);
        for (0..n) |_| try buf.appendSlice(gpa, parts[if (letters == 0) r.uintLessThan(usize, 4) else r.uintLessThan(usize, parts.len)]);
        const limit: i32 = switch (r.uintLessThan(u8, 8)) {
            0 => 1,
            1 => 11,
            else => 12 + @as(i32, r.uintLessThan(u8, 200)),
        };
        errdefer std.debug.print("limit {d}, text '{f}'\n", .{ limit, std.zig.fmtString(buf.items) });
        const want = try slowWrapText(gpa, buf.items, m, limit);
        defer gpa.free(want);
        const got = try wrapTextWith(gpa, buf.items, m, limit);
        defer gpa.free(got);
        try std.testing.expectEqualStrings(want, got);
        const want_lines = try slowWrapWith(arena.allocator(), buf.items, m, limit);
        const got_lines = try wrapWith(arena.allocator(), buf.items, m, limit);
        try std.testing.expectEqual(want_lines.len, got_lines.len);
        for (want_lines, got_lines) |w, g| {
            try std.testing.expectEqualStrings(w, g);
            try std.testing.expectEqual(w.ptr, g.ptr);
        }
        _ = arena.reset(.retain_capacity);
    }
}

test "paint: the work of a wrap grows with the length of the text, not with its square" {
    const gpa = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    var measured: usize = 0;
    const m: TestWidths = .{ .measured = &measured };
    // 100,000 letters in words of five, and in one word. A line of 200 pixels
    // has 18 letters. The wrap that measured the rest of the text for each
    // line asked for more than 200 million bytes for a label of each text and
    // for a message of the one word.
    const words = try arena.allocator().alloc(u8, 120_000);
    for (words, 0..) |*c, i| c.* = if (i % 6 == 5) ' ' else 'm';
    const word = try arena.allocator().alloc(u8, 100_000);
    @memset(word, 'm');
    // A short line and a long one: the work for a line must not grow with
    // the square of its length either.
    for ([_]i32{ 1, 8, 30, 200, 20_000 }) |limit| for ([_][]const u8{ words, word }) |text| {
        errdefer std.debug.print("limit {d}, {d} bytes measured for {d}\n", .{ limit, measured, text.len });
        measured = 0;
        const out = try wrapTextWith(gpa, text, m, limit);
        gpa.free(out);
        try std.testing.expect(measured < 64 * text.len);
        measured = 0;
        _ = try wrapWith(arena.allocator(), text, m, limit);
        try std.testing.expect(measured < 64 * text.len);
    };
}

test "paint: thousands of letters with no width do not hold a wrap, and it breaks at the same places" {
    const gpa = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var measured: usize = 0;
    const m: TestWidths = .{ .measured = &measured };
    // Thin letters up to just under the limit, then the letters with no
    // width, then wide ones: one time, and again and again.
    const none = [_][]const u8{ "\u{200B}", "\u{301}" };
    for ([_]i32{ 8, 30, 200, 2000 }) |limit| for (none) |z| for ([_]usize{ 70, 1000, 20_000 }) |run| {
        var text: std.ArrayListUnmanaged(u8) = .empty;
        while (text.items.len < 2 * run) {
            try text.appendNTimes(a, 'i', @intCast(@divTrunc(limit, 3) -| 1));
            for (0..run) |_| try text.appendSlice(a, z);
            try text.appendSlice(a, "mfimAVm");
        }
        errdefer std.debug.print("limit {d}, {d} letters with no width, {d} bytes measured for {d}\n", .{ limit, run, measured, text.items.len });
        measured = 0;
        const got = try wrapTextWith(gpa, text.items, m, limit);
        defer gpa.free(got);
        try std.testing.expect(measured < 300 * text.items.len);
        measured = 0;
        const got_lines = try wrapWith(a, text.items, m, limit);
        try std.testing.expect(measured < 300 * text.items.len);
        // The old wraps are too slow for the long texts.
        if (run <= 1000) {
            const want = try slowWrapText(gpa, text.items, m, limit);
            defer gpa.free(want);
            try std.testing.expectEqualStrings(want, got);
            const want_lines = try slowWrapWith(a, text.items, m, limit);
            try std.testing.expectEqual(want_lines.len, got_lines.len);
            for (want_lines, got_lines) |w, g| try std.testing.expectEqualStrings(w, g);
        }
        _ = arena.reset(.retain_capacity);
    };
}

test "paint: centerRest is the half pixel that the middle of a space drops" {
    try std.testing.expectEqual(@as(f32, 0.5), centerRest(5));
    try std.testing.expectEqual(@as(f32, -0.5), centerRest(-5));
    try std.testing.expectEqual(@as(f32, 0), centerRest(4));
    try std.testing.expectEqual(@as(f32, 0), centerRest(0));
}

test "paint: the text of a style has the opacity of the style (ztk#2410)" {
    const st: Style = .{ .color = .{ .r = 0, .g = 0, .b = 0, .a = 255 }, .opacity = 0.2 };
    try std.testing.expectEqual(@as(u8, 51), ink(&st).a);
    const full: Style = .{ .color = .{ .r = 9, .g = 9, .b = 9, .a = 128 } };
    try std.testing.expectEqual(@as(u8, 128), ink(&full).a);
}
