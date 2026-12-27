//! The chart widget (`ztk::chart`, ztk#2377): bars and lines over one
//! category axis and one value axis, with a title and a legend.
//!
//! The data is a list of series. Each series has a name, a kind (bar or
//! line), its values (NaN for a gap), a label, an optional color, and a
//! dash flag. The functions `seriesAdd`, `seriesSet`, `seriesDelete`, and
//! `seriesNames` change and read the list; the Zig API (src/api/) calls
//! them, and the subcommand `series` of Tcl is a thin wrap of them.
//!
//! Layout, at each paint, from the box of the widget:
//!
//! 1. The title gets one line at the top, and the legend one line at
//!    the bottom (or a column at the right) when there are 2 or more
//!    series.
//! 2. The value axis gets nice ticks (`scale.ticks`) over the values of
//!    each series, with about one tick for each 40 pixels of height, and
//!    its labels take the width of the widest label at the left.
//! 3. The category labels take one line below the plot. Each category
//!    has one slot. The bars of a slot share 70% of its width, with a
//!    2 pixel gap between them, and have round ends of 4 pixels at the
//!    end away from zero. A line joins the centers of the slots, 2
//!    pixels wide, and breaks at a gap.
//!
//! Colors: the text is the foreground of the style, the grid is the
//! foreground at a low alpha, and the series take the 8 colors of a
//! palette in a fixed order, its dark steps on a dark background.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../../base/geom.zig");
const widget = @import("../../widget.zig");
const options = @import("../../options.zig");
const paint = @import("../../paint.zig");
const scene = @import("../../scene.zig");
const anim = @import("../../anim.zig");
const draw = @import("../../draw/draw.zig");
const scale = @import("scale.zig");
const App = @import("../../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

pub const kinds = [_][]const u8{ "bar", "line" };
pub const Kind = enum { bar, line };
pub const legends = [_][]const u8{ "bottom", "top", "right", "none" };
pub const yformats = [_][]const u8{ "auto", "plain", "short", "percent" };

pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#ffffff", .from_style = true, .style_prop = .background },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-categories", .db_name = "categories", .db_class = "Categories", .type = .string, .allow_empty = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkDefaultFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#191919", .from_style = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "240" },
    .{ .name = "-legend", .db_name = "legend", .db_class = "Legend", .type = .word, .default = "bottom", .words = &legends },
    .{ .name = "-summary", .db_name = "summary", .db_class = "Summary", .type = .string, .allow_empty = true },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    .{ .name = "-title", .db_name = "title", .db_class = "Title", .type = .string, .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "360" },
    .{ .name = "-yformat", .db_name = "yFormat", .db_class = "YFormat", .type = .word, .default = "auto", .words = &yformats },
    .{ .name = "-ymax", .db_name = "yMax", .db_class = "YMax", .type = .string, .allow_empty = true },
    .{ .name = "-ymin", .db_name = "yMin", .db_class = "YMin", .type = .string, .allow_empty = true },
};

pub const Series = struct {
    name: []u8,
    kind: Kind = .bar,
    values: []f64 = &.{},
    label: []u8 = &.{},
    color: ?geom.Color = null,
    dash: bool = false,
};

pub const Data = struct {
    series: std.ArrayListUnmanaged(Series) = .empty,
};

pub const class: widget.Class = .{
    .command = "ztk::chart",
    .tk_class = "Chart",
    .role = "image",
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .measure = measure,
    .paint = paintChart,
    .subcommand = subcommand,
    .extra_subcommands = &.{"series"},
};

pub fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn freeSeries(gpa: std.mem.Allocator, s: *Series) void {
    gpa.free(s.name);
    gpa.free(s.values);
    gpa.free(s.label);
}

fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = dataOf(w);
    for (d.series.items) |*s| freeSeries(gpa, s);
    d.series.deinit(gpa);
    gpa.destroy(d);
    w.data = null;
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    _ = changed;
    w.invalidate(.{ .measure = true, .layout = true, .paint = true });
}

fn measure(w: *Widget) geom.Size {
    const pw = options.get(w, "-width").value;
    const ph = options.get(w, "-height").value;
    return .{ .w = if (pw == .pixels) pw.pixels else 360, .h = if (ph == .pixels) ph.pixels else 240 };
}

// ---- The functions of the API ------------------------------------------

