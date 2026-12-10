//! The image view of `ztk::android` (ztk#919): an `ImageView` in the
//! column of a screen or of a stack, with the properties of the image
//! view of `ztk::ios` (`platform/ios/views/image.zig`).
//!
//! The property `image` is the word of `platform.NativeImage`: the size,
//! the density, and the RGBA pixels of a Tk photo. The pixels go into an
//! ARGB `Bitmap` with the density 160 times that of the photo, so one
//! logical pixel of the photo is one dp, as one point on iOS. `fit` is
//! the scale type: `fit` (`FIT_CENTER`), `fill` (`CENTER_CROP`), or
//! `stretch` (`FIT_XY`).
//!
//! The height: `height N` keeps the view at N dp. The view keeps the
//! height in pixels as its minimum height, and the column gives it that
//! height at each layout (`Views.layoutChildren`). With `height 0` the
//! view adjusts its bounds to the shape of the photo, so the photo fills
//! the width of the column with no bars.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");
const NativeImage = @import("../../platform.zig").NativeImage;

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

/// A new image view: fit, with the bounds of the photo, and no image.
pub fn make(j: J, ctx: Obj) Obj {
    const o = j.new("android/widget/ImageView", "(Landroid/content/Context;)V", &.{.{ .l = ctx }}) orelse return null;
    setScale(j, o, "FIT_CENTER");
    j.call(o, "setAdjustViewBounds", "(Z)V", &.{.{ .i = 1 }});
    return o;
}

/// Sets `image`, `fit`, or `height`. `density` is the density of the
/// screen, for dp. Null for another property.
pub fn set(j: J, gpa: std.mem.Allocator, o: Obj, density: f32, prop: []const u8, value: []const u8, out: *Out) ?bool {
    if (eql(prop, "image")) {
        if (value.len == 0) {
            // setImageBitmap(null) would leave an empty drawable.
            j.call(o, "setImageDrawable", "(Landroid/graphics/drawable/Drawable;)V", &.{.{ .l = null }});
            return true;
        }
        const im = NativeImage.parse(value) orelse return fail(gpa, out, "bad image: no pixels", .{});
        const bmp = bitmap(j, gpa, im) orelse return fail(gpa, out, "the image cannot be made", .{});
        defer j.drop(bmp);
        j.call(o, "setImageBitmap", "(Landroid/graphics/Bitmap;)V", &.{.{ .l = bmp }});
        return true;
    }
    if (eql(prop, "fit")) {
        const name: [*:0]const u8 = if (eql(value, "fit")) "FIT_CENTER" else if (eql(value, "fill")) "CENTER_CROP" else if (eql(value, "stretch")) "FIT_XY" else return fail(gpa, out, "bad fit \"{s}\": must be fill, fit, or stretch", .{value});
        setScale(j, o, name);
        return true;
    }
    if (eql(prop, "height")) {
        const h = std.fmt.parseInt(i32, std.mem.trim(u8, value, " "), 10) catch -1;
        if (h < 0 or h > 100_000) return fail(gpa, out, "bad height \"{s}\": must be a number of points from 0 to 100000", .{value});
        const px: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(h)) * density));
        j.call(o, "setAdjustViewBounds", "(Z)V", &.{.{ .i = @intFromBool(h == 0) }});
        j.call(o, "setMinimumHeight", "(I)V", &.{.{ .i = px }});
        const lp = j.object(o, "getLayoutParams", "()Landroid/view/ViewGroup$LayoutParams;", &.{});
        if (lp != null) {
            defer j.drop(lp);
            // WRAP_CONTENT -2.
            j.setField(lp, "height", if (h == 0) -2 else px);
            j.call(o, "setLayoutParams", "(Landroid/view/ViewGroup$LayoutParams;)V", &.{.{ .l = lp }});
        }
        return true;
    }
    return null;
}

/// Reads `image`, the size of the image in dp as `W H` (empty with no
/// image), or `size`, the size of the view in dp after the last layout.
/// Null for another property.
pub fn get(j: J, gpa: std.mem.Allocator, o: Obj, density: f32, prop: []const u8, out: *Out) ?bool {
    if (eql(prop, "image")) {
        const d = j.object(o, "getDrawable", "()Landroid/graphics/drawable/Drawable;", &.{});
        if (d == null) return true;
        defer j.drop(d);
        const w = j.int(d, "getIntrinsicWidth", "()I", &.{});
        const h = j.int(d, "getIntrinsicHeight", "()I", &.{});
        out.print(gpa, "{d} {d}", .{ dpOf(w, density), dpOf(h, density) }) catch return false;
        return true;
    }
    if (eql(prop, "size")) {
        const w = j.int(o, "getWidth", "()I", &.{});
        const h = j.int(o, "getHeight", "()I", &.{});
        out.print(gpa, "{d} {d}", .{ dpOf(w, density), dpOf(h, density) }) catch return false;
        return true;
    }
    return null;
}

fn dpOf(px: i32, density: f32) i32 {
    return @intFromFloat(@round(@as(f32, @floatFromInt(px)) / density));
}

/// An ARGB_8888 bitmap of the pixels, at 160 dpi for each unit of the
/// density of the photo. A local reference, or null.
fn bitmap(j: J, gpa: std.mem.Allocator, im: NativeImage) Obj {
    const n = @as(usize, im.width) * im.height;
    if (n > std.math.maxInt(i32)) return null;
    const colors = gpa.alloc(i32, n) catch return null;
    defer gpa.free(colors);
    for (colors, 0..) |*c, i| {
        const p = im.pixels[i * 4 ..][0..4];
        const argb = (@as(u32, p[3]) << 24) | (@as(u32, p[0]) << 16) | (@as(u32, p[1]) << 8) | p[2];
        c.* = @bitCast(argb);
    }
    const arr = j.intArray(colors) orelse return null;
    defer j.drop(arr);
    const config = j.staticField("android/graphics/Bitmap$Config", "ARGB_8888", "Landroid/graphics/Bitmap$Config;") orelse return null;
    defer j.drop(config);
    const bmp = j.staticObject("android/graphics/Bitmap", "createBitmap", "([IIILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;", &.{ .{ .l = arr }, .{ .i = @intCast(im.width) }, .{ .i = @intCast(im.height) }, .{ .l = config } }) orelse return null;
    j.call(bmp, "setDensity", "(I)V", &.{.{ .i = @intCast(160 * im.density) }});
    return bmp;
}

fn setScale(j: J, o: Obj, name: [*:0]const u8) void {
    const t = j.staticField("android/widget/ImageView$ScaleType", name, "Landroid/widget/ImageView$ScaleType;") orelse return;
    defer j.drop(t);
    j.call(o, "setScaleType", "(Landroid/widget/ImageView$ScaleType;)V", &.{.{ .l = t }});
}

fn eql(x: []const u8, y: []const u8) bool {
    return std.mem.eql(u8, x, y);
}

fn fail(gpa: std.mem.Allocator, out: *Out, comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}
