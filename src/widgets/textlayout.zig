//! The layout of one line of a `text` widget: the runs of the tags, the
//! display lines of the wrap, the tab stops, the margins, the spacing,
//! and the justification.
//!
//! The runs split the line at the edges of the tags. Each run has the
//! look of its tags (`Attrs`): the options of the tags in the order of
//! their priority, so a higher tag wins. The x offset of each character
//! comes from one shape of its run, so a line costs one shape for each
//! run and no search.
//!
//! The wrap walks the characters with their advances, and it breaks only
//! between grapheme clusters (UAX #29). A character that ends past the
//! right margin starts a new display line: at the character for `-wrap
//! char`, and for `-wrap word` at the start of its word, where a word ends
//! at a space, a tab, and an embedded window or image (at the character when
//! the display line has one word). With `-wrap word` the spaces at the
//! end of a display line stay on it, past the margin, and with `-wrap
//! char` a space that starts before the margin stays, as in Tk. A display
//! line has at least one character.
//!
//! A tab goes to a tab stop: the stops of `-tabs` (of the widget or of the
//! tag at the start of the line), then stops at the last interval, or a
//! stop for each 8 widths of the character "0" with no `-tabs`. With
//! `-tabstyle tabular`, the nth tab of a display line goes to the nth
//! stop, and with `wordprocessor` to the next stop after the text. The
//! text after the tab, up to the next tab, starts at a left stop, ends at
//! a right stop, has its middle at a center stop, or has its decimal
//! point at a numeric stop. A tab narrower than a space is as wide as a
//! space. On a wrapped line the text after a tab fits in the room left
//! after a tentative tab width, as in Tk, and a tab that reaches the end
//! of the line ends it.
//!
//! The paragraph options (the margins, the spacing, `-wrap`, and
//! `-tabs`) come from the tags of the first character of the line, and
//! else from the widget. `-lmargin1`, `-lmargin2`, `-spacing2`, and
//! `-justify` come from the first character of each display line that is
//! not elided. A
//! tab of a display line that is not justified left has no width. `-spacing1` goes above the first display
//! line, `-spacing2` between display lines, and `-spacing3` below the
//! last one.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const widget = @import("../widget.zig");
const font_mod = @import("../text/font.zig");
const shape = @import("../text/shape.zig");
const bidi = @import("ztcl").text.bidi;
const buffer = @import("../text_widget/buffer.zig");
const tags_mod = @import("../text_widget/tags.zig");
const text = @import("text.zig");
const textembed = @import("textembed.zig");
const Widget = widget.Widget;
const Pos = buffer.Pos;
const T = tags_mod.Opt;

/// The look of a run of characters with one set of tags.
pub const Attrs = struct {
    fg: ?geom.Color = null,
    bg: ?geom.Color = null,
    font: font_mod.FontDesc = .{},
    underline: bool = false,
    overstrike: bool = false,
    underline_fg: ?geom.Color = null,
    overstrike_fg: ?geom.Color = null,
    offset: i32 = 0,
    elide: bool = false,
};

/// A piece of a display line: characters `c0` to `c1` and bytes `b0` to
/// `b1`, at `x` from the left of the content, with the width `w`. A tab
/// is a piece of its own with no glyph, and so is the character of an
/// embedded window or image (`emb`). `x` is its start on a whole pixel
/// and `fx` the rest of the start, so the glyphs of a line keep their
/// places when a tag, such as `sel`, splits it into pieces.
pub const Piece = struct { c0: u32, c1: u32, b0: usize, b1: usize, x: i32, w: i32, fx: f32 = 0, attrs: Attrs, ascent: i32, tab: bool = false, emb: ?*const textembed.Embed = null, level: u8 = 0 };

/// A display line: its characters, its top `y` from the top of the line
/// of the text, its height, its baseline, and its pieces.
/// `s` is the text of the paragraph and `n` its count of characters.
pub const DLine = struct { c0: u32, c1: u32, y: i32, h: i32, ascent: i32, x: i32, w: i32, pieces: []Piece, s: []const u8 = "", n: u32 = 0 };

/// A paragraph of the text: its height with the spacing, its width, and
/// its display lines. A paragraph is a line of the text and the lines
/// after it that an elided newline joins to it, as a display line of Tk
/// goes on over an elided newline. `head` is its first line, and
/// `starts` has the first character of each of its lines in the
/// characters of the paragraph, where each joined newline is a character.
/// A line inside a paragraph lays out as no display line.
pub const Para = struct { h: i32, w: i32, lines: []DLine, head: u32 = 0, starts: []const u32 = &.{0} };

/// True when the newline at the end of `line` is elided and a line comes
/// after it: the next line goes on in the same paragraph.
pub fn joinsNext(w: *Widget, line: u32) bool {
    const d = text.data(w);
    if (!d.buf.tags.anyElide() or line + 1 >= d.buf.lineCount()) return false;
    return d.buf.tags.elided(.{ .line = line, .ch = d.buf.lineChars(line) });
}

