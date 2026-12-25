//! Reads the shapes of an SVG document as path data of the draw API, for
//! an import that keeps the curves (`CANVAS svg import`).
//!
//! The walk of the elements and the styles is the one of the photo reader
//! (`base/svg.zig`, `walk`): `g` gives its style and its transform to its
//! children, and an element of another name, such as `defs`, `text`, or a
//! gradient, is skipped with its children. Each shape becomes segments
//! in its own coordinates, with the transform of its parents, its own,
//! and the `viewBox` of the root as a matrix:
//!
//! - `path`: its data (`pathdata.parse`), with the curves and the arcs.
//! - `rect`: four lines, or with `rx` and `ry` four lines and four arcs.
//! - `circle` and `ellipse`: two arcs.
//! - `line`, `polyline`, `polygon`: lines, closed for a polygon.
//!
//! A shape keeps its fill, its stroke, the width, the caps, the joins,
//! the miter limit, the fill rule, and the three opacities. A paint that is not a color,
//! such as `url(#grad)`, is no paint. The size of the document is the
//! one of the photo reader, at 96 dpi.
//!
//! A `text` becomes a text: the characters of its body and of its
//! `tspan` children, with the entities decoded and the white space of
//! XML collapsed to one space, at its `x` and `y` (the baseline), with
//! the font, the fill, and `text-anchor` of its style. An `image` with a
//! `data:` URI in `href` becomes an image: the decoded bytes, its box,
//! and its opacity. An image of another `href` keeps its path, which
//! the importer reads as a file.
//!
//! A first pass over the tags reads each `linearGradient` and
//! `radialGradient`: its ends or its circle, its units, `spreadMethod`,
//! `gradientTransform`, and its stops, or the stops of the gradient of
//! its `href` when it has none. A fill or a stroke of `url(#id)` names
//! the gradient by its index in `Doc.gradients`.
//!
//! The first pass also keeps the bytes of each element with an `id`. A
//! `use` walks the bytes of the element of its `href` again, under its
//! own style, its transform, and a move by its `x` and `y`; for a
//! `symbol`, the children of the symbol. A chain of `use` is followed
//! to a depth of 8, so a loop ends. The elements that `use` walks again
//! can be many times the document, so they spend a budget of `max_work`
//! steps, as each text that the items copy does: a document past it is an
//! error.
//!
//! Each item keeps the name of its layer of Inkscape, or an empty name.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const svg = @import("../base/svg.zig");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const Budget = @import("../base/budget.zig").Budget;

const Seg = pathdata.Seg;
const eql = std.mem.eql;

pub const Shape = struct {
    /// The layer of Inkscape, owned, or empty.
    layer: []u8 = &.{},
    segs: []Seg,
    m: draw.Mat,
    /// RGBA from 0 to 1, or null for none.
    fill: ?[4]f32,
    stroke: ?[4]f32,
    /// The index of the gradient of the fill and of the stroke, or null.
    fill_grad: ?usize = null,
    stroke_grad: ?usize = null,
    width: f64,
    cap: svg.Cap,
    join: svg.Join,
    /// `stroke-miterlimit`, which is 4 in SVG with no attribute.
    miter: f32,
    evenodd: bool,
    fill_opacity: f32,
    stroke_opacity: f32,
    opacity: f32,
};

pub const Stop = struct { offset: f32, color: [4]f32 };

pub const Gradient = struct {
    radial: bool,
    /// x1 y1 x2 y2 of a linear gradient, or cx cy r fx fy of a radial one.
    v: [5]f64,
    /// True for objectBoundingBox, the default.
    box_units: bool,
    spread: enum { pad, reflect, repeat },
    m: draw.Mat,
    stops: []Stop,
};

pub const Text = struct {
    /// The layer of Inkscape, owned, or empty.
    layer: []u8 = &.{},
    /// UTF-8, owned.
    text: []u8,
    /// Owned; empty for the default family.
    family: []u8,
    x: f64,
    y: f64,
    /// Pixels.
    size: f64,
    bold: bool,
    italic: bool,
    anchor: svg.TextAnchor,
    fill: ?[4]f32,
    m: draw.Mat,
};

