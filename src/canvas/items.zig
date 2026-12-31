//! The items of the canvas: the option table of each item type with the
//! names and defaults of `wish` 8.6.16, the parse of an option into the
//! attributes that the paint reads, the bounding box of `bbox` with the
//! rules of Tk, and the distance from a point to an item for `find
//! closest` and for the current item. A stipple names a bitmap, and
//! `-offset` moves its pattern (the paint in canvas.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const path = @import("../path.zig");

/// The item types: the types of Tk, then the types of ztk.
pub const Type = enum { arc, bitmap, image, line, oval, polygon, rectangle, text, window, path, picture, group };

pub const type_names = [_][]const u8{ "arc", "bitmap", "image", "line", "oval", "polygon", "rectangle", "text", "window", "path", "picture", "group" };

/// The count of the item types of Tk, at the start of `type_names`.
pub const tk_types = 9;

pub const FillRule = enum { nonzero, evenodd };

pub const State = enum { inherit, normal, disabled, hidden };
pub const Arrow = enum { none, first, last, both };
pub const Cap = enum { butt, projecting, round };
pub const Join = enum { bevel, miter, round };
pub const Smooth = enum { none, bezier, raw };
pub const ArcStyle = enum { pieslice, chord, arc };

pub const Dash = struct {
    n: u8 = 0,
    v: [64]u16 = @splat(0),
    /// A pattern of characters: the lengths are times the line width.
    chars: bool = false,

    /// The length `i` of the pattern for a line of `width`, in canvas
    /// units. The lengths of the characters follow the width in whole
    /// pixels, at least 1. A gap is 4 widths, and each space after it adds
    /// a width and a pixel.
    pub fn len(d: *const Dash, i: usize, width: f64) f64 {
        const v: f64 = @floatFromInt(d.v[i]);
        if (!d.chars) return v;
        const w = @max(@round(width), 1);
        return v * w + if (i % 2 == 1) v - 4 else 0;
    }
};

pub const Field = enum {
    clip,
    dash,
    active_dash,
    disabled_dash,
    dash_offset,
    fill,
    active_fill,
    disabled_fill,
    outline,
    active_outline,
    disabled_outline,
    width,
    active_width,
    disabled_width,
    state,
    tags,
    ignore,
    arrow,
    arrow_shape,
    cap,
    join,
    smooth,
    spline_steps,
    start,
    extent,
    arc_style,
    anchor,
    justify,
    angle,
    font,
    text,
    underline,
    text_width,
    image,
    active_image,
    disabled_image,
    bitmap,
    active_bitmap,
    disabled_bitmap,
    foreground,
    active_foreground,
    disabled_foreground,
    background,
    active_background,
    disabled_background,
    window,
    picture,
    win_width,
    win_height,
    stipple,
    active_stipple,
    disabled_stipple,
    outline_stipple,
    active_outline_stipple,
    disabled_outline_stipple,
    offset,
    outline_offset,
    transform,
    crop,
    d,
    fill_rule,
    miter_limit,
    fills,
    strokes,
    opacity,
    fill_opacity,
    stroke_opacity,
    stroke_scale,
    spans,
    along,
    along_offset,
    along_align,
    along_normal,
};

/// An option of an item type. An option of ztk that Tk does not have is
/// an extension option (`ext`, rule 3 of docs/dev/canvas-scene.md):
/// `create`, `itemconfigure`, and `itemcget` take it, but the full list
/// of `itemconfigure ID` has it only when the script set it on that item,
/// and an abbreviation of a Tk option never matches it. A Tk script then
/// gets the lists and the errors of Tk.
pub const Opt = struct { name: []const u8, default: []const u8, field: Field, ext: bool = false };

/// True when the full list of `itemconfigure ID` has the option: each Tk
/// option, and an extension option that the item has a value of.
pub fn listed(opt: Opt, set: bool) bool {
    return !opt.ext or set;
}

/// The origin of a stipple (`-offset`): a point of the canvas, a point
/// of the toplevel (`#x,y`), or a side of the box of the item.
pub const Offset = struct {
    /// True for `#x,y`.
    rel: bool = false,
    /// The side: n, ne, e, se, s, sw, w, nw, center, or end. Empty for
    /// a point.
    side: []const u8 = "",
    x: i32 = 0,
    y: i32 = 0,
};

const offset_sides = [_][]const u8{ "n", "ne", "e", "se", "s", "sw", "w", "nw" };

/// An offset as Tk reads it. Null and a message in `msg` for a bad one.
pub fn parseOffset(text: []const u8, scaling: f64, buf: []u8, msg: *[]const u8) ?Offset {
    if (text.len == 0) return .{ .side = "center" };
    for (offset_sides) |n| if (std.mem.eql(u8, text, n)) return .{ .side = n };
    if (std.mem.eql(u8, text, "end")) return .{ .side = "end" };
    if (text[0] == 'c' and std.mem.startsWith(u8, "center", text)) return .{ .side = "center" };
    var r: Offset = .{};
    var t = text;
    if (t[0] == '#') {
        r.rel = true;
        t = t[1..];
    }
    const comma = std.mem.indexOfScalar(u8, t, ',') orelse {
        msg.* = std.fmt.bufPrint(buf, "bad offset \"{s}\": expected \"x,y\", \"#x,y\", n, ne, e, se, s, sw, w, nw, or center", .{text}) catch "bad offset";
        return null;
    };
    inline for (.{ t[0..comma], t[comma + 1 ..] }, 0..) |part, i| {
        const v = parseDist(part, scaling) orelse {
            msg.* = std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{part}) catch "bad";
            return null;
        };
        const n: i32 = @intFromFloat(std.math.clamp(if (v < 0) v - 0.5 else v + 0.5, -1e9, 1e9));
        if (i == 0) r.x = n else r.y = n;
    }
    return r;
}

/// The text of an offset, as `itemcget` gives it.
pub fn offsetText(gpa: std.mem.Allocator, f: Offset) ![]const u8 {
    if (f.side.len > 0) return try gpa.dupe(u8, f.side);
    return try std.fmt.allocPrint(gpa, "{s}{d},{d}", .{ if (f.rel) "#" else "", f.x, f.y });
}

fn o(name: []const u8, default: []const u8, field: Field) Opt {
    return .{ .name = name, .default = default, .field = field };
}

/// The extension options of each item type but a window.
const ext_common = [_]Opt{
    .{ .name = "-transform", .default = "", .field = .transform, .ext = true },
    xo("-clip", "", .clip),
};

fn xo(name: []const u8, default: []const u8, field: Field) Opt {
    return .{ .name = name, .default = default, .field = field, .ext = true };
}

/// The paint options of a path (ztk#1255).
const paint_ext = [_]Opt{
    xo("-fillopacity", "1", .fill_opacity), xo("-fills", "", .fills),
    xo("-opacity", "1", .opacity),          xo("-strokeopacity", "1", .stroke_opacity),
    xo("-strokes", "", .strokes),           xo("-strokescale", "1", .stroke_scale),
};

/// The default of `-miterlimit`: a corner of less than about 11 degrees
/// has a bevel, as in X11 and Tk. PostScript and PDF have the same default.
pub const miter_limit_default = 10;

/// The paint options of a shape of Tk: those of a path and `-miterlimit`.
const shape_ext = paint_ext ++ [_]Opt{xo("-miterlimit", "10", .miter_limit)};

/// The options of a text item: its place along a path (`along.zig`,
/// ztk#1260), its paint, and its spans (`spans.zig`).
const text_ext = [_]Opt{
    xo("-along", "", .along),               xo("-alongalign", "tangent", .along_align),
    xo("-alongnormal", "0", .along_normal), xo("-alongoffset", "0", .along_offset),
    xo("-fillopacity", "1", .fill_opacity), xo("-opacity", "1", .opacity),
    xo("-spans", "", .spans),
};

const shape_common = [_]Opt{
    o("-activedash", "", .active_dash),           o("-activefill", "", .active_fill),
    o("-activeoutline", "", .active_outline),     o("-activeoutlinestipple", "", .active_outline_stipple),
    o("-activestipple", "", .active_stipple),     o("-activewidth", "0.0", .active_width),
    o("-dash", "", .dash),                        o("-dashoffset", "0", .dash_offset),
    o("-disableddash", "", .disabled_dash),       o("-disabledfill", "", .disabled_fill),
    o("-disabledoutline", "", .disabled_outline), o("-disabledoutlinestipple", "", .disabled_outline_stipple),
    o("-disabledstipple", "", .disabled_stipple), o("-disabledwidth", "0.0", .disabled_width),
};

