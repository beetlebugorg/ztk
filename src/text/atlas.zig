//! The glyph atlas: one page of 1024 by 1024 coverage bytes. A shelf
//! packer puts the glyph images in rows with one texel of space between
//! images. The key of an image is the font, the glyph, and the
//! quarter-pixel x offset.
//!
//! Each shelf keeps the number of the last paint that used one of its
//! glyphs. When no space is left at the bottom, the shelf used longest
//! ago that is high enough, and that the current paint did not use,
//! starts again empty: its glyphs leave the maps, and the new glyph goes
//! there. So a zoom, which asks for new sizes at each frame, drops the
//! sizes of old frames and keeps the page (ztk#2385). The drop counts in
//! `restarts`, so a retained paint with places of the old glyphs paints
//! again. A record that the current try reused, with no lookup, can hold
//! a dropped glyph, so the first drop of a paint sets `restarted` and the
//! paint runs again; in that try each record paints again and looks up
//! its glyphs, so its drops need no other try (`touch_all`).
//!
//! When no shelf can go, a full page starts again empty one time in a
//! paint and sets `restarted`: the glyphs that a frame drew before it
//! point to places that new glyphs take, so the frame paints again
//! (ztk#779). A paint (`beginPaint`, `paintAgain`) that fills the page
//! again gives `error.AtlasFull`, as the frame needs more than a page. A
//! restart of the image page does not count: the glyph page can still
//! start again in that paint, and the paint has one try more. The
//! `generation` counts up at each change of the page, so a GPU renderer
//! knows when to upload it again.
//!
//! A second page, `images`, holds RGBA images (photos, and the control
//! parts that a platform draws) with straight alpha. An image has a
//! border of one texel that repeats its edge, so a filtered sample at
//! the edge stays inside the image. A full image page starts again
//! empty: each image goes in again at its next use. A paint that fills it
//! a second time needs more than it has, and the page gets twice as high,
//! up to 4096 rows (`ImagePage.grow`).
//!
//! `ext` holds the external images: an image with a texture of its own,
//! too large for the image page, such as the frame of a web view
//! (`external.zig`). Their patches go with the patches of the pages.
//!
//! `glyphs` has the options of the rasterizer from the font settings of
//! the desktop (`fontrender.zig`): the anti-aliasing and the hinting. A
//! change of the options (`setGlyphs`) starts the glyph page again, so
//! each glyph gets its new image at its next use.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Externals = @import("external.zig").Externals;
const font_mod = @import("font.zig");
const raster = @import("raster.zig");
const fontrender = @import("fontrender.zig");
const hint = @import("hint.zig");
const lcd = @import("lcd.zig");
const ttf = @import("ttf.zig");
const AtlasPatch = @import("../scene.zig").AtlasPatch;
const Font = font_mod.Font;

pub const AtlasGlyph = struct {
    /// x, y, w, h in texels.
    uv: [4]f32,
    /// The place of the image from the glyph origin, in device pixels.
    left: f32,
    top: f32,
    w: f32,
    h: f32,
    /// Three texels for each pixel: red, green, and blue coverage.
    lcd: bool = false,
};

/// A glyph image: its font, its glyph, its offset in quarter pixels in x
/// and y, and its turn in 1/4096 of a full turn (0 for a level glyph).
const Key = struct { owner: u32, font: *const Font, glyph: u16, sub: u2, sub_y: u2 = 0, turn: u16 = 0 };

/// The image of an outline of a picture (`draw.Picture.addGlyph`): its
/// id, its size in quarter pixels, and its offset in quarter pixels in x.
const OutlineKey = struct { owner: u32, id: u64, size: u32, sub: u2 };

/// Zeroes the rows of PIXELS (ROW bytes each) from `zeroed.*` up to
/// TO, at most to the end of the page.
fn zeroRows(pixels: []u8, zeroed: *u32, to: u32, row: usize) void {
    const end: u32 = @intCast(@min(@as(usize, to), pixels.len / row));
    if (end <= zeroed.*) return;
    @memset(pixels[@as(usize, zeroed.*) * row .. @as(usize, end) * row], 0);
    zeroed.* = end;
}

