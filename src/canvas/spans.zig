//! The styled spans of a text item of the canvas (ztk#1259, ticket D3 of
//! docs/dev/canvas-scene.md): the option `-spans`.
//!
//! The value is a list with one element for each span: the text, then
//! `font F`, `fill C`, `underline B`, and `baseline OFFSET` in any order.
//! The option `-text` has the joined text, so each index of the item
//! counts the characters of it. The item keeps the list as a text, and an
//! edit reads it, changes the text of the spans at the byte offsets of the
//! edit, and writes it again:
//!
//! - `insert` puts the new text in the span of the character before it, or
//!   in the first span at the start of the text.
//! - `remove` cuts the bytes out of each span that has a part of them.
//! - `compact` then drops each span with no text. When no span has text,
//!   the first one stays, so the next insert gets its style.
//!
//! `layout` makes the text cache of an item with spans. It breaks the text
//! into lines with the widths of the fonts of the spans, and shapes each
//! piece of a line that one span has. A piece starts where the piece
//! before it ends. In a line whose first strong character goes from right
//! to left, the pieces go from right to left too. The height of a line
//! holds the fonts of its pieces after their `baseline`. The run of the
//! line has the glyphs of each piece, so the index of a point, the caret,
//! and the selection work as in a line of one font. `Run.parts` has the
//! runs that paint, each one in its font.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const num = @import("../base/num.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const items = @import("items.zig");
const canvas = @import("canvas.zig");
const extent = @import("extent.zig");
const Widget = @import("../widget.zig").Widget;
const ItemT = canvas.ItemT;
const TextCache = canvas.TextCache;
const Allocator = std.mem.Allocator;

/// A span: its text and the text of each option that the script gave.
pub const Span = struct {
    text: []const u8,
    font: ?[]const u8 = null,
    fill: ?[]const u8 = null,
    underline: ?[]const u8 = null,
    baseline: ?[]const u8 = null,

    /// The place of the text of the option `name`.
    fn slot(s: *Span, name: []const u8) ?*?[]const u8 {
        inline for (.{ "font", "fill", "underline", "baseline" }) |n| {
            if (std.mem.eql(u8, name, n)) return &@field(s, n);
        }
        return null;
    }
};

pub const Error = error{ BadSpans, OutOfMemory };

fn words(a: Allocator, text: []const u8) Error![]const ztcl.Value {
    return ztcl.value.parseList(a, text) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.BadSpans,
    };
}

/// Reads the value of `-spans`, in `a`. The message of an error goes to
/// `msg`, which can be a text of `buf`.
pub fn parse(a: Allocator, text: []const u8, scaling: f64, msg: *[]const u8, buf: []u8) Error![]Span {
    const list = words(a, text) catch |e| {
        msg.* = std.fmt.bufPrint(buf, "bad spans \"{s}\": must be a list of spans", .{text}) catch "bad spans";
        return e;
    };
    const out = try a.alloc(Span, list.len);
    for (list, out) |v, *s| {
        const kv: []const ztcl.Value = words(a, v.str) catch |e| if (e == error.OutOfMemory) return e else &.{};
        if (kv.len % 2 != 1) {
            msg.* = std.fmt.bufPrint(buf, "bad span \"{s}\": must be a text and a list of options and values", .{v.str}) catch "bad span";
            return error.BadSpans;
        }
        s.* = .{ .text = kv[0].str };
        var k: usize = 1;
        while (k < kv.len) : (k += 2) {
            const place = s.slot(kv[k].str) orelse {
                msg.* = std.fmt.bufPrint(buf, "bad span option \"{s}\": must be baseline, fill, font, or underline", .{kv[k].str}) catch "bad span option";
                return error.BadSpans;
            };
            place.* = kv[k + 1].str;
        }
        if (check(s, scaling, buf)) |m| {
            msg.* = m;
            return error.BadSpans;
        }
    }
    return out;
}