/// The first line of the paragraph of `line`.
pub fn headOf(w: *Widget, line: u32) u32 {
    var l = line;
    while (l > 0 and joinsNext(w, l - 1)) l -= 1;
    return l;
}

/// The first character of each line of the paragraph that starts at
/// `head`, in the characters of the paragraph.
pub fn startsOf(w: *Widget, head: u32, a: std.mem.Allocator) ![]u32 {
    const d = text.data(w);
    var out: std.ArrayList(u32) = .empty;
    var c: u32 = 0;
    var l = head;
    while (true) : (l += 1) {
        try out.append(a, c);
        if (!joinsNext(w, l)) break;
        c += d.buf.lineChars(l) + 1;
    }
    return out.items;
}

/// The position of character `c` of a paragraph.
pub fn posAt(head: u32, starts: []const u32, c: u32) Pos {
    var i: usize = starts.len - 1;
    while (i > 0 and starts[i] > c) i -= 1;
    return .{ .line = head + @as(u32, @intCast(i)), .ch = c - starts[i] };
}

/// The character of a paragraph at position `p` of one of its lines.
pub fn charOf(head: u32, starts: []const u32, p: Pos) u32 {
    const i = @min(p.line -| head, @as(u32, @intCast(starts.len - 1)));
    return starts[i] + p.ch;
}

pub const Wrap = enum(u8) { char = 0, none = 1, word = 2 };

const ParaOpts = struct {
    rm: i32 = 0,
    sp1: i32 = 0,
    sp3: i32 = 0,
    wrap: Wrap = .char,
    tabs: []const u8 = "",
    /// `-tabstyle wordprocessor`: a tab goes to the next stop after the
    /// text. With `tabular`, the nth tab of a display line goes to the
    /// nth stop.
    wordprocessor: bool = false,
};

fn pixelsOf(v: tags_mod.Value) ?i32 {
    return if (v == .pixels) v.pixels else null;
}

fn paraOpts(w: *Widget, line: u32) ParaOpts {
    const d = text.data(w);
    var o: ParaOpts = .{
        .sp1 = text.int(w, "-spacing1"),
        .sp3 = text.int(w, "-spacing3"),
    };
    const wv = options.get(w, "-wrap").value;
    if (wv == .word) o.wrap = @fromBackingInt(@intCast(wv.word));
    const tabs = options.get(w, "-tabs");
    if (tabs.set) o.tabs = tabs.text;
    const ts = options.get(w, "-tabstyle").value;
    o.wordprocessor = ts == .word and ts.word == 1;
    const start: Pos = .{ .line = line, .ch = 0 };
    for (d.buf.tags.order.items) |tag| {
        if (!tag.has(start)) continue;
        if (pixelsOf(tag.get(T.rmargin))) |v| o.rm = v;
        if (pixelsOf(tag.get(T.spacing1))) |v| o.sp1 = v;
        if (pixelsOf(tag.get(T.spacing3))) |v| o.sp3 = v;
        // The words of the tag option `-wrap` are char, none, word, and "".
        if (tag.get(T.wrap) == .word and tag.get(T.wrap).word < 3) o.wrap = @fromBackingInt(@intCast(tag.get(T.wrap).word));
        if (tag.isSet(T.tabs)) o.tabs = tag.text[@backingInt(T.tabs)];
        // The words of the tag option `-tabstyle` are tabular,
        // wordprocessor, and "".
        if (tag.get(T.tabstyle) == .word and tag.get(T.tabstyle).word < 2) o.wordprocessor = tag.get(T.tabstyle).word == 1;
    }
    return o;
}

/// The options of a display line that come from its first character
/// that is not elided, as in Tk: `-lmargin1` (of the first display line),
/// `-lmargin2`, `-spacing2`, and `-justify` (left, center,
/// right as 0, 1, 2).
const DLineOpts = struct { lm1: i32 = 0, lm2: i32 = 0, sp2: i32, justify: u8 = 0, justify_set: bool = false };

/// The first character in `c0..c1` that is not elided, or `c0`.
fn firstShown(runs: []const Run, chars: []const Char, c0: u32, c1: u32) u32 {
    var c = c0;
    while (c < c1 and c < chars.len) : (c += 1) {
        if (!runs[chars[c].run].attrs.elide) return c;
    }
    return c0;
}

fn dlineOpts(w: *Widget, at: Pos) DLineOpts {
    var o: DLineOpts = .{ .sp2 = text.int(w, "-spacing2") };
    for (text.data(w).buf.tags.order.items) |tag| {
        if (!tag.has(at)) continue;
        if (pixelsOf(tag.get(T.lmargin1))) |v| o.lm1 = v;
        if (pixelsOf(tag.get(T.lmargin2))) |v| o.lm2 = v;
        if (pixelsOf(tag.get(T.spacing2))) |v| o.sp2 = v;
        if (tag.get(T.justify) == .word) {
            o.justify = tag.get(T.justify).word;
            o.justify_set = true;
        }
    }
    return o;
}

