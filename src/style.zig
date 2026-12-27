//! The computed style of a widget. A `StyleSet` holds the parsed
//! stylesheets, each with an origin. `compute` finds the declarations
//! that match a widget, sorts them by origin, specificity, sheet order,
//! and rule order, and applies them in that order, so the last one wins.
//! The options that a script set on the widget come last, with the origin
//! `widget`. Custom properties (`--name`) inherit down the tree and
//! `var()` resolves in the value tokens before the typed parse. A cycle
//! or a missing variable with no fallback makes the declaration invalid.
//! The properties `color`, the font properties, `cursor`, `text-align`,
//! and `caret-color` inherit. The font properties come first, because
//! an `em` length depends on the font size of the widget.
//! String values (font family, cursor) are interned in the set, so a
//! style stays valid after a sheet is removed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const css_parse = @import("css/parse.zig");
const themes = @import("themes/themes.zig");
const css_value = @import("css/value.zig");
const select = @import("css/select.zig");
const font_mod = @import("text/font.zig");
const options = @import("options.zig");
const scene = @import("scene.zig");
const widget_mod = @import("widget.zig");
const Widget = widget_mod.Widget;
const Token = @import("css/token.zig").Token;
const css_support = @import("css/support.zig");
const flex_solve = @import("flex_solve.zig");
const grid_solve = @import("grid_solve.zig");

pub const Origin = enum(u8) { base, theme, platform, option_db, ttk, app, widget };

const easing = @import("base/easing.zig");

/// The properties that a transition or an animation moves.
pub const AnimProp = enum(u4) { color, background, border_color, outline_color, caret_color, opacity, radius, shadow, outline, padding, min_size, translate, scale, rotate, transform };
pub const n_anim_props = @typeInfo(AnimProp).@"enum".field_names.len;

/// The timing of one property.
pub const TransSpec = struct {
    duration_ms: u32 = 0,
    delay_ms: u32 = 0,
    timing: easing.Timing = easing.Timing.ease,

    /// The length from the start to the end, with the delay. A spring has its own duration.
    pub fn totalUs(t: TransSpec) i64 {
        const d: i64 = switch (t.timing) {
            .spring => |p| @intFromFloat(easing.springDuration(p) * 1_000_000),
            else => @as(i64, t.duration_ms) * 1000,
        };
        return @as(i64, t.delay_ms) * 1000 + d;
    }

    /// The eased progress at `us` after the start.
    pub fn progress(t: TransSpec, us: i64) f32 {
        const after = us - @as(i64, t.delay_ms) * 1000;
        if (after <= 0) return t.timing.eval(0);
        const len = t.totalUs() - @as(i64, t.delay_ms) * 1000;
        if (len <= 0 or after >= len) return 1;
        return t.timing.eval(@as(f32, @floatFromInt(after)) / @as(f32, @floatFromInt(len)));
    }

    pub fn active(t: TransSpec) bool {
        return t.duration_ms > 0 or t.timing == .spring;
    }
};

/// The `transition` of a style: one timing for each property.
pub const Transition = struct {
    props: [n_anim_props]TransSpec = @splat(.{}),

    pub fn any(t: *const Transition) bool {
        for (t.props) |p| if (p.active()) return true;
        return false;
    }

    /// The longest total time of the properties.
    pub fn totalUs(t: *const Transition) i64 {
        var m: i64 = 0;
        for (t.props) |p| if (p.active()) {
            m = @max(m, p.totalUs());
        };
        return m;
    }
};

pub const Relief = enum { solid, raised, sunken, groove, ridge, dashed, dotted, double, none };

/// The `border-style` of a keyword: the CSS names and the Tk names.
pub fn reliefOf(n: []const u8) ?Relief {
    const names = [_]struct { []const u8, Relief }{
        .{ "solid", .solid },   .{ "outset", .raised }, .{ "inset", .sunken },  .{ "groove", .groove },
        .{ "ridge", .ridge },   .{ "raised", .raised }, .{ "sunken", .sunken }, .{ "dashed", .dashed },
        .{ "dotted", .dotted }, .{ "double", .double }, .{ "none", .none },     .{ "hidden", .none },
    };
    for (names) |e| if (std.ascii.eqlIgnoreCase(n, e[0])) return e[1];
    return null;
}

pub const Direction = enum { normal, reverse, alternate, alternate_reverse };
pub const Fill = enum { none, forwards, backwards, both };

/// The `animation` of a style. An empty name is no animation.
pub const AnimationSpec = struct {
    name: []const u8 = "",
    spec: TransSpec = .{},
    /// The count of iterations. Infinite is 0.
    count: f32 = 1,
    direction: Direction = .normal,
    fill: Fill = .none,
};

/// The properties of the flex layout (docs/flex.md). None of them
/// inherits. A length of -1 is `auto` or `none`.
pub const Flex = struct {
    /// `display: flex`.
    display: bool = false,
    /// `display: none`. An item of a flex container with it takes no
    /// space and is not mapped.
    none: bool = false,
    direction: flex_solve.Direction = .row,
    wrap: flex_solve.Wrap = .nowrap,
    justify: flex_solve.Justify = .start,
    align_items: flex_solve.Align = .stretch,
    align_content: flex_solve.Content = .stretch,
    row_gap: i32 = 0,
    column_gap: i32 = 0,
    grow: f32 = 0,
    shrink: f32 = 1,
    basis: i32 = -1,
    align_self: flex_solve.Align = .auto,
    /// `justify-items` of a grid, and `justify-self` of its item: the
    /// place of an item across its cell on the row.
    justify_items: flex_solve.Align = .stretch,
    justify_self: flex_solve.Align = .auto,
    order: i32 = 0,
    margin: geom.Insets = .{},
    width: i32 = -1,
    height: i32 = -1,
    max_width: i32 = -1,
    max_height: i32 = -1,
    /// `aspect-ratio`: the width and the height. Two zeros are `auto`.
    ratio: [2]f32 = .{ 0, 0 },
    /// `container-type`, and `container-name`: the names with one space
    /// between them, or none. A rule of `@container` asks about them.
    container: css_value.ContainerType = .normal,
    container_name: []const u8 = "",
    /// `overflow-x` and `overflow-y` (docs/flex.md). A flex container
    /// with `scroll` or `auto` on an axis scrolls its items on it.
    overflow: [2]Overflow = .{ .visible, .visible },
    /// The lengths in percent.
    pct: Pct = .{},
    /// `display: grid`, and the tracks of `grid-template-columns` and
    /// `grid-template-rows` (docs/flex.md).
    grid: bool = false,
    columns: grid_solve.Tracks = .{},
    rows: grid_solve.Tracks = .{},
    /// `grid-auto-columns` and `grid-auto-rows`.
    auto_columns: grid_solve.Tracks = .{},
    auto_rows: grid_solve.Tracks = .{},
    /// The place of a grid item: `grid-column` and `grid-row`.
    place: [2]flex_solve.Place = .{ .{}, .{} },
    /// The areas of `grid-template-areas`, and the hash of the area of
    /// `grid-area`, 0 for none.
    areas: css_value.Areas = .{},
    area: u64 = 0,
    /// `grid-template-columns: subgrid` and `grid-template-rows:
    /// subgrid`: the tracks of the axis are the tracks of the span of the
    /// item in its parent grid.
    subgrid: [2]bool = .{ false, false },
    /// `grid-auto-flow`: `column`, and `dense`.
    flow_column: bool = false,
    dense: bool = false,
};

/// The lengths of the flex layout in percent of the content box of the
/// container, as fractions, or -1 for a length in pixels (docs/flex.md).
/// A width, a margin, and a column gap take the width of the box; a
/// height and a row gap take its height; a basis takes its main size.
pub const Pct = struct {
    width: f32 = -1,
    height: f32 = -1,
    min_width: f32 = -1,
    min_height: f32 = -1,
    max_width: f32 = -1,
    max_height: f32 = -1,
    basis: f32 = -1,
    /// Null for a margin that is not in percent: a margin can be negative.
    margin: [4]?f32 = @splat(null),
    /// The padding of each side, top, right, bottom, left, in percent of
    /// the width of the container, as a margin (ztk#2281).
    padding: [4]f32 = .{ -1, -1, -1, -1 },
    row_gap: f32 = -1,
    column_gap: f32 = -1,
};

/// The value of `overflow`, `overflow-x`, and `overflow-y`.
pub const Overflow = enum { visible, hidden, clip, scroll, auto };

/// The most stops of a gradient: 8 colors and the two added ends.
pub const max_grad_stops = 10;

/// A stop of a gradient: its place on the gradient line, 0 to 1.
pub const GradStop = struct { offset: f32 = 0, color: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 } };

/// The value of `text-overflow`.
pub const TextOverflow = enum { clip, ellipsis };

/// The lines of `text-decoration`, drawn across the text in its color.
pub const TextDecoration = struct { underline: bool = false, line_through: bool = false };

/// One function of `transform`, with its arguments in logical pixels and
/// degrees: translate x y, scale x y, rotate a, skew ax ay, or matrix
/// a b c d e f.
pub const TransformOp = struct {
    kind: enum(u8) { translate, scale, rotate, skew, matrix } = .translate,
    a: [6]f32 = .{ 0, 0, 0, 0, 0, 0 },

    /// The affine map of the function, with lengths times K (device
    /// pixels for each logical pixel).
    pub fn matrix(op: TransformOp, k: f32) [6]f32 {
        const a = op.a;
        return switch (op.kind) {
            .translate => .{ 1, 0, 0, 1, a[0] * k, a[1] * k },
            .scale => .{ a[0], 0, 0, a[1], 0, 0 },
            .rotate => rot(a[0]),
            .skew => .{ 1, @tan(a[1] * std.math.pi / 180), @tan(a[0] * std.math.pi / 180), 1, 0, 0 },
            .matrix => .{ a[0], a[1], a[2], a[3], a[4] * k, a[5] * k },
        };
    }

    fn rot(deg: f32) [6]f32 {
        const r = deg * std.math.pi / 180;
        return .{ @cos(r), @sin(r), -@sin(r), @cos(r), 0, 0 };
    }
};

/// The functions of `transform`, at most 8.
pub const Transform = struct {
    n: u8 = 0,
    ops: [8]TransformOp = @splat(.{}),
};

/// A coordinate of `transform-origin`: a length, or a percent of the box.
pub const OriginLen = struct { v: f32 = 50, pct: bool = true };

pub const Style = struct {
    color: geom.Color = .{ .r = 0, .g = 0, .b = 0 },
    background: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 },
    /// The end of a gradient.
    background2: ?geom.Color = null,
    gradient_angle_deg: f32 = 180,
    /// The stops of a gradient with three or more colors or with
    /// positions (#753), in order, from offset 0 to offset 1. A count
    /// of 0 gives the two colors `background` and `background2`.
    grad_stops: [max_grad_stops]GradStop = @splat(.{}),
    grad_n: u8 = 0,
    /// Top, right, bottom, left; logical pixels.
    border_width: [4]f32 = .{ 0, 0, 0, 0 },
    border_color: geom.Color = .{ .r = 0, .g = 0, .b = 0 },
    /// The relief of the border (`border-style`). A relief other than
    /// `solid` draws the border in two shades of the background.
    relief: Relief = .solid,
    /// A negative number is a percentage: -50 means 50 %.
    radius: [4]f32 = .{ 0, 0, 0, 0 },
    /// `corner-shape: squircle`: the corners are superellipses of degree
    /// 4 (Quad.shape 1) with the same radius.
    corner_smooth: bool = false,
    /// `corner-shape: step ?LENGTH?`: the corners are stairs of LENGTH
    /// logical pixels (2 by default), on the circle of the radius. 0 for
    /// no steps.
    corner_step: f32 = 0,
    padding: geom.Insets = .{},
    font: font_mod.FontDesc = .{},
    /// `width-hold`: the width of a widget with no content shrinks only
    /// after its changes stop (`layout.holdWidth`).
    width_hold: bool = true,
    /// `layout-animation`: a widget that a geometry manager moves goes to
    /// its new place over 120 ms (`layout.startSlide`).
    layout_animation: bool = true,
    opacity: f32 = 1,
    /// `translate: X Y`: the paint of the widget and its subtree moves by
    /// this offset in logical pixels. The layout, `winfo`, and the hit
    /// tests keep the place of the geometry manager.
    translate: [2]f32 = .{ 0, 0 },
    /// `scale: X Y`, `rotate: A` (degrees), `transform`, and
    /// `transform-origin`: the paint of the widget and its subtree goes
    /// through their map about the origin (`transformMatrix`).
    scale: [2]f32 = .{ 1, 1 },
    rotate: f32 = 0,
    transform: Transform = .{},
    transform_origin: [2]OriginLen = .{ .{}, .{} },
    shadow: ?scene.Shadow = null,
    outline_width: f32 = 0,
    outline_color: geom.Color = .{ .r = 0, .g = 0, .b = 0 },
    outline_offset: f32 = 0,
    /// `corner-flare: R ?OFFSET?`, a ztk property: at each bottom corner
    /// the box flares outward into the surface below it with a concave
    /// curve of radius R. The surface edge is OFFSET above the bottom of
    /// the box; with no OFFSET it is the width of the side border, so the
    /// line of the box turns into the line of the surface (a folder tab).
    flare: f32 = 0,
    flare_off: f32 = -1,
    /// Set by a painter, not by a sheet: no flare at the bottom left
    /// corner, for a tab that stands on the left edge of its page.
    flare_no_left: bool = false,
    min_width: i32 = 0,
    min_height: i32 = 0,
    transition: Transition = .{},
    animation: AnimationSpec = .{},
    caret_color: geom.Color = .{ .r = 0, .g = 0, .b = 0 },
    text_align: options.Justify = .left,
    /// `text-overflow`: a line of a label wider than its box is clipped,
    /// or ends with an ellipsis in the box (`paint.label`). Not inherited.
    text_overflow: TextOverflow = .clip,
    /// `text-decoration`: a line under the text or through it, or both
    /// (`paint.label`). Not inherited, as in CSS.
    text_decoration: TextDecoration = .{},
    /// The material of the system in place of the background
    /// (`backdrop`), on a backend with materials.
    backdrop: scene.Material = .none,
    cursor: []const u8 = "default",
    flex: Flex = .{},
    /// A rule of the script names the text color: a sheet of `ztk::style`,
    /// the option database, or `ttk::style`, not the theme. The text on a
    /// `-background` of the script keeps it (`readableText`).
    color_named: bool = false,

    /// The map of `rotate`, `scale`, and `transform` about the origin, in
    /// device pixels, for a box at X, Y of size W, H in device pixels with
    /// K device pixels for each logical pixel; null with no map. CSS
    /// Transforms 2: the origin, then rotate, scale, and the functions of
    /// transform in order, then back from the origin. `translate` is the
    /// offset of the paint (`App.paintNode`).
    pub fn transformMatrix(st: *const Style, x: f32, y: f32, w: f32, h: f32, k: f32) ?[6]f32 {
        if (st.rotate == 0 and st.scale[0] == 1 and st.scale[1] == 1 and st.transform.n == 0) return null;
        const o = st.transform_origin;
        const ox = x + (if (o[0].pct) w * o[0].v / 100 else o[0].v * k);
        const oy = y + (if (o[1].pct) h * o[1].v / 100 else o[1].v * k);
        const X = scene.Xform;
        var m: [6]f32 = .{ 1, 0, 0, 1, ox, oy };
        if (st.rotate != 0) m = X.compose(m, TransformOp.rot(st.rotate));
        if (st.scale[0] != 1 or st.scale[1] != 1) m = X.compose(m, .{ st.scale[0], 0, 0, st.scale[1], 0, 0 });
        for (st.transform.ops[0..st.transform.n]) |op| m = X.compose(m, op.matrix(k));
        m = X.compose(m, .{ 1, 0, 0, 1, -ox, -oy });
        return m;
    }

    pub fn eql(a: *const Style, b: *const Style) bool {
        return std.meta.eql(a.*, b.*);
    }
};

/// A size condition of a media query on the width or the height of the
/// toplevel: a minimum holds from `v` on, and a maximum up to `v`.
pub const SizeCond = struct {
    height: bool,
    min: bool,
    v: f32,

    pub fn holds(c: SizeCond, size: [2]f32) bool {
        const x = size[@intFromBool(c.height)];
        return if (c.min) x >= c.v else x <= c.v;
    }
};

pub const Env = struct {
    dark: bool = false,
    /// The pointer of the backend is coarse: a touch screen.
    coarse: bool = false,
    /// The width of the toplevel of the widget, in logical pixels. The
    /// style set fills it from the widget (`forWidget`).
    width: f32 = 0,
    /// Its height.
    height: f32 = 0,
    platform: []const u8 = "linux",
    root_font_size: f32 = 13,
    /// The size of text of the system (Dynamic Type, the font scale of
    /// Android). A `font-size` in px or pt grows with it, so the text of a
    /// theme follows the system.
    font_scale: f32 = 1,
    /// The scroll bars of the system always show (`-ztk-scrollbars: always`).
    legacy_scrollbars: bool = false,
    /// The settings of accessibility of the system: `prefers-contrast:
    /// more`, `prefers-reduced-transparency: reduce`, and
    /// `prefers-reduced-motion: reduce`.
    more_contrast: bool = false,
    less_transparency: bool = false,
    less_motion: bool = false,
    /// The style is the one from which a new widget starts: the rules of
    /// `@starting-style` count too.
    starting: bool = false,
};

const Sheet = struct {
    id: u32,
    origin: Origin,
    name: []const u8,
    sheet: css_parse.Sheet,
    /// The parse that the apps of the process share, for a sheet of
    /// `addStatic`. The arena of `sheet` is then not this sheet's own.
    shared: ?*Shared = null,
};

/// The parse of a built-in sheet, which each app of the process uses.
/// A child interpreter with Tk then parses no theme again (ztk#2449).
/// The parse is in the page allocator, outside the heap of each
/// interpreter, and goes when the last app removes the sheet.
const Shared = struct {
    src: []const u8,
    sheet: css_parse.Sheet,
    refs: u32,
};

var shared_lock: std.atomic.Mutex = .unlocked;
var shared_list: std.ArrayListUnmanaged(*Shared) = .empty;

fn lockShared() void {
    while (!shared_lock.tryLock()) std.atomic.spinLoopHint();
}

fn releaseShared(sh: *Shared) void {
    lockShared();
    defer shared_lock.unlock();
    sh.refs -= 1;
    if (sh.refs > 0) return;
    for (shared_list.items, 0..) |x, i| if (x == sh) {
        _ = shared_list.swapRemove(i);
        break;
    };
    if (shared_list.items.len == 0) {
        shared_list.deinit(std.heap.page_allocator);
        shared_list = .empty;
    }
    sh.sheet.deinit();
    std.heap.page_allocator.destroy(sh);
}

/// The result of `StyleSet.explain`: the sheet and the declaration.
pub const Explained = struct { sheet: []const u8, origin: Origin, decl: css_parse.Decl };

const Match = struct {
    origin: u8,
    specificity: u32,
    sheet_index: u32,
    order: u32,
    decl_index: u32,
    decls: []const css_parse.Decl,
};

fn matchLess(_: void, a: Match, b: Match) bool {
    if (a.origin != b.origin) return a.origin < b.origin;
    if (a.specificity != b.specificity) return a.specificity < b.specificity;
    if (a.sheet_index != b.sheet_index) return a.sheet_index < b.sheet_index;
    if (a.order != b.order) return a.order < b.order;
    return a.decl_index < b.decl_index;
}