/// The message for a bad value of an option of a span, or null.
fn check(s: *const Span, scaling: f64, buf: []u8) ?[]const u8 {
    if (s.font) |t| if (std.mem.trim(u8, t, " \t").len == 0)
        return std.fmt.bufPrint(buf, "font \"{s}\" doesn't exist", .{t}) catch "bad font";
    if (s.fill) |t| if (t.len > 0 and geom.Color.parseTkAlpha(t) == null)
        return std.fmt.bufPrint(buf, "{s} color name \"{s}\"", .{ if (t[0] == '#') "invalid" else "unknown", t }) catch "bad color";
    if (s.underline) |t| if (options.parseBool(t) == null)
        return std.fmt.bufPrint(buf, "expected boolean value but got \"{s}\"", .{t}) catch "bad boolean";
    if (s.baseline) |t| if (items.parseDist(t, scaling) == null)
        return std.fmt.bufPrint(buf, "bad screen distance \"{s}\"", .{t}) catch "bad screen distance";
    return null;
}

/// The value of `-spans` for a list of spans, in `a`.
pub fn format(a: Allocator, list: []const Span) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    for (list, 0..) |s, k| {
        var one: std.ArrayList(u8) = .empty;
        try ztcl.value.appendElement(a, &one, s.text, true);
        inline for (.{ "font", "fill", "underline", "baseline" }) |n| if (@field(s, n)) |v| {
            try one.appendSlice(a, " " ++ n ++ " ");
            try ztcl.value.appendElement(a, &one, v, false);
        };
        if (k > 0) try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, one.items, k == 0);
    }
    return out.items;
}

/// The texts of the spans, one after the other, in `gpa`. An empty text
/// has the pointer that `dupe` gives, since `restyle` compares pointers.
pub fn join(gpa: Allocator, list: []const Span) Allocator.Error![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    for (list) |s| try out.appendSlice(gpa, s.text);
    if (out.items.len == 0) return gpa.dupe(u8, "");
    return out.toOwnedSlice(gpa);
}

/// The spans that have a text, or the first span when none has one. It
/// works in the memory of `list`.
pub fn compact(list: []Span) []Span {
    var n: usize = 0;
    for (list) |s| if (s.text.len > 0) {
        list[n] = s;
        n += 1;
    };
    return list[0..if (n == 0) @min(list.len, 1) else n];
}

/// Puts `text` at the byte `at` of the joined text.
pub fn insert(a: Allocator, list: []Span, at: usize, text: []const u8) Allocator.Error!void {
    var start: usize = 0;
    for (list, 0..) |*s, k| {
        const end = start + s.text.len;
        if (at <= end or k + 1 == list.len) {
            const cut = @min(at - start, s.text.len);
            s.text = try std.mem.concat(a, u8, &.{ s.text[0..cut], text, s.text[cut..] });
            return;
        }
        start = end;
    }
}

/// Cuts the bytes from `from` to before `to` out of the joined text.
pub fn remove(a: Allocator, list: []Span, from: usize, to: usize) Allocator.Error!void {
    var start: usize = 0;
    for (list) |*s| {
        const n = s.text.len;
        const x0 = @min(from -| start, n);
        const x1 = @min(to -| start, n);
        if (x1 > x0) s.text = try std.mem.concat(a, u8, &.{ s.text[0..x0], s.text[x1..] });
        start += n;
    }
}

/// The color and the underline of a span, in the text cache.
pub const Look = struct {
    /// The span has a `fill`: null is a span that draws no glyph.
    has_fill: bool = false,
    fill: ?geom.Color = null,
    /// By `underline` of the span, else by the font of the span (ztk#2490).
    underline: bool = false,
    /// By the font of the span.
    overstrike: bool = false,
    /// The overstrike line is this many logical pixels above the
    /// underline, where a label draws it.
    strike: f32 = 0,
};

/// How far the overstrike line of a font is above its underline, for an
/// ascent in logical pixels.
pub fn strikeAbove(ascent: f64) f32 {
    return @floatCast(1 + @round(ascent * 0.3));
}

/// The place of a line of a text with spans, in logical pixels from the
/// top of the item.
pub const LineBox = struct { top: i32, height: i32, ascent: i32 };