/// The colors of the part `::selection`, for `sel` with no colors of its
/// own. With no selection, none: the style of the part reads the clock
/// for its animation, and a load lays out each line (ztk#2321).
fn selColors(w: *Widget) [2]?geom.Color {
    const d = text.data(w);
    const has_sel = for (d.buf.tags.order.items) |tag| {
        if (std.mem.eql(u8, tag.name, "sel")) break tag.ranges.items.len != 0;
    } else false;
    if (!has_sel) return .{ null, null };
    d.view.sel_styles +%= 1;
    if (!w.state.focus) {
        const inact = options.get(w, "-inactiveselectbackground");
        if (inact.set) return .{ if (inact.value == .color) inact.value.color else null, null };
    }
    const ss = paint.partStyle(w, "selection", &d.sel_anim).style;
    return .{ ss.background, ss.color };
}

fn applyTag(w: *Widget, at: *Attrs, tag: *const tags_mod.Tag, sel_colors: [2]?geom.Color) void {
    const is_sel = std.mem.eql(u8, tag.name, "sel");
    switch (tag.get(T.background)) {
        .color => |c| at.bg = c,
        else => if (is_sel) if (sel_colors[0]) |c| {
            at.bg = c;
        },
    }
    switch (tag.get(T.foreground)) {
        .color => |c| at.fg = c,
        else => if (is_sel) if (sel_colors[1]) |c| {
            at.fg = c;
        },
    }
    if (tag.isSet(T.font)) {
        if (@import("../fontcmd.zig").parse(w.app, tag.text[@backingInt(T.font)], w.style.font)) |f| at.font = f;
    }
    if (tag.get(T.underline) == .boolean) at.underline = tag.get(T.underline).boolean;
    if (tag.get(T.overstrike) == .boolean) at.overstrike = tag.get(T.overstrike).boolean;
    if (tag.get(T.underlinefg) == .color) at.underline_fg = tag.get(T.underlinefg).color;
    if (tag.get(T.overstrikefg) == .color) at.overstrike_fg = tag.get(T.overstrikefg).color;
    if (tag.get(T.offset) == .pixels) at.offset = tag.get(T.offset).pixels;
    if (tag.get(T.elide) == .boolean) at.elide = tag.get(T.elide).boolean;
}

const Run = struct { c0: u32, c1: u32, b0: usize, b1: usize, attrs: Attrs };

/// Splits a line into runs at the edges of its tags.
fn runsOf(w: *Widget, line: u32, a: std.mem.Allocator) ![]Run {
    const d = text.data(w);
    const s = d.buf.lineText(line);
    const n = d.buf.lineChars(line);
    var edges: std.ArrayList(u32) = .empty;
    try edges.append(a, 0);
    const start: Pos = .{ .line = line, .ch = 0 };
    const order = d.buf.tags.order.items;
    for (order) |tag| {
        var k = tag.after(start);
        while (k < tag.ranges.items.len) : (k += 1) {
            const r = tag.ranges.items[k];
            if (r.a.line > line) break;
            if (r.a.line == line) try edges.append(a, r.a.ch);
            if (r.z.line == line) try edges.append(a, r.z.ch);
        }
    }
    try edges.append(a, n);
    sort.stable(u32, edges.items, {}, std.sort.asc(u32));
    const sel_colors = selColors(w);
    var runs: std.ArrayList(Run) = .empty;
    var b0: usize = 0;
    var prev: u32 = 0;
    for (edges.items[1..]) |e| {
        if (e <= prev) continue;
        const c0 = prev;
        prev = e;
        const at = attrsAt(w, .{ .line = line, .ch = c0 }, sel_colors);
        const b1 = if (e >= n) s.len else b0 + buffer.byteOf(s[b0..], e - c0);
        try runs.append(a, .{ .c0 = c0, .c1 = e, .b0 = b0, .b1 = b1, .attrs = at });
        b0 = b1;
    }
    return runs.items;
}

fn attrsAt(w: *Widget, p: Pos, sel_colors: [2]?geom.Color) Attrs {
    var at: Attrs = .{ .font = w.style.font };
    for (text.data(w).buf.tags.order.items) |tag| if (tag.has(p)) applyTag(w, &at, tag, sel_colors);
    return at;
}

