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
//! the fill rule, and the three opacities. A paint that is not a color,
//! such as `url(#grad)`, is no paint. The size of the document is the
//! one of the photo reader, at 96 dpi.
//!
//! A `text` becomes a text: the characters of its body and of its
//! `tspan` children, with the entities decoded and the white space of
//! XML collapsed to one space, at its `x` and `y` (the baseline), with
//! the font, the fill, and `text-anchor` of its style. An `image` with a
//! `data:` URI in `href` becomes an image: the decoded bytes, its box,
//! and its opacity. An image of a file is skipped.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const svg = @import("../base/svg.zig");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");

const Seg = pathdata.Seg;
const eql = std.mem.eql;

pub const Shape = struct {
    segs: []Seg,
    m: draw.Mat,
    /// RGBA from 0 to 1, or null for none.
    fill: ?[4]f32,
    stroke: ?[4]f32,
    width: f64,
    cap: svg.Cap,
    join: svg.Join,
    evenodd: bool,
    fill_opacity: f32,
    stroke_opacity: f32,
    opacity: f32,
};

pub const Text = struct {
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
            .shape => |sh| gpa.free(sh.segs),
            .text => |t| {
                gpa.free(t.text);
                gpa.free(t.family);
            },
            .image => |im| gpa.free(im.data),
        }
    }
};

pub const Doc = struct {
    width: f64,
    height: f64,
    items: []Item,

    pub fn deinit(d: Doc, gpa: std.mem.Allocator) void {
        for (d.items) |i| i.deinit(gpa);
        gpa.free(d.items);
    }
};

pub const Error = error{ OutOfMemory, BadImage };

const Ctx = struct {
    gpa: std.mem.Allocator,
    out: std.ArrayListUnmanaged(Item) = .empty,
};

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
        var v: [4096]f32 = undefined;
        const n = svg.numbers(attrs.get("points") orelse return null, &v) / 2;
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
        if (ch == '&') if (std.mem.indexOfScalarPos(u8, body, i, ';')) |semi| {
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
    if (eql(u8, name, "text")) {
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
        const data = (try dataUri(c.gpa, href)) orelse return false;
        errdefer c.gpa.free(data);
        try c.out.append(c.gpa, .{ .image = .{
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
        .width = st.stroke_width,
        .cap = st.cap,
        .join = st.join,
        .evenodd = st.rule == .evenodd,
        .fill_opacity = st.fill_opacity,
        .stroke_opacity = st.stroke_opacity,
        .opacity = st.opacity,
    } });
    return true;
}

/// The shapes of the document `bytes`, from the bottom to the top.
pub fn read(gpa: std.mem.Allocator, bytes: []const u8) Error!Doc {
    var c: Ctx = .{ .gpa = gpa };
    errdefer {
        for (c.out.items) |i| i.deinit(gpa);
        c.out.deinit(gpa);
    }
    const root = svg.walk(gpa, bytes, 96, &c, take) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.BadImage;
    return .{ .width = root.width, .height = root.height, .items = try c.out.toOwnedSlice(gpa) };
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
    try std.testing.expectEqual(@as(usize, 2), doc.items.len);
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