pub const SeriesOptions = struct {
    kind: ?Kind = null,
    values: ?[]const f64 = null,
    label: ?[]const u8 = null,
    /// An empty color gives back the color of the palette.
    color: ?union(enum) { palette, rgb: geom.Color } = null,
    dash: ?bool = null,
};

pub fn find(w: *const Widget, name: []const u8) ?usize {
    for (dataOf(w).series.items, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return i;
    return null;
}

/// Adds a series at the end. Fails when the name is in use.
pub fn seriesAdd(w: *Widget, name: []const u8, o: SeriesOptions) error{ OutOfMemory, Exists }!void {
    if (find(w, name) != null) return error.Exists;
    const gpa = w.app.gpa;
    const d = dataOf(w);
    try d.series.append(gpa, .{ .name = try gpa.dupe(u8, name) });
    errdefer {
        var s = d.series.pop().?;
        freeSeries(gpa, &s);
    }
    seriesSet(w, name, o) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else unreachable;
}

/// Changes the given fields of a series.
pub fn seriesSet(w: *Widget, name: []const u8, o: SeriesOptions) error{ OutOfMemory, NotFound }!void {
    const i = find(w, name) orelse return error.NotFound;
    const gpa = w.app.gpa;
    const s = &dataOf(w).series.items[i];
    if (o.values) |v| {
        const nv = try gpa.dupe(f64, v);
        gpa.free(s.values);
        s.values = nv;
    }
    if (o.label) |l| {
        const nl = try gpa.dupe(u8, l);
        gpa.free(s.label);
        s.label = nl;
    }
    if (o.kind) |k| s.kind = k;
    if (o.dash) |x| s.dash = x;
    if (o.color) |c| s.color = switch (c) {
        .palette => null,
        .rgb => |x| x,
    };
    w.invalidate(.{ .paint = true });
}

pub fn seriesDelete(w: *Widget, name: []const u8) error{NotFound}!void {
    const i = find(w, name) orelse return error.NotFound;
    const d = dataOf(w);
    var s = d.series.orderedRemove(i);
    freeSeries(w.app.gpa, &s);
    w.invalidate(.{ .paint = true });
}

/// The names of the series in their order, in a list of `a`.
pub fn seriesNames(w: *const Widget, a: std.mem.Allocator) ![]const []const u8 {
    const items = dataOf(w).series.items;
    const out = try a.alloc([]const u8, items.len);
    for (items, out) |s, *o| o.* = s.name;
    return out;
}

// ---- Native calls (src/api/widgets/chart.zig) ----

/// The errors of the native calls. The names of the calls start with
/// a verb and the word series, so they do not shadow a local name.
pub const Error = error{
    OutOfMemory,
    /// The widget is not a chart.
    NotAChart,
    /// No series has the name.
    NoSeries,
    /// A series has the name.
    SeriesExists,
    /// A value is not a number, or a color is not a color.
    BadValue,
};

/// A series for `add` and `configure`. An empty string, or a null, keeps
/// the value: a new series is a bar series with no values, no label, the
/// color of the palette, and a solid line.
pub const SeriesSpec = struct {
    name: []const u8 = "",
    kind: ?Kind = null,
    /// A Tcl list of numbers, with an empty word for a gap.
    values: ?[]const u8 = null,
    label: ?[]const u8 = null,
    /// A color of Tk, or an empty string for the color of the palette.
    color: ?[]const u8 = null,
    /// 1 for a dashed line, 0 for a solid line.
    dash: ?i64 = null,
};

/// The name of a series.
pub const SeriesName = struct { name: []const u8 = "" };

fn check(w: *Widget) Error!void {
    if (w.class != &class) return error.NotAChart;
}

fn specOptions(w: *Widget, sp: SeriesSpec) Error!SeriesOptions {
    var o: SeriesOptions = .{ .kind = sp.kind, .label = sp.label };
    if (sp.dash) |x| o.dash = x != 0;
    if (sp.color) |c| o.color = if (c.len == 0) .palette else .{ .rgb = geom.Color.parseTk(c) orelse return error.BadValue };
    if (sp.values) |text| {
        const it = w.app.it;
        const items = it.list(.{ .str = text }) catch return error.BadValue;
        const out = try it.alloc().alloc(f64, items.len);
        for (items, out) |x, *f| {
            const v = std.mem.trim(u8, it.str(x) catch return error.BadValue, " ");
            f.* = if (v.len == 0) std.math.nan(f64) else parse(v) orelse return error.BadValue;
        }
        o.values = out;
    }
    return o;
}

/// Adds the series `sp` at the end.
pub fn addSeries(w: *Widget, sp: SeriesSpec) Error!void {
    try check(w);
    const o = try specOptions(w, sp);
    seriesAdd(w, sp.name, o) catch |e| return switch (e) {
        error.Exists => error.SeriesExists,
        error.OutOfMemory => error.OutOfMemory,
    };
}

/// Changes the fields of the series `sp.name` that `sp` gives.
pub fn setSeries(w: *Widget, sp: SeriesSpec) Error!void {
    try check(w);
    const o = try specOptions(w, sp);
    seriesSet(w, sp.name, o) catch |e| return switch (e) {
        error.NotFound => error.NoSeries,
        error.OutOfMemory => error.OutOfMemory,
    };
}

/// Deletes the series `s.name`.
pub fn deleteSeries(w: *Widget, s: SeriesName) Error!void {
    try check(w);
    seriesDelete(w, s.name) catch return error.NoSeries;
}

/// The count of the series.
pub fn seriesCount(w: *Widget) Error!usize {
    try check(w);
    return dataOf(w).series.items.len;
}

/// The name of the series at `index`, from 0. Valid until the series
/// changes.
pub fn seriesName(w: *Widget, index: usize) Error![]const u8 {
    try check(w);
    const items = dataOf(w).series.items;
    if (index >= items.len) return error.NoSeries;
    return items[index].name;
}

// ---- Tcl ---------------------------------------------------------------

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    if (!std.mem.eql(u8, sub, "series")) return null;
    const usage = "wrong # args: should be \"{s} series add|configure|cget|delete|names ?name? ?-option value ...?\"";
    if (argv.len < 3) return options.failCode(it, "TCL WRONGARGS", null, usage, .{w.path});
    const op = try it.str(argv[2]);
    if (std.mem.eql(u8, op, "names")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} series names\"", .{w.path});
        const a = it.alloc();
        const names = seriesNames(w, a) catch return error.OutOfMemory;
        const vs = try a.alloc(Value, names.len);
        for (names, vs) |n, *v| v.* = .{ .str = n };
        return try ztcl.value.newList(a, vs);
    }
    if (std.mem.eql(u8, op, "delete") and argv.len != 4) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} series delete name\"", .{w.path});
    if (argv.len < 4) return options.failCode(it, "TCL WRONGARGS", null, usage, .{w.path});
    const name = try it.str(argv[3]);
    if (std.mem.eql(u8, op, "delete")) {
        seriesDelete(w, name) catch return options.failCode(it, "TK LOOKUP SERIES", name, "no series \"{s}\"", .{name});
        return Value.empty;
    }
    if (std.mem.eql(u8, op, "cget")) {
        if (argv.len != 5) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} series cget name option\"", .{w.path});
        const i = find(w, name) orelse return options.failCode(it, "TK LOOKUP SERIES", name, "no series \"{s}\"", .{name});
        return try seriesCget(it, &dataOf(w).series.items[i], try it.str(argv[4]));
    }
    const adding = std.mem.eql(u8, op, "add");
    if (!adding and !std.mem.eql(u8, op, "configure")) return options.failCode(it, "TCL LOOKUP INDEX operation", op, "bad series operation \"{s}\": must be add, cget, configure, delete, or names", .{op});
    if ((argv.len - 4) % 2 != 0) return options.failCode(it, "TK VALUE_MISSING", null, "value for \"{s}\" missing", .{try it.str(argv[argv.len - 1])});
    var o: SeriesOptions = .{};
    var i: usize = 4;
    while (i < argv.len) : (i += 2) try parseOption(it, &o, try it.str(argv[i]), argv[i + 1]);
    if (adding) {
        seriesAdd(w, name, o) catch |e| return switch (e) {
            error.Exists => options.failCode(it, "TK SERIES EXISTS", name, "series \"{s}\" exists", .{name}),
            else => error.OutOfMemory,
        };
    } else {
        seriesSet(w, name, o) catch |e| return switch (e) {
            error.NotFound => options.failCode(it, "TK LOOKUP SERIES", name, "no series \"{s}\"", .{name}),
            else => error.OutOfMemory,
        };
    }
    return Value.empty;
}