/// The value of an enum of `flex_solve` for a CSS keyword. `flex-start`
/// and `start`, `flex-end` and `end`, and the dashes and the underscores
/// of the names are the same. `normal` is `stretch` or `start`.
pub fn flexWord(comptime E: type, word: []const u8) ?E {
    var buf: [24]u8 = undefined;
    if (word.len > buf.len) return null;
    const low = std.ascii.lowerString(&buf, word);
    for (low) |*ch| if (ch.* == '-') {
        ch.* = '_';
    };
    var n: []const u8 = low;
    if (std.mem.startsWith(u8, n, "flex_") and !std.mem.eql(u8, n, "flex_")) n = n[5..];
    if (std.mem.startsWith(u8, n, "self_")) n = n[5..];
    if (std.mem.eql(u8, n, "normal")) n = if (@hasField(E, "stretch")) "stretch" else "start";
    inline for (@typeInfo(E).@"enum".field_names, 0..) |fd, i| if (std.mem.eql(u8, n, fd)) return @fromBackingInt(@intCast(i));
    return null;
}

fn copyFlex(f: *Flex, src: *const Flex, prop: css_parse.Prop) void {
    switch (prop) {
        .display => {
            f.display = src.display;
            f.none = src.none;
            f.grid = src.grid;
        },
        .grid_template_columns => {
            f.columns = src.columns;
            f.subgrid[0] = src.subgrid[0];
        },
        .grid_template_rows => {
            f.rows = src.rows;
            f.subgrid[1] = src.subgrid[1];
        },
        .grid_auto_columns => f.auto_columns = src.auto_columns,
        .grid_auto_rows => f.auto_rows = src.auto_rows,
        .grid_column => f.place[0] = src.place[0],
        .grid_row => f.place[1] = src.place[1],
        .grid_column_start => f.place[0].start = src.place[0].start,
        .grid_column_end => f.place[0].end = src.place[0].end,
        .grid_row_start => f.place[1].start = src.place[1].start,
        .grid_row_end => f.place[1].end = src.place[1].end,
        .grid_template_areas => f.areas = src.areas,
        .grid_area => f.area = src.area,
        .grid_auto_flow => {
            f.flow_column = src.flow_column;
            f.dense = src.dense;
        },
        .flex_direction => f.direction = src.direction,
        .flex_wrap => f.wrap = src.wrap,
        .flex_flow => {
            f.direction = src.direction;
            f.wrap = src.wrap;
        },
        .justify_content => f.justify = src.justify,
        .align_items => f.align_items = src.align_items,
        .align_content => f.align_content = src.align_content,
        .align_self => f.align_self = src.align_self,
        .justify_items => f.justify_items = src.justify_items,
        .justify_self => f.justify_self = src.justify_self,
        .gap => {
            f.row_gap = src.row_gap;
            f.column_gap = src.column_gap;
            f.pct.row_gap = src.pct.row_gap;
            f.pct.column_gap = src.pct.column_gap;
        },
        .row_gap => {
            f.row_gap = src.row_gap;
            f.pct.row_gap = src.pct.row_gap;
        },
        .column_gap => {
            f.column_gap = src.column_gap;
            f.pct.column_gap = src.pct.column_gap;
        },
        .flex => {
            f.grow = src.grow;
            f.shrink = src.shrink;
            f.basis = src.basis;
            f.pct.basis = src.pct.basis;
        },
        .flex_grow => f.grow = src.grow,
        .flex_shrink => f.shrink = src.shrink,
        .flex_basis => {
            f.basis = src.basis;
            f.pct.basis = src.pct.basis;
        },
        .order => f.order = src.order,
        .aspect_ratio => f.ratio = src.ratio,
        .container_type => f.container = src.container,
        .container_name => f.container_name = src.container_name,
        .container => {
            f.container = src.container;
            f.container_name = src.container_name;
        },
        .margin => {
            f.margin = src.margin;
            f.pct.margin = src.pct.margin;
        },
        .margin_top => {
            f.margin.top = src.margin.top;
            f.pct.margin[0] = src.pct.margin[0];
        },
        .margin_right => {
            f.margin.right = src.margin.right;
            f.pct.margin[1] = src.pct.margin[1];
        },
        .margin_bottom => {
            f.margin.bottom = src.margin.bottom;
            f.pct.margin[2] = src.pct.margin[2];
        },
        .margin_left => {
            f.margin.left = src.margin.left;
            f.pct.margin[3] = src.pct.margin[3];
        },
        .width => {
            f.width = src.width;
            f.pct.width = src.pct.width;
        },
        .height => {
            f.height = src.height;
            f.pct.height = src.pct.height;
        },
        .max_width => {
            f.max_width = src.max_width;
            f.pct.max_width = src.pct.max_width;
        },
        .max_height => {
            f.max_height = src.max_height;
            f.pct.max_height = src.pct.max_height;
        },
        .overflow => f.overflow = src.overflow,
        .overflow_x => f.overflow[0] = src.overflow[0],
        .overflow_y => f.overflow[1] = src.overflow[1],
        else => {},
    }
}

/// Puts each number of a style in its range.
fn sanitize(st: *Style) void {
    const m: f32 = @floatFromInt(num.max_px);
    for (&st.border_width) |*v| v.* = num.clampF(v.*, 0, m);
    // A negative radius is a percentage.
    for (&st.radius) |*v| v.* = num.clampF(v.*, -m, m);
    st.font.size = num.clampF(st.font.size, 0, num.max_font_size);
    st.opacity = num.clampF(st.opacity, 0, 1);
    st.gradient_angle_deg = num.clampF(st.gradient_angle_deg, -36000, 36000);
    st.outline_width = num.clampF(st.outline_width, 0, m);
    st.outline_offset = num.clampF(st.outline_offset, -m, m);
    if (st.shadow) |*sh| {
        sh.dx = num.clampF(sh.dx, -m, m);
        sh.dy = num.clampF(sh.dy, -m, m);
        sh.blur = num.clampF(sh.blur, 0, m);
        sh.spread = num.clampF(sh.spread, -m, m);
    }
    st.min_width = num.px(st.min_width);
    st.min_height = num.px(st.min_height);
    const f = &st.flex;
    f.grow = num.clampF(f.grow, 0, 1e6);
    f.shrink = num.clampF(f.shrink, 0, 1e6);
    f.row_gap = num.px(f.row_gap);
    f.column_gap = num.px(f.column_gap);
    f.order = std.math.clamp(f.order, -1_000_000, 1_000_000);
    inline for (.{ &f.basis, &f.width, &f.height, &f.max_width, &f.max_height }) |v| v.* = if (v.* < 0) -1 else num.px(v.*);
    f.margin = .{ .top = std.math.clamp(f.margin.top, -num.max_px, num.max_px), .right = std.math.clamp(f.margin.right, -num.max_px, num.max_px), .bottom = std.math.clamp(f.margin.bottom, -num.max_px, num.max_px), .left = std.math.clamp(f.margin.left, -num.max_px, num.max_px) };
    st.padding = .{ .top = num.px(st.padding.top), .right = num.px(st.padding.right), .bottom = num.px(st.padding.bottom), .left = num.px(st.padding.left) };
}

const Vars = std.StringHashMapUnmanaged([]const Token);

/// The cache entry of one match key: the sorted rules, and the last style
/// that they gave. The style is valid again when the parent style, the
/// nearest ancestor with variables, and the variable generation are the same.
const Entry = struct {
    matches: []const Match,
    /// False when the rules declare custom properties.
    memoizable: bool = true,
    memo_ok: bool = false,
    memo_has_parent: bool = false,
    memo_parent: Style = .{},
    memo_holder: ?*const Widget = null,
    memo_gen: u32 = 0,
    memo: Style = .{},
};

