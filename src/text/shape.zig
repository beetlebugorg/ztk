//! Text layout for one line of text. `shape` decodes the
//! UTF-8, maps each code point to a glyph, and places each glyph at the
//! sum of the advances and the kerning before it. Positions are device
//! pixels and are not rounded per advance. An invalid UTF-8 byte gives
//! the glyph 0 and uses one byte. `measure` caches the widths.
//!
//! The text goes in extended grapheme clusters (UAX #29, `ztcl.text`).
//! Each glyph of a cluster has the byte offset of the cluster start, so
//! the caret stops only at cluster boundaries. A code point of width 0
//! after the first one of a cluster does not move the pen: a combining
//! mark goes where the anchors of the face put it (GPOS mark-to-base and
//! mark-to-mark, `ttf.Face.markOffset`). With no anchors for the pair, a
//! mark with an advance of 0 stays at the pen (fonts draw such marks to
//! the left of the origin), and a mark with an advance is centered on
//! the base. ZWJ and the variation selectors get no glyph. The layout of
//! ztk has no ligatures; a shaper of the system has them. An Arabic
//! letter gets the glyph of its contextual form from the Presentation
//! Forms-B of a face that has them (`arabic.zig`).
//!
//! A line with right-to-left text (Arabic, Hebrew, and the other scripts
//! of Bidi_Class R and AL, Arabic digits, or a bidi control) goes in the
//! order of UAX #9 (`ztcl.text.bidi`), with the direction of its first
//! strong letter: each run of one level is shaped from left to right,
//! with the mirrored glyph of a bracket in a run of an odd level, then
//! the runs go in their visual order, and the clusters of a run of an
//! odd level go from right to left. Its glyphs have `rtl`, and the caret
//! of a cluster of them is at its right edge.
//!
//! A code point that the face of the font lacks comes from the first
//! fallback face that has it (`Fonts.addFallback`), and its glyph has
//! the number of that face.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const arabic = @import("arabic.zig");
const num = @import("../base/num.zig");
const font_mod = @import("font.zig");
const Font = font_mod.Font;
const Fonts = font_mod.Fonts;
const seg = @import("ztcl").text;
const bidi = seg.bidi;

/// Device pixels from the line origin.
pub const Glyph = @import("system.zig").Glyph;

pub const Run = struct {
    font: *Font,
    glyphs: []Glyph,
    /// Logical pixels, rounded up.
    width: i32,
    /// The end of the last advance, in device pixels.
    end_x: f32,
    /// For a line of several fonts (the spans of a text item of the
    /// canvas): a run for each piece, from left to right. The glyphs of
    /// the pieces have the places of the line. `glyphs` then has a copy of
    /// each glyph, for the caret and the index of a point: its `face` has
    /// no meaning for `font`.
    parts: []Part = &.{},

    /// A piece of a line. `x` is its left edge in device pixels, `start`
    /// and `len` its bytes in the line, `look` the index of its span, and
    /// `up` the move of its base line in logical pixels.
    pub const Part = struct { run: Run, x: f32 = 0, start: usize = 0, len: usize = 0, look: u32 = 0, up: f32 = 0 };

    pub fn deinit(r: *Run, gpa: std.mem.Allocator) void {
        gpa.free(r.glyphs);
        r.glyphs = &.{};
        for (r.parts) |p| gpa.free(p.run.glyphs);
        gpa.free(r.parts);
        r.parts = &.{};
    }

    fn logical(r: *const Run, dev: f32) i32 {
        return num.pxRound(dev / r.font.scale);
    }

    /// The x position of the caret before byte `index`, in logical pixels.
    pub fn caretX(r: *const Run, text: []const u8, index: usize) i32 {
        _ = text;
        if (!r.mixed()) {
            for (r.glyphs) |g| if (g.cluster >= index) return r.logical(g.x);
            return r.logical(r.end_x);
        }
        // The cluster that starts at `index`, or the first one after it:
        // its left edge, or its right edge from right to left.
        var best: ?usize = null;
        for (r.glyphs, 0..) |g, k| {
            if (g.cluster < index) continue;
            if (best == null or g.cluster < r.glyphs[best.?].cluster) best = k;
        }
        if (best) |k| return r.logical(r.leading(k));
        // The end of the text: after its last cluster.
        var last: ?usize = null;
        for (r.glyphs, 0..) |g, k| if (last == null or g.cluster > r.glyphs[last.?].cluster) {
            last = k;
        };
        const k = last orelse return r.logical(r.end_x);
        return r.logical(if (r.glyphs[k].rtl) r.glyphs[r.groupStart(k)].x else r.groupEnd(k));
    }

    /// The byte index of the caret stop nearest to x.
    pub fn indexAt(r: *const Run, text: []const u8, x: i32) usize {
        var best: usize = text.len;
        const fx: f32 = @floatFromInt(x);
        var best_d: f32 = @abs(@as(f32, @floatFromInt(r.caretX(text, text.len))) - fx);
        for (r.glyphs, 0..) |g, k| {
            const at = if (r.mixed()) r.leading(k) else g.x;
            const d = @abs(at / r.font.scale - fx);
            if (d < best_d) {
                best_d = d;
                best = g.cluster;
            }
        }
        return best;
    }

    /// The byte index of the character under x, as Tk picks it for a
    /// click: the cluster whose box holds x. Left of the run it is the
    /// start of the text, or its end when the leftmost glyph goes from
    /// right to left; right of the run it is the end, or the start of
    /// the rightmost cluster when that one goes from right to left.
    pub fn charUnder(r: *const Run, text: []const u8, x: i32) usize {
        if (!r.mixed()) {
            if (x >= r.caretX(text, text.len)) return text.len;
            var at: usize = 0;
            for (r.glyphs) |g| {
                if (g.cluster > at and r.caretX(text, g.cluster) <= x) at = g.cluster;
            }
            return at;
        }
        if (r.glyphs.len == 0) return text.len;
        const fx: f32 = @floatFromInt(x);
        const first = r.glyphs[0];
        if (fx < first.x / r.font.scale) return if (first.rtl) text.len else first.cluster;
        for (r.glyphs, 0..) |g, k| {
            const left = r.glyphs[r.groupStart(k)].x / r.font.scale;
            const right = r.groupEnd(k) / r.font.scale;
            if (fx >= left and fx < right) return g.cluster;
        }
        const last = r.glyphs[r.glyphs.len - 1];
        return if (last.rtl) last.cluster else text.len;
    }

    /// The boxes on the screen of the clusters with a byte index in
    /// [lo, hi), from left to right, in logical pixels: one box for a
    /// line in one direction, and a box for each piece of a selection
    /// that crosses a run of the other direction. Boxes that touch join.
    /// Past the length of `out`, the last box grows to hold the rest.
    pub fn rangeSpans(r: *const Run, text: []const u8, lo: usize, hi: usize, out: [][2]i32) usize {
        if (hi <= lo or out.len == 0) return 0;
        if (!r.mixed()) {
            out[0] = .{ r.caretX(text, lo), r.caretX(text, hi) };
            return 1;
        }
        var n: usize = 0;
        for (r.glyphs, 0..) |g, k| {
            if (k > 0 and r.glyphs[k - 1].cluster == g.cluster) continue;
            if (g.cluster < lo or g.cluster >= hi) continue;
            const left = r.logical(g.x);
            const right = r.logical(r.groupEnd(k));
            if (n > 0 and (left <= out[n - 1][1] or n == out.len)) {
                out[n - 1][1] = @max(out[n - 1][1], right);
            } else {
                out[n] = .{ left, right };
                n += 1;
            }
        }
        return n;
    }

    /// True when a glyph of the run goes from right to left.
    fn mixed(r: *const Run) bool {
        for (r.glyphs) |g| if (g.rtl) return true;
        return false;
    }

    /// The first glyph of the cluster of glyph k, in the order of the glyphs.
    fn groupStart(r: *const Run, k: usize) usize {
        var i = k;
        while (i > 0 and r.glyphs[i - 1].cluster == r.glyphs[k].cluster) i -= 1;
        return i;
    }

    /// The right edge of the cluster of glyph k: the start of the next
    /// cluster of the line, or the end.
    fn groupEnd(r: *const Run, k: usize) f32 {
        var i = k;
        while (i < r.glyphs.len and r.glyphs[i].cluster == r.glyphs[k].cluster) i += 1;
        return if (i < r.glyphs.len) r.glyphs[i].x else r.end_x;
    }

    /// The edge of the cluster of glyph k where its text starts.
    fn leading(r: *const Run, k: usize) f32 {
        return if (r.glyphs[k].rtl) r.groupEnd(k) else r.glyphs[r.groupStart(k)].x;
    }
};