fn parseOption(it: *ztcl.Interp, o: *SeriesOptions, opt: []const u8, v: Value) ztcl.Error!void {
    const eql = std.mem.eql;
    if (eql(u8, opt, "-kind")) {
        const s = try it.str(v);
        for (kinds, 0..) |k, j| if (eql(u8, k, s)) {
            o.kind = @fromBackingInt(@intCast(j));
            return;
        };
        return options.failCode(it, "TCL LOOKUP INDEX kind", s, "bad kind \"{s}\": must be bar or line", .{s});
    }
    if (eql(u8, opt, "-values")) {
        const items = try it.list(v);
        const a = it.alloc();
        const out = try a.alloc(f64, items.len);
        for (items, out) |x, *f| {
            const s = std.mem.trim(u8, try it.str(x), " ");
            f.* = if (s.len == 0) std.math.nan(f64) else parse(s) orelse
                return options.failCode(it, "TCL VALUE NUMBER", null, "expected a number or \"\" but got \"{s}\"", .{s});
        }
        o.values = out;
        return;
    }
    if (eql(u8, opt, "-label")) {
        o.label = try it.str(v);
        return;
    }
    if (eql(u8, opt, "-color")) {
        const s = try it.str(v);
        if (s.len == 0) {
            o.color = .palette;
            return;
        }
        const c = geom.Color.parseTk(s) orelse return options.failCode(it, "TK LOOKUP COLOR", s, "unknown color name \"{s}\"", .{s});
        o.color = .{ .rgb = c };
        return;
    }
    if (eql(u8, opt, "-dash")) {
        const bs = try it.str(v);
        o.dash = options.parseBool(bs) orelse return options.failCode(it, "TCL VALUE NUMBER", null, "expected boolean value but got \"{s}\"", .{bs});
        return;
    }
    return options.failCode(it, "TK LOOKUP OPTION", opt, "unknown option \"{s}\": must be -color, -dash, -kind, -label, or -values", .{opt});
}

