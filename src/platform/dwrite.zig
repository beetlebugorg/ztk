//! The text engine of Windows for ztk: DirectWrite as a `text/system.zig`
//! backend (step 2 of `docs/dev/native-look.md`).
//!
//! `open` maps a family of ztk to the fonts of the system: `system-ui`
//! (the default of the themes) is Segoe UI Variable with the optical
//! size of the em size (Small below 12 px, Display from 20 px, Text
//! between), as the Fluent type ramp uses it, and Segoe UI where the
//! variable font is absent (Windows 10). `monospace` is Cascadia Mono,
//! then Consolas. The Tk names Helvetica, Courier, and Times are Arial,
//! Courier New, and Times New Roman, as Tk maps them on Windows. Another
//! name is a family of the system, and a missing family falls back to
//! `system-ui`. The system font collection gives the family, its first
//! matching font for the weight and the style gives the face, and each
//! face stays open for the life of the backend.
//!
//! The shaper splits each run of one script where the face lacks the
//! characters: the font fallback of the system (`IDWriteFontFallback`)
//! maps them to another face, such as Malgun Gothic for Hangul, Yu
//! Gothic or Microsoft YaHei for Han by the locale of the user, Nirmala
//! UI for Devanagari, Leelawadee UI for Thai, and Segoe UI Emoji. Each
//! face keeps the list of the faces that its text fell back to, and a
//! glyph from face k of the list has `face` k + 1, the font k + 1 of the
//! chain of `Font.fallback`.
//!
//! The metrics, the glyph of each code point, the advances, and the
//! kerning pairs (`IDWriteFontFace1`) come from the face in design units.
//! A glyph image comes from `IDWriteFactory2::CreateGlyphRunAnalysis` with
//! the natural symmetric rendering mode and grayscale antialiasing, as
//! WinUI 3 draws text, and the 8-bit alpha texture is the coverage of
//! the atlas. The COM slots are from `dwrite.h`, `dwrite_1.h`, and
//! `dwrite_2.h` of the Windows SDK.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const com = @import("../sys/com.zig");
const system = @import("../text/system.zig");
const FontDesc = @import("../text/font.zig").FontDesc;
const Bitmap = @import("../text/raster.zig").Bitmap;
const GUID = com.GUID;
const HRESULT = com.HRESULT;