pub const Atlas = struct {
    pub const page_size = 1024;

    gpa: std.mem.Allocator,
    pixels: []u8 = &.{},
    /// The rows of `pixels` from the top that are zero or hold images.
    /// A page is zeroed a row at a time as its shelves grow, so the
    /// rows that no image reaches take no memory of the system (#2449).
    zeroed: u32 = 0,
    map: std.AutoHashMapUnmanaged(Key, AtlasGlyph) = .empty,
    /// The images of `getOutline`, on the same page.
    outlines: std.AutoHashMapUnmanaged(OutlineKey, AtlasGlyph) = .empty,
    /// The coverage of repeated canvas shapes, in the glyph page.
    sprites: std.AutoHashMapUnmanaged(struct { owner: u32, id: u64 }, AtlasGlyph) = .empty,
    sprite_area: u32 = 0,
    shelf_y: u32 = 1,
    shelf_h: u32 = 0,
    cursor_x: u32 = 1,
    /// The shelves of the page, by y. The last one is the open shelf at
    /// `shelf_y` while it has a glyph.
    shelves: std.ArrayListUnmanaged(Shelf) = .empty,
    /// Counts the paints (`beginPaint`): the number of the current one.
    paint_no: u32 = 1,
    /// Counts the shelves that started again empty (`evict`).
    evictions: u32 = 0,
    /// The try of the paint started after a restart or a drop in the
    /// paint: each glyph of the try comes from a lookup.
    touch_all: bool = false,
    /// Counts up at each change of the page.
    generation: u32 = 0,
    /// Counts up when the page starts again: the places of the glyphs
    /// that quads hold are then stale. Adding a glyph does not change it.
    restarts: u32 = 0,
    /// Counts the glyph and outline images that the page rasterized
    /// (`ZTK_FRAME_STATS`, ztk#2385).
    rasterized: u32 = 0,
    /// The regions of the page that changed since `takePatches`: x, y, w, h.
    pending: std.ArrayListUnmanaged([4]u32) = .empty,
    /// Counts the takes that gave patches. `takePatchesFor` compares it
    /// with the count of a surface to find the takes of other surfaces.
    takes: u32 = 0,
    /// Set when the page started again empty; the painter clears it
    /// before a frame and paints the frame again when it is set after.
    restarted: bool = false,
    /// Set when the glyph page started again in the current paint
    /// (`beginPaint`): a second fill of the page in the paint is
    /// `error.AtlasFull`.
    glyph_restarted: bool = false,
    /// The image page started again in this paint: it grows and does not
    /// start again, so the quads of the paint keep the places of their images
    /// (ztk#2381).
    image_restarted: bool = false,
    /// The tries of the current paint (`paintAgain`).
    tries: u8 = 0,
    /// Counts the glyphs that a frame left out because the page was full.
    /// The web build gives it to its tests (`ztk_glyphs_dropped`).
    dropped: u32 = 0,
    /// Counts the images that a try of a paint left out because the
    /// largest image page was full. The frame writes a line about them.
    images_dropped: u32 = 0,
    images: ImagePage = .{},
    /// The app that paints, in each key of the page: 0, or the number of a
    /// guest (`guest.zig`). Two apps can give one key to two images.
    owner: u32 = 0,
    ext: Externals = .{},
    /// The options of the rasterizer for the glyphs of the page.
    glyphs: fontrender.Glyphs = .{},

    const Shelf = struct { y: u32, h: u32, x: u32, used: u32 };

    fn ownKey(a: *const Atlas, key: u64) u64 {
        if (a.owner == 0) return key;
        return std.hash.Wyhash.hash(a.owner, std.mem.asBytes(&key));
    }

    pub fn init(gpa: std.mem.Allocator) Atlas {
        return .{ .gpa = gpa };
    }

    pub fn deinit(a: *Atlas) void {
        a.map.deinit(a.gpa);
        a.outlines.deinit(a.gpa);
        a.sprites.deinit(a.gpa);
        a.pending.deinit(a.gpa);
        a.shelves.deinit(a.gpa);
        a.gpa.free(a.pixels);
        a.images.deinit(a.gpa);
        a.ext.deinit(a.gpa);
    }

    /// The place of an RGBA image in the image page, in texels: x, y, w,
    /// h. `key` names the image and its version: the same key gives the
    /// same place without a copy. Null for an image larger than the page.
    /// A full page starts again empty: the frame paints again
    /// (`restarted`), as for the coverage page, so no quad of the frame
    /// keeps the place of an image that is gone.
    pub fn image(a: *Atlas, key: u64, width: u32, height: u32, rgba: []const u8) !?[4]f32 {
        const before = a.images.restarts;
        const uv = try a.images.putPart(a.gpa, a.ownKey(key), width, height, rgba, .{ 0, 0, width, height }, !a.image_restarted);
        if (a.images.restarts != before) {
            a.restarted = true;
            a.image_restarted = true;
        }
        return uv;
    }

    /// `image` for the part x, y, w, h of an RGBA image of `width` by
    /// `height`, a tile of an image larger than the page. The border of
    /// the part has the texels of the image around it, so a bilinear
    /// sample at the edge of a tile reads the next tile.
    pub fn imagePart(a: *Atlas, key: u64, width: u32, height: u32, rgba: []const u8, part: [4]u32) !?[4]f32 {
        const before = a.images.restarts;
        const uv = try a.images.putPart(a.gpa, a.ownKey(key), width, height, rgba, part, !a.image_restarted);
        if (a.images.restarts != before) {
            a.restarted = true;
            a.image_restarted = true;
        }
        return uv;
    }

    /// The place of the image `key` in the image page, or null when the
    /// page does not have it.
    pub fn imageAt(a: *const Atlas, key: u64) ?[4]f32 {
        return a.images.map.get(a.ownKey(key));
    }

    /// Keeps `key` as an image with no texels, for an image that cannot be
    /// decoded: `imageAt` then gives a width of 0, and the next frame does
    /// not decode it again. It goes when the image page starts again.
    pub fn noImage(a: *Atlas, key: u64) error{OutOfMemory}!void {
        try a.images.map.put(a.gpa, a.ownKey(key), .{ 0, 0, 0, 0 });
    }

    /// Rows of 1024 texels of RGBA, 4 bytes each, or empty with no image.
    /// The page has 1024 rows, and more when a paint needs them
    /// (`ImagePage.grow`).
    pub fn imagePage(a: *const Atlas) []const u8 {
        return a.images.pixels;
    }

    /// The coverage image of a glyph in device pixels, with no place in
    /// the atlas: `sub_x` is the x offset of the origin, 0 to 1. A font of
    /// the system gets its images from the system.
    pub fn glyphBitmap(gpa: std.mem.Allocator, font: *Font, glyph: u16, sub_x: f32) !raster.Bitmap {
        return glyphBitmapWith(gpa, font, glyph, sub_x, .{});
    }

    /// The outline of a glyph. One with bad data in the font has no
    /// contours, so it draws nothing and the rest of the frame draws
    /// (ztk#2485).
    fn glyphOutline(gpa: std.mem.Allocator, font: *const Font, glyph: u16) error{OutOfMemory}!ttf.Outline {
        return font.face.outlineAt(gpa, glyph, font.axisCoords()) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => .{ .points = &.{}, .contour_ends = &.{} },
        };
    }

    /// `glyphBitmap` with the options `g` of the rasterizer.
    pub fn glyphBitmapWith(gpa: std.mem.Allocator, font: *Font, glyph: u16, sub_x: f32, g: fontrender.Glyphs) !raster.Bitmap {
        const bm = if (font.system) |s| try s.raster(gpa, font.sys_face, glyph, font.size * font.scale, sub_x) else bm: {
            const o = try glyphOutline(gpa, font, glyph);
            defer o.deinit(gpa);
            const us = font.unitScale();
            const shear: f32 = if (font.slant) font_mod.slant_shear else 0;
            const xf: raster.Xf = .{ .a = us, .c = us * shear, .d = -us, .e = sub_x };
            const sub = g.rgba != .none and g.antialias and !font.face.pixel;
            if (g.hint == .none and !sub) break :bm try raster.rasterizeXf(gpa, o, xf);
            if (g.hint == .slight and font.blues == null) font.blues = hint.blues(gpa, font.face, font.axisCoords());
            const pts = try devicePoints(gpa, o, xf, g.hint, font.slant, if (font.blues) |*b| b else null, us);
            defer gpa.free(pts);
            if (sub) break :bm try lcd.render(gpa, pts, o.contour_ends, g.rgba, g.lcdfilter);
            break :bm try raster.rasterizeXf(gpa, .{ .points = pts, .contour_ends = o.contour_ends }, .{ .a = 1, .d = 1 });
        };
        // A pixel font, and the glyphs with no anti-aliasing: a pixel is
        // full when the outline covers half of it or more.
        if (font.face.pixel or !g.antialias) for (bm.pixels) |*p| {
            p.* = if (p.* >= 128) 255 else 0;
        };
        return bm;
    }

    /// The points of an outline in device pixels, with the edges on
    /// whole pixels for a hint style (`hint.zig`). `slight` moves the y
    /// of the edges in the blue zones `blues` of the font, at `scale`
    /// pixels for each font unit, and nothing else. `medium` and `full`
    /// hint each axis of each glyph on its own, and put the origin on a
    /// whole pixel, except for a slanted glyph, which has no vertical
    /// edges. The caller frees the points.
    fn devicePoints(gpa: std.mem.Allocator, o: @import("ttf.zig").Outline, xf0: raster.Xf, style: fontrender.HintStyle, slant: bool, blues: ?*const hint.Blues, scale: f32) ![]@import("ttf.zig").Point {
        var xf = xf0;
        const both = (style == .medium or style == .full) and !slant;
        if (both) xf.e = @round(xf.e);
        const pts = try gpa.alloc(@import("ttf.zig").Point, o.points.len);
        errdefer gpa.free(pts);
        for (o.points, pts) |p, *q| q.* = .{ .x = xf.a * p.x + xf.c * p.y + xf.e, .y = xf.b * p.x + xf.d * p.y + xf.f, .on_curve = p.on_curve };
        if (style == .slight) {
            if (blues) |b| try hint.snapBlues(gpa, pts, o.contour_ends, b, scale);
        } else if (style != .none) try hint.snap(gpa, pts, o.contour_ends, .y);
        if (both) try hint.snap(gpa, pts, o.contour_ends, .x);
        return pts;
    }

    /// Sets the options of the rasterizer. A change starts the glyph page
    /// again and gives true: the caller paints each window again.
    pub fn setGlyphs(a: *Atlas, g: fontrender.Glyphs) bool {
        if (std.meta.eql(a.glyphs, g)) return false;
        a.glyphs = g;
        a.empty();
        return true;
    }

    /// The image of a glyph. `sub` is the quarter-pixel x offset, 0..3.
    pub fn get(a: *Atlas, font: *Font, glyph: u16, sub: u2) !AtlasGlyph {
        const key: Key = .{ .owner = a.owner, .font = font.base orelse font, .glyph = glyph, .sub = sub };
        if (a.map.get(key)) |g| return a.touch(g);
        const sub_x = @as(f32, @floatFromInt(sub)) * 0.25;
        const bm = try glyphBitmapWith(a.gpa, font, glyph, sub_x, a.glyphs);
        defer bm.deinit(a.gpa);
        return a.put(key, bm);
    }

    /// The steps of `getTurned` in a full turn.
    pub const turn_steps = 4096;

    /// The image of a glyph turned by `turn` steps of `turn_steps`,
    /// counterclockwise on the screen, about its origin, moved by
    /// `sub_x` and `sub_y` quarter pixels. The base line of the glyph
    /// goes along the direction (cos, -sin) of the turn. A font of the
    /// system has no outline to turn: error.NoOutline.
    pub fn getTurned(a: *Atlas, font: *Font, glyph: u16, sub_x: u2, sub_y: u2, turn: u16) !AtlasGlyph {
        const key: Key = .{ .owner = a.owner, .font = font.base orelse font, .glyph = glyph, .sub = sub_x, .sub_y = sub_y, .turn = turn % turn_steps };
        if (a.map.get(key)) |g| return a.touch(g);
        if (font.system != null) return error.NoOutline;
        const o = try glyphOutline(a.gpa, font, glyph);
        defer o.deinit(a.gpa);
        const r = @as(f32, @floatFromInt(key.turn)) * (2 * std.math.pi / @as(f32, turn_steps));
        const s = font.unitScale();
        const dx = @cos(r);
        const dy = -@sin(r);
        // A slanted font shears the glyph before the turn.
        const k: f32 = if (font.slant) font_mod.slant_shear else 0;
        // The base line along (dx, dy), and the y of the font (up) along
        // (dy, -dx), the base line turned a quarter counterclockwise.
        const bm = try raster.rasterizeXf(a.gpa, o, .{
            .a = s * dx,
            .b = s * dy,
            .c = s * (dx * k + dy),
            .d = s * (dy * k - dx),
            .e = @as(f32, @floatFromInt(sub_x)) * 0.25,
            .f = @as(f32, @floatFromInt(sub_y)) * 0.25,
        });
        defer bm.deinit(a.gpa);
        // A turned glyph has no hinting; it follows the anti-aliasing.
        if (!a.glyphs.antialias) for (bm.pixels) |*p| {
            p.* = if (p.* >= 128) 255 else 0;
        };
        return a.put(key, bm);
    }

    /// The image of an outline of size 1 with the y axis down (`pts` x
    /// and y in turn, `ends` the index after the last point of each
    /// contour) at `size4` quarter pixels, moved right by `sub` quarter
    /// pixels. `id` names the outline for each size.
    pub fn getOutline(a: *Atlas, id: u64, size4: u32, sub: u2, pts: []const f32, ends: []const u16) !AtlasGlyph {
        const key: OutlineKey = .{ .owner = a.owner, .id = id, .size = size4, .sub = sub };
        if (a.outlines.get(key)) |g| return a.touch(g);
        const n = pts.len / 2;
        const points = try a.gpa.alloc(ttf.Point, n);
        defer a.gpa.free(points);
        for (points, 0..) |*p, i| p.* = .{ .x = pts[2 * i], .y = pts[2 * i + 1], .on_curve = true };
        const last = try a.gpa.alloc(u16, ends.len);
        defer a.gpa.free(last);
        for (last, ends) |*l, e| {
            if (e == 0 or e > n) return error.GlyphTooLarge;
            l.* = e - 1;
        }
        const s = @as(f32, @floatFromInt(size4)) * 0.25;
        const bm = try raster.rasterizeXf(a.gpa, .{ .points = points, .contour_ends = last }, .{ .a = s, .d = s, .e = @as(f32, @floatFromInt(sub)) * 0.25 });
        defer bm.deinit(a.gpa);
        const entry = try a.place(bm);
        try a.outlines.put(a.gpa, key, entry);
        a.rasterized +%= 1;
        return entry;
    }

    /// Finds the single-channel image of a small canvas mesh. The caller
    /// supplies the color, just as for a glyph.
    pub fn spriteAt(a: *Atlas, id: u64) ?[4]f32 {
        const entry = a.sprites.get(.{ .owner = a.owner, .id = id }) orelse return null;
        return a.touch(entry).uv;
    }

    /// A cheap check before spending paint time on the mask. The actual
    /// insertion checks again so no caller can overrun the sprite budget.
    pub fn spriteRoom(a: *const Atlas, width: u32, height: u32) bool {
        if (width == 0 or height == 0 or width > 64 or height > 64) return false;
        const area = (width + 1) * (height + 1);
        if (a.sprites.count() >= 512 or a.sprite_area + area > page_size * page_size / 8) return false;
        const row = if (a.cursor_x + width + 1 <= page_size) a.shelf_y else a.shelf_y + a.shelf_h + 1;
        if (row + height + 1 > 3 * page_size / 4) return false;
        return true;
    }

    /// Sprite placement is optional. Never evict a glyph or restart the
    /// page for a sprite. Bound both the area and the number of entries
    /// between page resets, leaving most of the page for letters.
    pub fn sprite(a: *Atlas, id: u64, width: u32, height: u32, mask: []u8) !?[4]f32 {
        if (a.spriteAt(id)) |uv| return uv;
        if (!a.spriteRoom(width, height) or mask.len != width * height) return null;
        const area = (width + 1) * (height + 1);
        const entry = try a.place(.{ .width = width, .height = height, .left = 0, .top = 0, .pixels = mask });
        try a.sprites.put(a.gpa, .{ .owner = a.owner, .id = id }, entry);
        a.sprite_area += area;
        return entry.uv;
    }

    /// Puts the image of a glyph in the page under `key`.
    fn put(a: *Atlas, key: Key, bm: raster.Bitmap) !AtlasGlyph {
        const entry = try a.place(bm);
        a.rasterized +%= 1;
        try a.map.put(a.gpa, key, entry);
        return entry;
    }

    /// Puts an image in the page, and gives its place.
    fn place(a: *Atlas, bm: raster.Bitmap) !AtlasGlyph {
        var entry: AtlasGlyph = .{ .uv = .{ 0, 0, 0, 0 }, .left = @floatFromInt(bm.left), .top = @floatFromInt(bm.top), .w = 0, .h = 0 };
        if (bm.width > 0 and bm.height > 0) {
            // Also with a new page, an image larger than it has no place.
            if (bm.width + 2 > page_size or bm.height + 2 > page_size) return error.AtlasFull;
            if (a.pixels.len == 0) {
                a.pixels = try a.gpa.alloc(u8, page_size * page_size);
                a.zeroed = 0;
            }
            if (a.cursor_x + bm.width + 1 > page_size) {
                a.shelf_y += a.shelf_h + 1;
                a.shelf_h = 0;
                a.cursor_x = 1;
            }
            if (a.shelf_y + bm.height + 1 > page_size) {
                if (try a.reuse(bm)) |e| return e;
                // Glyphs of sizes and scales that are no longer in use
                // fill the page, for example after a full screen.
                if (a.glyph_restarted or a.shelf_y == 1) return error.AtlasFull;
                a.empty();
                a.restarted = true;
                a.glyph_restarted = true;
            }
            zeroRows(a.pixels, &a.zeroed, a.shelf_y + bm.height + 1, page_size);
            var y: u32 = 0;
            while (y < bm.height) : (y += 1) {
                const dst = (a.shelf_y + y) * page_size + a.cursor_x;
                @memcpy(a.pixels[dst..][0..bm.width], bm.pixels[y * bm.width ..][0..bm.width]);
            }
            entry.uv = .{ @floatFromInt(a.cursor_x), @floatFromInt(a.shelf_y), @floatFromInt(bm.width), @floatFromInt(bm.height) };
            const open = a.shelves.items.len > 0 and a.shelves.items[a.shelves.items.len - 1].y == a.shelf_y;
            if (!open) try a.shelves.append(a.gpa, .{ .y = a.shelf_y, .h = 0, .x = 0, .used = a.paint_no });
            const sh = &a.shelves.items[a.shelves.items.len - 1];
            sh.h = @max(sh.h, bm.height);
            sh.x = a.cursor_x + bm.width + 1;
            sh.used = a.paint_no;
            entry.w = @floatFromInt(if (bm.lcd) bm.width / 3 else bm.width);
            entry.lcd = bm.lcd;
            entry.h = @floatFromInt(bm.height);
            try a.pending.append(a.gpa, .{ a.cursor_x, a.shelf_y, bm.width, bm.height });
            a.cursor_x += bm.width + 1;
            a.shelf_h = @max(a.shelf_h, bm.height);
            a.generation += 1;
        }
        return entry;
    }

    /// Marks the shelf of a glyph as used by the current paint.
    fn touch(a: *Atlas, g: AtlasGlyph) AtlasGlyph {
        if (g.uv[3] > 0) if (a.shelfAt(@intFromFloat(g.uv[1]))) |i| {
            a.shelves.items[i].used = a.paint_no;
        };
        return g;
    }

    /// The index of the shelf that holds the row y.
    fn shelfAt(a: *const Atlas, y: u32) ?usize {
        var lo: usize = 0;
        var hi: usize = a.shelves.items.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            const sh = a.shelves.items[mid];
            if (y < sh.y) hi = mid else if (y >= sh.y + sh.h) lo = mid + 1 else return mid;
        }
        return null;
    }

    /// Puts an image in a shelf above the bottom: one that this paint
    /// uses with room left, else the shelf used longest ago, emptied.
    /// Null when no shelf is high enough or each one is in use.
    fn reuse(a: *Atlas, bm: raster.Bitmap) !?AtlasGlyph {
        var pick: ?usize = null;
        for (a.shelves.items, 0..) |sh, i| {
            if (sh.h < bm.height or sh.y == a.shelf_y) continue;
            // A shelf of the current paint with room: no drop.
            if (sh.x + bm.width + 1 <= page_size and sh.used == a.paint_no) {
                pick = i;
                break;
            }
            if (sh.used == a.paint_no) continue;
            // A shelf much higher than the glyph wastes its rows.
            if (sh.h > bm.height * 2 + 8) continue;
            if (pick == null or sh.used < a.shelves.items[pick.?].used) pick = i;
        }
        const i = pick orelse return null;
        const sh = &a.shelves.items[i];
        if (sh.used != a.paint_no or sh.x + bm.width + 1 > page_size) try a.evict(i);
        var entry: AtlasGlyph = .{ .uv = .{ 0, 0, 0, 0 }, .left = @floatFromInt(bm.left), .top = @floatFromInt(bm.top), .w = 0, .h = 0 };
        var y: u32 = 0;
        while (y < bm.height) : (y += 1) {
            const dst = (sh.y + y) * page_size + sh.x;
            @memcpy(a.pixels[dst..][0..bm.width], bm.pixels[y * bm.width ..][0..bm.width]);
        }
        entry.uv = .{ @floatFromInt(sh.x), @floatFromInt(sh.y), @floatFromInt(bm.width), @floatFromInt(bm.height) };
        entry.w = @floatFromInt(if (bm.lcd) bm.width / 3 else bm.width);
        entry.lcd = bm.lcd;
        entry.h = @floatFromInt(bm.height);
        try a.pending.append(a.gpa, .{ sh.x, sh.y, bm.width, bm.height });
        sh.x += bm.width + 1;
        sh.used = a.paint_no;
        a.generation += 1;
        return entry;
    }

    /// Empties the shelf i: its glyphs leave the maps, and its rows go
    /// to zero, so a filtered sample at the edge of a new glyph reads no
    /// old one.
    fn evict(a: *Atlas, i: usize) !void {
        const sh = &a.shelves.items[i];
        const y0: f32 = @floatFromInt(sh.y);
        const y1: f32 = @floatFromInt(sh.y + sh.h);
        inline for (.{ &a.map, &a.outlines, &a.sprites }) |m| {
            var it = m.iterator();
            while (it.next()) |kv| {
                const v = kv.value_ptr.uv;
                if (v[3] > 0 and v[1] >= y0 and v[1] < y1) {
                    m.removeByPtr(kv.key_ptr);
                }
            }
        }
        @memset(a.pixels[sh.y * page_size ..][0 .. sh.h * page_size], 0);
        try a.pending.append(a.gpa, .{ 0, sh.y, page_size, sh.h });
        sh.x = 1;
        a.restarts +%= 1;
        a.evictions +%= 1;
        if (!a.touch_all) a.restarted = true;
    }

    /// Starts the page again with no glyph. The bytes stay; no glyph
    /// points to them.
    fn empty(a: *Atlas) void {
        a.restarts +%= 1;
        a.shelves.clearRetainingCapacity();
        a.map.clearRetainingCapacity();
        a.outlines.clearRetainingCapacity();
        a.sprites.clearRetainingCapacity();
        a.sprite_area = 0;
        a.pending.clearRetainingCapacity();
        a.shelf_y = 1;
        a.shelf_h = 0;
        a.cursor_x = 1;
    }

    /// Moves the changed regions into `out`, each with a copy of its bytes.
    /// The bytes belong to `gpa`, and the receiver frees them.
    pub fn takePatches(a: *Atlas, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch)) !void {
        for (a.pending.items) |r| {
            const bytes = try gpa.alloc(u8, @as(usize, r[2]) * r[3]);
            errdefer gpa.free(bytes);
            var y: u32 = 0;
            while (y < r[3]) : (y += 1) {
                const src = (r[1] + y) * page_size + r[0];
                @memcpy(bytes[y * r[2] ..][0..r[2]], a.pixels[src..][0..r[2]]);
            }
            try out.append(gpa, .{ .x = r[0], .y = r[1], .w = r[2], .h = r[3], .bytes = bytes });
        }
        const had = a.pending.items.len > 0 or a.images.pending.items.len > 0 or a.ext.hasPending();
        try a.images.takePatches(gpa, out);
        try a.ext.takePatches(gpa, out);
        if (had) a.takes +%= 1;
        a.pending.clearRetainingCapacity();
    }

    /// The `seen` of a surface that has none of the page.
    pub const seen_none: u32 = std.math.maxInt(u32);

    /// Takes the patches for one of several surfaces. `seen` is the count
    /// of takes after the last take of the surface. When another surface
    /// took patches since then, the surface gets one patch with each used
    /// row of the page.
    pub fn takePatchesFor(a: *Atlas, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch), seen: *u32) !void {
        const rows = @min(a.shelf_y + a.shelf_h, page_size);
        if (seen.* != a.takes and a.pixels.len > 0 and rows > 0) {
            const bytes = try gpa.dupe(u8, a.pixels[0 .. @as(usize, rows) * page_size]);
            errdefer gpa.free(bytes);
            try out.append(gpa, .{ .x = 0, .y = 0, .w = page_size, .h = rows, .bytes = bytes });
            a.pending.clearRetainingCapacity();
            try a.images.takeAll(gpa, out);
            try a.ext.takeAll(gpa, out);
            a.takes +%= 1;
        } else {
            try a.takePatches(gpa, out);
        }
        seen.* = a.takes;
    }

    /// Copies the bytes of a patch into the page. The render thread uses it on its own copy.
    pub fn applyPatch(a: *Atlas, p: AtlasPatch) !void {
        if (p.ext != 0) return a.ext.apply(a.gpa, p);
        if (p.rgba) return a.images.apply(a.gpa, p);
        if (a.pixels.len == 0) {
            a.pixels = try a.gpa.alloc(u8, page_size * page_size);
            a.zeroed = 0;
        }
        zeroRows(a.pixels, &a.zeroed, p.y + p.h + 1, page_size);
        var y: u32 = 0;
        while (y < p.h) : (y += 1) {
            const dst = (p.y + y) * page_size + p.x;
            @memcpy(a.pixels[dst..][0..p.w], p.bytes[y * p.w ..][0..p.w]);
        }
        a.generation += 1;
    }

    /// The most tries of a paint: each page starts again at most one time
    /// in a paint, the glyph page by its guard and the image page when
    /// the paint fits, and the last try draws on the pages as they are.
    pub const max_tries = 3;

    /// Starts the paint of a frame or a popup: no page started again yet.
    pub fn beginPaint(a: *Atlas) void {
        a.paint_no +%= 1;
        a.touch_all = false;
        a.restarted = false;
        a.glyph_restarted = false;
        a.image_restarted = false;
        a.images_dropped = 0;
        a.tries = 0;
    }

    /// After a try of a paint: true when a page started again in the try,
    /// so the quads of the try before the restart point to places that
    /// other images took, and the paint must run again. False at
    /// `max_tries`.
    pub fn paintAgain(a: *Atlas) bool {
        if (!a.restarted) return false;
        a.restarted = false;
        a.touch_all = true;
        a.tries += 1;
        if (a.tries >= max_tries) return false;
        a.images_dropped = 0;
        return true;
    }

    /// Counts the restarts of both pages (`restarts`).
    pub fn epoch(a: *const Atlas) u32 {
        return a.restarts +% a.images.restarts;
    }

    /// 1024 by 1024, one byte of coverage for each texel.
    pub fn page(a: *const Atlas) []const u8 {
        return a.pixels;
    }
};

