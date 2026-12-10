//! The image view of `ztk::ios` (ztk#919): a `UIImageView` in the column
//! of a screen or of a stack.
//!
//! The property `image` is the word of `platform.NativeImage`: the size,
//! the density, and the RGBA pixels of a Tk photo. The pixels go into a
//! `CGImage` with straight alpha, and the `UIImage` has the scale of the
//! density, so a photo of density 2 shows at half its pixels in points.
//! `fit` is the content mode: `fit` (aspect fit), `fill` (aspect fill,
//! clipped to the view), or `stretch` (scale to fill).
//!
//! The height: `height` in points keeps the view at that height. With
//! `height 0` (the default) the height follows the width at the shape of
//! the photo, so a photo fills the width of the column with no bars. One
//! constraint of the view has the identifier `ztk.height`, and each
//! change makes it again. The view keeps the height in points in its
//! `tag`. The constraint has the priority 999, so a hidden view in a
//! stack, which gets the height 0, breaks no constraint.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const msg = @import("msg.zig");
const NativeImage = @import("../../platform.zig").NativeImage;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

extern "c" fn CGColorSpaceCreateWithName(name: *const anyopaque) ?*anyopaque;
extern "c" fn CGColorSpaceRelease(space: *anyopaque) void;
extern "c" const kCGColorSpaceSRGB: *const anyopaque;
extern "c" fn CFDataCreate(alloc: ?*anyopaque, bytes: [*]const u8, len: isize) ?*anyopaque;
extern "c" fn CFRelease(obj: *anyopaque) void;
extern "c" fn CGDataProviderCreateWithCFData(data: *anyopaque) ?*anyopaque;
extern "c" fn CGDataProviderRelease(provider: *anyopaque) void;
extern "c" fn CGImageCreate(w: usize, h: usize, bits_per_component: usize, bits_per_pixel: usize, row_bytes: usize, space: *anyopaque, info: u32, provider: *anyopaque, decode: ?[*]const f64, interpolate: bool, intent: i32) ?*anyopaque;
extern "c" fn CGImageRelease(image: *anyopaque) void;

/// `kCGImageAlphaLast`: RGBA with straight alpha, as a Tk photo keeps it.
const image_rgba: u32 = 3;
const height_id = "ztk.height";

const CGSize = extern struct { w: f64, h: f64 };
const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// A new image view: aspect fit, clipped, with no image.
pub fn make() Id {
    const o = objc.new(objc.class("UIImageView").?);
    // UIViewContentModeScaleAspectFit.
    send(o, "setContentMode:", .{@as(isize, 1)});
    send(o, "setClipsToBounds:", .{true});
    return o;
}

/// Sets `image`, `fit`, or `height`. Null for another property.
pub fn set(gpa: std.mem.Allocator, o: Id, prop: []const u8, value: []const u8, out: *std.ArrayListUnmanaged(u8)) ?bool {
    if (eql(prop, "image")) {
        if (value.len == 0) {
            objc.call(fn (Id, Sel, ?Id) callconv(.c) void, o, "setImage:", .{null});
        } else {
            const im = NativeImage.parse(value) orelse return fail(gpa, out, "bad image: no pixels", .{});
            const ui = uiImage(im) orelse return fail(gpa, out, "the image cannot be made", .{});
            objc.call(fn (Id, Sel, Id) callconv(.c) void, o, "setImage:", .{ui});
        }
        setHeight(o);
        return true;
    }
    if (eql(prop, "fit")) {
        // UIViewContentMode: scaleToFill 0, scaleAspectFit 1, scaleAspectFill 2.
        const mode: isize = if (eql(value, "fit")) 1 else if (eql(value, "fill")) 2 else if (eql(value, "stretch")) 0 else return fail(gpa, out, "bad fit \"{s}\": must be fill, fit, or stretch", .{value});
        send(o, "setContentMode:", .{mode});
        return true;
    }
    if (eql(prop, "height")) {
        const h = std.fmt.parseInt(i32, std.mem.trim(u8, value, " "), 10) catch -1;
        if (h < 0 or h > 100_000) return fail(gpa, out, "bad height \"{s}\": must be a number of points from 0 to 100000", .{value});
        send(o, "setTag:", .{@as(isize, h)});
        setHeight(o);
        return true;
    }
    return null;
}