fn seriesCget(it: *ztcl.Interp, s: *const Series, opt: []const u8) ztcl.Error!Value {
    const eql = std.mem.eql;
    const a = it.alloc();
    if (eql(u8, opt, "-kind")) return .{ .str = kinds[@backingInt(s.kind)] };
    if (eql(u8, opt, "-label")) return .{ .str = try a.dupe(u8, s.label) };
    if (eql(u8, opt, "-dash")) return .{ .int = @intFromBool(s.dash) };
    if (eql(u8, opt, "-color")) {
        const c = s.color orelse return Value.empty;
        return .{ .str = try std.fmt.allocPrint(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ c.r, c.g, c.b }) };
    }
    if (eql(u8, opt, "-values")) {
        const vs = try a.alloc(Value, s.values.len);
        for (s.values, vs) |f, *v| v.* = if (std.math.isNan(f)) Value.empty else number(f);
        return try ztcl.value.newList(a, vs);
    }
    return options.failCode(it, "TK LOOKUP OPTION", opt, "unknown option \"{s}\": must be -color, -dash, -kind, -label, or -values", .{opt});
}

// ---- Paint -------------------------------------------------------------

/// The 8 colors by day and by night. Neighbors and the first five differ
/// in lightness too, so a person who does not see red and green can tell
/// them apart. Each has a contrast of 3 to 1 with its background. The test
/// below computes both.
const light_palette = [8]u24{ 0x127df3, 0xbd3c10, 0x0a9970, 0xba7a03, 0xd455bb, 0x047411, 0x7048d7, 0xf44462 };
const dark_palette = [8]u24{ 0x62a7fa, 0xb85014, 0x48d1ae, 0xfab025, 0xd1178c, 0x2aaa03, 0x7464be, 0xff6b77 };

fn rgb(x: u24) geom.Color {
    return .{ .r = @truncate(x >> 16), .g = @truncate(x >> 8), .b = @truncate(x) };
}

fn isDark(c: geom.Color) bool {
    const l = 0.2126 * @as(f32, @floatFromInt(c.r)) + 0.7152 * @as(f32, @floatFromInt(c.g)) + 0.0722 * @as(f32, @floatFromInt(c.b));
    return c.a > 0 and l < 128;
}

/// The color of series `i`: its own, else the palette in order.
pub fn seriesColor(s: *const Series, i: usize, dark: bool) geom.Color {
    if (s.color) |c| return c;
    return rgb((if (dark) dark_palette else light_palette)[i % 8]);
}

