//! The photo picker of `ztk::android`: the picker of the system, with the
//! options of `ztk::ios::photos`.
//!
//! The picker of the system gives its result to `onActivityResult` of an
//! activity, and `NativeActivity` keeps that from native code. So
//! `present` starts `org.ztk.Picker` of `classes.dex` (`dexztk.zig`), an
//! activity with a translucent theme: its `onCreate` calls `start`, which
//! starts the picker with the intent of `intent`, and its
//! `onActivityResult` calls `result` with the picked items. The views
//! glue is in `views.zig`.
//!
//! The intent:
//!
//! - Android 13 and later: `MediaStore.ACTION_PICK_IMAGES`, the photo
//!   picker of the system. The app needs no permission, and gets only the
//!   items that the user picks. `EXTRA_PICK_IMAGES_MAX` gives the limit
//!   (more than 1; the most is `MediaStore.getPickImagesMaxLimit`).
//! - Android 10 to 12: `ACTION_GET_CONTENT` of the documents of the type,
//!   with `EXTRA_ALLOW_MULTIPLE` for a limit other than 1; the first
//!   items up to the limit count.
//!
//! Each item becomes a new file `UUID.EXT` of the folder `ztk-photos` of
//! the root folder of the file commands (`files/app`), as on iOS: with
//! the format `png`, a photo is decoded (`BitmapFactory`) and written as
//! PNG, which `image create photo` reads; else the item is copied with
//! the extension of its type. A video is always a copy. An item that
//! fails gives no path.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("jni.zig");

const J = jni.J;
const Obj = jni.Obj;

pub const Filter = enum { images, videos, any };

/// The state of one picker.
pub const Pick = struct {
    handle: u32,
    /// The most items, or 0 for no limit.
    limit: u32,
    filter: Filter,
    /// True for the format `png`, false for `original`.
    png: bool,
    /// The paths of the host of the picked items, owned.
    paths: std.ArrayListUnmanaged([]u8) = .empty,
    /// The script gets no answer after a destroy.
    closed: bool = false,
    /// The answer has gone to the script, or waits in the queue of the
    /// main thread.
    done: bool = false,

    pub fn deinit(p: *Pick, gpa: std.mem.Allocator) void {
        for (p.paths.items) |x| gpa.free(x);
        p.paths.deinit(gpa);
    }

    /// True when the picker takes no more items.
    pub fn full(p: *const Pick) bool {
        return p.limit != 0 and p.paths.items.len >= p.limit;
    }
};

/// The intent of the picker of the system for `p`.
pub fn intent(j: J, p: *const Pick) Obj {
    const sdk = j.staticInt("android/os/Build$VERSION", "SDK_INT") orelse 0;
    const sig = "(Ljava/lang/String;)V";
    const gpa = std.heap.page_allocator;
    if (sdk >= 33) {
        const action = j.string(gpa, "android.provider.action.PICK_IMAGES");
        defer j.drop(action);
        const i = j.new("android/content/Intent", sig, &.{.{ .l = action }});
        if (i == null) return null;
        if (p.filter != .any) {
            const t = j.string(gpa, if (p.filter == .images) "image/*" else "video/*");
            defer j.drop(t);
            _ = j.object(i, "setType", "(Ljava/lang/String;)Landroid/content/Intent;", &.{.{ .l = t }});
        }
        if (p.limit != 1) {
            const most = j.staticCallInt("android/provider/MediaStore", "getPickImagesMaxLimit", "()I", &.{}) orelse 100;
            const max: i32 = if (p.limit == 0) most else @min(@as(i32, @intCast(@min(p.limit, 1 << 20))), most);
            const k = j.string(gpa, "android.provider.extra.PICK_IMAGES_MAX");
            defer j.drop(k);
            _ = j.object(i, "putExtra", "(Ljava/lang/String;I)Landroid/content/Intent;", &.{ .{ .l = k }, .{ .i = max } });
        }
        return i;
    }
    const action = j.string(gpa, "android.intent.action.GET_CONTENT");
    defer j.drop(action);
    const i = j.new("android/content/Intent", sig, &.{.{ .l = action }});
    if (i == null) return null;
    const t = j.string(gpa, switch (p.filter) {
        .images => "image/*",
        .videos => "video/*",
        .any => "*/*",
    });
    defer j.drop(t);
    _ = j.object(i, "setType", "(Ljava/lang/String;)Landroid/content/Intent;", &.{.{ .l = t }});
    const cat = j.string(gpa, "android.intent.category.OPENABLE");
    defer j.drop(cat);
    _ = j.object(i, "addCategory", "(Ljava/lang/String;)Landroid/content/Intent;", &.{.{ .l = cat }});
    if (p.limit != 1) {
        const k = j.string(gpa, "android.intent.extra.ALLOW_MULTIPLE");
        defer j.drop(k);
        _ = j.object(i, "putExtra", "(Ljava/lang/String;Z)Landroid/content/Intent;", &.{ .{ .l = k }, .{ .i = 1 } });
    }
    return i;
}