pub const Image = struct {
    /// The path of an image of a file, owned, or empty.
    file: []u8 = &.{},
    /// The layer of Inkscape, owned, or empty.
    layer: []u8 = &.{},
    /// The bytes of the picture, owned.
    data: []u8,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    opacity: f32,
    m: draw.Mat,
};

pub const Item = union(enum) {
    shape: Shape,
    text: Text,
    image: Image,

    fn deinit(i: Item, gpa: std.mem.Allocator) void {
        switch (i) {
            .shape => |sh| {
                gpa.free(sh.segs);
                gpa.free(sh.layer);
            },
            .text => |t| {
                gpa.free(t.text);
                gpa.free(t.family);
                gpa.free(t.layer);
            },
            .image => |im| {
                gpa.free(im.data);
                gpa.free(im.file);
                gpa.free(im.layer);
            },
        }
    }
};

pub const Doc = struct {
    width: f64,
    height: f64,
    items: []Item,
    gradients: []Gradient,

    pub fn deinit(d: Doc, gpa: std.mem.Allocator) void {
        for (d.items) |i| i.deinit(gpa);
        gpa.free(d.items);
        for (d.gradients) |g| gpa.free(g.stops);
        gpa.free(d.gradients);
    }
};

pub const Error = error{ OutOfMemory, BadImage };

/// The bytes that the items copy from the document, and `use_steps` for
/// each byte that a `use` walks again. Eight groups that each draw the
/// group before 100 times are 20 KB of text and 100^8 shapes.
const max_work = 64 << 20;
const use_steps = 4;
/// For each byte of a text, which `textOf` reads one by one.
const text_steps = 2;

const Ctx = struct {
    gpa: std.mem.Allocator,
    out: std.ArrayListUnmanaged(Item) = .empty,
    grads: std.ArrayListUnmanaged(Gradient) = .empty,
    /// The id and the `href` of each gradient, in the document.
    ids: std.ArrayListUnmanaged([]const u8) = .empty,
    hrefs: std.ArrayListUnmanaged([]const u8) = .empty,
    /// The gradient that takes the stops, or null.
    open: ?usize = null,
    stops: std.ArrayListUnmanaged(Stop) = .empty,
    /// The open elements of the first pass: the id, the start, and the
    /// end of the open tag.
    path: std.ArrayListUnmanaged(Open) = .empty,
    /// The elements with an id, for `use`.
    elems: std.StringHashMapUnmanaged(Elem) = .empty,
    /// The depth of `use` in the walk.
    depth: usize = 0,
    budget: Budget = .{ .left = max_work },

    /// The document.
    text: []const u8 = "",

    const Open = struct { id: []const u8, start: usize, end: usize, symbol: bool };
    const Elem = struct { whole: []const u8, inner: []const u8, symbol: bool };

    fn gradient(c: *const Ctx, id: []const u8) ?usize {
        if (id.len == 0) return null;
        for (c.ids.items, 0..) |x, i| if (eql(u8, x, id)) return i;
        return null;
    }

    fn deinit(c: *Ctx) void {
        for (c.grads.items) |g| c.gpa.free(g.stops);
        c.grads.deinit(c.gpa);
        c.ids.deinit(c.gpa);
        c.hrefs.deinit(c.gpa);
        c.stops.deinit(c.gpa);
        c.path.deinit(c.gpa);
        c.elems.deinit(c.gpa);
    }
};

/// The last value of `name`: a property of `style` comes after the
/// attributes in a scan, and wins.
fn last(attrs: *const svg.Attrs, name: []const u8) ?[]const u8 {
    var i = attrs.n;
    while (i > 0) {
        i -= 1;
        if (eql(u8, attrs.names[i], name)) return attrs.values[i];
    }
    return null;
}