extern "kernel32" fn GetUserDefaultLocaleName(name: [*]u16, len: i32) callconv(.winapi) i32;
extern "dwrite" fn DWriteCreateFactory(kind: u32, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT;

const IID_IDWriteFactory2 = GUID.parse("0439fc60-ca44-4994-8dee-3a9af7b732ec");
const IID_IDWriteFontFace1 = GUID.parse("a71efdb4-9fdb-4838-ad90-cfc3be8c3daf");

// The slots of the methods, after the three of IUnknown.
const factory_system_collection = 3;
const factory2_system_fallback = 26;
const factory2_glyph_run_analysis = 30;
const fallback_map = 3;
const font_get_family = 3;
const font_get_weight = 4;
const font_get_style = 6;
const family_get_names = 6;
const strings_get_length = 7;
const strings_get_string = 8;
const collection_get_family = 4;
const collection_find_family = 5;
const family_first_matching = 7;
const font_create_face = 13;
const face_get_metrics = 8;
const face_design_glyph_metrics = 10;
const face_glyph_indices = 11;
const face1_kerning = 25;
const face1_has_kerning = 26;
const analysis_bounds = 3;
const analysis_texture = 4;
const factory_text_analyzer = 21;
const analyzer_script = 3;
const analyzer_glyphs = 7;
const analyzer_placements = 8;

const rendering_natural_symmetric = 5;
const measuring_natural = 0;
const grid_fit_default = 0;
const antialias_grayscale = 1;
const texture_aliased_1x1 = 0;
const stretch_normal = 5;
const style_normal = 0;
const style_italic = 2;

const FONT_METRICS = extern struct {
    designUnitsPerEm: u16,
    ascent: u16,
    descent: u16,
    lineGap: i16,
    capHeight: u16,
    xHeight: u16,
    underlinePosition: i16,
    underlineThickness: u16,
    strikethroughPosition: i16,
    strikethroughThickness: u16,
};
const GLYPH_METRICS = extern struct {
    leftSideBearing: i32,
    advanceWidth: u32,
    rightSideBearing: i32,
    topSideBearing: i32,
    advanceHeight: u32,
    bottomSideBearing: i32,
    verticalOriginY: i32,
};
const GLYPH_RUN = extern struct {
    fontFace: ?*anyopaque,
    fontEmSize: f32,
    glyphCount: u32,
    glyphIndices: ?[*]const u16,
    glyphAdvances: ?[*]const f32,
    glyphOffsets: ?*const anyopaque,
    isSideways: i32,
    bidiLevel: u32,
};
const RECT = extern struct { left: i32, top: i32, right: i32, bottom: i32 };

comptime {
    std.debug.assert(@sizeOf(FONT_METRICS) == 20);
    std.debug.assert(@sizeOf(GLYPH_METRICS) == 28);
    if (@sizeOf(usize) == 8) std.debug.assert(@sizeOf(GLYPH_RUN) == 48);
}

const Face = struct {
    name: []u8,
    /// The name in UTF-16, for the font fallback.
    name16: [:0]u16,
    /// The faces that the text of this face fell back to, in the order
    /// of their first use.
    fallbacks: [DWrite.max_fallbacks]u32 = undefined,
    n_fallbacks: u8 = 0,
    weight: u16,
    italic: bool,
    face: *anyopaque,
    face1: ?*anyopaque,
    kerning: bool,
    metrics: system.FaceMetrics,
};

pub const DWrite = struct {
    gpa: std.mem.Allocator,
    factory: *anyopaque,
    collection: *anyopaque,
    /// The shaper, or null when the system gives none.
    analyzer: ?*anyopaque = null,
    faces: std.ArrayListUnmanaged(Face) = .empty,
    /// The font fallback of the system, or null when the system gives
    /// none.
    fallback: ?*anyopaque = null,

    /// The most fallback faces of one face.
    pub const max_fallbacks = 16;

    /// A backend on the shared factory of the process, or null when the
    /// system has no DirectWrite 2 (before Windows 8.1).
    pub fn init(gpa: std.mem.Allocator) ?*DWrite {
        var f: ?*anyopaque = null;
        if (DWriteCreateFactory(0, &IID_IDWriteFactory2, &f) < 0) return null;
        const factory = f orelse return null;
        var c: ?*anyopaque = null;
        if (com.call(HRESULT, factory, factory_system_collection, .{ &c, @as(i32, 0) }) < 0 or c == null) {
            com.release(factory);
            return null;
        }
        const d = gpa.create(DWrite) catch {
            com.release(c.?);
            com.release(factory);
            return null;
        };
        d.* = .{ .gpa = gpa, .factory = factory, .collection = c.? };
        var an: ?*anyopaque = null;
        if (com.call(HRESULT, factory, factory_text_analyzer, .{&an}) >= 0) d.analyzer = an;
        var fb: ?*anyopaque = null;
        if (com.call(HRESULT, factory, factory2_system_fallback, .{&fb}) >= 0) d.fallback = fb;
        if (GetUserDefaultLocaleName(&user_locale, user_locale.len) > 0) locale = std.mem.sliceTo(&user_locale, 0);
        return d;
    }

    pub fn deinit(d: *DWrite) void {
        for (d.faces.items) |f| {
            if (f.face1) |x| com.release(x);
            com.release(f.face);
            d.gpa.free(f.name);
            d.gpa.free(f.name16);
        }
        d.faces.deinit(d.gpa);
        if (d.analyzer) |x| com.release(x);
        if (d.fallback) |x| com.release(x);
        com.release(d.collection);
        com.release(d.factory);
        d.gpa.destroy(d);
    }

    pub fn backend(d: *DWrite) system.System {
        return .{ .ctx = d, .vtable = &vtable };
    }

    /// The face of a family, a weight, and a style, opened once.
    fn face(d: *DWrite, name: []const u8, weight: u16, italic: bool) ?u32 {
        for (d.faces.items, 0..) |f, i| {
            if (f.weight == weight and f.italic == italic and std.ascii.eqlIgnoreCase(f.name, name)) return @intCast(i);
        }
        const w = std.unicode.utf8ToUtf16LeAllocZ(d.gpa, name) catch return null;
        defer d.gpa.free(w);
        var index: u32 = 0;
        var exists: i32 = 0;
        if (com.call(HRESULT, d.collection, collection_find_family, .{ w.ptr, &index, &exists }) < 0 or exists == 0) return null;
        var fam: ?*anyopaque = null;
        if (com.call(HRESULT, d.collection, collection_get_family, .{ index, &fam }) < 0) return null;
        defer com.release(fam.?);
        var font: ?*anyopaque = null;
        if (com.call(HRESULT, fam.?, family_first_matching, .{ @as(u32, std.math.clamp(weight, 1, 999)), @as(u32, stretch_normal), @as(u32, if (italic) style_italic else style_normal), &font }) < 0) return null;
        defer com.release(font.?);
        var ff: ?*anyopaque = null;
        if (com.call(HRESULT, font.?, font_create_face, .{&ff}) < 0) return null;
        var m: FONT_METRICS = undefined;
        com.call(void, ff.?, face_get_metrics, .{&m});
        var f1: ?*anyopaque = null;
        _ = com.call(HRESULT, ff.?, 0, .{ &IID_IDWriteFontFace1, &f1 });
        const kerning = if (f1) |x| com.call(i32, x, face1_has_kerning, .{}) != 0 else false;
        const copy = d.gpa.dupe(u8, name) catch {
            if (f1) |x| com.release(x);
            com.release(ff.?);
            return null;
        };
        const copy16 = d.gpa.dupeSentinel(u16, w, 0) catch {
            d.gpa.free(copy);
            if (f1) |x| com.release(x);
            com.release(ff.?);
            return null;
        };
        d.faces.append(d.gpa, .{
            .name = copy,
            .name16 = copy16,
            .weight = weight,
            .italic = italic,
            .face = ff.?,
            .face1 = f1,
            .kerning = kerning,
            .metrics = .{ .units_per_em = m.designUnitsPerEm, .ascent = m.ascent, .descent = -@as(i32, m.descent), .line_gap = m.lineGap, .cap_height = m.capHeight, .underline = .{ .top = m.underlinePosition, .thickness = m.underlineThickness }, .strikeout = .{ .top = m.strikethroughPosition, .thickness = m.strikethroughThickness } },
        }) catch {
            d.gpa.free(copy);
            d.gpa.free(copy16);
            if (f1) |x| com.release(x);
            com.release(ff.?);
            return null;
        };
        return @intCast(d.faces.items.len - 1);
    }

    /// The face of a font that the font fallback gives: the face of its
    /// family, weight, and style.
    fn faceOfFont(d: *DWrite, font: *anyopaque) ?u32 {
        var fam: ?*anyopaque = null;
        if (com.call(HRESULT, font, font_get_family, .{&fam}) < 0 or fam == null) return null;
        defer com.release(fam.?);
        var names: ?*anyopaque = null;
        if (com.call(HRESULT, fam.?, family_get_names, .{&names}) < 0 or names == null) return null;
        defer com.release(names.?);
        var n: u32 = 0;
        if (com.call(HRESULT, names.?, strings_get_length, .{ @as(u32, 0), &n }) < 0 or n == 0 or n > 255) return null;
        var buf16: [256]u16 = undefined;
        if (com.call(HRESULT, names.?, strings_get_string, .{ @as(u32, 0), &buf16, n + 1 }) < 0) return null;
        var buf8: [768]u8 = undefined;
        const len = std.unicode.utf16LeToUtf8(&buf8, buf16[0..n]) catch return null;
        const weight = com.call(u32, font, font_get_weight, .{});
        const style = com.call(u32, font, font_get_style, .{});
        return d.face(buf8[0..len], @intCast(std.math.clamp(weight, 1, 999)), style != style_normal);
    }

    /// The place of `fb` in the fallback faces of `base`, from 1, added
    /// at its first use; 0 for `base` itself or a full list.
    fn fallbackSlot(d: *DWrite, base: u32, fb: u32) u8 {
        if (fb == base) return 0;
        const rec = &d.faces.items[base];
        for (rec.fallbacks[0..rec.n_fallbacks], 0..) |x, i| if (x == fb) return @intCast(i + 1);
        if (rec.n_fallbacks >= max_fallbacks) return 0;
        rec.fallbacks[rec.n_fallbacks] = fb;
        rec.n_fallbacks += 1;
        return rec.n_fallbacks;
    }
};

/// The families of the system for a family of ztk, best first.
pub fn candidates(desc: FontDesc, out: *[3][]const u8) []const []const u8 {
    const fam = desc.family;
    const ui: []const u8 = if (desc.size < 12) "Segoe UI Variable Small" else if (desc.size >= 20) "Segoe UI Variable Display" else "Segoe UI Variable Text";
    if (std.ascii.eqlIgnoreCase(fam, "system-ui") or std.ascii.eqlIgnoreCase(fam, "sans-serif") or fam.len == 0) {
        out.* = .{ ui, "Segoe UI", "Arial" };
    } else if (std.ascii.eqlIgnoreCase(fam, "monospace")) {
        out.* = .{ "Cascadia Mono", "Consolas", "Courier New" };
    } else if (std.ascii.eqlIgnoreCase(fam, "serif") or std.ascii.eqlIgnoreCase(fam, "Times")) {
        out.* = .{ "Times New Roman", ui, "Segoe UI" };
    } else if (std.ascii.eqlIgnoreCase(fam, "Helvetica")) {
        out.* = .{ "Arial", ui, "Segoe UI" };
    } else if (std.ascii.eqlIgnoreCase(fam, "Courier")) {
        out.* = .{ "Courier New", "Consolas", ui };
    } else {
        out.* = .{ fam, ui, "Segoe UI" };
    }
    return out[0..];
}

fn self(ctx: *anyopaque) *DWrite {
    return @ptrCast(@alignCast(ctx));
}

fn vOpen(ctx: *anyopaque, desc: FontDesc) ?u32 {
    const d = self(ctx);
    var buf: [3][]const u8 = undefined;
    for (candidates(desc, &buf)) |name| {
        if (d.face(name, desc.weight, desc.italic)) |id| return id;
    }
    return null;
}

fn vFallback(ctx: *anyopaque, f: u32, k: u8) ?u32 {
    const rec = self(ctx).faces.items[f];
    if (k == 0 or k > rec.n_fallbacks) return null;
    return rec.fallbacks[k - 1];
}

fn vMetrics(ctx: *anyopaque, f: u32) system.FaceMetrics {
    return self(ctx).faces.items[f].metrics;
}

fn vGlyph(ctx: *anyopaque, f: u32, cp: u21) u16 {
    const cp32: u32 = cp;
    var g: u16 = 0;
    _ = com.call(HRESULT, self(ctx).faces.items[f].face, face_glyph_indices, .{ &cp32, @as(u32, 1), &g });
    return g;
}

fn vAdvance(ctx: *anyopaque, f: u32, g: u16) i32 {
    var m: GLYPH_METRICS = undefined;
    if (com.call(HRESULT, self(ctx).faces.items[f].face, face_design_glyph_metrics, .{ &g, @as(u32, 1), &m, @as(i32, 0) }) < 0) return 0;
    return @intCast(m.advanceWidth);
}

fn vKern(ctx: *anyopaque, f: u32, left: u16, right: u16) i32 {
    const rec = self(ctx).faces.items[f];
    if (!rec.kerning) return 0;
    const pair = [2]u16{ left, right };
    var adj = [2]i32{ 0, 0 };
    if (com.call(HRESULT, rec.face1.?, face1_kerning, .{ @as(u32, 2), &pair, &adj }) < 0) return 0;
    return adj[0];
}

fn vRaster(ctx: *anyopaque, gpa: std.mem.Allocator, f: u32, g: u16, em_px: f32, sub_x: f32) anyerror!Bitmap {
    const d = self(ctx);
    const advance: f32 = 0;
    const run: GLYPH_RUN = .{ .fontFace = d.faces.items[f].face, .fontEmSize = em_px, .glyphCount = 1, .glyphIndices = @ptrCast(&g), .glyphAdvances = @ptrCast(&advance), .glyphOffsets = null, .isSideways = 0, .bidiLevel = 0 };
    var an: ?*anyopaque = null;
    if (com.call(HRESULT, d.factory, factory2_glyph_run_analysis, .{ &run, @as(?*const anyopaque, null), @as(u32, rendering_natural_symmetric), @as(u32, measuring_natural), @as(u32, grid_fit_default), @as(u32, antialias_grayscale), sub_x, @as(f32, 0), &an }) < 0 or an == null) return error.GlyphImage;
    defer com.release(an.?);
    var r: RECT = undefined;
    if (com.call(HRESULT, an.?, analysis_bounds, .{ @as(u32, texture_aliased_1x1), &r }) < 0) return error.GlyphImage;
    const w: u32 = if (r.right > r.left) @intCast(r.right - r.left) else 0;
    const h: u32 = if (r.bottom > r.top) @intCast(r.bottom - r.top) else 0;
    const pixels = try gpa.alloc(u8, w * h);
    errdefer gpa.free(pixels);
    if (w > 0 and h > 0) {
        if (com.call(HRESULT, an.?, analysis_texture, .{ @as(u32, texture_aliased_1x1), &r, pixels.ptr, @as(u32, w * h) }) < 0) return error.GlyphImage;
    }
    return .{ .width = w, .height = h, .left = r.left, .top = r.top, .pixels = pixels };
}

// ---- Shaping ----

const SCRIPT_ANALYSIS = extern struct { script: u16, shapes: u32 };
const GLYPH_OFFSET = extern struct { advanceOffset: f32, ascenderOffset: f32 };
const IID_IUnknown = GUID.parse("00000000-0000-0000-c000-000000000046");
const IID_Source = GUID.parse("688e1a58-5094-47c8-adc8-fbcea60ae92b");
const IID_Sink = GUID.parse("5810cd44-0ca0-4701-b3fa-bec5182ae4f6");
const E_NOINTERFACE: HRESULT = @bitCast(@as(u32, 0x80004002));
const E_NOT_SUFFICIENT_BUFFER: HRESULT = @bitCast(@as(u32, 0x8007007A));

/// The text of `AnalyzeScript`: one paragraph, left to right, in the
/// locale en-us. A COM object of this file on the stack: the analyzer
/// holds it only during the call.
const Source = extern struct {
    vtbl: *const SourceVtbl = &source_vtbl,
    text: [*]const u16,
    len: u32,
};
const SourceVtbl = extern struct {
    QueryInterface: *const fn (*Source, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
    AddRef: *const fn (*Source) callconv(.winapi) u32,
    Release: *const fn (*Source) callconv(.winapi) u32,
    GetTextAtPosition: *const fn (*Source, u32, *?[*]const u16, *u32) callconv(.winapi) HRESULT,
    GetTextBeforePosition: *const fn (*Source, u32, *?[*]const u16, *u32) callconv(.winapi) HRESULT,
    GetParagraphReadingDirection: *const fn (*Source) callconv(.winapi) u32,
    GetLocaleName: *const fn (*Source, u32, *u32, *?[*:0]const u16) callconv(.winapi) HRESULT,
    GetNumberSubstitution: *const fn (*Source, u32, *u32, *?*anyopaque) callconv(.winapi) HRESULT,
};
/// The locale of the text: the locale of the user, which picks the forms
/// of Han for Japanese, Korean, or Chinese, and en-us before `init`.
var locale: [:0]const u16 = std.unicode.utf8ToUtf16LeStringLiteral("en-us");
var user_locale: [85:0]u16 = @splat(0);
const source_vtbl: SourceVtbl = .{
    .QueryInterface = struct {
        fn f(s: *Source, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
            if (std.meta.eql(iid.*, IID_IUnknown) or std.meta.eql(iid.*, IID_Source)) {
                out.* = s;
                return 0;
            }
            out.* = null;
            return E_NOINTERFACE;
        }
    }.f,
    .AddRef = struct {
        fn f(_: *Source) callconv(.winapi) u32 {
            return 1;
        }
    }.f,
    .Release = struct {
        fn f(_: *Source) callconv(.winapi) u32 {
            return 1;
        }
    }.f,
    .GetTextAtPosition = struct {
        fn f(s: *Source, pos: u32, text: *?[*]const u16, len: *u32) callconv(.winapi) HRESULT {
            if (pos >= s.len) {
                text.* = null;
                len.* = 0;
            } else {
                text.* = s.text + pos;
                len.* = s.len - pos;
            }
            return 0;
        }
    }.f,
    .GetTextBeforePosition = struct {
        fn f(s: *Source, pos: u32, text: *?[*]const u16, len: *u32) callconv(.winapi) HRESULT {
            if (pos == 0 or pos > s.len) {
                text.* = null;
                len.* = 0;
            } else {
                text.* = s.text;
                len.* = pos;
            }
            return 0;
        }
    }.f,
    .GetParagraphReadingDirection = struct {
        fn f(_: *Source) callconv(.winapi) u32 {
            return 0; // DWRITE_READING_DIRECTION_LEFT_TO_RIGHT
        }
    }.f,
    .GetLocaleName = struct {
        fn f(s: *Source, pos: u32, len: *u32, name: *?[*:0]const u16) callconv(.winapi) HRESULT {
            len.* = s.len -| pos;
            name.* = locale.ptr;
            return 0;
        }
    }.f,
    .GetNumberSubstitution = struct {
        fn f(s: *Source, pos: u32, len: *u32, ns: *?*anyopaque) callconv(.winapi) HRESULT {
            len.* = s.len -| pos;
            ns.* = null;
            return 0;
        }
    }.f,
};

/// The runs of one script that `AnalyzeScript` gives.
const Run = struct { pos: u32, len: u32, sa: SCRIPT_ANALYSIS };

const Sink = extern struct {
    vtbl: *const SinkVtbl = &sink_vtbl,
    gpa: *const std.mem.Allocator,
    runs: *std.ArrayListUnmanaged(Run),
};
const SinkVtbl = extern struct {
    QueryInterface: *const fn (*Sink, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
    AddRef: *const fn (*Sink) callconv(.winapi) u32,
    Release: *const fn (*Sink) callconv(.winapi) u32,
    SetScriptAnalysis: *const fn (*Sink, u32, u32, *const SCRIPT_ANALYSIS) callconv(.winapi) HRESULT,
    SetLineBreakpoints: *const fn (*Sink, u32, u32, *const anyopaque) callconv(.winapi) HRESULT,
    SetBidiLevel: *const fn (*Sink, u32, u32, u8, u8) callconv(.winapi) HRESULT,
    SetNumberSubstitution: *const fn (*Sink, u32, u32, ?*anyopaque) callconv(.winapi) HRESULT,
};
const sink_vtbl: SinkVtbl = .{
    .QueryInterface = struct {
        fn f(s: *Sink, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
            if (std.meta.eql(iid.*, IID_IUnknown) or std.meta.eql(iid.*, IID_Sink)) {
                out.* = s;
                return 0;
            }
            out.* = null;
            return E_NOINTERFACE;
        }
    }.f,
    .AddRef = struct {
        fn f(_: *Sink) callconv(.winapi) u32 {
            return 1;
        }
    }.f,
    .Release = struct {
        fn f(_: *Sink) callconv(.winapi) u32 {
            return 1;
        }
    }.f,
    .SetScriptAnalysis = struct {
        fn f(s: *Sink, pos: u32, len: u32, sa: *const SCRIPT_ANALYSIS) callconv(.winapi) HRESULT {
            s.runs.append(s.gpa.*, .{ .pos = pos, .len = len, .sa = sa.* }) catch return @bitCast(@as(u32, 0x8007000E));
            return 0;
        }
    }.f,
    .SetLineBreakpoints = struct {
        fn f(_: *Sink, _: u32, _: u32, _: *const anyopaque) callconv(.winapi) HRESULT {
            return 0;
        }
    }.f,
    .SetBidiLevel = struct {
        fn f(_: *Sink, _: u32, _: u32, _: u8, _: u8) callconv(.winapi) HRESULT {
            return 0;
        }
    }.f,
    .SetNumberSubstitution = struct {
        fn f(_: *Sink, _: u32, _: u32, _: ?*anyopaque) callconv(.winapi) HRESULT {
            return 0;
        }
    }.f,
};

fn vShape(ctx: *anyopaque, gpa: std.mem.Allocator, f: u32, em_px: f32, text: []const u8, out: *std.ArrayListUnmanaged(system.Glyph)) anyerror!f32 {
    return shapeLine(self(ctx), gpa, f, em_px, text, false, out);
}

fn vShapeRtl(ctx: *anyopaque, gpa: std.mem.Allocator, f: u32, em_px: f32, text: []const u8, out: *std.ArrayListUnmanaged(system.Glyph)) anyerror!f32 {
    return shapeLine(self(ctx), gpa, f, em_px, text, true, out);
}

/// Shapes a line with `IDWriteTextAnalyzer`: the runs of each script,
/// then the glyphs and their places for each run on the one face. With
/// `rtl`, the parts go from the right in the order of the text.
fn shapeLine(d: *DWrite, gpa: std.mem.Allocator, f: u32, em_px: f32, text: []const u8, rtl: bool, out: *std.ArrayListUnmanaged(system.Glyph)) anyerror!f32 {
    const an = d.analyzer orelse return error.NoShaper;
    if (text.len == 0) return 0;
    // UTF-16, and the byte index of each code unit. A bad UTF-8 byte is
    // the replacement character.
    var units: std.ArrayListUnmanaged(u16) = .empty;
    defer units.deinit(gpa);
    var bytes: std.ArrayListUnmanaged(u32) = .empty;
    defer bytes.deinit(gpa);
    var i: usize = 0;
    while (i < text.len) {
        const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        const cp: u21 = if (i + n <= text.len) (std.unicode.utf8Decode(text[i..][0..n]) catch 0xfffd) else 0xfffd;
        const step: usize = if (i + n <= text.len) n else 1;
        if (cp >= 0x10000) {
            const v = cp - 0x10000;
            try units.appendSlice(gpa, &.{ @intCast(0xd800 + (v >> 10)), @intCast(0xdc00 + (v & 0x3ff)) });
            try bytes.appendSlice(gpa, &.{ @intCast(i), @intCast(i) });
        } else {
            try units.append(gpa, @intCast(cp));
            try bytes.append(gpa, @intCast(i));
        }
        i += step;
    }
    const n_units: u32 = @intCast(units.items.len);
    var runs: std.ArrayListUnmanaged(Run) = .empty;
    defer runs.deinit(gpa);
    var source: Source = .{ .text = units.items.ptr, .len = n_units };
    var sink: Sink = .{ .gpa = &gpa, .runs = &runs };
    if (com.call(HRESULT, an, analyzer_script, .{ &source, @as(u32, 0), n_units, &sink }) < 0) return error.Shape;
    sort.stable(Run, runs.items, {}, struct {
        fn less(_: void, a: Run, b: Run) bool {
            return a.pos < b.pos;
        }
    }.less);
    var pen: f32 = 0;
    // The first glyph and the start of each part, for `rtl`.
    const Part = struct { glyph: usize, x: f32 };
    var parts: std.ArrayListUnmanaged(Part) = .empty;
    defer parts.deinit(gpa);
    for (runs.items) |r| {
        // The parts of the run for each face: the font fallback maps the
        // characters that the face lacks to another face.
        var at: u32 = r.pos;
        const end = r.pos + r.len;
        while (at < end) {
            var n: u32 = end - at;
            var fid = f;
            if (d.fallback) |fb| {
                var mapped: u32 = 0;
                var font: ?*anyopaque = null;
                var scale: f32 = 1;
                const rec = d.faces.items[f];
                if (com.call(HRESULT, fb, fallback_map, .{ &source, at, end - at, d.collection, rec.name16.ptr, @as(u32, rec.weight), @as(u32, if (rec.italic) style_italic else style_normal), @as(u32, stretch_normal), &mapped, &font, &scale }) >= 0) {
                    if (mapped > 0) n = mapped;
                    if (font) |x| {
                        defer com.release(x);
                        fid = d.faceOfFont(x) orelse f;
                    }
                }
            }
            const k = d.fallbackSlot(f, fid);
            try parts.append(gpa, .{ .glyph = out.items.len, .x = pen });
            pen = try shapePart(d, gpa, an, if (k == 0) f else fid, k, .{ .pos = at, .len = n, .sa = r.sa }, units.items, bytes.items, em_px, pen, rtl, out);
            at += n;
        }
    }
    // From right to left, the part that starts at x in the order of the
    // text moves to total - x - its width.
    if (rtl) for (parts.items, 0..) |p, pi| {
        const end_glyph = if (pi + 1 < parts.items.len) parts.items[pi + 1].glyph else out.items.len;
        const end_x = if (pi + 1 < parts.items.len) parts.items[pi + 1].x else pen;
        const shift = (pen - end_x) - p.x;
        for (out.items[p.glyph..end_glyph]) |*g| g.x += shift;
    };
    return pen;
}

/// Shapes the part `r` of a run on the face `f`, from `pen`, and gives the
/// glyphs `face` k. Gives the pen after the part.
fn shapePart(d: *DWrite, gpa: std.mem.Allocator, an: *anyopaque, f: u32, k: u8, r: Run, units: []const u16, bytes: []const u32, em_px: f32, pen_in: f32, rtl: bool, out: *std.ArrayListUnmanaged(system.Glyph)) !f32 {
    const face = d.faces.items[f].face;
    var pen = pen_in;
    {
        const txt = units[r.pos..][0..r.len];
        var max: u32 = r.len * 3 / 2 + 16;
        const cmap = try gpa.alloc(u16, r.len);
        defer gpa.free(cmap);
        const tprops = try gpa.alloc(u16, r.len);
        defer gpa.free(tprops);
        var gids = try gpa.alloc(u16, max);
        defer gpa.free(gids);
        var gprops = try gpa.alloc(u16, max);
        defer gpa.free(gprops);
        var count: u32 = 0;
        while (true) {
            gids = try gpa.realloc(gids, max);
            gprops = try gpa.realloc(gprops, max);
            const hr = com.call(HRESULT, an, analyzer_glyphs, .{ txt.ptr, r.len, face, @as(i32, 0), @as(i32, @intFromBool(rtl)), &r.sa, locale.ptr, @as(?*anyopaque, null), @as(?*anyopaque, null), @as(?*anyopaque, null), @as(u32, 0), max, cmap.ptr, tprops.ptr, gids.ptr, gprops.ptr, &count });
            if (hr == E_NOT_SUFFICIENT_BUFFER and max < 1 << 20) {
                max *= 2;
                continue;
            }
            if (hr < 0) return error.Shape;
            break;
        }
        const adv = try gpa.alloc(f32, count);
        defer gpa.free(adv);
        const offs = try gpa.alloc(GLYPH_OFFSET, count);
        defer gpa.free(offs);
        if (com.call(HRESULT, an, analyzer_placements, .{ txt.ptr, cmap.ptr, tprops.ptr, r.len, gids.ptr, gprops.ptr, count, face, em_px, @as(i32, 0), @as(i32, @intFromBool(rtl)), &r.sa, locale.ptr, @as(?*anyopaque, null), @as(?*anyopaque, null), @as(u32, 0), adv.ptr, offs.ptr }) < 0) return error.Shape;
        // The cluster of each glyph: the first code unit whose cluster
        // map starts at or before the glyph. From right to left, the pen
        // starts at the right end and each glyph goes to the left of
        // it, and an advance offset moves a glyph to the left.
        var width: f32 = 0;
        for (adv) |a| width += a;
        var right = pen + width;
        var unit: u32 = 0;
        for (0..count) |g| {
            while (unit + 1 < r.len and cmap[unit + 1] <= g) unit += 1;
            var x = pen + offs[g].advanceOffset;
            if (rtl) {
                right -= adv[g];
                x = right - offs[g].advanceOffset;
            }
            try out.append(gpa, .{
                .id = gids[g],
                .x = x,
                .y = -offs[g].ascenderOffset,
                .cluster = bytes[r.pos + unit],
                .face = k,
            });
            if (!rtl) pen += adv[g];
        }
        if (rtl) pen += width;
    }
    return pen;
}

const vtable: system.System.VTable = .{
    .open = vOpen,
    .metrics = vMetrics,
    .glyph = vGlyph,
    .advance = vAdvance,
    .kern = vKern,
    .raster = vRaster,
    .shape = vShape,
    .shapeRtl = vShapeRtl,
    .fallback = vFallback,
};

test "dwrite: Segoe UI gives metrics, glyphs, advances, and an image of a glyph" {
    const d = DWrite.init(std.testing.allocator) orelse return error.SkipZigTest;
    defer d.deinit();
    const s = d.backend();
    const id = s.open(.{ .family = "system-ui", .size = 14 }) orelse return error.NoFont;
    // The same description gives the same face.
    try std.testing.expectEqual(id, s.open(.{ .family = "system-ui", .size = 14 }).?);
    const m = s.metrics(id);
    try std.testing.expect(m.units_per_em >= 1000 and m.ascent > 0 and m.descent < 0);
    const a = s.glyph(id, 'A');
    try std.testing.expect(a != 0);
    try std.testing.expect(s.advance(id, a) > 0);
    // A bold face has wider glyphs.
    const bold = s.open(.{ .family = "system-ui", .size = 14, .weight = 700 }).?;
    try std.testing.expect(bold != id);
    try std.testing.expect(s.advance(bold, s.glyph(bold, 'W')) >= s.advance(id, s.glyph(id, 'W')));
    const bm = try s.raster(std.testing.allocator, id, a, 28, 0);
    defer bm.deinit(std.testing.allocator);
    try std.testing.expect(bm.width > 8 and bm.height > 12);
    // The glyph stands on the baseline.
    try std.testing.expect(bm.top < 0 and bm.top + @as(i32, @intCast(bm.height)) >= 0);
    var full: usize = 0;
    for (bm.pixels) |p| full += @intFromBool(p == 255);
    try std.testing.expect(full > 0);
    // A space has an advance and no image.
    const sp = try s.raster(std.testing.allocator, id, s.glyph(id, ' '), 28, 0);
    defer sp.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(u32, 0), sp.width);
}

test "dwrite: the families of ztk map to the fonts of Windows" {
    var buf: [3][]const u8 = undefined;
    try std.testing.expectEqualStrings("Segoe UI Variable Text", candidates(.{ .family = "system-ui", .size = 14 }, &buf)[0]);
    try std.testing.expectEqualStrings("Segoe UI Variable Small", candidates(.{ .family = "system-ui", .size = 11 }, &buf)[0]);
    try std.testing.expectEqualStrings("Segoe UI Variable Display", candidates(.{ .family = "system-ui", .size = 28 }, &buf)[0]);
    try std.testing.expectEqualStrings("Cascadia Mono", candidates(.{ .family = "monospace" }, &buf)[0]);
    try std.testing.expectEqualStrings("Arial", candidates(.{ .family = "Helvetica" }, &buf)[0]);
    try std.testing.expectEqualStrings("Georgia", candidates(.{ .family = "Georgia" }, &buf)[0]);
}

test "dwrite: the shaper kerns a pair and maps each glyph to its bytes" {
    const d = DWrite.init(std.testing.allocator) orelse return error.SkipZigTest;
    defer d.deinit();
    const s = d.backend();
    const id = s.open(.{ .family = "system-ui", .size = 14 }) orelse return error.NoFont;
    const em: f32 = 100;
    const unit = em / @as(f32, @floatFromInt(s.metrics(id).units_per_em));
    var out: std.ArrayListUnmanaged(system.Glyph) = .empty;
    defer out.deinit(std.testing.allocator);
    const end = try s.vtable.shape.?(s.ctx, std.testing.allocator, id, em, "AVo", &out);
    try std.testing.expectEqual(@as(usize, 3), out.items.len);
    // The kerning of the pair A V puts V before the end of the advance of A.
    const a_adv = @as(f32, @floatFromInt(s.advance(id, s.glyph(id, 'A')))) * unit;
    try std.testing.expect(out.items[1].x < a_adv - 0.5);
    try std.testing.expect(end > out.items[2].x);
    // A character of two bytes and one of four.
    out.clearRetainingCapacity();
    _ = try s.vtable.shape.?(s.ctx, std.testing.allocator, id, em, "\xc3\xa9x\xf0\x9f\x98\x80y", &out);
    try std.testing.expectEqual(@as(u32, 0), out.items[0].cluster);
    try std.testing.expectEqual(@as(u32, 2), out.items[1].cluster);
    try std.testing.expectEqual(@as(u32, 7), out.items[out.items.len - 1].cluster);
}

test "dwrite: the font fallback gives a face for the text of each script" {
    const d = DWrite.init(std.testing.allocator) orelse return error.SkipZigTest;
    defer d.deinit();
    if (d.fallback == null) return error.SkipZigTest;
    const s = d.backend();
    const id = s.open(.{ .family = "system-ui", .size = 14 }) orelse return error.NoFont;
    var out: std.ArrayListUnmanaged(system.Glyph) = .empty;
    defer out.deinit(std.testing.allocator);
    // Hangul, kana and Han, Han, Devanagari, Thai, Arabic, Hebrew,
    // Georgian, Ethiopic, Tamil, and an emoji.
    const samples = [_][]const u8{ "한국어", "日本語ひらがな", "中文汉字", "हिन्दी", "ไทย", "العربية", "עברית", "ქართული", "አማርኛ", "தமிழ்", "\u{1F600}" };
    for (samples) |txt| {
        out.clearRetainingCapacity();
        _ = try s.vtable.shape.?(s.ctx, std.testing.allocator, id, 20, txt, &out);
        // Each character has a glyph, from Segoe UI or a fallback face.
        for (out.items) |g| {
            try std.testing.expect(g.id != 0);
            if (g.face > 0) try std.testing.expect(s.vtable.fallback.?(s.ctx, id, g.face) != null);
        }
    }
    // Segoe UI has no Hangul: its glyphs come from a fallback face, and
    // the same face each time.
    out.clearRetainingCapacity();
    _ = try s.vtable.shape.?(s.ctx, std.testing.allocator, id, 20, "한국어", &out);
    try std.testing.expect(out.items[0].face > 0);
    try std.testing.expectEqual(out.items[0].face, out.items[2].face);
    // Latin stays on the face of the font, and a mixed line has both.
    out.clearRetainingCapacity();
    _ = try s.vtable.shape.?(s.ctx, std.testing.allocator, id, 20, "ab 한c", &out);
    try std.testing.expectEqual(@as(u8, 0), out.items[0].face);
    try std.testing.expect(out.items[3].face > 0);
    try std.testing.expectEqual(@as(u8, 0), out.items[4].face);
    try std.testing.expectEqual(@as(u32, 6), out.items[4].cluster);
}