/// The RGBA page of the atlas, with a shelf packer as the coverage page.
pub const ImagePage = struct {
    pub const page_size = Atlas.page_size;
    /// The most rows of the page: a side of 4096 is in the limits of each
    /// GPU that ztk draws on.
    pub const max_rows = 4 * page_size;
    const row_bytes = page_size * 4;
    /// The rows of `page_size` texels, `rowCount` of them.
    pixels: []u8 = &.{},
    /// The rows of `pixels` from the top that are zero or hold images.
    /// A page is zeroed a row at a time as its shelves grow, so the
    /// rows that no image reaches take no memory of the system (#2449).
    zeroed: u32 = 0,
    map: std.AutoHashMapUnmanaged(u64, [4]f32) = .empty,
    shelf_y: u32 = 0,
    shelf_h: u32 = 0,
    cursor_x: u32 = 0,
    generation: u32 = 0,
    restarts: u32 = 0,
    /// Counts the images that found no place in the largest page.
    refused: u32 = 0,
    pending: std.ArrayListUnmanaged([4]u32) = .empty,

    fn deinit(p: *ImagePage, gpa: std.mem.Allocator) void {
        p.map.deinit(gpa);
        p.pending.deinit(gpa);
        gpa.free(p.pixels);
    }

    fn ensure(p: *ImagePage, gpa: std.mem.Allocator) !void {
        if (p.pixels.len > 0) return;
        p.pixels = try gpa.alloc(u8, page_size * page_size * 4);
        p.zeroed = 0;
    }

    /// The rows of the page: 1024, 2048, or 4096, and 0 with no page.
    pub fn rowCount(p: *const ImagePage) u32 {
        return @intCast(p.pixels.len / row_bytes);
    }

    /// Makes the page twice as high until it has `rows` rows. Each image
    /// keeps its place. False past `max_rows`, or with no memory.
    fn grow(p: *ImagePage, gpa: std.mem.Allocator, rows: u32) bool {
        var n = p.rowCount();
        while (n < rows) n *= 2;
        if (n > max_rows) return false;
        p.pixels = gpa.realloc(p.pixels, @as(usize, n) * row_bytes) catch return false;
        return true;
    }

    /// Starts the page again with no image.
    fn empty(p: *ImagePage) void {
        p.restarts +%= 1;
        p.map.clearRetainingCapacity();
        p.shelf_y = 0;
        p.shelf_h = 0;
        p.cursor_x = 0;
    }

    /// A full page starts again, which drops the images of old frames.
    /// With `may_restart` false it did so in this paint, and the page
    /// grows: the paint needs more than the page has (ztk#2573). Null for
    /// a part that the largest page cannot hold: the page keeps the
    /// images that the paint placed.
    fn putPart(p: *ImagePage, gpa: std.mem.Allocator, key: u64, width: u32, height: u32, rgba: []const u8, part: [4]u32, may_restart: bool) !?[4]f32 {
        if (p.map.get(key)) |uv| return uv;
        // The part with its border of one texel on each side, from the
        // image around it or its own edge.
        const w = part[2] + 2;
        const h = part[3] + 2;
        if (part[2] == 0 or part[3] == 0 or w > page_size or h > page_size or rgba.len < @as(usize, width) * height * 4) return null;
        if (@as(u64, part[0]) + part[2] > width or @as(u64, part[1]) + part[3] > height) return null;
        try p.ensure(gpa);
        if (p.cursor_x + w > page_size) {
            p.shelf_y += p.shelf_h;
            p.shelf_h = 0;
            p.cursor_x = 0;
        }
        if (p.shelf_y + h > p.rowCount()) {
            if (may_restart) {
                p.empty();
                return p.putPart(gpa, key, width, height, rgba, part, false);
            }
            if (!p.grow(gpa, p.shelf_y + h)) {
                p.refused +%= 1;
                return null;
            }
        }
        const x0 = p.cursor_x;
        const y0 = p.shelf_y;
        zeroRows(p.pixels, &p.zeroed, y0 + h, page_size * 4);
        var y: u32 = 0;
        while (y < h) : (y += 1) {
            const sy = std.math.clamp(@as(i64, part[1]) + y - 1, 0, height - 1);
            var x: u32 = 0;
            while (x < w) : (x += 1) {
                const sx = std.math.clamp(@as(i64, part[0]) + x - 1, 0, width - 1);
                const src: usize = @intCast((sy * width + sx) * 4);
                const dst = ((y0 + y) * page_size + x0 + x) * 4;
                @memcpy(p.pixels[dst..][0..4], rgba[src..][0..4]);
            }
        }
        try p.pending.append(gpa, .{ x0, y0, w, h });
        p.cursor_x += w;
        p.shelf_h = @max(p.shelf_h, h);
        p.generation += 1;
        const uv: [4]f32 = .{ @floatFromInt(x0 + 1), @floatFromInt(y0 + 1), @floatFromInt(part[2]), @floatFromInt(part[3]) };
        try p.map.put(gpa, key, uv);
        return uv;
    }

    fn copy(p: *const ImagePage, gpa: std.mem.Allocator, r: [4]u32) !AtlasPatch {
        const row = @as(usize, r[2]) * 4;
        const bytes = try gpa.alloc(u8, row * r[3]);
        var y: u32 = 0;
        while (y < r[3]) : (y += 1) {
            const src = ((r[1] + y) * page_size + r[0]) * 4;
            @memcpy(bytes[y * row ..][0..row], p.pixels[src..][0..row]);
        }
        return .{ .x = r[0], .y = r[1], .w = r[2], .h = r[3], .bytes = bytes, .rgba = true };
    }

    fn takePatches(p: *ImagePage, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch)) !void {
        for (p.pending.items) |r| {
            const patch = try p.copy(gpa, r);
            out.append(gpa, patch) catch |e| {
                gpa.free(patch.bytes);
                return e;
            };
        }
        p.pending.clearRetainingCapacity();
    }

    /// One patch with each used row, for a surface that missed a take.
    fn takeAll(p: *ImagePage, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AtlasPatch)) !void {
        p.pending.clearRetainingCapacity();
        const rows = @min(p.shelf_y + p.shelf_h, p.rowCount());
        if (p.pixels.len == 0 or rows == 0) return;
        const patch = try p.copy(gpa, .{ 0, 0, page_size, rows });
        out.append(gpa, patch) catch |e| {
            gpa.free(patch.bytes);
            return e;
        };
    }

    fn apply(p: *ImagePage, gpa: std.mem.Allocator, patch: AtlasPatch) !void {
        try p.ensure(gpa);
        // The page of the UI side grew.
        const end = @as(u32, patch.y) + patch.h;
        if (end > p.rowCount() and !p.grow(gpa, end)) return error.OutOfMemory;
        zeroRows(p.pixels, &p.zeroed, end, page_size * 4);
        const row = @as(usize, patch.w) * 4;
        var y: u32 = 0;
        while (y < patch.h) : (y += 1) {
            const dst = ((patch.y + y) * page_size + patch.x) * 4;
            @memcpy(p.pixels[dst..][0..row], patch.bytes[y * row ..][0..row]);
        }
        p.generation += 1;
    }
};