const rect_opts = shape_common ++ [_]Opt{
    o("-fill", "", .fill),                      o("-offset", "0,0", .offset),
    o("-outline", "black", .outline),           o("-outlineoffset", "0,0", .outline_offset),
    o("-outlinestipple", "", .outline_stipple), o("-state", "", .state),
    o("-stipple", "", .stipple),                o("-tags", "", .tags),
    o("-width", "1.0", .width),
} ++ ext_common ++ shape_ext;

const arc_opts = shape_common ++ [_]Opt{
    o("-extent", "90", .extent),                 o("-fill", "", .fill),
    o("-offset", "0,0", .offset),                o("-outline", "black", .outline),
    o("-outlineoffset", "0,0", .outline_offset), o("-outlinestipple", "", .outline_stipple),
    o("-start", "0", .start),                    o("-state", "", .state),
    o("-stipple", "", .stipple),                 o("-style", "", .arc_style),
    o("-tags", "", .tags),                       o("-width", "1.0", .width),
} ++ ext_common ++ shape_ext;

/// The default text of the option `o` of an item of type `t`. With Tcl
/// 9.1 a polygon has an outline in the item color, and a text has no
/// index for its underline, as Tk 9.1 has.
pub fn defaultOf(t: Type, op: Opt, tcl9: bool) []const u8 {
    if (tcl9 and t == .polygon and op.field == .outline) return @import("canvas.zig").item_color;
    if (tcl9 and op.field == .underline) return "";
    return op.default;
}

const polygon_opts = shape_common ++ [_]Opt{
    o("-fill", "black", .fill),                  o("-joinstyle", "round", .join),
    o("-offset", "0,0", .offset),                o("-outline", "", .outline),
    o("-outlineoffset", "0,0", .outline_offset), o("-outlinestipple", "", .outline_stipple),
    o("-smooth", "0", .smooth),                  o("-splinesteps", "12", .spline_steps),
    o("-state", "", .state),                     o("-stipple", "", .stipple),
    o("-tags", "", .tags),                       o("-width", "1.0", .width),
} ++ ext_common ++ shape_ext;

const line_opts = [_]Opt{
    o("-activedash", "", .active_dash),           o("-activefill", "", .active_fill),
    o("-activestipple", "", .active_stipple),     o("-activewidth", "0.0", .active_width),
    o("-arrow", "none", .arrow),                  o("-arrowshape", "8 10 3", .arrow_shape),
    o("-capstyle", "butt", .cap),                 o("-fill", "black", .fill),
    o("-dash", "", .dash),                        o("-dashoffset", "0", .dash_offset),
    o("-disableddash", "", .disabled_dash),       o("-disabledfill", "", .disabled_fill),
    o("-disabledstipple", "", .disabled_stipple), o("-disabledwidth", "0.0", .disabled_width),
    o("-joinstyle", "round", .join),              o("-offset", "0,0", .offset),
    o("-smooth", "0", .smooth),                   o("-splinesteps", "12", .spline_steps),
    o("-state", "", .state),                      o("-stipple", "", .stipple),
    o("-tags", "", .tags),                        o("-width", "1.0", .width),
} ++ ext_common ++ shape_ext;

/// The options of a path item (ztk#1252). Tk has no path item, so each
/// option shows in the full list.
const path_opts = shape_common ++ [_]Opt{
    o("-capstyle", "butt", .cap),     o("-d", "", .d),
    o("-fill", "", .fill),            o("-fillrule", "nonzero", .fill_rule),
    o("-joinstyle", "miter", .join),  o("-miterlimit", "10", .miter_limit),
    o("-outline", "black", .outline), o("-state", "", .state),
    o("-tags", "", .tags),            o("-width", "1.0", .width),
} ++ ext_common ++ paint_ext;

const text_opts = [_]Opt{
    o("-activefill", "", .active_fill),     o("-activestipple", "", .active_stipple),
    o("-anchor", "center", .anchor),        o("-angle", "0.0", .angle),
    o("-disabledfill", "", .disabled_fill), o("-disabledstipple", "", .disabled_stipple),
    o("-fill", "black", .fill),             o("-font", "TkDefaultFont", .font),
    o("-justify", "left", .justify),        o("-offset", "0,0", .offset),
    o("-state", "", .state),                o("-stipple", "", .stipple),
    o("-tags", "", .tags),                  o("-text", "", .text),
    o("-underline", "-1", .underline),      o("-width", "0", .text_width),
} ++ ext_common ++ text_ext;

const image_opts = [_]Opt{
    o("-activeimage", "", .active_image),     o("-anchor", "center", .anchor),
    o("-disabledimage", "", .disabled_image), o("-image", "", .image),
    o("-state", "", .state),                  o("-tags", "", .tags),
} ++ ext_common ++ [_]Opt{xo("-crop", "", .crop)};

const bitmap_opts = [_]Opt{
    o("-activebackground", "", .active_background),     o("-activebitmap", "", .active_bitmap),
    o("-activeforeground", "", .active_foreground),     o("-anchor", "center", .anchor),
    o("-background", "", .background),                  o("-bitmap", "", .bitmap),
    o("-disabledbackground", "", .disabled_background), o("-disabledbitmap", "", .disabled_bitmap),
    o("-disabledforeground", "", .disabled_foreground), o("-foreground", "#000000", .foreground),
    o("-state", "", .state),                            o("-tags", "", .tags),
} ++ ext_common;

const window_opts = [_]Opt{
    o("-anchor", "center", .anchor), o("-height", "0", .win_height),
    o("-state", "", .state),         o("-tags", "", .tags),
    o("-width", "0", .win_width),    o("-window", "", .window),
};

/// A picture item: a picture of `ztk::draw` at a point, with its
/// transform (docs/commands/draw.md).
const picture_opts = [_]Opt{
    o("-picture", "", .picture), o("-state", "", .state),
    o("-tags", "", .tags),
} ++ ext_common;

/// A group (`groups.zig`): it has no coordinates and no box.
const group_opts = [_]Opt{ o("-state", "", .state), o("-tags", "", .tags) };

pub fn optsOf(t: Type) []const Opt {
    return switch (t) {
        .arc => &arc_opts,
        .bitmap => &bitmap_opts,
        .image => &image_opts,
        .line => &line_opts,
        .oval, .rectangle => &rect_opts,
        .polygon => &polygon_opts,
        .text => &text_opts,
        .window => &window_opts,
        .path => &path_opts,
        .picture => &picture_opts,
        .group => &group_opts,
    };
}

