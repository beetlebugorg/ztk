//! The TrueType font parser. It reads these tables:
//! head, hhea, maxp, hmtx, name, cmap (formats 4 and 12), loca, glyf
//! (simple and composite glyphs), and the pair adjustment lookups of the
//! `kern` feature in GPOS (formats 1 and 2, also inside extension
//! lookups), and the mark-to-base and mark-to-mark lookups of GPOS
//! (format 1, at most 16 subtables), the ligature lookups of GSUB, and
//! the color bitmaps of sbix and of CBDT with CBLC, and the ligature
//! subtables of the AAT table morx (morx.zig). A face with CBDT and CBLC
//! needs no glyf table. All numbers in the file are big-endian. Each read
//! checks its offset against the length of the data, so a bad or cut font
//! gives `error.BadFont` and never a read outside the data. The limits
//! are 16 384 points for one glyph, 64 kerning subtables, and 8 levels
//! of composite glyphs. The outlines of a font with the table `CFF ` in
//! place of `glyf` come from cff.zig. A font with the table `CFF2` gives
//! `error.Unsupported`, and so does a font with variation tables, except
//! through `initVariable`: its outlines at a point on the axes come from
//! `outlineAt` with the deltas of `gvar` (vary.zig).
//! `KernIndex` holds the coverage index and the classes of each glyph
//! for each kerning subtable, so `kerningIndexed` looks a pair up with
//! no search of those tables. A coverage or class table that is not
//! sorted gets no index, and its face keeps the searches.
//! The source is the OpenType specification (see docs/references/rendering.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
pub const vary = @import("vary.zig");
const morx_mod = @import("morx.zig");
const cff_mod = @import("cff.zig");

pub const Point = struct { x: f32, y: f32, on_curve: bool };

pub const Outline = struct {
    points: []const Point,
    /// The index of the last point of each contour.
    contour_ends: []const u16,

    pub fn deinit(o: Outline, gpa: std.mem.Allocator) void {
        gpa.free(o.points);
        gpa.free(o.contour_ends);
    }
};

const max_points = 16384;
const max_kern = 64;
const max_depth = 8;
const max_components = 64;
/// The most steps of the walk over the GPOS lists. Three nested counts of
/// 16 bits are a font input, so the walk needs a limit of its own.
const max_kern_steps = 1 << 16;

const Err = error{BadFont};
const VaryError = error{ BadFont, Unsupported, OutOfMemory };

fn allZero(c: []const i16) bool {
    for (c) |v| if (v != 0) return false;
    return true;
}

fn be16(d: []const u8, o: usize) Err!u16 {
    if (o > d.len or d.len - o < 2) return error.BadFont;
    return std.mem.readInt(u16, d[o..][0..2], .big);
}

fn be16s(d: []const u8, o: usize) Err!i16 {
    return @bitCast(try be16(d, o));
}

fn be32(d: []const u8, o: usize) Err!u32 {
    if (o > d.len or d.len - o < 4) return error.BadFont;
    return std.mem.readInt(u32, d[o..][0..4], .big);
}

/// The offset `base + more` in the table `d`. A sum past the end of the
/// table is an error here, so it cannot wrap where usize has 32 bits, and
/// a small number added to the result cannot wrap either.
fn within(d: []const u8, base: usize, more: u64) Err!usize {
    if (base > d.len or more > d.len - base) return error.BadFont;
    return base + @as(usize, @intCast(more));
}

fn u8at(d: []const u8, o: usize) Err!u8 {
    if (o >= d.len) return error.BadFont;
    return d[o];
}

// ---- composite glyph records ----

const comp_words: u16 = 0x0001;
const comp_xy_values: u16 = 0x0002;
const comp_round_xy: u16 = 0x0004;
const comp_one_scale: u16 = 0x0008;
const comp_more: u16 = 0x0020;
const comp_xy_scale: u16 = 0x0040;
const comp_two_by_two: u16 = 0x0080;
const comp_scaled_offset: u16 = 0x0800;
const comp_unscaled_offset: u16 = 0x1000;

/// A 2 by 2 matrix. A point (x, y) goes to (xx * x + yx * y, xy * x + yy * y).
const Matrix = struct {
    xx: f32 = 1,
    xy: f32 = 0,
    yx: f32 = 0,
    yy: f32 = 1,

    fn applyVector(m: Matrix, v: [2]f32) [2]f32 {
        return .{ m.xx * v[0] + m.yx * v[1], m.xy * v[0] + m.yy * v[1] };
    }

    fn apply(m: Matrix, p: Point) Point {
        const v = m.applyVector(.{ p.x, p.y });
        return .{ .x = v[0], .y = v[1], .on_curve = p.on_curve };
    }
};

/// One component record.
const Component = struct {
    flags: u16,
    glyph: u16,
    arg1: i32,
    arg2: i32,
    map: Matrix,
};

// ---- simple glyph flags (OpenType, glyf table) ----

const flag_on_curve: u8 = 0x01;
const flag_x_short: u8 = 0x02;
const flag_y_short: u8 = 0x04;
const flag_repeat: u8 = 0x08;
const flag_x_same_or_positive: u8 = 0x10;
const flag_y_same_or_positive: u8 = 0x20;

/// Expands the run-length coded flags into `out`. A repeat count says how
/// many more points have the flag. A run past the last point is an error.
/// Returns the offset of the byte after the flags.
fn expandFlags(d: []const u8, first: usize, out: []u8) Err!usize {
    var at = first;
    var filled: usize = 0;
    while (filled < out.len) {
        const flag = try u8at(d, at);
        at += 1;
        var run: usize = 1;
        if (flag & flag_repeat != 0) {
            run += try u8at(d, at);
            at += 1;
        }
        if (run > out.len - filled) return error.BadFont;
        @memset(out[filled..][0..run], flag);
        filled += run;
    }
    return at;
}

/// One coordinate axis of a simple glyph: its two flag bits.
const Axis = struct { short: u8, same_or_positive: u8 };

/// Reads one delta of a coordinate. Returns the delta and moves `at`.
fn readDelta(d: []const u8, at: *usize, flag: u8, axis: Axis) Err!i32 {
    const marked = flag & axis.same_or_positive != 0;
    if (flag & axis.short != 0) {
        const size: i32 = try u8at(d, at.*);
        at.* += 1;
        return if (marked) size else -size;
    }
    if (marked) return 0;
    const delta = try be16s(d, at.*);
    at.* += 2;
    return delta;
}

// ---- cmap format 4 (OpenType, cmap table) ----

/// The parallel arrays of a format 4 subtable.
const SegmentMap = struct {
    table: []const u8,
    segments: usize,

    const end_codes = 14;

    fn of(table: []const u8) Err!SegmentMap {
        return .{ .table = table, .segments = (try be16(table, 6)) / 2 };
    }

    fn endCode(m: SegmentMap, i: usize) Err!u16 {
        return be16(m.table, end_codes + 2 * i);
    }

    fn startCode(m: SegmentMap, i: usize) Err!u16 {
        // A reserved word follows the array of end codes.
        return be16(m.table, end_codes + 2 * m.segments + 2 + 2 * i);
    }

    fn idDelta(m: SegmentMap, i: usize) Err!u16 {
        return be16(m.table, end_codes + 4 * m.segments + 2 + 2 * i);
    }

    /// The position of the idRangeOffset word of a segment.
    fn rangeWord(m: SegmentMap, i: usize) usize {
        return end_codes + 6 * m.segments + 2 + 2 * i;
    }

    /// The first segment whose end code is at least `code`.
    fn segmentOf(m: SegmentMap, code: u16) Err!?usize {
        var low: usize = 0;
        var count = m.segments;
        while (count > 0) {
            const half = count / 2;
            if ((try m.endCode(low + half)) < code) {
                low += half + 1;
                count -= half + 1;
            } else count = half;
        }
        return if (low < m.segments) low else null;
    }

    /// The glyph of a character code. All sums are modulo 65536.
    fn glyph(m: SegmentMap, code: u16) Err!u16 {
        const seg = (try m.segmentOf(code)) orelse return 0;
        const first = try m.startCode(seg);
        if (code < first) return 0;
        const delta = try m.idDelta(seg);
        const word = m.rangeWord(seg);
        const range = try be16(m.table, word);
        if (range == 0) return code +% delta;
        // The offset counts from the idRangeOffset word itself.
        const stored = try be16(m.table, word + range + 2 * @as(usize, code - first));
        return if (stored == 0) 0 else stored +% delta;
    }
};

