//! `ztk::style get PATH NAME`: the value that the style of a widget gives
//! a CSS property or a variable, as text for a script. The style of the
//! widget is the source, after the cascade, the inherited values, and the
//! options of the widget, so a value has no `var()`. A length is a number
//! of logical pixels and a color is `#rrggbb` or `#rrggbbaa`, the forms
//! that the options of Tk and the items of a canvas take. The style keeps
//! no text of `transition`, `animation`, `backdrop-filter`, and the names
//! of the areas of a grid: their values come from the declaration that wins.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const css_parse = @import("css/parse.zig");
const flex_solve = @import("flex_solve.zig");
const grid_solve = @import("grid_solve.zig");
const style = @import("style.zig");
const widget = @import("widget.zig");
const anim = @import("anim.zig");
const Widget = widget.Widget;
const Style = style.Style;

/// The value of the property or the variable `name` of `w`. A variable
/// that has no value for `w` gives an empty text, as on a web page. A
/// transition that runs gives its end.
pub fn styleGet(w: *Widget, name: []const u8) ztcl.Error![]const u8 {
    const app = w.app;
    const prop: css_parse.Prop = if (std.mem.startsWith(u8, name, "--")) .custom else css_parse.propOf(name) orelse
        return app.it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "property", name }, "bad property \"{s}\": must be a CSS property or a variable --name", .{name});
    fresh(w);
    const a = app.it.alloc();
    if (prop == .custom) return try app.styles.variable(a, w, app.env, name) orelse "";
    const st = anim.target(app, w);
    switch (prop) {
        .transition, .animation, .backdrop_filter, .grid_template_areas, .grid_area => return try app.styles.declared(a, w, app.env, prop) orelse
            if (prop == .grid_area) "auto" else "none",
        else => {},
    }
    var out: std.ArrayList(u8) = .empty;
    const t: Text = .{ .a = a, .out = &out };
    try t.property(st, prop);
    return out.items;
}

/// Makes the styles of the ancestors and of `w` valid, from the root
/// down: the new style of a widget can mark its children.
fn fresh(w: *Widget) void {
    if (w.parent) |p| fresh(p);
    w.app.ensureStyle(w);
}

const Err = std.mem.Allocator.Error;