const Decoded = struct { cp: u21, len: u3, valid: bool };

fn decode(text: []const u8, i: usize) Decoded {
    const len = std.unicode.utf8ByteSequenceLength(text[i]) catch return .{ .cp = 0, .len = 1, .valid = false };
    if (i + len > text.len) return .{ .cp = 0, .len = 1, .valid = false };
    const cp = std.unicode.utf8Decode(text[i..][0..len]) catch return .{ .cp = 0, .len = 1, .valid = false };
    return .{ .cp = cp, .len = @intCast(len), .valid = true };
}

/// A length in device pixels rounded to whole logical pixels.
fn wholePx(dev: f32, scale: f32) f32 {
    return @round(dev / scale) * scale;
}

pub fn ceilWidth(dev: f32, scale: f32) i32 {
    return num.pxCeil(dev / scale - 1e-3);
}

pub fn shape(gpa: std.mem.Allocator, font: *Font, text: []const u8) !Run {
    var r = if (needsBidi(text)) try shapeBidi(gpa, font, text) else try shapeLtr(gpa, font, text);
    if (font.tabular) tabulate(font, text, &r);
    if (font.tracking != 0) track(font, &r);
    return r;
}

/// Shapes a line where a tab moves the pen to the next tab stop: a
/// multiple of eight times the width of "0", as in Tk. A line with no tab
/// stays as `shape` gives it.
pub fn shapeTabbed(gpa: std.mem.Allocator, font: *Font, text: []const u8) !Run {
    return shapeTabbedAt(gpa, font, text, font, 0);
}

/// A piece of a line between its tabs: its bytes, and its left and right
/// edge in device pixels of the line.
pub const TabPiece = struct { text: []const u8, x: f32, end: f32 };