test "atlas: an image goes in the image page with a border of its edge" {
    var a = Atlas.init(std.testing.allocator);
    defer a.deinit();
    const px = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 128 };
    const uv = (try a.image(7, 2, 1, &px)).?;
    try std.testing.expectEqual([4]f32{ 1, 1, 2, 1 }, uv);
    // The same key gives the same place.
    try std.testing.expectEqual(uv, (try a.image(7, 2, 1, &px)).?);
    const page = a.imagePage();
    const at = struct {
        fn f(pg: []const u8, x: usize, y: usize) []const u8 {
            return pg[(y * Atlas.page_size + x) * 4 ..][0..4];
        }
    }.f;
    try std.testing.expectEqualSlices(u8, px[0..4], at(page, 1, 1));
    try std.testing.expectEqualSlices(u8, px[4..8], at(page, 2, 1));
    // The border repeats the edge texels.
    try std.testing.expectEqualSlices(u8, px[0..4], at(page, 0, 0));
    try std.testing.expectEqualSlices(u8, px[4..8], at(page, 3, 2));
    // The patch reaches a copy of the atlas, as on the render thread.
    var patches: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer {
        for (patches.items) |p| std.testing.allocator.free(p.bytes);
        patches.deinit(std.testing.allocator);
    }
    try a.takePatches(std.testing.allocator, &patches);
    try std.testing.expectEqual(@as(usize, 1), patches.items.len);
    try std.testing.expect(patches.items[0].rgba);
    var copy = Atlas.init(std.testing.allocator);
    defer copy.deinit();
    for (patches.items) |p| try copy.applyPatch(p);
    try std.testing.expectEqualSlices(u8, px[4..8], at(copy.imagePage(), 2, 1));
    // An image larger than the page has no place.
    try std.testing.expect((try a.image(8, Atlas.page_size, 1, &.{})) == null);
}