/// The runs and the text of a paragraph of several lines: the runs of
/// each line, and a run of one character for each joined newline.
fn joinedRuns(w: *Widget, head: u32, starts: []const u32, s_out: *[]const u8, a: std.mem.Allocator) ![]Run {
    const d = text.data(w);
    var s: std.ArrayList(u8) = .empty;
    var runs: std.ArrayList(Run) = .empty;
    const sel_colors = selColors(w);
    for (starts, 0..) |c, i| {
        const line = head + @as(u32, @intCast(i));
        const b = s.items.len;
        for (try runsOf(w, line, a)) |r| try runs.append(a, .{ .c0 = r.c0 + c, .c1 = r.c1 + c, .b0 = r.b0 + b, .b1 = r.b1 + b, .attrs = r.attrs });
        try s.appendSlice(a, d.buf.lineText(line));
        if (i + 1 < starts.len) {
            const nl = d.buf.lineChars(line);
            try runs.append(a, .{ .c0 = c + nl, .c1 = c + nl + 1, .b0 = s.items.len, .b1 = s.items.len + 1, .attrs = attrsAt(w, .{ .line = line, .ch = nl }, sel_colors) });
            try s.append(a, '\n');
        }
    }
    s_out.* = s.items;
    return runs.items;
}

fn sameFont(x: font_mod.FontDesc, y: font_mod.FontDesc) bool {
    return x.size == y.size and x.weight == y.weight and x.italic == y.italic and std.mem.eql(u8, x.family, y.family);
}

/// The attributes of the first character of a line, for the height of
/// an empty line.
fn startAttrs(w: *Widget, line: u32) Attrs {
    const d = text.data(w);
    var at: Attrs = .{ .font = w.style.font };
    const p: Pos = .{ .line = line, .ch = 0 };
    for (d.buf.tags.order.items) |tag| if (tag.has(p)) applyTag(w, &at, tag, .{ null, null });
    return at;
}

const Align = enum { left, right, center, numeric };
const Stop = struct { x: f32, exact: f64, al: Align };

/// The alignment of a word of `-tabs`: `left`, `right`, `center`, or
/// `numeric`, or an abbreviation, as `r` for `right`.
fn alignOf(word: []const u8) ?Align {
    if (word.len == 0) return null;
    for ([_]Align{ .left, .right, .center, .numeric }) |al| {
        if (std.mem.startsWith(u8, @tagName(al), word)) return al;
    }
    return null;
}

/// The stops of `-tabs`: each position, with the alignment that follows
/// it or left.
fn parseStops(w: *Widget, tabs: []const u8, out: []Stop) usize {
    var n: usize = 0;
    var it = std.mem.tokenizeAny(u8, tabs, " \t\n");
    while (it.next()) |word| {
        if (alignOf(word)) |al| {
            if (n > 0) out[n - 1].al = al;
        } else if (options.parseFPixels(word, w.app.scaling)) |px| {
            if (n < out.len) {
                out[n] = .{ .x = @floatCast(@round(px)), .exact = px, .al = .left };
                n += 1;
            }
        }
    }
    return n;
}

/// The stop of the tab number `k` (from 0) of a display line, at `x`.
/// Each stop of `-tabs` is a whole pixel. Past them, the stops go on at
/// the last interval with the last alignment, from the exact distances
/// and rounded, as in Tk, or each 8 widths of "0" with no `-tabs`.
fn tabStop(w: *Widget, o: ParaOpts, k: usize, x: f32) Stop {
    var stops: [32]Stop = undefined;
    const n = parseStops(w, o.tabs, &stops);
    if (!o.wordprocessor and k < n) return stops[k];
    if (o.wordprocessor) for (stops[0..n]) |st| if (st.x > x + 0.5) return st;
    const zero: f64 = @floatFromInt(@max(paint.zeroWidth(w.app, w.style.font), 1));
    const step: f64 = if (n >= 2) @max(stops[n - 1].exact - stops[n - 2].exact, 1) else if (n == 1) @max(stops[0].exact, 1) else 8 * zero;
    const base: f64 = if (n > 0) stops[n - 1].exact else 0;
    const al: Align = if (n > 0) stops[n - 1].al else .left;
    var m: f64 = if (o.wordprocessor) @max(@floor((x - base) / step), 0) + 1 else @floatFromInt(k + 1 - n);
    var at = @floor(base + m * step + 0.5);
    while (o.wordprocessor and at <= x + 0.5) {
        m += 1;
        at = @floor(base + m * step + 0.5);
    }
    return .{ .x = @floatCast(at), .exact = at, .al = al };
}