/// The pieces between the tabs of a line that `shapeTabbed` shaped, from
/// left to right, for a writer whose fonts know no tab stops. A line with
/// no tab is one piece. A tab has the level of the whole line, so the
/// letters between two tabs stay together in a line from right to left.
pub fn tabPieces(a: std.mem.Allocator, r: *const Run, text: []const u8, x: f32) ![]TabPiece {
    var out: std.ArrayListUnmanaged(TabPiece) = .empty;
    const isTab = struct {
        fn at(t: []const u8, g: Glyph) bool {
            return g.cluster < t.len and t[g.cluster] == '\t';
        }
    }.at;
    if (std.mem.indexOfScalar(u8, text, '\t') == null) {
        try out.append(a, .{ .text = text, .x = x, .end = r.end_x });
        return out.items;
    }
    const gs = r.glyphs;
    var k: usize = 0;
    while (k < gs.len) {
        if (isTab(text, gs[k])) {
            k += 1;
            continue;
        }
        const first = k;
        while (k < gs.len and !isTab(text, gs[k])) k += 1;
        const c = gs[first].cluster;
        const lo = if (std.mem.lastIndexOfScalar(u8, text[0..c], '\t')) |t| t + 1 else 0;
        const hi = std.mem.indexOfScalarPos(u8, text, c, '\t') orelse text.len;
        try out.append(a, .{ .text = text[lo..hi], .x = if (first == 0) x else gs[first].x, .end = if (k < gs.len) gs[k].x else r.end_x });
    }
    return out.items;
}

/// `shapeTabbed` for a piece of a line that starts at `at` device pixels
/// of the line. The tab stops of the line have the width of "0" in
/// `tab_font`.
pub fn shapeTabbedAt(gpa: std.mem.Allocator, font: *Font, text: []const u8, tab_font: *Font, at: f32) !Run {
    var r = try shape(gpa, font, text);
    errdefer r.deinit(gpa);
    if (std.mem.indexOfScalar(u8, text, '\t') == null) return r;
    const gs = r.glyphs;
    var zero = try shape(gpa, tab_font, "0");
    defer zero.deinit(gpa);
    const tw: f32 = @floatFromInt(@max(1, 8 * zero.width));
    // A font has no glyph for a tab, and the glyph of a missing character
    // is a box. The gap of a tab is empty: it gets the glyph of a space.
    var blank = try shape(gpa, font, " ");
    defer blank.deinit(gpa);
    var shift: f32 = 0;
    for (gs, 0..) |*g, k| {
        const natural = (if (k + 1 < gs.len) gs[k + 1].x else r.end_x) - g.x;
        g.x += shift;
        if (g.cluster < text.len and text[g.cluster] == '\t') {
            if (blank.glyphs.len == 1) {
                g.id = blank.glyphs[0].id;
                g.face = blank.glyphs[0].face;
                g.color = false;
            }
            const stop = (@floor((at + g.x) / font.scale / tw) + 1) * tw * font.scale - at;
            shift += (stop - g.x) - natural;
        }
    }
    r.end_x += shift;
    r.width = ceilWidth(r.end_x, font.scale);
    return r;
}

/// Gives each ASCII digit of a run the width of the widest digit
/// (`Font.digitWidth`), as the OpenType feature `tnum` does, for each
/// face: a narrower digit gets the rest of the width on its two sides,
/// and each glyph after it moves. A digit has no kerning with the glyphs
/// next to it, so a number of one length has one width. A digit with a
/// mark, a digit of a fallback face, and a run whose glyphs do not go
/// from left to right stay as they are.
/// `letter-spacing`: the space after each character (each cluster),
/// also after the last one, as in CSS.
fn track(font: *Font, r: *Run) void {
    const step = font.tracking * font.scale;
    var shift: f32 = 0;
    for (r.glyphs, 0..) |*g, k| {
        if (k > 0 and g.cluster != r.glyphs[k - 1].cluster) shift += step;
        g.x += shift;
    }
    if (r.glyphs.len > 0) shift += step;
    r.end_x += shift;
    r.width = ceilWidth(r.end_x, font.scale);
}

fn tabulate(font: *Font, text: []const u8, r: *Run) void {
    const gs = r.glyphs;
    if (gs.len == 0) return;
    for (1..gs.len) |k| if (gs[k].x < gs[k - 1].x) return;
    const whole = if (font.fonts) |fs| fs.whole_advances else false;
    const dw = if (whole) wholePx(font.digitWidth(), font.scale) else font.digitWidth();
    const us = font.unitScale();
    var shift: f32 = 0;
    var any = false;
    for (gs, 0..) |*g, k| {
        const next_x = if (k + 1 < gs.len) gs[k + 1].x else r.end_x;
        const step = next_x - g.x;
        const own = digitAt(gs, text, k);
        const raw = @as(f32, @floatFromInt(font.advance(g.id))) * us;
        const adv = if (whole) wholePx(raw, font.scale) else raw;
        g.x += shift;
        if (own) {
            any = true;
            g.x += if (whole) @floor((dw - adv) / 2 / font.scale) * font.scale else (dw - adv) / 2;
            shift += dw - step;
        } else if (k + 1 < gs.len and digitAt(gs, text, k + 1) and alone(gs, k)) {
            // The step to a digit loses its kerning.
            shift += adv - step;
        }
    }
    if (!any) return;
    r.end_x += shift;
    r.width = ceilWidth(r.end_x, font.scale);
}

/// True for a glyph that is the only glyph of its cluster.
fn alone(gs: []const Glyph, k: usize) bool {
    const c = gs[k].cluster;
    return (k + 1 == gs.len or gs[k + 1].cluster != c) and (k == 0 or gs[k - 1].cluster != c);
}

/// True for a glyph of the first face that is an ASCII digit alone in its cluster.
fn digitAt(gs: []const Glyph, text: []const u8, k: usize) bool {
    const c = gs[k].cluster;
    return gs[k].face == 0 and c < text.len and std.ascii.isDigit(text[c]) and alone(gs, k);
}