test "atlas: the image page grows when one paint fills it two times, and its copy grows with it (#2573)" {
    const gpa = std.testing.allocator;
    var a = Atlas.init(gpa);
    defer a.deinit();
    var copy = Atlas.init(gpa);
    defer copy.deinit();
    var px: [250 * 250 * 4]u8 = undefined;
    // 4 images in a row of the page, and 4 rows in 1024.
    const put = struct {
        fn f(at: *Atlas, buf: *[250 * 250 * 4]u8, key: u64) !?[4]f32 {
            @memset(buf, @intCast(key & 255));
            return at.image(key, 250, 250, buf);
        }
    }.f;
    // Paints that each hold few images: the page starts again and keeps its size.
    for (0..6) |p| {
        a.beginPaint();
        for (0..10) |k| _ = (try put(&a, &px, p * 10 + k)).?;
        try std.testing.expectEqual(@as(u32, 1024), a.images.rowCount());
    }
    // One paint with 40 images: each has its place.
    a.beginPaint();
    var uv: [40][4]f32 = undefined;
    for (&uv, 100..) |*u, k| u.* = (try put(&a, &px, k)).?;
    try std.testing.expectEqual(@as(u32, 4096), a.images.rowCount());
    try std.testing.expect(a.image_restarted);
    a.beginPaint();
    for (&uv, 100..) |*u, k| u.* = (try put(&a, &px, k)).?;
    try std.testing.expect(!a.image_restarted);
    var patches: std.ArrayListUnmanaged(AtlasPatch) = .empty;
    defer {
        for (patches.items) |p| gpa.free(p.bytes);
        patches.deinit(gpa);
    }
    try a.takePatches(gpa, &patches);
    for (patches.items) |p| try copy.applyPatch(p);
    for (&uv, 100..) |u, k| for ([_]*Atlas{ &a, &copy }) |at| {
        const o = (@as(usize, @intFromFloat(u[1])) * Atlas.page_size + @as(usize, @intFromFloat(u[0]))) * 4;
        try std.testing.expectEqual(@as(u8, @intCast(k & 255)), at.imagePage()[o]);
    };
    // The largest page is full: no place, and the page keeps its images.
    a.beginPaint();
    var n: usize = 0;
    while (n < 200) : (n += 1) if (try put(&a, &px, 1000 + n) == null) break;
    try std.testing.expect(n >= 64 and n < 200);
    try std.testing.expectEqual(@as(u32, ImagePage.max_rows), a.images.rowCount());
    try std.testing.expect(a.imageAt(1000 + n - 1) != null);
}