pub const StyleSet = struct {
    gpa: std.mem.Allocator,
    sheets: std.ArrayListUnmanaged(Sheet) = .empty,
    /// The diagnostics that this set adds to a shared sheet.
    extra: std.heap.ArenaAllocator,
    next_id: u32 = 1,
    strings: std.StringHashMapUnmanaged(void) = .empty,
    /// The custom properties that a widget declares. A widget with none has no entry.
    vars: std.AutoHashMapUnmanaged(*const Widget, *Vars) = .empty,
    /// Counts up at each `add` and `remove`.
    generation: u32 = 0,
    /// The count of `compute` calls, for the tests.
    compute_calls: u64 = 0,
    /// The sorted matching rules, by the key of `matchKey`. Cleared when a sheet changes.
    cache: std.StringHashMapUnmanaged(*Entry) = .empty,
    /// Counts up each time the custom properties of a widget change.
    vars_gen: u32 = 1,
    /// Counts the `compute` calls that found their rules in the cache, for the tests.
    cache_hits: u64 = 0,
    /// True when a selector has a combinator, so ancestors change the match.
    has_combinators: bool = false,
    /// True when a selector has an id, so the name of the widget changes the match.
    has_ids: bool = false,
    /// The size conditions of the media of the sheets, with no repeats:
    /// the sizes where the matched rules can change.
    size_conds: std.ArrayListUnmanaged(SizeCond) = .empty,
    /// A sheet has a rule in `@starting-style`.
    has_starting: bool = false,
    /// The compounds of the selectors that an ancestor matches, such as
    /// `.wide` of `.wide Label`, with a class or a state. They point
    /// into the sheets (`reach`).
    outer: std.ArrayListUnmanaged(*const css_parse.Compound) = .empty,
    /// The conditions of the `@container` rules of the sheets, with no
    /// repeats. With none, the layout and the cascade do no work for
    /// container queries.
    container_conds: std.ArrayListUnmanaged(css_parse.Container) = .empty,
    /// The widgets with a `container-type` other than `normal`, and the
    /// signature of the size of each at its last check
    /// (`containerSignature`), null before the first.
    queries: std.AutoHashMapUnmanaged(*Widget, ?u64) = .empty,
    /// Counts the changes of the size of a window or of a container that
    /// change the matched rules: the style of a part is then stale.
    size_gen: u32 = 0,
    /// The count of tests of a condition of `@container`, for the tests.
    container_tests: u64 = 0,

    pub fn init(gpa: std.mem.Allocator) StyleSet {
        return .{ .gpa = gpa, .extra = std.heap.ArenaAllocator.init(gpa) };
    }

    pub fn deinit(s: *StyleSet) void {
        s.clearCache();
        for (s.sheets.items) |*sh| {
            s.gpa.free(sh.name);
            if (sh.shared) |x| releaseShared(x) else sh.sheet.deinit();
        }
        s.sheets.deinit(s.gpa);
        s.extra.deinit();
        var it = s.strings.keyIterator();
        while (it.next()) |k| s.gpa.free(k.*);
        s.strings.deinit(s.gpa);
        s.freeVars();
        s.vars.deinit(s.gpa);
        s.cache.deinit(s.gpa);
        s.outer.deinit(s.gpa);
        s.size_conds.deinit(s.gpa);
        s.container_conds.deinit(s.gpa);
        s.queries.deinit(s.gpa);
    }

    pub fn clearCache(s: *StyleSet) void {
        var it = s.cache.iterator();
        while (it.next()) |e| {
            s.gpa.free(e.key_ptr.*);
            s.gpa.free(e.value_ptr.*.matches);
            s.gpa.destroy(e.value_ptr.*);
        }
        s.cache.clearRetainingCapacity();
        s.has_combinators = false;
        s.has_ids = false;
        s.size_conds.clearRetainingCapacity();
        s.outer.clearRetainingCapacity();
        s.has_starting = false;
        s.container_conds.clearRetainingCapacity();
        for (s.sheets.items) |sh| for (sh.sheet.rules) |rule| for (rule.containers) |*c| {
            for (s.container_conds.items) |*x| {
                if (x.eql(c)) break;
            } else s.container_conds.append(s.gpa, c.*) catch {};
        };
        for (s.sheets.items) |sh| for (sh.sheet.rules) |rule| {
            if (rule.media.starting) s.has_starting = true;
            const m = &rule.media;
            for ([4]?f32{ m.min_width, m.max_width, m.min_height, m.max_height }, 0..) |lim, k| {
                if (lim) |v| s.addSizeCond(.{ .height = k >= 2, .min = k % 2 == 0, .v = v });
            }
        };
        for (s.sheets.items) |sh| for (sh.sheet.rules) |rule| for (rule.selectors) |sel| {
            if (sel.compounds.len > 1) s.has_combinators = true;
            for (sel.compounds[0 .. sel.compounds.len - 1]) |*c| {
                // The type and the id of a widget do not change.
                if (c.classes.len + c.pseudos.len + c.states.len > 0) s.outer.append(s.gpa, c) catch {};
            }
            for (sel.compounds) |c| if (c.id != null) {
                s.has_ids = true;
            };
        };
    }

    /// A number for the rules that `w` opens to the widgets inside it:
    /// when it changes, a class or a state of `w` changed a match below.
    pub fn reach(s: *const StyleSet, w: *const Widget) u64 {
        var h: u64 = 0;
        for (s.outer.items, 1..) |c, i| if (select.compoundMatches(c, w)) {
            h = std.hash.int(h ^ i);
        };
        return h;
    }

    fn sameVars(a: ?*const Vars, b: ?*const Vars) bool {
        const x = a orelse return b == null;
        const y = b orelse return false;
        if (x.count() != y.count()) return false;
        var it = x.iterator();
        // The values point into the sheets, and `freeVars` runs when a sheet goes away.
        while (it.next()) |e| {
            const v = y.get(e.key_ptr.*) orelse return false;
            if (v.ptr != e.value_ptr.*.ptr or v.len != e.value_ptr.*.len) return false;
        }
        return true;
    }

    fn addSizeCond(s: *StyleSet, c: SizeCond) void {
        for (s.size_conds.items) |x| if (std.meta.eql(x, c)) return;
        // With no memory, a condition gets no bit of the signature: the
        // cache can then keep a stale match until the sheets change.
        s.size_conds.append(s.gpa, c) catch {};
    }

    /// The results of the first 64 size conditions at `size`: two sizes
    /// with the same signature match the same rules.
    pub fn sizeSignature(s: *const StyleSet, size: [2]f32) u64 {
        var sig: u64 = 0;
        for (s.size_conds.items[0..@min(64, s.size_conds.items.len)], 0..) |c, i| {
            if (c.holds(size)) sig |= @as(u64, 1) << @intCast(i);
        }
        return sig;
    }

    /// The size of the content box of a widget at the last layout.
    fn contentSize(w: *const Widget) [2]f32 {
        const i = @import("paint.zig").insets(&w.style);
        return .{ @floatFromInt(@max(w.geom.w - i.left - i.right, 0)), @floatFromInt(@max(w.geom.h - i.top - i.bottom, 0)) };
    }

    /// The result of a condition for the container `w`, or null when `w`
    /// is not a container for it: another name, or a `container-type`
    /// with no query of an axis of the condition.
    fn containerResult(c: *const css_parse.Container, w: *const Widget) ?bool {
        const f = &w.style.flex;
        if ((c.min_width != null or c.max_width != null) and f.container == .normal) return null;
        if ((c.min_height != null or c.max_height != null) and f.container != .size) return null;
        if (c.name) |n| {
            var it = std.mem.splitScalar(u8, f.container_name, ' ');
            while (it.next()) |x| {
                if (std.mem.eql(u8, x, n)) break;
            } else return null;
        }
        const size = contentSize(w);
        if (c.min_width) |v| if (size[0] < v) return false;
        if (c.max_width) |v| if (size[0] > v) return false;
        if (c.min_height) |v| if (size[1] < v) return false;
        if (c.max_height) |v| if (size[1] > v) return false;
        return true;
    }

    /// True when the condition holds for `w`: the nearest ancestor in the
    /// window that is a container for it decides, and with no such
    /// ancestor it is false. A part of a widget starts at the widget
    /// (CSS Conditional Rules Level 5, sections 5 and 5.4).
    fn containerHolds(c: *const css_parse.Container, w: *const Widget, part: ?[]const u8) bool {
        var x = w;
        if (part == null) {
            if (w.isToplevel()) return false;
            x = w.parent orelse return false;
        }
        while (true) {
            if (containerResult(c, x)) |ok| return ok;
            if (x.isToplevel()) return false;
            x = x.parent orelse return false;
        }
    }

    fn containersOk(rule: *const css_parse.Rule, w: *const Widget, part: ?[]const u8) bool {
        for (rule.containers) |*c| if (!containerHolds(c, w, part)) return false;
        return true;
    }

    /// The results of the conditions for the container `w`: with the same
    /// signature, the widgets in it match the same rules.
    pub fn containerSignature(s: *const StyleSet, w: *const Widget) u64 {
        var hash = std.hash.Wyhash.init(0);
        for (s.container_conds.items) |*c| {
            const r = containerResult(c, w);
            hash.update(&.{if (r) |ok| @as(u8, 1) + @intFromBool(ok) else 0});
        }
        return hash.final();
    }

    /// `env` with the size of the toplevel of `w` and its color scheme.
    pub fn forWidget(env: Env, w: *const Widget) Env {
        var e = env;
        var x = w;
        while (!x.isToplevel()) x = x.parent orelse break;
        e.width = @floatFromInt(@max(x.geom.w, 0));
        e.height = @floatFromInt(@max(x.geom.h, 0));
        e.dark = w.schemeOr(env.dark);
        return e;
    }

    /// Writes the facts of one widget that a selector can test.
    fn describe(s: *const StyleSet, w: *const Widget, out: *std.ArrayListUnmanaged(u8), buf: std.mem.Allocator) !void {
        try out.appendSlice(buf, w.tk_class);
        try out.append(buf, 0);
        try out.appendSlice(buf, w.ttkStyle());
        try out.append(buf, 0);
        try out.appendSlice(buf, w.class.css_base);
        try out.append(buf, 0);
        const bits: u16 = @bitCast(w.state);
        try out.appendSlice(buf, std.mem.asBytes(&bits));
        try out.append(buf, w.ttk_user);
        const own: u8 = if (w.own_dark) |d| (if (d) 4 else 2) else 0;
        try out.append(buf, @as(u8, if (w.parent == null) 1 else 0) | own);
        if (s.has_ids) try out.appendSlice(buf, w.name());
        try out.append(buf, 0);
        for (w.classes.items) |cl| {
            try out.appendSlice(buf, cl);
            try out.append(buf, 0);
        }
        // The class that an option gives, such as the tone of a badge.
        if (w.class.option_class) |f| {
            try out.append(buf, 2);
            try out.appendSlice(buf, f(w));
            try out.append(buf, 0);
        }
        try out.append(buf, 1);
    }

    /// The key of the rules that match a widget. Two widgets with the
    /// same key match the same rules.
    fn matchKey(s: *const StyleSet, w: *const Widget, part: ?[]const u8, env: Env, out: *std.ArrayListUnmanaged(u8), buf: std.mem.Allocator) !void {
        try out.append(buf, @as(u8, @intFromBool(env.dark)) | @as(u8, @intFromBool(env.coarse)) << 1 | @as(u8, @intFromBool(env.legacy_scrollbars)) << 2 |
            @as(u8, @intFromBool(env.more_contrast)) << 3 | @as(u8, @intFromBool(env.less_transparency)) << 4 | @as(u8, @intFromBool(env.less_motion)) << 5 | @as(u8, @intFromBool(env.starting)) << 6 |
            // The scheme of an ancestor above a window with a scheme of its own.
            @as(u8, @intFromBool(w.app.env.dark)) << 7);
        if (s.size_conds.items.len > 0) {
            var sig: [8]u8 = undefined;
            std.mem.writeInt(u64, &sig, s.sizeSignature(.{ env.width, env.height }), .little);
            try out.appendSlice(buf, &sig);
        }
        for (s.container_conds.items) |*c| try out.append(buf, @intFromBool(containerHolds(c, w, part)));
        try out.appendSlice(buf, env.platform);
        try out.append(buf, 0);
        if (part) |p| try out.appendSlice(buf, p);
        try out.append(buf, 0);
        try s.describe(w, out, buf);
        if (s.has_combinators) {
            var a = w.parent;
            while (a) |x| : (a = x.parent) try s.describe(x, out, buf);
        }
    }

    fn freeVars(s: *StyleSet) void {
        var it = s.vars.valueIterator();
        while (it.next()) |v| {
            v.*.deinit(s.gpa);
            s.gpa.destroy(v.*);
        }
        s.vars.clearRetainingCapacity();
    }

    /// Forgets the data of a widget that is deleted.
    pub fn forget(s: *StyleSet, w: *Widget) void {
        _ = s.queries.remove(w);
        if (s.vars.fetchRemove(w)) |kv| {
            kv.value.deinit(s.gpa);
            s.gpa.destroy(kv.value);
            s.vars_gen +%= 1;
        }
    }

    fn intern(s: *StyleSet, text: []const u8) []const u8 {
        if (s.strings.getKey(text)) |k| return k;
        const owned = s.gpa.dupe(u8, text) catch return "default";
        s.strings.put(s.gpa, owned, {}) catch {
            s.gpa.free(owned);
            return "default";
        };
        return owned;
    }

    /// Adds a sheet. Returns an id for `remove`. The diagnostics of the
    /// parser stay with the sheet.
    /// Adds a built-in sheet, whose text lives as long as the process.
    /// The apps of the process share one parse of each text.
    pub fn addStatic(s: *StyleSet, origin: Origin, name: []const u8, src: []const u8) !u32 {
        const owned = try s.gpa.dupe(u8, name);
        errdefer s.gpa.free(owned);
        try s.sheets.ensureUnusedCapacity(s.gpa, 1);
        const sh = try s.sharedParse(src);
        const id = s.next_id;
        s.sheets.appendAssumeCapacity(.{ .id = id, .origin = origin, .name = owned, .sheet = sh.sheet, .shared = sh });
        s.next_id += 1;
        s.generation += 1;
        s.freeVars();
        s.clearCache();
        return id;
    }

    /// The shared parse of `src`, with one more user.
    fn sharedParse(s: *StyleSet, src: []const u8) !*Shared {
        lockShared();
        defer shared_lock.unlock();
        for (shared_list.items) |x| if (x.src.ptr == src.ptr and x.src.len == src.len) {
            x.refs += 1;
            return x;
        };
        const pa = std.heap.page_allocator;
        try shared_list.ensureUnusedCapacity(pa, 1);
        const sh = try pa.create(Shared);
        errdefer pa.destroy(sh);
        var sheet = try css_parse.parse(pa, src);
        errdefer sheet.deinit();
        try s.checkValues(&sheet);
        sh.* = .{ .src = src, .sheet = sheet, .refs = 1 };
        shared_list.appendAssumeCapacity(sh);
        return sh;
    }

    pub fn add(s: *StyleSet, origin: Origin, name: []const u8, src: []const u8) !u32 {
        var sheet = try css_parse.parse(s.gpa, src);
        errdefer sheet.deinit();
        try s.checkValues(&sheet);
        const owned = try s.gpa.dupe(u8, name);
        errdefer s.gpa.free(owned);
        const id = s.next_id;
        try s.sheets.append(s.gpa, .{ .id = id, .origin = origin, .name = owned, .sheet = sheet });
        s.next_id += 1;
        s.generation += 1;
        s.freeVars();
        s.clearCache();
        return id;
    }

    /// Adds a diagnostic for each declaration whose value changes no
    /// field of a style, such as `color: nocolor` or `padding: wide`. The
    /// declaration goes on two styles that differ in each field, so a
    /// valid value that equals a field of one changes the other. A value
    /// with var() depends on the widget and is not checked, and neither
    /// is `color: currentcolor`, which keeps the color.
    fn checkValues(s: *StyleSet, sheet: *css_parse.Sheet) !void {
        const a = sheet.arena.allocator();
        var out: std.ArrayListUnmanaged(css_parse.Diagnostic) = .empty;
        var scratch = std.heap.ArenaAllocator.init(s.gpa);
        defer scratch.deinit();
        const ctx: Ctx = .{ .s = s, .w = null, .a = scratch.allocator(), .env = .{}, .parent = null, .parent_font_size = 13 };
        const base: Style = .{};
        var other: Style = .{};
        perturb(Style, &other);
        for (sheet.rules) |r| for (r.decls) |d| try s.checkDecl(ctx, a, &out, d, &base, &other);
        for (sheet.keyframes) |k| for (k.stops) |st| for (st.decls) |d| try s.checkDecl(ctx, a, &out, d, &base, &other);
        if (out.items.len == 0) return;
        var all: std.ArrayListUnmanaged(css_parse.Diagnostic) = .empty;
        try all.appendSlice(a, sheet.diagnostics);
        try all.appendSlice(a, out.items);
        std.sort.insertion(css_parse.Diagnostic, all.items, {}, struct {
            fn less(_: void, x: css_parse.Diagnostic, y: css_parse.Diagnostic) bool {
                return x.line < y.line;
            }
        }.less);
        sheet.diagnostics = all.items;
    }

    fn checkDecl(s: *StyleSet, ctx: Ctx, a: std.mem.Allocator, out: *std.ArrayListUnmanaged(css_parse.Diagnostic), d: css_parse.Decl, base: *const Style, other: *const Style) !void {
        _ = s;
        if (d.prop == .custom) return;
        for (d.value) |t| if (t == .function and std.ascii.eqlIgnoreCase(t.function, "var")) return;
        if (d.prop == .color and Ctx.isKeyword(d.value, "currentcolor")) return;
        // The parser named a value that ztk does not support.
        var buf: [160]u8 = undefined;
        if (css_support.check(&buf, d.name, d.prop, d.value) != null) return;
        var x = base.*;
        ctx.apply(&x, d);
        if (!x.eql(base)) return;
        var y = other.*;
        ctx.apply(&y, d);
        if (!y.eql(other)) return;
        const text = try tokensText(a, d.value);
        try out.append(a, .{ .line = d.line, .message = try std.fmt.allocPrint(a, "bad value {s} for {s}", .{ text, d.name }) });
    }

    pub fn remove(s: *StyleSet, id: u32) void {
        for (s.sheets.items, 0..) |*sh, i| if (sh.id == id) {
            s.gpa.free(sh.name);
            if (sh.shared) |x| releaseShared(x) else sh.sheet.deinit();
            _ = s.sheets.orderedRemove(i);
            s.generation += 1;
            s.freeVars();
            s.clearCache();
            return;
        };
    }

    /// The `@keyframes` rule with a name. A later sheet wins.
    pub fn keyframes(s: *const StyleSet, name: []const u8) ?css_parse.Keyframes {
        var i = s.sheets.items.len;
        while (i > 0) {
            i -= 1;
            for (s.sheets.items[i].sheet.keyframes) |k| if (std.mem.eql(u8, k.name, name)) return k;
        }
        return null;
    }

    /// The style of one keyframe: the declarations on top of `base`.
    pub fn keyframeStyle(s: *StyleSet, w: *const Widget, base: *const Style, parent: ?*const Style, env: Env, decls: []const css_parse.Decl) Style {
        var arena = std.heap.ArenaAllocator.init(s.gpa);
        defer arena.deinit();
        const ctx: Ctx = .{ .s = s, .w = w, .a = arena.allocator(), .env = env, .parent = parent, .parent_font_size = if (parent) |p| p.font.size else env.root_font_size };
        var st = base.*;
        ctx.applyAll(&st, decls);
        sanitize(&st);
        return st;
    }

    /// Adds a diagnostic to each sheet of `matches` for each value that
    /// has an effect only on an item of a flex or a grid container, when
    /// `w` is not one: its parent style has no `display: flex` or `grid`.
    /// A value of the same line of a sheet gets one diagnostic.
    fn noteNoEffect(s: *StyleSet, w: *const Widget, parent: ?*const Style, matches: []const Match) void {
        if (parent) |p| if (p.flex.display or p.flex.grid) return;
        for (matches) |m| for (m.decls) |d| {
            const what = noEffectWhat(d) orelse continue;
            const id = s.sheets.items[m.sheet_index].id;
            var buf: [256]u8 = undefined;
            const msg = std.fmt.bufPrint(&buf, "{s}: {s} has no effect on {s}: its parent has no display: flex or grid", .{ d.name, what, w.path }) catch continue;
            if (s.hasDiagnostic(id, d.line, d.name)) continue;
            s.addDiagnostic(id, d.line, msg) catch {};
        };
    }

    /// Adds a diagnostic to the sheet of `m` for a declaration whose var()
    /// reads more than `max_var_tokens`.
    fn noteVarLimit(s: *StyleSet, m: Match, d: css_parse.Decl) void {
        const id = s.sheets.items[m.sheet_index].id;
        var buf: [256]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, "{s}: var() reads more than {d} tokens", .{ d.name, max_var_tokens }) catch return;
        for (s.diagnostics(id)) |dg| if (dg.line == d.line and std.mem.eql(u8, dg.message, msg)) return;
        s.addDiagnostic(id, d.line, msg) catch {};
    }

    /// True when the sheet `id` has a diagnostic of the property `name` on
    /// `line`.
    fn hasDiagnostic(s: *const StyleSet, id: u32, line: u32, name: []const u8) bool {
        for (s.sheets.items) |sh| if (sh.id == id) {
            for (sh.sheet.diagnostics) |dg| if (dg.line == line and std.mem.startsWith(u8, dg.message, name) and dg.message.len > name.len and dg.message[name.len] == ':') return true;
        };
        return false;
    }

    /// Adds a diagnostic to the sheet `id`, after its parse.
    pub fn addDiagnostic(s: *StyleSet, id: u32, line: u32, message: []const u8) !void {
        for (s.sheets.items) |*sh| if (sh.id == id) {
            // A shared parse stays as it is: the list of this app goes
            // in its own arena.
            const a = if (sh.shared != null) s.extra.allocator() else sh.sheet.arena.allocator();
            const old = sh.sheet.diagnostics;
            const list = try a.alloc(css_parse.Diagnostic, old.len + 1);
            @memcpy(list[0..old.len], old);
            list[old.len] = .{ .line = line, .message = try a.dupe(u8, message) };
            sh.sheet.diagnostics = list;
            return;
        };
    }

    /// The `@font-face` rules of the sheet `id`.
    pub fn fontFaces(s: *const StyleSet, id: u32) []const css_parse.FontFace {
        for (s.sheets.items) |sh| if (sh.id == id) return sh.sheet.font_faces;
        return &.{};
    }

    pub fn diagnostics(s: *const StyleSet, id: u32) []const css_parse.Diagnostic {
        for (s.sheets.items) |sh| if (sh.id == id) return sh.sheet.diagnostics;
        return &.{};
    }

    /// The declaration that wins for one of `props` on `w`, for
    /// `ztk::debug why`. It sorts the matches as `compute` does and gives
    /// the last one. It reads no cache and runs only when a script asks.
    pub fn explain(s: *const StyleSet, w: *const Widget, env0: Env, props: []const css_parse.Prop) ?Explained {
        const env = forWidget(env0, w);
        var best: ?Explained = null;
        var best_key: Match = undefined;
        for (s.sheets.items, 0..) |sh, si| {
            for (sh.sheet.rules) |rule| {
                if (!mediaOk(rule.media, env) or !containersOk(&rule, w, null)) continue;
                var spec: ?u32 = null;
                for (rule.selectors) |*sel| {
                    if (sel.part == null and select.matches(sel, w, null)) {
                        if (spec == null or sel.specificity > spec.?) spec = sel.specificity;
                    }
                }
                const sp = spec orelse continue;
                for (rule.decls, 0..) |d, di| {
                    if (std.mem.indexOfScalar(css_parse.Prop, props, d.prop) == null) continue;
                    const key: Match = .{ .origin = @backingInt(sh.origin), .specificity = sp, .sheet_index = @intCast(si), .order = rule.order, .decl_index = @intCast(di), .decls = &.{} };
                    if (best == null or !matchLess({}, key, best_key)) {
                        best = .{ .sheet = sh.name, .origin = sh.origin, .decl = d };
                        best_key = key;
                    }
                }
            }
        }
        return best;
    }

    /// The value of the variable `name` (with its `--`) for `w`, with each
    /// `var()` replaced. A color is `#rrggbb` or `#rrggbbaa`; another value
    /// is the text of the sheet. Null when `w` sees no valid value. The
    /// styles of `w` and its ancestors must be valid.
    pub fn variable(s: *StyleSet, a: std.mem.Allocator, w: *const Widget, env: Env, name: []const u8) !?[]const u8 {
        const c: Ctx = .{ .s = s, .w = w, .a = a, .env = env, .parent = null, .parent_font_size = 0 };
        const tokens = c.lookupVar(name) orelse return null;
        return c.valueText(tokens);
    }

    /// The text of the declaration of `prop` that wins for `w`, with each
    /// `var()` replaced, or null with no valid declaration.
    pub fn declared(s: *StyleSet, a: std.mem.Allocator, w: *const Widget, env: Env, prop: css_parse.Prop) !?[]const u8 {
        const e = s.explain(w, env, &.{prop}) orelse return null;
        const c: Ctx = .{ .s = s, .w = w, .a = a, .env = env, .parent = null, .parent_font_size = 0 };
        const text = try c.valueText(e.decl.value) orelse return null;
        return if (std.ascii.eqlIgnoreCase(text, "initial")) null else text;
    }

    fn mediaOk(m: css_parse.Media, env: Env) bool {
        if (m.starting and !env.starting) return false;
        if (m.dark) |d| if (d != env.dark) return false;
        if (m.coarse) |c| if (c != env.coarse) return false;
        if (m.legacy_scrollbars) |v| if (v != env.legacy_scrollbars) return false;
        if (m.more_contrast) |v| if (v != env.more_contrast) return false;
        if (m.less_transparency) |v| if (v != env.less_transparency) return false;
        if (m.less_motion) |v| if (v != env.less_motion) return false;
        if (m.min_width) |v| if (env.width < v) return false;
        if (m.max_width) |v| if (env.width > v) return false;
        if (m.min_height) |v| if (env.height < v) return false;
        if (m.max_height) |v| if (env.height > v) return false;
        if (m.platform) |p| if (!std.mem.eql(u8, p, env.platform)) return false;
        return true;
    }

    /// The style of a widget, or of a part of it. `parent` is the style
    /// of the parent widget, or null for a toplevel.
    /// The computed style. Each number of the result is finite and in the
    /// pixel range, so the code after this point needs no check of a style value.
    pub fn compute(s: *StyleSet, w: *const Widget, part: ?[]const u8, parent: ?*const Style, env: Env) Style {
        var st = s.computeRaw(w, part, parent, env);
        sanitize(&st);
        return st;
    }

    fn computeRaw(s: *StyleSet, w: *const Widget, part: ?[]const u8, parent: ?*const Style, env0: Env) Style {
        const env = forWidget(env0, w);
        s.compute_calls += 1;
        s.container_tests += s.container_conds.items.len;
        var arena = std.heap.ArenaAllocator.init(s.gpa);
        defer arena.deinit();
        const a = arena.allocator();

        // Collect the matching rules, or take them from the cache.
        var key_buf: [1024]u8 = undefined;
        var key_fba = std.heap.FixedBufferAllocator.init(&key_buf);
        var key: std.ArrayListUnmanaged(u8) = .empty;
        const key_ok = if (s.matchKey(w, part, env, &key, key_fba.allocator())) |_| true else |_| false;
        var entry: ?*Entry = null;
        if (key_ok) entry = s.cache.get(key.items);
        var matches_items: []const Match = &.{};
        if (entry) |c| {
            s.cache_hits += 1;
            matches_items = c.matches;
        } else {
            var matches: std.ArrayListUnmanaged(Match) = .empty;
            for (s.sheets.items, 0..) |sh, si| {
                for (sh.sheet.rules) |rule| {
                    if (!mediaOk(rule.media, env) or !containersOk(&rule, w, part)) continue;
                    var best: ?u32 = null;
                    for (rule.selectors) |*sel| {
                        if (select.matches(sel, w, part)) {
                            if (best == null or sel.specificity > best.?) best = sel.specificity;
                        }
                    }
                    if (best) |spec| matches.append(a, .{
                        .origin = @backingInt(sh.origin),
                        .specificity = spec,
                        .sheet_index = @intCast(si),
                        .order = rule.order,
                        .decl_index = 0,
                        .decls = rule.decls,
                    }) catch break;
                }
            }
            sort.stable(Match, matches.items, {}, matchLess);
            matches_items = matches.items;
            if (key_ok) store: {
                const k = s.gpa.dupe(u8, key.items) catch break :store;
                const v = s.gpa.dupe(Match, matches.items) catch {
                    s.gpa.free(k);
                    break :store;
                };
                const e = s.gpa.create(Entry) catch {
                    s.gpa.free(k);
                    s.gpa.free(v);
                    break :store;
                };
                var own_vars = false;
                for (v) |m| for (m.decls) |d| if (d.prop == .custom) {
                    own_vars = true;
                };
                e.* = .{ .matches = v, .memoizable = !own_vars };
                s.cache.put(s.gpa, k, e) catch {
                    s.gpa.free(k);
                    s.gpa.free(v);
                    s.gpa.destroy(e);
                    break :store;
                };
                entry = e;
            }
        }

        if (part == null) s.noteNoEffect(w, parent, matches_items);

        // The variables of this widget: its own declarations over those of its ancestors.
        var own: ?*Vars = null;
        for (matches_items) |m| for (m.decls) |d| if (d.prop == .custom) {
            if (own == null) {
                own = s.gpa.create(Vars) catch break;
                own.?.* = .empty;
            }
            own.?.put(s.gpa, d.name, d.value) catch {};
        };
        if (part == null) {
            // The same variables again leave the widgets below as they are.
            if (!sameVars(s.vars.get(w), own)) s.vars_gen +%= 1;
            if (s.vars.fetchRemove(w)) |kv| {
                kv.value.deinit(s.gpa);
                s.gpa.destroy(kv.value);
            }
            if (own) |o| s.vars.put(s.gpa, w, o) catch {
                o.deinit(s.gpa);
                s.gpa.destroy(o);
            };
        } else if (own) |o| {
            o.deinit(s.gpa);
            s.gpa.destroy(o);
            own = null;
        }

        // The nearest ancestor with variables decides which variables the widget sees.
        var holder: ?*const Widget = null;
        if (entry != null and entry.?.memoizable) {
            var x = w.parent;
            while (x) |wd| : (x = wd.parent) if (s.vars.contains(wd)) {
                holder = wd;
                break;
            };
            const e = entry.?;
            if (e.memo_ok and e.memo_gen == s.vars_gen and e.memo_holder == holder and
                e.memo_has_parent == (parent != null) and (parent == null or e.memo_parent.eql(parent.?)))
            {
                var out = e.memo;
                if (part == null) applyOptions(w, &out);
                autoNumeric(w, &out);
                return out;
            }
        }

        var st: Style = .{};
        st.font.size = env.root_font_size;
        if (parent) |p| {
            st.color = p.color;
            st.font = p.font;
            st.cursor = p.cursor;
            st.text_align = p.text_align;
            st.caret_color = p.caret_color;
        }
        const parent_font_size = st.font.size;
        var past = false;
        const ctx: Ctx = .{ .s = s, .w = w, .a = a, .env = env, .parent = parent, .parent_font_size = parent_font_size, .over = &past };

        // Pass 1: the font. Pass 2: the other properties.
        for ([2]u8{ 0, 1 }) |pass| {
            for (matches_items) |m| for (m.decls) |d| {
                const is_font = d.prop == .font_family or d.prop == .font_size or d.prop == .font_weight or d.prop == .font_style or d.prop == .font_variant_numeric;
                if (d.prop == .custom) continue;
                if (is_font != (pass == 0)) continue;
                ctx.apply(&st, d);
                if (past) s.noteVarLimit(m, d);
                past = false;
                if (d.prop == .color) st.color_named = m.origin > @backingInt(Origin.platform);
            };
        }
        if (entry != null and entry.?.memoizable) {
            const e = entry.?;
            e.memo_ok = true;
            e.memo_gen = s.vars_gen;
            e.memo_holder = holder;
            e.memo_has_parent = parent != null;
            if (parent) |p| e.memo_parent = p.*;
            e.memo = st;
        }
        if (part == null) applyOptions(w, &st);
        autoNumeric(w, &st);
        return st;
    }
};