/// A read position in the glyph data. Each read checks the length.
const Cursor = struct {
    d: []const u8,
    pos: usize,

    fn take16(c: *Cursor) Err!u16 {
        const v = try be16(c.d, c.pos);
        c.pos += 2;
        return v;
    }

    fn takeF2dot14(c: *Cursor) Err!f32 {
        const v: i16 = @bitCast(try c.take16());
        return @as(f32, @floatFromInt(v)) / 16384.0;
    }

    fn component(c: *Cursor) Err!Component {
        const flags = try c.take16();
        const glyph = try c.take16();
        var a1: i32 = undefined;
        var a2: i32 = undefined;
        const signed = flags & comp_xy_values != 0;
        if (flags & comp_words != 0) {
            const x = try c.take16();
            const y = try c.take16();
            a1 = if (signed) @as(i32, @as(i16, @bitCast(x))) else @as(i32, x);
            a2 = if (signed) @as(i32, @as(i16, @bitCast(y))) else @as(i32, y);
        } else {
            const x = try u8at(c.d, c.pos);
            const y = try u8at(c.d, c.pos + 1);
            c.pos += 2;
            a1 = if (signed) @as(i32, @as(i8, @bitCast(x))) else @as(i32, x);
            a2 = if (signed) @as(i32, @as(i8, @bitCast(y))) else @as(i32, y);
        }
        var m: Matrix = .{};
        if (flags & comp_one_scale != 0) {
            const s = try c.takeF2dot14();
            m = .{ .xx = s, .yy = s };
        } else if (flags & comp_xy_scale != 0) {
            m.xx = try c.takeF2dot14();
            m.yy = try c.takeF2dot14();
        } else if (flags & comp_two_by_two != 0) {
            m.xx = try c.takeF2dot14();
            m.xy = try c.takeF2dot14();
            m.yx = try c.takeF2dot14();
            m.yy = try c.takeF2dot14();
        }
        return .{ .flags = flags, .glyph = glyph, .arg1 = a1, .arg2 = a2, .map = m };
    }
};

const KernSub = struct { off: u32, lookup: u16 };

/// The kerning subtables of a face as flat tables by glyph, for
/// `Face.kerningIndexed`. For subtable `k` and glyph `g`, at `k * n + g`:
/// the coverage index of `g` as the first glyph of a pair (or `none`),
/// and for a subtable of format 2 the class of `g` as the first glyph
/// and as the second. `build` walks each coverage table and class table
/// once, with a budget of steps, so a bad font gives `error.BadFont`
/// and the caller keeps the searches.
pub const KernIndex = struct {
    n: u16,
    cov: []u16,
    c1: []u16,
    c2: []u16,
    subs: [max_kern]Sub = undefined,

    pub const none: u16 = 0xffff;
    /// The most entries of one table: the three tables have at most 6 MB.
    /// A larger face keeps the searches.
    const max_entries = 1 << 20;

    /// The header of a subtable: its format, the format of the value
    /// record of the first glyph, the count of the pair sets (format 1)
    /// or of the classes (format 2), and the size of a value record pair.
    pub const Sub = struct { format: u16 = 0, fmt1: u16 = 0, n1: u16 = 0, n2: u16 = 0, rec_size: usize = 0 };

    pub fn build(gpa: std.mem.Allocator, f: *const Face) (std.mem.Allocator.Error || Err)!KernIndex {
        const n: usize = f.glyph_count;
        const total = n * f.kern_count;
        if (total > max_entries) return error.BadFont;
        const cov = try gpa.alloc(u16, total);
        errdefer gpa.free(cov);
        const c1 = try gpa.alloc(u16, total);
        errdefer gpa.free(c1);
        const c2 = try gpa.alloc(u16, total);
        errdefer gpa.free(c2);
        @memset(cov, none);
        @memset(c1, 0);
        @memset(c2, 0);
        var ix: KernIndex = .{ .n = f.glyph_count, .cov = cov, .c1 = c1, .c2 = c2 };
        const g = f.gpos;
        // Each table gets at most 4 steps for each glyph of the face.
        const budget = 4 * n + 64;
        for (f.kern[0..f.kern_count], 0..) |ks, k| {
            const sub: usize = ks.off;
            const row = cov[k * n ..][0..n];
            const format = try be16(g, sub);
            const fmt1 = try be16(g, sub + 4);
            const fmt2 = try be16(g, sub + 6);
            const vs = Face.valueSize(fmt1) + Face.valueSize(fmt2);
            try fillCoverage(g, sub + try be16(g, sub + 2), row, budget);
            switch (format) {
                1 => ix.subs[k] = .{ .format = 1, .fmt1 = fmt1, .n1 = try be16(g, sub + 8), .rec_size = vs },
                2 => {
                    ix.subs[k] = .{ .format = 2, .fmt1 = fmt1, .n1 = try be16(g, sub + 12), .n2 = try be16(g, sub + 14), .rec_size = vs };
                    try fillClasses(g, sub + try be16(g, sub + 8), c1[k * n ..][0..n], budget);
                    try fillClasses(g, sub + try be16(g, sub + 10), c2[k * n ..][0..n], budget);
                },
                else => return error.BadFont,
            }
        }
        return ix;
    }

    pub fn deinit(ix: *KernIndex, gpa: std.mem.Allocator) void {
        gpa.free(ix.cov);
        gpa.free(ix.c1);
        gpa.free(ix.c2);
    }

    /// The coverage index of each glyph of a coverage table, in `row`.
    /// The search of `coverageIndex` needs sorted entries, so a table that
    /// is not sorted, or has an overlap, keeps the searches: it gives
    /// `error.BadFont` here.
    fn fillCoverage(g: []const u8, off: usize, row: []u16, budget: usize) Err!void {
        const format = try be16(g, off);
        const count = try be16(g, off + 2);
        var steps: usize = 0;
        var last: i32 = -1;
        switch (format) {
            1 => for (0..count) |i| {
                const glyph = try be16(g, off + 4 + i * 2);
                if (@as(i32, glyph) <= last) return error.BadFont;
                last = glyph;
                if (glyph < row.len) row[glyph] = @intCast(i);
            },
            2 => for (0..count) |i| {
                const rec = off + 4 + i * 6;
                const start = try be16(g, rec);
                const end = try be16(g, rec + 2);
                const first = try be16(g, rec + 4);
                if (end < start or @as(i32, start) <= last) return error.BadFont;
                last = end;
                var glyph: usize = start;
                while (glyph <= end and glyph < row.len) : (glyph += 1) {
                    steps += 1;
                    if (steps > budget) return error.BadFont;
                    const v = @as(usize, first) + (glyph - start);
                    if (v >= none) return error.BadFont;
                    row[glyph] = @intCast(v);
                }
            },
            else => return error.BadFont,
        }
    }

    /// The class of each glyph of a class table, in `row`. A glyph with
    /// no entry keeps the class 0.
    fn fillClasses(g: []const u8, off: usize, row: []u16, budget: usize) Err!void {
        const format = try be16(g, off);
        var steps: usize = 0;
        switch (format) {
            1 => {
                const start = try be16(g, off + 2);
                const count = try be16(g, off + 4);
                for (0..count) |i| {
                    const glyph = @as(usize, start) + i;
                    if (glyph >= row.len) break;
                    row[glyph] = try be16(g, off + 6 + i * 2);
                }
            },
            2 => {
                const count = try be16(g, off + 2);
                // A search of the sorted ranges finds one range for a
                // glyph; with overlaps that is not always the first, so a
                // table with overlaps keeps the searches.
                var last_end: i32 = -1;
                for (0..count) |i| {
                    const rec = off + 4 + i * 6;
                    const start = try be16(g, rec);
                    const end = try be16(g, rec + 2);
                    const class = try be16(g, rec + 4);
                    if (end < start or @as(i32, start) <= last_end) return error.BadFont;
                    last_end = end;
                    var glyph: usize = start;
                    while (glyph <= end and glyph < row.len) : (glyph += 1) {
                        steps += 1;
                        if (steps > budget) return error.BadFont;
                        row[glyph] = class;
                    }
                }
            },
            else => return error.BadFont,
        }
    }
};

/// The point with a number: a real point, or one of the four phantom
/// points that follow the real points. A phantom point of a component
/// gets the transform of the component.
fn pointOrPhantom(real: []const Point, phantoms: *const [4]Point, number: usize, map: Matrix) Err!Point {
    if (number < real.len) return real[number];
    const extra = number - real.len;
    if (extra >= phantoms.len) return error.BadFont;
    return map.apply(phantoms[extra]);
}

pub const DecorationLine = struct { top: i16 = 0, thickness: i16 = 0 };