/// A coordinate of a gradient: a number, or a percent as a fraction.
fn coord(attrs: *const svg.Attrs, name: []const u8, default: f64) f64 {
    const v = std.mem.trim(u8, last(attrs, name) orelse return default, " \t");
    if (std.mem.endsWith(u8, v, "%")) return (std.fmt.parseFloat(f64, v[0 .. v.len - 1]) catch return default) / 100;
    return std.fmt.parseFloat(f64, v) catch default;
}

fn onTag(c: *Ctx, name: []const u8, close: bool, empty: bool, attrs: *const svg.Attrs) anyerror!void {
    try keepElem(c, name, close, empty, attrs);
    const lin = eql(u8, name, "linearGradient");
    if (lin or eql(u8, name, "radialGradient")) {
        if (close) return closeGradient(c);
        var g: Gradient = .{
            .radial = !lin,
            .v = undefined,
            .box_units = !eql(u8, last(attrs, "gradientUnits") orelse "", "userSpaceOnUse"),
            .spread = std.meta.stringToEnum(@FieldType(Gradient, "spread"), last(attrs, "spreadMethod") orelse "pad") orelse .pad,
            .m = if (last(attrs, "gradientTransform")) |t| matOf(svg.transformAttr(t)) else .{},
            .stops = &.{},
        };
        if (lin) {
            g.v = .{ coord(attrs, "x1", 0), coord(attrs, "y1", 0), coord(attrs, "x2", 1), coord(attrs, "y2", 0), 0 };
        } else {
            const cx = coord(attrs, "cx", 0.5);
            const cy = coord(attrs, "cy", 0.5);
            g.v = .{ cx, cy, coord(attrs, "r", 0.5), coord(attrs, "fx", cx), coord(attrs, "fy", cy) };
        }
        try c.grads.append(c.gpa, g);
        try c.ids.append(c.gpa, last(attrs, "id") orelse "");
        var href = last(attrs, "href") orelse last(attrs, "xlink:href") orelse "";
        if (href.len > 0 and href[0] == '#') href = href[1..];
        try c.hrefs.append(c.gpa, href);
        c.open = c.grads.items.len - 1;
        c.stops.clearRetainingCapacity();
        if (empty) try closeGradient(c);
        return;
    }
    if (close or c.open == null or !eql(u8, name, "stop")) return;
    var color = svg.colorOf(last(attrs, "stop-color") orelse "black") orelse [4]f32{ 0, 0, 0, 1 };
    if (last(attrs, "stop-opacity")) |o| color[3] = std.math.clamp(std.fmt.parseFloat(f32, std.mem.trim(u8, o, " \t")) catch 1, 0, 1);
    var off: f32 = @floatCast(coord(attrs, "offset", 0));
    off = std.math.clamp(off, 0, 1);
    // An offset is at least the one before it.
    if (c.stops.items.len > 0) off = @max(off, c.stops.items[c.stops.items.len - 1].offset);
    try c.stops.append(c.gpa, .{ .offset = off, .color = color });
}

/// Keeps the bytes of each element with an id.
fn keepElem(c: *Ctx, name: []const u8, close: bool, empty: bool, attrs: *const svg.Attrs) !void {
    if (close) {
        const o = c.path.pop() orelse return;
        if (o.id.len > 0) try c.elems.put(c.gpa, o.id, .{ .whole = c.text[o.start..attrs.end], .inner = c.text[o.end..attrs.start], .symbol = o.symbol });
        return;
    }
    const id = attrs.get("id") orelse "";
    if (empty) {
        if (id.len > 0) try c.elems.put(c.gpa, id, .{ .whole = c.text[attrs.start..attrs.end], .inner = "", .symbol = eql(u8, name, "symbol") });
        return;
    }
    try c.path.append(c.gpa, .{ .id = id, .start = attrs.start, .end = attrs.end, .symbol = eql(u8, name, "symbol") });
}

fn closeGradient(c: *Ctx) !void {
    const i = c.open orelse return;
    c.grads.items[i].stops = try c.gpa.dupe(Stop, c.stops.items);
    c.open = null;
}