/// A span while its item gets a layout.
const Face = struct {
    start: usize,
    end: usize,
    /// The font at the scale of the layout and at the scale 1.
    font: *font_mod.Font,
    unit: *font_mod.Font,
    ascent: f64,
    descent: f64,
    /// How far the base line moves up, in logical pixels.
    up: f64,

    /// The part of the span in the line from `s` to `e`.
    fn part(f: Face, s: usize, e: usize) ?[2]usize {
        const a = @max(f.start, s);
        const b = @min(f.end, e);
        return if (b > a) .{ a, b } else null;
    }

    /// The index of the first face that ends after `s`. The faces are in
    /// the order of the text, so a binary search finds it.
    fn after(faces: []const Face, s: usize) usize {
        return std.sort.partitionPoint(Face, faces, s, struct {
            fn before(at: usize, f: Face) bool {
                return f.end <= at;
            }
        }.before);
    }

    /// The indices of the faces that can have a part in the line from `s`
    /// to `e`, so a line does not visit each span of the text.
    fn range(faces: []const Face, s: usize, e: usize) [2]usize {
        const a = after(faces, s);
        var b = a;
        while (b < faces.len and faces[b].start < e) b += 1;
        return .{ a, b };
    }
};

/// The widths for the line breaks of a text with spans.
const Widths = struct {
    fonts: *font_mod.Fonts,
    faces: []const Face,
    text: []const u8,

    pub fn width(m: Widths, line: []const u8) i32 {
        const s = @intFromPtr(line.ptr) - @intFromPtr(m.text.ptr);
        const e = s + line.len;
        var sum: f32 = 0;
        const in = Face.range(m.faces, s, e);
        for (m.faces[in[0]..in[1]]) |f| {
            const r = f.part(s, e) orelse continue;
            const sub = m.text[r[0]..r[1]];
            if (sub.len == line.len) return shape.measure(m.fonts, f.unit, sub);
            const run = shape.cached(m.fonts, f.unit, sub) catch continue;
            sum += run.end_x;
        }
        return num.pxCeil(sum - 1e-3);
    }
};