/// The parsed options of an item. The text fields point into the owned
/// option texts of the item.
pub const Attr = struct {
    dash: Dash = .{},
    active_dash: Dash = .{},
    disabled_dash: Dash = .{},
    dash_offset: f32 = 0,
    fill: ?geom.Color = null,
    active_fill: ?geom.Color = null,
    disabled_fill: ?geom.Color = null,
    outline: ?geom.Color = null,
    active_outline: ?geom.Color = null,
    disabled_outline: ?geom.Color = null,
    /// The default black of Tk: the paint uses the color of the theme for it.
    fill_default: bool = false,
    outline_default: bool = false,
    width: f64 = 1,
    active_width: f64 = 0,
    disabled_width: f64 = 0,
    state: State = .inherit,
    arrow: Arrow = .none,
    arrow_shape: [3]f64 = .{ 8, 10, 3 },
    cap: Cap = .butt,
    join: Join = .round,
    smooth: Smooth = .none,
    spline_steps: u32 = 12,
    start: f64 = 0,
    extent: f64 = 90,
    arc_style: ArcStyle = .pieslice,
    anchor: options.Anchor = .center,
    justify: options.Justify = .left,
    angle: f64 = 0,
    font: []const u8 = "TkDefaultFont",
    text: []const u8 = "",
    underline: i64 = -1,
    text_width: f64 = 0,
    image: []const u8 = "",
    active_image: []const u8 = "",
    disabled_image: []const u8 = "",
    bitmap: []const u8 = "",
    active_bitmap: []const u8 = "",
    disabled_bitmap: []const u8 = "",
    /// The names of the bitmaps of the stipples: empty for none.
    stipple: []const u8 = "",
    active_stipple: []const u8 = "",
    disabled_stipple: []const u8 = "",
    outline_stipple: []const u8 = "",
    active_outline_stipple: []const u8 = "",
    disabled_outline_stipple: []const u8 = "",
    /// The origin of the stipple of the fill and of the outline.
    offset: Offset = .{},
    outline_offset: Offset = .{},
    foreground: ?geom.Color = null,
    active_foreground: ?geom.Color = null,
    disabled_foreground: ?geom.Color = null,
    background: ?geom.Color = null,
    active_background: ?geom.Color = null,
    disabled_background: ?geom.Color = null,
    window: []const u8 = "",
    /// The name of the picture of a picture item (`ztk::draw`).
    picture: []const u8 = "",
    win_width: f64 = 0,
    win_height: f64 = 0,
    /// The matrix of `-transform` (`xform.zig`), or null for none.
    transform: ?[6]f64 = null,
    /// The part of the photo of an image item that `-crop {X Y W H}` names,
    /// in pixels of the photo (ztk#1264), or null for all of it.
    crop: ?[4]u32 = null,
    fill_rule: FillRule = .nonzero,
    miter_limit: f64 = miter_limit_default,
    /// The texts of `-fills` and `-strokes` (`paintlist.zig`): empty for none.
    fills: []const u8 = "",
    strokes: []const u8 = "",
    /// The widest layer of `-strokes` with a width of its own, and whether
    /// a layer has the width of the item.
    layer_width: f64 = 0,
    layer_plain: bool = false,
    /// `-clip`: the tag or id of the item whose shape clips this one,
    /// empty for none (ztk#1257). The first match in the display order.
    clip: []const u8 = "",
    opacity: f64 = 1,
    fill_opacity: f64 = 1,
    stroke_opacity: f64 = 1,
    /// `-strokescale`: false keeps the width of the outline in logical
    /// pixels at each zoom (ztk#1266).
    stroke_scale: bool = true,
    /// The list of `-spans` of a text item, with the joined text in
    /// `text`: empty for none.
    spans: []const u8 = "",
    /// `-along`: the item whose path is the base line of a text
    /// (`along.zig`). Empty for a text at its point.
    along: []const u8 = "",
    /// `-alongoffset`: a distance, or with `along_percent` a part of the
    /// length of the path in percent.
    along_offset: f64 = 0,
    along_percent: bool = false,
    along_align: AlongAlign = .tangent,
    along_normal: f64 = 0,

    /// True when the item has an outline or a layer of `-strokes`, which
    /// needs no `-outline`.
    pub fn stroked(a: *const Attr) bool {
        return a.outline != null or a.strokes.len > 0;
    }

    /// The width of the widest stroke of an item whose own width is
    /// `width`: the layers of `-strokes` take the place of the outline.
    pub fn reach(a: *const Attr, width: f64) f64 {
        if (a.strokes.len == 0) return width;
        return @max(a.layer_width, if (a.layer_plain) width else 0);
    }
};

/// `-alongalign`: the glyphs stay upright, or turn to the path.
pub const AlongAlign = enum { none, tangent };

/// True when `text` is good path data.
fn checkPath(text: []const u8) ?void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    _ = @import("../draw/pathdata.zig").parse(arena.allocator(), text) catch return null;
}

/// The parse error of an option: the message of `wish`.
pub const ParseError = struct { msg: []const u8 };

/// A screen distance with a unit (c, i, m, p) as a float, in logical pixels.
/// An angle in degrees in [0, 360).
fn turn(v: f64) f64 {
    const r = v - @trunc(v / 360) * 360;
    return if (r < 0) r + 360 else r;
}

/// The text of a number as `%.<prec>g` of C gives it: `prec` significant
/// digits, no zeros at the end, and an exponent only for a very large or
/// small number. A negative zero is `-0`, as in wish.
pub fn fmtG(buf: []u8, v: f64, comptime prec: u8) []const u8 {
    if (!std.math.isFinite(v)) return "0";
    if (v == 0) return if (std.math.signbit(v)) "-0" else "0";
    var tmp: [64]u8 = undefined;
    const sci = std.fmt.bufPrint(&tmp, std.fmt.comptimePrint("{{e:.{d}}}", .{prec - 1}), .{v}) catch return "0";
    const e_at = std.mem.indexOfScalar(u8, sci, 'e') orelse return "0";
    const exp = std.fmt.parseInt(i32, sci[e_at + 1 ..], 10) catch return "0";
    const neg = sci[0] == '-';
    var digits: [32]u8 = undefined;
    var nd: usize = 0;
    for (sci[0..e_at]) |ch| if (ch >= '0' and ch <= '9') {
        digits[nd] = ch;
        nd += 1;
    };
    // The digits that matter: no zeros at the end.
    while (nd > 1 and digits[nd - 1] == '0') nd -= 1;
    var w = std.Io.Writer.fixed(buf);
    if (neg) w.writeByte('-') catch {};
    if (exp < -4 or exp >= prec) {
        w.writeByte(digits[0]) catch {};
        if (nd > 1) {
            w.writeByte('.') catch {};
            w.writeAll(digits[1..nd]) catch {};
        }
        w.print("e{c}{d:0>2}", .{ @as(u8, if (exp < 0) '-' else '+'), @abs(exp) }) catch {};
    } else if (exp < 0) {
        w.writeAll("0.") catch {};
        for (0..@intCast(-exp - 1)) |_| w.writeByte('0') catch {};
        w.writeAll(digits[0..nd]) catch {};
    } else {
        const int_len: usize = @intCast(exp + 1);
        for (0..int_len) |i| w.writeByte(if (i < nd) digits[i] else '0') catch {};
        if (nd > int_len) {
            w.writeByte('.') catch {};
            w.writeAll(digits[int_len..nd]) catch {};
        }
    }
    return w.buffered();
}

/// The text that `itemcget` gives for the value of `field` in `a`, as
/// Tk gives it: a width or an angle as a double, the steps of a spline
/// in [1, 100], a word that the script can shorten in full, an
/// `-arrowshape` in pixels with 5 digits, and a `-dashoffset` in whole
/// pixels. Null for the other fields: the text as given.
pub fn canonical(gpa: std.mem.Allocator, field: Field, a: *const Attr) !?[]const u8 {
    const v: f64 = switch (field) {
        .width => a.width,
        .active_width => a.active_width,
        .disabled_width => a.disabled_width,
        .start => a.start,
        .extent => a.extent,
        .angle => a.angle,
        .spline_steps => return try std.fmt.allocPrint(gpa, "{d}", .{a.spline_steps}),
        .offset => return try offsetText(gpa, a.offset),
        .outline_offset => return try offsetText(gpa, a.outline_offset),
        .smooth => return try gpa.dupe(u8, switch (a.smooth) {
            .none => "0",
            .bezier => "true",
            .raw => "raw",
        }),
        .arrow => return try gpa.dupe(u8, @tagName(a.arrow)),
        .cap => return try gpa.dupe(u8, @tagName(a.cap)),
        .join => return try gpa.dupe(u8, @tagName(a.join)),
        .arc_style => return try gpa.dupe(u8, @tagName(a.arc_style)),
        // `-anchor c` reads as center, as in Tk.
        .anchor => return try gpa.dupe(u8, options.anchor_words[@backingInt(a.anchor)]),
        .justify => return try gpa.dupe(u8, @tagName(a.justify)),
        .state => return try gpa.dupe(u8, if (a.state == .inherit) "" else @tagName(a.state)),
        .arrow_shape => {
            var b: [3][64]u8 = undefined;
            const s = a.arrow_shape;
            return try std.fmt.allocPrint(gpa, "{s} {s} {s}", .{ fmtG(&b[0], s[0], 5), fmtG(&b[1], s[1], 5), fmtG(&b[2], s[2], 5) });
        },
        .dash_offset => return try std.fmt.allocPrint(gpa, "{d}", .{a.dash_offset}),
        else => return null,
    };
    return try options.formatDouble(gpa, v);
}

pub fn parseDist(text: []const u8, scaling: f64) ?f64 {
    const t = std.mem.trim(u8, text, " \t");
    if (t.len == 0) return null;
    var end = t.len;
    var mul: f64 = 1;
    switch (t[t.len - 1]) {
        'c' => mul = 72.0 / 2.54 * scaling,
        'i' => mul = 72.0 * scaling,
        'm' => mul = 72.0 / 25.4 * scaling,
        'p' => mul = scaling,
        else => end = t.len,
    }
    if (mul != 1 or (t[t.len - 1] == 'p')) end = t.len - 1;
    const v = std.fmt.parseFloat(f64, std.mem.trim(u8, t[0..end], " ")) catch return null;
    if (!std.math.isFinite(v) or @abs(v) > 1e9) return null;
    return v * mul;
}