/// The advance of the tab `i`, the tab number `k` of its display line, at
/// `x`: the text after it, up to the next tab, starts at a left stop,
/// ends at a right stop, has its middle at a center stop, or has its
/// decimal point at a numeric stop. A tab narrower than a space is as wide
/// as a space, as in Tk.
fn tabAdvance(w: *Widget, o: ParaOpts, s: []const u8, runs: []const Run, chars: []const Char, byte_of: []const usize, i: u32, k: usize, x: f32, limit: f32) Tab {
    const st = tabStop(w, o, k, x);
    // The segment is the text up to the next tab, as far as it fits on
    // the display line after a tentative tab width: the width to a left
    // or numeric stop, a space before a right stop, and for a center stop
    // twice the room past the stop when that is less than the room
    // before it. The decimal point of a numeric stop is the last `.` or
    // `,`, or else the first other character after a digit.
    const wrap = o.wrap != .none;
    const space: f32 = @floatFromInt(paint.spaceWidth(w.app, runs[chars[i].run].attrs.font));
    const tentative = @max(space, switch (st.al) {
        .left, .numeric => st.x - x,
        .right => 0,
        .center => if (limit - st.x < st.x - x) (limit - x) - 2 * (limit - st.x) else 0,
    });
    var seg: f32 = 0;
    var point: ?f32 = null;
    var digit = false;
    var other = false;
    var fit: ?u32 = null;
    var j = i + 1;
    while (j < chars.len and !chars[j].tab) : (j += 1) {
        const a = chars[j].adv;
        if (wrap and x + tentative + seg + a > limit + 0.01) {
            fit = j;
            break;
        }
        if (st.al == .numeric and !other) {
            const ch = s[byte_of[j]];
            if (ch >= '0' and ch <= '9') {
                digit = true;
            } else if (ch == '.' or ch == ',') {
                point = seg;
            } else if (digit) {
                other = true;
                if (point == null) point = seg;
            }
        }
        seg += a;
    }
    const start = switch (st.al) {
        .left => st.x,
        .right => st.x - seg,
        .center => st.x - seg / 2,
        .numeric => st.x - (point orelse seg),
    };
    // A tab that reaches the end of a wrapped line ends it there.
    if (wrap and x + tentative >= limit and x < limit) return .{ .adv = limit - x, .fit = i + 1 };
    return .{ .adv = @max(space, start - x), .fit = fit };
}

/// The advance of a tab, and the first character after it that does not
/// fit on its display line, or the character after a tab that ends it.
const Tab = struct { adv: f32, fit: ?u32 };

/// `inside` is true for a character after the first one of its grapheme
/// cluster: a wrap never goes before it.
const Char = struct { adv: f32, run: u32, space: bool, tab: bool, emb: ?*const textembed.Embed = null, inside: bool = false };