/// True when the first strong letter of `text`, outside the isolates,
/// runs from right to left (rules P2 and P3 of UAX #9): the paragraph
/// then has the level 1. It stops at a paragraph separator.
pub fn rtlParagraph(text: []const u8) bool {
    var depth: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        var cp: u21 = text[i];
        if (text[i] < 0xC2) {
            i += 1;
        } else {
            const d = decode(text, i);
            i += d.len;
            cp = d.cp;
        }
        switch (bidi.classOf(cp)) {
            .L => if (depth == 0) return false,
            .R, .AL => if (depth == 0) return true,
            .LRI, .RLI, .FSI => depth += 1,
            .PDI => depth -|= 1,
            .B => return false,
            else => {},
        }
    }
    return false;
}

test "textw: rtlParagraph, the first strong letter outside the isolates" {
    try std.testing.expect(rtlParagraph("\u{5e9}\u{5dc}\u{5d5}\u{5dd} abc"));
    try std.testing.expect(!rtlParagraph("abc \u{5e9}\u{5dc}"));
    try std.testing.expect(rtlParagraph("12 \u{627}\u{644}"));
    try std.testing.expect(!rtlParagraph("\u{2067}\u{5e9}\u{2069} abc"));
    try std.testing.expect(!rtlParagraph("123 ..."));
}

/// True for text with a code point that the bidirectional algorithm can
/// move: a letter of a right-to-left script, an Arabic digit, or a bidi
/// control.
pub fn needsBidi(text: []const u8) bool {
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] < 0xC2) {
            i += 1;
            continue;
        }
        const d = decode(text, i);
        i += d.len;
        if (d.cp < 0x590) continue;
        switch (bidi.classOf(d.cp)) {
            .R, .AL, .AN, .RLE, .RLO, .RLI, .FSI, .LRE, .LRO, .LRI => return true,
            else => {},
        }
    }
    return false;
}

/// `shape` for a line with right-to-left text (UAX #9).
fn shapeBidi(gpa: std.mem.Allocator, font: *Font, text: []const u8) !Run {
    var cps: std.ArrayListUnmanaged(u21) = .empty;
    defer cps.deinit(gpa);
    var starts: std.ArrayListUnmanaged(usize) = .empty;
    defer starts.deinit(gpa);
    var i: usize = 0;
    while (i < text.len) {
        const d = decode(text, i);
        try cps.append(gpa, if (d.valid) d.cp else 0xFFFD);
        try starts.append(gpa, i);
        i += d.len;
    }
    try starts.append(gpa, text.len);
    const levels = try gpa.alloc(u8, cps.items.len);
    defer gpa.free(levels);
    _ = try bidi.resolve(gpa, cps.items, .auto, levels);

    // The runs of one level, in the order of the text. A run ends only
    // at the end of a cluster, so a mark stays with its base.
    const Span = struct { lo: usize, hi: usize, level: u8 };
    var spans: std.ArrayListUnmanaged(Span) = .empty;
    defer spans.deinit(gpa);
    {
        var k: usize = 0;
        while (k < cps.items.len) {
            var e = k + 1;
            while (e < cps.items.len and levels[e] == levels[k]) e += 1;
            const lo = if (spans.items.len > 0) spans.items[spans.items.len - 1].hi else 0;
            var hi = lo;
            while (hi < starts.items[e]) hi = seg.graphemeEnd(text, hi);
            while (e < cps.items.len and starts.items[e] < hi) e += 1;
            try spans.append(gpa, .{ .lo = lo, .hi = hi, .level = levels[k] });
            k = e;
        }
    }
    // The visual order of the runs (L2 on the runs).
    const run_levels = try gpa.alloc(u8, spans.items.len);
    defer gpa.free(run_levels);
    for (spans.items, run_levels) |sp, *l| l.* = sp.level;
    const order = try gpa.alloc(usize, spans.items.len);
    defer gpa.free(order);
    bidi.reorder(run_levels, order);

    var glyphs: std.ArrayListUnmanaged(Glyph) = .empty;
    errdefer glyphs.deinit(gpa);
    var pen: f32 = 0;
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    defer buf.deinit(gpa);
    for (order) |si| {
        const sp = spans.items[si];
        const rtl = sp.level & 1 == 1;
        // A bracket of a run from right to left gets its mirrored glyph:
        // "(" shows as ")". A mirror of another UTF-8 length stays as it is,
        // so the byte offsets of the clusters hold.
        var part = text[sp.lo..sp.hi];
        if (rtl) {
            buf.clearRetainingCapacity();
            try buf.appendSlice(gpa, part);
            var j: usize = 0;
            while (j < buf.items.len) {
                const d = decode(buf.items, j);
                if (d.valid) if (bidi.mirror(d.cp)) |m| {
                    var tmp: [4]u8 = undefined;
                    const n = std.unicode.utf8Encode(m, &tmp) catch d.len;
                    if (n == d.len) @memcpy(buf.items[j..][0..n], tmp[0..n]);
                };
                j += d.len;
            }
            part = buf.items;
        }
        // A shaper of the system for right to left: it mirrors and
        // places the glyphs itself, in the order of the text.
        if (rtl) if (font.system) |s| if (s.vtable.shapeRtl) |f| {
            var got: std.ArrayListUnmanaged(Glyph) = .empty;
            defer got.deinit(gpa);
            const end = try f(s.ctx, gpa, font.sys_face, font.size * font.scale, text[sp.lo..sp.hi], &got);
            var most: u8 = 0;
            for (got.items) |g| most = @max(most, g.face);
            if (most > 0) if (font.fonts) |fs| try fs.linkSystem(font, most);
            try glyphs.ensureUnusedCapacity(gpa, got.items.len);
            var k = got.items.len;
            while (k > 0) {
                k -= 1;
                var h = got.items[k];
                h.x += pen;
                h.cluster += @intCast(sp.lo);
                h.rtl = true;
                glyphs.appendAssumeCapacity(h);
            }
            pen += end;
            continue;
        };
        var run = try shapeLtr(gpa, font, part);
        defer run.deinit(gpa);
        try glyphs.ensureUnusedCapacity(gpa, run.glyphs.len);
        if (!rtl) {
            for (run.glyphs) |g| {
                var h = g;
                h.x += pen;
                h.cluster += @intCast(sp.lo);
                glyphs.appendAssumeCapacity(h);
            }
        } else {
            // The clusters from right to left: the cluster that ends at
            // x2 in the run starts at end_x - x2.
            var k: usize = run.glyphs.len;
            while (k > 0) {
                var a = k - 1;
                while (a > 0 and run.glyphs[a - 1].cluster == run.glyphs[k - 1].cluster) a -= 1;
                const x1 = run.glyphs[a].x;
                const x2 = if (k < run.glyphs.len) run.glyphs[k].x else run.end_x;
                const at = run.end_x - x2;
                for (run.glyphs[a..k]) |g| {
                    var h = g;
                    h.x = pen + at + (g.x - x1);
                    h.cluster += @intCast(sp.lo);
                    h.rtl = true;
                    glyphs.appendAssumeCapacity(h);
                }
                k = a;
            }
        }
        pen += run.end_x;
    }
    const owned = try glyphs.toOwnedSlice(gpa);
    return .{ .font = font, .glyphs = owned, .width = ceilWidth(pen, font.scale), .end_x = pen };
}

