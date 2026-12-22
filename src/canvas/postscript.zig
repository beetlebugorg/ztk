//! `PATHNAME postscript ?OPTION VALUE ...?`: an Encapsulated PostScript
//! text of the canvas, with the comments of the Document Structuring
//! Conventions 3.0. The options and the place of the area on the page
//! follow the manual page of canvas; the rounding of the box and the
//! messages come from runs of wish 8.6.16. In the themes of Tk, or with
//! `-dialect tk`, the page has the form of Tk (`tkps.zig`). Else, with
//! `-dialect ztk`, the prolog and the drawing are ztk's own: each item
//! becomes paths, strokes, fills, and the text of a standard PostScript
//! font.

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const widget = @import("../widget.zig");
const image_mod = @import("../image.zig");
const items = @import("items.zig");
const pathdata = @import("../draw/pathdata.zig");
const alongexport = @import("alongexport.zig");
const canvas = @import("canvas.zig");
const spans = @import("spans.zig");
const painter = @import("painter.zig");
const font_mod = @import("../text/font.zig");

const Widget = widget.Widget;
const ItemT = canvas.ItemT;

const Mode = enum { color, gray, mono };

pub const Opts = struct {
    channel: ?[]const u8 = null,
    file: ?[]const u8 = null,
    colormap: ?[]const u8 = null,
    fontmap: ?[]const u8 = null,
    mode: Mode = .color,
    x: ?f64 = null,
    y: ?f64 = null,
    width: ?f64 = null,
    height: ?f64 = null,
    anchor: options.Anchor = .center,
    pagex: ?f64 = null,
    pagey: ?f64 = null,
    pagewidth: ?f64 = null,
    pageheight: ?f64 = null,
    rotate: bool = false,
    /// The form of the page: that of Tk, or that of ztk. Null: the form
    /// of Tk in the themes of Tk.
    dialect: ?enum { tk, ztk } = null,
};

const names = [_][]const u8{ "-channel", "-colormap", "-colormode", "-dialect", "-file", "-fontmap", "-height", "-pageanchor", "-pageheight", "-pagewidth", "-pagex", "-pagey", "-rotate", "-width", "-x", "-y" };

/// The full name of an option, or of the one option that starts with
/// `text`; `error.Ambiguous` for a start of two or more.
fn optName(text: []const u8) error{Ambiguous}!?[]const u8 {
    var hit: ?[]const u8 = null;
    for (names) |n| {
        if (std.mem.eql(u8, n, text)) return n;
        if (text.len > 1 and std.mem.startsWith(u8, n, text)) {
            if (hit != null) return error.Ambiguous;
            hit = n;
        }
    }
    return hit;
}

/// A distance on the page in points: a number, with `c`, `i`, `m`, or
/// `p` for centimeters, inches, millimeters, or points.
fn pagePoints(text: []const u8) ?f64 {
    const t = std.mem.trim(u8, text, " \t");
    if (t.len == 0) return null;
    const unit: f64 = switch (t[t.len - 1]) {
        'c' => 72.0 / 2.54,
        'i' => 72.0,
        'm' => 72.0 / 25.4,
        'p' => 1,
        else => 0,
    };
    const body = if (unit == 0) t else t[0 .. t.len - 1];
    const v = std.fmt.parseFloat(f64, std.mem.trim(u8, body, " \t")) catch return null;
    if (!std.math.isFinite(v)) return null;
    return if (unit == 0) v else v * unit;
}

/// The options, or the text of a bad distance on the page: wish 8.6
/// gives that message as the result of the command, with no error.
const Parsed = union(enum) { opts: Opts, result: []const u8 };