pub const Face = struct {
    data: []const u8,
    units_per_em: u16,
    ascent: i16,
    descent: i16,
    line_gap: i16,
    /// `sCapHeight` of `OS/2` (version 2 and later), or 0.
    cap_height: i16 = 0,
    /// The underline of `post` and the strikeout of `OS/2`: the top of
    /// each line above the baseline and its thickness, or 0 with no such
    /// table.
    underline: DecorationLine = .{},
    strikeout: DecorationLine = .{},
    /// A pixel font (`font-smooth: never` of `@font-face`): each glyph
    /// image has only full and empty pixels, and its origin is a whole
    /// pixel.
    pixel: bool = false,
    glyph_count: u16,
    num_hmetrics: u16,
    loca_long: bool,
    hmtx: []const u8,
    loca: []const u8,
    glyf: []const u8,
    cmap: []const u8,
    cmap_format: u16,
    gpos: []const u8,
    kern: [max_kern]KernSub = undefined,
    kern_count: u8 = 0,
    marks: [max_marks]MarkSub = undefined,
    mark_count: u8 = 0,
    /// The `GSUB` table and its ligature subtables (lookup type 4), by
    /// their offsets, for the emoji sequences of a color face.
    gsub: []const u8 = &.{},
    /// The ligature subtables of the AAT table `morx` (morx.zig).
    morx: morx_mod.Morx = .{},
    ligs: [max_ligs]u32 = undefined,
    lig_count: u8 = 0,
    /// The table of color bitmaps of Apple (`sbix`), or empty.
    sbix: []const u8 = &.{},
    /// The color bitmaps of Google: the locations (`CBLC`) and the data
    /// (`CBDT`), or empty.
    cblc: []const u8 = &.{},
    cbdt: []const u8 = &.{},
    /// The charstrings of a face with the `CFF ` table, which has no
    /// `glyf` and no `loca`.
    cff: ?cff_mod.Cff = null,
    family_buf: [64]u8 = undefined,
    family_len: u8 = 0,
    /// The weight (`usWeightClass` of `OS/2`), 1 to 1000.
    weight: u16 = 400,
    /// The italic bit of `fsSelection` of `OS/2`.
    italic: bool = false,
    /// The axes of a variable face (`initVariable`), or none.
    axes: vary.Axes = .{},
    /// The point deltas of a variable face, or null.
    gvar: ?vary.Gvar = null,
    /// The deltas of the advances, of the metrics, and of the device
    /// tables of `GPOS` (the store of `GDEF`) of a variable face.
    hvar: ?vary.Hvar = null,
    mvar: ?vary.Mvar = null,
    gdef_store: ?vary.Store = null,

    /// The table `tag` of the font whose table directory is at `dir`.
    fn table(data: []const u8, dir: usize, tag: *const [4]u8) Err!?[]const u8 {
        const n = try be16(data, dir + 4);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const rec = dir + 12 + i * 16;
            if (rec + 16 > data.len) return error.BadFont;
            if (std.mem.eql(u8, data[rec..][0..4], tag)) {
                const off = try be32(data, rec + 8);
                const len = try be32(data, rec + 12);
                if (@as(u64, off) + len > data.len) return error.BadFont;
                return data[off..][0..len];
            }
        }
        return null;
    }

    /// Reads the tables. `data` must stay valid as long as the Face.
    pub fn init(data: []const u8) error{ BadFont, Unsupported }!Face {
        return initIndex(data, 0);
    }

    /// Reads the tables of the font `index` of a font collection (`ttcf`),
    /// or of a single font with the index 0.
    pub fn initIndex(data: []const u8, index: u32) error{ BadFont, Unsupported }!Face {
        return initWith(data, index, false);
    }

    /// Reads a face that can have variation tables: the axes of `fvar`
    /// and `avar`, and the point deltas of `gvar` for `outlineAt`.
    pub fn initVariable(data: []const u8) error{ BadFont, Unsupported }!Face {
        return initWith(data, 0, true);
    }

    fn initWith(data: []const u8, index: u32, variable: bool) error{ BadFont, Unsupported }!Face {
        if (data.len < 12) return error.BadFont;
        var version = try be32(data, 0);
        var dir: usize = 0;
        if (version == 0x74746366) { // ttcf
            if (index >= try be32(data, 8)) return error.BadFont;
            dir = try within(data, 0, try be32(data, try within(data, 12, @as(u64, index) * 4)));
            version = try be32(data, dir);
        } else if (index != 0) return error.BadFont;
        if (version != 0x00010000 and version != 0x74727565 and version != 0x4f54544f) return error.BadFont;
        const fvar = try table(data, dir, "fvar");
        if (fvar != null and !variable) return error.Unsupported;
        const head = (try table(data, dir, "head")) orelse return error.BadFont;
        const hhea = (try table(data, dir, "hhea")) orelse return error.BadFont;
        const maxp = (try table(data, dir, "maxp")) orelse return error.BadFont;
        const hmtx = (try table(data, dir, "hmtx")) orelse return error.BadFont;
        const cmap = (try table(data, dir, "cmap")) orelse return error.BadFont;
        // A face with color bitmaps only (`CBDT` and `CBLC`) has no
        // outlines: each glyph then has an empty outline.
        const cblc = try table(data, dir, "CBLC");
        const cbdt = try table(data, dir, "CBDT");
        const bitmaps = cblc != null and cbdt != null;
        const cff: ?[]const u8 = if (try table(data, dir, "glyf") == null) try table(data, dir, "CFF ") else null;
        const no_glyf = bitmaps or cff != null;
        const loca: []const u8 = (try table(data, dir, "loca")) orelse if (no_glyf) &.{} else return error.BadFont;
        const glyf: []const u8 = (try table(data, dir, "glyf")) orelse blk: {
            if (no_glyf) break :blk &.{};
            if ((try table(data, dir, "CFF2")) != null) return error.Unsupported;
            return error.BadFont;
        };
        var f: Face = .{
            .data = data,
            .units_per_em = try be16(head, 18),
            .ascent = try be16s(hhea, 4),
            .descent = try be16s(hhea, 6),
            .line_gap = try be16s(hhea, 8),
            .glyph_count = try be16(maxp, 4),
            .num_hmetrics = try be16(hhea, 34),
            .loca_long = (try be16s(head, 50)) != 0,
            .hmtx = hmtx,
            .loca = loca,
            .glyf = glyf,
            .cmap = &.{},
            .cmap_format = 0,
            .gpos = &.{},
        };
        if (f.units_per_em < 16 or f.units_per_em > 16384) return error.BadFont;
        if (f.num_hmetrics == 0 or @as(usize, f.num_hmetrics) * 4 > hmtx.len) return error.BadFont;
        const loca_entries = @as(usize, f.glyph_count) + 1;
        if (glyf.len > 0 and loca_entries * (if (f.loca_long) @as(usize, 4) else 2) > loca.len) return error.BadFont;
        if (cff) |t| f.cff = try cff_mod.Cff.parse(t, f.units_per_em);
        if (bitmaps) {
            f.cblc = cblc.?;
            f.cbdt = cbdt.?;
        }
        try f.chooseCmap(cmap);
        if (try table(data, dir, "GPOS")) |g| {
            f.gpos = g;
            f.findKern() catch {
                // A bad GPOS table means no kerning, not a bad font.
                f.kern_count = 0;
            };
            f.findMarks() catch {
                // The marks then get the centered place.
                f.mark_count = 0;
            };
        }
        if (try table(data, dir, "sbix")) |x| f.sbix = x;
        if (try table(data, dir, "morx")) |x| f.morx = morx_mod.Morx.parse(x) catch .{};
        if (try table(data, dir, "GSUB")) |x| {
            f.gsub = x;
            f.findLigatures() catch {
                // A bad GSUB table means no ligatures.
                f.lig_count = 0;
            };
        }
        if (try table(data, dir, "name")) |n| f.readFamily(n) catch {
            f.family_len = 0;
        };
        if (try table(data, dir, "post")) |p| if (p.len >= 12) {
            f.underline = .{ .top = be16s(p, 8) catch 0, .thickness = @max(be16s(p, 10) catch 0, 0) };
        };
        if (try table(data, dir, "OS/2")) |o| if (o.len >= 64) {
            f.weight = std.math.clamp(be16(o, 4) catch 400, 1, 1000);
            f.italic = ((be16(o, 62) catch 0) & 1) != 0;
            f.strikeout = .{ .top = be16s(o, 28) catch 0, .thickness = @max(be16s(o, 26) catch 0, 0) };
            if ((be16(o, 0) catch 0) >= 2 and o.len >= 90) f.cap_height = @max(be16s(o, 88) catch 0, 0);
        };
        if (fvar) |fv| {
            f.axes = try vary.Axes.parse(fv, try table(data, dir, "avar"));
            if (try table(data, dir, "gvar")) |g| f.gvar = try vary.Gvar.parse(g, f.axes.count);
            if (try table(data, dir, "HVAR")) |h| f.hvar = try vary.Hvar.parse(h);
            if (try table(data, dir, "MVAR")) |m| f.mvar = try vary.Mvar.parse(m);
            // GDEF 1.3 has the store of the device tables at byte 14.
            if (try table(data, dir, "GDEF")) |g| if ((be16(g, 0) catch 0) == 1 and (be16(g, 2) catch 0) >= 3) {
                const at = try be32(g, 14);
                if (at != 0) f.gdef_store = vary.Store.parse(g, at) catch null;
            };
        }
        return f;
    }

    /// The advance of a glyph at the normalized coordinates `coords`, in
    /// font units: the advance of `hmtx` and the delta of `HVAR`.
    pub fn advanceAt(f: *const Face, glyph: u16, coords: []const i16) f32 {
        const base: f32 = @floatFromInt(f.advance(glyph));
        const h = f.hvar orelse return base;
        return base + h.advance(glyph, coords);
    }

    /// The delta of a metric of `MVAR` (such as `xhgt`, `unds`, or
    /// `hasc`) at `coords`, in font units.
    pub fn metricDelta(f: *const Face, tag: *const [4]u8, coords: []const i16) f32 {
        const m = f.mvar orelse return 0;
        return m.delta(tag, coords);
    }

    /// The kerning between two glyphs at `coords`, in font units, with
    /// the deltas of the device tables of the value records.
    pub fn kerningAt(f: *const Face, left: u16, right: u16, coords: []const i16) f32 {
        const store: ?*const vary.Store = if (f.gdef_store) |*s| s else null;
        var total: f32 = 0;
        var done_lookup: ?u16 = null;
        for (f.kern[0..f.kern_count]) |ks| {
            if (done_lookup != null and done_lookup.? == ks.lookup) continue;
            const r = pairAdjustAt(f.gpos, ks.off, left, right, store, coords) catch continue;
            if (r) |v| {
                total += v;
                done_lookup = ks.lookup;
            }
        }
        return total;
    }

    fn chooseCmap(f: *Face, cmap: []const u8) Err!void {
        const n = try be16(cmap, 2);
        var best: u8 = 0;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const rec = 4 + i * 8;
            const platform = try be16(cmap, rec);
            const encoding = try be16(cmap, rec + 2);
            const off = try be32(cmap, rec + 4);
            const format = be16(cmap, off) catch continue;
            const score: u8 = if (format == 12 and platform == 3 and encoding == 10) 4 else if (format == 12 and platform == 0) 3 else if (format == 4 and platform == 3 and encoding == 1) 2 else if (format == 4 and platform == 0) 1 else 0;
            if (score > best) {
                best = score;
                f.cmap = cmap[off..];
                f.cmap_format = format;
            }
        }
        if (best == 0) return error.BadFont;
    }

    /// The glyph of a code point, or 0.
    pub fn glyphIndex(f: *const Face, codepoint: u21) u16 {
        const g = f.lookupGlyph(codepoint) catch return 0;
        return if (g >= f.glyph_count) 0 else @intCast(g);
    }

    /// The glyph id of the table. A format 12 id can be above 65535.
    fn lookupGlyph(f: *const Face, cp: u21) Err!u32 {
        const c = f.cmap;
        if (f.cmap_format == 12) {
            const groups = @min(try be32(c, 12), c.len / 12);
            var lo: usize = 0;
            var hi: usize = groups;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const rec = 16 + mid * 12;
                const start = try be32(c, rec);
                const end = try be32(c, rec + 4);
                if (cp < start) {
                    hi = mid;
                } else if (cp > end) {
                    lo = mid + 1;
                } else {
                    const g: u64 = try be32(c, rec + 8);
                    return std.math.cast(u32, g + (cp - start)) orelse 0;
                }
            }
            return 0;
        }
        const code = std.math.cast(u16, cp) orelse return 0;
        return try (try SegmentMap.of(c)).glyph(code);
    }

    pub fn advance(f: *const Face, glyph: u16) u16 {
        const i: usize = if (glyph < f.num_hmetrics) glyph else f.num_hmetrics - 1;
        return be16(f.hmtx, i * 4) catch 0;
    }

    // ---- GSUB ligatures ----

    /// The most ligature subtables that a face keeps.
    const max_ligs = 16;

    /// Collects the ligature subtables (lookup type 4, format 1) of each
    /// lookup, also inside extension lookups (type 7). The shaper applies
    /// them only to a cluster of a color face, where each one is an emoji
    /// sequence, so the walk reads no feature list.
    fn findLigatures(f: *Face) Err!void {
        const g = f.gsub;
        const lookup_list: usize = try be16(g, 8);
        const count = try be16(g, lookup_list);
        var steps: u32 = 0;
        var li: usize = 0;
        while (li < count) : (li += 1) {
            try countStep(&steps);
            const lo: usize = lookup_list + try be16(g, lookup_list + 2 + li * 2);
            const ltype = try be16(g, lo);
            const nsub = try be16(g, lo + 4);
            var k: usize = 0;
            while (k < nsub) : (k += 1) {
                try countStep(&steps);
                var sub: usize = lo + try be16(g, lo + 6 + k * 2);
                var t = ltype;
                if (t == 7) {
                    t = try be16(g, sub + 2);
                    sub = try within(g, sub, try be32(g, sub + 4));
                }
                if (t != 4 or try be16(g, sub) != 1) continue;
                if (f.lig_count == max_ligs) return;
                f.ligs[f.lig_count] = std.math.cast(u32, sub) orelse return error.BadFont;
                f.lig_count += 1;
            }
        }
    }

    pub const Ligature = struct { glyph: u16, len: usize };

    /// The ligature of one subtable for the start of `seq`: a coverage
    /// of the first glyph, then for that glyph a set of ligatures, each
    /// with its glyph, the count of its parts, and the parts after the
    /// first one. The longest match of the set wins.
    fn ligatureIn(g: []const u8, sub: usize, seq: []const u16) Err!?Ligature {
        const ci = (try coverageIndex(g, sub + try be16(g, sub + 2), seq[0])) orelse return null;
        if (ci >= try be16(g, sub + 4)) return error.BadFont;
        const set: usize = sub + try be16(g, sub + 6 + ci * 2);
        const count = try be16(g, set);
        var best: ?Ligature = null;
        var steps: u32 = 0;
        var k: usize = 0;
        while (k < count) : (k += 1) {
            try countStep(&steps);
            const lig: usize = set + try be16(g, set + 2 + k * 2);
            const parts: usize = try be16(g, lig + 2);
            if (parts < 2 or parts > seq.len) continue;
            if (best) |b| if (b.len >= parts) continue;
            var j: usize = 1;
            while (j < parts) : (j += 1) {
                if (try be16(g, lig + 4 + (j - 1) * 2) != seq[j]) break;
            } else best = .{ .glyph = try be16(g, lig), .len = parts };
        }
        return best;
    }

    /// The ligature glyph for the first glyphs of `seq` and the count of
    /// glyphs that it replaces, from the first subtable with a match, or
    /// null.
    pub fn ligature(f: *const Face, seq: []const u16) ?Ligature {
        if (seq.len < 2) return null;
        // Apple Color Emoji keeps its sequences in `morx`, with no `GSUB`
        // ligatures (ztk#774).
        if (f.lig_count == 0) return f.morxLigature(seq);
        for (f.ligs[0..f.lig_count]) |sub| {
            const r = ligatureIn(f.gsub, sub, seq) catch continue;
            if (r) |x| return x;
        }
        return null;
    }

    /// The ligature of the `morx` table for the first glyphs of `seq`,
    /// or null.
    pub fn morxLigature(f: *const Face, seq: []const u16) ?Ligature {
        const l = f.morx.ligature(seq) orelse return null;
        return .{ .glyph = l.glyph, .len = l.len };
    }

    // ---- color bitmaps ----

    /// The color image of a glyph: a PNG file of one strike. `x` and `y`
    /// are the place of the lower left corner of the image from the glyph
    /// origin, in pixels of the strike with y up. `ppem` is the pixels in
    /// one em of the strike.
    pub const ColorImage = struct { png: []const u8, ppem: u16, x: i16, y: i16 };

    /// True when the face has color images in place of outlines.
    pub fn hasColor(f: *const Face) bool {
        return f.sbix.len > 0 or f.cblc.len > 0;
    }

    /// The color image of `glyph` from the smallest strike with `want`
    /// pixels in one em or more, or from the largest strike. Null when
    /// the glyph has no image.
    pub fn colorImage(f: *const Face, glyph: u16, want: u16) ?ColorImage {
        if (f.sbix.len > 0) return f.sbixImage(glyph, want) catch null;
        return f.cbdtImage(glyph, want) catch null;
    }

    /// `CBLC` has a version (4 bytes), the count of strikes, and one
    /// record of 48 bytes for each strike: the offset of its array of
    /// index subtables, the count of them at byte 8, the first and the
    /// last glyph at bytes 40 and 42, and the pixels in one em at byte 45.
    /// An entry of the array has a first and a last glyph and the offset
    /// of its subtable from the array. A subtable has an index format, an
    /// image format, and the offset of its images in `CBDT`:
    ///
    /// - index format 1: one 32-bit offset for each glyph, and one end.
    /// - index format 2: one image size, and the metrics of each glyph.
    /// - index format 3: as format 1 with 16-bit offsets.
    ///
    /// The image formats: 17 has small metrics (5 bytes: height, width,
    /// x bearing, y bearing, advance), a length, and a PNG file. 18 has
    /// big metrics (8 bytes, the same first four). 19 has a length and a
    /// PNG file, with the metrics of index format 2. The y bearing is the
    /// top of the image above the baseline.
    fn cbdtImage(f: *const Face, glyph: u16, want: u16) Err!?ColorImage {
        const c = f.cblc;
        if (c.len == 0) return null;
        const count = @min(try be32(c, 4), 64);
        // The strike: the smallest one that is large enough and has the
        // glyph, or the largest one that has it.
        var best: ?usize = null;
        var ppem: u16 = 0;
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const rec = 8 + i * 48;
            if (glyph < try be16(c, rec + 40) or glyph > try be16(c, rec + 42)) continue;
            const p: u16 = try u8at(c, rec + 45);
            const better = if (best == null) true else if (ppem < want) p > ppem else p >= want and p < ppem;
            if (better and p > 0) {
                best = rec;
                ppem = p;
            }
        }
        const rec = best orelse return null;
        const array = try within(c, 0, try be32(c, rec));
        const subs = @min(try be32(c, rec + 8), 4096);
        var k: usize = 0;
        while (k < subs) : (k += 1) {
            const e = array + k * 8;
            const first = try be16(c, e);
            if (glyph < first or glyph > try be16(c, e + 2)) continue;
            const sub = try within(c, array, try be32(c, e + 4));
            const index_format = try be16(c, sub);
            const image_format = try be16(c, sub + 2);
            const images = try within(f.cbdt, 0, try be32(c, sub + 4));
            const n: usize = glyph - first;
            var at: usize = undefined;
            var big: ?usize = null;
            switch (index_format) {
                1 => {
                    const a: usize = try be32(c, sub + 8 + n * 4);
                    if (a == try be32(c, sub + 12 + n * 4)) return null;
                    at = try within(f.cbdt, images, a);
                },
                2 => {
                    at = try within(f.cbdt, images, n * @as(u64, try be32(c, sub + 8)));
                    big = sub + 12;
                },
                3 => {
                    const a: usize = try be16(c, sub + 8 + n * 2);
                    if (a == try be16(c, sub + 10 + n * 2)) return null;
                    at = try within(f.cbdt, images, a);
                },
                else => return null,
            }
            const d = f.cbdt;
            // The place of the metrics (height, width, x bearing, y
            // bearing) and of the length of the file.
            const metrics: struct { table: []const u8, at: usize }, const len_at: usize = switch (image_format) {
                17 => .{ .{ .table = d, .at = at }, at + 5 },
                18 => .{ .{ .table = d, .at = at }, at + 8 },
                19 => .{ .{ .table = c, .at = big orelse return null }, at },
                else => return null,
            };
            const height: i16 = try u8at(metrics.table, metrics.at);
            const x: i8 = @bitCast(try u8at(metrics.table, metrics.at + 2));
            const y: i8 = @bitCast(try u8at(metrics.table, metrics.at + 3));
            const len: usize = try be32(d, len_at);
            if (len > d.len - len_at - 4) return error.BadFont;
            return .{ .png = d[len_at + 4 ..][0..len], .ppem = ppem, .x = x, .y = @as(i16, y) - height };
        }
        return null;
    }

    /// `sbix`: a version and flags (4 bytes), the count of strikes, and
    /// the offset of each strike. A strike has its ppem and ppi (2 bytes
    /// each), then the offset of the data of each glyph and one end
    /// offset. The data of a glyph is the x and y of the origin (2 bytes
    /// each), a type tag, and the file. The type `dupe` names another
    /// glyph, with one level.
    fn sbixImage(f: *const Face, glyph: u16, want: u16) Err!?ColorImage {
        const s = f.sbix;
        if (s.len == 0) return null;
        const count = @min(try be32(s, 4), 64);
        var strike: usize = 0;
        var ppem: u16 = 0;
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const off = try within(s, 0, try be32(s, 8 + i * 4));
            const p = try be16(s, off);
            const better = if (ppem == 0) true else if (ppem < want) p > ppem else p >= want and p < ppem;
            if (better) {
                strike = off;
                ppem = p;
            }
        }
        if (ppem == 0) return null;
        var g: usize = glyph;
        var level: u8 = 0;
        while (level < 2) : (level += 1) {
            if (g >= f.glyph_count) return null;
            const a: usize = try be32(s, strike + 4 + g * 4);
            const b: usize = try be32(s, strike + 8 + g * 4);
            if (b < a or b > s.len - strike) return error.BadFont;
            if (b - a <= 8) return null;
            const rec = s[strike + a .. strike + b];
            const tag = rec[4..8];
            if (std.mem.eql(u8, tag, "dupe")) {
                g = try be16(rec, 8);
                continue;
            }
            if (!std.mem.eql(u8, tag, "png ")) return null;
            return .{ .png = rec[8..], .ppem = ppem, .x = try be16s(rec, 0), .y = try be16s(rec, 2) };
        }
        return null;
    }

    // ---- GPOS mark attachment ----

    /// The most mark subtables that a face keeps.
    const max_marks = 16;

    /// A mark-to-base subtable (lookup type 4) or a mark-to-mark
    /// subtable (lookup type 6), by its offset in GPOS.
    const MarkSub = struct { off: u32, to_mark: bool };

    /// Collects the mark subtables of each lookup, also inside extension
    /// lookups. Fonts use these lookup types only for the features `mark`
    /// and `mkmk`, which apply to each script, so the walk reads no
    /// script list and no feature list.
    fn findMarks(f: *Face) Err!void {
        const g = f.gpos;
        const lookup_list: usize = try be16(g, 8);
        const count = try be16(g, lookup_list);
        var steps: u32 = 0;
        var li: usize = 0;
        while (li < count) : (li += 1) {
            try countStep(&steps);
            const lo: usize = lookup_list + try be16(g, lookup_list + 2 + li * 2);
            const ltype = try be16(g, lo);
            const nsub = try be16(g, lo + 4);
            var k: usize = 0;
            while (k < nsub) : (k += 1) {
                try countStep(&steps);
                var sub: usize = lo + try be16(g, lo + 6 + k * 2);
                var t = ltype;
                if (t == 9) {
                    t = try be16(g, sub + 2);
                    sub = try within(g, sub, try be32(g, sub + 4));
                }
                if (t != 4 and t != 6) continue;
                if (try be16(g, sub) != 1) continue;
                if (f.mark_count == max_marks) return;
                f.marks[f.mark_count] = .{ .off = std.math.cast(u32, sub) orelse return error.BadFont, .to_mark = t == 6 };
                f.mark_count += 1;
            }
        }
    }

    /// The x and y of an anchor table, in font units.
    fn anchorAt(g: []const u8, off: usize) Err![2]i32 {
        return .{ try be16s(g, off + 2), try be16s(g, off + 4) };
    }

    /// The offset of one subtable for the pair, or null. The two lookup
    /// types have one layout: the coverage of the mark, the coverage of
    /// the base, the count of mark classes, the array of the marks (a
    /// class and an anchor each), and the array of the bases (one anchor
    /// for each class).
    fn markAdjust(g: []const u8, sub: usize, base: u16, mark: u16) Err!?[2]i32 {
        const mi = (try coverageIndex(g, sub + try be16(g, sub + 2), mark)) orelse return null;
        const bi = (try coverageIndex(g, sub + try be16(g, sub + 4), base)) orelse return null;
        const classes: usize = try be16(g, sub + 6);
        const mark_array: usize = sub + try be16(g, sub + 8);
        const base_array: usize = sub + try be16(g, sub + 10);
        if (mi >= try be16(g, mark_array) or bi >= try be16(g, base_array)) return error.BadFont;
        const class: usize = try be16(g, mark_array + 2 + mi * 4);
        if (class >= classes) return error.BadFont;
        const mark_anchor = try anchorAt(g, mark_array + try be16(g, mark_array + 4 + mi * 4));
        const base_off: usize = try be16(g, try within(g, base_array + 2, (@as(u64, bi) * classes + class) * 2));
        // A base with no anchor for this class.
        if (base_off == 0) return null;
        const base_anchor = try anchorAt(g, base_array + base_off);
        return .{ base_anchor[0] - mark_anchor[0], base_anchor[1] - mark_anchor[1] };
    }

    /// The place of the origin of the glyph `mark` from the origin of the
    /// glyph `base`, in font units with y up, from the anchors of GPOS:
    /// the anchor of the mark goes on the anchor of the base. With
    /// `to_mark`, `base` is a mark too (a mark on a mark). Null when the
    /// face has no anchors for the pair.
    pub fn markOffset(f: *const Face, base: u16, mark: u16, to_mark: bool) ?[2]i32 {
        for (f.marks[0..f.mark_count]) |ms| {
            if (ms.to_mark != to_mark) continue;
            const r = markAdjust(f.gpos, ms.off, base, mark) catch continue;
            if (r) |v| return v;
        }
        return null;
    }

    // ---- GPOS kerning ----

    fn findKern(f: *Face) Err!void {
        const g = f.gpos;
        // Each offset is a usize, so a sum of two offsets of the file cannot overflow.
        const script_list: usize = try be16(g, 4);
        const feature_list: usize = try be16(g, 6);
        const lookup_list: usize = try be16(g, 8);
        // Collect the lookup indexes of the kern features of the DFLT and latn scripts.
        var lookups: [max_kern]u16 = undefined;
        var nl: usize = 0;
        var steps: u32 = 0;
        const nscripts = try be16(g, script_list);
        var si: usize = 0;
        while (si < nscripts) : (si += 1) {
            try countStep(&steps);
            const rec = script_list + 2 + si * 6;
            if (rec + 6 > g.len) return error.BadFont;
            const tag = g[rec..][0..4];
            if (!std.mem.eql(u8, tag, "DFLT") and !std.mem.eql(u8, tag, "latn")) continue;
            const script: usize = script_list + try be16(g, rec + 4);
            const lang_off: usize = try be16(g, script);
            if (lang_off == 0) continue;
            const lang: usize = script + lang_off;
            const req = try be16(g, lang + 2);
            const nfeat = try be16(g, lang + 4);
            var fi: usize = 0;
            while (fi < @as(usize, nfeat) + 1) : (fi += 1) {
                try countStep(&steps);
                const idx: u16 = if (fi == nfeat) req else try be16(g, lang + 6 + fi * 2);
                if (idx == 0xffff) continue;
                const frec = feature_list + 2 + @as(usize, idx) * 6;
                if (frec + 6 > g.len) return error.BadFont;
                if (!std.mem.eql(u8, g[frec..][0..4], "kern")) continue;
                const feat: usize = feature_list + try be16(g, frec + 4);
                const nli = try be16(g, feat + 2);
                var li: usize = 0;
                while (li < nli) : (li += 1) {
                    try countStep(&steps);
                    const lidx = try be16(g, feat + 4 + li * 2);
                    var dup = false;
                    for (lookups[0..nl]) |x| if (x == lidx) {
                        dup = true;
                    };
                    if (!dup and nl < lookups.len) {
                        lookups[nl] = lidx;
                        nl += 1;
                    }
                }
            }
        }
        sort.stable(u16, lookups[0..nl], {}, std.sort.asc(u16));
        for (lookups[0..nl]) |lidx| {
            const lo: usize = lookup_list + try be16(g, lookup_list + 2 + @as(usize, lidx) * 2);
            const ltype = try be16(g, lo);
            const nsub = try be16(g, lo + 4);
            var k: usize = 0;
            while (k < nsub) : (k += 1) {
                try countStep(&steps);
                var sub: usize = lo + try be16(g, lo + 6 + k * 2);
                var t = ltype;
                if (t == 9) {
                    t = try be16(g, sub + 2);
                    sub = try within(g, sub, try be32(g, sub + 4));
                }
                if (t != 2) continue;
                if (f.kern_count == max_kern) return;
                f.kern[f.kern_count] = .{ .off = std.math.cast(u32, sub) orelse return error.BadFont, .lookup = lidx };
                f.kern_count += 1;
            }
        }
    }

    fn countStep(steps: *u32) Err!void {
        steps.* += 1;
        if (steps.* > max_kern_steps) return error.BadFont;
    }

    fn coverageIndex(g: []const u8, off: usize, glyph: u16) Err!?usize {
        const format = try be16(g, off);
        const count = try be16(g, off + 2);
        if (format == 1) {
            var lo: usize = 0;
            var hi: usize = count;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const v = try be16(g, off + 4 + mid * 2);
                if (v == glyph) return mid;
                if (v < glyph) lo = mid + 1 else hi = mid;
            }
            return null;
        }
        if (format == 2) {
            var lo: usize = 0;
            var hi: usize = count;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const rec = off + 4 + mid * 6;
                const start = try be16(g, rec);
                const end = try be16(g, rec + 2);
                if (glyph < start) {
                    hi = mid;
                } else if (glyph > end) {
                    lo = mid + 1;
                } else return @as(usize, try be16(g, rec + 4)) + (glyph - start);
            }
            return null;
        }
        return error.BadFont;
    }

    fn classOf(g: []const u8, off: usize, glyph: u16) Err!u16 {
        const format = try be16(g, off);
        if (format == 1) {
            const start = try be16(g, off + 2);
            const count = try be16(g, off + 4);
            if (glyph < start or glyph - start >= count) return 0;
            return be16(g, off + 6 + @as(usize, glyph - start) * 2);
        }
        if (format == 2) {
            const count = try be16(g, off + 2);
            var lo: usize = 0;
            var hi: usize = count;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const rec = off + 4 + mid * 6;
                const start = try be16(g, rec);
                const end = try be16(g, rec + 2);
                if (glyph < start) {
                    hi = mid;
                } else if (glyph > end) {
                    lo = mid + 1;
                } else return be16(g, rec + 4);
            }
            return 0;
        }
        return error.BadFont;
    }

    fn valueSize(fmt: u16) usize {
        return @as(usize, @popCount(fmt)) * 2;
    }

    /// The x advance in a value record, or 0.
    fn xAdvance(g: []const u8, off: usize, fmt: u16) Err!i16 {
        if (fmt & 4 == 0) return 0;
        const idx = @popCount(fmt & 3);
        return be16s(g, off + @as(usize, idx) * 2);
    }

    /// The value record of the first glyph of a pair in one pair
    /// subtable, and its format: null when the subtable does not match.
    fn pairRecord(g: []const u8, sub: usize, left: u16, right: u16) Err!?[2]usize {
        const format = try be16(g, sub);
        const cov = sub + try be16(g, sub + 2);
        const idx = (try coverageIndex(g, cov, left)) orelse return null;
        const fmt1 = try be16(g, sub + 4);
        const fmt2 = try be16(g, sub + 6);
        const s1 = valueSize(fmt1);
        const s2 = valueSize(fmt2);
        if (format == 1) {
            const npairs = try be16(g, sub + 8);
            if (idx >= npairs) return error.BadFont;
            const set = sub + try be16(g, sub + 10 + idx * 2);
            const count = try be16(g, set);
            const rec_size = 2 + s1 + s2;
            var lo: usize = 0;
            var hi: usize = count;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const rec = set + 2 + mid * rec_size;
                const second = try be16(g, rec);
                if (second == right) return .{ rec + 2, fmt1 };
                if (second < right) lo = mid + 1 else hi = mid;
            }
            return null;
        }
        if (format == 2) {
            const cd1 = sub + try be16(g, sub + 8);
            const cd2 = sub + try be16(g, sub + 10);
            const n1 = try be16(g, sub + 12);
            const n2 = try be16(g, sub + 14);
            const c1 = try classOf(g, cd1, left);
            const c2 = try classOf(g, cd2, right);
            if (c1 >= n1 or c2 >= n2) return error.BadFont;
            const rec = try within(g, sub + 16, (@as(u64, c1) * n2 + c2) * (s1 + s2));
            return .{ rec, fmt1 };
        }
        return error.BadFont;
    }

    /// The result of one pair subtable: null when it does not match the pair.
    fn pairAdjust(g: []const u8, sub: usize, left: u16, right: u16) Err!?i16 {
        const r = (try pairRecord(g, sub, left, right)) orelse return null;
        return try xAdvance(g, r[0], @intCast(r[1]));
    }

    /// As `pairAdjust`, with the delta of the device table of the x
    /// advance (`XAdvDevice`) when it is a variation index of `store`.
    fn pairAdjustAt(g: []const u8, sub: usize, left: u16, right: u16, store: ?*const vary.Store, coords: []const i16) Err!?f32 {
        const r = (try pairRecord(g, sub, left, right)) orelse return null;
        const fmt: u16 = @intCast(r[1]);
        var v: f32 = @floatFromInt(try xAdvance(g, r[0], fmt));
        if (fmt & 0x40 != 0) if (store) |st| {
            // The offset of the device table is from the start of the subtable.
            const dev = try be16(g, r[0] + @as(usize, @popCount(fmt & 0x3f)) * 2);
            if (dev != 0) {
                const at = sub + dev;
                if (try be16(g, at + 4) == 0x8000) v += st.delta(try be16(g, at), try be16(g, at + 2), coords);
            }
        };
        return v;
    }

    /// As `kerningAt`, with the tables of `ix` in place of the searches
    /// of the coverage and the class tables. Each subtable of format 2
    /// then costs two loads, and one of format 1 the search of its pair
    /// set. A glyph past the tables of `ix` takes the searches.
    pub fn kerningIndexed(f: *const Face, ix: *const KernIndex, left: u16, right: u16, coords: []const i16) f32 {
        if (left >= ix.n or right >= ix.n) return if (coords.len > 0) f.kerningAt(left, right, coords) else @floatFromInt(f.kerning(left, right));
        const store: ?*const vary.Store = if (coords.len == 0) null else if (f.gdef_store) |*st| st else null;
        const g = f.gpos;
        var total: f32 = 0;
        var done_lookup: ?u16 = null;
        for (f.kern[0..f.kern_count], ix.subs[0..f.kern_count], 0..) |ks, si, k| {
            if (done_lookup != null and done_lookup.? == ks.lookup) continue;
            const row = k * @as(usize, ix.n);
            const idx = ix.cov[row + left];
            if (idx == KernIndex.none) continue;
            const rec: usize = switch (si.format) {
                1 => (pairSetRecord(g, ks.off, si, idx, right) catch continue) orelse continue,
                2 => blk: {
                    const c1 = ix.c1[row + left];
                    const c2 = ix.c2[row + right];
                    if (c1 >= si.n1 or c2 >= si.n2) continue;
                    break :blk ks.off + 16 + (@as(usize, c1) * si.n2 + c2) * si.rec_size;
                },
                else => continue,
            };
            var v: f32 = @floatFromInt(xAdvance(g, rec, si.fmt1) catch continue);
            if (si.fmt1 & 0x40 != 0) if (store) |st| {
                const dev = be16(g, rec + @as(usize, @popCount(si.fmt1 & 0x3f)) * 2) catch continue;
                if (dev != 0) {
                    const at = ks.off + dev;
                    const outer = be16(g, at) catch continue;
                    const inner = be16(g, at + 2) catch continue;
                    if ((be16(g, at + 4) catch continue) == 0x8000) v += st.delta(outer, inner, coords);
                }
            };
            total += v;
            done_lookup = ks.lookup;
        }
        return total;
    }

    /// The value record of the second glyph `right` in the pair set
    /// `idx` of a subtable of format 1, or null.
    fn pairSetRecord(g: []const u8, sub: usize, si: KernIndex.Sub, idx: u16, right: u16) Err!?usize {
        if (idx >= si.n1) return error.BadFont;
        const set = sub + try be16(g, sub + 10 + @as(usize, idx) * 2);
        const count = try be16(g, set);
        const rec_size = 2 + si.rec_size;
        var lo: usize = 0;
        var hi: usize = count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rec = set + 2 + mid * rec_size;
            const second = try be16(g, rec);
            if (second == right) return rec + 2;
            if (second < right) lo = mid + 1 else hi = mid;
        }
        return null;
    }

    /// The kerning between two glyphs, from the GPOS table. In each lookup
    /// the first subtable that matches the pair decides. The lookups add.
    pub fn kerning(f: *const Face, left: u16, right: u16) i16 {
        var total: i32 = 0;
        var done_lookup: ?u16 = null;
        for (f.kern[0..f.kern_count]) |ks| {
            if (done_lookup != null and done_lookup.? == ks.lookup) continue;
            const r = pairAdjust(f.gpos, ks.off, left, right) catch continue;
            if (r) |v| {
                total += v;
                done_lookup = ks.lookup;
            }
        }
        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }

    // ---- outlines ----

    pub fn glyphData(f: *const Face, glyph: u16) Err![]const u8 {
        if (glyph >= f.glyph_count) return error.BadFont;
        if (f.glyf.len == 0) return &.{};
        const a: usize, const b: usize = if (f.loca_long)
            .{ try be32(f.loca, @as(usize, glyph) * 4), try be32(f.loca, @as(usize, glyph) * 4 + 4) }
        else
            .{ @as(usize, try be16(f.loca, @as(usize, glyph) * 2)) * 2, @as(usize, try be16(f.loca, @as(usize, glyph) * 2 + 2)) * 2 };
        if (b < a) return error.BadFont;
        if (b > f.glyf.len) return error.BadFont;
        return f.glyf[a..b];
    }

    /// The outline of a glyph, with composite glyphs resolved.
    pub fn outline(f: *const Face, gpa: std.mem.Allocator, glyph: u16) !Outline {
        return f.outlineAt(gpa, glyph, &.{});
    }

    /// The outline of a glyph at the normalized coordinates `coords`
    /// (F2DOT14, one for each axis), with the deltas of `gvar`. Empty
    /// coordinates, or a face with no `gvar`, give the default outline.
    pub fn outlineAt(f: *const Face, gpa: std.mem.Allocator, glyph: u16, coords: []const i16) !Outline {
        if (f.cff) |*c| {
            if (glyph >= f.glyph_count) return error.BadFont;
            return c.outline(gpa, glyph);
        }
        const at: []const i16 = if (f.gvar != null and coords.len == f.axes.count and !allZero(coords)) coords else &.{};
        var pts: std.ArrayListUnmanaged(Point) = .empty;
        errdefer pts.deinit(gpa);
        var ends: std.ArrayListUnmanaged(u16) = .empty;
        errdefer ends.deinit(gpa);
        var budget: usize = max_components;
        try f.loadGlyph(gpa, glyph, 0, at, &pts, &ends, &budget);
        const p = try pts.toOwnedSlice(gpa);
        errdefer gpa.free(p);
        const e = try ends.toOwnedSlice(gpa);
        return .{ .points = p, .contour_ends = e };
    }

    fn loadGlyph(f: *const Face, gpa: std.mem.Allocator, glyph: u16, depth: u8, coords: []const i16, pts: *std.ArrayListUnmanaged(Point), ends: *std.ArrayListUnmanaged(u16), budget: *usize) VaryError!void {
        const d = try f.glyphData(glyph);
        if (d.len == 0) return;
        const n = try be16s(d, 0);
        if (n >= 0) {
            const first_end = ends.items.len;
            const first = pts.items.len;
            try f.loadSimple(gpa, d, @intCast(n), pts, ends);
            if (coords.len > 0) try f.varySimple(gpa, glyph, d, coords, pts.items[first..], ends.items[first_end..], first);
            return;
        }
        if (depth >= max_depth) return error.BadFont;
        return f.loadComposite(gpa, glyph, d, depth, coords, pts, ends, budget);
    }

    /// Moves the points of a simple glyph by the deltas of `gvar`.
    /// `base` is the index of its first point in the whole outline.
    fn varySimple(f: *const Face, gpa: std.mem.Allocator, glyph: u16, d: []const u8, coords: []const i16, points: []Point, contour_ends: []const u16, base: usize) VaryError!void {
        const g = f.gvar orelse return;
        const n = points.len + 4;
        const buf = try gpa.alloc(f32, 4 * n);
        defer gpa.free(buf);
        const ox = buf[0..n];
        const oy = buf[n .. 2 * n];
        const dx = buf[2 * n .. 3 * n];
        const dy = buf[3 * n ..];
        const phantoms = f.phantomPoints(glyph, d);
        for (points, ox[0..points.len], oy[0..points.len]) |p, *x, *y| {
            x.* = p.x;
            y.* = p.y;
        }
        for (phantoms, ox[points.len..], oy[points.len..]) |p, *x, *y| {
            x.* = p.x;
            y.* = p.y;
        }
        @memset(dx, 0);
        @memset(dy, 0);
        const rel = try gpa.alloc(u16, contour_ends.len);
        defer gpa.free(rel);
        for (contour_ends, rel) |e, *r| r.* = @intCast(e - base);
        try g.deltas(gpa, glyph, coords, ox, oy, rel, dx, dy);
        for (points, dx[0..points.len], dy[0..points.len]) |*p, x, y| {
            p.x += x;
            p.y += y;
        }
    }

    /// The four phantom points of a glyph: the origin, the advance, the
    /// top, and the bottom. The horizontal pair comes from `hmtx` and the
    /// x minimum of the glyph header. This parser reads no `vmtx`, so the
    /// vertical pair is the ascent and the descent of `hhea`.
    fn phantomPoints(f: *const Face, glyph: u16, d: []const u8) [4]Point {
        const x_min: i32 = if (d.len >= 10) be16s(d, 2) catch 0 else 0;
        const metrics = @as(usize, f.num_hmetrics);
        const lsb_at = if (glyph < metrics) @as(usize, glyph) * 4 + 2 else metrics * 4 + (@as(usize, glyph) - metrics) * 2;
        const lsb: i32 = be16s(f.hmtx, lsb_at) catch 0;
        const origin = x_min - lsb;
        const advance_x = origin + f.advance(glyph);
        return .{
            .{ .x = @floatFromInt(origin), .y = 0, .on_curve = true },
            .{ .x = @floatFromInt(advance_x), .y = 0, .on_curve = true },
            .{ .x = 0, .y = @floatFromInt(f.ascent), .on_curve = true },
            .{ .x = 0, .y = @floatFromInt(f.descent), .on_curve = true },
        };
    }

    /// Adds the components of a composite glyph. The records start at byte 10
    /// of the glyph data. Each record has flags, a glyph index, two arguments,
    /// and an optional scale. The transform acts on the points of the component,
    /// and then the offset moves them (OpenType, glyf table, composite glyph description).
    fn loadComposite(f: *const Face, gpa: std.mem.Allocator, glyph: u16, d: []const u8, depth: u8, coords: []const i16, pts: *std.ArrayListUnmanaged(Point), ends: *std.ArrayListUnmanaged(u16), budget: *usize) VaryError!void {
        const first_point = pts.items.len;
        // With coordinates, the deltas of `gvar` move the offset of each
        // component: one point for each component, then the phantoms.
        var offs: []f32 = &.{};
        defer gpa.free(offs);
        if (coords.len > 0) if (f.gvar) |g| {
            var count: usize = 0;
            var scan: Cursor = .{ .d = d, .pos = 10 };
            while (true) {
                const rec = try scan.component();
                count += 1;
                if (count > max_components) return error.BadFont;
                if (rec.flags & comp_more == 0) break;
            }
            const n = count + 4;
            offs = try gpa.alloc(f32, 4 * n);
            const zero = offs[0..n];
            @memset(offs, 0);
            try g.deltas(gpa, glyph, coords, zero, offs[n .. 2 * n], null, offs[2 * n .. 3 * n], offs[3 * n ..]);
        };
        var k: usize = 0;
        var cur: Cursor = .{ .d = d, .pos = 10 };
        while (true) {
            if (budget.* == 0) return error.BadFont;
            budget.* -= 1;
            const rec = try cur.component();
            const start = pts.items.len;
            try f.loadGlyph(gpa, rec.glyph, depth + 1, coords, pts, ends, budget);
            const added = pts.items[start..];
            for (added) |*p| p.* = rec.map.apply(p.*);
            var shift: [2]f32 = .{ 0, 0 };
            if (rec.flags & comp_xy_values != 0) {
                shift = .{ @floatFromInt(rec.arg1), @floatFromInt(rec.arg2) };
                if (offs.len > 0) {
                    const n = offs.len / 4;
                    shift[0] += offs[2 * n + k];
                    shift[1] += offs[3 * n + k];
                }
                // The offset follows the transform only when the font asks for it.
                if (rec.flags & comp_scaled_offset != 0 and rec.flags & comp_unscaled_offset == 0) {
                    shift = rec.map.applyVector(shift);
                }
                if (rec.flags & comp_round_xy != 0) shift = .{ @round(shift[0]), @round(shift[1]) };
            } else {
                // Two point numbers: the point of the glyph so far and the point
                // of the new component. The component moves so that they meet.
                // The numbers after the real points name the four phantom points.
                const base_points = pts.items[first_point..start];
                const base_phantoms = f.phantomPoints(glyph, d);
                const child_phantoms = f.phantomPoints(rec.glyph, try f.glyphData(rec.glyph));
                const base_number: usize = @intCast(rec.arg1);
                const child_number: usize = @intCast(rec.arg2);
                const anchor = try pointOrPhantom(base_points, &base_phantoms, base_number, .{});
                const moved = try pointOrPhantom(added, &child_phantoms, child_number, rec.map);
                shift = .{ anchor.x - moved.x, anchor.y - moved.y };
            }
            for (added) |*p| {
                p.x += shift[0];
                p.y += shift[1];
            }
            k += 1;
            if (rec.flags & comp_more == 0) break;
        }
    }

    fn loadSimple(f: *const Face, gpa: std.mem.Allocator, d: []const u8, ncont: usize, pts: *std.ArrayListUnmanaged(Point), ends: *std.ArrayListUnmanaged(u16)) !void {
        _ = f;
        if (ncont == 0) return;
        const pos: usize = 10;
        const base: usize = pts.items.len;
        var prev_end: i32 = -1;
        var last: usize = 0;
        var i: usize = 0;
        while (i < ncont) : (i += 1) {
            const e = try be16(d, pos + i * 2);
            if (@as(i32, e) <= prev_end) return error.BadFont;
            prev_end = e;
            last = e;
        }
        const npts = last + 1;
        if (npts > max_points or base + npts > max_points) return error.BadFont;
        const ins_len = try be16(d, pos + ncont * 2);
        const flags = try gpa.alloc(u8, npts);
        defer gpa.free(flags);
        var at = try expandFlags(d, pos + ncont * 2 + 2 + ins_len, flags);
        try pts.ensureUnusedCapacity(gpa, npts);
        try ends.ensureUnusedCapacity(gpa, ncont);
        const start_len = pts.items.len;
        const x_axis: Axis = .{ .short = flag_x_short, .same_or_positive = flag_x_same_or_positive };
        const y_axis: Axis = .{ .short = flag_y_short, .same_or_positive = flag_y_same_or_positive };
        var x: i32 = 0;
        for (flags) |flag| {
            x += try readDelta(d, &at, flag, x_axis);
            pts.appendAssumeCapacity(.{ .x = @floatFromInt(x), .y = 0, .on_curve = flag & flag_on_curve != 0 });
        }
        var y: i32 = 0;
        for (flags, pts.items[start_len..]) |flag, *point| {
            y += try readDelta(d, &at, flag, y_axis);
            point.y = @floatFromInt(y);
        }
        i = 0;
        while (i < ncont) : (i += 1) {
            ends.appendAssumeCapacity(@intCast(base + try be16(d, pos + i * 2)));
        }
    }

    // ---- names ----

    fn readFamily(f: *Face, n: []const u8) Err!void {
        const count = try be16(n, 2);
        const str_off = try be16(n, 4);
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const rec = 6 + i * 12;
            const platform = try be16(n, rec);
            const name_id = try be16(n, rec + 6);
            if (name_id != 1) continue;
            const len = try be16(n, rec + 8);
            const off = @as(usize, str_off) + try be16(n, rec + 10);
            if (off + len > n.len) return error.BadFont;
            const s = n[off..][0..len];
            var out: usize = 0;
            if (platform == 3 or platform == 0) {
                var j: usize = 0;
                while (j + 1 < s.len and out < f.family_buf.len) : (j += 2) {
                    f.family_buf[out] = if (s[j] == 0 and s[j + 1] < 0x80) s[j + 1] else '?';
                    out += 1;
                }
            } else {
                for (s) |c| {
                    if (out == f.family_buf.len) break;
                    f.family_buf[out] = c;
                    out += 1;
                }
            }
            f.family_len = @intCast(out);
            return;
        }
    }

    /// The family name from the name table.
    pub fn family(f: *const Face) []const u8 {
        return f.family_buf[0..f.family_len];
    }
};