/// Puts a square glyph of `n` texels under key `glyph` of a font that the
/// test does not read.
fn putSquare(a: *Atlas, glyph: u16, n: u32, bytes: []u8) !AtlasGlyph {
    const font: *const Font = @ptrFromInt(0x1000);
    return a.put(.{ .font = font, .glyph = glyph, .sub = 0, .owner = 0 }, .{ .width = n, .height = n, .left = 0, .top = 0, .pixels = bytes[0 .. n * n] });
}

test "atlas: a glyph taller or wider than the page has no place, also after a restart" {
    const gpa = std.testing.allocator;
    var a = Atlas.init(gpa);
    defer a.deinit();
    const side = Atlas.page_size - 1;
    const bytes = try gpa.alloc(u8, side * side);
    defer gpa.free(bytes);
    @memset(bytes, 0xff);
    // Two shelves: the page is in use, and a full page starts again.
    for (0..15) |g| _ = try putSquare(&a, @intCast(g), 100, bytes);
    const font: *const Font = @ptrFromInt(0x1000);
    const restarts = a.restarts;
    for ([_][2]u32{ .{ 8, side }, .{ 8, side + 40 }, .{ side, 8 } }) |d| {
        a.beginPaint();
        const bm: raster.Bitmap = .{ .width = d[0], .height = d[1], .left = 0, .top = 0, .pixels = bytes[0 .. d[0] * d[1]] };
        try std.testing.expectError(error.AtlasFull, a.put(.{ .font = font, .glyph = 99, .sub = 0, .owner = 0 }, bm));
    }
    // The page keeps its glyphs.
    try std.testing.expectEqual(restarts, a.restarts);
    try std.testing.expectEqual(@as(u32, 15), a.map.count());
    // The largest image that fits.
    const n = try putSquare(&a, 100, side - 1, bytes);
    try std.testing.expectEqual(@as(f32, side - 1), n.uv[3]);
}