/// Gives a gradient with no stops the stops of the gradient of its
/// `href`, over a chain of up to 8 links.
fn linkStops(c: *Ctx) !void {
    for (c.grads.items, 0..) |*g, i| {
        if (g.stops.len > 0) continue;
        var j = i;
        var n: usize = 0;
        while (n < 8) : (n += 1) {
            j = c.gradient(c.hrefs.items[j]) orelse break;
            if (c.grads.items[j].stops.len > 0) {
                try c.budget.spend(c.grads.items[j].stops.len * @sizeOf(Stop));
                g.stops = try c.gpa.dupe(Stop, c.grads.items[j].stops);
                break;
            }
        }
    }
}

fn paint(p: svg.Paint) ?[4]f32 {
    return switch (p) {
        .none => null,
        .color => |c| c,
    };
}

/// The segments of an element, or null for no shape.
fn segsOf(gpa: std.mem.Allocator, name: []const u8, attrs: *const svg.Attrs) !?[]Seg {
    const num = svg.attrNum;
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    if (eql(u8, name, "path")) {
        const d = attrs.get("d") orelse return null;
        // Bad data gives the shape up to the error, as a browser draws it.
        return pathdata.parse(gpa, d) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => null,
        };
    } else if (eql(u8, name, "rect")) {
        const x: f64 = num(attrs, "x");
        const y: f64 = num(attrs, "y");
        const w: f64 = num(attrs, "width");
        const h: f64 = num(attrs, "height");
        if (!(w > 0 and h > 0)) return null;
        var rx: f64 = num(attrs, "rx");
        var ry: f64 = num(attrs, "ry");
        if (attrs.get("rx") == null) rx = ry;
        if (attrs.get("ry") == null) ry = rx;
        rx = @min(rx, w / 2);
        ry = @min(ry, h / 2);
        if (rx <= 0 or ry <= 0) {
            try out.appendSlice(gpa, &.{ .{ .move = .{ x, y } }, .{ .line = .{ x + w, y } }, .{ .line = .{ x + w, y + h } }, .{ .line = .{ x, y + h } }, .close });
        } else {
            const arc = struct {
                fn f(rx_: f64, ry_: f64, to: pathdata.P) Seg {
                    return .{ .arc = .{ .rx = rx_, .ry = ry_, .rot = 0, .large = false, .sweep = true, .to = to } };
                }
            }.f;
            try out.appendSlice(gpa, &.{
                .{ .move = .{ x + rx, y } },         .{ .line = .{ x + w - rx, y } },
                arc(rx, ry, .{ x + w, y + ry }),     .{ .line = .{ x + w, y + h - ry } },
                arc(rx, ry, .{ x + w - rx, y + h }), .{ .line = .{ x + rx, y + h } },
                arc(rx, ry, .{ x, y + h - ry }),     .{ .line = .{ x, y + ry } },
                arc(rx, ry, .{ x + rx, y }),         .close,
            });
        }
    } else if (eql(u8, name, "circle") or eql(u8, name, "ellipse")) {
        const cx: f64 = num(attrs, "cx");
        const cy: f64 = num(attrs, "cy");
        const rx: f64 = if (name[0] == 'c') num(attrs, "r") else num(attrs, "rx");
        const ry: f64 = if (name[0] == 'c') rx else num(attrs, "ry");
        if (!(rx > 0 and ry > 0)) return null;
        try out.appendSlice(gpa, &.{
            .{ .move = .{ cx + rx, cy } },
            .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = false, .sweep = true, .to = .{ cx - rx, cy } } },
            .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = false, .sweep = true, .to = .{ cx + rx, cy } } },
            .close,
        });
    } else if (eql(u8, name, "line")) {
        try out.appendSlice(gpa, &.{ .{ .move = .{ num(attrs, "x1"), num(attrs, "y1") } }, .{ .line = .{ num(attrs, "x2"), num(attrs, "y2") } } });
    } else if (eql(u8, name, "polyline") or eql(u8, name, "polygon")) {
        const v = try svg.numberList(gpa, attrs.get("points") orelse return null);
        defer gpa.free(v);
        const n = v.len / 2;
        if (n < 2) return null;
        for (0..n) |k| {
            const p: pathdata.P = .{ v[2 * k], v[2 * k + 1] };
            try out.append(gpa, if (k == 0) .{ .move = p } else .{ .line = p });
        }
        if (name[4] == 'g') try out.append(gpa, .close);
    } else return null;
    return try out.toOwnedSlice(gpa);
}