fn parseColor(text: []const u8, buf: []u8) union(enum) { ok: ?geom.Color, err: []const u8 } {
    if (text.len == 0) return .{ .ok = null };
    if (geom.Color.parseTkAlpha(text)) |c| return .{ .ok = c };
    const m = std.fmt.bufPrint(buf, "{s} color name \"{s}\"", .{ if (text[0] == '#') "invalid" else "unknown", text }) catch "bad color";
    return .{ .err = m };
}

/// Parses a dash pattern: a list of integers from 1 to 255, or a text of
/// the characters `.`, `,`, `-`, `_`, and space.
/// The first word of a dash list that is no integer in 1..255, for the
/// message of the error, as Tk names it: the whole text if none.
fn badDash(text: []const u8) []const u8 {
    var it = std.mem.tokenizeAny(u8, text, " \t");
    while (it.next()) |w| {
        const v = std.fmt.parseInt(i64, w, 0) catch return w;
        if (v < 1 or v > 255) return w;
    }
    return text;
}

pub fn parseDash(text: []const u8, d: *Dash) bool {
    d.* = .{};
    const t = std.mem.trim(u8, text, " ");
    if (t.len == 0) return true;
    var all_chars = true;
    for (text) |c| switch (c) {
        '.', ',', '-', '_', ' ' => {},
        else => all_chars = false,
    };
    if (all_chars) {
        d.chars = true;
        for (text) |c| {
            if (d.n + 2 > d.v.len) break;
            switch (c) {
                ' ' => {
                    if (d.n > 0) d.v[d.n - 1] +|= 1;
                    continue;
                },
                '.' => d.v[d.n] = 2,
                ',' => d.v[d.n] = 4,
                '-' => d.v[d.n] = 6,
                '_' => d.v[d.n] = 8,
                else => unreachable,
            }
            d.v[d.n + 1] = 4;
            d.n += 2;
        }
        return true;
    }
    var it = std.mem.tokenizeAny(u8, t, " \t");
    while (it.next()) |w| {
        const v = std.fmt.parseInt(i64, w, 10) catch return false;
        if (v < 1 or v > 255) return false;
        if (d.n == d.v.len) break;
        d.v[d.n] = @intCast(v);
        d.n += 1;
    }
    // An odd count repeats once, as X does.
    if (d.n % 2 == 1 and d.n * 2 <= d.v.len) {
        const n = d.n;
        for (0..n) |i| d.v[n + i] = d.v[i];
        d.n *= 2;
    } else if (d.n % 2 == 1) d.n -= 1;
    return true;
}

fn word(comptime E: type, text: []const u8, words: []const []const u8) ?E {
    if (text.len == 0) return null;
    for (words, 0..) |w, i| if (std.mem.startsWith(u8, w, text)) return @fromBackingInt(@intCast(i));
    return null;
}

/// Checks a name: an image, a bitmap, or a window. Null is a good name.
pub const Names = struct {
    ctx: *anyopaque,
    image: *const fn (ctx: *anyopaque, name: []const u8) bool,
    /// Gives an error message for a bad bitmap name.
    bitmap: *const fn (ctx: *anyopaque, name: []const u8) ?[]const u8,
    window: *const fn (ctx: *anyopaque, name: []const u8) ?[]const u8,
    /// The messages and the indices of Tk 9.1.
    tcl9: bool = false,
};