/// The `-padding` of a `ttk` widget: one to four distances, left, top,
/// right, and bottom, as in Tk.
pub fn parsePadding(text: []const u8) ?geom.Insets {
    var v: [4]i32 = undefined;
    var n: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t\n");
    while (words.next()) |wd| {
        if (n == 4) return null;
        v[n] = @max(options.parsePixels(wd, 96.0 / 72.0) orelse return null, 0);
        n += 1;
    }
    if (n == 0) return null;
    const l = v[0];
    const t = if (n > 1) v[1] else l;
    const r = if (n > 2) v[2] else l;
    const b = if (n > 3) v[3] else t;
    return .{ .left = l, .top = t, .right = r, .bottom = b };
}

/// `top` drawn over the opaque `bottom`.
pub fn over(top: geom.Color, bottom: geom.Color) geom.Color {
    const a: u32 = top.a;
    const mix = struct {
        fn m(t: u8, b: u8, al: u32) u8 {
            return @intCast((@as(u32, t) * al + @as(u32, b) * (255 - al) + 127) / 255);
        }
    }.m;
    return .{ .r = mix(top.r, bottom.r, a), .g = mix(top.g, bottom.g, a), .b = mix(top.b, bottom.b, a) };
}

/// A text color with a contrast of at least `min` to 1 on the opaque
/// `bg`: `color` when it has it, else black or white, whichever has
/// more, with the alpha `alpha` when that still gives `min` to 1.
pub fn readableOn(bg: geom.Color, color: geom.Color, alpha: u8, min: f32) geom.Color {
    const contrast = @import("checks.zig").contrast;
    if (contrast(over(color, bg), bg) >= min) return color;
    const black: geom.Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: geom.Color = .{ .r = 255, .g = 255, .b = 255 };
    var c = if (contrast(black, bg) >= contrast(white, bg)) black else white;
    c.a = alpha;
    if (contrast(over(c, bg), bg) < min) c.a = 255;
    return c;
}

/// A -background of the script with no foreground of the script: the
/// text color of the scheme can lose its contrast on it, as light text
/// of the dark scheme on a light fill (ztk#1315). The text is black
/// or white then, with 4.5 to 1. A disabled widget keeps a part of its
/// fade, with 3 to 1: WCAG asks no contrast of a disabled control.
fn readableText(w: *const Widget, st: *Style, bg_set: bool, fg_set: bool) void {
    if (!bg_set or fg_set or st.color_named or st.background.a != 255 or st.color.a == 0) return;
    // A disabled widget with an opacity of its own is faded already, so
    // its text gets no second fade.
    const fade: u8 = if (st.opacity < 1) 255 else 150;
    st.color = if (w.state.disabled) readableOn(st.background, st.color, fade, 3) else readableOn(st.background, st.color, 255, 4.5);
}

/// The options that the script set on the widget: the origin `widget`.
/// `font-variant-numeric: auto`, the default, gives tabular digits to
/// text that changes, so a number that counts does not move the text
/// after it (ztk#1938): the text of a `-textvariable`, a `-text` that the
/// script changed after the widget was shown, and the classes that show
/// a value (progress bar, spinbox, scale).
fn autoNumeric(w: *const Widget, st: *Style) void {
    if (st.font.numeric != .auto) return;
    if (changingText(w)) st.font.numeric = .tabular;
}

pub fn changingText(w: *const Widget) bool {
    if (w.text_changed) return true;
    for ([_][]const u8{ "TProgressbar", "Spinbox", "TSpinbox", "Scale", "TScale" }) |c| if (std.mem.eql(u8, w.class.tk_class, c)) return true;
    if (options.maybe(w, "-textvariable")) |v| if (v.set and v.text.len > 0) return true;
    return false;
}

pub fn applyOptions(w: *const Widget, st: *Style) void {
    var bg_set = false;
    var fg_set = false;
    // The stylesheet gives each class a proportional family. A `-font`
    // with the default TkFixedFont (text, terminal) that the script did
    // not set keeps the size and the weight of the stylesheet, and gets
    // the monospace family.
    for (w.class.specs, w.opts) |sp, slot| {
        if (!slot.set and std.mem.eql(u8, sp.name, "-font") and std.mem.eql(u8, sp.default, "TkFixedFont")) st.font.family = "monospace";
    }
    for (w.class.specs, w.opts) |sp, slot| {
        if (!slot.set or sp.type == .synonym) continue;
        const n = sp.name;
        if (std.mem.eql(u8, n, "-background")) {
            if (slot.value == .color) {
                st.background = slot.value.color;
                st.background2 = null;
                bg_set = true;
            }
        } else if (std.mem.eql(u8, n, "-foreground")) {
            if (slot.value == .color) {
                st.color = slot.value.color;
                fg_set = true;
            }
        } else if (std.mem.eql(u8, n, "-borderwidth")) {
            if (slot.value == .pixels) {
                const v: f32 = @floatFromInt(@max(slot.value.pixels, 0));
                st.border_width = .{ v, v, v, v };
            }
        } else if (std.mem.eql(u8, n, "-highlightthickness")) {
            // As in Tk, a script that sets 0 gets no focus ring (#1493).
            if (slot.value == .pixels and slot.value.pixels <= 0) st.outline_width = 0;
        } else if (std.mem.eql(u8, n, "-padx")) {
            if (slot.value == .pixels) {
                st.padding.left = @max(slot.value.pixels, 0);
                st.padding.right = st.padding.left;
            }
        } else if (std.mem.eql(u8, n, "-pady")) {
            if (slot.value == .pixels) {
                st.padding.top = @max(slot.value.pixels, 0);
                st.padding.bottom = st.padding.top;
            }
        } else if (std.mem.eql(u8, n, "-font")) {
            if (@import("fontcmd.zig").parse(w.app, slot.text, st.font)) |d| st.font = d;
            // A font with underline or overstrike draws its lines as
            // text-decoration does (ztk#2411).
            const lines = @import("fontcmd.zig").linesOf(w.app, slot.text);
            if (lines[0]) st.text_decoration.underline = true;
            if (lines[1]) st.text_decoration.line_through = true;
        } else if (std.mem.eql(u8, n, "-relief")) {
            if (slot.value == .relief) switch (slot.value.relief) {
                .flat => st.border_width = .{ 0, 0, 0, 0 },
                else => |r| st.relief = reliefOf(@tagName(r)) orelse .solid,
            } else if (slot.text.len > 0) {
                if (reliefOf(slot.text)) |r| st.relief = r;
                if (std.mem.eql(u8, slot.text, "flat")) st.border_width = .{ 0, 0, 0, 0 };
            }
        } else if (std.mem.eql(u8, n, "-padding")) {
            // The -padding of a notebook is around its pages, inside the
            // client area (ttk/notebook.zig); its CSS padding is the space
            // of the theme at its edge.
            if (std.mem.eql(u8, w.class.command, "ttk::notebook")) continue;
            // A treeview puts its -padding inside the border itself
            // (ttk/treeview.zig), so it counts once, as in Tk.
            if (std.mem.eql(u8, w.class.command, "ttk::treeview")) continue;
            if (parsePadding(slot.text)) |p| st.padding = p;
        }
    }
    // The colors of a state win over -background and -foreground, as in
    // Tk: -activebackground and -activeforeground under the pointer, and
    // -disabledforeground while disabled (ztk#1320).
    for (w.class.specs, w.opts) |sp, slot| {
        if (!slot.set or sp.type == .synonym or slot.value != .color) continue;
        const n = sp.name;
        if (w.state.hover and !w.state.disabled and std.mem.eql(u8, n, "-activebackground")) {
            st.background = slot.value.color;
            st.background2 = null;
            bg_set = true;
        } else if ((w.state.hover and !w.state.disabled and std.mem.eql(u8, n, "-activeforeground")) or (w.state.disabled and std.mem.eql(u8, n, "-disabledforeground"))) {
            st.color = slot.value.color;
            fg_set = true;
        }
    }
    // The classic theme has the space of the default
    // -highlightthickness of Tk in its padding. A -highlightthickness of
    // the script changes that space, as in Tk, where the ring is outside
    // the border.
    if (w.app.classic_look) highlightSpace(w, st);
    // A frame, a labelframe, or a toplevel with an empty -background
    // draws no background and no border, as its manual page says.
    if (options.maybe(w, "-background")) |slot| if (slot.set and slot.text.len == 0) {
        st.background = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        st.background2 = null;
        st.border_width = .{ 0, 0, 0, 0 };
    };
    readableText(w, st, bg_set, fg_set);
}

fn highlightSpace(w: *const Widget, st: *Style) void {
    var hl: ?i32 = null;
    var def: i32 = 0;
    var padx = false;
    var pady = false;
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-highlightthickness")) {
            def = @max(options.parsePixels(sp.default, 1) orelse 0, 0);
            if (slot.set and slot.value == .pixels) hl = @max(slot.value.pixels, 0);
            // An option with no value of the script has the default of the
            // widget: on Windows it can differ from the one of X11 that
            // the stylesheet counts.
            if (hl == null) hl = @max(options.parsePixels(options.widgetDefault(@constCast(w), sp, w.app.it), 1) orelse def, 0);
        } else if (std.mem.eql(u8, sp.name, "-padx")) {
            padx = slot.set and slot.value == .pixels;
        } else if (std.mem.eql(u8, sp.name, "-pady")) {
            pady = slot.set and slot.value == .pixels;
        }
    }
    // A side with the padding of the stylesheet has the default space
    // already. A -padx or -pady of the script replaces that padding, so
    // its side gets the whole space.
    const h = hl orelse def;
    const dx: i32 = h - (if (padx) 0 else def);
    const dy: i32 = h - (if (pady) 0 else def);
    st.padding = .{
        .top = @max(st.padding.top + dy, 0),
        .right = @max(st.padding.right + dx, 0),
        .bottom = @max(st.padding.bottom + dy, 0),
        .left = @max(st.padding.left + dx, 0),
    };
}

/// Changes each field of a value, for the check of a declaration: a
/// number grows, a flag flips, an enum takes its next value, an optional
/// value swaps with null, and a text becomes a text that no sheet has.
fn perturb(comptime T: type, v: *T) void {
    switch (@typeInfo(T)) {
        .int => v.* +%= 1,
        .float => v.* += 0.37,
        .bool => v.* = !v.*,
        .@"enum" => |e| {
            const names = e.field_names;
            inline for (names, 0..) |n, k| if (v.* == @field(T, n)) {
                v.* = @field(T, names[(k + 1) % names.len]);
                return;
            };
        },
        .optional => |o| {
            if (v.* != null) {
                v.* = null;
            } else {
                var z = std.mem.zeroes(o.child);
                perturb(o.child, &z);
                v.* = z;
            }
        },
        .array => for (v) |*e| perturb(@TypeOf(e.*), e),
        .@"struct" => |st| inline for (st.field_names, st.field_types) |n, ft| perturb(ft, &@field(v.*, n)),
        .pointer => if (T == []const u8) {
            v.* = "\x00perturbed";
        },
        else => {},
    }
}

/// The text of the tokens of a value, for a diagnostic.
fn tokensText(a: std.mem.Allocator, tokens: []const Token) ![]const u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    for (tokens) |t| switch (t) {
        .ident => |n| try out.appendSlice(a, n),
        .function => |n| {
            try out.appendSlice(a, n);
            try out.append(a, '(');
        },
        .at_keyword => |n| try out.print(a, "@{s}", .{n}),
        .hash => |n| try out.print(a, "#{s}", .{n}),
        .string => |n| try out.print(a, "\"{s}\"", .{n}),
        .number => |n| try out.print(a, "{d}", .{n}),
        .dimension => |n| try out.print(a, "{d}{s}", .{ n.value, n.unit }),
        .percentage => |n| try out.print(a, "{d}%", .{n}),
        .delim => |c| try out.append(a, c),
        .colon => try out.append(a, ':'),
        .semicolon => try out.append(a, ';'),
        .comma => try out.append(a, ','),
        .lbrace => try out.append(a, '{'),
        .rbrace => try out.append(a, '}'),
        .lparen => try out.append(a, '('),
        .rparen => try out.append(a, ')'),
        .lbracket => try out.append(a, '['),
        .rbracket => try out.append(a, ']'),
        .whitespace => try out.append(a, ' '),
        .eof => {},
    };
    return out.items;
}

/// The most tokens that the var() of one declaration can read. Each
/// level of variables can repeat the level below it, so a short sheet
/// can ask for a value of any size (CSS Variables, section 3.3).
const max_var_tokens = 65536;