fn matOf(m: anytype) draw.Mat {
    return .{ .a = m.a, .b = m.b, .c = m.c, .d = m.d, .e = m.e, .f = m.f };
}

/// The most bytes of an entity such as `&#x1F600;`, with its zeros.
const max_entity = 32;

/// The characters of the body of a `text`: the tags go, the entities are
/// decoded, and each run of white space is one space, with none at the
/// ends.
fn textOf(gpa: std.mem.Allocator, body: []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var space = false;
    var i: usize = 0;
    while (i < body.len) {
        const ch = body[i];
        if (ch == '<') {
            i = (std.mem.indexOfScalarPos(u8, body, i, '>') orelse body.len - 1) + 1;
            continue;
        }
        if (ch == ' ' or ch == '\t' or ch == '\n' or ch == '\r') {
            space = true;
            i += 1;
            continue;
        }
        if (space and out.items.len > 0) try out.append(gpa, ' ');
        space = false;
        // The end of an entity is near: a search to the end of the text for
        // each `&` would take the square of its length.
        if (ch == '&') if (std.mem.indexOfScalarPos(u8, body[0..@min(body.len, i + max_entity)], i, ';')) |semi| {
            const e = body[i + 1 .. semi];
            const cp: ?u21 = if (eql(u8, e, "lt")) '<' else if (eql(u8, e, "gt")) '>' else if (eql(u8, e, "amp")) '&' else if (eql(u8, e, "quot")) '"' else if (eql(u8, e, "apos")) '\'' else if (e.len > 2 and e[0] == '#' and (e[1] == 'x' or e[1] == 'X'))
                std.fmt.parseInt(u21, e[2..], 16) catch null
            else if (e.len > 1 and e[0] == '#')
                std.fmt.parseInt(u21, e[1..], 10) catch null
            else
                null;
            if (cp) |c| {
                var buf: [4]u8 = undefined;
                const n = std.unicode.utf8Encode(c, &buf) catch 0;
                try out.appendSlice(gpa, buf[0..n]);
                i = semi + 1;
                continue;
            }
        };
        try out.append(gpa, ch);
        i += 1;
    }
    return out.toOwnedSlice(gpa);
}

/// The bytes of a `data:` URI in base64, or null.
fn dataUri(gpa: std.mem.Allocator, uri: []const u8) !?[]u8 {
    if (!std.mem.startsWith(u8, uri, "data:")) return null;
    const comma = std.mem.indexOfScalar(u8, uri, ',') orelse return null;
    if (!std.mem.endsWith(u8, uri[0..comma], ";base64")) return null;
    var clean: std.ArrayListUnmanaged(u8) = .empty;
    defer clean.deinit(gpa);
    for (uri[comma + 1 ..]) |ch| if (!std.ascii.isWhitespace(ch)) try clean.append(gpa, ch);
    const d = std.base64.standard.Decoder;
    const n = d.calcSizeForSlice(clean.items) catch return null;
    const out = try gpa.alloc(u8, n);
    d.decode(out, clean.items) catch {
        gpa.free(out);
        return null;
    };
    return out;
}

fn take(c: *Ctx, name: []const u8, attrs: *const svg.Attrs, st: svg.Style) anyerror!bool {
    const n = c.out.items.len;
    const used = try takeItem(c, name, attrs, st);
    if (c.out.items.len > n and st.layer.len > 0) {
        try c.budget.spend(st.layer.len);
        const l = try c.gpa.dupe(u8, st.layer);
        switch (c.out.items[n]) {
            inline else => |*x| x.layer = l,
        }
    }
    return used;
}