/// Parses one option into the attributes. Returns an error message, or null.
pub fn parse(a: *Attr, field: Field, text: []const u8, scaling: f64, names: Names, buf: []u8) ?[]const u8 {
    switch (field) {
        .ignore, .tags => {},
        .clip => a.clip = text,
        // The data of a path: `create.zig` keeps the segments of the item.
        .d => _ = checkPath(text) orelse return std.fmt.bufPrint(buf, "bad path data \"{s}\"", .{text}) catch "bad path data",
        .fill_rule => a.fill_rule = std.meta.stringToEnum(FillRule, text) orelse
            return std.fmt.bufPrint(buf, "bad fill rule \"{s}\": must be nonzero or evenodd", .{text}) catch "bad fill rule",
        .miter_limit => {
            const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return std.fmt.bufPrint(buf, "expected floating-point number but got \"{s}\"", .{text}) catch "bad";
            if (!std.math.isFinite(v) or v < 1) return std.fmt.bufPrint(buf, "bad miter limit \"{s}\": must be a number of 1 or more", .{text}) catch "bad";
            a.miter_limit = v;
        },
        .fills, .strokes => {
            var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
            defer arena.deinit();
            var msg: []const u8 = "bad list";
            const layers = @import("paintlist.zig").parse(arena.allocator(), text, field == .strokes, scaling, &msg, buf) catch return msg;
            if (field == .fills) a.fills = text else {
                a.strokes = text;
                a.layer_width = 0;
                a.layer_plain = false;
                for (layers) |l| if (l.width) |x| {
                    a.layer_width = @max(a.layer_width, x);
                } else {
                    a.layer_plain = true;
                };
            }
        },
        .spans => {
            var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
            defer arena.deinit();
            var msg: []const u8 = "bad spans";
            _ = @import("spans.zig").parse(arena.allocator(), text, scaling, &msg, buf) catch return msg;
            a.spans = text;
        },
        .stroke_scale => a.stroke_scale = options.parseBool(text) orelse return std.fmt.bufPrint(buf, "expected boolean value but got \"{s}\"", .{text}) catch "bad",
        .opacity, .fill_opacity, .stroke_opacity => {
            const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return std.fmt.bufPrint(buf, "expected floating-point number but got \"{s}\"", .{text}) catch "bad";
            if (!std.math.isFinite(v)) return std.fmt.bufPrint(buf, "expected floating-point number but got \"{s}\"", .{text}) catch "bad";
            const c = std.math.clamp(v, 0, 1);
            switch (field) {
                .opacity => a.opacity = c,
                .fill_opacity => a.fill_opacity = c,
                else => a.stroke_opacity = c,
            }
        },
        .along => a.along = std.mem.trim(u8, text, " \t\r\n"),
        .along_offset => {
            const t = std.mem.trim(u8, text, " \t");
            const percent = std.mem.endsWith(u8, t, "%");
            const v = parseDist(if (percent) t[0 .. t.len - 1] else t, if (percent) 0 else scaling);
            // A unit in a percentage, such as "5c%", is an error.
            if (v == null or (percent and !std.ascii.isDigit(t[t.len -| 2]) and t[t.len -| 2] != '.'))
                return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{text}) catch "bad screen distance";
            a.along_offset = v.?;
            a.along_percent = percent;
        },
        .along_normal => a.along_normal = parseDist(text, scaling) orelse
            return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{text}) catch "bad screen distance",
        .along_align => a.along_align = word(AlongAlign, text, &.{ "none", "tangent" }) orelse
            return std.fmt.bufPrint(buf, "bad alignment \"{s}\": must be none or tangent", .{text}) catch "bad alignment",
        .crop => a.crop = parseCrop(text) orelse
            return std.fmt.bufPrint(buf, "bad crop \"{s}\": must be a list of x, y, width, and height", .{text}) catch "bad crop",
        .transform => a.transform = @import("xform.zig").parse(text) catch
            return std.fmt.bufPrint(buf, "bad transform \"{s}\": must be a list of 6 numbers", .{text}) catch "bad transform",
        .dash, .active_dash, .disabled_dash => {
            const d = switch (field) {
                .dash => &a.dash,
                .active_dash => &a.active_dash,
                else => &a.disabled_dash,
            };
            if (!parseDash(text, d)) return std.fmt.bufPrint(buf, "expected integer in the range 1..255 but got \"{s}\"", .{badDash(text)}) catch "bad dash";
        },
        .dash_offset => a.dash_offset = @floatCast(@round(parseDist(text, scaling) orelse return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{text}) catch "bad") + 0),
        .fill, .active_fill, .disabled_fill, .outline, .active_outline, .disabled_outline, .foreground, .active_foreground, .disabled_foreground, .background, .active_background, .disabled_background => {
            const r = parseColor(text, buf);
            const c = switch (r) {
                .ok => |c| c,
                .err => |m| return m,
            };
            switch (field) {
                .fill => a.fill = c,
                .active_fill => a.active_fill = c,
                .disabled_fill => a.disabled_fill = c,
                .outline => a.outline = c,
                .active_outline => a.active_outline = c,
                .disabled_outline => a.disabled_outline = c,
                .foreground => a.foreground = c,
                .active_foreground => a.active_foreground = c,
                .disabled_foreground => a.disabled_foreground = c,
                .background => a.background = c,
                .active_background => a.active_background = c,
                else => a.disabled_background = c,
            }
        },
        .width, .active_width, .disabled_width, .text_width, .win_width, .win_height => {
            const v = parseDist(text, scaling) orelse return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{text}) catch "bad";
            // A negative width of an outline is an error in Tk, and the
            // others stay at 0.
            if (v < 0 and (field == .width or field == .active_width or field == .disabled_width))
                return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{text}) catch "bad";
            switch (field) {
                .width => a.width = @max(v, 0),
                .active_width => a.active_width = @max(v, 0),
                .disabled_width => a.disabled_width = @max(v, 0),
                .text_width => a.text_width = @max(v, 0),
                .win_width => a.win_width = @max(v, 0),
                else => a.win_height = @max(v, 0),
            }
        },
        .state => {
            if (text.len == 0) {
                a.state = .inherit;
            } else a.state = word(State, text, &.{ "", "normal", "disabled", "hidden" }) orelse
                return std.fmt.bufPrint(buf, "bad state value \"{s}\": must be normal, hidden, or disabled", .{text}) catch "bad";
        },
        .arrow => a.arrow = if (text.len == 0) .none else word(Arrow, text, &.{ "none", "first", "last", "both" }) orelse
            return std.fmt.bufPrint(buf, "bad arrow spec \"{s}\": must be none, first, last, or both", .{text}) catch "bad",
        .arrow_shape => {
            var it = std.mem.tokenizeAny(u8, text, " \t");
            var v: [3]f64 = undefined;
            var n: usize = 0;
            while (it.next()) |w| {
                if (n == 3) {
                    n = 4;
                    break;
                }
                v[n] = parseDist(w, scaling) orelse {
                    n = 4;
                    break;
                };
                n += 1;
            }
            if (n != 3) return std.fmt.bufPrint(buf, "bad arrow shape \"{s}\": must be list with three numbers", .{text}) catch "bad arrow shape";
            a.arrow_shape = v;
        },
        .cap => a.cap = word(Cap, text, &.{ "butt", "projecting", "round" }) orelse
            return std.fmt.bufPrint(buf, "bad cap style \"{s}\": must be butt, projecting, or round", .{text}) catch "bad",
        .join => a.join = word(Join, text, &.{ "bevel", "miter", "round" }) orelse
            return std.fmt.bufPrint(buf, "bad join style \"{s}\": must be bevel, miter, or round", .{text}) catch "bad",
        .smooth => {
            // A prefix of a method name first, then a boolean, as
            // TkSmoothParseProc of generic/tkCanvUtil.c of Tk 8.6.16.
            if (text.len == 0) {
                a.smooth = .none;
            } else if (std.mem.startsWith(u8, "raw", text)) {
                a.smooth = .raw;
            } else if (std.mem.startsWith(u8, "bezier", text)) {
                a.smooth = .bezier;
            } else {
                const b = options.parseBool(text) orelse return std.fmt.bufPrint(buf, "expected boolean value but got \"{s}\"", .{text}) catch "bad";
                a.smooth = if (b) .bezier else .none;
            }
        },
        .spline_steps, .underline => {
            // -underline of Tk 9 is an index (TK_OPTION_INDEX of
            // generic/tkConfig.c at core-9-1-0).
            if (field == .underline and names.tcl9) {
                a.underline = (options.Index9.parse(text) orelse return std.fmt.bufPrint(buf, "bad index \"{s}\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"", .{text}) catch "bad").fromStart();
                return null;
            }
            const v = std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0) catch return std.fmt.bufPrint(buf, "expected integer but got \"{s}\"", .{text}) catch "bad";
            if (field == .underline) a.underline = v else a.spline_steps = @intCast(std.math.clamp(v, 1, 100));
        },
        .start, .extent, .angle => {
            const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return std.fmt.bufPrint(buf, "expected floating-point number but got \"{s}\"", .{text}) catch "bad";
            if (!std.math.isFinite(v)) return std.fmt.bufPrint(buf, "expected floating-point number but got \"{s}\"", .{text}) catch "bad";
            // As Tk: a start and an angle in [0, 360), and an extent
            // in (-360, 360), with the turns cut toward zero.
            switch (field) {
                .start => a.start = turn(v),
                .extent => a.extent = v - @trunc(v / 360) * 360,
                else => a.angle = turn(v),
            }
        },
        .arc_style => {
            if (text.len == 0) {
                a.arc_style = .pieslice;
            } else a.arc_style = word(ArcStyle, text, &.{ "pieslice", "chord", "arc" }) orelse
                return std.fmt.bufPrint(buf, "bad -style option \"{s}\": must be arc, chord, or pieslice", .{text}) catch "bad";
        },
        .anchor => {
            const found = @import("../options.zig").anchorIndex(text);
            // Tk 9.1 says "bad anchor" (canvText.test 1.2).
            a.anchor = @fromBackingInt(@intCast(found orelse return std.fmt.bufPrint(buf, "{s} \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{ if (!names.tcl9) "bad anchor position" else if (text.len == 0) "ambiguous anchor" else "bad anchor", text }) catch "bad"));
        },
        .justify => {
            const j = word(options.Justify, text, &.{ "left", "center", "right" }) orelse
                return std.fmt.bufPrint(buf, "{s} justification \"{s}\": must be left, right, or center", .{ if (names.tcl9 and text.len == 0) "ambiguous" else "bad", text }) catch "bad";
            a.justify = j;
        },
        .font => {
            // An empty name names no font.
            if (std.mem.trim(u8, text, " \t").len == 0) return std.fmt.bufPrint(buf, "font \"{s}\" doesn't exist", .{text}) catch "bad";
            a.font = text;
        },
        .text => a.text = text,
        .image, .active_image, .disabled_image => {
            if (text.len > 0 and !names.image(names.ctx, text)) return std.fmt.bufPrint(buf, "image \"{s}\" doesn't exist", .{text}) catch "bad";
            switch (field) {
                .image => a.image = text,
                .active_image => a.active_image = text,
                else => a.disabled_image = text,
            }
        },
        .stipple, .active_stipple, .disabled_stipple, .outline_stipple, .active_outline_stipple, .disabled_outline_stipple => {
            if (text.len > 0) if (names.bitmap(names.ctx, text)) |m| return m;
            switch (field) {
                .stipple => a.stipple = text,
                .active_stipple => a.active_stipple = text,
                .disabled_stipple => a.disabled_stipple = text,
                .outline_stipple => a.outline_stipple = text,
                .active_outline_stipple => a.active_outline_stipple = text,
                else => a.disabled_outline_stipple = text,
            }
        },
        .offset, .outline_offset => {
            var msg: []const u8 = "bad offset";
            const f = parseOffset(text, scaling, buf, &msg) orelse return msg;
            if (field == .offset) a.offset = f else a.outline_offset = f;
        },
        .bitmap, .active_bitmap, .disabled_bitmap => {
            if (text.len > 0) if (names.bitmap(names.ctx, text)) |m| return m;
            switch (field) {
                .bitmap => a.bitmap = text,
                .active_bitmap => a.active_bitmap = text,
                else => a.disabled_bitmap = text,
            }
        },
        .window => {
            if (text.len > 0) if (names.window(names.ctx, text)) |m| return m;
            a.window = text;
        },
        .picture => a.picture = text,
    }
    return null;
}

// ---- Geometry ----

pub const Pt = path.Pt;

/// The integer bounding box of Tk, or null for an item with no area.
pub const Box = [4]i32;

/// The whole pixels of a pen of the width V. A unit can make a width
/// larger than each coordinate: with this limit, the size of a box still
/// has a place in an i32.
fn penSide(v: f64) i32 {
    return @intFromFloat(std.math.clamp(@floor(v), 0, 5e7));
}

fn fl(v: f64) i32 {
    return @intFromFloat(std.math.clamp(@floor(v), -1e9, 1e9));
}

fn cl(v: f64) i32 {
    return @intFromFloat(std.math.clamp(@ceil(v), -1e9, 1e9));
}

/// `TkIncludePoint`: a point adds 0.5 and drops the fraction toward zero, as a C cast does.
fn include(b: *Box, x: f64, y: f64) void {
    const ix: i32 = @intFromFloat(std.math.clamp(@trunc(x + 0.5), -1e9, 1e9));
    const iy: i32 = @intFromFloat(std.math.clamp(@trunc(y + 0.5), -1e9, 1e9));
    b[0] = @min(b[0], ix);
    b[1] = @min(b[1], iy);
    b[2] = @max(b[2], ix);
    b[3] = @max(b[3], iy);
}

pub fn boxOfPoints(c: []const f64) Box {
    var b: Box = .{ fl(c[0]), fl(c[1]), fl(c[0]), fl(c[1]) };
    var i: usize = 2;
    while (i + 1 < c.len) : (i += 2) include(&b, c[i], c[i + 1]);
    return b;
}

/// The tip of the miter of a joint at `p`, with `h` on each side of the
/// line: it reaches past the corner along the bisector of the angle, `h`
/// over the sine of half the angle. `u` and `v` are the unit vectors from
/// `p` along its two segments. Null for a straight line, and for a corner
/// with a bevel: one whose miter is longer than `limit` times the width of
/// the line. With the default limit it is one sharper than 11 degrees, as
/// in X11.
pub fn miterTip(p: [2]f64, u: [2]f64, v: [2]f64, h: f64, limit: f64) ?[2]f64 {
    const ang = std.math.acos(std.math.clamp(u[0] * v[0] + u[1] * v[1], -1, 1));
    if (ang >= std.math.pi - 1e-9) return null;
    if (limit == miter_limit_default) {
        if (ang < 11.0 * std.math.pi / 180.0) return null;
    } else if (!(@sin(ang / 2) * limit > 1)) return null;
    const bx = u[0] + v[0];
    const by = u[1] + v[1];
    const lb = @sqrt(bx * bx + by * by);
    if (lb == 0) return null;
    const len = h / @sin(ang / 2);
    return .{ p[0] - bx / lb * len, p[1] - by / lb * len };
}

/// Adds the miter of each joint of a polyline to the box.
pub fn includeMiters(b: *Box, c: []const f64, width: f64, closed: bool, limit: f64) void {
    const n = c.len / 2;
    if (n < 3 and !closed) return;
    for (if (closed) 0 else 1..if (closed) n else n - 1) |k| {
        const p: [2]f64 = .{ c[2 * k], c[2 * k + 1] };
        const pk = (k + n - 1) % n;
        const nk = (k + 1) % n;
        const u: [2]f64 = .{ c[2 * pk] - p[0], c[2 * pk + 1] - p[1] };
        const v: [2]f64 = .{ c[2 * nk] - p[0], c[2 * nk + 1] - p[1] };
        const lu = @sqrt(u[0] * u[0] + u[1] * u[1]);
        const lv = @sqrt(v[0] * v[0] + v[1] * v[1]);
        if (lu == 0 or lv == 0) continue;
        if (miterTip(p, .{ u[0] / lu, u[1] / lu }, .{ v[0] / lv, v[1] / lv }, width / 2, limit)) |t| include(b, t[0], t[1]);
    }
}

/// The two corners of a rectangle, oval, or arc in order.
pub fn corners(c: []const f64) [4]f64 {
    return .{ @min(c[0], c[2]), @min(c[1], c[3]), @max(c[0], c[2]), @max(c[1], c[3]) };
}

/// The points of an arc on its oval, from `start` by `extent` degrees,
/// counterclockwise on the screen, as in Tk.
pub fn arcPoints(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Pt), c: [4]f64, start: f64, extent: f64, sx: f64, sy: f64, ox: f64, oy: f64) !void {
    const cx = (c[0] + c[2]) / 2;
    const cy = (c[1] + c[3]) / 2;
    const rx = (c[2] - c[0]) / 2;
    const ry = (c[3] - c[1]) / 2;
    const r = @max(@abs(rx * sx), @abs(ry * sy));
    // The count of steps, limited as a float before the cast: a radius
    // after a huge scale gave a value with no integer, and a value that is
    // no number gives the most steps.
    const want = @ceil(r * @abs(extent) / 90.0 * 0.6) + 4;
    const n: usize = if (std.math.isNan(want)) 720 else @intFromFloat(std.math.clamp(want, 4, 720));
    for (0..n + 1) |i| {
        const t = (start + extent * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n))) * std.math.pi / 180.0;
        try out.append(gpa, .{ .x = @floatCast((cx + rx * @cos(t)) * sx + ox), .y = @floatCast((cy - ry * @sin(t)) * sy + oy) });
    }
}