/// `shape` for a line from left to right.
fn shapeLtr(gpa: std.mem.Allocator, font: *Font, text: []const u8) !Run {
    var glyphs: std.ArrayListUnmanaged(Glyph) = .empty;
    errdefer glyphs.deinit(gpa);
    // A font of the system with a shaper of the system.
    if (font.system) |s| if (s.vtable.shape) |f| {
        const end = try f(s.ctx, gpa, font.sys_face, font.size * font.scale, text, &glyphs);
        // The glyphs of the fallback faces of the system: the chain of
        // `font` gets a font for each face up to the last one used.
        var most: u8 = 0;
        for (glyphs.items) |g| most = @max(most, g.face);
        if (most > 0) if (font.fonts) |fs| try fs.linkSystem(font, most);
        const owned = try glyphs.toOwnedSlice(gpa);
        return .{ .font = font, .glyphs = owned, .width = ceilWidth(end, font.scale), .end_x = end };
    };
    try glyphs.ensureTotalCapacityPrecise(gpa, text.len);
    const pen = try layout(font, text, gpa, &glyphs);
    const owned = try glyphs.toOwnedSlice(gpa);
    return .{ .font = font, .glyphs = owned, .width = ceilWidth(pen, font.scale), .end_x = pen };
}

/// True for a code point that has no glyph inside a cluster: ZWJ and the
/// variation selectors.
fn invisible(cp: u21) bool {
    return cp == 0x200D or (cp >= 0xFE00 and cp <= 0xFE0F) or (cp >= 0xE0100 and cp <= 0xE01EF);
}

/// True for a code point that shows nothing when no face has a glyph for
/// it, in place of the box of a missing character: the property
/// Default_Ignorable_Code_Point of Unicode 17, such as the direction
/// marks, the zero-width spaces, and the soft hyphen (ztk#2600).
fn ignorable(cp: u21) bool {
    return switch (cp) {
        0xAD, 0x34F, 0x61C, 0x115F...0x1160, 0x17B4...0x17B5, 0x180B...0x180F => true,
        0x200B...0x200F, 0x202A...0x202E, 0x2060...0x206F, 0x3164 => true,
        0xFE00...0xFE0F, 0xFEFF, 0xFFA0, 0xFFF0...0xFFF8 => true,
        0x1BCA0...0x1BCA3, 0x1D173...0x1D17A, 0xE0000...0xE0FFF => true,
        else => false,
    };
}

/// A glyph and the font that has it: the font of the run (`face` 0) or
/// its fallback font number `face`.
const Picked = struct { font: *Font, gid: u16, face: u8 };

/// The glyph of `cp`: from `first` when that font has it, else from
/// `font`, else from the first fallback font of `font` that has it.
/// With none, the glyph 0 of `font`.
fn pick(font: *Font, first: Picked, cp: u21) Picked {
    if (first.font != font) {
        const g = first.font.glyph(cp);
        if (g != 0) return .{ .font = first.font, .gid = g, .face = first.face };
    }
    const g = font.glyph(cp);
    if (g != 0 or font.system != null) return .{ .font = font, .gid = g, .face = 0 };
    if (fromChain(font, cp)) |p| return p;
    // A face of the system that has the code point (ztk#2392).
    if (font.fonts) |fs| if (fs.coverMiss(cp)) if (fromChain(font, cp)) |p| return p;
    return .{ .font = font, .gid = 0, .face = 0 };
}

/// True when `font`, a fallback font of it, or a font of the system has a
/// glyph for `cp`.
pub fn has(font: *Font, cp: u21) bool {
    return pick(font, .{ .font = font, .gid = 0, .face = 0 }, cp).gid != 0;
}