fn takeItem(c: *Ctx, name: []const u8, attrs: *const svg.Attrs, st: svg.Style) anyerror!bool {
    if (eql(u8, name, "use")) {
        var href = attrs.get("href") orelse attrs.get("xlink:href") orelse return false;
        if (href.len < 2 or href[0] != '#' or c.depth >= 8) return false;
        href = href[1..];
        const e = c.elems.get(href) orelse return false;
        var top = st;
        const x = svg.attrNum(attrs, "x");
        const y = svg.attrNum(attrs, "y");
        top.m = (svg.Mat{ .e = x, .f = y }).then(st.m);
        const part = if (e.symbol) e.inner else e.whole;
        try c.budget.spend(part.len * use_steps);
        c.depth += 1;
        defer c.depth -= 1;
        try svg.walkFragment(c.gpa, part, top, c, take);
        return false;
    }
    if (eql(u8, name, "text")) {
        try c.budget.spend(attrs.body.len * text_steps + st.font_family.len);
        const text = try textOf(c.gpa, attrs.body);
        errdefer c.gpa.free(text);
        if (text.len == 0) {
            c.gpa.free(text);
            return false;
        }
        // The first name of the list of families, with no quotes.
        var fam = st.font_family;
        if (std.mem.indexOfScalar(u8, fam, ',')) |k| fam = fam[0..k];
        fam = std.mem.trim(u8, fam, " \t'\"");
        const family = try c.gpa.dupe(u8, fam);
        errdefer c.gpa.free(family);
        try c.out.append(c.gpa, .{ .text = .{
            .text = text,
            .family = family,
            .x = svg.attrNum(attrs, "x"),
            .y = svg.attrNum(attrs, "y"),
            .size = st.font_size,
            .bold = st.bold,
            .italic = st.italic,
            .anchor = st.text_anchor,
            .fill = paint(st.fill),
            .m = matOf(st.m),
        } });
        return false;
    }
    if (eql(u8, name, "image")) {
        const href = attrs.get("href") orelse attrs.get("xlink:href") orelse return false;
        const uri = std.mem.trim(u8, href, " \t\r\n");
        const data: []u8 = (try dataUri(c.gpa, uri)) orelse &.{};
        errdefer c.gpa.free(data);
        if (data.len == 0 and (uri.len == 0 or std.mem.startsWith(u8, uri, "data:"))) return false;
        const path: []u8 = if (data.len > 0) &.{} else try c.gpa.dupe(u8, if (std.mem.startsWith(u8, uri, "file://")) uri[7..] else uri);
        errdefer c.gpa.free(path);
        try c.out.append(c.gpa, .{ .image = .{
            .file = path,
            .data = data,
            .x = svg.attrNum(attrs, "x"),
            .y = svg.attrNum(attrs, "y"),
            .width = svg.attrNum(attrs, "width"),
            .height = svg.attrNum(attrs, "height"),
            .opacity = st.opacity,
            .m = matOf(st.m),
        } });
        return false;
    }
    const segs = (try segsOf(c.gpa, name, attrs)) orelse return false;
    errdefer c.gpa.free(segs);
    if (segs.len == 0) {
        c.gpa.free(segs);
        return true;
    }
    try c.out.append(c.gpa, .{ .shape = .{
        .segs = segs,
        .m = matOf(st.m),
        .fill = paint(st.fill),
        .stroke = paint(st.stroke),
        .fill_grad = c.gradient(st.fill_url),
        .stroke_grad = c.gradient(st.stroke_url),
        .width = st.stroke_width,
        .cap = st.cap,
        .join = st.join,
        .miter = st.miter,
        .evenodd = st.rule == .evenodd,
        .fill_opacity = st.fill_opacity,
        .stroke_opacity = st.stroke_opacity,
        .opacity = st.opacity,
    } });
    return true;
}

/// The shapes of the document `bytes`, from the bottom to the top.
pub fn read(gpa: std.mem.Allocator, bytes: []const u8) Error!Doc {
    var c: Ctx = .{ .gpa = gpa, .text = bytes };
    defer c.deinit();
    errdefer {
        for (c.out.items) |i| i.deinit(gpa);
        c.out.deinit(gpa);
    }
    svg.scan(gpa, bytes, &c, onTag) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.BadImage;
    try closeGradient(&c);
    try linkStops(&c);
    const root = svg.walk(gpa, bytes, 96, &c, take) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.BadImage;
    const items = try c.out.toOwnedSlice(gpa);
    errdefer gpa.free(items);
    const grads = try c.grads.toOwnedSlice(gpa);
    return .{ .width = root.width, .height = root.height, .items = items, .gradients = grads };
}