const Ctx = struct {
    s: *StyleSet,
    /// Null for the check of a sheet, which looks up no variable.
    w: ?*const Widget,
    a: std.mem.Allocator,
    env: Env,
    parent: ?*const Style,
    parent_font_size: f32,
    /// Set to true when a declaration reads more than `max_var_tokens`.
    over: ?*bool = null,

    /// The value of a custom property: the widget, then its ancestors.
    fn lookupVar(c: Ctx, name: []const u8) ?[]const Token {
        var x = c.w;
        while (x) |wd| : (x = wd.parent) {
            if (c.s.vars.get(wd)) |vars| if (vars.get(name)) |v| return v;
        }
        return null;
    }

    /// The text of a value with each var() replaced, or null when the
    /// value is invalid. A color has the form of Tk with an alpha.
    fn valueText(c: Ctx, tokens: []const Token) !?[]const u8 {
        var out: std.ArrayListUnmanaged(Token) = .empty;
        var left: usize = max_var_tokens;
        c.expand(tokens, 0, &left, &out) orelse return null;
        const v = trim(out.items);
        if (css_value.parseColor(v)) |col| {
            var buf: [9]u8 = undefined;
            return try c.a.dupe(u8, col.formatTkAlpha(&buf));
        }
        return try tokensText(c.a, v);
    }

    /// Replaces each var() in the tokens. Null means the value is invalid.
    /// `left` is the count of tokens that the declaration can still read.
    /// At 0 each call fails, also the call for a fallback, so the time has
    /// the same limit as the size.
    fn expand(c: Ctx, tokens: []const Token, depth: u32, left: *usize, out: *std.ArrayListUnmanaged(Token)) ?void {
        if (depth > 16) return null;
        left.* -|= tokens.len + 1;
        if (left.* == 0) return null;
        var i: usize = 0;
        while (i < tokens.len) : (i += 1) {
            const t = tokens[i];
            if (t == .function and std.ascii.eqlIgnoreCase(t.function, "var")) {
                // Find the closing parenthesis.
                var j = i + 1;
                var nest: usize = 1;
                while (j < tokens.len) : (j += 1) {
                    switch (tokens[j]) {
                        .function, .lparen => nest += 1,
                        .rparen => {
                            nest -= 1;
                            if (nest == 0) break;
                        },
                        else => {},
                    }
                }
                if (j >= tokens.len) return null;
                const inner = tokens[i + 1 .. j];
                var k: usize = 0;
                while (k < inner.len and inner[k] == .whitespace) k += 1;
                if (k >= inner.len or inner[k] != .ident) return null;
                const name = inner[k].ident;
                k += 1;
                while (k < inner.len and inner[k] == .whitespace) k += 1;
                var fallback: ?[]const Token = null;
                if (k < inner.len) {
                    if (inner[k] != .comma) return null;
                    fallback = inner[k + 1 ..];
                }
                if (c.lookupVar(name)) |v| {
                    var tmp: std.ArrayListUnmanaged(Token) = .empty;
                    if (c.expand(v, depth + 1, left, &tmp) != null) {
                        for (trim(tmp.items)) |x| out.append(c.a, x) catch return null;
                        i = j;
                        continue;
                    }
                }
                if (fallback) |fb| {
                    var tmp: std.ArrayListUnmanaged(Token) = .empty;
                    c.expand(trim(fb), depth + 1, left, &tmp) orelse return null;
                    for (tmp.items) |x| out.append(c.a, x) catch return null;
                    i = j;
                    continue;
                }
                return null;
            }
            out.append(c.a, t) catch return null;
        }
    }

    fn trim(t: []const Token) []const Token {
        var a: usize = 0;
        var b = t.len;
        while (a < b and t[a] == .whitespace) a += 1;
        while (b > a and t[b - 1] == .whitespace) b -= 1;
        return t[a..b];
    }

    fn lengthPx(c: Ctx, l: css_value.Length, em: f32) f32 {
        return switch (l.unit) {
            .px => l.value,
            .pt => l.value * 96.0 / 72.0,
            .em => l.value * em,
            .rem => l.value * c.env.root_font_size,
            .percent => l.value,
        };
    }

    fn color(c: Ctx, st: *const Style, tokens: []const Token) ?geom.Color {
        _ = c;
        const t = trim(tokens);
        if (t.len == 1 and t[0] == .ident and std.ascii.eqlIgnoreCase(t[0].ident, "currentcolor")) return st.color;
        return css_value.parseColor(t);
    }

    fn isKeyword(tokens: []const Token, kw: []const u8) bool {
        const t = trim(tokens);
        return t.len == 1 and t[0] == .ident and std.ascii.eqlIgnoreCase(t[0].ident, kw);
    }

    /// Splits at the commas that are not inside parentheses.
    fn splitCommas(c: Ctx, tokens: []const Token) []const []const Token {
        var out: std.ArrayListUnmanaged([]const Token) = .empty;
        var depth: usize = 0;
        var start: usize = 0;
        for (tokens, 0..) |t, i| {
            switch (t) {
                .function, .lparen => depth += 1,
                .rparen => depth -|= 1,
                .comma => if (depth == 0) {
                    out.append(c.a, tokens[start..i]) catch return out.items;
                    start = i + 1;
                },
                else => {},
            }
        }
        out.append(c.a, tokens[start..]) catch {};
        return out.items;
    }

    fn apply(c: Ctx, st: *Style, d: css_parse.Decl) void {
        var buf: std.ArrayListUnmanaged(Token) = .empty;
        var left: usize = max_var_tokens;
        if (c.expand(d.value, 0, &left, &buf) == null) {
            if (left == 0) if (c.over) |o| {
                o.* = true;
            };
            return;
        }
        const v = trim(buf.items);
        if (v.len == 0) return;
        const em = st.font.size;
        const init_style: Style = .{};
        if (isKeyword(v, "inherit") or isKeyword(v, "initial")) {
            const src: Style = if (isKeyword(v, "inherit")) (if (c.parent) |p| p.* else init_style) else init_style;
            switch (d.prop) {
                .color => st.color = src.color,
                .background_color, .background => {
                    st.background = src.background;
                    st.background2 = src.background2;
                },
                .border => {
                    st.border_width = src.border_width;
                    st.border_color = src.border_color;
                },
                .border_width => st.border_width = src.border_width,
                .border_color => st.border_color = src.border_color,
                .border_style => st.relief = src.relief,
                .border_radius => st.radius = src.radius,
                .corner_shape => {
                    st.corner_smooth = src.corner_smooth;
                    st.corner_step = src.corner_step;
                },
                .padding => {
                    st.padding = src.padding;
                    st.flex.pct.padding = src.flex.pct.padding;
                },
                .padding_top => {
                    st.padding.top = src.padding.top;
                    st.flex.pct.padding[0] = src.flex.pct.padding[0];
                },
                .padding_right => {
                    st.padding.right = src.padding.right;
                    st.flex.pct.padding[1] = src.flex.pct.padding[1];
                },
                .padding_bottom => {
                    st.padding.bottom = src.padding.bottom;
                    st.flex.pct.padding[2] = src.flex.pct.padding[2];
                },
                .padding_left => {
                    st.padding.left = src.padding.left;
                    st.flex.pct.padding[3] = src.flex.pct.padding[3];
                },
                .font_family => st.font.family = src.font.family,
                .font_size => st.font.size = if (c.parent != null and isKeyword(v, "inherit")) c.parent_font_size else c.env.root_font_size,
                .font_weight => st.font.weight = src.font.weight,
                .font_style => st.font.italic = src.font.italic,
                .font_variant_numeric => st.font.numeric = src.font.numeric,
                .width_hold => st.width_hold = src.width_hold,
                .layout_animation => st.layout_animation = src.layout_animation,
                .opacity => st.opacity = src.opacity,
                .translate => st.translate = src.translate,
                .scale => st.scale = src.scale,
                .rotate => st.rotate = src.rotate,
                .transform => st.transform = src.transform,
                .transform_origin => st.transform_origin = src.transform_origin,
                .box_shadow => st.shadow = src.shadow,
                .outline => {
                    st.outline_width = src.outline_width;
                    st.outline_color = src.outline_color;
                },
                .outline_offset => st.outline_offset = src.outline_offset,
                .outline_color => st.outline_color = src.outline_color,
                .outline_width => st.outline_width = src.outline_width,
                .border_top_width => st.border_width[0] = src.border_width[0],
                .border_right_width => st.border_width[1] = src.border_width[1],
                .border_bottom_width => st.border_width[2] = src.border_width[2],
                .border_left_width => st.border_width[3] = src.border_width[3],
                .corner_flare => {
                    st.flare = src.flare;
                    st.flare_off = src.flare_off;
                },
                .min_width => {
                    st.min_width = src.min_width;
                    st.flex.pct.min_width = src.flex.pct.min_width;
                },
                .min_height => {
                    st.min_height = src.min_height;
                    st.flex.pct.min_height = src.flex.pct.min_height;
                },
                .transition => st.transition = src.transition,
                .animation => st.animation = src.animation,
                .caret_color => st.caret_color = src.caret_color,
                .cursor => st.cursor = src.cursor,
                .text_align => st.text_align = src.text_align,
                .text_overflow => st.text_overflow = src.text_overflow,
                .text_decoration => st.text_decoration = src.text_decoration,
                .backdrop => st.backdrop = src.backdrop,
                .backdrop_filter => st.backdrop = src.backdrop,
                .letter_spacing => st.font.tracking = src.font.tracking,
                .line_height => st.font.leading = src.font.leading,
                .display, .flex_direction, .flex_wrap, .flex_flow, .justify_content, .align_items, .align_content, .align_self, .gap, .row_gap, .column_gap, .flex, .flex_grow, .flex_shrink, .flex_basis, .order, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left, .width, .height, .max_width, .max_height, .overflow, .overflow_x, .overflow_y, .grid_template_columns, .grid_template_rows, .grid_auto_columns, .grid_auto_rows, .grid_column, .grid_row, .grid_column_start, .grid_column_end, .grid_row_start, .grid_row_end, .grid_template_areas, .grid_area, .grid_auto_flow, .justify_items, .justify_self, .aspect_ratio, .container_type, .container_name, .container => copyFlex(&st.flex, &src.flex, d.prop),
                .custom => {},
            }
            return;
        }
        switch (d.prop) {
            .color => if (c.color(st, v)) |x| {
                st.color = x;
            },
            .background_color => if (c.color(st, v)) |x| {
                st.background = x;
                st.background2 = null;
            },
            .background => c.applyBackground(st, v),
            .caret_color => if (c.color(st, v)) |x| {
                st.caret_color = x;
            },
            .border_color => if (c.color(st, v)) |x| {
                st.border_color = x;
            },
            .border_width => if (css_value.parseSides(v)) |sides| {
                for (sides, 0..) |l, i| st.border_width[i] = @max(c.lengthPx(l, em), 0);
            },
            .border => c.applyBorder(st, v),
            .border_style => if (v.len == 1 and v[0] == .ident) {
                if (reliefOf(v[0].ident)) |r| st.relief = r;
            },
            .border_radius => c.applyRadius(st, v),
            .corner_shape => if (v.len >= 1 and v[0] == .ident) {
                const id = v[0].ident;
                if (v.len == 1 and std.ascii.eqlIgnoreCase(id, "squircle")) {
                    st.corner_smooth = true;
                    st.corner_step = 0;
                }
                if (v.len == 1 and std.ascii.eqlIgnoreCase(id, "round")) {
                    st.corner_smooth = false;
                    st.corner_step = 0;
                }
                if (std.ascii.eqlIgnoreCase(id, "step") and v.len <= 3) {
                    const len: f32 = if (v.len == 1) 2 else if (css_value.parseLength(v[v.len - 1])) |l| c.lengthPx(l, em) else 0;
                    if (len > 0) {
                        st.corner_smooth = false;
                        st.corner_step = len;
                    }
                }
            },
            .padding => if (css_value.parseSides(v)) |sides| {
                var p: [4]i32 = undefined;
                for (sides, &p, &st.flex.pct.padding) |l, *o, *pc| {
                    pc.* = if (l.unit == .percent) l.value / 100 else -1;
                    o.* = if (l.unit == .percent) 0 else c.px(l, em);
                }
                st.padding = .{ .top = p[0], .right = p[1], .bottom = p[2], .left = p[3] };
            },
            .padding_top, .padding_right, .padding_bottom, .padding_left => if (c.single(v)) |l| {
                const k: usize = switch (d.prop) {
                    .padding_top => 0,
                    .padding_right => 1,
                    .padding_bottom => 2,
                    else => 3,
                };
                st.flex.pct.padding[k] = if (l.unit == .percent) l.value / 100 else -1;
                const n = if (l.unit == .percent) 0 else c.px(l, em);
                switch (k) {
                    0 => st.padding.top = n,
                    1 => st.padding.right = n,
                    2 => st.padding.bottom = n,
                    else => st.padding.left = n,
                }
            },
            .font_family => {
                // With no memory the list of parts can be empty.
                const families = c.splitCommas(v);
                if (families.len == 0) return;
                const t = trim(families[0]);
                if (t.len > 0) switch (t[0]) {
                    .ident => |n| st.font.family = c.s.intern(n),
                    .string => |n| st.font.family = c.s.intern(n),
                    else => {},
                };
            },
            .font_size => if (c.single(v)) |l| {
                const base = c.parent_font_size;
                st.font.size = switch (l.unit) {
                    .em => l.value * base,
                    .percent => l.value / 100 * base,
                    .px, .pt => c.lengthPx(l, base) * c.env.font_scale,
                    else => c.lengthPx(l, base),
                };
            },
            .font_weight => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "normal")) st.font.weight = 400 else if (std.ascii.eqlIgnoreCase(n, "bold")) st.font.weight = 700;
                    },
                    .number => |n| st.font.weight = @intFromFloat(num.clampF(n, 100, 900)),
                    else => {},
                };
            },
            .font_style => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "italic") or std.ascii.eqlIgnoreCase(n, "oblique")) st.font.italic = true else if (std.ascii.eqlIgnoreCase(n, "normal")) st.font.italic = false;
                    },
                    else => {},
                };
            },
            .layout_animation => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "none")) st.layout_animation = false else if (std.ascii.eqlIgnoreCase(n, "auto")) st.layout_animation = true;
                    },
                    else => {},
                };
            },
            .width_hold => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "none")) st.width_hold = false else if (std.ascii.eqlIgnoreCase(n, "auto")) st.width_hold = true;
                    },
                    else => {},
                };
            },
            .font_variant_numeric => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "tabular-nums")) st.font.numeric = .tabular else if (std.ascii.eqlIgnoreCase(n, "proportional-nums") or std.ascii.eqlIgnoreCase(n, "normal")) st.font.numeric = .proportional else if (std.ascii.eqlIgnoreCase(n, "auto")) st.font.numeric = .auto;
                    },
                    else => {},
                };
            },
            .opacity => {
                const t = trim(v);
                if (t.len == 1) switch (t[0]) {
                    .number => |n| st.opacity = std.math.clamp(n, 0, 1),
                    .percentage => |n| st.opacity = std.math.clamp(n / 100, 0, 1),
                    else => {},
                };
            },
            .translate => c.applyTranslate(st, v, em),
            .scale => applyScale(st, v),
            .rotate => if (isKeyword(v, "none")) {
                st.rotate = 0;
            } else if (trim(v).len == 1) {
                if (angleOf(trim(v)[0])) |a| st.rotate = a;
            },
            .transform => c.applyTransform(st, v, em),
            .transform_origin => c.applyOrigin(st, v, em),
            .box_shadow => c.applyShadow(st, v),
            .outline => c.applyOutline(st, v),
            .corner_flare => {
                if (c.single(v)) |l| {
                    st.flare = std.math.clamp(c.lengthPx(l, em), 0, @as(f32, num.max_px));
                    st.flare_off = -1;
                } else if (css_value.parseSides(v)) |sides| {
                    st.flare = std.math.clamp(c.lengthPx(sides[0], em), 0, @as(f32, num.max_px));
                    st.flare_off = std.math.clamp(c.lengthPx(sides[1], em), 0, @as(f32, num.max_px));
                }
            },
            .outline_offset => if (c.single(v)) |l| {
                st.outline_offset = c.lengthPx(l, em);
            },
            .outline_color => if (c.color(st, v)) |x| {
                st.outline_color = x;
            },
            .outline_width => if (c.single(v)) |l| {
                st.outline_width = @max(c.lengthPx(l, em), 0);
            },
            // One side of `border-width`: top, right, bottom, left.
            .border_top_width, .border_right_width, .border_bottom_width, .border_left_width => if (c.single(v)) |l| {
                const side: usize = switch (d.prop) {
                    .border_top_width => 0,
                    .border_right_width => 1,
                    .border_bottom_width => 2,
                    else => 3,
                };
                st.border_width[side] = @max(c.lengthPx(l, em), 0);
            },
            .min_width => if (c.single(v)) |l| {
                st.flex.pct.min_width = if (l.unit == .percent) @max(l.value / 100, 0) else -1;
                st.min_width = if (l.unit == .percent) 0 else num.pxRound(@max(c.lengthPx(l, em), 0));
            },
            .min_height => if (c.single(v)) |l| {
                st.flex.pct.min_height = if (l.unit == .percent) @max(l.value / 100, 0) else -1;
                st.min_height = if (l.unit == .percent) 0 else num.pxRound(@max(c.lengthPx(l, em), 0));
            },
            .transition => c.applyTransition(st, v),
            .animation => c.applyAnimation(st, v),
            .cursor => {
                const t = trim(v);
                if (t.len == 1 and t[0] == .ident) st.cursor = c.s.intern(t[0].ident);
            },
            .text_align => {
                const t = trim(v);
                if (t.len == 1 and t[0] == .ident) {
                    const n = t[0].ident;
                    if (std.ascii.eqlIgnoreCase(n, "left")) st.text_align = .left else if (std.ascii.eqlIgnoreCase(n, "center")) st.text_align = .center else if (std.ascii.eqlIgnoreCase(n, "right")) st.text_align = .right;
                }
            },
            .text_overflow => {
                const t = trim(v);
                if (t.len == 1 and t[0] == .ident) {
                    const n = t[0].ident;
                    if (std.ascii.eqlIgnoreCase(n, "clip")) st.text_overflow = .clip else if (std.ascii.eqlIgnoreCase(n, "ellipsis")) st.text_overflow = .ellipsis;
                }
            },
            // `none`, or `underline` and `line-through` in any order. The
            // style and the color of the line are not supported.
            .text_decoration => {
                var deco: TextDecoration = .{};
                var ok = true;
                for (trim(v)) |tok| switch (tok) {
                    .ident => |n| {
                        if (std.ascii.eqlIgnoreCase(n, "underline")) deco.underline = true else if (std.ascii.eqlIgnoreCase(n, "line-through")) deco.line_through = true else if (!std.ascii.eqlIgnoreCase(n, "none")) ok = false;
                    },
                    .whitespace => {},
                    else => ok = false,
                };
                if (ok) st.text_decoration = deco;
            },
            .backdrop => {
                const t = trim(v);
                if (t.len == 1 and t[0] == .ident) {
                    if (std.meta.stringToEnum(scene.Material, t[0].ident)) |m| st.backdrop = m;
                }
            },
            // `backdrop-filter: blur(R)` is the material `popover` of the
            // system: a blur of what is behind (`css/support.zig` gives
            // the diagnostic). `none` is no material.
            .backdrop_filter => {
                const t = trim(v);
                if (t.len == 1 and t[0] == .ident and std.ascii.eqlIgnoreCase(t[0].ident, "none")) {
                    st.backdrop = .none;
                } else if (t.len >= 1 and t[0] == .function and std.ascii.eqlIgnoreCase(t[0].function, "blur")) {
                    st.backdrop = .popover;
                }
            },
            // `normal` or a length; a percent is of the font size.
            .letter_spacing => {
                const t = trim(v);
                if (t.len != 1) return;
                if (t[0] == .ident and std.ascii.eqlIgnoreCase(t[0].ident, "normal")) {
                    st.font.tracking = 0;
                } else if (t[0] == .number and t[0].number == 0) {
                    st.font.tracking = 0;
                } else if (signedPercent(t[0])) |p| {
                    st.font.tracking = p * st.font.size;
                } else if (css_value.parseLength(t[0])) |l| {
                    st.font.tracking = c.lengthPx(l, em);
                }
            },
            // `normal`, a number (a factor of the font size, which the
            // children inherit as a factor), a length, or a percent.
            .line_height => {
                const t = trim(v);
                if (t.len != 1) return;
                switch (t[0]) {
                    .ident => |n| if (std.ascii.eqlIgnoreCase(n, "normal")) {
                        st.font.leading = 0;
                    },
                    .number => |n| if (n > 0) {
                        st.font.leading = -n;
                    },
                    else => if (percent(t[0])) |p| {
                        if (p > 0) st.font.leading = p * st.font.size;
                    } else if (css_value.parseLength(t[0])) |l| {
                        const n = c.lengthPx(l, em);
                        if (n > 0) st.font.leading = n;
                    },
                }
            },
            .display, .flex_direction, .flex_wrap, .flex_flow, .justify_content, .align_items, .align_content, .align_self, .gap, .row_gap, .column_gap, .flex, .flex_grow, .flex_shrink, .flex_basis, .order, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left, .width, .height, .max_width, .max_height, .overflow, .overflow_x, .overflow_y, .grid_template_columns, .grid_template_rows, .grid_auto_columns, .grid_auto_rows, .grid_column, .grid_row, .grid_column_start, .grid_column_end, .grid_row_start, .grid_row_end, .grid_template_areas, .grid_area, .grid_auto_flow, .justify_items, .justify_self, .aspect_ratio, .container_type, .container_name, .container => c.applyFlex(&st.flex, d.prop, v, em),
            .custom => {},
        }
    }

    /// The names of `container-name` with one space between them, or an
    /// empty text for `none`.
    fn containerName(c: Ctx, v: []const Token) ?[]const u8 {
        const t = trim(v);
        if (isKeyword(t, "none")) return "";
        var out: std.ArrayListUnmanaged(u8) = .empty;
        for (t) |tk| switch (tk) {
            .whitespace => {},
            .ident => |n| {
                if (!css_parse.nameOk(n)) return null;
                if (out.items.len > 0) out.append(c.a, ' ') catch return null;
                out.appendSlice(c.a, n) catch return null;
            },
            else => return null,
        };
        return if (out.items.len == 0) null else c.s.intern(out.items);
    }

    fn ident(v: []const Token) ?[]const u8 {
        const t = trim(v);
        if (t.len == 1 and t[0] == .ident) return t[0].ident;
        return null;
    }

    fn edge(e: css_value.GridEdge) flex_solve.Edge {
        return .{ .line = e.line, .span = e.span };
    }

    fn number(v: []const Token) ?f32 {
        const t = trim(v);
        if (t.len == 1 and t[0] == .number) return t[0].number;
        return null;
    }

    /// A length in logical pixels, or null. A percentage is no length here.
    fn flexLength(c: Ctx, tok: Token, em: f32) ?i32 {
        const l = css_value.parseLength(tok) orelse return null;
        if (l.unit == .percent) return null;
        return num.pxRound(c.lengthPx(l, em));
    }

    /// A length, or -1 for the keyword `kw`.
    fn lengthOr(c: Ctx, v: []const Token, em: f32, kw: []const []const u8) ?i32 {
        const t = trim(v);
        if (t.len != 1) return null;
        if (t[0] == .ident) {
            for (kw) |k| if (std.ascii.eqlIgnoreCase(t[0].ident, k)) return -1;
            return null;
        }
        const n = c.flexLength(t[0], em) orelse return null;
        return @max(n, 0);
    }

    fn applyFlex(c: Ctx, f: *Flex, prop: css_parse.Prop, v: []const Token, em: f32) void {
        switch (prop) {
            .display => if (ident(v)) |n| {
                f.display = std.ascii.eqlIgnoreCase(n, "flex");
                f.none = std.ascii.eqlIgnoreCase(n, "none");
                f.grid = std.ascii.eqlIgnoreCase(n, "grid");
            },
            .grid_template_columns, .grid_template_rows => {
                const a: usize = if (prop == .grid_template_columns) 0 else 1;
                const sub = if (ident(v)) |n| std.ascii.eqlIgnoreCase(n, "subgrid") else false;
                const ts = if (sub) grid_solve.Tracks{} else c.tracks(v, em) orelse return;
                if (a == 0) f.columns = ts else f.rows = ts;
                f.subgrid[a] = sub;
            },
            .grid_auto_columns => if (c.tracks(v, em)) |ts| {
                f.auto_columns = ts;
            },
            .grid_auto_rows => if (c.tracks(v, em)) |ts| {
                f.auto_rows = ts;
            },
            .grid_column, .grid_row => if (css_value.parseGridPlace(v)) |p| {
                const a: usize = if (prop == .grid_column) 0 else 1;
                f.place[a] = .{ .start = edge(p[0]), .end = edge(p[1]) };
            },
            .grid_template_areas => if (css_value.parseGridAreas(v)) |as| {
                f.areas = as;
            },
            .grid_auto_flow => if (css_value.parseGridFlow(v)) |fl| {
                f.flow_column = fl[0];
                f.dense = fl[1];
            },
            .grid_area => if (css_value.parseGridArea(v)) |h| {
                f.area = h;
            },
            .container_type => if (css_value.parseContainerType(v)) |x| {
                f.container = x;
            },
            .container_name => if (c.containerName(v)) |n| {
                f.container_name = n;
            },
            // `NAME / TYPE`. With no type, it is `normal`.
            .container => {
                const cut = for (v, 0..) |t, i| {
                    if (t == .delim and t.delim == '/') break i;
                } else v.len;
                const kind = if (cut < v.len) css_value.parseContainerType(v[cut + 1 ..]) orelse return else .normal;
                f.container_name = c.containerName(v[0..cut]) orelse return;
                f.container = kind;
            },
            .aspect_ratio => if (css_value.parseRatio(v)) |r| {
                f.ratio = r;
            },
            .grid_column_start, .grid_column_end, .grid_row_start, .grid_row_end => if (css_value.parseGridEdge(v)) |e| {
                const a: usize = if (prop == .grid_column_start or prop == .grid_column_end) 0 else 1;
                if (prop == .grid_column_start or prop == .grid_row_start) f.place[a].start = edge(e) else f.place[a].end = edge(e);
            },
            .flex_direction => if (ident(v)) |n| if (flexWord(flex_solve.Direction, n)) |x| {
                f.direction = x;
            },
            .flex_wrap => if (ident(v)) |n| if (flexWord(flex_solve.Wrap, n)) |x| {
                f.wrap = x;
            },
            .flex_flow => {
                var dir = f.direction;
                var wrap = f.wrap;
                for (trim(v)) |tk| switch (tk) {
                    .whitespace => {},
                    .ident => |n| if (flexWord(flex_solve.Direction, n)) |x| {
                        dir = x;
                    } else if (flexWord(flex_solve.Wrap, n)) |x| {
                        wrap = x;
                    } else return,
                    else => return,
                };
                f.direction = dir;
                f.wrap = wrap;
            },
            .justify_content => if (ident(v)) |n| if (flexWord(flex_solve.Justify, n)) |x| {
                f.justify = x;
            },
            .align_items => if (ident(v)) |n| if (flexWord(flex_solve.Align, n)) |x| {
                if (x != .auto) f.align_items = x;
            },
            .align_self => if (ident(v)) |n| if (flexWord(flex_solve.Align, n)) |x| {
                f.align_self = x;
            },
            .justify_items => if (ident(v)) |n| if (flexWord(flex_solve.Align, n)) |x| {
                if (x != .auto) f.justify_items = x;
            },
            .justify_self => if (ident(v)) |n| if (flexWord(flex_solve.Align, n)) |x| {
                f.justify_self = x;
            },
            .align_content => if (ident(v)) |n| if (flexWord(flex_solve.Content, n)) |x| {
                f.align_content = x;
            },
            .gap => {
                var out: [2]i32 = undefined;
                var pc: [2]f32 = undefined;
                var k: usize = 0;
                for (trim(v)) |tk| {
                    if (tk == .whitespace) continue;
                    if (k == 2) return;
                    pc[k] = percent(tk) orelse -1;
                    out[k] = if (pc[k] >= 0) 0 else @max(c.flexLength(tk, em) orelse return, 0);
                    k += 1;
                }
                if (k == 0) return;
                f.row_gap = out[0];
                f.column_gap = if (k == 2) out[1] else out[0];
                f.pct.row_gap = pc[0];
                f.pct.column_gap = if (k == 2) pc[1] else pc[0];
            },
            .row_gap => if (onePercent(v)) |p| {
                f.row_gap = 0;
                f.pct.row_gap = p;
            } else if (c.lengthOr(v, em, &.{"normal"})) |n| {
                f.row_gap = @max(n, 0);
                f.pct.row_gap = -1;
            },
            .column_gap => if (onePercent(v)) |p| {
                f.column_gap = 0;
                f.pct.column_gap = p;
            } else if (c.lengthOr(v, em, &.{"normal"})) |n| {
                f.column_gap = @max(n, 0);
                f.pct.column_gap = -1;
            },
            .flex => c.applyFlexShorthand(f, v, em),
            .flex_grow => if (number(v)) |n| {
                if (n >= 0) f.grow = n;
            },
            .flex_shrink => if (number(v)) |n| {
                if (n >= 0) f.shrink = n;
            },
            .flex_basis => if (onePercent(v)) |p| {
                f.basis = -1;
                f.pct.basis = p;
            } else if (c.lengthOr(v, em, &.{ "auto", "content" })) |n| {
                f.basis = n;
                f.pct.basis = -1;
            },
            .order => if (number(v)) |n| {
                if (n == @trunc(n)) f.order = @intFromFloat(num.clampF(n, -1_000_000, 1_000_000));
            },
            .margin => {
                const sides = css_value.parseSides(v) orelse return;
                var m: [4]i32 = undefined;
                for (sides, &m, &f.pct.margin) |l, *o, *pc| {
                    pc.* = if (l.unit == .percent) l.value / 100 else null;
                    o.* = if (l.unit == .percent) 0 else num.pxRound(c.lengthPx(l, em));
                }
                f.margin = .{ .top = m[0], .right = m[1], .bottom = m[2], .left = m[3] };
            },
            .margin_top, .margin_right, .margin_bottom, .margin_left => {
                const t = trim(v);
                if (t.len != 1) return;
                const pc = signedPercent(t[0]);
                const n = if (pc != null) 0 else c.flexLength(t[0], em) orelse return;
                const side: usize = switch (prop) {
                    .margin_top => 0,
                    .margin_right => 1,
                    .margin_bottom => 2,
                    else => 3,
                };
                f.pct.margin[side] = pc;
                switch (side) {
                    0 => f.margin.top = n,
                    1 => f.margin.right = n,
                    2 => f.margin.bottom = n,
                    else => f.margin.left = n,
                }
            },
            .width => c.sizeOrPercent(v, em, &.{"auto"}, &f.width, &f.pct.width),
            .height => c.sizeOrPercent(v, em, &.{"auto"}, &f.height, &f.pct.height),
            .max_width => c.sizeOrPercent(v, em, &.{"none"}, &f.max_width, &f.pct.max_width),
            .max_height => c.sizeOrPercent(v, em, &.{"none"}, &f.max_height, &f.pct.max_height),
            // One word sets both axes; two words are x, then y.
            .overflow => {
                var out: [2]Overflow = undefined;
                var k: usize = 0;
                for (trim(v)) |tk| switch (tk) {
                    .whitespace => {},
                    .ident => |n| {
                        if (k == 2) return;
                        out[k] = overflowWord(n) orelse return;
                        k += 1;
                    },
                    else => return,
                };
                if (k == 0) return;
                f.overflow = .{ out[0], if (k == 2) out[1] else out[0] };
            },
            .overflow_x, .overflow_y => if (ident(v)) |n| if (overflowWord(n)) |o| {
                f.overflow[if (prop == .overflow_x) 0 else 1] = o;
            },
            else => {},
        }
    }

    /// The tracks of `grid-template-columns`, `grid-template-rows`, and
    /// `grid-auto-*`: `none`, or lengths, percents, `fr`, `auto`, and
    /// `minmax(MIN, MAX)`, with `repeat(N, TRACK ...)`. Null for a value
    /// outside that subset.
    fn tracks(c: Ctx, v: []const Token, em: f32) ?grid_solve.Tracks {
        var ts: grid_solve.Tracks = .{};
        const t = trim(v);
        if (t.len == 1 and t[0] == .ident and std.ascii.eqlIgnoreCase(t[0].ident, "none")) return ts;
        var i: usize = 0;
        while (i < t.len) : (i += 1) {
            const tk = t[i];
            switch (tk) {
                .whitespace => {},
                .function => |name| {
                    if (std.ascii.eqlIgnoreCase(name, "minmax") or std.ascii.eqlIgnoreCase(name, "fit-content")) {
                        if (ts.len == grid_solve.max_tracks) return null;
                        ts.t[ts.len] = c.trackFunc(t, &i, em) orelse return null;
                        ts.len += 1;
                        continue;
                    }
                    if (!std.ascii.eqlIgnoreCase(name, "repeat")) return null;
                    // repeat(N, TRACK ...)
                    var j = i + 1;
                    var count: ?usize = null;
                    var first: usize = ts.len;
                    while (j < t.len and t[j] != .rparen) : (j += 1) switch (t[j]) {
                        .whitespace => {},
                        .comma => if (count == null) return null,
                        .number => |n| {
                            if (count != null or n < 1 or n != @trunc(n) or n > grid_solve.max_tracks) return null;
                            count = @intFromFloat(n);
                            first = ts.len;
                        },
                        else => {
                            if (count == null) return null;
                            if (ts.len == grid_solve.max_tracks) return null;
                            ts.t[ts.len] = (if (t[j] == .function) c.trackFunc(t, &j, em) else c.track(t[j], em)) orelse return null;
                            ts.len += 1;
                        },
                    };
                    if (j >= t.len) return null;
                    const n = count orelse return null;
                    const one = ts.len - first;
                    if (one == 0) return null;
                    var k: usize = 1;
                    while (k < n) : (k += 1) for (0..one) |x| {
                        if (ts.len == grid_solve.max_tracks) return null;
                        ts.t[ts.len] = ts.t[first + x];
                        ts.len += 1;
                    };
                    i = j;
                },
                else => {
                    if (ts.len == grid_solve.max_tracks) return null;
                    ts.t[ts.len] = c.track(tk, em) orelse return null;
                    ts.len += 1;
                },
            }
        }
        return ts;
    }

    /// The track of `minmax()` or `fit-content()` at `t[i.*]`. Moves `i`
    /// to its ")".
    fn trackFunc(c: Ctx, t: []const Token, i: *usize, em: f32) ?grid_solve.Track {
        const name = t[i.*].function;
        if (std.ascii.eqlIgnoreCase(name, "minmax")) return c.minmax(t, i, em);
        if (std.ascii.eqlIgnoreCase(name, "fit-content")) return c.fitContent(t, i, em);
        return null;
    }

    /// The track of `fit-content(MAX)` at `t[i.*]`: MAX is a length or a
    /// percent. Moves `i` to its ")".
    fn fitContent(c: Ctx, t: []const Token, i: *usize, em: f32) ?grid_solve.Track {
        var out: ?grid_solve.Track = null;
        var j = i.* + 1;
        while (j < t.len and t[j] != .rparen) : (j += 1) switch (t[j]) {
            .whitespace => {},
            else => {
                if (out != null) return null;
                const tr = c.track(t[j], em) orelse return null;
                if (tr.kind != .px and tr.kind != .pct) return null;
                out = tr;
            },
        };
        if (j >= t.len) return null;
        var tr = out orelse return null;
        i.* = j;
        tr.min = .{ .kind = .auto };
        tr.fit = true;
        return tr;
    }

    /// The track of `minmax(MIN, MAX)` at `t[i.*]`. Moves `i` to its ")".
    /// MIN is a length, a percent, or `auto`. MAX is a length, a
    /// percent, `auto`, or `fr`.
    fn minmax(c: Ctx, t: []const Token, i: *usize, em: f32) ?grid_solve.Track {
        var parts: [2]?grid_solve.Track = .{ null, null };
        var n: usize = 0;
        var j = i.* + 1;
        while (j < t.len and t[j] != .rparen) : (j += 1) switch (t[j]) {
            .whitespace => {},
            .comma => if (n != 1) return null,
            else => {
                if (n == 2) return null;
                parts[n] = c.track(t[j], em) orelse return null;
                n += 1;
            },
        };
        if (j >= t.len or n != 2) return null;
        i.* = j;
        const lo = parts[0].?;
        if (lo.kind == .fr) return null;
        var hi = parts[1].?;
        hi.min = .{ .kind = lo.kind, .v = lo.v };
        return hi;
    }

    fn track(c: Ctx, tk: Token, em: f32) ?grid_solve.Track {
        switch (tk) {
            .ident => |n| {
                for ([_][]const u8{ "auto", "min-content", "max-content" }) |k| if (std.ascii.eqlIgnoreCase(n, k)) return .{ .kind = .auto };
                return null;
            },
            .dimension => |d| if (std.ascii.eqlIgnoreCase(d.unit, "fr")) {
                if (d.value < 0) return null;
                return .{ .kind = .fr, .v = d.value };
            },
            else => {},
        }
        if (percent(tk)) |p| return .{ .kind = .pct, .v = p };
        const n = c.flexLength(tk, em) orelse return null;
        return .{ .kind = .px, .v = @floatFromInt(@max(n, 0)) };
    }

    /// A length, -1 for a keyword of `kw`, or a percent (with the length -1).
    fn sizeOrPercent(c: Ctx, v: []const Token, em: f32, kw: []const []const u8, len: *i32, pc: *f32) void {
        if (onePercent(v)) |p| {
            len.* = -1;
            pc.* = p;
        } else if (c.lengthOr(v, em, kw)) |n| {
            len.* = n;
            pc.* = -1;
        }
    }

    /// The fraction of a token in percent, 0 or more, or null.
    fn percent(tk: Token) ?f32 {
        return @max(signedPercent(tk) orelse return null, 0);
    }

    /// The fraction of a token in percent, or null: for a property that
    /// can be negative.
    fn signedPercent(tk: Token) ?f32 {
        return switch (tk) {
            .percentage => |p| p / 100,
            .dimension => |d| if (std.mem.eql(u8, d.unit, "%")) d.value / 100 else null,
            else => null,
        };
    }

    fn onePercent(v: []const Token) ?f32 {
        const t = trim(v);
        if (t.len != 1) return null;
        return percent(t[0]);
    }

    fn overflowWord(n: []const u8) ?Overflow {
        inline for (@typeInfo(Overflow).@"enum".field_names, 0..) |fd, i| if (std.ascii.eqlIgnoreCase(n, fd)) return @fromBackingInt(@intCast(i));
        return null;
    }

    /// `flex: none | auto | <grow> <shrink>? || <basis>`. One number
    /// alone sets the basis to 0.
    fn applyFlexShorthand(c: Ctx, f: *Flex, v: []const Token, em: f32) void {
        if (ident(v)) |n| {
            if (std.ascii.eqlIgnoreCase(n, "none")) {
                f.grow = 0;
                f.shrink = 0;
            } else if (std.ascii.eqlIgnoreCase(n, "auto") or std.ascii.eqlIgnoreCase(n, "content")) {
                f.grow = 1;
                f.shrink = 1;
            } else return;
            f.basis = -1;
            f.pct.basis = -1;
            return;
        }
        var nums: [2]f32 = .{ 0, 1 };
        var n_nums: usize = 0;
        var basis: ?i32 = null;
        var basis_pct: f32 = -1;
        for (trim(v)) |tk| switch (tk) {
            .whitespace => {},
            .number => |n| {
                // A 0 after two factors is the basis.
                if (n < 0) return;
                if (n_nums == 2) {
                    if (n == 0 and basis == null) basis = 0 else return;
                } else {
                    nums[n_nums] = n;
                    n_nums += 1;
                }
            },
            .ident => |n| {
                if (basis != null or !(std.ascii.eqlIgnoreCase(n, "auto") or std.ascii.eqlIgnoreCase(n, "content"))) return;
                basis = -1;
            },
            else => {
                if (basis != null) return;
                if (percent(tk)) |p| {
                    basis_pct = p;
                    basis = -1;
                } else basis = @max(c.flexLength(tk, em) orelse return, 0);
            },
        };
        if (n_nums == 0 and basis == null) return;
        f.grow = if (n_nums > 0) nums[0] else 1;
        f.shrink = if (n_nums > 1) nums[1] else 1;
        f.basis = basis orelse 0;
        f.pct.basis = basis_pct;
    }

    /// `translate: none`, `X`, or `X Y`, in lengths. A percentage of the
    /// box of the widget is not kept: the declaration is left out.
    fn applyTranslate(c: Ctx, st: *Style, v: []const Token, em: f32) void {
        if (isKeyword(v, "none")) {
            st.translate = .{ 0, 0 };
            return;
        }
        var out: [2]f32 = .{ 0, 0 };
        var n: usize = 0;
        for (v) |t| {
            if (t == .whitespace) continue;
            if (n == 2) return;
            const l = css_value.parseLength(t) orelse return;
            if (l.unit == .percent) return;
            out[n] = c.lengthPx(l, em);
            n += 1;
        }
        if (n == 0) return;
        st.translate = out;
    }

    /// An angle in degrees: deg, rad, grad, turn, or the number 0.
    fn angleOf(t: Token) ?f32 {
        switch (t) {
            .number => |n| return if (n == 0) 0 else null,
            .dimension => |d| {
                const u = d.unit;
                if (std.ascii.eqlIgnoreCase(u, "deg")) return d.value;
                if (std.ascii.eqlIgnoreCase(u, "rad")) return d.value * 180 / std.math.pi;
                if (std.ascii.eqlIgnoreCase(u, "grad")) return d.value * 0.9;
                if (std.ascii.eqlIgnoreCase(u, "turn")) return d.value * 360;
                return null;
            },
            else => return null,
        }
    }

    /// A factor of `scale`: a number, or a percent.
    fn factorOf(t: Token) ?f32 {
        return switch (t) {
            .number => |n| n,
            .percentage => |p| p / 100,
            else => null,
        };
    }

    /// `scale: none`, `S`, or `SX SY`.
    fn applyScale(st: *Style, v: []const Token) void {
        if (isKeyword(v, "none")) {
            st.scale = .{ 1, 1 };
            return;
        }
        var out: [2]f32 = undefined;
        var n: usize = 0;
        for (v) |t| {
            if (t == .whitespace) continue;
            if (n == 2) return;
            out[n] = factorOf(t) orelse return;
            n += 1;
        }
        if (n == 0) return;
        st.scale = .{ out[0], if (n == 2) out[1] else out[0] };
    }

    /// `transform: none` or a list of the functions translate, translateX,
    /// translateY, scale, scaleX, scaleY, rotate, skew, skewX, skewY, and
    /// matrix. A function that ztk does not know, or a percentage in
    /// translate, leaves the declaration out.
    fn applyTransform(c: Ctx, st: *Style, v: []const Token, em: f32) void {
        if (isKeyword(v, "none")) {
            st.transform = .{};
            return;
        }
        var t: Transform = .{};
        var i: usize = 0;
        while (i < v.len) {
            if (v[i] == .whitespace) {
                i += 1;
                continue;
            }
            if (v[i] != .function or t.n == t.ops.len) return;
            const name = v[i].function;
            i += 1;
            var args: [6]Token = undefined;
            var na: usize = 0;
            while (i < v.len and v[i] != .rparen) : (i += 1) {
                if (v[i] == .whitespace or v[i] == .comma) continue;
                if (na == args.len) return;
                args[na] = v[i];
                na += 1;
            }
            if (i == v.len) return;
            i += 1;
            t.ops[t.n] = c.transformOp(name, args[0..na], em) orelse return;
            t.n += 1;
        }
        st.transform = t;
    }

    fn transformOp(c: Ctx, name: []const u8, a: []const Token, em: f32) ?TransformOp {
        const eq = std.ascii.eqlIgnoreCase;
        const len = struct {
            fn of(cx: Ctx, t: Token, e: f32) ?f32 {
                if (t == .number and t.number == 0) return 0;
                const l = css_value.parseLength(t) orelse return null;
                if (l.unit == .percent) return null;
                return cx.lengthPx(l, e);
            }
        }.of;
        var op: TransformOp = .{};
        if (eq(name, "translate") or eq(name, "translateX") or eq(name, "translateY")) {
            if (a.len < 1 or a.len > 2 or (!eq(name, "translate") and a.len != 1)) return null;
            const x = len(c, a[0], em) orelse return null;
            const y = if (a.len == 2) len(c, a[1], em) orelse return null else 0;
            op = .{ .kind = .translate, .a = .{ 0, 0, 0, 0, 0, 0 } };
            if (eq(name, "translateY")) op.a[1] = x else op.a = .{ x, y, 0, 0, 0, 0 };
        } else if (eq(name, "scale") or eq(name, "scaleX") or eq(name, "scaleY")) {
            if (a.len < 1 or a.len > 2 or (!eq(name, "scale") and a.len != 1)) return null;
            const x = factorOf(a[0]) orelse return null;
            const y = if (a.len == 2) factorOf(a[1]) orelse return null else x;
            op = .{ .kind = .scale, .a = .{ x, y, 0, 0, 0, 0 } };
            if (eq(name, "scaleX")) op.a[1] = 1;
            if (eq(name, "scaleY")) op.a = .{ 1, x, 0, 0, 0, 0 };
        } else if (eq(name, "rotate")) {
            if (a.len != 1) return null;
            op = .{ .kind = .rotate, .a = .{ angleOf(a[0]) orelse return null, 0, 0, 0, 0, 0 } };
        } else if (eq(name, "skew") or eq(name, "skewX") or eq(name, "skewY")) {
            if (a.len < 1 or a.len > 2 or (!eq(name, "skew") and a.len != 1)) return null;
            const x = angleOf(a[0]) orelse return null;
            const y = if (a.len == 2) angleOf(a[1]) orelse return null else 0;
            op = .{ .kind = .skew, .a = .{ x, y, 0, 0, 0, 0 } };
            if (eq(name, "skewY")) op.a = .{ 0, x, 0, 0, 0, 0 };
        } else if (eq(name, "matrix")) {
            if (a.len != 6) return null;
            op.kind = .matrix;
            for (a, 0..) |t, j| op.a[j] = switch (t) {
                .number => |n| n,
                else => return null,
            };
        } else return null;
        return op;
    }

    /// `transform-origin: X ?Y?` with the keywords left, center, right,
    /// top, and bottom, lengths, and percents. One value: Y is center.
    fn applyOrigin(c: Ctx, st: *Style, v: []const Token, em: f32) void {
        var vals: [2]Token = undefined;
        var n: usize = 0;
        for (v) |t| {
            if (t == .whitespace) continue;
            if (n == 2) return;
            vals[n] = t;
            n += 1;
        }
        if (n == 0) return;
        var o: [2]OriginLen = .{ .{}, .{} };
        // A keyword of the other axis first (top left) swaps the two.
        var xs = vals[0];
        var ys: ?Token = if (n == 2) vals[1] else null;
        if (xs == .ident and (std.ascii.eqlIgnoreCase(xs.ident, "top") or std.ascii.eqlIgnoreCase(xs.ident, "bottom"))) {
            if (ys) |y| {
                const tmp = xs;
                xs = y;
                ys = tmp;
            } else {
                o[1] = c.originOf(xs, em, false) orelse return;
                st.transform_origin = o;
                return;
            }
        }
        o[0] = c.originOf(xs, em, true) orelse return;
        if (ys) |y| o[1] = c.originOf(y, em, false) orelse return;
        st.transform_origin = o;
    }

    fn originOf(c: Ctx, t: Token, em: f32, x: bool) ?OriginLen {
        if (t == .ident) {
            const n = t.ident;
            const eq = std.ascii.eqlIgnoreCase;
            if (eq(n, "center")) return .{ .v = 50, .pct = true };
            if (x and eq(n, "left")) return .{ .v = 0, .pct = true };
            if (x and eq(n, "right")) return .{ .v = 100, .pct = true };
            if (!x and eq(n, "top")) return .{ .v = 0, .pct = true };
            if (!x and eq(n, "bottom")) return .{ .v = 100, .pct = true };
            return null;
        }
        if (t == .percentage) return .{ .v = t.percentage, .pct = true };
        if (t == .number and t.number == 0) return .{ .v = 0, .pct = false };
        const l = css_value.parseLength(t) orelse return null;
        return .{ .v = c.lengthPx(l, em), .pct = false };
    }

    fn single(c: Ctx, v: []const Token) ?css_value.Length {
        _ = c;
        const t = trim(v);
        if (t.len != 1) return null;
        return css_value.parseLength(t[0]);
    }

    fn px(c: Ctx, l: css_value.Length, em: f32) i32 {
        return num.pxRound(@max(c.lengthPx(l, em), 0));
    }

    fn applyRadius(c: Ctx, st: *Style, v: []const Token) void {
        const sides = css_value.parseSides(v) orelse return;
        for (sides, 0..) |l, i| {
            st.radius[i] = if (l.unit == .percent) -l.value else @max(c.lengthPx(l, st.font.size), 0);
        }
    }

    fn applyBackground(c: Ctx, st: *Style, v: []const Token) void {
        if (c.color(st, v)) |x| {
            st.background = x;
            st.background2 = null;
            st.grad_n = 0;
            return;
        }
        if (v.len == 0 or v[0] != .function or !std.ascii.eqlIgnoreCase(v[0].function, "linear-gradient")) return;
        if (v[v.len - 1] != .rparen) return;
        const parts = c.splitCommas(v[1 .. v.len - 1]);
        if (parts.len < 2) return;
        var angle: f32 = 180;
        var first_color: usize = 0;
        const head = trim(parts[0]);
        if (head.len == 1 and head[0] == .dimension and std.ascii.eqlIgnoreCase(head[0].dimension.unit, "deg")) {
            angle = head[0].dimension.value;
            first_color = 1;
        } else if (head.len >= 2 and head[0] == .ident and std.ascii.eqlIgnoreCase(head[0].ident, "to")) {
            var k: usize = 1;
            while (k < head.len and head[k] == .whitespace) k += 1;
            if (k < head.len and head[k] == .ident) {
                const side = head[k].ident;
                if (std.ascii.eqlIgnoreCase(side, "top")) angle = 0 else if (std.ascii.eqlIgnoreCase(side, "right")) angle = 90 else if (std.ascii.eqlIgnoreCase(side, "bottom")) angle = 180 else if (std.ascii.eqlIgnoreCase(side, "left")) angle = 270 else return;
            }
            first_color = 1;
        }
        if (parts.len < first_color + 2) return;
        // Each stop: a color and at most two positions in percent. A
        // stop with two positions is two stops of the same color. A
        // position in another unit counts as no position.
        var stops: [max_grad_stops]GradStop = undefined;
        var given: [max_grad_stops]bool = undefined;
        var n: usize = 0;
        var any_pos = false;
        for (parts[first_color..]) |part| {
            const col = c.color(st, stopColor(part)) orelse return;
            const pos = stopPositions(part);
            const k: usize = if (pos[1] != null) 2 else 1;
            for (0..k) |j| {
                if (n == max_grad_stops - 2) return;
                stops[n] = .{ .offset = (pos[j] orelse 0) / 100, .color = col };
                given[n] = pos[j] != null;
                if (given[n]) any_pos = true;
                n += 1;
            }
        }
        st.background = stops[0].color;
        st.background2 = stops[n - 1].color;
        st.gradient_angle_deg = angle;
        st.grad_n = 0;
        if (n == 2 and !any_pos) return;
        // The CSS rules: the first stop with no position is at 0, the
        // last at 1, a stop before a larger one takes the larger
        // offset, and a run of stops with no position shares the space
        // between its neighbors in equal steps.
        if (!given[0]) stops[0].offset = 0;
        if (!given[n - 1]) stops[n - 1].offset = 1;
        given[0] = true;
        given[n - 1] = true;
        var hi: f32 = stops[0].offset;
        for (stops[0..n], given[0..n]) |*s, g| {
            if (g) {
                s.offset = @max(s.offset, hi);
                hi = s.offset;
            }
        }
        var i: usize = 1;
        while (i < n) : (i += 1) {
            if (given[i]) continue;
            var j = i;
            while (!given[j]) j += 1;
            const a = stops[i - 1].offset;
            const step = (stops[j].offset - a) / @as(f32, @floatFromInt(j - i + 1));
            for (i..j) |m| stops[m].offset = a + step * @as(f32, @floatFromInt(m - i + 1));
            i = j;
        }
        // Clamp to the gradient line, and add the end colors.
        var out: [max_grad_stops]GradStop = undefined;
        var m: usize = 0;
        if (stops[0].offset > 0) {
            out[0] = .{ .offset = 0, .color = stops[0].color };
            m = 1;
        }
        for (stops[0..n]) |s| {
            out[m] = .{ .offset = std.math.clamp(s.offset, 0, 1), .color = s.color };
            m += 1;
        }
        if (stops[n - 1].offset < 1) {
            out[m] = .{ .offset = 1, .color = stops[n - 1].color };
            m += 1;
        }
        @memcpy(st.grad_stops[0..m], out[0..m]);
        st.grad_n = @intCast(m);
    }

    /// The positions of a stop of a gradient in percent: at most two
    /// at its end. A position that is not a percentage or a 0 is null.
    fn stopPositions(part: []const Token) [2]?f32 {
        var t = trim(part);
        var got: [2]?f32 = .{ null, null };
        var n: usize = 0;
        while (n < 2 and t.len > 1) : (n += 1) {
            const last = t[t.len - 1];
            const v: ?f32 = switch (last) {
                .percentage => |p| p,
                .number => |x| if (x == 0) 0 else break,
                .dimension => null,
                else => break,
            };
            got[1] = got[0];
            got[0] = v;
            t = trim(t[0 .. t.len - 1]);
        }
        // One position: it is the first.
        if (n == 1) return .{ got[0], null };
        return got;
    }

    /// The color of a stop of a gradient: the tokens before its
    /// positions, at most two lengths or percentages at its end.
    fn stopColor(part: []const Token) []const Token {
        var t = trim(part);
        var n: usize = 0;
        while (n < 2 and t.len > 1) : (n += 1) {
            const last = t[t.len - 1];
            const pos = last == .percentage or last == .dimension or (last == .number and last.number == 0);
            if (!pos) break;
            t = trim(t[0 .. t.len - 1]);
        }
        return t;
    }

    fn applyBorder(c: Ctx, st: *Style, v: []const Token) void {
        var width: ?f32 = null;
        var col: ?geom.Color = null;
        var none = false;
        var i: usize = 0;
        while (i < v.len) {
            const t = v[i];
            switch (t) {
                .whitespace => i += 1,
                .dimension, .number => {
                    const l = css_value.parseLength(t) orelse return;
                    width = @max(c.lengthPx(l, st.font.size), 0);
                    i += 1;
                },
                .ident => |n| {
                    if (reliefOf(n)) |r| {
                        st.relief = r;
                        i += 1;
                    } else if (std.ascii.eqlIgnoreCase(n, "none")) {
                        none = true;
                        i += 1;
                    } else {
                        col = c.color(st, v[i .. i + 1]) orelse return;
                        i += 1;
                    }
                },
                .hash => {
                    col = css_value.parseColor(v[i .. i + 1]) orelse return;
                    i += 1;
                },
                .function => {
                    var j = i;
                    while (j < v.len and v[j] != .rparen) j += 1;
                    if (j >= v.len) return;
                    col = css_value.parseColor(v[i .. j + 1]) orelse return;
                    i = j + 1;
                },
                else => return,
            }
        }
        if (none) {
            st.border_width = .{ 0, 0, 0, 0 };
            return;
        }
        const w = width orelse 3;
        st.border_width = .{ w, w, w, w };
        if (col) |x| st.border_color = x else st.border_color = st.color;
    }

    fn applyOutline(c: Ctx, st: *Style, v: []const Token) void {
        var tmp: Style = st.*;
        c.applyBorder(&tmp, v);
        st.outline_width = tmp.border_width[0];
        st.outline_color = tmp.border_color;
    }

    fn applyShadow(c: Ctx, st: *Style, v: []const Token) void {
        if (isKeyword(v, "none")) {
            st.shadow = null;
            return;
        }
        var lens: [4]f32 = .{ 0, 0, 0, 0 };
        var n: usize = 0;
        var col: ?geom.Color = null;
        var inset = false;
        var i: usize = 0;
        while (i < v.len) {
            const t = v[i];
            switch (t) {
                .whitespace => i += 1,
                .ident => |name| if (std.ascii.eqlIgnoreCase(name, "inset")) {
                    inset = true;
                    i += 1;
                } else {
                    col = c.color(st, v[i .. i + 1]) orelse return;
                    i += 1;
                },
                .dimension, .number => {
                    if (n == 4) return;
                    const l = css_value.parseLength(t) orelse return;
                    lens[n] = c.lengthPx(l, st.font.size);
                    n += 1;
                    i += 1;
                },
                .function => {
                    var j = i;
                    while (j < v.len and v[j] != .rparen) j += 1;
                    if (j >= v.len) return;
                    col = css_value.parseColor(v[i .. j + 1]) orelse return;
                    i = j + 1;
                },
                else => {
                    col = c.color(st, v[i .. i + 1]) orelse return;
                    i += 1;
                },
            }
        }
        if (n < 2) return;
        st.shadow = .{ .dx = lens[0], .dy = lens[1], .blur = lens[2], .spread = lens[3], .color = col orelse st.color, .inset = inset };
    }

    /// A time in ms from a token: `ms` or `s`.
    fn timeMs(tk: Token) ?u32 {
        if (tk != .dimension) return null;
        const d = tk.dimension;
        if (std.ascii.eqlIgnoreCase(d.unit, "ms")) return @intFromFloat(num.clampF(d.value, 0, 600000));
        if (std.ascii.eqlIgnoreCase(d.unit, "s")) return @intFromFloat(num.clampF(d.value * 1000, 0, 600000));
        return null;
    }

    /// The numbers inside a function, separated by commas or white space.
    fn funcNumbers(v: []const Token, start: usize, out: []f32) struct { n: usize, end: usize } {
        var n: usize = 0;
        var i = start;
        while (i < v.len and v[i] != .rparen) : (i += 1) {
            if (v[i] == .number and n < out.len) {
                out[n] = v[i].number;
                n += 1;
            }
        }
        return .{ .n = n, .end = i };
    }

    /// A timing function at `v[i]`, or null. `i` moves past it.
    fn timingAt(v: []const Token, i: *usize) ?easing.Timing {
        const tk = v[i.*];
        switch (tk) {
            .ident => |n| {
                const named = [_]struct { []const u8, easing.Timing }{
                    .{ "linear", .linear },                                       .{ "ease", easing.Timing.ease },
                    .{ "ease-in", easing.Timing.ease_in },                        .{ "ease-out", easing.Timing.ease_out },
                    .{ "ease-in-out", easing.Timing.ease_in_out },                .{ "step-start", .{ .steps = .{ .n = 1, .pos = .jump_start } } },
                    .{ "step-end", .{ .steps = .{ .n = 1, .pos = .jump_end } } },
                };
                for (named) |e| if (std.ascii.eqlIgnoreCase(n, e[0])) return e[1];
                return null;
            },
            .function => |f| {
                var nums: [4]f32 = undefined;
                const r = funcNumbers(v, i.* + 1, &nums);
                if (std.ascii.eqlIgnoreCase(f, "cubic-bezier")) {
                    if (r.n != 4) return null;
                    i.* = r.end;
                    return .{ .cubic = .{ num.clampF(nums[0], 0, 1), nums[1], num.clampF(nums[2], 0, 1), nums[3] } };
                }
                if (std.ascii.eqlIgnoreCase(f, "spring")) {
                    i.* = r.end;
                    var p = [3]f32{ 100, 10, 1 };
                    for (0..@min(r.n, 3)) |k| p[k] = num.clampF(nums[k], 0.01, 100000);
                    return .{ .spring = p };
                }
                if (std.ascii.eqlIgnoreCase(f, "steps")) {
                    if (r.n < 1) return null;
                    var pos: easing.StepPos = .jump_end;
                    var k = i.* + 1;
                    while (k < r.end) : (k += 1) if (v[k] == .ident) {
                        const w = v[k].ident;
                        if (std.ascii.eqlIgnoreCase(w, "jump-start") or std.ascii.eqlIgnoreCase(w, "start")) pos = .jump_start;
                        if (std.ascii.eqlIgnoreCase(w, "jump-none")) pos = .jump_none;
                        if (std.ascii.eqlIgnoreCase(w, "jump-both")) pos = .jump_both;
                    };
                    i.* = r.end;
                    return .{ .steps = .{ .n = @intFromFloat(num.clampF(nums[0], 1, 1000)), .pos = pos } };
                }
                return null;
            },
            else => return null,
        }
    }

    /// The properties that a name in `transition` selects, as a bit mask.
    fn propMask(name: []const u8) ?u16 {
        const one = struct {
            fn b(p: AnimProp) u16 {
                return @as(u16, 1) << @backingInt(p);
            }
        }.b;
        const table = [_]struct { []const u8, u16 }{
            .{ "all", 0xffff },
            .{ "color", one(.color) },
            .{ "background-color", one(.background) },
            .{ "background", one(.background) },
            .{ "border-color", one(.border_color) },
            .{ "border", one(.border_color) },
            .{ "outline-color", one(.outline_color) },
            .{ "outline", one(.outline_color) | one(.outline) },
            .{ "outline-offset", one(.outline) },
            .{ "caret-color", one(.caret_color) },
            .{ "opacity", one(.opacity) },
            .{ "translate", one(.translate) },
            .{ "scale", one(.scale) },
            .{ "rotate", one(.rotate) },
            .{ "transform", one(.transform) },
            .{ "border-radius", one(.radius) },
            .{ "box-shadow", one(.shadow) },
            .{ "padding", one(.padding) },
            .{ "min-width", one(.min_size) },
            .{ "min-height", one(.min_size) },
            .{ "none", 0 },
        };
        for (table) |e| if (std.ascii.eqlIgnoreCase(name, e[0])) return e[1];
        return null;
    }

    fn applyTransition(c: Ctx, st: *Style, v: []const Token) void {
        var t: Transition = .{};
        for (c.splitCommas(v)) |part_raw| {
            const part = trim(part_raw);
            var spec: TransSpec = .{};
            var mask: u16 = 0xffff;
            var times: u8 = 0;
            var i: usize = 0;
            while (i < part.len) : (i += 1) {
                const tk = part[i];
                if (tk == .whitespace) continue;
                if (timeMs(tk)) |ms| {
                    if (times == 0) spec.duration_ms = ms else spec.delay_ms = ms;
                    times += 1;
                    continue;
                }
                if (timingAt(part, &i)) |tm| {
                    spec.timing = tm;
                    continue;
                }
                if (tk == .ident) if (propMask(tk.ident)) |m| {
                    mask = m;
                };
            }
            for (&t.props, 0..) |*slot, k| if (mask & (@as(u16, 1) << @intCast(k)) != 0) {
                slot.* = spec;
            };
        }
        st.transition = t;
    }

    fn applyAnimation(c: Ctx, st: *Style, v: []const Token) void {
        var an: AnimationSpec = .{};
        var times: u8 = 0;
        var i: usize = 0;
        while (i < v.len) : (i += 1) {
            const tk = v[i];
            if (tk == .whitespace) continue;
            if (timeMs(tk)) |ms| {
                if (times == 0) an.spec.duration_ms = ms else an.spec.delay_ms = ms;
                times += 1;
                continue;
            }
            if (tk == .number) {
                an.count = num.clampF(tk.number, 0.001, 1000000);
                continue;
            }
            if (timingAt(v, &i)) |tm| {
                an.spec.timing = tm;
                continue;
            }
            if (tk == .ident) {
                const n = tk.ident;
                if (std.ascii.eqlIgnoreCase(n, "infinite")) {
                    an.count = 0;
                } else if (std.meta.stringToEnum(Direction, n)) |d| {
                    an.direction = d;
                } else if (std.ascii.eqlIgnoreCase(n, "alternate-reverse")) {
                    an.direction = .alternate_reverse;
                } else if (std.meta.stringToEnum(Fill, n)) |f| {
                    if (f != .none) an.fill = f else an.name = "";
                } else if (std.ascii.eqlIgnoreCase(n, "running") or std.ascii.eqlIgnoreCase(n, "paused")) {} else {
                    an.name = c.s.intern(n);
                }
            }
        }
        st.animation = an;
    }

    /// Applies declarations to a style, for a keyframe.
    fn applyAll(c: Ctx, st: *Style, decls: []const css_parse.Decl) void {
        for (decls) |d| {
            if (d.prop == .custom or d.prop == .transition or d.prop == .animation) continue;
            c.apply(st, d);
        }
    }
};