/// The root folder of the file commands of the app, `files/app`, owned.
pub fn root(j: J, gpa: std.mem.Allocator, activity: Obj) ?[]u8 {
    const dir = j.object(activity, "getFilesDir", "()Ljava/io/File;", &.{});
    defer j.drop(dir);
    const path = j.object(dir, "getPath", "()Ljava/lang/String;", &.{});
    defer j.drop(path);
    if (path == null) return null;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    j.utf8(gpa, path, &out) catch return null;
    out.appendSlice(gpa, "/app") catch {
        out.deinit(gpa);
        return null;
    };
    return out.toOwnedSlice(gpa) catch null;
}

/// The items of the result `data` of the picker: the items of its clip
/// data, or its one URI. Each is a local reference.
pub fn items(j: J, gpa: std.mem.Allocator, data: Obj, out: *std.ArrayListUnmanaged(Obj)) void {
    if (data == null) return;
    const clip = j.object(data, "getClipData", "()Landroid/content/ClipData;", &.{});
    if (clip != null) {
        defer j.drop(clip);
        const n = j.int(clip, "getItemCount", "()I", &.{});
        var k: i32 = 0;
        while (k < n) : (k += 1) {
            const item = j.object(clip, "getItemAt", "(I)Landroid/content/ClipData$Item;", &.{.{ .i = k }});
            defer j.drop(item);
            const uri = j.object(item, "getUri", "()Landroid/net/Uri;", &.{});
            if (uri != null) out.append(gpa, uri) catch j.drop(uri);
        }
        return;
    }
    const uri = j.object(data, "getData", "()Landroid/net/Uri;", &.{});
    if (uri != null) out.append(gpa, uri) catch j.drop(uri);
}

/// Writes the item `uri` into the folder `ztk-photos` of `dir`, and adds
/// its path to `p`.
pub fn takeUri(j: J, gpa: std.mem.Allocator, activity: Obj, dir: []const u8, p: *Pick, uri: Obj) void {
    const resolver = j.object(activity, "getContentResolver", "()Landroid/content/ContentResolver;", &.{});
    defer j.drop(resolver);
    const mime_obj = j.object(resolver, "getType", "(Landroid/net/Uri;)Ljava/lang/String;", &.{.{ .l = uri }});
    defer j.drop(mime_obj);
    var mime: std.ArrayListUnmanaged(u8) = .empty;
    defer mime.deinit(gpa);
    if (mime_obj != null) j.utf8(gpa, mime_obj, &mime) catch return;
    const image = std.mem.startsWith(u8, mime.items, "image/");
    const in = j.object(resolver, "openInputStream", "(Landroid/net/Uri;)Ljava/io/InputStream;", &.{.{ .l = uri }});
    defer j.drop(in);
    if (in == null) return;
    defer j.call(in, "close", "()V", &.{});
    if (p.png and image) {
        const bmp = j.staticObject("android/graphics/BitmapFactory", "decodeStream", "(Ljava/io/InputStream;)Landroid/graphics/Bitmap;", &.{.{ .l = in }});
        defer j.drop(bmp);
        if (bmp != null) writePng(j, gpa, dir, p, bmp);
        return;
    }
    // The extension of the type, such as jpg or mp4.
    var ext: std.ArrayListUnmanaged(u8) = .empty;
    defer ext.deinit(gpa);
    if (mime_obj != null) {
        const map = j.staticObject("android/webkit/MimeTypeMap", "getSingleton", "()Landroid/webkit/MimeTypeMap;", &.{});
        defer j.drop(map);
        const e = j.object(map, "getExtensionFromMimeType", "(Ljava/lang/String;)Ljava/lang/String;", &.{.{ .l = mime_obj }});
        defer j.drop(e);
        if (e != null) j.utf8(gpa, e, &ext) catch return;
    }
    const path = newPath(j, gpa, dir, ext.items) orelse return;
    const target = javaPath(j, gpa, path);
    defer j.drop(target);
    const none = j.emptyArray("java/nio/file/CopyOption");
    defer j.drop(none);
    if (j.staticCallLong("java/nio/file/Files", "copy", "(Ljava/io/InputStream;Ljava/nio/file/Path;[Ljava/nio/file/CopyOption;)J", &.{ .{ .l = in }, .{ .l = target }, .{ .l = none } }) == null) return gpa.free(path);
    keepIfThere(gpa, p, path);
}