test "svgread: shapes keep their curves, styles, and transforms" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa,
        \\<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 100 50">
        \\ <g fill="red" transform="translate(10 0)">
        \\  <circle cx="5" cy="5" r="5"/>
        \\  <rect x="0" y="20" width="10" height="5" stroke="#00f" stroke-width="2" fill="none"/>
        \\ </g>
        \\ <defs><linearGradient id="g"/></defs>
        \\ <path d="M0 0 C 1 1 2 2 3 3" fill-rule="evenodd" opacity=".5"/>
        \\</svg>
    );
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(f64, 200), doc.width);
    try std.testing.expectEqual(@as(usize, 3), doc.items.len);
    const c = doc.items[0].shape;
    try std.testing.expect(c.segs[1] == .arc);
    try std.testing.expectEqual([4]f32{ 1, 0, 0, 1 }, c.fill.?);
    // The viewBox doubles, then the translate of the group.
    try std.testing.expectEqual(@as(f64, 2), c.m.a);
    try std.testing.expectEqual(@as(f64, 20), c.m.e);
    try std.testing.expect(doc.items[1].shape.fill == null);
    try std.testing.expectEqual(@as(f64, 2), doc.items[1].shape.width);
    try std.testing.expect(doc.items[2].shape.evenodd);
    try std.testing.expect(doc.items[2].shape.segs[1] == .cubic);
}

test "svgread: text with its tspans, and an image of a data URI" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa,
        \\<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100">
        \\ <g style="font-family: 'DejaVu Sans', sans-serif; font-size: 20px" fill="#00f">
        \\  <text x="10" y="30" text-anchor="middle" font-weight="bold">A &amp;
        \\   <tspan font-style="italic">b</tspan>&#x41;</text>
        \\ </g>
        \\ <image x="1" y="2" width="3" height="4" xlink:href="data:image/png;base64,iVBO Rw=="/>
        \\ <image href="pic.png" width="3" height="4"/>
        \\</svg>
    );
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 3), doc.items.len);
    try std.testing.expectEqualStrings("pic.png", doc.items[2].image.file);
    const t = doc.items[0].text;
    try std.testing.expectEqualStrings("A & bA", t.text);
    try std.testing.expectEqualStrings("DejaVu Sans", t.family);
    try std.testing.expectEqual(@as(f64, 20), t.size);
    try std.testing.expect(t.bold and !t.italic);
    try std.testing.expectEqual(svg.TextAnchor.middle, t.anchor);
    try std.testing.expectEqual([4]f32{ 0, 0, 1, 1 }, t.fill.?);
    const im = doc.items[1].image;
    try std.testing.expectEqualSlices(u8, &.{ 0x89, 0x50, 0x4e, 0x47 }, im.data);
    try std.testing.expectEqual(@as(f64, 4), im.height);
}

test "svgread: gradients with their stops, units, and links" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa,
        \\<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100">
        \\ <defs>
        \\  <linearGradient id="base"><stop offset="0" stop-color="red"/><stop offset="50%" style="stop-color:#00f;stop-opacity:.5"/></linearGradient>
        \\  <linearGradient id="a" xlink:href="#base" x1="10" y2="20" gradientUnits="userSpaceOnUse" spreadMethod="reflect"/>
        \\  <radialGradient id="r" fx="0.25" gradientTransform="scale(2)"><stop offset="1" stop-color="white"/></radialGradient>
        \\ </defs>
        \\ <rect width="10" height="10" fill="url(#a)" stroke="url('#r')"/>
        \\ <rect width="10" height="10" fill="url(#nope)"/>
        \\</svg>
    );
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 3), doc.gradients.len);
    const sh = doc.items[0].shape;
    const a = doc.gradients[sh.fill_grad.?];
    try std.testing.expect(!a.radial and !a.box_units and a.spread == .reflect);
    try std.testing.expectEqual([5]f64{ 10, 0, 1, 20, 0 }, a.v);
    try std.testing.expectEqual(@as(usize, 2), a.stops.len);
    try std.testing.expectEqual(Stop{ .offset = 0.5, .color = .{ 0, 0, 1, 0.5 } }, a.stops[1]);
    const r = doc.gradients[sh.stroke_grad.?];
    try std.testing.expect(r.radial and r.box_units);
    try std.testing.expectEqual([5]f64{ 0.5, 0.5, 0.5, 0.25, 0.5 }, r.v);
    try std.testing.expectEqual(@as(f64, 2), r.m.a);
    try std.testing.expect(doc.items[1].shape.fill_grad == null);
}