/// The kind of value of `d` that has an effect only on an item of a flex
/// or a grid container (docs/flex.md), or null: a length in percent, or
/// a property of an item.
fn noEffectWhat(d: css_parse.Decl) ?[]const u8 {
    switch (d.prop) {
        .flex, .flex_grow, .flex_shrink, .flex_basis, .order, .align_self, .justify_self, .grid_column, .grid_row, .grid_column_start, .grid_column_end, .grid_row_start, .grid_row_end, .grid_area, .aspect_ratio => return "the value",
        .width, .height, .min_width, .min_height, .max_width, .max_height, .margin, .margin_top, .margin_right, .margin_bottom, .margin_left => {
            for (d.value) |tk| if (tk == .percentage) return "a percent";
            return null;
        },
        else => return null,
    }
}

// ---- the commands ----

/// Reads the font files of the `@font-face` rules of the sheet `id`: each
/// url is a file of the folder of the app, beside the sheet (`dir`). The
/// first url of a rule that loads gives its faces; a rule with none gets
/// a diagnostic.
fn loadFontFaces(app: *@import("app.zig").App, id: u32, dir: []const u8) ztcl.Error!void {
    const faces = app.styles.fontFaces(id);
    if (faces.len == 0) return;
    const a = app.it.alloc();
    for (faces) |ff| {
        var why: []const u8 = "";
        const loaded = for (ff.srcs) |src| {
            if (std.mem.startsWith(u8, src, "ztk:")) {
                if (try loadBuiltinFont(app, ff, src)) break true;
                why = try std.fmt.allocPrint(a, "no font file \"{s}\" in ztk", .{src});
                continue;
            }
            const root = app.style_root orelse {
                why = "font files are not allowed";
                break false;
            };
            if (src.len == 0 or src[0] == '/' or std.mem.indexOf(u8, src, "..") != null or std.mem.indexOf(u8, src, "://") != null) {
                why = try std.fmt.allocPrint(a, "url \"{s}\" is outside the app folder", .{src});
                continue;
            }
            const path = if (dir.len == 0) try std.fmt.allocPrint(a, "{s}/{s}", .{ root, src }) else try std.fmt.allocPrint(a, "{s}/{s}/{s}", .{ root, dir, src });
            const data = app.readAppFile(path, app.gpa, @import("text/font.zig").Fonts.max_file_bytes) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                why = try std.fmt.allocPrint(a, "cannot read \"{s}\": {s}", .{ src, @errorName(e) });
                continue;
            };
            _ = app.fonts.addFile(data, ff.family, ff.weight, ff.italic) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                why = try std.fmt.allocPrint(a, "\"{s}\" is not a font file that ztk reads", .{src});
                continue;
            };
            if (ff.pixel) app.fonts.markPixel(ff.family);
            break true;
        } else false;
        if (!loaded) app.styles.addDiagnostic(id, ff.line, try std.fmt.allocPrint(a, "@font-face {s}: {s}", .{ ff.family, why })) catch return error.OutOfMemory;
    }
    app.styles.generation +%= 1;
    app.requestFrame();
}