fn parseOpts(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Parsed {
    var o: Opts = .{};
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const given = try it.str(args[k]);
        const found = optName(given) catch return it.fail("ambiguous option \"{s}\"", .{given});
        const name = found orelse return options.failCode(it, "TK LOOKUP OPTION", given, "unknown option \"{s}\"", .{given});
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{given});
        const v = try it.str(args[k + 1]);
        if (std.mem.eql(u8, name, "-channel")) {
            o.channel = v;
        } else if (std.mem.eql(u8, name, "-file")) {
            o.file = v;
        } else if (std.mem.eql(u8, name, "-colormap")) {
            o.colormap = v;
        } else if (std.mem.eql(u8, name, "-dialect")) {
            if (std.mem.eql(u8, v, "tk")) o.dialect = .tk else if (std.mem.eql(u8, v, "ztk")) o.dialect = .ztk else return it.fail("bad dialect \"{s}\": must be tk or ztk", .{v});
        } else if (std.mem.eql(u8, name, "-fontmap")) {
            o.fontmap = v;
        } else if (std.mem.eql(u8, name, "-colormode")) {
            if (v.len > 0 and std.mem.startsWith(u8, "monochrome", v)) {
                o.mode = .mono;
            } else if (v.len > 0 and std.mem.startsWith(u8, "gray", v)) {
                o.mode = .gray;
            } else if (v.len > 0 and std.mem.startsWith(u8, "color", v)) {
                o.mode = .color;
            } else return it.failCode("TK CANVAS PS COLORMODE", "bad color mode \"{s}\": must be monochrome, gray, or color", .{v});
        } else if (std.mem.eql(u8, name, "-pageanchor")) {
            o.anchor = std.meta.stringToEnum(options.Anchor, v) orelse return if (it.tcl9())
                options.failCode(it, "TCL LOOKUP INDEX anchor", v, "bad anchor \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{v})
            else
                it.failCode("TK VALUE ANCHOR", "bad anchor position \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{v});
        } else if (std.mem.eql(u8, name, "-rotate")) {
            o.rotate = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
        } else if (name[1] == 'p') {
            const p = pagePoints(v) orelse return .{ .result = try std.fmt.allocPrint(it.alloc(), "bad distance \"{s}\"", .{v}) };
            if (std.mem.eql(u8, name, "-pagex")) o.pagex = p else if (std.mem.eql(u8, name, "-pagey")) o.pagey = p else if (std.mem.eql(u8, name, "-pagewidth")) o.pagewidth = p else o.pageheight = p;
        } else {
            // -x, -y, -width, -height: screen distances, in whole pixels.
            const d = @round(items.parseDist(v, w.app.scaling) orelse return options.failPixels(it, null, v, false));
            switch (name[1]) {
                'x' => o.x = d,
                'y' => o.y = d,
                'w' => o.width = @max(d, 0),
                else => o.height = @max(d, 0),
            }
        }
    }
    return .{ .opts = o };
}

/// The place of the printed area on the page, in points: the corner
/// nearest the origin of the page, the scale, and the box of the
/// comments.
pub const Page = struct {
    x0: f64,
    y0: f64,
    w: f64,
    h: f64,
    scale: f64,
    left: f64,
    bottom: f64,
    box: [4]i64,

    fn of(o: Opts, origin: [2]f64, size: [2]f64, scaling: f64) Page {
        const x0 = o.x orelse @round(origin[0]);
        const y0 = o.y orelse @round(origin[1]);
        const w = o.width orelse size[0];
        const h = o.height orelse size[1];
        var s = 1 / scaling;
        if (o.pagewidth) |pw| {
            if (w > 0) s = pw / w else s = 0;
        } else if (o.pageheight) |ph| {
            if (h > 0) s = ph / h else s = 0;
        }
        // The fraction of the area across and down to the anchor point.
        const ax: f64 = switch (o.anchor) {
            .nw, .w, .sw => 0,
            .n, .center, .s => 0.5,
            .ne, .e, .se => 1,
        };
        const ay: f64 = switch (o.anchor) {
            .nw, .n, .ne => 0,
            .w, .center, .e => 0.5,
            .sw, .s, .se => 1,
        };
        const px = o.pagex orelse 8.5 * 72 / 2;
        const py = o.pagey orelse 11.0 * 72 / 2;
        // The anchor point falls on a whole pixel of the area, as wish
        // gives it for an odd width or height.
        var left: f64 = undefined;
        var bottom: f64 = undefined;
        var span: [2]f64 = undefined;
        if (o.rotate) {
            // The x axis of the area runs up the page, and its y axis
            // runs to the right.
            left = px - (h - @floor(h * (1 - ay))) * s;
            bottom = py - @floor(w * ax) * s;
            span = .{ h * s, w * s };
        } else {
            left = px - @floor(w * ax) * s;
            bottom = py - @floor(h * (1 - ay)) * s;
            span = .{ w * s, h * s };
        }
        return .{
            .x0 = x0,
            .y0 = y0,
            .w = w,
            .h = h,
            .scale = s,
            .left = left,
            .bottom = bottom,
            .box = .{ trunc(left), trunc(bottom), trunc(left + span[0]) + 1, trunc(bottom + span[1]) + 1 },
        };
    }
};

fn trunc(v: f64) i64 {
    return @intFromFloat(std.math.clamp(@trunc(v), -1e12, 1e12));
}

/// The text of the page.
const Out = struct {
    gpa: std.mem.Allocator,
    buf: std.ArrayListUnmanaged(u8) = .empty,
    fonts: std.ArrayListUnmanaged([]const u8) = .empty,

    fn print(o: *Out, comptime fmt: []const u8, args: anytype) !void {
        try o.buf.print(o.gpa, fmt, args);
    }

    fn put(o: *Out, s: []const u8) !void {
        try o.buf.appendSlice(o.gpa, s);
    }

    /// A number with at most 3 places and no zeros at the end.
    fn n(o: *Out, v: f64) !void {
        var tmp: [64]u8 = undefined;
        const r = @round(v * 1000) / 1000;
        var s = std.fmt.bufPrint(&tmp, "{d:.3}", .{if (r == 0) 0 else r}) catch "0";
        if (std.mem.indexOfScalar(u8, s, '.') != null) {
            s = std.mem.trimEnd(u8, s, "0");
            s = std.mem.trimEnd(u8, s, ".");
        }
        try o.put(s);
    }

    fn pt(o: *Out, x: f64, y: f64) !void {
        try o.n(x);
        try o.put(" ");
        try o.n(y);
        try o.put(" ");
    }

    /// A string of PostScript in Latin-1, with the bytes above 126 and
    /// the special characters as escapes, so the text stays 7-bit.
    fn str(o: *Out, utf8: []const u8) !void {
        try o.put("(");
        var view = std.unicode.Utf8View.init(utf8) catch {
            for (utf8) |b| try o.byte(if (b < 128) b else '?');
            return o.put(")");
        };
        var iter = view.iterator();
        while (iter.nextCodepoint()) |cp| try o.byte(if (cp < 256) @intCast(cp) else '?');
        try o.put(")");
    }

    fn byte(o: *Out, b: u8) !void {
        switch (b) {
            '(', ')', '\\' => try o.print("\\{c}", .{b}),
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

/// The procedures of the page. `ztkEllipse` adds an ellipse to the path,
/// `ztkArc` a part of one, and `ztkShow` a line of text upright at a
/// point and a part of its width to the left of the point.
const prolog =
    \\%%BeginProlog
    \\/ztkDict 16 dict def
    \\ztkDict begin
    \\% cx cy rx ry ztkEllipse
    \\/ztkEllipse { matrix currentmatrix 5 1 roll 4 2 roll translate scale
    \\  0 0 1 0 360 arc closepath setmatrix } bind def
    \\% cx cy rx ry from to ztkArc: anticlockwise on the screen
    \\/ztkArc { matrix currentmatrix 7 1 roll 6 -2 roll translate 4 2 roll neg scale
    \\  0 0 1 5 -2 roll 2 copy gt { arcn } { arc } ifelse setmatrix } bind def
    \\% size /Name ztkFont: the font with the Latin-1 encoding
    \\/ztkFont { findfont dup length dict begin
    \\  { 1 index /FID ne { def } { pop pop } ifelse } forall
    \\  /Encoding ISOLatin1Encoding def currentdict end
    \\  /ztkLatin1 exch definefont exch scalefont setfont } bind def
    \\% (text) x y part ztkShow
    \\/ztkShow { 4 1 roll moveto dup stringwidth pop 3 -1 roll mul neg 0 rmoveto
    \\  gsave currentpoint translate 1 -1 scale 0 0 moveto show grestore } bind def
    \\end
    \\%%EndProlog
    \\
;

/// The command.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const o = switch (try parseOpts(w, it, args)) {
        .opts => |x| x,
        .result => |text| return .{ .str = text },
    };
    const gpa = w.app.gpa;
    // The page has the coordinates of the items, so the default corner of
    // the area is a point of the canvas, also with `-yorigin bottom`.
    const shown = @import("view.zig").windowBox(w);
    const page = Page.of(o, .{ shown[0], shown[1] }, .{ @floatFromInt(w.geom.w), @floatFromInt(w.geom.h) }, w.app.scaling);
    const tk_form = if (o.dialect) |d| d == .tk else w.app.tk_look != null;
    if (tk_form) {
        const text = @import("tkps.zig").write(w, it, o, page) catch |e| {
            inline for (.{ error.OutOfMemory, error.TclError, error.TclBreak, error.TclContinue, error.TclReturn, error.TclCustom }) |k| if (e == k) return k;
            return it.fail("cannot write the PostScript: {s}", .{@errorName(e)});
        };
        return emit(it, o, text);
    }
    var body: Out = .{ .gpa = gpa };
    defer body.deinit();
    drawPage(w, it, o, page, &body) catch |e| {
        inline for (.{ error.OutOfMemory, error.TclError, error.TclBreak, error.TclContinue, error.TclReturn, error.TclCustom }) |k| if (e == k) return k;
        return it.fail("cannot write the PostScript: {s}", .{@errorName(e)});
    };

    var doc: Out = .{ .gpa = gpa };
    defer doc.deinit();
    try doc.put("%!PS-Adobe-3.0 EPSF-3.0\n%%Creator: ztk canvas\n");
    try doc.print("%%Title: Window {s}\n", .{w.path});
    const now = it.evalWords(&.{ .{ .str = "clock" }, .{ .str = "seconds" } }) catch Value{ .int = 0 };
    try dateLine(&doc, std.fmt.parseInt(i64, try it.str(now), 10) catch 0);
    try doc.print("%%BoundingBox: {d} {d} {d} {d}\n", .{ page.box[0], page.box[1], page.box[2], page.box[3] });
    try doc.put("%%Pages: 1\n%%DocumentData: Clean7Bit\n");
    try doc.print("%%Orientation: {s}\n", .{if (o.rotate) "Landscape" else "Portrait"});
    for (body.fonts.items, 0..) |f, i| try doc.print("{s} font {s}\n", .{ if (i == 0) "%%DocumentNeededResources:" else "%%+", f });
    try doc.put("%%EndComments\n");
    try doc.put(prolog);
    try doc.put("%%Page: 1 1\nsave\nztkDict begin\n");
    try doc.put(body.buf.items);
    try doc.put("end\nrestore showpage\n%%Trailer\n%%EOF\n");
    return emit(it, o, doc.buf.items);
}

/// Writes the text to `-channel` or `-file`, or gives it as the result.
fn emit(it: *ztcl.Interp, o: Opts, text: []const u8) ztcl.Error!Value {
    if (o.channel) |ch| {
        _ = try it.evalWords(&.{ .{ .str = "puts" }, .{ .str = "-nonewline" }, .{ .str = ch }, .{ .str = text } });
        return Value.empty;
    }
    if (o.file) |f| {
        const chan = try it.evalWords(&.{ .{ .str = "open" }, .{ .str = f }, .{ .str = "w" } });
        const name = try it.alloc().dupe(u8, try it.str(chan));
        const wrote = it.evalWords(&.{ .{ .str = "puts" }, .{ .str = "-nonewline" }, .{ .str = name }, .{ .str = text } });
        _ = try it.evalWords(&.{ .{ .str = "close" }, .{ .str = name } });
        _ = try wrote;
        return Value.empty;
    }
    return .{ .str = try it.alloc().dupe(u8, text) };
}

/// The line `%%CreationDate:` for the time `now`, added to `list`.
pub fn creationDate(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(u8), now: i64) !void {
    var o: Out = .{ .gpa = gpa };
    defer o.deinit();
    try dateLine(&o, now);
    try list.appendSlice(gpa, o.buf.items);
}

fn dateLine(doc: *Out, now: i64) !void {
    const secs: u64 = @intCast(@max(now, 0));
    const es: std.time.epoch.EpochSeconds = .{ .secs = secs };
    const day = es.getEpochDay();
    const yd = day.calculateYearDay();
    const md = yd.calculateMonthDay();
    const ds = es.getDaySeconds();
    const wdays = [_][]const u8{ "Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed" };
    const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
    try doc.print("%%CreationDate: {s} {s} {d:0>2} {d:0>2}:{d:0>2}:{d:0>2} {d} UTC\n", .{
        wdays[@intCast(day.day % 7)], months[@backingInt(md.month) - 1],
        md.day_index + 1,             ds.getHoursIntoDay(),
        ds.getMinutesIntoHour(),      ds.getSecondsIntoMinute(),
        yd.year,
    });
}

/// The transform from the area of the canvas to the page, the clip, and
/// the items.
fn drawPage(w: *Widget, it: *ztcl.Interp, o: Opts, page: Page, out: *Out) !void {
    try out.pt(page.left, page.bottom);
    try out.put("translate\n");
    try out.pt(page.scale, page.scale);
    try out.put("scale\n");
    if (o.rotate) {
        try out.put("[0 1 1 0 0 0] concat\n");
        try out.pt(-page.x0, -page.y0);
    } else {
        try out.put("1 -1 scale\n");
        try out.pt(-page.x0, -(page.y0 + page.h));
    }
    try out.put("translate\n");
    try out.put("newpath ");
    try out.pt(page.x0, page.y0);
    try out.put("moveto ");
    try out.pt(page.w, 0);
    try out.put("rlineto ");
    try out.pt(0, page.h);
    try out.put("rlineto ");
    try out.pt(-page.w, 0);
    try out.put("rlineto closepath clip newpath\n");
    const area: [4]f64 = .{ page.x0, page.y0, page.x0 + page.w, page.y0 + page.h };
    const fg = canvas.foreground(w);
    var pen: Pen = .{ .w = w, .it = it, .o = o, .out = out, .fg = fg };
    var oi = canvas.itemIter(w);
    while (oi.next()) |item| {
        if (canvas.effState(w, item) == .hidden) continue;
        const b = canvas.itemBox(w, item) orelse continue;
        const bx: [4]f64 = .{ @floatFromInt(b[0]), @floatFromInt(b[1]), @floatFromInt(b[2]), @floatFromInt(b[3]) };
        if (bx[2] < area[0] or bx[0] > area[2] or bx[3] < area[1] or bx[1] > area[3]) continue;
        try out.print("% item {d}\n", .{item.id});
        try pen.draw(item);
    }
}

/// The segments of a path as `moveto`, `lineto`, `curveto`, and
/// `closepath` (ztk#1249). `pen` has `pt`, which writes a canvas point. A
/// quadratic curve is the cubic with its controls at two thirds of the
/// way to the one control, and an arc is up to four cubics.
pub fn pathOps(pen: anytype, segs: []const pathdata.Seg) !void {
    var cur: pathdata.P = .{ 0, 0 };
    var begin: pathdata.P = cur;
    for (segs) |s| {
        switch (s) {
            .move => |q| {
                begin = q;
                try pen.pt(q[0], q[1]);
                try pen.out.put("moveto\n");
            },
            .line => |q| {
                try pen.pt(q[0], q[1]);
                try pen.out.put("lineto\n");
            },
            .cubic => |c| try curveOp(pen, c),
            .quad => |q| {
                var c: [3]pathdata.P = .{ undefined, undefined, q[1] };
                for (0..2) |i| {
                    c[0][i] = cur[i] + (q[0][i] - cur[i]) * 2 / 3;
                    c[1][i] = q[1][i] + (q[0][i] - q[1][i]) * 2 / 3;
                }
                try curveOp(pen, c);
            },
            .arc => |arc| {
                var cs: [4][3]pathdata.P = undefined;
                const n = pathdata.arcCubics(cur, arc, &cs);
                for (cs[0..n]) |c| try curveOp(pen, c);
                if (n == 0) {
                    try pen.pt(arc.to[0], arc.to[1]);
                    try pen.out.put("lineto\n");
                }
            },
            .close => try pen.out.put("closepath\n"),
        }
        cur = s.end() orelse begin;
    }
}

/// The stroke of an item with `-strokealign` inside or outside
/// (ztk#1256): the closed subpaths at twice the width in a clip of the
/// shape, or of a box around it with the shape as a hole, and the open
/// subpaths at the width. `pen.line` strokes the path at a width; the
/// dashes count in the width of the item. False for a stroke on the
/// center, which the caller draws.
pub fn sideStroke(pen: anytype, item: *ItemT, width: f64) !bool {
    const a = &item.style.attr;
    if (a.stroke_align == .center or items.openShape(item.type, a)) return false;
    const pathitem = @import("pathitem.zig");
    const arena = pen.it.alloc();
    const segs = (try pathitem.segsOf(arena, item)) orelse return false;
    const parts = try @import("pathedit.zig").split(arena, segs);
    if (parts.closed.len > 0) {
        try pen.out.put("gsave newpath\n");
        if (a.stroke_align == .outside) {
            const f = try pathdata.flatten(arena, segs, pathitem.tolerance);
            const b = pathitem.bounds(f) orelse return true;
            const far = 2 * width * @max(a.miter_limit, 10);
            try pathOps(pen, &.{ .{ .move = .{ b[0] - far, b[1] - far } }, .{ .line = .{ b[2] + far, b[1] - far } }, .{ .line = .{ b[2] + far, b[3] + far } }, .{ .line = .{ b[0] - far, b[3] + far } }, .close });
        }
        try pathOps(pen, segs);
        const even = a.stroke_align == .outside or item.type != .path or a.fill_rule == .evenodd;
        try pen.out.put(if (even) "eoclip newpath\n" else "clip newpath\n");
        try pathOps(pen, parts.closed);
        try pen.line(item, 2 * width);
        try pen.out.put("grestore\n");
    }
    if (parts.open.len > 0) {
        try pen.out.put("newpath\n");
        try pathOps(pen, parts.open);
        try pen.line(item, width);
    }
    return true;
}

fn curveOp(pen: anytype, c: [3]pathdata.P) !void {
    for (c) |q| try pen.pt(q[0], q[1]);
    try pen.out.put("curveto\n");
}

const Pen = struct {
    w: *Widget,
    it: *ztcl.Interp,
    o: Opts,
    out: *Out,
    fg: geom.Color,

    fn pt(p: *Pen, x: f64, y: f64) !void {
        try p.out.pt(x, y);
    }

    /// Sets the color: from the array of `-colormap` for the name of the
    /// option, else from the mode.
    fn color(p: *Pen, c: geom.Color, name: ?[]const u8) !void {
        if (p.o.colormap) |var_name| if (name) |nm| {
            const key = try std.fmt.allocPrint(p.it.alloc(), "{s}({s})", .{ var_name, nm });
            if (p.it.getVarQuiet(key) catch null) |v| {
                try p.out.put(try p.it.str(v));
                return p.out.put("\n");
            }
        };
        const r = @as(f64, @floatFromInt(c.r)) / 255;
        const g = @as(f64, @floatFromInt(c.g)) / 255;
        const b = @as(f64, @floatFromInt(c.b)) / 255;
        switch (p.o.mode) {
            .color => {
                try p.out.pt(r, g);
                try p.out.n(b);
                try p.out.put(" setrgbcolor\n");
            },
            .gray, .mono => {
                // The luminance of the color, as in the YIQ model.
                const l = 0.30 * r + 0.59 * g + 0.11 * b;
                try p.out.n(if (p.o.mode == .gray) l else if (l < 0.5) 0 else 1);
                try p.out.put(" setgray\n");
            },
        }
    }

    fn optText(_: *Pen, item: *const ItemT, opt: []const u8) ?[]const u8 {
        return canvas.optionText(item, opt);
    }

    /// The path as a stroke of `width`, with the options of the item.
    fn line(p: *Pen, item: *const ItemT, width: f64) !void {
        const a = &item.style.attr;
        const col = canvas.itemColors(p.w, item, p.fg);
        const cap: items.Cap = if (item.type == .path) a.cap else .butt;
        const join: items.Join = if (item.type == .path or item.type == .polygon) a.join else if (item.type == .rectangle) .miter else .round;
        try p.strokeWide(item, width, col.width, col.dash, cap, join);
    }

    /// Strokes the path with the width, the cap, the join, and the dash.
    fn stroke(p: *Pen, item: *const ItemT, width: f64, dash: items.Dash, cap: items.Cap, join: items.Join) !void {
        return p.strokeWide(item, width, width, dash, cap, join);
    }

    /// `stroke` where a dash of characters counts in `dash_width`.
    fn strokeWide(p: *Pen, item: *const ItemT, width: f64, dash_width: f64, dash: items.Dash, cap: items.Cap, join: items.Join) !void {
        try p.out.n(width);
        try p.out.print(" setlinewidth {d} setlinecap {d} setlinejoin\n", .{
            @as(u8, switch (cap) {
                .butt => 0,
                .round => 1,
                .projecting => 2,
            }),
            @as(u8, switch (join) {
                .miter => 0,
                .round => 1,
                .bevel => 2,
            }),
        });
        try p.out.put("[");
        if (dash.n >= 1) for (dash.v[0..dash.n], 0..) |d, i| {
            if (i > 0) try p.out.put(" ");
            try p.out.n(if (dash.chars) d * @max(dash_width, 1) else d);
        };
        try p.out.put("] ");
        try p.out.n(item.style.attr.dash_offset);
        try p.out.put(" setdash stroke\n");
    }

    /// Fills the path, and keeps it for a stroke.
    fn fill(p: *Pen, even_odd: bool) !void {
        try p.out.put(if (even_odd) "gsave eofill grestore\n" else "gsave fill grestore\n");
    }

    fn poly(p: *Pen, pts: []const [2]f64, closed: bool) !void {
        try p.out.put("newpath ");
        for (pts, 0..) |q, i| {
            try p.out.pt(q[0], q[1]);
            try p.out.put(if (i == 0) "moveto\n" else "lineto\n");
        }
        if (closed) try p.out.put("closepath\n");
    }

    fn draw(p: *Pen, item_: *ItemT) !void {
        const w = p.w;
        const gpa = w.app.gpa;
        const c = item_.coords();
        const col = canvas.itemColors(w, item_, p.fg);
        const a = &item_.style.attr;
        switch (item_.type) {
            .rectangle, .oval, .arc => {
                if (c.len < 4) return;
                const k = items.corners(c);
                const cx = (k[0] + k[2]) / 2;
                const cy = (k[1] + k[3]) / 2;
                const rx = (k[2] - k[0]) / 2;
                const ry = (k[3] - k[1]) / 2;
                switch (item_.type) {
                    .rectangle => try p.poly(&.{ .{ k[0], k[1] }, .{ k[2], k[1] }, .{ k[2], k[3] }, .{ k[0], k[3] } }, true),
                    .oval => {
                        try p.out.put("newpath ");
                        try p.out.pt(cx, cy);
                        try p.out.pt(rx, ry);
                        try p.out.put("ztkEllipse\n");
                    },
                    else => {
                        try p.out.put("newpath ");
                        if (a.arc_style == .pieslice) {
                            try p.out.pt(cx, cy);
                            try p.out.put("moveto ");
                        }
                        try p.out.pt(cx, cy);
                        try p.out.pt(rx, ry);
                        try p.out.pt(a.start, a.start + a.extent);
                        try p.out.put("ztkArc\n");
                        if (a.arc_style != .arc) try p.out.put("closepath\n");
                    },
                }
                if (col.fill) |f| if (item_.type != .arc or a.arc_style != .arc) {
                    try p.color(f, p.optText(item_, "-fill"));
                    try p.fill(false);
                };
                if (col.outline) |ol| if (col.width > 0) {
                    try p.color(ol, p.optText(item_, "-outline"));
                    if (!try sideStroke(p, item_, col.width)) try p.stroke(item_, col.width, col.dash, .butt, if (item_.type == .rectangle) .miter else .round);
                };
            },
            .line, .polygon => {
                if (c.len < 4) return;
                var cs = c;
                var tmp: std.ArrayListUnmanaged(f64) = .empty;
                defer tmp.deinit(gpa);
                var heads: [2]?items.ArrowPoly = .{ null, null };
                if (item_.type == .line and a.arrow != .none) {
                    try tmp.appendSlice(gpa, c);
                    const nn = c.len;
                    if (a.arrow == .first or a.arrow == .both) {
                        heads[0] = items.arrowPoly(c[0], c[1], c[2], c[3], a.arrow_shape, col.width);
                        tmp.items[0] = heads[0].?.neck.x;
                        tmp.items[1] = heads[0].?.neck.y;
                    }
                    if (a.arrow == .last or a.arrow == .both) {
                        heads[1] = items.arrowPoly(c[nn - 2], c[nn - 1], c[nn - 4], c[nn - 3], a.arrow_shape, col.width);
                        tmp.items[nn - 2] = heads[1].?.neck.x;
                        tmp.items[nn - 1] = heads[1].?.neck.y;
                    }
                    cs = tmp.items;
                }
                var pts: std.ArrayListUnmanaged([2]f64) = .empty;
                defer pts.deinit(gpa);
                if (a.smooth != .none and cs.len >= 6) {
                    try items.smoothPoints(gpa, &pts, cs, a.spline_steps, a.smooth == .raw, item_.type == .polygon);
                } else {
                    var i: usize = 0;
                    while (i + 1 < cs.len) : (i += 2) try pts.append(gpa, .{ cs[i], cs[i + 1] });
                }
                if (item_.type == .polygon) {
                    try p.poly(pts.items, true);
                    if (col.fill) |f| {
                        try p.color(f, p.optText(item_, "-fill"));
                        try p.fill(true);
                    }
                    if (col.outline) |ol| if (col.width > 0) {
                        try p.color(ol, p.optText(item_, "-outline"));
                        if (!try sideStroke(p, item_, col.width)) try p.stroke(item_, col.width, col.dash, .butt, a.join);
                    };
                    return;
                }
                // A line paints with its fill.
                const f = col.fill orelse return;
                try p.poly(pts.items, false);
                try p.color(f, p.optText(item_, "-fill"));
                try p.stroke(item_, col.width, col.dash, a.cap, a.join);
                for (heads) |hd| if (hd) |h| {
                    var hp: [5][2]f64 = undefined;
                    for (0..5) |i| hp[i] = .{ h.poly[i].x, h.poly[i].y };
                    try p.poly(&hp, true);
                    try p.out.put("fill\n");
                };
            },
            .text => try p.text(item_, col),
            .image => {
                const ph = w.app.images.find(canvas.imageNameOf(w, item_)) orelse return;
                if (c.len < 2 or ph.width == 0 or ph.height == 0) return;
                const lw: f64 = @floatFromInt(ph.logicalWidth());
                const lh: f64 = @floatFromInt(ph.logicalHeight());
                const o = items.anchorPixel(a.anchor, c[0], c[1], lw, lh);
                const px = 1 / @as(f64, @floatFromInt(@max(ph.density, 1)));
                try p.pixels(o, px, ph.width, ph.height, .{ .photo = ph });
            },
            .bitmap => {
                const bm = canvas.bitmapOf(w, item_) orelse return;
                if (c.len < 2) return;
                const o = items.anchorPixel(a.anchor, c[0], c[1], @floatFromInt(bm.w), @floatFromInt(bm.h));
                const fgc = if (item_.style.fill_theme) p.fg else a.foreground orelse p.fg;
                try p.pixels(o, 1, bm.w, bm.h, .{ .bits = .{ .bits = bm.bits, .w = bm.w, .fg = fgc, .bg = a.background } });
            },
            .path => {
                const segs = item_.pathSegs();
                if (segs.len == 0) return;
                try p.out.put("newpath\n");
                try pathOps(p, segs);
                if (col.fill) |f| {
                    try p.color(f, p.optText(item_, "-fill"));
                    try p.fill(a.fill_rule == .evenodd);
                }
                if (col.outline) |ol| if (col.width > 0) {
                    try p.color(ol, p.optText(item_, "-outline"));
                    try p.out.n(a.miter_limit);
                    try p.out.put(" setmiterlimit ");
                    if (!try sideStroke(p, item_, col.width)) try p.stroke(item_, col.width, col.dash, a.cap, a.join);
                };
            },
            // A window shows its own pixels on the screen; the page has
            // no part of it.
            .window, .picture => {},
        }
    }

    const Src = union(enum) {
        photo: *const image_mod.Photo,
        bits: struct { bits: []const u8, w: u32, fg: geom.Color, bg: ?geom.Color },

        fn at(src: Src, x: u32, y: u32) ?geom.Color {
            switch (src) {
                .photo => |ph| {
                    const i = (@as(usize, y) * ph.width + x) * 4;
                    const q = ph.pixels[i..][0..4];
                    if (q[3] < 128) return null;
                    return .{ .r = q[0], .g = q[1], .b = q[2], .a = 255 };
                },
                .bits => |b| {
                    const stride = (b.w + 7) / 8;
                    const on = (b.bits[y * stride + x / 8] >> @intCast(x % 8)) & 1 == 1;
                    return if (on) b.fg else b.bg;
                },
            }
        }
    };

    /// The pixels of an image, as one box for each run of a color in a
    /// row. A clear pixel has no box.
    fn pixels(p: *Pen, o: [2]f64, px: f64, wd: u32, ht: u32, src: Src) !void {
        var last: ?geom.Color = null;
        var y: u32 = 0;
        while (y < ht) : (y += 1) {
            var x: u32 = 0;
            while (x < wd) {
                const c = src.at(x, y);
                var e = x + 1;
                while (e < wd and std.meta.eql(src.at(e, y), c)) e += 1;
                if (c) |cc| {
                    if (last == null or !std.meta.eql(last.?, cc)) {
                        try p.color(cc, null);
                        last = cc;
                    }
                    try p.out.pt(o[0] + @as(f64, @floatFromInt(x)) * px, o[1] + @as(f64, @floatFromInt(y)) * px);
                    try p.out.pt(@as(f64, @floatFromInt(e - x)) * px, px);
                    try p.out.put("rectfill\n");
                }
                x = e;
            }
        }
    }

    /// A text item: each line of the layout of ztk, in a PostScript font
    /// at the size of the font in pixels, placed by the justification.
    fn text(p: *Pen, item_: *ItemT, col: painter.Colors) !void {
        const w = p.w;
        const a = &item_.style.attr;
        const c = item_.coords();
        if (c.len < 2 or a.text.len == 0) return;
        const styled = a.spans.len > 0;
        if (col.fill == null and !styled) return;
        if (!styled) {
            try p.font(canvas.itemFontDesc(w, item_), a.font, col.fill.?, p.optText(item_, "-fill"));
        }
        if (a.along.len > 0) {
            // Each cluster in its own space on the path (ztk#1260), in the
            // font and the color of its span.
            var us = (try alongexport.Units.onPage(w, item_, col)) orelse return;
            defer us.deinit(w.app.gpa);
            var last: ?*const spans.Piece = null;
            while (try us.next(w.app.gpa)) |u| {
                if (u.piece) |s| if (last != s) {
                    last = s;
                    const fd = @import("../fontcmd.zig").parse(w.app, s.font, w.style.font) orelse w.style.font;
                    try p.font(fd, s.font, u.color, s.fill orelse p.optText(item_, "-fill"));
                };
                try p.out.put("gsave [");
                for (u.m) |v| {
                    try p.out.n(v);
                    try p.out.put(" ");
                }
                try p.out.put("] concat ");
                if (u.str.len > 0) {
                    try p.out.str(u.str);
                    try p.out.put(" ");
                    try p.out.pt(0, u.y);
                    try p.out.put("0.5 ztkShow ");
                }
                if (u.underline) {
                    try p.out.pt(-u.half, u.y + 1);
                    try p.out.pt(2 * u.half, 1);
                    try p.out.put("rectfill ");
                }
                try p.out.put("grestore\n");
            }
            return;
        }
        const turned = a.angle != 0;
        if (turned) {
            try p.out.put("gsave ");
            try p.out.pt(c[0], c[1]);
            try p.out.put("translate ");
            try p.out.n(-a.angle);
            try p.out.put(" rotate ");
            try p.out.pt(-c[0], -c[1]);
            try p.out.put("translate\n");
        }
        const part: f64 = switch (a.justify) {
            .left => 0,
            .center => 0.5,
            .right => 1,
        };
        if (styled) {
            for (try spans.pieces(w, item_)) |s| {
                // Each span of each line, at its left edge.
                const c1 = painter.spanColor(w, item_, col, s.look) orelse continue;
                const fd = @import("../fontcmd.zig").parse(w.app, s.font, w.style.font) orelse w.style.font;
                try p.font(fd, s.font, c1, s.fill orelse p.optText(item_, "-fill"));
                try p.out.str(s.text);
                try p.out.put(" ");
                try p.out.pt(s.x, s.baseline);
                try p.out.put("0 ztkShow\n");
                if (s.look.underline) {
                    try p.out.pt(s.x, s.baseline + 1);
                    try p.out.pt(s.width, 1);
                    try p.out.put("rectfill\n");
                }
            }
        } else for ((try canvas.textLines(w, item_)).lines) |ln| {
            try p.out.str(ln.text);
            try p.out.put(" ");
            try p.out.pt(ln.x + ln.width * part, ln.baseline);
            try p.out.n(part);
            try p.out.put(" ztkShow\n");
        }
        if (turned) try p.out.put("grestore\n");
    }

    /// Sets the font of a text, by `-fontmap` or by a guess, and its color.
    fn font(p: *Pen, fd: font_mod.FontDesc, name: []const u8, c: geom.Color, c_text: ?[]const u8) !void {
        const w = p.w;
        var ps_name: []const u8 = guessFontOf(w.app, fd);
        var size: f64 = fd.size;
        if (p.o.fontmap) |var_name| {
            const key = try std.fmt.allocPrint(p.it.alloc(), "{s}({s})", .{ var_name, name });
            if (p.it.getVarQuiet(key) catch null) |v| {
                const l = try p.it.list(v);
                if (l.len == 2) {
                    ps_name = try p.it.alloc().dupe(u8, try p.it.str(l[0]));
                    size = (std.fmt.parseFloat(f64, try p.it.str(l[1])) catch size / w.app.scaling) * w.app.scaling;
                }
            }
        }
        try p.out.noteFont(ps_name);
        try p.color(c, c_text);
        try p.out.n(size);
        try p.out.print(" /{s} ztkFont\n", .{ps_name});
    }
};

/// The families of the standard PostScript fonts besides Courier, Times,
/// and Helvetica, as the family of a font names them in lower case with
/// no space (an `itc` before the name counts too), with their names for
/// regular, bold, italic, and bold italic. A printer has these fonts, so
/// the PostScript of a canvas names them as in Tk, also when the screen
/// shows another family in their place.
const ps_families = [_]struct { key: []const u8, names: [4][]const u8 }{
    .{ .key = "avantgarde", .names = .{ "AvantGarde-Book", "AvantGarde-Demi", "AvantGarde-BookOblique", "AvantGarde-DemiOblique" } },
    .{ .key = "bookman", .names = .{ "Bookman-Light", "Bookman-Demi", "Bookman-LightItalic", "Bookman-DemiItalic" } },
    .{ .key = "newcenturyschoolbook", .names = .{ "NewCenturySchlbk-Roman", "NewCenturySchlbk-Bold", "NewCenturySchlbk-Italic", "NewCenturySchlbk-BoldItalic" } },
    .{ .key = "palatino", .names = .{ "Palatino-Roman", "Palatino-Bold", "Palatino-Italic", "Palatino-BoldItalic" } },
    .{ .key = "symbol", .names = .{ "Symbol", "Symbol", "Symbol", "Symbol" } },
    .{ .key = "zapfchancery", .names = .{ "ZapfChancery-MediumItalic", "ZapfChancery-MediumItalic", "ZapfChancery-MediumItalic", "ZapfChancery-MediumItalic" } },
    .{ .key = "zapfdingbats", .names = .{ "ZapfDingbats", "ZapfDingbats", "ZapfDingbats", "ZapfDingbats" } },
};

/// A standard PostScript font for a font of ztk: a family of
/// `ps_families` by its name, Courier for a fixed family, Times for a
/// serif family, else Helvetica, with the weight and the slant.
/// The PostScript name of `guessFont`, with the names of Tk on Windows
/// for the windowing system win32: there Symbol takes the suffix of its
/// weight and slant, as other families do (font-21.60).
pub fn guessFontOf(app: *@import("../app.zig").App, fd: @import("../text/font.zig").FontDesc) []const u8 {
    const name = guessFont(fd);
    if (!std.mem.eql(u8, name, "Symbol") or !std.mem.eql(u8, @import("../wm.zig").windowingOf(app), "win32")) return name;
    const bold = fd.weight >= 600;
    return if (bold and fd.italic) "Symbol-BoldItalic" else if (bold) "Symbol-Bold" else if (fd.italic) "Symbol-Italic" else "Symbol";
}

pub fn guessFont(fd: @import("../text/font.zig").FontDesc) []const u8 {
    var low: [64]u8 = undefined;
    const fam = std.ascii.lowerString(low[0..@min(fd.family.len, low.len)], fd.family[0..@min(fd.family.len, low.len)]);
    const bold = fd.weight >= 600;
    const it = fd.italic;
    const has = struct {
        fn f(s: []const u8, subs: []const []const u8) bool {
            for (subs) |x| if (std.mem.indexOf(u8, s, x) != null) return true;
            return false;
        }
    }.f;
    var key_buf: [64]u8 = undefined;
    var key_len: usize = 0;
    for (fam) |ch| if (ch != ' ' and key_len < key_buf.len) {
        key_buf[key_len] = ch;
        key_len += 1;
    };
    var key = key_buf[0..key_len];
    if (std.mem.startsWith(u8, key, "itc")) key = key[3..];
    for (ps_families) |f| if (std.mem.eql(u8, key, f.key)) {
        return f.names[@as(usize, @intFromBool(bold)) + 2 * @as(usize, @intFromBool(it))];
    };
    if (has(fam, &.{ "courier", "mono", "consol", "menlo", "fixed", "typewriter" })) {
        return if (bold and it) "Courier-BoldOblique" else if (bold) "Courier-Bold" else if (it) "Courier-Oblique" else "Courier";
    }
    if (has(fam, &.{ "times", "georgia", "roman", "cambria", "garamond" }) or (has(fam, &.{"serif"}) and !has(fam, &.{"sans"}))) {
        return if (bold and it) "Times-BoldItalic" else if (bold) "Times-Bold" else if (it) "Times-Italic" else "Times-Roman";
    }
    return if (bold and it) "Helvetica-BoldOblique" else if (bold) "Helvetica-Bold" else if (it) "Helvetica-Oblique" else "Helvetica";
}