/// Writes values to `out`.
const Text = struct {
    a: std.mem.Allocator,
    out: *std.ArrayList(u8),

    fn put(t: Text, s: []const u8) Err!void {
        try t.out.appendSlice(t.a, s);
    }

    /// At most 3 decimals: a product such as 1.2 x 13 has a rounding error.
    fn num(t: Text, v: f64) Err!void {
        const r = @round(v * 1000) / 1000;
        try t.out.print(t.a, "{d}", .{if (r == 0) 0 else r});
    }

    fn percent(t: Text, fraction: f64) Err!void {
        try t.num(fraction * 100);
        try t.put("%");
    }

    fn color(t: Text, c: geom.Color) Err!void {
        var buf: [9]u8 = undefined;
        try t.put(c.formatTkAlpha(&buf));
    }

    /// The CSS keyword of an enum value: its name with `-` for `_`.
    fn word(t: Text, v: anytype) Err!void {
        for (@tagName(v)) |ch| try t.out.append(t.a, if (ch == '_') '-' else ch);
    }

    /// A length, or a fraction of the container when `pct` is not -1.
    fn length(t: Text, v: i32, pct: f32) Err!void {
        if (pct >= 0) try t.percent(pct) else try t.num(@floatFromInt(v));
    }

    /// As `length`, with the keyword for the length -1.
    fn lengthOr(t: Text, v: i32, pct: f32, keyword: []const u8) Err!void {
        if (pct < 0 and v < 0) try t.put(keyword) else try t.length(v, pct);
    }

    /// Top, right, bottom, left.
    fn sides(t: Text, v: geom.Insets, pct: [4]f32) Err!void {
        for ([4]i32{ v.top, v.right, v.bottom, v.left }, pct, 0..) |n, p, i| {
            if (i > 0) try t.put(" ");
            try t.length(n, p);
        }
    }

    /// As `sides`, for the sides that a percentage may set.
    fn sidesOpt(t: Text, v: geom.Insets, pct: [4]?f32) Err!void {
        for ([4]i32{ v.top, v.right, v.bottom, v.left }, pct, 0..) |n, p, i| {
            if (i > 0) try t.put(" ");
            try t.length(n, pctOf(p));
        }
    }

    /// The fraction of a side that a percentage set, or -1 for a length.
    fn pctOf(o: ?f32) f32 {
        return if (o) |x| x else -1;
    }

    fn relief(t: Text, r: style.Relief) Err!void {
        switch (r) {
            .raised => try t.put("outset"),
            .sunken => try t.put("inset"),
            else => try t.word(r),
        }
    }

    fn pair(t: Text, v: [2]f32) Err!void {
        try t.num(v[0]);
        try t.put(" ");
        try t.num(v[1]);
    }

    fn background(t: Text, st: *const Style) Err!void {
        const end = st.background2 orelse return t.color(st.background);
        try t.put("linear-gradient(");
        try t.num(st.gradient_angle_deg);
        try t.put("deg");
        const two = [2]style.GradStop{ .{ .offset = 0, .color = st.background }, .{ .offset = 1, .color = end } };
        for (if (st.grad_n > 0) st.grad_stops[0..st.grad_n] else &two) |s| {
            try t.put(", ");
            try t.color(s.color);
            try t.put(" ");
            try t.percent(s.offset);
        }
        try t.put(")");
    }

    fn transform(t: Text, tr: *const style.Transform) Err!void {
        if (tr.n == 0) return t.put("none");
        for (tr.ops[0..tr.n], 0..) |op, i| {
            if (i > 0) try t.put(" ");
            try t.word(op.kind);
            try t.put("(");
            const n: usize = switch (op.kind) {
                .rotate => 1,
                .matrix => 6,
                else => 2,
            };
            for (op.a[0..n], 0..) |v, k| {
                if (k > 0) try t.put(", ");
                try t.num(v);
                if (op.kind == .rotate or op.kind == .skew) try t.put("deg");
            }
            try t.put(")");
        }
    }

    fn size(t: Text, kind: grid_solve.Track.Kind, v: f64) Err!void {
        switch (kind) {
            .auto => try t.put("auto"),
            .px => try t.num(v),
            .pct => try t.percent(v),
            .fr => {
                try t.num(v);
                try t.put("fr");
            },
        }
    }

    fn tracks(t: Text, ts: *const grid_solve.Tracks, empty: []const u8) Err!void {
        if (ts.len == 0) return t.put(empty);
        for (ts.slice(), 0..) |tr, i| {
            if (i > 0) try t.put(" ");
            if (tr.min) |m| {
                try t.put(if (tr.fit) "fit-content(" else "minmax(");
                if (!tr.fit) {
                    try t.size(m.kind, m.v);
                    try t.put(", ");
                }
                try t.size(tr.kind, tr.v);
                try t.put(")");
            } else try t.size(tr.kind, tr.v);
        }
    }

    fn edge(t: Text, e: flex_solve.Edge) Err!void {
        if (e.span > 0) return t.out.print(t.a, "span {d}", .{e.span});
        if (e.line != 0) return t.out.print(t.a, "{d}", .{e.line});
        try t.put("auto");
    }

    fn place(t: Text, p: flex_solve.Place) Err!void {
        try t.edge(p.start);
        try t.put(" / ");
        try t.edge(p.end);
    }

    fn property(t: Text, st: *const Style, prop: css_parse.Prop) Err!void {
        const f = &st.flex;
        switch (prop) {
            .color => try t.color(st.color),
            .background_color => try t.color(st.background),
            .background => try t.background(st),
            .border, .outline => {
                const b = prop == .border;
                try t.num(if (b) st.border_width[0] else st.outline_width);
                try t.put(" ");
                try t.relief(if (b) st.relief else .solid);
                try t.put(" ");
                try t.color(if (b) st.border_color else st.outline_color);
            },
            .border_width => for (st.border_width, 0..) |v, i| {
                if (i > 0) try t.put(" ");
                try t.num(v);
            },
            .border_top_width => try t.num(st.border_width[0]),
            .border_right_width => try t.num(st.border_width[1]),
            .border_bottom_width => try t.num(st.border_width[2]),
            .border_left_width => try t.num(st.border_width[3]),
            .border_color => try t.color(st.border_color),
            .border_style => try t.relief(st.relief),
            // A radius below 0 is a percent.
            .border_radius => for (st.radius, 0..) |v, i| {
                if (i > 0) try t.put(" ");
                if (v < 0) try t.percent(-v / 100) else try t.num(v);
            },
            .corner_shape => if (st.corner_step > 0) {
                try t.put("step ");
                try t.num(st.corner_step);
            } else try t.put(if (st.corner_smooth) "squircle" else "round"),
            .corner_flare => {
                try t.num(st.flare);
                if (st.flare_off >= 0) {
                    try t.put(" ");
                    try t.num(st.flare_off);
                }
            },
            .padding => try t.sides(st.padding, f.pct.padding),
            .padding_top => try t.length(st.padding.top, f.pct.padding[0]),
            .padding_right => try t.length(st.padding.right, f.pct.padding[1]),
            .padding_bottom => try t.length(st.padding.bottom, f.pct.padding[2]),
            .padding_left => try t.length(st.padding.left, f.pct.padding[3]),
            .margin => try t.sidesOpt(f.margin, f.pct.margin),
            .margin_top => try t.length(f.margin.top, pctOf(f.pct.margin[0])),
            .margin_right => try t.length(f.margin.right, pctOf(f.pct.margin[1])),
            .margin_bottom => try t.length(f.margin.bottom, pctOf(f.pct.margin[2])),
            .margin_left => try t.length(f.margin.left, pctOf(f.pct.margin[3])),
            .font_family => try t.put(st.font.family),
            .font_size => try t.num(st.font.size),
            .font_weight => try t.num(@floatFromInt(st.font.weight)),
            .font_style => try t.put(if (st.font.italic) "italic" else "normal"),
            .font_variant_numeric => try t.put(switch (st.font.numeric) {
                .auto => "auto",
                .tabular => "tabular-nums",
                .proportional => "proportional-nums",
            }),
            .letter_spacing => try t.num(st.font.tracking),
            // Below 0: a factor of the font size.
            .line_height => if (st.font.leading == 0) try t.put("normal") else if (st.font.leading < 0)
                try t.num(-st.font.leading * st.font.size)
            else
                try t.num(st.font.leading),
            .width_hold => try t.put(if (st.width_hold) "auto" else "none"),
            .layout_animation => try t.put(if (st.layout_animation) "auto" else "none"),
            .opacity => try t.num(st.opacity),
            .translate => try t.pair(st.translate),
            .scale => try t.pair(st.scale),
            .rotate => {
                try t.num(st.rotate);
                try t.put("deg");
            },
            .transform => try t.transform(&st.transform),
            .transform_origin => for (st.transform_origin, 0..) |o, i| {
                if (i > 0) try t.put(" ");
                if (o.pct) try t.percent(o.v / 100) else try t.num(o.v);
            },
            .box_shadow => if (st.shadow) |sh| {
                if (sh.inset) try t.put("inset ");
                for ([4]f32{ sh.dx, sh.dy, sh.blur, sh.spread }) |v| {
                    try t.num(v);
                    try t.put(" ");
                }
                try t.color(sh.color);
            } else try t.put("none"),
            .outline_offset => try t.num(st.outline_offset),
            .outline_color => try t.color(st.outline_color),
            .outline_width => try t.num(st.outline_width),
            .caret_color => try t.color(st.caret_color),
            .cursor => try t.put(st.cursor),
            .text_align => try t.word(st.text_align),
            .text_overflow => try t.word(st.text_overflow),
            .text_decoration => {
                const d = st.text_decoration;
                if (d.underline) try t.put("underline");
                if (d.underline and d.line_through) try t.put(" ");
                if (d.line_through) try t.put("line-through");
                if (!d.underline and !d.line_through) try t.put("none");
            },
            .backdrop => try t.word(st.backdrop),
            .min_width => try t.length(st.min_width, f.pct.min_width),
            .min_height => try t.length(st.min_height, f.pct.min_height),
            .width => try t.lengthOr(f.width, f.pct.width, "auto"),
            .height => try t.lengthOr(f.height, f.pct.height, "auto"),
            .max_width => try t.lengthOr(f.max_width, f.pct.max_width, "none"),
            .max_height => try t.lengthOr(f.max_height, f.pct.max_height, "none"),
            .aspect_ratio => if (f.ratio[0] == 0) try t.put("auto") else {
                try t.num(f.ratio[0]);
                try t.put(" / ");
                try t.num(f.ratio[1]);
            },
            .container_type => try t.word(f.container),
            .container_name => try t.put(if (f.container_name.len > 0) f.container_name else "none"),
            .container => {
                try t.put(if (f.container_name.len > 0) f.container_name else "none");
                if (f.container != .normal) {
                    try t.put(" / ");
                    try t.word(f.container);
                }
            },
            .display => try t.put(if (f.none) "none" else if (f.display) "flex" else if (f.grid) "grid" else "block"),
            .flex_direction => try t.word(f.direction),
            .flex_wrap => try t.word(f.wrap),
            .flex_flow => {
                try t.word(f.direction);
                try t.put(" ");
                try t.word(f.wrap);
            },
            .justify_content => try t.word(f.justify),
            .align_items => try t.word(f.align_items),
            .align_content => try t.word(f.align_content),
            .align_self => try t.word(f.align_self),
            .justify_items => try t.word(f.justify_items),
            .justify_self => try t.word(f.justify_self),
            .gap => {
                try t.length(f.row_gap, f.pct.row_gap);
                try t.put(" ");
                try t.length(f.column_gap, f.pct.column_gap);
            },
            .row_gap => try t.length(f.row_gap, f.pct.row_gap),
            .column_gap => try t.length(f.column_gap, f.pct.column_gap),
            .flex => {
                try t.num(f.grow);
                try t.put(" ");
                try t.num(f.shrink);
                try t.put(" ");
                try t.lengthOr(f.basis, f.pct.basis, "auto");
            },
            .flex_grow => try t.num(f.grow),
            .flex_shrink => try t.num(f.shrink),
            .flex_basis => try t.lengthOr(f.basis, f.pct.basis, "auto"),
            .order => try t.num(@floatFromInt(f.order)),
            .overflow => {
                try t.word(f.overflow[0]);
                try t.put(" ");
                try t.word(f.overflow[1]);
            },
            .overflow_x => try t.word(f.overflow[0]),
            .overflow_y => try t.word(f.overflow[1]),
            .grid_template_columns => if (f.subgrid[0]) try t.put("subgrid") else try t.tracks(&f.columns, "none"),
            .grid_template_rows => if (f.subgrid[1]) try t.put("subgrid") else try t.tracks(&f.rows, "none"),
            .grid_auto_columns => try t.tracks(&f.auto_columns, "auto"),
            .grid_auto_rows => try t.tracks(&f.auto_rows, "auto"),
            .grid_column => try t.place(f.place[0]),
            .grid_row => try t.place(f.place[1]),
            .grid_column_start => try t.edge(f.place[0].start),
            .grid_column_end => try t.edge(f.place[0].end),
            .grid_row_start => try t.edge(f.place[1].start),
            .grid_row_end => try t.edge(f.place[1].end),
            .grid_auto_flow => {
                try t.put(if (f.flow_column) "column" else "row");
                if (f.dense) try t.put(" dense");
            },
            // The declaration gives these (`styleGet`).
            .transition, .animation, .backdrop_filter, .grid_template_areas, .grid_area, .custom => {},
        }
    }
};