test "atlas: a restart of the image page lets the glyph page start again in the paint" {
    const gpa = std.testing.allocator;
    var a = Atlas.init(gpa);
    defer a.deinit();
    const bytes = try gpa.alloc(u8, 100 * 100);
    defer gpa.free(bytes);
    @memset(bytes, 0xff);
    // Ten rows of ten glyphs of 100 texels fill the glyph page, all in
    // the frame, so no shelf can go.
    a.beginPaint();
    var g: u16 = 0;
    while (g < 100) : (g += 1) _ = try putSquare(&a, g, 100, bytes);
    try std.testing.expectEqual(@as(u32, 0), a.restarts);
    // Two large images start the image page again, then a new glyph
    // finds the glyph page full.
    const rgba = try gpa.alloc(u8, 1000 * 1000 * 4);
    defer gpa.free(rgba);
    @memset(rgba, 0x80);
    _ = try a.image(1, 1000, 1000, rgba);
    _ = try a.image(2, 1000, 1000, rgba);
    try std.testing.expect(a.restarted);
    // The glyph page starts again: the glyph is in the frame.
    const ag = try putSquare(&a, 100, 100, bytes);
    try std.testing.expectEqual(@as(f32, 100), ag.w);
    try std.testing.expectEqual(@as(u32, 1), a.restarts);
    // The frame paints again; a second fill of the glyph page in the
    // same paint is a frame larger than the page.
    try std.testing.expect(a.paintAgain());
    g = 101;
    var full = false;
    while (g < 300) : (g += 1) {
        _ = putSquare(&a, g, 100, bytes) catch |e| {
            try std.testing.expectEqual(error.AtlasFull, e);
            full = true;
            break;
        };
    }
    try std.testing.expect(full);
    try std.testing.expectEqual(@as(u32, 1), a.restarts);
}

test "atlas: a paint runs at most max_tries times" {
    var a = Atlas.init(std.testing.allocator);
    defer a.deinit();
    a.beginPaint();
    try std.testing.expect(!a.paintAgain());
    var n: u32 = 1;
    while (true) : (n += 1) {
        a.restarted = true;
        if (!a.paintAgain()) break;
    }
    try std.testing.expectEqual(@as(u32, Atlas.max_tries), n);
}