/// The bounding box of an item for `bbox`, with the rules of Tk.
pub fn bbox(t: Type, a: *const Attr, coords: []const f64, width: f64, extra: [4]f64) ?Box {
    switch (t) {
        .rectangle, .oval => {
            if (coords.len < 4) return null;
            const c = corners(coords);
            const bloat: f64 = if (!a.stroked()) 0 else @floor((width + 1) / 2);
            if (a.transform == null) {
                // Each edge at its nearest pixel. A box with no width or no
                // height has one pixel, as in wish.
                const x: [2]f64 = .{ @floor(c[0] + 0.5), @floor(c[2] + 0.5) };
                const y: [2]f64 = .{ @floor(c[1] + 0.5), @floor(c[3] + 0.5) };
                return .{ fl(x[0] - bloat), fl(y[0] - bloat), fl(@max(x[1], x[0] + 1) + bloat), fl(@max(y[1], y[0] + 1) + bloat) };
            }
            return .{ fl(c[0] - bloat), fl(c[1] - bloat), cl(c[2] + bloat), cl(c[3] + bloat) };
        },
        .arc => {
            if (coords.len < 4) return null;
            const c = corners(coords);
            // The ends of the arc, the center of a pieslice, and each of
            // the four sides of the oval that the arc passes. wish 8.6.16
            // and 9.1.0 give the same boxes.
            const cx = (c[0] + c[2]) / 2;
            const cy = (c[1] + c[3]) / 2;
            var b: Box = undefined;
            for ([_]f64{ a.start, a.start + a.extent }, 0..) |deg, k| {
                const rad = std.math.degreesToRadians(deg);
                const x = cx + (c[2] - c[0]) / 2 * @cos(rad);
                const y = cy - (c[3] - c[1]) / 2 * @sin(rad);
                if (k == 0) b = .{ fl(x), fl(y), fl(x), fl(y) } else include(&b, x, y);
            }
            if (a.arc_style == .pieslice) include(&b, cx, cy);
            const sides = [4][2]f64{ .{ c[2], cy }, .{ cx, c[1] }, .{ c[0], cy }, .{ cx, c[3] } };
            for (sides, 0..) |p, k| {
                const turn_to = @as(f64, @floatFromInt(k)) * 90 - a.start;
                if (@mod(if (a.extent < 0) -turn_to else turn_to, 360) < @abs(a.extent)) include(&b, p[0], p[1]);
            }
            // The half of the outline, of at least one pixel, and one more.
            const wd: i32 = if (!a.stroked()) 0 else penSide((@max(width, 1) + 1) / 2);
            return .{ b[0] - wd - 1, b[1] - wd - 1, b[2] + wd + 1, b[3] + wd + 1 };
        },
        .line => {
            if (coords.len < 4) return null;
            const n = coords.len;
            const first = a.arrow == .first or a.arrow == .both;
            const last = a.arrow == .last or a.arrow == .both;
            // The ends of a line with arrowheads are their necks. The box
            // has these, then the tips.
            var heads: [2]ArrowPoly64 = undefined;
            if (first) heads[0] = arrowPoly64(coords[0], coords[1], coords[2], coords[3], a.arrow_shape, width);
            if (last) heads[1] = arrowPoly64(coords[n - 2], coords[n - 1], coords[n - 4], coords[n - 3], a.arrow_shape, width);
            var b = boxOfPoints(if (first) &heads[0].neck else coords[0..2]);
            var i: usize = 2;
            while (i + 1 < n) : (i += 2) {
                const q: [2]f64 = if (last and i + 2 == n) heads[1].neck else .{ coords[i], coords[i + 1] };
                include(&b, q[0], q[1]);
            }
            if (first) include(&b, coords[0], coords[1]);
            if (last) include(&b, coords[n - 2], coords[n - 1]);
            const wd: i32 = @max(penSide(width + 0.5), 1);
            b = .{ b[0] - wd, b[1] - wd, b[2] + wd, b[3] + wd };
            if (first) for (heads[0].poly) |p| include(&b, p[0], p[1]);
            if (last) for (heads[1].poly) |p| include(&b, p[0], p[1]);
            if (a.join == .miter) includeMiters(&b, coords, width, false, a.miter_limit);
            return .{ b[0] - 1, b[1] - 1, b[2] + 1, b[3] + 1 };
        },
        .polygon => {
            if (coords.len < 2) return null;
            // A last point on the first one closes the polygon and is not
            // a corner of its own.
            const n = coords.len;
            const open = if (n > 2 and coords[0] == coords[n - 2] and coords[1] == coords[n - 1]) coords[0 .. n - 2] else coords;
            var b = boxOfPoints(open);
            if (a.stroked() and width > 0) {
                const wd: i32 = @divTrunc(penSide(width + 0.5) + 1, 2);
                b = .{ b[0] - wd, b[1] - wd, b[2] + wd, b[3] + wd };
            }
            if (a.stroked() and a.join == .miter) includeMiters(&b, open, width, true, a.miter_limit);
            return .{ b[0] - 1, b[1] - 1, b[2] + 1, b[3] + 1 };
        },
        // A path: `extra` is the box of its flattened points (`pathitem.zig`).
        .path => {
            if (extra[2] < extra[0] or extra[3] < extra[1]) return null;
            const wd: f64 = if (!a.stroked()) 0 else @floor(width + 0.5);
            return .{ fl(extra[0] - wd) - 1, fl(extra[1] - wd) - 1, cl(extra[2] + wd) + 1, cl(extra[3] + wd) + 1 };
        },
        // The size of these items comes from the caller: the text, the image, or the window.
        .text, .image, .bitmap, .window, .picture => {
            if (coords.len < 2 or extra[2] <= extra[0] or extra[3] <= extra[1]) return null;
            return .{ fl(extra[0]), fl(extra[1]), cl(extra[2]), cl(extra[3]) };
        },
        // `bbox` of a group is the union of its items (`groups.box`).
        .group => return null,
    }
}