/// The glyph of a base with the emoji variation selector: a color
/// image, else as `pick`, but not from the bundled symbol face
/// (`Fonts.symbols`, ztk#630). Its text form is not the color form that
/// the selector asks for, and a face of the system can have that form.
fn pickEmoji(font: *Font, first: Picked, cp: u21) Picked {
    if (pickColor(font, cp)) |p| return p;
    // A face of outlines that came earlier must not hide a color image.
    if (font.system == null) if (font.fonts) |fs| if (fs.coverColor(cp)) if (pickColor(font, cp)) |p| return p;
    if (first.font != font) {
        const g = first.font.glyph(cp);
        if (g != 0 and !isSymbols(first.font)) return .{ .font = first.font, .gid = g, .face = first.face };
    }
    const g = font.glyph(cp);
    if (g != 0 or font.system != null) return .{ .font = font, .gid = g, .face = 0 };
    if (chainFrom(font, cp, true)) |p| return p;
    if (font.fonts) |fs| if (fs.coverMiss(cp)) if (chainFrom(font, cp, true)) |p| return p;
    // No face has a color form: the outline of the symbol face, and not an
    // empty box.
    if (fromChain(font, cp)) |p| return p;
    return .{ .font = font, .gid = 0, .face = 0 };
}

fn isSymbols(f: *const Font) bool {
    return f.system == null and Fonts.symbols.len > 0 and f.face.data.ptr == Fonts.symbols.ptr;
}

/// The glyph of `cp` from the first fallback font of `font` that has it.
fn fromChain(font: *Font, cp: u21) ?Picked {
    return chainFrom(font, cp, false);
}

/// `fromChain`, with the bundled symbol face left out when `no_symbols`.
fn chainFrom(font: *Font, cp: u21, no_symbols: bool) ?Picked {
    var f = font.fallback;
    var k: u8 = 1;
    while (f) |x| : (k += 1) {
        if (no_symbols and isSymbols(x)) {
            f = x.fallback;
            continue;
        }
        const fg = x.glyph(cp);
        if (fg != 0) return .{ .font = x, .gid = fg, .face = k };
        f = x.fallback;
    }
    return null;
}

/// The glyph of `cp`, the code point at byte `i` of `text`: an Arabic
/// letter gets the glyph of its contextual form (`arabic.form`) when a
/// face has one (ztk#2391).
fn pickForm(font: *Font, base: Picked, text: []const u8, i: usize, cp: u21) Picked {
    if (arabic.lamAlef(text, i, cp)) |lig| {
        const p = pick(font, base, lig);
        if (p.gid != 0) return p;
    }
    const f = arabic.form(text, i, cp);
    if (f != cp) {
        const p = pick(font, base, f);
        if (p.gid != 0) return p;
    }
    return pick(font, base, cp);
}

/// The end of the stretch of clusters from the cluster that ends at
/// `end`, whose first code points fall to the fallback font `last`, with
/// the spaces between them: a phrase of Arabic or Hebrew stays one
/// stretch, so its words keep their order from right to left. Only a
/// stretch from right to left takes a space: a space after Hangul or Han
/// keeps the face of the font, whose width is the width of the other
/// spaces of the line.
fn stretchEnd(font: *Font, last: *Font, text: []const u8, end: usize, rtl: bool) usize {
    const none: Picked = .{ .font = font, .gid = 0, .face = 0 };
    var stop = end;
    var k = end;
    while (k < text.len) {
        const d = decode(text, k);
        if (!d.valid) break;
        const e = seg.graphemeEnd(text, k);
        if (d.cp == ' ' and rtl) {
            k = e;
            continue;
        }
        if (pick(font, none, d.cp).font != last) break;
        k = e;
        stop = e;
    }
    return stop;
}

/// The glyph of `cp` from the first fallback font of `font` with color
/// images that has it, or null: for a base with the emoji variation
/// selector (U+FE0F) after it, which asks for the color form where the
/// face of the font has a text form.
fn pickColor(font: *Font, cp: u21) ?Picked {
    if (font.system != null) return null;
    var f = font.fallback;
    var k: u8 = 1;
    while (f) |x| : (k += 1) {
        if (x.face.hasColor()) {
            const g = x.glyph(cp);
            if (g != 0) return .{ .font = x, .gid = g, .face = k };
        }
        f = x.fallback;
    }
    return null;
}

/// True when the cluster `text` has the emoji variation selector.
fn wantsEmoji(text: []const u8) bool {
    return std.mem.indexOf(u8, text, "\u{FE0F}") != null;
}

/// True for an emoji modifier (a skin tone). After a base with a color
/// image it gets no glyph: the face has the toned image only as a
/// ligature, which this layout does not read.
fn toneModifier(cp: u21) bool {
    return cp >= 0x1F3FB and cp <= 0x1F3FF;
}

/// The most code points of a cluster that `colorCluster` reads.
const max_cluster = 32;

/// True for a code point of an emoji sequence that has no glyph of its
/// own when no ligature took it: ZWJ, a skin tone, and a tag character.
fn sequencePart(cp: u21) bool {
    return cp == 0x200D or toneModifier(cp) or (cp >= 0xE0020 and cp <= 0xE007F);
}