test "atlas: each new glyph and outline counts as one rasterization" {
    const gpa = std.testing.allocator;
    var a = Atlas.init(gpa);
    defer a.deinit();
    const bytes = try gpa.alloc(u8, 10 * 10);
    defer gpa.free(bytes);
    @memset(bytes, 0xff);
    _ = try putSquare(&a, 1, 10, bytes);
    _ = try putSquare(&a, 2, 10, bytes);
    try std.testing.expectEqual(@as(u32, 2), a.rasterized);
    // A square outline at two sizes, then the first size again from the map.
    const pts = [_]f32{ 0, 0, 4, 0, 4, 4, 0, 4 };
    const ends = [_]u16{4};
    _ = try a.getOutline(7, 40, 0, &pts, &ends);
    _ = try a.getOutline(7, 80, 0, &pts, &ends);
    _ = try a.getOutline(7, 40, 0, &pts, &ends);
    try std.testing.expectEqual(@as(u32, 4), a.rasterized);
}

fn squareKey(glyph: u16) Key {
    return .{ .font = @ptrFromInt(0x1000), .glyph = glyph, .sub = 0, .owner = 0 };
}

test "atlas: a full page drops the shelf used longest ago and keeps the glyphs of the paint (ztk#2385)" {
    const gpa = std.testing.allocator;
    var a = Atlas.init(gpa);
    defer a.deinit();
    const bytes = try gpa.alloc(u8, 100 * 100);
    defer gpa.free(bytes);
    @memset(bytes, 0xff);
    // Ten squares of 100 in a shelf, ten shelves in the page. The first
    // paint fills five shelves, the second paint the other five.
    a.beginPaint();
    var g: u16 = 0;
    while (g < 50) : (g += 1) _ = try putSquare(&a, g, 100, bytes);
    a.beginPaint();
    while (g < 100) : (g += 1) _ = try putSquare(&a, g, 100, bytes);
    const y0 = a.map.get(squareKey(0)).?.uv[1];
    // The third paint uses a glyph of the first paint, then needs a new one.
    a.beginPaint();
    _ = a.touch(a.map.get(squareKey(15)).?);
    _ = a.touch(a.map.get(squareKey(60)).?);
    const restarts = a.restarts;
    const n = try putSquare(&a, 100, 100, bytes);
    // The first shelf goes: no paint since the first used it.
    try std.testing.expectEqual(y0, n.uv[1]);
    try std.testing.expectEqual(@as(u32, 1), a.evictions);
    try std.testing.expectEqual(restarts +% 1, a.restarts);
    try std.testing.expect(a.map.get(squareKey(0)) == null);
    try std.testing.expect(a.map.get(squareKey(15)) != null);
    try std.testing.expect(a.map.get(squareKey(60)) != null);
    // The page keeps its other glyphs: no restart.
    try std.testing.expect(a.map.count() == 91);
    // A record that the try reused can hold a dropped glyph: one more try.
    try std.testing.expect(a.paintAgain());
    // In that try each glyph comes from a lookup, so a drop needs no other try.
    _ = a.touch(a.map.get(squareKey(15)).?);
    _ = a.touch(a.map.get(squareKey(60)).?);
    _ = a.touch(a.map.get(squareKey(100)).?);
    g = 101;
    while (g < 120) : (g += 1) _ = try putSquare(&a, g, 100, bytes);
    try std.testing.expect(!a.paintAgain());
    try std.testing.expect(a.evictions >= 2);
    try std.testing.expect(a.map.get(squareKey(15)) != null);
    try std.testing.expect(a.map.get(squareKey(60)) != null);
    try std.testing.expect(a.map.get(squareKey(100)) != null);
    // A dropped shelf is zero where no new glyph went.
    const free_x: usize = @intFromFloat(a.map.get(squareKey(119)).?.uv[0] + 101);
    const row: usize = @intFromFloat(a.map.get(squareKey(119)).?.uv[1]);
    if (free_x < Atlas.page_size) try std.testing.expectEqual(@as(u8, 0), a.pixels[row * Atlas.page_size + free_x]);
}

test "zeroRows zeroes only the rows up to the mark, once" {
    var px: [32]u8 = @splat(0xAA);
    var z: u32 = 0;
    zeroRows(&px, &z, 2, 8);
    try std.testing.expectEqual(@as(u32, 2), z);
    try std.testing.expect(std.mem.allEqual(u8, px[0..16], 0));
    try std.testing.expect(std.mem.allEqual(u8, px[16..], 0xAA));
    px[0] = 7;
    zeroRows(&px, &z, 1, 8);
    try std.testing.expectEqual(@as(u8, 7), px[0]);
    zeroRows(&px, &z, 99, 8);
    try std.testing.expectEqual(@as(u32, 4), z);
    try std.testing.expect(std.mem.allEqual(u8, px[16..], 0));
}

test "atlas: sprite masks belong to one owner and expire with the shelf" {
    const t = std.testing;
    var a = Atlas.init(t.allocator);
    defer a.deinit();
    a.beginPaint();
    var mask = [_]u8{ 0, 1, 2, 255 };
    try t.expect(try a.sprite(5, 3, 2, &mask) == null);
    try t.expect(try a.sprite(5, 0, 2, &mask) == null);
    const before = a.generation;
    const first = (try a.sprite(5, 2, 2, &mask)).?;
    try t.expect(a.generation != before);
    const generation = a.generation;
    try t.expectEqual(first, (try a.sprite(5, 2, 2, &mask)).?);
    try t.expectEqual(generation, a.generation);
    a.owner = 17;
    try t.expect(a.spriteAt(5) == null);
    const second = (try a.sprite(5, 2, 2, &mask)).?;
    try t.expect(second[0] != first[0]);
    const epoch = a.epoch();
    try a.evict(0);
    try t.expect(a.spriteAt(5) == null);
    a.owner = 0;
    try t.expect(a.spriteAt(5) == null);
    try t.expect(a.epoch() != epoch);
    a.empty();
    try t.expectEqual(@as(u32, 0), a.sprite_area);
}

test "atlas: filling the sprite budget leaves room for letters" {
    const t = std.testing;
    var a = Atlas.init(t.allocator);
    defer a.deinit();
    a.beginPaint();
    var mask: [4096]u8 = @splat(255);
    const epoch = a.epoch();
    const budget = Atlas.page_size * Atlas.page_size / 8;
    const n = budget / (65 * 65);
    for (0..n) |i| try t.expect(try a.sprite(i, 64, 64, &mask) != null);
    try t.expect(try a.sprite(n, 64, 64, &mask) == null);
    _ = try putSquare(&a, 1, 64, &mask);
    try t.expectEqual(epoch, a.epoch());
    try t.expect(a.spriteAt(0) != null);
    try t.expect(a.map.contains(squareKey(1)));
}