/// Fills the empty cache `c` of a text item with spans.
pub fn layout(w: *Widget, item: *ItemT, c: *TextCache, scale: f32) !void {
    const gpa = w.app.gpa;
    const at = &item.style.attr;
    const text = at.text;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // The layout at the other scale stays, as in `extent.textLayout`.
    errdefer {
        const device = c.device;
        c.device = null;
        c.free(gpa);
        c.device = device;
    }
    var msg: []const u8 = "";
    var buf: [256]u8 = undefined;
    const list = try parse(a, at.spans, w.app.scaling, &msg, &buf);
    const base = extent.itemFont(w, item);
    const faces = try a.alloc(Face, list.len);
    c.looks = try gpa.alloc(Look, list.len);
    var pos: usize = 0;
    for (list, faces, c.looks) |s, *f, *l| {
        const desc = if (s.font) |t| @import("../fontcmd.zig").parse(w.app, t, w.style.font) orelse w.style.font else base;
        const unit = try w.app.fonts.get(desc, 1);
        const m = font_mod.Fonts.metrics(unit);
        const up = if (s.baseline) |t| items.parseDist(t, w.app.scaling) orelse 0 else 0;
        f.* = .{
            .start = pos,
            .end = pos + s.text.len,
            .font = try w.app.fonts.get(desc, scale),
            .unit = unit,
            .ascent = @floatFromInt(m.ascent),
            .descent = @as(f64, @floatFromInt(m.line_height)) - @as(f64, @floatFromInt(m.ascent)),
            .up = up,
        };
        pos = f.end;
        // The lines of the font of the span, as a label draws them. An
        // `underline` of the span decides alone about its underline.
        const fl = @import("../fontcmd.zig").linesOf(w.app, s.font orelse at.font);
        l.* = .{
            .has_fill = s.fill != null,
            .fill = if (s.fill) |t| geom.Color.parseTkAlpha(t) else null,
            .underline = if (s.underline) |t| options.parseBool(t) orelse false else fl[0],
            .overstrike = fl[1],
            .strike = strikeAbove(@floatFromInt(m.ascent)),
        };
    }
    const tab_font = try w.app.fonts.get(base, scale);

    var lines: std.ArrayListUnmanaged([]const u8) = .empty;
    if (at.text_width > 0) {
        const m: Widths = .{ .fonts = &w.app.fonts, .faces = faces, .text = text };
        try lines.appendSlice(a, try paint.wrapWith(a, text, m, num.pxFloor(at.text_width)));
    } else {
        var it = std.mem.splitScalar(u8, text, '\n');
        while (it.next()) |l| try lines.append(a, l);
    }
    const n = lines.items.len;
    c.lines = try gpa.dupe([]const u8, lines.items);
    c.starts = try gpa.alloc(usize, n);
    c.boxes = try gpa.alloc(LineBox, n);
    c.runs = try gpa.alloc(shape.Run, n);
    for (c.runs) |*r| r.* = .{ .font = faces[0].font, .glyphs = &.{}, .width = 0, .end_x = 0 };

    var top: i32 = 0;
    for (lines.items, c.starts, c.boxes, c.runs, 0..) |line, *start, *box, *run, li| {
        start.* = @intFromPtr(line.ptr) - @intFromPtr(text.ptr);
        const s = start.*;
        const e = s + line.len;
        // The height of the line, from the fonts of its pieces.
        var asc: ?f64 = null;
        var desc: f64 = 0;
        const in = Face.range(faces, s, e);
        for (faces[in[0]..in[1]]) |f| if (f.part(s, e) != null) {
            desc = if (asc == null) f.descent - f.up else @max(desc, f.descent - f.up);
            asc = @max(asc orelse f.ascent + f.up, f.ascent + f.up);
        };
        if (asc == null) {
            // An empty line has the font that an insert in it gets.
            const f = faces[@min(if (s == 0) 0 else Face.after(faces, s - 1), faces.len - 1)];
            asc = f.ascent + f.up;
            desc = f.descent - f.up;
        }
        const up = num.pxCeil(asc.?);
        box.* = .{ .top = top, .height = up +| num.pxCeil(desc), .ascent = up };
        top +|= box.height;
        if (li == 0) {
            c.ascent = box.ascent;
            c.line_h = box.height;
        }
        // The base line of this line from the one of `line_h`, down.
        // The sums of a tall line and many lines pass the range of i32.
        const first = @as(f64, @floatFromInt(c.line_h)) * @as(f64, @floatFromInt(li)) + @as(f64, @floatFromInt(c.ascent));
        const down = @as(f64, @floatFromInt(box.top)) + @as(f64, @floatFromInt(box.ascent)) - first;
        try lineRun(gpa, run, faces, in, text, .{ s, e }, tab_font, down, scale);
        c.width = @max(c.width, @as(f64, @floatFromInt(run.width)));
    }
    c.scale = scale;
}

/// Shapes the pieces of the line `at` of `text`, from left to right, and
/// makes the run of the line from them. `in` has the indices of the faces
/// of the line.
fn lineRun(gpa: Allocator, run: *shape.Run, faces: []const Face, in: [2]usize, text: []const u8, at: [2]usize, tab_font: *font_mod.Font, down: f64, scale: f32) !void {
    var n: usize = 0;
    for (faces[in[0]..in[1]]) |f| if (f.part(at[0], at[1]) != null) {
        n += 1;
    };
    if (n == 0) return;
    const parts = try gpa.alloc(shape.Run.Part, n);
    for (parts) |*p| p.* = .{ .run = .{ .font = run.font, .glyphs = &.{}, .width = 0, .end_x = 0 } };
    run.parts = parts;
    const rtl = shape.rtlParagraph(text[at[0]..at[1]]);
    var all: std.ArrayListUnmanaged(shape.Glyph) = .empty;
    errdefer all.deinit(gpa);
    var pen: f32 = 0;
    var k: usize = 0;
    for (0..in[1] - in[0]) |i| {
        const fi = if (rtl) in[1] - 1 - i else in[0] + i;
        const f = faces[fi];
        const r = f.part(at[0], at[1]) orelse continue;
        const p = &parts[k];
        k += 1;
        p.* = .{
            .run = try shape.shapeTabbedAt(gpa, f.font, text[r[0]..r[1]], tab_font, pen),
            .x = pen,
            .start = r[0] - at[0],
            .len = r[1] - r[0],
            .look = @intCast(fi),
            .up = @floatCast(f.up),
        };
        const dy: f32 = @floatCast(@round((down - f.up) * scale));
        for (p.run.glyphs) |*g| {
            g.x += pen;
            g.y += dy;
            var whole = g.*;
            whole.cluster += @intCast(p.start);
            try all.append(gpa, whole);
        }
        p.run.end_x += pen;
        pen = p.run.end_x;
    }
    run.font = parts[0].run.font;
    run.end_x = pen;
    run.width = shape.ceilWidth(pen, scale);
    run.glyphs = try all.toOwnedSlice(gpa);
}