/// Lays out a line of the text for a content width `avail`.
pub fn layout(w: *Widget, line: u32, avail: i32, a: std.mem.Allocator) !Para {
    const app = w.app;
    app.ensureStyle(w);
    const d = text.data(w);
    const head = headOf(w, line);
    if (head != line) return .{ .h = 0, .w = 0, .lines = &.{}, .head = head, .starts = try startsOf(w, head, a) };
    const starts = try startsOf(w, line, a);
    const o = paraOpts(w, line);
    var s: []const u8 = d.buf.lineText(line);
    const runs = if (starts.len == 1) try runsOf(w, line, a) else try joinedRuns(w, line, starts, &s, a);
    const n: u32 = if (starts.len == 1) d.buf.lineChars(line) else starts[starts.len - 1] + d.buf.lineChars(line + @as(u32, @intCast(starts.len - 1)));
    // The advance of each character, from one shape of each span of
    // runs in one font: a tag that changes only the colors, such as
    // `sel`, keeps the kerning across its edges, so the glyphs do not
    // move when a selection grows over them.
    const chars = try a.alloc(Char, n);
    const byte_of = try a.alloc(usize, n + 1);
    var r0: usize = 0;
    while (r0 < runs.len) {
        var r1 = r0 + 1;
        if (!runs[r0].attrs.elide) {
            while (r1 < runs.len and !runs[r1].attrs.elide and sameFont(runs[r1].attrs.font, runs[r0].attrs.font)) r1 += 1;
        }
        const span_b0 = runs[r0].b0;
        const span_c0 = runs[r0].c0;
        const xs = if (runs[r0].attrs.elide) &[_]f32{} else try paint.charXs(app, a, s[span_b0..runs[r1 - 1].b1], runs[r0].attrs.font);
        for (runs[r0..r1], r0..) |r, ri| {
            var bi = r.b0;
            var ci = r.c0;
            while (ci < r.c1) : (ci += 1) {
                const len = std.unicode.utf8ByteSequenceLength(s[bi]) catch 1;
                const k = ci - span_c0;
                const adv: f32 = if (r.attrs.elide) 0 else xs[k + 1] - xs[k];
                chars[ci] = .{ .adv = adv, .run = @intCast(ri), .space = s[bi] == ' ', .tab = s[bi] == '\t' and !r.attrs.elide };
                byte_of[ci] = bi;
                bi = @min(bi + len, r.b1);
            }
        }
        r0 = r1;
    }
    byte_of[n] = s.len;
    // The clusters of UAX #29: each character after the first of its
    // cluster is inside it.
    {
        var bi: usize = 0;
        var ci: usize = 0;
        while (bi < s.len and ci < n) {
            const e = @import("ztcl").text.graphemeEnd(s, bi);
            var first_char = true;
            while (ci < n and byte_of[ci] < e) : (ci += 1) {
                chars[ci].inside = !first_char;
                first_char = false;
            }
            bi = e;
        }
    }
    // The character of an embed has the width of its box.
    for (d.embeds.items) |e| if (e.pos.line >= line and e.pos.line - line < starts.len and e.pos.ch < d.buf.lineChars(e.pos.line)) {
        const c = &chars[charOf(line, starts, e.pos)];
        c.emb = e;
        c.space = false;
        if (!runs[c.run].attrs.elide) c.adv = @floatFromInt(textembed.contentSize(w, e).w + 2 * e.padx);
    };
    const limit: f32 = @floatFromInt(@max(avail - o.rm, 1));
    var lines: std.ArrayList(DLine) = .empty;
    var d0: u32 = 0;
    var first = true;
    while (true) {
        const lo = dlineOpts(w, posAt(line, starts, firstShown(runs, chars, d0, n)));
        const margin: f32 = @floatFromInt(if (first) lo.lm1 else lo.lm2);
        var x = margin;
        var i = d0;
        var brk: ?u32 = null;
        var tab_k: usize = 0;
        var tab_fit: ?u32 = null;
        while (i < n) : (i += 1) {
            const forced = if (tab_fit) |fit| i >= fit else false;
            // A tab of a display line that is not justified left has no
            // width, as in Tk.
            if (chars[i].tab and lo.justify != 0) {
                chars[i].adv = 0;
            } else if (chars[i].tab) {
                const t = tabAdvance(w, o, s, runs, chars, byte_of, i, tab_k, x, limit);
                chars[i].adv = t.adv;
                tab_fit = t.fit;
                tab_k += 1;
            }
            const c = chars[i];
            const adv = c.adv;
            if (o.wrap != .none and i > d0 and (x + adv > limit + 0.01 or forced) and (!c.space or (forced and (o.wrap == .char or chars[i - 1].tab)) or (o.wrap == .char and x >= limit - 0.01))) {
                brk = i;
                if (o.wrap == .word) {
                    var k = i;
                    // A word ends at a space, a tab, and an embedded window
                    // or image, as in Tk.
                    while (k > d0 and !chars[k - 1].space and !chars[k - 1].tab and chars[k - 1].emb == null and chars[k].emb == null) k -= 1;
                    if (k > d0) brk = k;
                }
                // The wrap goes at a cluster boundary: before the cluster,
                // or after it when it is the first of the display line.
                var k = brk.?;
                while (k > d0 and chars[k].inside) k -= 1;
                if (k == d0) {
                    k = brk.?;
                    while (k < n and chars[k].inside) k += 1;
                }
                brk = if (k >= n) null else k;
                break;
            }
            x += adv;
        }
        const d1 = brk orelse n;
        try lines.append(a, try buildLine(w, s, runs, chars, byte_of, o, d0, d1, margin, line, a));
        if (brk == null) {
            // The newline of the last line of the text goes to a display
            // line of its own when the characters before it already pass
            // the edge, as wish does in a window narrower than one
            // character (a text before its map is 1 pixel wide). The
            // newline of another line stays at the end of its line.
            const last_line = line + @as(u32, @intCast(starts.len)) >= d.buf.lineCount();
            if (o.wrap != .none and n > d0 and x > limit + 0.01 and last_line)
                try lines.append(a, try buildLine(w, s, runs, chars, byte_of, o, n, n, margin, line, a));
            break;
        }
        d0 = d1;
        first = false;
    }
    const rtl_para = rtlPara(w, s);
    // The vertical places and the justification of the display lines.
    // Half of the `-spacing2` of a display line goes above it and half
    // below it, as in Tk.
    var y: i32 = o.sp1;
    var width: i32 = 0;
    var below: i32 = 0;
    for (lines.items, 0..) |*dl, k| {
        const lo = dlineOpts(w, posAt(line, starts, firstShown(runs, chars, dl.c0, dl.c1)));
        if (k > 0) y += below + @divTrunc(lo.sp2 + 1, 2);
        below = @divTrunc(lo.sp2, 2);
        dl.y = y;
        y += dl.h;
        const room = @as(i32, @intFromFloat(limit)) - (dl.x + dl.w);
        // The values of `options.Justify`: left, center, right. A
        // paragraph whose first strong letter runs from right to left
        // (Hebrew, Arabic) goes to the right edge when no tag sets
        // `-justify` (ztk#2373).
        const just: u8 = if (!lo.justify_set and rtl_para) 2 else lo.justify;
        const shift: i32 = switch (just) {
            1 => @max(@divTrunc(room, 2), 0),
            2 => @max(room, 0),
            else => 0,
        };
        if (shift != 0) {
            dl.x += shift;
            for (dl.pieces) |*p| p.x += shift;
        }
        width = @max(width, dl.x + dl.w);
    }
    y += o.sp3;
    return .{ .h = @max(y, 1), .w = width, .lines = lines.items, .head = line, .starts = starts };
}

