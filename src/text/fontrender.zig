//! The font render settings of the desktop and the glyph options that the
//! rasterizer takes from them (ztk#2170).
//!
//! A backend reads the settings of the desktop into a `Settings` record:
//! the XSETTINGS and the X resources of `Xft` on X11
//! (`platform/linux/xft.zig`). Each field is null when the desktop does
//! not set it. `Settings.glyphs` gives the options of the rasterizer
//! (`Glyphs`):
//!
//!   - antialias: on when the desktop does not set it.
//!   - hint: `none` when the desktop sets no hinting, so the glyphs keep
//!     the outline as it is. `hinting` false turns the hinting off.
//!     `hintslight` moves the horizontal edges of a glyph in the blue
//!     zones of its font (the baseline, the x-height, the cap height) to
//!     the rows of the zones; `hintmedium` and `hintfull` move each edge
//!     of a glyph and its origin to whole pixels (`text/hint.zig`). `hinting` true with
//!     no style is `hintslight`.
//!   - rgba: the order of the subpixels, for subpixel glyphs
//!     (`text/lcd.zig`) with the filter `lcdfilter` (`default` when not
//!     set). No anti-aliasing turns them off.
//!
//! So with no setting the options are the defaults, and the glyphs are
//! the same as before the settings.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The hint styles of fontconfig.
pub const HintStyle = enum { none, slight, medium, full };

/// The order of the subpixels of the screen (`Xft.rgba`).
pub const Rgba = enum { none, rgb, bgr, vrgb, vbgr };

/// The filter of the subpixel images (`Xft.lcdfilter`).
pub const LcdFilter = enum { none, default, light, legacy };

/// The font render settings of the desktop. Null: not set.
pub const Settings = struct {
    /// Dots per inch of the text.
    dpi: ?f32 = null,
    antialias: ?bool = null,
    hinting: ?bool = null,
    hintstyle: ?HintStyle = null,
    rgba: ?Rgba = null,
    lcdfilter: ?LcdFilter = null,
    /// The autohinter of FreeType. ztk has no hinter of the font
    /// programs, so each hint is an autohint and this field has no effect.
    autohint: ?bool = null,

    /// `s`, with each field that `s` does not set from `under`.
    pub fn over(s: Settings, under: Settings) Settings {
        var out = s;
        inline for (@typeInfo(Settings).@"struct".field_names) |name| {
            if (@field(out, name) == null) @field(out, name) = @field(under, name);
        }
        return out;
    }

    /// The options of the rasterizer.
    pub fn glyphs(s: Settings) Glyphs {
        const hint: HintStyle = if (s.hinting == false)
            .none
        else if (s.hintstyle) |h|
            h
        else if (s.hinting == true)
            .slight
        else
            .none;
        const aa = s.antialias orelse true;
        return .{
            .antialias = aa,
            .hint = hint,
            .rgba = if (aa) s.rgba orelse .none else .none,
            .lcdfilter = s.lcdfilter orelse .default,
        };
    }
};

/// The options of the rasterizer for the glyphs of the atlas. The
/// defaults give the glyphs with no setting.
pub const Glyphs = struct {
    antialias: bool = true,
    hint: HintStyle = .none,
    /// The order of the subpixels; `none` for gray glyphs.
    rgba: Rgba = .none,
    lcdfilter: LcdFilter = .default,
};

test "fontrender: no setting gives the default glyphs" {
    try std.testing.expectEqual(Glyphs{}, (Settings{}).glyphs());
}

test "fontrender: the hint style and the switch of hinting" {
    try std.testing.expectEqual(HintStyle.slight, (Settings{ .hinting = true }).glyphs().hint);
    try std.testing.expectEqual(HintStyle.full, (Settings{ .hintstyle = .full }).glyphs().hint);
    try std.testing.expectEqual(HintStyle.none, (Settings{ .hinting = false, .hintstyle = .full }).glyphs().hint);
    try std.testing.expect(!(Settings{ .antialias = false }).glyphs().antialias);
}

test "fontrender: subpixel glyphs need anti-aliasing" {
    try std.testing.expectEqual(Rgba.bgr, (Settings{ .rgba = .bgr }).glyphs().rgba);
    try std.testing.expectEqual(Rgba.none, (Settings{ .rgba = .bgr, .antialias = false }).glyphs().rgba);
    try std.testing.expectEqual(LcdFilter.light, (Settings{ .lcdfilter = .light }).glyphs().lcdfilter);
}

test "fontrender: a field of the first record comes before the second" {
    const a: Settings = .{ .dpi = 144, .antialias = false };
    const b: Settings = .{ .dpi = 96, .hintstyle = .slight };
    const m = a.over(b);
    try std.testing.expectEqual(@as(?f32, 144), m.dpi);
    try std.testing.expectEqual(@as(?bool, false), m.antialias);
    try std.testing.expectEqual(@as(?HintStyle, .slight), m.hintstyle);
    try std.testing.expectEqual(@as(?Rgba, null), m.rgba);
}
