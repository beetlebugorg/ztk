//! The picture of the native views of `ztk::android`: the request
//! `snapshot`, which `ztk::snapshot .` sends (src/snapshot.zig), as on
//! iOS (`platform/ios/views/snapshot.zig`).
//!
//! The views of `root` show in a `Dialog` that fills the screen over the
//! Tk surface (`views.zig`), and the renderer of ztk does not have them.
//! When a native screen is the root, the request draws the decor view of
//! the window of the dialog into an ARGB `Bitmap` of its size with
//! `View.draw`, compresses it to PNG (`Bitmap.compress`) into a
//! `ByteArrayOutputStream`, and gives the PNG as base64: the size is the
//! window in device pixels. With the Tk surface as the root, it gives an
//! empty result, and `ztk::snapshot` draws the scene.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");

const J = jni.J;
const Obj = jni.Obj;
const Out = std.ArrayListUnmanaged(u8);

/// Writes the PNG of the window of `dialog` as base64 to `out`. False with
/// a message in `out` when Android gives no picture.
pub fn take(j: J, gpa: std.mem.Allocator, dialog: Obj, out: *Out) error{OutOfMemory}!bool {
    if (!j.pushFrame(8)) return fail(gpa, out, "no memory of JNI for the picture");
    defer j.popFrame();
    const window = j.object(dialog, "getWindow", "()Landroid/view/Window;", &.{});
    const decor = if (window != null) j.object(window, "getDecorView", "()Landroid/view/View;", &.{}) else null;
    if (decor == null) return fail(gpa, out, "the window of the views has no view");
    const w = j.int(decor, "getWidth", "()I", &.{});
    const h = j.int(decor, "getHeight", "()I", &.{});
    if (w <= 0 or h <= 0) return fail(gpa, out, "the window has no size");
    const config = j.staticField("android/graphics/Bitmap$Config", "ARGB_8888", "Landroid/graphics/Bitmap$Config;");
    const bmp = j.staticObject("android/graphics/Bitmap", "createBitmap", "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;", &.{ .{ .i = w }, .{ .i = h }, .{ .l = config } });
    if (bmp == null) return fail(gpa, out, "no bitmap of the window");
    const canvas = j.new("android/graphics/Canvas", "(Landroid/graphics/Bitmap;)V", &.{.{ .l = bmp }});
    if (canvas == null) return fail(gpa, out, "no canvas of the window");
    j.call(decor, "draw", "(Landroid/graphics/Canvas;)V", &.{.{ .l = canvas }});
    const stream = j.new("java/io/ByteArrayOutputStream", "()V", &.{});
    const png = j.staticField("android/graphics/Bitmap$CompressFormat", "PNG", "Landroid/graphics/Bitmap$CompressFormat;");
    if (stream == null or !j.boolean(bmp, "compress", "(Landroid/graphics/Bitmap$CompressFormat;ILjava/io/OutputStream;)Z", &.{ .{ .l = png }, .{ .i = 100 }, .{ .l = stream } }))
        return fail(gpa, out, "the picture of the window did not compress");
    j.call(bmp, "recycle", "()V", &.{});
    const arr = j.object(stream, "toByteArray", "()[B", &.{});
    var raw: Out = .empty;
    defer raw.deinit(gpa);
    try j.bytes(gpa, arr, &raw);
    if (raw.items.len == 0) return fail(gpa, out, "the picture of the window is empty");
    const enc = std.base64.standard.Encoder;
    const start = out.items.len;
    try out.resize(gpa, start + enc.calcSize(raw.items.len));
    _ = enc.encode(out.items[start..], raw.items);
    return true;
}

fn fail(gpa: std.mem.Allocator, out: *Out, text: []const u8) error{OutOfMemory}!bool {
    try out.appendSlice(gpa, text);
    return false;
}
