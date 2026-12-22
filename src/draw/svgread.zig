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
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const svg = @import("../base/svg.zig");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");

const Seg = pathdata.Seg;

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

pub const Doc = struct {
    width: f64,
    height: f64,
    shapes: []Shape,

    pub fn deinit(d: Doc, gpa: std.mem.Allocator) void {
        for (d.shapes) |s| gpa.free(s.segs);
        gpa.free(d.shapes);
    }
};

pub const Error = error{ OutOfMemory, BadImage };

const Ctx = struct {
    gpa: std.mem.Allocator,
    out: std.ArrayListUnmanaged(Shape) = .empty,
};

fn paint(p: svg.Paint) ?[4]f32 {
    return switch (p) {
        .none => null,
        .color => |c| c,
    };
}

/// The segments of an element, or null for no shape.
fn segsOf(gpa: std.mem.Allocator, name: []const u8, attrs: *const svg.Attrs) !?[]Seg {
    const eql = std.mem.eql;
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

fn take(c: *Ctx, name: []const u8, attrs: *const svg.Attrs, st: svg.Style) anyerror!bool {
    const segs = (try segsOf(c.gpa, name, attrs)) orelse return false;
    errdefer c.gpa.free(segs);
    if (segs.len == 0) {
        c.gpa.free(segs);
        return true;
    }
    const m = st.m;
    try c.out.append(c.gpa, .{
        .segs = segs,
        .m = .{ .a = m.a, .b = m.b, .c = m.c, .d = m.d, .e = m.e, .f = m.f },
        .fill = paint(st.fill),
        .stroke = paint(st.stroke),
        .width = st.stroke_width,
        .cap = st.cap,
        .join = st.join,
        .evenodd = st.rule == .evenodd,
        .fill_opacity = st.fill_opacity,
        .stroke_opacity = st.stroke_opacity,
        .opacity = st.opacity,
    });
    return true;
}

/// The shapes of the document `bytes`, from the bottom to the top.
pub fn read(gpa: std.mem.Allocator, bytes: []const u8) Error!Doc {
    var c: Ctx = .{ .gpa = gpa };
    errdefer {
        for (c.out.items) |s| gpa.free(s.segs);
        c.out.deinit(gpa);
    }
    const root = svg.walk(gpa, bytes, 96, &c, take) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.BadImage;
    return .{ .width = root.width, .height = root.height, .shapes = try c.out.toOwnedSlice(gpa) };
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
    try std.testing.expectEqual(@as(usize, 3), doc.shapes.len);
    const c = doc.shapes[0];
    try std.testing.expect(c.segs[1] == .arc);
    try std.testing.expectEqual([4]f32{ 1, 0, 0, 1 }, c.fill.?);
    // The viewBox doubles, then the translate of the group.
    try std.testing.expectEqual(@as(f64, 2), c.m.a);
    try std.testing.expectEqual(@as(f64, 20), c.m.e);
    try std.testing.expect(doc.shapes[1].fill == null);
    try std.testing.expectEqual(@as(f64, 2), doc.shapes[1].width);
    try std.testing.expect(doc.shapes[2].evenodd);
    try std.testing.expect(doc.shapes[2].segs[1] == .cubic);
}

test "svgread: a shape with an end tag keeps the style of its group for the next shapes" {
    const gpa = std.testing.allocator;
    const doc = try read(gpa, "<svg width='20' height='20'><g fill='red' transform='translate(5 5)'><rect width='5' height='5'></rect><rect x='6' width='5' height='5'></rect></g></svg>");
    defer doc.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 2), doc.shapes.len);
    try std.testing.expectEqual([4]f32{ 1, 0, 0, 1 }, doc.shapes[1].fill.?);
    try std.testing.expectEqual(@as(f64, 5), doc.shapes[1].m.e);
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
    try std.testing.expectEqual(@as(usize, 3000), doc.shapes[0].segs.len);
}