/// The bidi levels of the characters `d0..d1` of the paragraph `s`, or
/// null for a line with no character that the algorithm can move. The
/// direction of the paragraph comes from its first strong letter.
fn lineLevels(w: *Widget, s: []const u8, byte_of: []const usize, d0: u32, d1: u32, a: std.mem.Allocator) !?[]u8 {
    const forced = direction(w);
    if (d1 <= d0 or (forced != .rtl and !shape.needsBidi(s[byte_of[d0]..byte_of[d1]]))) return null;
    const n = d1 - d0;
    const cps = try a.alloc(u21, n);
    for (cps, d0..) |*cp, k| {
        cp.* = std.unicode.utf8Decode(s[byte_of[k]..byte_of[k + 1]]) catch 0xFFFD;
    }
    const levels = try a.alloc(u8, n);
    _ = try bidi.resolve(a, cps, if (rtlPara(w, s)) .rtl else .ltr, levels);
    return levels;
}

const Direction = enum { auto, ltr, rtl };

/// The option `-direction` of the text widget.
fn direction(w: *Widget) Direction {
    const v = options.get(w, "-direction").value;
    if (v != .word) return .auto;
    return @fromBackingInt(@intCast(@min(v.word, 2)));
}

/// True when the paragraph `s` runs from right to left: by `-direction`,
/// else by its first strong letter.
fn rtlPara(w: *Widget, s: []const u8) bool {
    return switch (direction(w)) {
        .auto => shape.rtlParagraph(s),
        .ltr => false,
        .rtl => true,
    };
}

fn buildLine(w: *Widget, s: []const u8, runs: []const Run, chars: []const Char, byte_of: []const usize, o: ParaOpts, d0: u32, d1: u32, margin: f32, line: u32, a: std.mem.Allocator) !DLine {
    _ = o;
    const app = w.app;
    var pieces: std.ArrayList(Piece) = .empty;
    const base = paint.fontMetrics(app, if (d0 == d1) startAttrs(w, line).font else w.style.font);
    var asc: i32 = base.ascent;
    var desc: i32 = base.line_height - base.ascent;
    // The tallest box of an embed with `top`, `center`, or `bottom`.
    var box_h: i32 = 0;
    var box_align: textembed.Align = .center;
    var x = margin;
    // The bidi levels of the characters of a line with right-to-left
    // text: a piece has one level, and the pieces go in the order of
    // the screen (L2 of UAX #9, ztk#1036).
    const levels = try lineLevels(w, s, byte_of, d0, d1, a);
    var i = d0;
    while (i < d1) {
        const c = chars[i];
        const r = runs[c.run];
        var j = i + 1;
        if (!c.tab and c.emb == null) {
            while (j < d1 and chars[j].run == c.run and !chars[j].tab and chars[j].emb == null and
                (levels == null or levels.?[j - d0] == levels.?[i - d0])) j += 1;
        }
        var wsum: f32 = 0;
        for (chars[i..j]) |cc| wsum += cc.adv;
        const m = paint.fontMetrics(app, r.attrs.font);
        if (c.emb) |e| {
            if (!r.attrs.elide) {
                const ch = textembed.contentSize(w, e).h;
                switch (e.valign) {
                    // The pad at the bottom of a baseline embed goes below
                    // the baseline.
                    .baseline => {
                        asc = @max(asc, ch + e.pady);
                        desc = @max(desc, e.pady);
                    },
                    else => box_h = @max(box_h, ch + 2 * e.pady),
                }
                if (e.valign != .baseline) box_align = e.valign;
            }
        } else if (!r.attrs.elide) {
            // A positive offset raises the text, so it adds to the ascent.
            asc = @max(asc, m.ascent + r.attrs.offset);
            desc = @max(desc, m.line_height - m.ascent - r.attrs.offset);
        }
        const px: i32 = @intFromFloat(@round(x));
        const pw: i32 = @as(i32, @intFromFloat(@round(x + wsum))) - px;
        try pieces.append(a, .{ .c0 = i, .c1 = j, .b0 = byte_of[i], .b1 = byte_of[j], .x = px, .w = pw, .fx = x - @as(f32, @floatFromInt(px)), .attrs = r.attrs, .ascent = m.ascent, .tab = c.tab, .emb = c.emb, .level = if (levels) |lv| lv[i - d0] else 0 });
        x += wsum;
        i = j;
    }
    if (levels) |lv| if (pieces.items.len > 1) {
        const pl = try a.alloc(u8, pieces.items.len);
        for (pieces.items, pl) |pc, *l| l.* = lv[pc.c0 - d0];
        const order = try a.alloc(usize, pieces.items.len);
        bidi.reorder(pl, order);
        var vx = margin;
        for (order) |k| {
            const pc = &pieces.items[k];
            var ws: f32 = 0;
            for (chars[pc.c0..pc.c1]) |cc| ws += cc.adv;
            const px: i32 = @intFromFloat(@round(vx));
            pc.x = px;
            pc.w = @as(i32, @intFromFloat(@round(vx + ws))) - px;
            pc.fx = vx - @as(f32, @floatFromInt(px));
            vx += ws;
        }
    };
    // A box that is taller than the text grows the line below it for
    // `top`, above it for `bottom`, and on both sides for `center`.
    const more = box_h - (asc + desc);
    if (more > 0) switch (box_align) {
        .top => desc += more,
        .bottom => asc += more,
        else => {
            asc += @divTrunc(more, 2);
            desc += more - @divTrunc(more, 2);
        },
    };
    const mx: i32 = @intFromFloat(@round(margin));
    return .{ .c0 = d0, .c1 = d1, .y = 0, .h = @max(asc + desc, 1), .ascent = asc, .x = mx, .w = @as(i32, @intFromFloat(@round(x))) - mx, .pieces = pieces.items, .s = s, .n = @intCast(chars.len) };
}