/// Reads `image`, the size of the image in points as `W H` (empty with
/// no image), or `size`, the size of the view in points after the last
/// layout. Null for another property.
pub fn get(gpa: std.mem.Allocator, o: Id, prop: []const u8, out: *std.ArrayListUnmanaged(u8)) ?bool {
    if (eql(prop, "image")) {
        const img = objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "image", .{}) orelse return true;
        const size = objc.callStruct(CGSize, img, "size");
        out.print(gpa, "{d} {d}", .{ size.w, size.h }) catch return false;
        return true;
    }
    if (eql(prop, "size")) {
        const r = objc.callStruct(CGRect, o, "bounds");
        out.print(gpa, "{d} {d}", .{ r.w, r.h }) catch return false;
        return true;
    }
    return null;
}

/// A `UIImage` of the pixels at the scale of the density, autoreleased.
fn uiImage(im: NativeImage) ?Id {
    const data = CFDataCreate(null, im.pixels.ptr, @intCast(im.pixels.len)) orelse return null;
    defer CFRelease(data);
    const provider = CGDataProviderCreateWithCFData(data) orelse return null;
    defer CGDataProviderRelease(provider);
    const space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB) orelse return null;
    defer CGColorSpaceRelease(space);
    const cg = CGImageCreate(im.width, im.height, 8, 32, @as(usize, im.width) * 4, space, image_rgba, provider, null, true, 0) orelse return null;
    defer CGImageRelease(cg);
    // UIImageOrientationUp.
    return objc.call(fn (Class, Sel, *anyopaque, f64, isize) callconv(.c) Id, objc.class("UIImage").?, "imageWithCGImage:scale:orientation:", .{ cg, @as(f64, @floatFromInt(im.density)), @as(isize, 0) });
}

/// Makes the constraint of the height again from the tag and the image.
fn setHeight(o: Id) void {
    const all = objc.call(fn (Id, Sel) callconv(.c) Id, o, "constraints", .{});
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, all, "count", .{});
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const c = objc.call(fn (Id, Sel, usize) callconv(.c) Id, all, "objectAtIndex:", .{i});
        const id = objc.call(fn (Id, Sel) callconv(.c) ?Id, c, "identifier", .{}) orelse continue;
        if (eql(objc.utf8(id), height_id)) send(c, "setActive:", .{false});
    }
    const h = objc.call(fn (Id, Sel) callconv(.c) isize, o, "tag", .{});
    const height_anchor = objc.call(fn (Id, Sel) callconv(.c) Id, o, "heightAnchor", .{});
    const c = if (h > 0)
        objc.call(fn (Id, Sel, f64) callconv(.c) Id, height_anchor, "constraintEqualToConstant:", .{@as(f64, @floatFromInt(h))})
    else blk: {
        const img = objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "image", .{}) orelse return;
        const size = objc.callStruct(CGSize, img, "size");
        if (size.w <= 0 or size.h <= 0) return;
        const width_anchor = objc.call(fn (Id, Sel) callconv(.c) Id, o, "widthAnchor", .{});
        break :blk objc.call(fn (Id, Sel, Id, f64) callconv(.c) Id, height_anchor, "constraintEqualToAnchor:multiplier:", .{ width_anchor, size.h / size.w });
    };
    objc.call(fn (Id, Sel, Id) callconv(.c) void, c, "setIdentifier:", .{objc.tempString(height_id)});
    // UILayoutPriorityRequired - 1.
    objc.call(fn (Id, Sel, f32) callconv(.c) void, c, "setPriority:", .{999});
    send(c, "setActive:", .{true});
}