test "svgread: use draws the element of its href, a symbol, and stops a loop" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa,
        \\<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100">
        \\ <defs>
        \\  <rect id="box" width="4" height="4"/>
        \\  <g id="pair" fill="blue"><circle r="1"/><use xlink:href="#box" x="10"/></g>
        \\  <symbol id="sym"><rect width="2" height="2"/></symbol>
        \\  <g id="loop"><use href="#loop"/></g>
        \\ </defs>
        \\ <use href="#pair" x="1" y="2" fill="red" transform="scale(2)"/>
        \\ <use href="#sym" y="5"/>
        \\ <use href="#loop"/>
        \\ <use href="#none"/>
        \\</svg>
    );
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 3), doc.items.len);
    const circ = doc.items[0].shape;
    // The fill of the group wins over the fill of the use.
    try std.testing.expectEqual([4]f32{ 0, 0, 1, 1 }, circ.fill.?);
    try std.testing.expectEqual(@as(f64, 2), circ.m.a);
    try std.testing.expectEqual(@as(f64, 2), circ.m.e);
    try std.testing.expectEqual(@as(f64, 4), circ.m.f);
    const box = doc.items[1].shape;
    try std.testing.expectEqual(@as(f64, 22), box.m.e);
    const sym = doc.items[2].shape;
    try std.testing.expectEqual(@as(f64, 5), sym.m.f);
    try std.testing.expectEqual([4]f32{ 0, 0, 0, 1 }, sym.fill.?);
}

test "svgread: the layers of Inkscape" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa,
        \\<svg xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="10" height="10">
        \\ <rect width="1" height="1"/>
        \\ <g inkscape:groupmode="layer" inkscape:label="Sky"><rect width="1" height="1"/><g><circle r="1"/></g></g>
        \\ <g inkscape:groupmode="layer" id="layer2"><text y="5">hi</text></g>
        \\</svg>
    );
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 4), doc.items.len);
    try std.testing.expectEqualStrings("", doc.items[0].shape.layer);
    try std.testing.expectEqualStrings("Sky", doc.items[1].shape.layer);
    try std.testing.expectEqualStrings("Sky", doc.items[2].shape.layer);
    try std.testing.expectEqualStrings("layer2", doc.items[3].text.layer);
}

test "svgread: a shape with an end tag keeps the style of its group for the next shapes" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa, "<svg width='20' height='20'><g fill='red' transform='translate(5 5)'><rect width='5' height='5'></rect><rect x='6' width='5' height='5'></rect></g></svg>");
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 2), doc.items.len);
    try std.testing.expectEqual([4]f32{ 1, 0, 0, 1 }, doc.items[1].shape.fill.?);
    try std.testing.expectEqual(@as(f64, 5), doc.items[1].shape.m.e);
}

test "svgread: a polyline has all its points" {
    const gpa = std.testing.allocator;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    try text.appendSlice(gpa, "<svg width='20' height='20'><polyline points='");
    for (0..3000) |k| try text.print(gpa, "{d},{d} ", .{ k, k % 7 });
    try text.appendSlice(gpa, "'/></svg>");
    const doc = try read(gpa, text.items);
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 3000), doc.items[0].shape.segs.len);
}