fn colorF(c: geom.Color) [4]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
}

/// One part of a line series between two gaps: a line, or a dot for a
/// value that stands alone.
fn linePart(b: *scene.Builder, pts: []const [2]f64, c: geom.Color, dash: bool) !void {
    if (pts.len != 1) return strokeLine(b, pts, c, dash);
    try b.box(.{ .x = @intFromFloat(pts[0][0] - 3), .y = @intFromFloat(pts[0][1] - 3), .w = 6, .h = 6 }, .{ .fill = c, .radii = .{ 3, 3, 3, 3 } });
}

/// Strokes a polyline of logical points, 2 pixels wide.
fn strokeLine(b: *scene.Builder, pts: []const [2]f64, c: geom.Color, dash: bool) !void {
    if (pts.len < 2) return;
    const gpa = b.gpa;
    var p: draw.Path = .{};
    defer p.deinit(gpa);
    const ox: f64 = @floatFromInt(b.off.x);
    const oy: f64 = @floatFromInt(b.off.y);
    const sc: f64 = b.scale;
    if (dash) {
        // Dashes of 6 and gaps of 4 logical pixels along the line.
        var on = true;
        var left: f64 = 6;
        try p.moveTo(gpa, (pts[0][0] + ox) * sc, (pts[0][1] + oy) * sc);
        for (pts[0 .. pts.len - 1], pts[1..]) |a, z| {
            var x = a[0];
            var y = a[1];
            var rest = std.math.hypot(z[0] - x, z[1] - y);
            while (rest > 0) {
                const step = @min(rest, left);
                const t = step / rest;
                x += (z[0] - x) * t;
                y += (z[1] - y) * t;
                rest -= step;
                left -= step;
                if (on) try p.lineTo(gpa, (x + ox) * sc, (y + oy) * sc) else try p.moveTo(gpa, (x + ox) * sc, (y + oy) * sc);
                if (left <= 0) {
                    on = !on;
                    left = if (on) 6 else 4;
                }
            }
        }
    } else {
        try p.moveTo(gpa, (pts[0][0] + ox) * sc, (pts[0][1] + oy) * sc);
        for (pts[1..]) |q| try p.lineTo(gpa, (q[0] + ox) * sc, (q[1] + oy) * sc);
    }
    const wd: f32 = @floatCast(2 * sc);
    var m: draw.Mesh = .{};
    defer m.deinit(gpa);
    try draw.stroke(gpa, &p, 0.25, 1, .{ .width_px = wd, .cap = .round, .join = .round }, &m);
    try b.meshDevice(&m, colorF(c), 1, wd / 2, b.clip);
}

/// A value of a series as Tcl reads it, with all of its digits.
fn number(f: f64) Value {
    return if (f == @round(f) and @abs(f) < 1e15) .{ .int = @intFromFloat(f) } else .{ .double = f };
}

fn fmtValue(v: f64, f: usize, step: f64, buf: []u8) []const u8 {
    return switch (f) {
        1 => scale.plain(v, buf),
        2 => scale.short(v, buf),
        3 => blk: {
            const s = scale.plain(v * 100, buf[0 .. buf.len - 1]);
            buf[s.len] = '%';
            break :blk buf[0 .. s.len + 1];
        },
        else => if (step >= 1000) scale.short(v, buf) else scale.plain(v, buf),
    };
}

fn wordOf(w: *const Widget, comptime name: []const u8) usize {
    const v = options.get(w, name).value;
    return if (v == .word) v.word else 0;
}

/// The finite number of `s`, or null.
fn parse(s: []const u8) ?f64 {
    const v = std.fmt.parseFloat(f64, s) catch return null;
    return if (std.math.isFinite(v)) v else null;
}

fn numOpt(w: *const Widget, comptime name: []const u8) ?f64 {
    const s = std.mem.trim(u8, options.get(w, name).text, " ");
    if (s.len == 0) return null;
    return parse(s);
}