/// Reads the font file of a url `ztk:NAME` of the rule `ff`: a font file
/// that ships with ztk for the themes (`themes.fonts`). False when ztk
/// has no such file.
fn loadBuiltinFont(app: *@import("app.zig").App, ff: css_parse.FontFace, src: []const u8) error{OutOfMemory}!bool {
    const bytes = themes.font(src) orelse return false;
    const data = try app.gpa.dupe(u8, bytes);
    _ = app.fonts.addFile(data, ff.family, ff.weight, ff.italic) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return false;
    };
    if (ff.pixel) app.fonts.markPixel(ff.family);
    return true;
}

/// Reads the font files of the `@font-face` rules of the theme sheet
/// `id`, each a url `ztk:NAME`. A family that the fonts have already
/// stays as it is, so a second use of a theme reads no file again.
pub fn loadBuiltinFonts(app: *@import("app.zig").App, id: u32) error{OutOfMemory}!void {
    const faces = app.styles.fontFaces(id);
    if (faces.len == 0) return;
    for (faces) |ff| {
        const have = for (app.fonts.app_faces.items) |af| {
            if (std.ascii.eqlIgnoreCase(af.family, ff.family)) break true;
        } else false;
        if (have) continue;
        for (ff.srcs) |src| {
            if (try loadBuiltinFont(app, ff, src)) break;
        }
    }
    app.styles.generation +%= 1;
}

