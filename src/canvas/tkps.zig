//! The PostScript of `PATHNAME postscript` in the form of Tk: the form of
//! the themes of Tk, or of `-dialect tk`. The page has the prolog of the
//! canvas of Tk (`DrawText`, `ISOEncode`, `AdjustColor`, and the others),
//! the y axis up from the bottom of the printed area, and for each item a
//! `gsave` block with the paths, the graphics state, and the colors in
//! the words and the order of wish 8.6.16. The forms come from the output
//! of `.c postscript` in wish for each kind of item; the numbers print
//! as `%.15g` does, so a coordinate has the digits of wish.
//!
//! The parts that ztk has no data for differ from wish: a window item is
//! not on the page, the ends of the outline of a pieslice or a chord are
//! strokes, and an image is a `colorimage` of its pixels.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const widget = @import("../widget.zig");
const items = @import("items.zig");
const canvas = @import("canvas.zig");
const spans = @import("spans.zig");
const painter = @import("painter.zig");
const font_mod = @import("../text/font.zig");
const ps = @import("postscript.zig");

const Widget = widget.Widget;
const ItemT = canvas.ItemT;

/// The text of a number as `%.<prec>g` of C gives it: `prec` significant
/// digits, no zeros at the end, and an exponent only for a very large or
/// small number. A negative zero is `-0`, as in wish.
fn fmtG(buf: []u8, v: f64, comptime prec: u8) []const u8 {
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

/// The names of the glyphs of Latin-1 from 160 to 255, as the encoding
/// of the prolog has them.
const latin1_names = [_][]const u8{
    "space",    "exclamdown",  "cent",         "sterling",       "currency",    "yen",     "brokenbar",     "section",
    "dieresis", "copyright",   "ordfeminine",  "guillemotleft",  "logicalnot",  "hyphen",  "registered",    "macron",
    "degree",   "plusminus",   "twosuperior",  "threesuperior",  "acute",       "mu",      "paragraph",     "periodcentered",
    "cedilla",  "onesuperior", "ordmasculine", "guillemotright", "onequarter",  "onehalf", "threequarters", "questiondown",
    "Agrave",   "Aacute",      "Acircumflex",  "Atilde",         "Adieresis",   "Aring",   "AE",            "Ccedilla",
    "Egrave",   "Eacute",      "Ecircumflex",  "Edieresis",      "Igrave",      "Iacute",  "Icircumflex",   "Idieresis",
    "Eth",      "Ntilde",      "Ograve",       "Oacute",         "Ocircumflex", "Otilde",  "Odieresis",     "multiply",
    "Oslash",   "Ugrave",      "Uacute",       "Ucircumflex",    "Udieresis",   "Yacute",  "Thorn",         "germandbls",
    "agrave",   "aacute",      "acircumflex",  "atilde",         "adieresis",   "aring",   "ae",            "ccedilla",
    "egrave",   "eacute",      "ecircumflex",  "edieresis",      "igrave",      "iacute",  "icircumflex",   "idieresis",
    "eth",      "ntilde",      "ograve",       "oacute",         "ocircumflex", "otilde",  "odieresis",     "divide",
    "oslash",   "ugrave",      "uacute",       "ucircumflex",    "udieresis",   "yacute",  "thorn",         "ydieresis",
};

/// The text of a page.
const Out = struct {
    gpa: std.mem.Allocator,
    buf: std.ArrayListUnmanaged(u8) = .empty,
    fonts: std.ArrayListUnmanaged([]const u8) = .empty,

    pub fn put(o: *Out, s: []const u8) !void {
        try o.buf.appendSlice(o.gpa, s);
    }

    fn print(o: *Out, comptime fmt: []const u8, args: anytype) !void {
        try o.buf.print(o.gpa, fmt, args);
    }

    /// A number as `%.15g`, then a space.
    fn g(o: *Out, v: f64) !void {
        var b: [64]u8 = undefined;
        try o.put(fmtG(&b, v, 15));
        try o.put(" ");
    }

    /// A text as the string list of `DrawText`: the bytes of ASCII in
    /// strings, with `(`, `)`, and `\` as octal escapes, and each other
    /// character as the name of its glyph.
    fn strings(o: *Out, utf8: []const u8) !void {
        try o.put("[(");
        var view = std.unicode.Utf8View.init(utf8) catch {
            for (utf8) |b| try o.byte(if (b < 128) b else '?');
            return o.put(")]");
        };
        var iter = view.iterator();
        while (iter.nextCodepoint()) |cp| {
            if (cp < 128) {
                try o.byte(@intCast(cp));
            } else if (cp >= 160 and cp < 256) {
                try o.print(")/{s}(", .{latin1_names[cp - 160]});
            } else {
                try o.print(")/uni{X:0>4}(", .{cp});
            }
        }
        try o.put(")]");
    }

    fn byte(o: *Out, b: u8) !void {
        switch (b) {
            '(', ')', '\\' => try o.print("\\{o:0>3}", .{b}),
            32...39, 42...91, 93...126 => try o.buf.append(o.gpa, b),
            else => try o.print("\\{o:0>3}", .{b}),
        }
    }

    fn noteFont(o: *Out, name: []const u8) !void {
        for (o.fonts.items) |f| if (std.mem.eql(u8, f, name)) return;
        try o.fonts.append(o.gpa, name);
    }

    fn deinit(o: *Out) void {
        o.buf.deinit(o.gpa);
        o.fonts.deinit(o.gpa);
    }
};

/// The document of the canvas in the form of Tk, in the arena of the
/// interpreter.
pub fn write(w: *Widget, it: *ztcl.Interp, o: ps.Opts, page: ps.Page) ![]const u8 {
    const gpa = w.app.gpa;
    var body: Out = .{ .gpa = gpa };
    defer body.deinit();
    var pen: Pen = .{ .w = w, .it = it, .o = o, .out = &body, .top = page.y0 + page.h };
    try pen.page(page);

    var doc: Out = .{ .gpa = gpa };
    defer doc.deinit();
    try doc.put("%!PS-Adobe-3.0 EPSF-3.0\n%%Creator: Tk Canvas Widget\n");
    try doc.print("%%Title: Window {s}\n", .{w.path});
    const now = it.evalWords(&.{ .{ .str = "clock" }, .{ .str = "seconds" } }) catch ztcl.Value{ .int = 0 };
    var date: std.ArrayListUnmanaged(u8) = .empty;
    defer date.deinit(gpa);
    try ps.creationDate(gpa, &date, std.fmt.parseInt(i64, try it.str(now), 10) catch 0);
    try doc.put(date.items);
    try doc.print("%%BoundingBox: {d} {d} {d} {d}\n", .{ page.box[0], page.box[1], page.box[2], page.box[3] });
    try doc.put("%%Pages: 1\n%%DocumentData: Clean7Bit\n");
    try doc.print("%%Orientation: {s}\n", .{if (o.rotate) "Landscape" else "Portrait"});
    // wish lists the fonts from the last one that an item used.
    const fonts = body.fonts.items;
    var k = fonts.len;
    while (k > 0) {
        k -= 1;
        try doc.print("{s} font {s}\n", .{ if (k == fonts.len - 1) "%%DocumentNeededResources:" else "%%+", fonts[k] });
    }
    try doc.put("%%EndComments\n\n");
    try doc.put(prolog);
    try doc.print("%%BeginSetup\n/CL {d} def\n", .{@as(u8, switch (o.mode) {
        .color => 2,
        .gray => 1,
        .mono => 0,
    })});
    k = fonts.len;
    while (k > 0) {
        k -= 1;
        try doc.print("%%IncludeResource: font {s}\n", .{fonts[k]});
    }
    try doc.put("%%EndSetup\n\n%%Page: 1 1\nsave\n");
    try doc.put(body.buf.items);
    try doc.put("restore showpage\n\n%%Trailer\nend\n%%EOF\n");
    return try it.alloc().dupe(u8, doc.buf.items);
}

const Pen = struct {
    w: *Widget,
    it: *ztcl.Interp,
    o: ps.Opts,
    out: *Out,
    /// The canvas y of the bottom of the page: y on the page is top - y.
    top: f64,

    /// A point of the canvas on the page.
    pub fn pt(p: *Pen, x: f64, y: f64) !void {
        try p.out.g(x);
        try p.out.g(p.top - y);
    }

    /// The transform of the page, the clip, and the items.
    fn page(p: *Pen, pg: ps.Page) !void {
        const out = p.out;
        const ax: f64 = switch (p.o.anchor) {
            .nw, .w, .sw => 0,
            .n, .center, .s => 0.5,
            .ne, .e, .se => 1,
        };
        const ay: f64 = switch (p.o.anchor) {
            .nw, .n, .ne => 0,
            .w, .center, .e => 0.5,
            .sw, .s, .se => 1,
        };
        try out.print("{d:.1} {d:.1} translate\n", .{ p.o.pagex orelse 8.5 * 72 / 2, p.o.pagey orelse 11.0 * 72 / 2 });
        if (p.o.rotate) try out.put("90 rotate\n");
        var b: [64]u8 = undefined;
        const s = fmtG(&b, pg.scale, 4);
        try out.print("{s} {s} scale\n", .{ s, s });
        try out.print("{d} {d} translate\n", .{ -(trunc(pg.x0) + trunc(@floor(pg.w * ax))), -trunc(@floor(pg.h * (1 - ay))) });
        const x0 = trunc(pg.x0);
        const x1 = trunc(pg.x0 + pg.w);
        const h = trunc(pg.h);
        try out.print("{d} {d} moveto {d} {d} lineto {d} 0 lineto {d} 0 lineto closepath clip newpath\n", .{ x0, h, x1, h, x1, x0 });
        const area: [4]f64 = .{ pg.x0, pg.y0, pg.x0 + pg.w, pg.y0 + pg.h };
        var oi = canvas.itemIter(p.w);
        while (oi.next()) |item| {
            if (canvas.effState(p.w, item) == .hidden) continue;
            const bb = canvas.itemBox(p.w, item) orelse continue;
            const bx: [4]f64 = .{ @floatFromInt(bb[0]), @floatFromInt(bb[1]), @floatFromInt(bb[2]), @floatFromInt(bb[3]) };
            if (bx[2] < area[0] or bx[0] > area[2] or bx[3] < area[1] or bx[1] > area[3]) continue;
            if (item.type == .window or item.type == .picture) continue;
            try out.put("gsave\n");
            try p.draw(item);
            try out.put("grestore\n");
        }
    }

    /// The color: the text of the array of `-colormap` for its name, else
    /// the color in RGB, which `AdjustColor` turns gray for `-colormode`.
    fn color(p: *Pen, c: geom.Color, name: ?[]const u8) !void {
        if (p.o.colormap) |var_name| if (name) |nm| {
            const key = try std.fmt.allocPrint(p.it.alloc(), "{s}({s})", .{ var_name, nm });
            if (p.it.getVarQuiet(key) catch null) |v| {
                try p.out.put(try p.it.str(v));
                return p.out.put("\n");
            }
        };
        try p.out.print("{d:.3} {d:.3} {d:.3} setrgbcolor AdjustColor\n", .{
            @as(f64, @floatFromInt(c.r)) / 255, @as(f64, @floatFromInt(c.g)) / 255, @as(f64, @floatFromInt(c.b)) / 255,
        });
    }

    fn width(p: *Pen, v: f64) !void {
        try p.out.g(v);
        try p.out.put("setlinewidth\n");
    }

    fn dash(p: *Pen, item: *const ItemT, d: items.Dash, lw: f64) !void {
        try p.out.put("[");
        if (d.n >= 1) for (d.v[0..d.n], 0..) |x, i| {
            if (i > 0) try p.out.put(" ");
            try p.out.print("{d}", .{trunc(if (d.chars) x * @max(lw, 1) else x)});
        };
        try p.out.print("] {d} setdash\n", .{trunc(item.style.attr.dash_offset)});
    }

    fn rectPath(p: *Pen, k: [4]f64) !void {
        try p.pt(k[0], k[1]);
        try p.out.put("moveto ");
        try p.out.g(k[2] - k[0]);
        try p.out.put("0 rlineto 0 ");
        try p.out.g(-(k[3] - k[1]));
        try p.out.put("rlineto ");
        try p.out.g(-(k[2] - k[0]));
        try p.out.put("0 rlineto closepath\n");
    }

    /// The path of an ellipse, or of a part of one, in a scaled matrix.
    fn ovalPath(p: *Pen, k: [4]f64, arc: ?[2]f64, close: bool) !void {
        try p.out.put("matrix currentmatrix\n");
        try p.pt((k[0] + k[2]) / 2, (k[1] + k[3]) / 2);
        try p.out.put("translate ");
        try p.out.g((k[2] - k[0]) / 2);
        try p.out.g((k[3] - k[1]) / 2);
        if (arc) |a| {
            try p.out.put("scale\n");
            if (close and a[0] == a[1]) {}
            try p.out.put("0 0 1 ");
            try p.out.g(a[0]);
            try p.out.g(a[1]);
            try p.out.put(if (a[1] < a[0]) "arcn" else "arc");
            try p.out.put(if (close) " closepath\n" else "\n");
        } else {
            try p.out.put("scale 1 0 moveto 0 0 1 0 360 arc\n");
        }
        try p.out.put("setmatrix\n");
    }

    fn polyPath(p: *Pen, pts: []const [2]f64) !void {
        for (pts, 0..) |q, i| {
            try p.pt(q[0], q[1]);
            try p.out.put(if (i == 0) "moveto\n" else "lineto\n");
        }
    }

    /// The path of a smooth curve, as Tk writes it: a curve from the
    /// middle of each segment to the middle of the next, with the inner
    /// point as the control, and the ends of an open curve at its points.
    fn smoothPath(p: *Pen, c: []const f64, closed: bool) !void {
        const n = c.len / 2;
        const P = struct {
            fn at(cs: []const f64, i: usize) [2]f64 {
                return .{ cs[2 * i], cs[2 * i + 1] };
            }
            fn mix(a: [2]f64, fa: f64, b: [2]f64, fb: f64) [2]f64 {
                return .{ fa * a[0] + fb * b[0], fa * a[1] + fb * b[1] };
            }
        };
        if (closed) {
            // A closed curve starts at the middle of the last segment.
            const start = P.mix(P.at(c, n - 2), 0.5, P.at(c, 0), 0.5);
            try p.pt(start[0], start[1]);
            try p.out.put("moveto\n");
            // The first curve has its controls from the points; each later
            // one from the ends of its segment, as wish rounds them.
            var from = start;
            var i: usize = 0;
            while (i + 1 < n) : (i += 1) {
                const cur = P.at(c, i);
                const next = P.at(c, i + 1);
                const end = P.mix(cur, 0.5, next, 0.5);
                if (i == 0) {
                    try p.curve(P.mix(P.at(c, n - 2), 0.167, cur, 0.833), P.mix(cur, 0.833, next, 0.167), end);
                } else try p.curve(P.mix(from, 0.333, cur, 0.667), P.mix(end, 0.333, cur, 0.667), end);
                from = end;
            }
            return;
        }
        try p.pt(c[0], c[1]);
        try p.out.put("moveto\n");
        var from = P.at(c, 0);
        var i: usize = 1;
        while (i + 1 < n) : (i += 1) {
            const cur = P.at(c, i);
            const next = P.at(c, i + 1);
            const end = if (i + 2 == n) next else P.mix(cur, 0.5, next, 0.5);
            try p.curve(P.mix(from, 0.333, cur, 0.667), P.mix(end, 0.333, cur, 0.667), end);
            from = end;
        }
    }

    fn curve(p: *Pen, c1: [2]f64, c2: [2]f64, end: [2]f64) !void {
        try p.pt(c1[0], c1[1]);
        try p.pt(c2[0], c2[1]);
        try p.pt(end[0], end[1]);
        try p.out.put("curveto\n");
    }

    /// The path of a line or a polygon: straight, smooth, or the curves
    /// of `-smooth raw`.
    fn linePath(p: *Pen, c: []const f64, smooth: items.Smooth, closed: bool) !void {
        const gpa = p.w.app.gpa;
        const n = c.len / 2;
        if (smooth == .raw and n >= 4) {
            try p.pt(c[0], c[1]);
            try p.out.put("moveto\n");
            var i: usize = 1;
            while (i + 2 < n) : (i += 3) try p.curve(.{ c[2 * i], c[2 * i + 1] }, .{ c[2 * i + 2], c[2 * i + 3] }, .{ c[2 * i + 4], c[2 * i + 5] });
            return;
        }
        if (smooth == .bezier and n >= 3) {
            if (closed) {
                // The curve of a polygon goes through its first point again.
                var cl: std.ArrayListUnmanaged(f64) = .empty;
                defer cl.deinit(gpa);
                try cl.appendSlice(gpa, c);
                if (c[0] != c[c.len - 2] or c[1] != c[c.len - 1]) try cl.appendSlice(gpa, c[0..2]);
                return p.smoothPath(cl.items, true);
            }
            return p.smoothPath(c, false);
        }
        var pts: std.ArrayListUnmanaged([2]f64) = .empty;
        defer pts.deinit(gpa);
        var i: usize = 0;
        while (i + 1 < c.len) : (i += 2) try pts.append(gpa, .{ c[i], c[i + 1] });
        if (closed and pts.items.len > 0 and !std.meta.eql(pts.items[0], pts.items[pts.items.len - 1])) try pts.append(gpa, pts.items[0]);
        try p.polyPath(pts.items);
    }

    fn capNum(c: items.Cap) u8 {
        return switch (c) {
            .butt => 0,
            .round => 1,
            .projecting => 2,
        };
    }

    fn joinNum(j: items.Join) u8 {
        return switch (j) {
            .miter => 0,
            .round => 1,
            .bevel => 2,
        };
    }

    /// The outline of an item with `-strokealign` inside or outside; false
    /// for one on the center (ztk#1256).
    fn side(p: *Pen, item: *ItemT, col: canvas.Colors) !bool {
        const a = &item.style.attr;
        if (a.stroke_align == .center or items.openShape(item.type, a)) return false;
        const ol = col.outline orelse return true;
        if (!(col.width > 0)) return true;
        try p.color(ol, canvas.optionText(item, "-outline"));
        if (item.type == .path) {
            try p.out.g(a.miter_limit);
            try p.out.put("setmiterlimit\n");
        }
        return ps.sideStroke(p, item, col.width);
    }

    /// The path as a stroke of `wide`, with the options of the item. The
    /// dashes count in the width of the item.
    pub fn line(p: *Pen, item: *const ItemT, wide: f64) !void {
        const a = &item.style.attr;
        const col = canvas.itemColors(p.w, item, canvas.foreground(p.w));
        const j: items.Join = if (item.type == .path or item.type == .polygon) a.join else if (item.type == .rectangle) .miter else .round;
        try p.out.print("{d} setlinejoin {d} setlinecap\n", .{ joinNum(j), if (item.type == .path) capNum(a.cap) else 0 });
        try p.width(wide);
        try p.dash(item, col.dash, col.width);
        try p.out.put("stroke\n");
    }

    fn draw(p: *Pen, item: *ItemT) !void {
        const w = p.w;
        const c = item.coords();
        const col = canvas.itemColors(w, item, canvas.foreground(w));
        const a = &item.style.attr;
        switch (item.type) {
            .rectangle, .oval => {
                if (c.len < 4) return;
                const k = items.corners(c);
                if (col.fill) |f| {
                    if (item.type == .rectangle) try p.rectPath(k) else try p.ovalPath(k, null, false);
                    try p.color(f, canvas.optionText(item, "-fill"));
                    try p.out.put("fill\n");
                }
                if (try p.side(item, col)) return;
                if (col.outline) |ol| if (col.width > 0) {
                    if (item.type == .rectangle) try p.rectPath(k) else try p.ovalPath(k, null, false);
                    try p.out.put("0 setlinejoin 2 setlinecap\n");
                    try p.width(col.width);
                    try p.dash(item, col.dash, col.width);
                    try p.color(ol, canvas.optionText(item, "-outline"));
                    try p.out.put("stroke\n");
                };
            },
            .arc => {
                if (c.len < 4) return;
                const k = items.corners(c);
                const ang: [2]f64 = .{ a.start, a.start + a.extent };
                if (col.fill) |f| if (a.arc_style != .arc) {
                    if (a.arc_style == .pieslice) {
                        try p.out.put("matrix currentmatrix\n");
                        try p.pt((k[0] + k[2]) / 2, (k[1] + k[3]) / 2);
                        try p.out.put("translate ");
                        try p.out.g((k[2] - k[0]) / 2);
                        try p.out.g((k[3] - k[1]) / 2);
                        try p.out.put("scale\n0 0 moveto 0 0 1 ");
                        try p.out.g(ang[0]);
                        try p.out.g(ang[1]);
                        try p.out.put(if (ang[1] < ang[0]) "arcn closepath\nsetmatrix\n" else "arc closepath\nsetmatrix\n");
                    } else try p.ovalPath(k, ang, true);
                    try p.color(f, canvas.optionText(item, "-fill"));
                    try p.out.put("fill\n");
                };
                if (try p.side(item, col)) return;
                const ol = col.outline orelse return;
                if (col.width <= 0) return;
                try p.ovalPath(k, ang, false);
                try p.out.put("0 setlinecap\n");
                try p.width(col.width);
                try p.dash(item, col.dash, col.width);
                try p.color(ol, canvas.optionText(item, "-outline"));
                try p.out.put("stroke\n");
                if (a.arc_style == .arc) return;
                // The straight edges of the outline.
                const cx = (k[0] + k[2]) / 2;
                const cy = (k[1] + k[3]) / 2;
                const rx = (k[2] - k[0]) / 2;
                const ry = (k[3] - k[1]) / 2;
                const ends: [2][2]f64 = .{
                    .{ cx + rx * @cos(std.math.degreesToRadians(ang[0])), cy - ry * @sin(std.math.degreesToRadians(ang[0])) },
                    .{ cx + rx * @cos(std.math.degreesToRadians(ang[1])), cy - ry * @sin(std.math.degreesToRadians(ang[1])) },
                };
                try p.out.put("grestore gsave\n");
                if (a.arc_style == .pieslice) {
                    try p.polyPath(&.{ ends[0], .{ cx, cy }, ends[1] });
                } else try p.polyPath(&ends);
                try p.out.put("1 setlinejoin 0 setlinecap\n");
                try p.width(col.width);
                try p.dash(item, col.dash, col.width);
                try p.color(ol, canvas.optionText(item, "-outline"));
                try p.out.put("stroke\n");
            },
            .line => {
                if (c.len < 4) return;
                const f = col.fill orelse return;
                const gpa = w.app.gpa;
                var cs: std.ArrayListUnmanaged(f64) = .empty;
                defer cs.deinit(gpa);
                try cs.appendSlice(gpa, c);
                var heads: [2]?items.ArrowPoly64 = .{ null, null };
                const nn = c.len;
                if (a.arrow == .first or a.arrow == .both) {
                    heads[0] = items.arrowPoly64(c[0], c[1], c[2], c[3], a.arrow_shape, col.width);
                    cs.items[0] = heads[0].?.neck[0];
                    cs.items[1] = heads[0].?.neck[1];
                }
                if (a.arrow == .last or a.arrow == .both) {
                    heads[1] = items.arrowPoly64(c[nn - 2], c[nn - 1], c[nn - 4], c[nn - 3], a.arrow_shape, col.width);
                    cs.items[nn - 2] = heads[1].?.neck[0];
                    cs.items[nn - 1] = heads[1].?.neck[1];
                }
                try p.linePath(cs.items, a.smooth, false);
                try p.out.print("{d} setlinecap\n{d} setlinejoin\n", .{ capNum(a.cap), joinNum(a.join) });
                try p.width(col.width);
                try p.dash(item, col.dash, col.width);
                try p.color(f, canvas.optionText(item, "-fill"));
                try p.out.put("stroke\n");
                for (heads) |hd| if (hd) |h| {
                    try p.polyPath(&h.poly);
                    try p.out.put("fill\n");
                };
            },
            .polygon => {
                if (c.len < 4) return;
                if (col.fill) |f| {
                    try p.linePath(c, a.smooth, true);
                    try p.color(f, canvas.optionText(item, "-fill"));
                    try p.out.put("eofill\n");
                }
                if (try p.side(item, col)) return;
                if (col.outline) |ol| if (col.width > 0) {
                    try p.linePath(c, a.smooth, true);
                    try p.out.print("{d} setlinejoin 1 setlinecap\n", .{joinNum(a.join)});
                    try p.width(col.width);
                    try p.dash(item, col.dash, col.width);
                    try p.color(ol, canvas.optionText(item, "-outline"));
                    try p.out.put("stroke\n");
                };
            },
            .text => try p.text(item, col),
            .bitmap => try p.bitmap(item),
            .image => try p.image(item),
            .path => {
                const segs = item.pathSegs();
                if (segs.len == 0) return;
                if (col.fill) |f| {
                    try ps.pathOps(p, segs);
                    try p.color(f, canvas.optionText(item, "-fill"));
                    try p.out.put(if (a.fill_rule == .evenodd) "eofill\n" else "fill\n");
                }
                if (try p.side(item, col)) return;
                if (col.outline) |ol| if (col.width > 0) {
                    try ps.pathOps(p, segs);
                    try p.out.print("{d} setlinecap {d} setlinejoin ", .{ capNum(a.cap), joinNum(a.join) });
                    try p.out.g(a.miter_limit);
                    try p.out.put("setmiterlimit\n");
                    try p.width(col.width);
                    try p.dash(item, col.dash, col.width);
                    try p.color(ol, canvas.optionText(item, "-outline"));
                    try p.out.put("stroke\n");
                };
            },
            .window, .picture => {},
        }
    }

    /// A text item: the font, the color, and `DrawText` with the angle,
    /// the anchor point, the lines, the line height, the anchor, and the
    /// justification.
    fn text(p: *Pen, item: *ItemT, col: painter.Colors) !void {
        const w = p.w;
        const a = &item.style.attr;
        const c = item.coords();
        if (c.len < 2) return;
        if (a.along.len > 0) return p.alongText(item, col);
        if (a.spans.len > 0) return p.spanText(item, col);
        const fill = col.fill orelse return;
        const lay = try canvas.textLines(w, item);
        try p.font(canvas.itemFontDesc(w, item), a.font, fill, canvas.optionText(item, "-fill"));
        try p.out.g(a.angle);
        try p.pt(c[0], c[1]);
        try p.out.put("[\n");
        for (lay.lines) |ln| {
            try p.out.strings(ln.text);
            try p.out.put("\n");
        }
        const space = p.it.callWords(&.{ .{ .str = "font" }, .{ .str = "metrics" }, .{ .str = if (a.font.len == 0) "TkDefaultFont" else a.font }, .{ .str = "-linespace" } }) catch ztcl.Value{ .int = 0 };
        const ax: f64 = switch (a.anchor) {
            .nw, .w, .sw => 0,
            .n, .center, .s => 0.5,
            .ne, .e, .se => 1,
        };
        const ay: f64 = switch (a.anchor) {
            .nw, .n, .ne => 0,
            .w, .center, .e => 0.5,
            .sw, .s, .se => 1,
        };
        const just: f64 = switch (a.justify) {
            .left => 0,
            .center => 0.5,
            .right => 1,
        };
        try p.out.print("] {s} ", .{try p.it.str(space)});
        try p.out.g(-ax);
        try p.out.g(ay);
        try p.out.g(just);
        try p.out.put("false DrawText\n");
    }

    /// The spans of a text item (ztk#1259): each piece of a line at the
    /// left end of its base line, with `cstringshow` of the prolog.
    fn spanText(p: *Pen, item: *ItemT, col: painter.Colors) !void {
        const w = p.w;
        const angle = item.style.attr.angle;
        const c = item.coords();
        for (try spans.pieces(w, item)) |s| {
            const color_ = painter.spanColor(w, item, col, s.look) orelse continue;
            const fd = @import("../fontcmd.zig").parse(w.app, s.font, w.style.font) orelse w.style.font;
            try p.font(fd, s.font, color_, s.fill orelse canvas.optionText(item, "-fill"));
            const at = @import("extent.zig").turn(s.x, s.baseline, c[0], c[1], angle);
            try p.out.put("gsave ");
            try p.pt(at[0], at[1]);
            try p.out.put("translate ");
            try p.out.g(angle);
            try p.out.put("rotate 0 0 moveto ");
            try p.out.strings(s.text);
            try p.out.put(" cstringshow");
            if (s.look.underline) {
                try p.out.put(" 0 -2 ");
                try p.out.g(s.width);
                try p.out.put("1 rectfill");
            }
            try p.out.put(" grestore\n");
        }
    }

    /// A text along a path (ztk#1260): each cluster in its own space on
    /// the path, with the y axis up as on the page, in the font and the
    /// color of its span.
    fn alongText(p: *Pen, item: *ItemT, col: painter.Colors) !void {
        const w = p.w;
        const a = &item.style.attr;
        if (a.spans.len == 0) try p.font(canvas.itemFontDesc(w, item), a.font, col.fill orelse return, canvas.optionText(item, "-fill"));
        var us = (try @import("alongexport.zig").Units.onPage(w, item, col)) orelse return;
        defer us.deinit(w.app.gpa);
        var last: ?*const spans.Piece = null;
        while (try us.next(w.app.gpa)) |u| {
            if (u.piece) |s| if (last != s) {
                last = s;
                const fd = @import("../fontcmd.zig").parse(w.app, s.font, w.style.font) orelse w.style.font;
                try p.font(fd, s.font, u.color, s.fill orelse canvas.optionText(item, "-fill"));
            };
            try p.out.put("gsave [");
            for ([_]f64{ u.m[0], -u.m[1], -u.m[2], u.m[3], u.m[4], p.top - u.m[5] }) |v| try p.out.g(v);
            try p.out.put("] concat ");
            if (u.str.len > 0) {
                try p.out.strings(u.str);
                try p.out.put(" dup cstringwidth pop -0.5 mul ");
                try p.out.g(-u.y);
                try p.out.put("moveto cstringshow ");
            }
            if (u.underline) {
                try p.out.g(-u.half);
                try p.out.g(-u.y - 2);
                try p.out.g(2 * u.half);
                try p.out.put("1 rectfill ");
            }
            try p.out.put("grestore\n");
        }
    }

    /// Sets the font of a text, by `-fontmap` or by a guess, and its color.
    fn font(p: *Pen, fd: font_mod.FontDesc, font_text: []const u8, c: geom.Color, c_text: ?[]const u8) !void {
        const w = p.w;
        var name: []const u8 = ps.guessFontOf(w.app, fd);
        var size: f64 = @round(fd.size / w.app.scaling);
        if (p.o.fontmap) |var_name| {
            const key = try std.fmt.allocPrint(p.it.alloc(), "{s}({s})", .{ var_name, font_text });
            if (p.it.getVarQuiet(key) catch null) |v| {
                const l = try p.it.list(v);
                if (l.len == 2) {
                    name = try p.it.alloc().dupe(u8, try p.it.str(l[0]));
                    size = std.fmt.parseFloat(f64, try p.it.str(l[1])) catch size;
                }
            }
        }
        try p.out.noteFont(name);
        try p.out.print("/{s} findfont {d} scalefont ISOEncode setfont\n", .{ name, trunc(size) });
        try p.color(c, c_text);
    }

    /// A bitmap item: its background as a box, then `imagemask` with its
    /// bits in the foreground, from the bottom row up.
    fn bitmap(p: *Pen, item: *ItemT) !void {
        const w = p.w;
        const a = &item.style.attr;
        const bm = canvas.bitmapOf(w, item) orelse return;
        const c = item.coords();
        if (c.len < 2) return;
        const o = items.anchorPixel(a.anchor, c[0], c[1], @floatFromInt(bm.w), @floatFromInt(bm.h));
        if (a.background) |bg| {
            try p.rectPath(.{ o[0], o[1], o[0] + @as(f64, @floatFromInt(bm.w)), o[1] + @as(f64, @floatFromInt(bm.h)) });
            try p.color(bg, canvas.optionText(item, "-background"));
            try p.out.put("fill\n");
        }
        const fg = if (item.style.fill_theme) canvas.foreground(w) else a.foreground orelse canvas.foreground(w);
        try p.color(fg, canvas.optionText(item, "-foreground"));
        try p.pt(o[0], o[1]);
        try p.out.print("translate\n0 -{d} translate\n{d} {d} true matrix {{\n<", .{ bm.h, bm.w, bm.h });
        const stride = (bm.w + 7) / 8;
        var row = bm.h;
        while (row > 0) {
            row -= 1;
            for (bm.bits[row * stride ..][0..stride]) |byte| try p.out.print("{x:0>2}", .{@bitReverse(byte)});
        }
        try p.out.put(">\n} imagemask\n");
    }

    /// An image item: its pixels in RGB under `colorimage`.
    fn image(p: *Pen, item: *ItemT) !void {
        const w = p.w;
        const a = &item.style.attr;
        const ph = w.app.images.find(canvas.imageNameOf(w, item)) orelse return;
        const c = item.coords();
        if (c.len < 2 or ph.width == 0 or ph.height == 0) return;
        const lw: f64 = @floatFromInt(ph.logicalWidth());
        const lh: f64 = @floatFromInt(ph.logicalHeight());
        const o = items.anchorPixel(a.anchor, c[0], c[1], lw, lh);
        try p.pt(o[0], o[1]);
        try p.out.put("translate\n0 ");
        try p.out.g(-lh);
        try p.out.put("translate\n");
        try p.out.g(lw);
        try p.out.g(lh);
        try p.out.print("scale\n{d} {d} 8 [{d} 0 0 -{d} 0 {d}]\n{{<\n", .{ ph.width, ph.height, ph.width, ph.height, ph.height });
        var i: usize = 0;
        while (i + 3 < ph.pixels.len) : (i += 4) {
            const q = ph.pixels[i..][0..4];
            // A clear pixel is white, as on paper.
            const k: u16 = q[3];
            for (q[0..3]) |ch| try p.out.print("{x:0>2}", .{@as(u8, @intCast((@as(u16, ch) * k + 255 * (255 - k)) / 255))});
            if ((i / 4 + 1) % 16 == 0) try p.out.put("\n");
        }
        try p.out.put("\n>}\nfalse 3 colorimage\n");
    }
};

fn trunc(v: f64) i64 {
    return @intFromFloat(std.math.clamp(@trunc(v), -1e12, 1e12));
}

/// The prolog of the canvas of Tk 8.6.16, as `.c postscript` of wish
/// gives it.
const prolog = @embedFile("tkps-prolog.ps");

test "fmtG gives the text of %.15g" {
    var b: [64]u8 = undefined;
    try std.testing.expectEqualStrings("44.879823955209", fmtG(&b, 44.879823955209, 15));
    try std.testing.expectEqualStrings("63.8401320335933", fmtG(&b, 63.84013203359331, 15));
    try std.testing.expectEqualStrings("10", fmtG(&b, 10, 15));
    try std.testing.expectEqualStrings("-0.5", fmtG(&b, -0.5, 15));
    try std.testing.expectEqualStrings("-0", fmtG(&b, -0.0, 15));
    try std.testing.expectEqualStrings("0.0001", fmtG(&b, 0.0001, 15));
    try std.testing.expectEqualStrings("1e-05", fmtG(&b, 0.00001, 15));
    try std.testing.expectEqualStrings("1.001", fmtG(&b, 1.00069, 4));
    try std.testing.expectEqualStrings("0.75", fmtG(&b, 0.75, 4));
    try std.testing.expectEqualStrings("1e+20", fmtG(&b, 1e20, 15));
}