fn paintChart(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const box = paint.contentRect(w, st);
    const d = dataOf(w);
    const dark = isDark(st.background);
    var fg = st.color;
    var grid = fg;
    grid.a = 40;
    const line_h = paint.textSize(app, "Ag", st.font).h;
    var r = box;
    r.x += 8;
    r.w -= 16;
    r.y += 6;
    r.h -= 12;

    const title = options.get(w, "-title").text;
    if (title.len > 0) {
        // Heavier than the labels of the axes, so the eye finds it first.
        var bold = st.*;
        bold.font.weight = @max(bold.font.weight, 600);
        try paint.label(w, b, .{ .x = r.x, .y = r.y, .w = r.w, .h = line_h }, title, &bold, .w, .left);
        r.y += line_h + 6;
        r.h -= line_h + 6;
    }

    // The legend, for 2 or more series.
    const legend = if (d.series.items.len >= 2) wordOf(w, "-legend") else 3;
    if (legend == 0 or legend == 1) {
        const ly = if (legend == 0) r.y + r.h - line_h else r.y;
        var x = r.x;
        for (d.series.items, 0..) |*s, i| {
            const name = if (s.label.len > 0) s.label else s.name;
            try swatch(b, s, i, dark, x, ly + @divTrunc(line_h, 2));
            x += 16;
            const tw = paint.textSize(app, name, st.font).w;
            try paint.label(w, b, .{ .x = x, .y = ly, .w = tw, .h = line_h }, name, st, .w, .left);
            x += tw + 14;
        }
        if (legend == 0) r.h -= line_h + 6 else {
            r.y += line_h + 6;
            r.h -= line_h + 6;
        }
    } else if (legend == 2) {
        var lw: i32 = 0;
        for (d.series.items) |s| lw = @max(lw, paint.textSize(app, if (s.label.len > 0) s.label else s.name, st.font).w);
        lw += 16;
        var y = r.y;
        for (d.series.items, 0..) |*s, i| {
            const name = if (s.label.len > 0) s.label else s.name;
            try swatch(b, s, i, dark, r.x + r.w - lw, y + @divTrunc(line_h, 2));
            try paint.label(w, b, .{ .x = r.x + r.w - lw + 16, .y = y, .w = lw - 16, .h = line_h }, name, st, .w, .left);
            y += line_h + 4;
        }
        r.w -= lw + 12;
    }

    // The value axis.
    var lo: f64 = std.math.inf(f64);
    var hi: f64 = -std.math.inf(f64);
    var most: usize = 0;
    for (d.series.items) |s| {
        most = @max(most, s.values.len);
        for (s.values) |v| if (!std.math.isNan(v)) {
            lo = @min(lo, v);
            hi = @max(hi, v);
        };
    }
    if (lo > hi) {
        lo = 0;
        hi = 1;
    }
    // A bar starts at zero.
    for (d.series.items) |s| if (s.kind == .bar) {
        lo = @min(lo, 0);
        hi = @max(hi, 0);
    };
    const plot_h0 = r.h - line_h - 4;
    const ax = scale.axis(lo, hi, numOpt(w, "-ymin"), numOpt(w, "-ymax"), @intCast(@max(@divTrunc(plot_h0, 40), 2)));
    const ticks = ax.ticks;
    lo = ax.lo;
    hi = ax.hi;
    const yf = wordOf(w, "-yformat");
    var buf: [64]u8 = undefined;
    var axis_w: i32 = 0;
    for (0..ticks.count()) |i| axis_w = @max(axis_w, paint.textSize(app, fmtValue(ticks.at(i), yf, ticks.step, &buf), st.font).w);
    const plot: geom.Rect = .{ .x = r.x + axis_w + 6, .y = r.y + @divTrunc(line_h, 2), .w = r.w - axis_w - 6, .h = plot_h0 - @divTrunc(line_h, 2) };
    if (plot.w <= 4 or plot.h <= 4) return;
    const span = hi - lo;
    const ph: f64 = @floatFromInt(plot.h);
    const yOf = struct {
        fn f(v: f64, p: geom.Rect, l: f64, sp: f64, h: f64) f64 {
            return @as(f64, @floatFromInt(p.y)) + h - (v - l) / sp * h;
        }
    }.f;
    for (0..ticks.count()) |i| {
        const v = ticks.at(i);
        if (v < lo - ticks.step * 1e-6 or v > hi + ticks.step * 1e-6) continue;
        const y: i32 = @intFromFloat(@round(yOf(v, plot, lo, span, ph)));
        try b.box(.{ .x = plot.x, .y = y, .w = plot.w, .h = 1 }, .{ .fill = grid });
        const s = fmtValue(v, yf, ticks.step, &buf);
        try paint.label(w, b, .{ .x = r.x, .y = y - @divTrunc(line_h, 2), .w = axis_w, .h = line_h }, s, st, .e, .right);
    }

    // The category axis.
    const cats = try it_list(app, options.get(w, "-categories").text);
    const n = @max(most, cats.len);
    if (n == 0) return;
    const slot = @as(f64, @floatFromInt(plot.w)) / @as(f64, @floatFromInt(n));
    var every: usize = 1;
    var widest: i32 = 0;
    for (cats) |c| widest = @max(widest, paint.textSize(app, c, st.font).w);
    while (@as(f64, @floatFromInt(every)) * slot < @as(f64, @floatFromInt(widest + 8))) every += 1;
    for (cats, 0..) |c, i| {
        if (i % every != 0) continue;
        const cx: i32 = plot.x + @as(i32, @intFromFloat(slot * (@as(f64, @floatFromInt(i)) + 0.5)));
        const tw = paint.textSize(app, c, st.font).w;
        try paint.label(w, b, .{ .x = cx - @divTrunc(tw, 2), .y = plot.y + plot.h + 4, .w = tw, .h = line_h }, c, st, .n, .center);
    }

    // The bars.
    var nbars: usize = 0;
    for (d.series.items) |s| if (s.kind == .bar) {
        nbars += 1;
    };
    const zero_y = yOf(std.math.clamp(0, lo, hi), plot, lo, span, ph);
    if (nbars > 0) {
        const group = slot * 0.7;
        const gap: f64 = if (nbars > 1) 2 else 0;
        const bw = @max((group - gap * @as(f64, @floatFromInt(nbars - 1))) / @as(f64, @floatFromInt(nbars)), 1);
        var k: usize = 0;
        for (d.series.items, 0..) |*s, si| {
            if (s.kind != .bar) continue;
            const c = seriesColor(s, si, dark);
            for (s.values, 0..) |v, i| {
                if (std.math.isNan(v)) continue;
                const x0 = @as(f64, @floatFromInt(plot.x)) + slot * @as(f64, @floatFromInt(i)) + (slot - group) / 2 + @as(f64, @floatFromInt(k)) * (bw + gap);
                const vy = yOf(std.math.clamp(v, lo, hi), plot, lo, span, ph);
                const top = @min(vy, zero_y);
                const h = @abs(vy - zero_y);
                if (h < 0.5) continue;
                const rad: f32 = @floatCast(@min(4, @min(bw / 2, h)));
                const radii: [4]f32 = if (v >= 0) .{ rad, rad, 0, 0 } else .{ 0, 0, rad, rad };
                try b.box(.{
                    .x = @intFromFloat(@round(x0)),
                    .y = @intFromFloat(@round(top)),
                    .w = @max(@as(i32, @intFromFloat(@round(x0 + bw))) - @as(i32, @intFromFloat(@round(x0))), 1),
                    .h = @max(@as(i32, @intFromFloat(@round(top + h))) - @as(i32, @intFromFloat(@round(top))), 1),
                }, .{ .fill = c, .radii = radii });
            }
            k += 1;
        }
    }
    // The base line at zero.
    try b.box(.{ .x = plot.x, .y = @intFromFloat(@round(zero_y)), .w = plot.w, .h = 1 }, .{ .fill = fg });
    fg.a = 255;

    // The lines, in parts between the gaps.
    var pts: std.ArrayListUnmanaged([2]f64) = .empty;
    defer pts.deinit(b.gpa);
    for (d.series.items, 0..) |*s, si| {
        if (s.kind != .line) continue;
        const c = seriesColor(s, si, dark);
        pts.clearRetainingCapacity();
        for (s.values, 0..) |v, i| {
            if (std.math.isNan(v)) {
                try linePart(b, pts.items, c, s.dash);
                pts.clearRetainingCapacity();
                continue;
            }
            const x = @as(f64, @floatFromInt(plot.x)) + slot * (@as(f64, @floatFromInt(i)) + 0.5);
            try pts.append(b.gpa, .{ x, yOf(std.math.clamp(v, lo, hi), plot, lo, span, ph) });
        }
        try linePart(b, pts.items, c, s.dash);
    }
}