/// The name of a style sheet relative to the style folder `root`, for
/// `ztk::style load` (ztk#1023). A script often gives the path of the
/// file from `[file dirname [info script]]`: a path under `root`, or
/// under `//zipfs:/app/`, the files of a bundled app, also on the web.
/// Another name is the same name.
pub fn loadName(root: []const u8, name: []const u8) []const u8 {
    if (name.len > root.len and std.mem.startsWith(u8, name, root) and name[root.len] == '/') return name[root.len + 1 ..];
    const app_dir = "//zipfs:/app/";
    if (std.mem.startsWith(u8, name, app_dir)) return name[app_dir.len..];
    return name;
}

// The typed functions of `ztk::style` and `ztk::class`: the calls of the
// model (src/api/calls.zig) run them with no words of Tcl (ztk#2250), and
// the commands below parse their words and call them. A text result is in
// the arena of the interpreter, valid until the next call.

const App = @import("app.zig").App;

/// Draws each window again after a change of the sheets, with no other
/// event. The caller reads the generation before the change.
fn redrawAfter(app: *App, gen0: u32) void {
    if (app.styles.generation != gen0) app.requestFrame();
}

/// The id of the text `style1`.
fn sheetId(app: *App, text: []const u8) ztcl.Error!u32 {
    const id = if (std.mem.startsWith(u8, text, "style")) std.fmt.parseInt(u32, text[5..], 10) catch 0 else 0;
    if (id == 0) return app.it.fail("bad style id \"{s}\"", .{text});
    return id;
}

/// The text of the list of `items`.
fn listText(app: *App, items: []const ztcl.Value) ztcl.Error![]const u8 {
    return app.it.str(try ztcl.value.newList(app.it.alloc(), items));
}

/// `ztk::style add CSS`: adds a stylesheet and gives its id, such as style1.
pub fn styleAdd(app: *App, css: []const u8) ztcl.Error![]const u8 {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    const id = app.styles.add(.app, "script", css) catch return error.OutOfMemory;
    try loadFontFaces(app, id, "");
    return std.fmt.allocPrint(app.it.alloc(), "style{d}", .{id});
}

/// `ztk::style load FILE`: adds the stylesheet of a file of the style
/// folder and gives its id.
pub fn styleLoad(app: *App, given: []const u8) ztcl.Error![]const u8 {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    const it = app.it;
    const a = it.alloc();
    const root = app.style_root orelse return it.fail("ztk::style load is not allowed", .{});
    var name = loadName(root, given);
    // A full path on the disk of a file of the folder, with the folder
    // spelled in another way.
    // On Windows a full path starts with a drive, as `C:/app/a.css`.
    // A path of a network share (`//host/share`, `\\host\share`) is
    // outside, with no look at the network.
    const share = name.len >= 2 and std.fs.path.isSep(name[0]) and std.fs.path.isSep(name[1]) and !ztcl.vfs.isOurs(name);
    if (share) return it.fail("file \"{s}\" is outside the style folder", .{given});
    if (std.fs.path.isAbsolute(name) and !ztcl.vfs.isOurs(name) and std.mem.indexOf(u8, name, "..") == null) {
        if (app.styleRel(name, a) catch null) |rel| name = rel;
    }
    if (name.len == 0 or std.fs.path.isAbsolute(name) or std.mem.indexOf(u8, name, "..") != null) {
        return it.fail("file \"{s}\" is outside the style folder", .{given});
    }
    const path = try std.fmt.allocPrint(a, "{s}/{s}", .{ root, name });
    const text = app.readFile(path, a) catch |e| {
        if (e == error.OutsideStyleFolder) return it.fail("file \"{s}\" is outside the style folder", .{given});
        return it.fail("cannot read \"{s}\": {s}", .{ given, @errorName(e) });
    };
    const id = app.styles.add(.app, name, text) catch return error.OutOfMemory;
    try loadFontFaces(app, id, std.fs.path.dirname(name) orelse "");
    return std.fmt.allocPrint(a, "style{d}", .{id});
}

/// `ztk::style remove ID`.
pub fn styleRemove(app: *App, id: []const u8) ztcl.Error!void {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    app.styles.remove(try sheetId(app, id));
}

/// The list of the {LINE MESSAGE} pairs of `ztk::style diagnostics ID`.
fn diagnosticsList(app: *App, id: []const u8) ztcl.Error!ztcl.Value {
    const a = app.it.alloc();
    const diags = app.styles.diagnostics(try sheetId(app, id));
    const items = try a.alloc(ztcl.Value, diags.len);
    for (diags, items) |dg, *slot| {
        slot.* = try ztcl.value.newList(a, &.{ .{ .int = dg.line }, .{ .str = try a.dupe(u8, dg.message) } });
    }
    return ztcl.value.wrapList(a, items);
}

/// `ztk::style diagnostics ID`, as text.
pub fn styleDiagnostics(app: *App, id: []const u8) ztcl.Error![]const u8 {
    return app.it.str(try diagnosticsList(app, id));
}

/// `ztk::style theme`: the look.
pub fn styleGetTheme(app: *App) ztcl.Error![]const u8 {
    return if (app.tk_look) |t| @tagName(t) else if (app.skin) |k| themes.list[k].name else "modern";
}

/// `ztk::style theme NAME`. `modern` selects the `ttk` theme `default`;
/// `classic` and each theme of `themes.list` select the `ttk` theme of the
/// same name.
pub fn styleSetTheme(app: *App, name: []const u8) ztcl.Error!void {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    if (!themes.valid(name)) return app.it.fail("bad theme \"{s}\": must be {s}", .{ name, themes.choices });
    _ = try @import("ttk/style.zig").useTheme(app, name);
}

/// The list of `ztk::style themes`: the name of each theme, Ember first.
fn themesList(app: *App) ztcl.Error!ztcl.Value {
    const a = app.it.alloc();
    var items: std.ArrayListUnmanaged(ztcl.Value) = .empty;
    var words = std.mem.splitScalar(u8, themes.names, ' ');
    while (words.next()) |w| try items.append(a, .{ .str = w });
    return ztcl.value.wrapList(a, items.items);
}

/// `ztk::style themes`, as text.
pub fn styleThemes(app: *App) ztcl.Error![]const u8 {
    return app.it.str(try themesList(app));
}

/// `ztk::style cursors`: web or tk.
pub fn styleGetCursors(app: *App) ztcl.Error![]const u8 {
    return if (app.web_cursor_sheet != 0) "web" else "tk";
}

/// `ztk::style cursors web|tk`. `web` adds the hand over a control that
/// acts on a click, as on a web page.
pub fn styleSetCursors(app: *App, name: []const u8) ztcl.Error!void {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    const on = if (std.mem.eql(u8, name, "web")) true else if (std.mem.eql(u8, name, "tk")) false else return app.it.fail("bad cursors \"{s}\": must be tk or web", .{name});
    try app.setWebCursors(on);
}

/// `ztk::style scheme`: light or dark.
pub fn styleGetScheme(app: *App) ztcl.Error![]const u8 {
    return if (app.env.dark) "dark" else "light";
}

/// `ztk::style scheme light|dark|system`: `light` or `dark` sets the
/// scheme and keeps it at a change of the system; `system` follows the
/// system again.
pub fn styleSetScheme(app: *App, name: []const u8) ztcl.Error!void {
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    if (std.mem.eql(u8, name, "system")) {
        app.scheme_set = false;
        app.followSystem();
        return;
    }
    const dark = if (std.mem.eql(u8, name, "dark")) true else if (std.mem.eql(u8, name, "light")) false else return app.it.fail("bad scheme \"{s}\": must be dark, light, or system", .{name});
    app.scheme_set = true;
    app.setScheme(dark);
}

/// `ztk::style scheme PATH`: the scheme that the window of `w` shows.
pub fn styleGetWindowScheme(w: *Widget) ztcl.Error![]const u8 {
    return if (w.dark()) "dark" else "light";
}

/// `ztk::style scheme PATH light|dark|inherit`: the scheme of the window
/// `w` and of the windows below it, over the scheme of the app.
pub fn styleSetWindowScheme(w: *Widget, name: []const u8) ztcl.Error!void {
    const app = w.app;
    const own: ?bool = if (std.mem.eql(u8, name, "dark")) true else if (std.mem.eql(u8, name, "light")) false else if (std.mem.eql(u8, name, "inherit")) null else return app.it.fail("bad scheme \"{s}\": must be dark, inherit, or light", .{name});
    if (!w.isToplevel()) return app.it.fail("window \"{s}\" isn't a top-level window", .{w.path});
    const gen0 = app.styles.generation;
    defer redrawAfter(app, gen0);
    app.setWindowScheme(w, own);
}

/// The dict of `ztk::style system`: the settings of the system that the
/// styles follow, with the values of the media features of CSS.
fn systemList(app: *App) ztcl.Error!ztcl.Value {
    const a = app.it.alloc();
    var scale_buf: [32]u8 = undefined;
    const scale = std.fmt.bufPrint(&scale_buf, "{d}", .{app.env.font_scale}) catch "1";
    const pairs = [_][]const u8{
        "scheme",       if (app.env.dark) "dark" else "light",
        "contrast",     if (app.env.more_contrast) "more" else "no-preference",
        "transparency", if (app.env.less_transparency) "reduce" else "no-preference",
        "motion",       if (app.env.less_motion) "reduce" else "no-preference",
        "text-scale",   scale,
    };
    var out: [pairs.len]ztcl.Value = undefined;
    for (pairs, 0..) |p, i| out[i] = .{ .str = try a.dupe(u8, p) };
    return ztcl.value.newList(a, &out);
}

/// `ztk::style system`, as text.
pub fn styleSystem(app: *App) ztcl.Error![]const u8 {
    return app.it.str(try systemList(app));
}

fn stringResult(it: *ztcl.Interp, text: []const u8) ztcl.Error!ztcl.Value {
    return .{ .str = try it.alloc().dupe(u8, text) };
}

/// `ztk::style add|load|remove|diagnostics|get|scheme|theme`
pub fn cmdStyle(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("ztk::style option ?arg ...?");
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "add")) {
        if (argv.len != 3) return it.wrongArgs("ztk::style add cssText");
        return stringResult(it, try styleAdd(app, try it.str(argv[2])));
    }
    if (std.mem.eql(u8, sub, "load")) {
        if (argv.len != 3) return it.wrongArgs("ztk::style load fileName");
        return stringResult(it, try styleLoad(app, try it.str(argv[2])));
    }
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len != 4) return it.wrongArgs("ztk::style get pathName property");
        const path = try it.str(argv[2]);
        const w = app.lookup(path) orelse return options.badWindow(it, path);
        return stringResult(it, try @import("styleget.zig").styleGet(w, try it.str(argv[3])));
    }
    if (std.mem.eql(u8, sub, "remove") or std.mem.eql(u8, sub, "diagnostics")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::style {s} id\"", .{sub});
        const id = try it.str(argv[2]);
        if (std.mem.eql(u8, sub, "diagnostics")) return diagnosticsList(app, id);
        try styleRemove(app, id);
        return ztcl.Value.empty;
    }
    if (std.mem.eql(u8, sub, "theme")) {
        if (argv.len > 3) return it.wrongArgs("ztk::style theme ?name?");
        if (argv.len == 2) return stringResult(it, try styleGetTheme(app));
        try styleSetTheme(app, try it.str(argv[2]));
        return ztcl.Value.empty;
    }
    if (std.mem.eql(u8, sub, "themes")) {
        if (argv.len != 2) return it.wrongArgs("ztk::style themes");
        return themesList(app);
    }
    if (std.mem.eql(u8, sub, "cursors")) {
        if (argv.len > 3) return it.wrongArgs("ztk::style cursors ?web|tk?");
        if (argv.len == 2) return stringResult(it, try styleGetCursors(app));
        try styleSetCursors(app, try it.str(argv[2]));
        return ztcl.Value.empty;
    }
    if (std.mem.eql(u8, sub, "scheme")) {
        const path = if (argv.len > 2) try it.str(argv[2]) else "";
        if (path.len > 0 and path[0] == '.') {
            if (argv.len > 4) return it.wrongArgs("ztk::style scheme pathName ?light|dark|inherit?");
            const w = app.lookup(path) orelse return options.badWindow(it, path);
            if (argv.len == 3) return stringResult(it, try styleGetWindowScheme(w));
            try styleSetWindowScheme(w, try it.str(argv[3]));
            return ztcl.Value.empty;
        }
        if (argv.len > 3) return it.wrongArgs("ztk::style scheme ?light|dark|system?");
        if (argv.len == 2) return stringResult(it, try styleGetScheme(app));
        try styleSetScheme(app, try it.str(argv[2]));
        return ztcl.Value.empty;
    }
    if (std.mem.eql(u8, sub, "system")) {
        if (argv.len != 2) return it.wrongArgs("ztk::style system");
        return systemList(app);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be add, cursors, diagnostics, get, load, remove, scheme, system, theme, or themes", .{sub});
}

/// `ztk::class path ?add|remove|set? ?name ...?`
/// Adds the app class `name` to `w`, as `ztk::class W add NAME`: the
/// typed call for Zig code. A class that `w` has already stays one.
pub fn addClass(w: *Widget, name: []const u8) !void {
    if (w.hasClass(name)) return;
    if (std.mem.eql(u8, name, "segmented")) {
        w.segment_auto = false;
        w.segment_off = false;
    }
    try appendClass(w, name);
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

fn appendClass(w: *Widget, name: []const u8) !void {
    const gpa = w.app.gpa;
    const owned = try gpa.dupe(u8, name);
    errdefer gpa.free(owned);
    try w.classes.append(gpa, owned);
}

/// The style classes of `w`, as the text of a Tcl list (`ztk::class W`).
pub fn classNames(w: *Widget) ztcl.Error![]const u8 {
    const it = w.app.it;
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(ztcl.Value) = .empty;
    for (w.classes.items) |cl| try out.append(a, .{ .str = try a.dupe(u8, cl) });
    return it.str(try ztcl.value.newList(a, out.items));
}

const ClassEdit = enum { add, remove, set };

/// `ztk::class W add|remove|set NAME...`.
fn classEdit(w: *Widget, sub: ClassEdit, names: []const []const u8) ztcl.Error!void {
    const gpa = w.app.gpa;
    const had_segmented = w.hasClass("segmented");
    const segment_was = [2]bool{ w.segment_auto, w.segment_off };
    // A `set` to the list that the widget has changes nothing.
    var changed = false;
    if (sub == .set) same: {
        if (names.len == w.classes.items.len) {
            for (names, w.classes.items) |n, cl| {
                if (!std.mem.eql(u8, n, cl)) break;
            } else break :same;
        }
        changed = true;
        for (w.classes.items) |cl| gpa.free(cl);
        w.classes.clearRetainingCapacity();
    }
    for (names) |name| {
        var idx: ?usize = null;
        for (w.classes.items, 0..) |cl, i| if (std.mem.eql(u8, cl, name)) {
            idx = i;
        };
        // An app class `segmented` overrides the row check of `segments.zig`.
        if (std.mem.eql(u8, name, "segmented")) {
            w.segment_auto = false;
            w.segment_off = sub == .remove;
        }
        if (sub == .remove) {
            if (idx) |i| {
                gpa.free(w.classes.orderedRemove(i));
                changed = true;
            }
        } else if (idx == null) {
            try appendClass(w, name);
            changed = true;
        }
    }
    // `set` with no class `segmented` turns the class off like `remove`.
    if (sub == .set and had_segmented and !w.hasClass("segmented")) {
        w.segment_auto = false;
        w.segment_off = true;
    }
    // A class that the widget has, or one that it does not have, changes no
    // style: no frame comes for it.
    if (!changed and segment_was[0] == w.segment_auto and segment_was[1] == w.segment_off) return;
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

/// `ztk::class W add NAME`.
pub fn classAdd(w: *Widget, name: []const u8) ztcl.Error!void {
    return classEdit(w, .add, &.{name});
}

/// `ztk::class W remove NAME`.
pub fn classRemove(w: *Widget, name: []const u8) ztcl.Error!void {
    return classEdit(w, .remove, &.{name});
}

/// `ztk::class W set`: no class.
pub fn classClear(w: *Widget) ztcl.Error!void {
    return classEdit(w, .set, &.{});
}

pub fn cmdClass(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("ztk::class path ?add|remove|set? ?name ...?");
    const path = try it.str(argv[1]);
    const w = app.find(path) orelse return options.badWindow(it, path);
    const a = it.alloc();
    if (argv.len == 2) {
        var out: std.ArrayListUnmanaged(ztcl.Value) = .empty;
        for (w.classes.items) |cl| try out.append(a, .{ .str = try a.dupe(u8, cl) });
        return ztcl.value.newList(a, out.items);
    }
    const sub = try it.str(argv[2]);
    const e = std.meta.stringToEnum(ClassEdit, sub) orelse return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be add, remove, or set", .{sub});
    const names = try a.alloc([]const u8, argv.len - 3);
    for (argv[3..], names) |nv, *n| n.* = try it.str(nv);
    try classEdit(w, e, names);
    return ztcl.Value.empty;
}

test "two style sets share the parse of a built-in sheet" {
    const src = "button { color: red; }";
    var a = StyleSet.init(std.testing.allocator);
    defer a.deinit();
    var b = StyleSet.init(std.testing.allocator);
    defer b.deinit();
    const ia = try a.addStatic(.base, "t", src);
    _ = try b.addStatic(.base, "t", src);
    try std.testing.expect(a.sheets.items[0].shared.? == b.sheets.items[0].shared.?);
    try std.testing.expectEqual(@as(u32, 2), a.sheets.items[0].shared.?.refs);
    try a.addDiagnostic(ia, 1, "x: only a");
    try std.testing.expectEqual(@as(usize, 0), b.sheets.items[0].sheet.diagnostics.len);
    a.remove(ia);
    try std.testing.expectEqual(@as(u32, 1), b.sheets.items[0].shared.?.refs);
}