/// Places the cluster `text` with the color face of `first`: the glyphs
/// of its code points with no variation selector, then the ligatures of
/// the face (`ttf.Face.ligature`) from the left, so a flag, a toned
/// emoji, a keycap, and a ZWJ sequence become one glyph. A part that no
/// ligature took shows as its own glyph, except the parts of
/// `sequencePart`. False, with no glyph added, when the cluster is too
/// long or the face lacks a code point that needs a glyph.
fn colorCluster(first: Picked, text: []const u8, at: u32, pen: *f32, gpa: std.mem.Allocator, out: ?*std.ArrayListUnmanaged(Glyph)) !bool {
    const font = first.font;
    var ids: [max_cluster]u16 = undefined;
    // The code point of a glyph, or 0 for a ligature.
    var cps: [max_cluster]u21 = undefined;
    var n: usize = 0;
    var j: usize = 0;
    while (j < text.len) {
        const d = decode(text, j);
        j += d.len;
        if (!d.valid) return false;
        if (invisible(d.cp) and d.cp != 0x200D) continue;
        if (n == max_cluster) return false;
        ids[n] = if (n == 0) first.gid else font.glyph(d.cp);
        if (ids[n] == 0 and !sequencePart(d.cp)) return false;
        cps[n] = d.cp;
        n += 1;
    }
    var pos: usize = 0;
    while (pos < n) {
        const r = font.face.ligature(ids[pos..n]) orelse {
            pos += 1;
            continue;
        };
        ids[pos] = r.glyph;
        cps[pos] = 0;
        std.mem.copyForwards(u16, ids[pos + 1 .. n - (r.len - 1)], ids[pos + r.len .. n]);
        std.mem.copyForwards(u21, cps[pos + 1 .. n - (r.len - 1)], cps[pos + r.len .. n]);
        n -= r.len - 1;
    }
    const us = font.unitScale();
    for (ids[0..n], cps[0..n], 0..) |id, cp, k| {
        if (k > 0 and cp != 0 and sequencePart(cp)) continue;
        if (out) |o| try o.append(gpa, .{ .id = id, .x = pen.*, .y = 0, .cluster = at, .face = first.face });
        pen.* += @as(f32, @floatFromInt(font.advance(id))) * us;
    }
    return true;
}

/// Places the glyphs of `text` with the built-in faces, by clusters, and
/// gives the end of the pen. With no list, it only measures. A code
/// point that the face of the font lacks comes from a fallback face
/// (`pick`), with the advance of that face.
fn layout(font: *Font, text: []const u8, gpa: std.mem.Allocator, out: ?*std.ArrayListUnmanaged(Glyph)) !f32 {
    var pen: f32 = 0;
    var prev: ?Picked = null;
    // The classic look of Tk on X11 places each glyph at a whole pixel.
    const whole = if (font.fonts) |fs| fs.whole_advances else false;
    var i: usize = 0;
    while (i < text.len) {
        const end = seg.graphemeEnd(text, i);
        const at = std.math.cast(u32, i) orelse std.math.maxInt(u32);
        var base_x = pen;
        var base_adv: f32 = 0;
        var base: Picked = .{ .font = font, .gid = 0, .face = 0 };
        // The last mark of the cluster and its place, for a mark on a mark.
        var last_mark: ?struct { gid: u16, face: u8, x: f32, y: f32 } = null;
        // A stretch of clusters that falls to a fallback font with a shaper
        // of its own (the fonts of the browser): that shaper places it.
        if (font.fallback != null) {
            const d0 = decode(text, i);
            if (d0.valid) {
                const first = pick(font, base, d0.cp);
                if (first.face > 0) if (first.font.system) |s| if (s.vtable.shape) |shaper| {
                    const stop = stretchEnd(font, first.font, text, end, switch (bidi.classOf(d0.cp)) {
                        .R, .AL => true,
                        else => false,
                    });
                    var part: std.ArrayListUnmanaged(Glyph) = .empty;
                    defer part.deinit(gpa);
                    const w = try shaper(s.ctx, gpa, first.font.sys_face, first.font.size * first.font.scale, text[i..stop], &part);
                    if (out) |o| for (part.items) |g| try o.append(gpa, .{ .id = g.id, .x = pen + g.x, .y = g.y, .cluster = at + g.cluster, .face = first.face, .color = g.color });
                    pen += w;
                    prev = null;
                    i = stop;
                    continue;
                };
            }
        }
        const emoji = font.fallback != null and wantsEmoji(text[i..end]);
        // A cluster of more than one code point whose base has a color
        // image: the ligatures of the face make it one glyph.
        if (font.fallback != null) {
            const d0 = decode(text, i);
            if (d0.valid and i + d0.len < end) {
                const first = if (emoji) pickEmoji(font, base, d0.cp) else pick(font, base, d0.cp);
                if (first.font.system == null and first.font.face.hasColor()) {
                    if (try colorCluster(first, text[i..end], at, &pen, gpa, out)) {
                        prev = first;
                        i = end;
                        continue;
                    }
                }
            }
        }
        var j = i;
        while (j < end) {
            const d = decode(text, j);
            if (j > i and d.valid and toneModifier(d.cp) and base.font.face.hasColor()) {
                j += d.len;
                continue;
            }
            // An alef after a lam is in the glyph of the ligature of the
            // lam, when a face has it (ztk#2391).
            if (d.valid) if (arabic.afterLam(text, j, d.cp)) |li| {
                if (pick(font, base, arabic.lamAlef(text, li, 0x0644).?).gid != 0) {
                    j += d.len;
                    continue;
                }
            };
            const got: Picked = if (!d.valid)
                .{ .font = font, .gid = 0, .face = 0 }
            else if (emoji and j == i)
                pickEmoji(font, base, d.cp)
            else
                pickForm(font, base, text, j, d.cp);
            // The caret finds the place of a character with no glyph at the
            // next glyph (`Run.caretX`).
            if (got.gid == 0 and d.valid and got.font.system == null and ignorable(d.cp)) {
                j += d.len;
                continue;
            }
            const us = got.font.unitScale();
            const raw = @as(f32, @floatFromInt(got.font.advance(got.gid))) * us;
            const adv = if (whole) wholePx(raw, font.scale) else raw;
            if (j > i and d.valid and seg.props(d.cp).width == 0) {
                if (!invisible(d.cp)) {
                    var x = if (adv == 0) pen else base_x + (base_adv - adv) / 2;
                    var y: f32 = 0;
                    // The anchors of the face place the mark: on the last
                    // mark of the cluster, or on the base. The y of a
                    // glyph goes down, and the y of the font goes up.
                    // The anchors apply inside one face.
                    if (got.font.system == null) {
                        const on_mark = if (last_mark) |m| if (m.face == got.face) if (got.font.face.markOffset(m.gid, got.gid, true)) |off| .{ m, off } else null else null else null;
                        if (on_mark) |r| {
                            x = r[0].x + @as(f32, @floatFromInt(r[1][0])) * us;
                            y = r[0].y - @as(f32, @floatFromInt(r[1][1])) * us;
                        } else if (got.face == base.face) {
                            if (got.font.face.markOffset(base.gid, got.gid, false)) |off| {
                                x = base_x + @as(f32, @floatFromInt(off[0])) * us;
                                y = -@as(f32, @floatFromInt(off[1])) * us;
                            }
                        }
                    }
                    last_mark = .{ .gid = got.gid, .face = got.face, .x = x, .y = y };
                    if (out) |o| try o.append(gpa, .{ .id = got.gid, .x = x, .y = y, .cluster = at, .face = got.face });
                }
            } else {
                // The kerning applies inside one face.
                if (prev) |p| if (p.face == got.face) {
                    const k = @as(f32, @floatFromInt(got.font.kern(p.gid, got.gid))) * us;
                    pen += if (whole) wholePx(k, font.scale) else k;
                };
                base_x = pen;
                base_adv = adv;
                base = got;
                last_mark = null;
                if (out) |o| try o.append(gpa, .{ .id = got.gid, .x = pen, .y = 0, .cluster = at, .face = got.face });
                pen += adv;
                prev = got;
            }
            j += d.len;
        }
        i = end;
    }
    return pen;
}