/// The key of a series in the legend: a square for a bar, a short line
/// for a line, two dashes for a dashed line, at the left middle point x, y.
fn swatch(b: *scene.Builder, s: *const Series, i: usize, dark: bool, x: i32, y: i32) !void {
    const c = seriesColor(s, i, dark);
    if (s.kind == .bar) {
        try b.box(.{ .x = x, .y = y - 5, .w = 10, .h = 10 }, .{ .fill = c, .radii = .{ 2, 2, 2, 2 } });
    } else if (s.dash) {
        // Two dashes: two lines can differ only in that.
        for ([_]i32{ 0, 7 }) |dx| try b.box(.{ .x = x + dx, .y = y - 1, .w = 5, .h = 2 }, .{ .fill = c });
    } else {
        try b.box(.{ .x = x, .y = y - 1, .w = 12, .h = 2 }, .{ .fill = c, .radii = .{ 1, 1, 1, 1 } });
    }
}

fn it_list(app: *App, text: []const u8) ![]const []const u8 {
    const it = app.it;
    const items = it.list(.{ .str = text }) catch return &.{};
    const a = it.alloc();
    const out = try a.alloc([]const u8, items.len);
    for (items, out) |x, *o| o.* = try it.str(x);
    return out;
}

pub fn register(app: *App) !void {
    try app.it.register("ztk::chart", widget.classCommand(&class));
    try app.classes.put(app.gpa, "ztk::chart", &class);
}