/// The display line of a paragraph that has character `ch`. The last
/// display line has the end of the line.
/// True when character `ch` of a display line is in a run from right to
/// left. The end of a line counts as the direction of its last piece.
pub fn rtlAt(dl: DLine, ch: u32) bool {
    for (dl.pieces) |p| if (ch >= p.c0 and ch < p.c1) return p.level & 1 == 1;
    if (dl.pieces.len > 0) return dl.pieces[dl.pieces.len - 1].level & 1 == 1;
    return false;
}

pub fn lineOf(p: Para, ch: u32) usize {
    if (p.lines.len == 0) return 0;
    for (p.lines, 0..) |dl, k| if (ch < dl.c1) return k;
    return p.lines.len - 1;
}

/// The x of character `ch` in a display line, from the left of the
/// content: the edge of its box where its text starts, which is the right
/// edge for a character of a right-to-left run. That is the place of the
/// insert cursor before it.
pub fn xOf(w: *Widget, dl: DLine, ch: u32, a: std.mem.Allocator) i32 {
    const s = dl.s;
    for (dl.pieces) |p| {
        if (ch >= p.c1) continue;
        if (p.attrs.elide or p.tab or p.emb != null) return p.x;
        const bs = paint.charBoxes(w.app, a, s[p.b0..p.b1], p.attrs.font) catch return p.x;
        if (ch < p.c0 or ch - p.c0 >= bs.len) return p.x;
        const bx = bs[ch - p.c0];
        return p.x + @as(i32, @intFromFloat(@round(p.fx + if (bx.rtl) bx.r else bx.l)));
    }
    return dl.x + dl.w;
}

/// The box of character `ch` in a display line: its left edge from the
/// left of the content and its width, or null at the end of the line.
pub fn boxOf(w: *Widget, dl: DLine, ch: u32, a: std.mem.Allocator) ?struct { x: i32, w: i32 } {
    const s = dl.s;
    for (dl.pieces) |p| {
        if (ch >= p.c1) continue;
        if (ch < p.c0) return null;
        if (p.attrs.elide) return .{ .x = p.x, .w = 0 };
        if (p.tab or p.emb != null) return .{ .x = p.x, .w = p.w };
        const bs = paint.charBoxes(w.app, a, s[p.b0..p.b1], p.attrs.font) catch return null;
        if (ch - p.c0 >= bs.len) return null;
        const bx = bs[ch - p.c0];
        const l: i32 = @intFromFloat(@round(p.fx + bx.l));
        const r: i32 = @intFromFloat(@round(p.fx + bx.r));
        return .{ .x = p.x + l, .w = r - l };
    }
    return null;
}

/// The character of a display line that covers the x offset `x`, or the
/// end of the display line.
pub fn charAtX(w: *Widget, dl: DLine, x: i64, a: std.mem.Allocator) u32 {
    const s = dl.s;
    // The piece that covers x first: with right-to-left text the pieces
    // are not in the order of x.
    for (dl.pieces) |p| {
        if (p.attrs.elide or x < p.x or x >= p.x + p.w) continue;
        if (p.tab or p.emb != null) return p.c0;
        const bs = paint.charBoxes(w.app, a, s[p.b0..p.b1], p.attrs.font) catch return p.c0;
        const fx: f32 = @as(f32, @floatFromInt(x - p.x)) - p.fx;
        for (bs, 0..) |bx, k| {
            if (fx >= bx.l and fx < bx.r) return p.c0 + @as(u32, @intCast(k));
        }
    }
    for (dl.pieces) |p| {
        if (p.attrs.elide) continue;
        if (x >= p.x + p.w) continue;
        if (p.tab or p.emb != null or x < p.x) return p.c0;
        const bs = paint.charBoxes(w.app, a, s[p.b0..p.b1], p.attrs.font) catch return p.c0;
        // The character whose box on the screen covers x: in a
        // right-to-left run the boxes go from right to left.
        const fx: f32 = @as(f32, @floatFromInt(x - p.x)) - p.fx;
        for (bs, 0..) |bx, k| {
            if (fx >= bx.l and fx < bx.r) return p.c0 + @as(u32, @intCast(k));
        }
        return p.c1;
    }
    // Past the end: the last character of a wrapped display line, or the
    // end of the line.
    if (dl.c1 < dl.n and dl.c1 > dl.c0) return dl.c1 - 1;
    return dl.c1;
}