/// A piece of a line of a text with spans for an export, in canvas units.
pub const Piece = struct {
    text: []const u8,
    x: f64,
    width: f64,
    baseline: f64,
    /// The text of the font, and the text of the `fill` of the span when
    /// it shows.
    font: []const u8,
    fill: ?[]const u8,
    look: Look,
};

/// The pieces of each line of a text with spans at the scale 1, in the
/// arena of the interpreter.
pub fn pieces(w: *Widget, item: *ItemT) ![]Piece {
    const a = w.app.it.alloc();
    const tc = try extent.textLayout(w, item, 1);
    _ = extent.itemBox(w, item);
    const e = item.ex().extent;
    var msg: []const u8 = "";
    var buf: [256]u8 = undefined;
    const list = try parse(a, item.style.attr.spans, w.app.scaling, &msg, &buf);
    var out: std.ArrayListUnmanaged(Piece) = .empty;
    for (tc.runs, tc.lines, 0..) |run, line, li| {
        const x = e[0] + @import("textedit.zig").lineShift(item, tc, li);
        for (run.parts) |p| try out.append(a, .{
            .text = line[p.start..][0..p.len],
            .x = x + p.x,
            .width = p.run.end_x - p.x,
            .baseline = e[1] + tc.top(li) + tc.rise(li) - p.up,
            .font = list[p.look].font orelse item.style.attr.font,
            .fill = if (@import("painter.zig").ownFill(w, item, tc.looks[p.look])) list[p.look].fill else null,
            .look = tc.looks[p.look],
        });
    }
    return out.items;
}

test "canvas spans: parse, format, and the errors" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    var msg: []const u8 = "";
    var buf: [256]u8 = undefined;
    const list = try parse(a, "{{a b} fill red} {c baseline 4 font {Helvetica 9}} {\\{ underline 1}", 1, &msg, &buf);
    try eq("a bc{", try join(a, list));
    try eq("{{a b} fill red} {c font {Helvetica 9} baseline 4} {\\{ underline 1}", try format(a, list));
    for ([_][2][]const u8{
        .{ "{a", "bad spans \"{a\": must be a list of spans" },
        .{ "{}", "bad span \"\": must be a text and a list of options and values" },
        .{ "{a fill}", "bad span \"a fill\": must be a text and a list of options and values" },
        .{ "{a size 3}", "bad span option \"size\": must be baseline, fill, font, or underline" },
        .{ "{a fill blurple}", "unknown color name \"blurple\"" },
        .{ "{a font {}}", "font \"\" doesn't exist" },
        .{ "{a underline maybe}", "expected boolean value but got \"maybe\"" },
        .{ "{a baseline up}", "bad screen distance \"up\"" },
    }) |k| {
        try std.testing.expectError(error.BadSpans, parse(a, k[0], 1, &msg, &buf));
        try eq(k[1], msg);
    }
}

test "canvas spans: an edit moves the texts and keeps one span" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    var list = [_]Span{ .{ .text = "ab", .fill = "red" }, .{ .text = "cd" }, .{ .text = "ef", .fill = "blue" } };
    try insert(a, &list, 2, "X");
    try insert(a, &list, 0, "Y");
    try insert(a, &list, 8, "Z");
    try eq("{YabX fill red} cd {efZ fill blue}", try format(a, compact(&list)));
    try remove(a, &list, 3, 7);
    try eq("{Yab fill red} {fZ fill blue}", try format(a, compact(&list)));
    try remove(a, list[0..2], 0, 5);
    try eq("{{} fill red}", try format(a, compact(list[0..2])));
}