/// The top-left corner of an image, a bitmap, or a window at a point, as
/// Tk computes it: the point rounds to a pixel, a center anchor moves by
/// the half size rounded down, and an anchor on the far side by the whole
/// size (canvImg-6.8 to 6.10, with an image 15 high).
pub fn anchorPixel(an: options.Anchor, x: f64, y: f64, w: f64, h: f64) [2]f64 {
    const rx = @trunc(x + (if (x >= 0) @as(f64, 0.5) else -0.5));
    const ry = @trunc(y + (if (y >= 0) @as(f64, 0.5) else -0.5));
    const dx: f64 = switch (an) {
        .nw, .w, .sw => 0,
        .n, .center, .s => @floor(w / 2),
        .ne, .e, .se => w,
    };
    const dy: f64 = switch (an) {
        .nw, .n, .ne => 0,
        .w, .center, .e => @floor(h / 2),
        .sw, .s, .se => h,
    };
    return .{ rx - dx, ry - dy };
}

/// The top-left corner of a box of size w by h at a point, by an anchor.
pub fn anchorOrigin(an: options.Anchor, x: f64, y: f64, w: f64, h: f64) [2]f64 {
    const dx: f64 = switch (an) {
        .nw, .w, .sw => 0,
        .n, .center, .s => w / 2,
        .ne, .e, .se => w,
    };
    const dy: f64 = switch (an) {
        .nw, .n, .ne => 0,
        .w, .center, .e => h / 2,
        .sw, .s, .se => h,
    };
    return .{ x - dx, y - dy };
}

pub const ArrowPoly = struct { poly: [6]Pt, neck: Pt };
pub const ArrowPoly64 = struct { poly: [6][2]f64, neck: [2]f64 };

/// The arrowhead at the end (px, py) of a line that comes from (qx, qy),
/// and the new end of the line inside it. `shape` is `-arrowshape`, as
/// the manual page of canvas gives it: the distance along the line from
/// the neck to the tip, the distance along the line from the wing points
/// to the tip, and the distance from the edge of the line out to the wing
/// points. The points of `.c postscript` of wish 8.6 fit this shape with
/// 0.001 more on each distance, so the polygon has that too.
pub fn arrowPoly(px: f64, py: f64, qx: f64, qy: f64, shape: [3]f64, width: f64) ArrowPoly {
    const r64 = arrowPoly64(px, py, qx, qy, shape, width);
    var r: ArrowPoly = undefined;
    for (r64.poly, 0..) |q, i| r.poly[i] = .{ .x = @floatCast(q[0]), .y = @floatCast(q[1]) };
    r.neck = .{ .x = @floatCast(r64.neck[0]), .y = @floatCast(r64.neck[1]) };
    return r;
}

/// `arrowPoly` in f64, for the PostScript of Tk, which prints the points
/// with 15 digits.
pub fn arrowPoly64(px: f64, py: f64, qx: f64, qy: f64, shape: [3]f64, width: f64) ArrowPoly64 {
    const neck = shape[0] + 0.001;
    const wing = shape[1] + 0.001;
    const out = shape[2] + 0.001;
    const half = width / 2;
    // A unit vector toward the tip, and one to its side.
    const dx = px - qx;
    const dy = py - qy;
    const len = @sqrt(dx * dx + dy * dy);
    const u: [2]f64 = if (len == 0) .{ 0, 0 } else .{ dx / len, dy / len };
    const side: [2]f64 = .{ -u[1], u[0] };
    const At = struct {
        fn f(tip: [2]f64, dir: [2]f64, nrm: [2]f64, back: f64, off: f64) [2]f64 {
            return .{ tip[0] - back * dir[0] + off * nrm[0], tip[1] - back * dir[1] + off * nrm[1] };
        }
    };
    const tip: [2]f64 = .{ px, py };
    // A back edge runs from a wing point to the neck on the middle of the
    // line, and crosses the edge of the line at this distance from the tip.
    const back_cross = wing + out / (half + out) * (neck - wing);
    // A front edge runs from the tip to a wing point, and crosses the edge
    // of the line here. The line ends halfway between the two crossings.
    const front_cross = wing * half / (half + out);
    var r: ArrowPoly64 = undefined;
    r.poly[0] = .{ px, py };
    r.poly[1] = At.f(tip, u, side, wing, -(half + out));
    r.poly[2] = At.f(tip, u, side, back_cross, -half);
    r.poly[3] = At.f(tip, u, side, back_cross, half);
    r.poly[4] = At.f(tip, u, side, wing, half + out);
    r.poly[5] = r.poly[0];
    r.neck = At.f(tip, u, side, (back_cross + front_cross) / 2, 0);
    return r;
}

/// The points of a smooth line through the coordinates (Tk's
/// `TkMakeBezierCurve`): each inner point is the control point of a
/// curve between the middles of its two segments. With `raw`, the
/// points are the points and control points of cubic curves (`rawCurve`).
pub fn smoothPoints(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged([2]f64), c: []const f64, steps: u32, raw: bool, closed_in: bool) !void {
    const n = c.len / 2;
    if (n < 3) {
        var i: usize = 0;
        while (i < n) : (i += 1) try out.append(gpa, .{ c[2 * i], c[2 * i + 1] });
        return;
    }
    const st: usize = steps;
    if (raw) {
        try out.append(gpa, .{ c[0], c[1] });
        var i: usize = 0;
        while (rawCurve(c, closed_in, i)) |p| : (i += 1) {
            for (1..st + 1) |k| try out.append(gpa, cubic(p, @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(st))));
        }
        return;
    }
    const closed = closed_in or (c[0] == c[2 * n - 2] and c[1] == c[2 * n - 1]);
    const P = struct {
        fn at(cc: []const f64, nn: usize, i: usize) [2]f64 {
            const k = i % nn;
            return .{ cc[2 * k], cc[2 * k + 1] };
        }
    };
    var m = n;
    if (closed and c[0] == c[2 * n - 2] and c[1] == c[2 * n - 1]) m = n - 1;
    if (closed) {
        // Each point is a control point; the curve goes through the middles.
        var i: usize = 0;
        while (i < m) : (i += 1) {
            const a = P.at(c, m, i);
            const b = P.at(c, m, i + 1);
            const d = P.at(c, m, i + 2);
            const c0 = mid(a, b, 0.5);
            const c3 = mid(b, d, 0.5);
            const ctl = [4][2]f64{ c0, mid(c0, b, 2.0 / 3.0), mid(c3, b, 2.0 / 3.0), c3 };
            if (i == 0) try out.append(gpa, c0);
            for (1..st + 1) |k| try out.append(gpa, cubic(ctl, @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(st))));
        }
        return;
    }
    try out.append(gpa, .{ c[0], c[1] });
    var i: usize = 0;
    while (i + 2 < n) : (i += 1) {
        const a = P.at(c, n, i);
        const b = P.at(c, n, i + 1);
        const d = P.at(c, n, i + 2);
        const c0 = if (i == 0) a else mid(a, b, 0.5);
        const c3 = if (i + 3 == n) d else mid(b, d, 0.5);
        const ctl = [4][2]f64{ c0, mid(c0, b, 2.0 / 3.0), mid(c3, b, 2.0 / 3.0), c3 };
        for (1..st + 1) |k| try out.append(gpa, cubic(ctl, @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(st))));
    }
}