/// The most code points of width 0 in a row in `text`: the marks that
/// `layout` can put one on top of the other (mark-to-mark). Text in ASCII
/// has none, and costs one look at its bytes.
pub fn stackedMarks(text: []const u8) usize {
    const start = for (text, 0..) |c, k| {
        if (c >= 0x80) break k;
    } else return 0;
    var most: usize = 0;
    var n: usize = 0;
    var i = start;
    while (i < text.len) {
        const d = decode(text, i);
        i += d.len;
        n = if (d.valid and seg.props(d.cp).width == 0) n + 1 else 0;
        most = @max(most, n);
    }
    return most;
}

/// The width of a line in logical pixels. The result is cached.
pub fn measure(fonts: *Fonts, font: *Font, text: []const u8) i32 {
    if (text.len == 0) return 0;
    var stack: [256]u8 = undefined;
    const gpa = fonts.gpa;
    const key_len = 8 + text.len;
    const heap = if (key_len > stack.len) gpa.alloc(u8, key_len) catch return computeWidth(gpa, font, text) else null;
    defer if (heap) |h| gpa.free(h);
    const key = if (heap) |h| h else stack[0..key_len];
    std.mem.writeInt(u64, key[0..8], @intFromPtr(font), .little);
    @memcpy(key[8..], text);
    if (fonts.widths.get(key)) |w| return w;
    const w = computeWidth(gpa, font, text);
    if (fonts.widths.count() >= 4096) fonts.dropWidths();
    const owned = gpa.dupe(u8, key) catch return w;
    fonts.widths.put(gpa, owned, w) catch gpa.free(owned);
    return w;
}

/// The run of `text` in `font` from the cache of `fonts`, shaped at its
/// first use. The cache owns the glyphs: the caller does not deinit the
/// run, and keeps it only until the next call that can change the cache.
/// The cache holds at most 4096 lines, as the cache of `measure`.
pub fn cached(fonts: *Fonts, font: *Font, text: []const u8) !Run {
    var stack: [256]u8 = undefined;
    const gpa = fonts.gpa;
    const key_len = 8 + text.len;
    const heap = if (key_len > stack.len) try gpa.alloc(u8, key_len) else null;
    defer if (heap) |h| gpa.free(h);
    const key = if (heap) |h| h else stack[0..key_len];
    std.mem.writeInt(u64, key[0..8], @intFromPtr(font), .little);
    @memcpy(key[8..], text);
    if (fonts.runs.get(key)) |r| return .{ .font = font, .glyphs = r.glyphs, .width = r.width, .end_x = r.end_x };
    return put(fonts, font, text, key);
}

fn put(fonts: *Fonts, font: *Font, text: []const u8, key: []const u8) !Run {
    const gpa = fonts.gpa;
    var run = try shape(gpa, font, text);
    errdefer run.deinit(gpa);
    if (fonts.runs.count() >= 4096) fonts.clearRuns();
    const owned = try gpa.dupe(u8, key);
    errdefer gpa.free(owned);
    try fonts.runs.put(gpa, owned, .{ .glyphs = run.glyphs, .width = run.width, .end_x = run.end_x });
    return run;
}

fn computeWidth(gpa: std.mem.Allocator, font: *Font, text: []const u8) i32 {
    if (font.tracking != 0) {
        var run = shape(gpa, font, text) catch return 0;
        defer run.deinit(gpa);
        return run.width;
    }
    if (font.tabular and std.mem.indexOfAny(u8, text, "0123456789") != null) {
        var run = shape(gpa, font, text) catch return 0;
        defer run.deinit(gpa);
        return run.width;
    }
    if (font.system) |s| if (s.vtable.shape != null) {
        var run = shape(gpa, font, text) catch return 0;
        defer run.deinit(gpa);
        return run.width;
    };
    const pen = layout(font, text, gpa, null) catch return 0;
    return ceilWidth(pen, font.scale);
}

test {
    _ = arabic;
}