/// Writes the file `path` of the host into the folder `ztk-photos`, as a
/// pick of it does (`pick HANDLE PATH ...`), and adds its path to `p`.
pub fn takeFile(j: J, gpa: std.mem.Allocator, dir: []const u8, p: *Pick, path: []const u8) void {
    if (p.png) {
        const s = j.string(gpa, path);
        defer j.drop(s);
        const bmp = j.staticObject("android/graphics/BitmapFactory", "decodeFile", "(Ljava/lang/String;)Landroid/graphics/Bitmap;", &.{.{ .l = s }});
        defer j.drop(bmp);
        if (bmp != null) return writePng(j, gpa, dir, p, bmp);
    }
    const ext = std.fs.path.extension(path);
    const dest = newPath(j, gpa, dir, if (ext.len > 0) ext[1..] else "") orelse return;
    const from = javaPath(j, gpa, path);
    defer j.drop(from);
    const to = javaPath(j, gpa, dest);
    defer j.drop(to);
    const none = j.emptyArray("java/nio/file/CopyOption");
    defer j.drop(none);
    const r = j.staticObject("java/nio/file/Files", "copy", "(Ljava/nio/file/Path;Ljava/nio/file/Path;[Ljava/nio/file/CopyOption;)Ljava/nio/file/Path;", &.{ .{ .l = from }, .{ .l = to }, .{ .l = none } });
    j.drop(r);
    keepIfThere(gpa, p, dest);
}

/// Writes `bmp` as a PNG file of the folder `ztk-photos`.
fn writePng(j: J, gpa: std.mem.Allocator, dir: []const u8, p: *Pick, bmp: Obj) void {
    const path = newPath(j, gpa, dir, "png") orelse return;
    const s = j.string(gpa, path);
    defer j.drop(s);
    const out = j.new("java/io/FileOutputStream", "(Ljava/lang/String;)V", &.{.{ .l = s }});
    defer j.drop(out);
    if (out == null) return gpa.free(path);
    const png = j.staticField("android/graphics/Bitmap$CompressFormat", "PNG", "Landroid/graphics/Bitmap$CompressFormat;");
    defer j.drop(png);
    const ok = j.boolean(bmp, "compress", "(Landroid/graphics/Bitmap$CompressFormat;ILjava/io/OutputStream;)Z", &.{ .{ .l = png }, .{ .i = 100 }, .{ .l = out } });
    j.call(out, "close", "()V", &.{});
    j.call(bmp, "recycle", "()V", &.{});
    if (!ok) return gpa.free(path);
    p.paths.append(gpa, path) catch gpa.free(path);
}

/// Adds `path` to `p` when the file is there, and frees it if not.
fn keepIfThere(gpa: std.mem.Allocator, p: *Pick, path: []u8) void {
    const z = gpa.dupeSentinel(u8, path, 0) catch return gpa.free(path);
    defer gpa.free(z);
    if (std.c.access(z, 0) != 0) return gpa.free(path);
    p.paths.append(gpa, path) catch gpa.free(path);
}

/// A `java.nio.file.Path` of `path`.
fn javaPath(j: J, gpa: std.mem.Allocator, path: []const u8) Obj {
    const s = j.string(gpa, path);
    defer j.drop(s);
    const f = j.new("java/io/File", "(Ljava/lang/String;)V", &.{.{ .l = s }});
    defer j.drop(f);
    return j.object(f, "toPath", "()Ljava/nio/file/Path;", &.{});
}

/// The path of a new file `UUID.EXT` of the folder `ztk-photos` of
/// `dir`, which it makes, owned; or null.
fn newPath(j: J, gpa: std.mem.Allocator, dir: []const u8, ext: []const u8) ?[]u8 {
    const folder = std.fmt.allocPrintSentinel(gpa, "{s}/ztk-photos", .{dir}, 0) catch return null;
    defer gpa.free(folder);
    _ = std.c.mkdir(folder, 0o700);
    const uuid = j.staticObject("java/util/UUID", "randomUUID", "()Ljava/util/UUID;", &.{});
    defer j.drop(uuid);
    const s = j.object(uuid, "toString", "()Ljava/lang/String;", &.{});
    defer j.drop(s);
    var name: std.ArrayListUnmanaged(u8) = .empty;
    defer name.deinit(gpa);
    j.utf8(gpa, s, &name) catch return null;
    if (name.items.len == 0) return null;
    if (ext.len > 0) return std.fmt.allocPrint(gpa, "{s}/{s}.{s}", .{ folder, name.items, ext }) catch null;
    return std.fmt.allocPrint(gpa, "{s}/{s}", .{ folder, name.items }) catch null;
}

test "photos: the limit of a pick" {
    var p: Pick = .{ .handle = 1, .limit = 2, .filter = .images, .png = true };
    defer p.deinit(std.testing.allocator);
    try std.testing.expect(!p.full());
    try p.paths.append(std.testing.allocator, try std.testing.allocator.dupe(u8, "/a.png"));
    try p.paths.append(std.testing.allocator, try std.testing.allocator.dupe(u8, "/b.png"));
    try std.testing.expect(p.full());
    const none: Pick = .{ .handle = 1, .limit = 0, .filter = .any, .png = false };
    try std.testing.expect(!none.full());
}