/// The curve `i` of `-smooth raw`: a point, two control points, and the
/// end, which starts the next curve; null after the last one. The point 0
/// follows the last point of a polygon. A last curve with too few points
/// goes on with the first points of the list, as `.c postscript` of wish
/// 8.6 gives it.
pub fn rawCurve(c: []const f64, polygon: bool, i: usize) ?[4][2]f64 {
    var n = c.len / 2;
    if (n < 2) return null;
    if (polygon and (c[0] != c[2 * n - 2] or c[1] != c[2 * n - 1])) n += 1;
    if (3 * i + 1 >= n) return null;
    var p: [4][2]f64 = undefined;
    for (&p, 0..) |*q, j| {
        // The added point n - 1 of a polygon is the point 0 again.
        const k = (3 * i + j) % n % (c.len / 2);
        q.* = .{ c[2 * k], c[2 * k + 1] };
    }
    return p;
}

fn mid(a: [2]f64, b: [2]f64, t: f64) [2]f64 {
    return .{ a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t };
}

fn cubic(p: [4][2]f64, t: f64) [2]f64 {
    const u = 1 - t;
    const a = u * u * u;
    const b = 3 * u * u * t;
    const c = 3 * u * t * t;
    const d = t * t * t;
    return .{ a * p[0][0] + b * p[1][0] + c * p[2][0] + d * p[3][0], a * p[0][1] + b * p[1][1] + c * p[2][1] + d * p[3][1] };
}

/// The distance from a point to the segment from a to b.
pub fn segDist(x: f64, y: f64, ax: f64, ay: f64, bx: f64, by: f64) f64 {
    const dx = bx - ax;
    const dy = by - ay;
    const l2 = dx * dx + dy * dy;
    var t: f64 = 0;
    if (l2 > 0) t = std.math.clamp(((x - ax) * dx + (y - ay) * dy) / l2, 0, 1);
    const px = ax + t * dx - x;
    const py = ay + t * dy - y;
    return @sqrt(px * px + py * py);
}

/// True when a point is inside a polygon by the even-odd rule.
pub fn inPolygon(pts: []const [2]f64, x: f64, y: f64) bool {
    var in = false;
    var j = pts.len - 1;
    for (pts, 0..) |p, i| {
        const q = pts[j];
        if ((p[1] > y) != (q[1] > y) and x < (q[0] - p[0]) * (y - p[1]) / (q[1] - p[1]) + p[0]) in = !in;
        j = i;
    }
    return in;
}

/// The distance from a point to a box, 0 inside.
pub fn boxDist(b: [4]f64, x: f64, y: f64) f64 {
    const dx = @max(b[0] - x, 0, x - b[2]);
    const dy = @max(b[1] - y, 0, y - b[3]);
    return @sqrt(dx * dx + dy * dy);
}

const testing = std.testing;

test "canvas items: bbox follows the rules of wish" {
    var a: Attr = .{ .outline = .{ .r = 0, .g = 0, .b = 0 } };
    try testing.expectEqual(Box{ 9, 9, 51, 31 }, bbox(.rectangle, &a, &.{ 10, 10, 50, 30 }, 1, .{ 0, 0, 0, 0 }).?);
    try testing.expectEqual(Box{ 8, 8, 52, 32 }, bbox(.rectangle, &a, &.{ 10, 10, 50, 30 }, 4, .{ 0, 0, 0, 0 }).?);
    var l: Attr = .{};
    try testing.expectEqual(Box{ -4, -4, 104, 4 }, bbox(.line, &l, &.{ 0, 0, 100, 0 }, 3, .{ 0, 0, 0, 0 }).?);
    l.arrow = .last;
    try testing.expectEqual(Box{ -2, -4, 102, 5 }, bbox(.line, &l, &.{ 0, 0, 100, 0 }, 1, .{ 0, 0, 0, 0 }).?);
    var p: Attr = .{};
    try testing.expectEqual(Box{ -1, -1, 11, 11 }, bbox(.polygon, &p, &.{ 0, 0, 10, 0, 5, 10 }, 1, .{ 0, 0, 0, 0 }).?);
    try testing.expectEqual(Box{ 48, -2, 102, 52 }, bbox(.arc, &a, &.{ 0, 0, 100, 100 }, 1, .{ 0, 0, 0, 0 }).?);
}

test "canvas arc: the steps have a limit for a huge and for a non-finite radius" {
    const t = std.testing;
    var out: std.ArrayListUnmanaged(Pt) = .empty;
    defer out.deinit(t.allocator);
    const inf = std.math.inf(f64);
    const cases = [_]struct { c: [4]f64, extent: f64, sx: f64, n: usize }{
        // A small arc has the fewest steps, and a large one the most.
        .{ .c = .{ 0, 0, 1, 1 }, .extent = 90, .sx = 1, .n = 5 },
        .{ .c = .{ 0, 0, 1e6, 1e6 }, .extent = 360, .sx = 1, .n = 720 },
        // A scale that gives a radius past the range of an integer.
        .{ .c = .{ 0, 0, 10, 10 }, .extent = 360, .sx = 1e300, .n = 720 },
        .{ .c = .{ -1e308, -1e308, 1e308, 1e308 }, .extent = 360, .sx = 1e308, .n = 720 },
        // An infinite extent, and a radius that is no number.
        .{ .c = .{ 0, 0, 10, 10 }, .extent = inf, .sx = 1, .n = 720 },
        .{ .c = .{ 0, 0, inf, inf }, .extent = 90, .sx = 0, .n = 720 },
        .{ .c = .{ -inf, 0, inf, 10 }, .extent = 90, .sx = 1, .n = 720 },
    };
    for (cases) |c| {
        out.clearRetainingCapacity();
        try arcPoints(t.allocator, &out, c.c, 0, c.extent, c.sx, c.sx, 0, 0);
        try t.expectEqual(c.n + 1, out.items.len);
    }
}

/// The value of `-crop`: empty for none, else four whole numbers, x and y
/// at least 0 and width and height above 0. Null for a bad value.
fn parseCrop(text: []const u8) ??[4]u32 {
    var it = std.mem.tokenizeAny(u8, text, " \t\n");
    var out: [4]u32 = undefined;
    var n: usize = 0;
    while (it.next()) |w| : (n += 1) {
        if (n == 4) return null;
        const v = std.fmt.parseInt(i64, w, 10) catch return null;
        if (v < 0 or v > std.math.maxInt(u32) or (n >= 2 and v == 0)) return null;
        out[n] = @intCast(v);
    }
    if (n == 0) return @as(?[4]u32, null);
    if (n != 4) return null;
    return out;
}

/// The part of a photo of WIDTH by HEIGHT that CROP names, inside the
/// photo: x, y, width, and height. All of it with no crop.
pub fn cropBox(crop: ?[4]u32, width: u32, height: u32) [4]u32 {
    const k = crop orelse return .{ 0, 0, width, height };
    const x = @min(k[0], width);
    const y = @min(k[1], height);
    return .{ x, y, @min(k[2], width - x), @min(k[3], height - y) };
}

test "canvas -crop: parse and box" {
    try std.testing.expectEqual(@as(??[4]u32, @as(?[4]u32, null)), parseCrop(""));
    try std.testing.expectEqual(@as(?[4]u32, .{ 1, 2, 3, 4 }), parseCrop("1 2 3 4").?);
    try std.testing.expect(parseCrop("1 2 3") == null);
    try std.testing.expect(parseCrop("1 2 0 4") == null);
    try std.testing.expect(parseCrop("-1 2 3 4") == null);
    try std.testing.expectEqual([4]u32{ 8, 8, 2, 2 }, cropBox(.{ 8, 8, 5, 5 }, 10, 10));
    try std.testing.expectEqual([4]u32{ 0, 0, 10, 10 }, cropBox(null, 10, 10));
}