// The red, green, and blue of a color as light, from 0 to 1.
fn lightOf(x: u24) [3]f64 {
    var out: [3]f64 = undefined;
    for (&out, [_]u5{ 16, 8, 0 }) |*o, shift| {
        const v = @as(f64, @floatFromInt(x >> shift & 255)) / 255;
        o.* = if (v <= 0.04045) v / 12.92 else std.math.pow(f64, (v + 0.055) / 1.055, 2.4);
    }
    return out;
}

fn times(m: [3][3]f64, v: [3]f64) [3]f64 {
    var out: [3]f64 = undefined;
    for (&out, m) |*o, r| o.* = r[0] * v[0] + r[1] * v[1] + r[2] * v[2];
    return out;
}

// The place of a light in OKLab (Ottosson 2020), times 100.
fn oklab(v: [3]f64) [3]f64 {
    var lms = times(.{ .{ 0.4122214708, 0.5363325363, 0.0514459929 }, .{ 0.2119034982, 0.6806995451, 0.1073969566 }, .{ 0.0883024619, 0.2817188376, 0.6299787005 } }, v);
    for (&lms) |*c| c.* = std.math.cbrt(@max(c.*, 0)) * 100;
    return times(.{ .{ 0.2104542553, 0.7936177850, -0.0040720468 }, .{ 1.9779984951, -2.4285922050, 0.4505937099 }, .{ 0.0259040371, 0.7827717662, -0.8086757660 } }, lms);
}

test "chart: a person who does not see red and green can tell the colors apart (ztk#2377)" {
    // The two common kinds, full (Machado, Oliveira, and Fernandes 2009).
    const eyes = [_][3][3]f64{
        .{ .{ 0.152286, 1.052583, -0.204868 }, .{ 0.114503, 0.786281, 0.099216 }, .{ -0.003882, -0.048116, 1.051998 } },
        .{ .{ 0.367322, 0.860646, -0.227968 }, .{ 0.280085, 0.672501, 0.047413 }, .{ -0.011820, 0.042940, 0.968881 } },
    };
    for ([_][8]u24{ light_palette, dark_palette }, [_]u24{ 0xecebe6, 0x202020 }) |colors, ground| {
        const weights = [3][3]f64{ .{ 0.2126, 0.7152, 0.0722 }, .{ 0, 0, 0 }, .{ 0, 0, 0 } };
        const g = times(weights, lightOf(ground))[0] + 0.05;
        for (colors) |c| {
            const l = times(weights, lightOf(c))[0] + 0.05;
            try std.testing.expect(@max(l, g) / @min(l, g) > 2.95);
        }
        for (eyes) |eye| for (0..8) |i| for (i + 1..8) |k| {
            const a = oklab(times(eye, lightOf(colors[i])));
            const z = oklab(times(eye, lightOf(colors[k])));
            const far = @sqrt((a[0] - z[0]) * (a[0] - z[0]) + (a[1] - z[1]) * (a[1] - z[1]) + (a[2] - z[2]) * (a[2] - z[2]));
            // The first five, and neighbors, stand side by side most often.
            try std.testing.expect(far > @as(f64, if (k == i + 1 or k < 5) 8.5 else 5.8));
        };
    }
}
