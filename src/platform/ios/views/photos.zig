//! The photo picker of `ztk::ios`: a `PHPickerViewController` of
//! PhotosUI.
//!
//! The picker runs in another process of iOS and shows the whole photo
//! library, so the app needs no permission to the library: it gets only
//! the photos and the videos that the user picks. `new photos LIMIT
//! FILTER FORMAT` makes the picker; its delegate, an object of the
//! run-time class `ZtkPhotoDelegate`, hears `picker:didFinishPicking:`
//! with a result for each picked item, and with none for Cancel.
//!
//! The data of each item comes from its `NSItemProvider`, on a thread of
//! the system, into a new file of the folder `ztk-photos` of the folder
//! of the app data (`Views.root`, the root folder of the file commands of
//! an app of `ztk bundle`), or of the temporary folder with no such
//! folder:
//!
//! - With the format `png`, a photo loads as a `UIImage`
//!   (`loadObjectOfClass:completionHandler:`), and the handler draws it
//!   into a canvas of 8-bit sRGB and writes it as PNG (`pngOf`), which
//!   `image create photo` reads. A provider with a JPEG gives the JPEG
//!   (`onJpeg`): the picker makes it from a HEIC photo in its own process,
//!   and a decode of the HEIC in the app made ImageIO write
//!   "unrecognised property key" to the output of the app.
//! - Else `loadFileRepresentationForTypeIdentifier:completionHandler:`
//!   gives a file that iOS deletes when the handler ends, so the handler
//!   copies it, with the extension of the file. A photo is JPEG in place
//!   of HEIC (the mode `compatible` of the picker); a video is always its
//!   file.
//!
//! The paths are paths of the host; `scriptpaths.zig` gives the script
//! the paths of its file commands. Each handler writes its path into its
//! own slot, and the last one asks the main thread, through
//! `dispatch_async_f`, to give the script `picked PATH ...`. An item that
//! fails to load gives no path.
//!
//! `pick HANDLE PATH ...` (the method `invoke` and the tests) closes the
//! picker and runs the same steps on providers of the files `PATH`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const block = @import("../../../sys/block.zig");
const msg = @import("msg.zig");
const alert = @import("alert.zig");
const Views = @import("views.zig").Views;

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

extern "c" var _dispatch_main_q: anyopaque;
extern "c" fn dispatch_async_f(queue: *anyopaque, context: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;

/// The longest path of a copied file.
const path_max = 1024;

/// The data of the block of one item.
const Data = extern struct { pick: *Pick, index: usize };
/// The function of the block: the block, the file, and the error.
const Handler = fn (*anyopaque, ?Id, ?Id) callconv(.c) void;
const LoadBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(LoadBlock), .signature = "v@?@@" };

/// The state of one picker.
pub const Pick = struct {
    views: *Views,
    handle: u32,
    /// The path of each item, written by the thread of its handler.
    slots: [][path_max]u8 = &.{},
    lens: []usize = &.{},
    blocks: []*LoadBlock = &.{},
    /// The handlers that have not ended.
    pending: std.atomic.Value(usize) = .init(0),
    /// The picker gave its result.
    done: bool = false,
    /// The script destroyed the picker: no answer.
    closed: bool = false,
    /// Photos as PNG files, else as the files of iOS.
    png: bool = true,

    pub fn deinit(p: *Pick) void {
        p.free();
    }

    fn free(p: *Pick) void {
        const gpa = p.views.gpa;
        for (p.blocks) |b| gpa.destroy(b);
        gpa.free(p.blocks);
        gpa.free(p.slots);
        gpa.free(p.lens);
        p.blocks = &.{};
        p.slots = &.{};
        p.lens = &.{};
    }
};

/// Makes the controller of a picker. `limit` is the most items to pick,
/// 0 for no limit; `filter` is `images`, `videos`, or `any`.
pub fn make(limit: usize, filter: []const u8) ?Id {
    const pickerClass = objc.class("PHPickerViewController") orelse return null;
    const f: ?Id = if (eql(filter, "images"))
        objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("PHPickerFilter").?, "imagesFilter", .{})
    else if (eql(filter, "videos"))
        objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("PHPickerFilter").?, "videosFilter", .{})
    else if (eql(filter, "any")) null else return null;
    const config = objc.new(objc.class("PHPickerConfiguration").?);
    defer objc.release(config);
    send(config, "setSelectionLimit:", .{@as(isize, @intCast(limit))});
    send(config, "setFilter:", .{f});
    // PHPickerConfigurationAssetRepresentationModeCompatible: JPEG and
    // H.264 in place of HEIC and HEVC.
    send(config, "setPreferredAssetRepresentationMode:", .{@as(isize, 2)});
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, pickerClass, "alloc", .{});
    return objc.call(fn (Id, Sel, Id) callconv(.c) Id, alloc, "initWithConfiguration:", .{config});
}

/// Makes the delegate of a picker. The picker keeps no reference to its
/// delegate, so the caller keeps the result.
pub fn attach(controller: Id, p: *Pick) Id {
    const delegate = objc.new(delegateClass());
    objc.setData(delegate, p);
    send(controller, "setDelegate:", .{delegate});
    return delegate;
}

/// Shows the picker over the top controller of the window.
pub fn present(window: Id, controller: Id) void {
    alert.present(window, controller);
}

/// `pick HANDLE PATH ...`: closes the picker and picks the files `paths`,
/// as the user does.
pub fn pick(gpa: std.mem.Allocator, p: *Pick, controller: Id, paths: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    if (p.done) return fail(gpa, out, "the picker has closed", .{});
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    for (paths) |path| {
        const s = objc.nsString(path);
        defer objc.release(s);
        if (!objc.call(fn (Id, Sel, Id) callconv(.c) bool, fm, "fileExistsAtPath:", .{s})) return fail(gpa, out, "no file \"{s}\"", .{path});
    }
    alert.dismiss(controller, false);
    const providers = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    for (paths) |path| {
        const s = objc.nsString(path);
        defer objc.release(s);
        const url = objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("NSURL").?, "fileURLWithPath:", .{s});
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSItemProvider").?, "alloc", .{});
        const provider = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, alloc, "initWithContentsOfURL:", .{url}) orelse
            return fail(gpa, out, "no file \"{s}\"", .{path});
        defer objc.release(provider);
        send(providers, "addObject:", .{provider});
    }
    start(p, providers);
    return true;
}

/// Closes the picker if it shows; the script gets no answer.
pub fn close(p: *Pick, controller: Id) void {
    p.done = true;
    p.closed = true;
    alert.dismiss(controller, true);
}

fn delegateClass() Class {
    if (objc.class("ZtkPhotoDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkPhotoDelegate").?;
    _ = b.protocol("PHPickerViewControllerDelegate");
    b.method("picker:didFinishPicking:", @ptrCast(&onFinish), "v@:@@");
    return b.finish();
}

fn onFinish(delegate: Id, _: Sel, controller: Id, results: Id) callconv(.c) void {
    const p: *Pick = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    alert.dismiss(controller, true);
    if (p.done) return;
    const providers = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, results, "count", .{});
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const r = objc.call(fn (Id, Sel, usize) callconv(.c) Id, results, "objectAtIndex:", .{i});
        send(providers, "addObject:", .{objc.call(fn (Id, Sel) callconv(.c) Id, r, "itemProvider", .{})});
    }
    start(p, providers);
}

/// Loads the file of each provider, then answers the script.
fn start(p: *Pick, providers: Id) void {
    const gpa = p.views.gpa;
    p.done = true;
    p.free();
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, providers, "count", .{});
    if (n == 0) return answer(p);
    p.slots = gpa.alloc([path_max]u8, n) catch return answer(p);
    p.lens = gpa.alloc(usize, n) catch return answer(p);
    @memset(p.lens, 0);
    p.blocks = gpa.alloc(*LoadBlock, n) catch {
        p.blocks = &.{};
        return answer(p);
    };
    var made: usize = 0;
    while (made < n) : (made += 1) {
        const provider = objc.call(fn (Id, Sel, usize) callconv(.c) Id, providers, "objectAtIndex:", .{made});
        const f: *const Handler = if (p.png and hasJpeg(provider)) &onJpeg else if (p.png and isImage(provider)) &onImage else &onLoaded;
        p.blocks[made] = LoadBlock.create(gpa, f, &descriptor, .{ .pick = p, .index = made }) catch break;
    }
    if (made < n) {
        for (p.blocks[0..made]) |b| gpa.destroy(b);
        gpa.free(p.blocks);
        p.blocks = &.{};
        return answer(p);
    }
    p.pending.store(n, .release);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const provider = objc.call(fn (Id, Sel, usize) callconv(.c) Id, providers, "objectAtIndex:", .{i});
        if (p.blocks[i].invoke == &onJpeg) {
            const t = objc.nsString("public.jpeg");
            defer objc.release(t);
            _ = objc.call(fn (Id, Sel, Id, *anyopaque) callconv(.c) ?Id, provider, "loadFileRepresentationForTypeIdentifier:completionHandler:", .{ t, p.blocks[i].id() });
            continue;
        }
        if (p.blocks[i].invoke == &onImage) {
            _ = objc.call(fn (Id, Sel, Class, *anyopaque) callconv(.c) ?Id, provider, "loadObjectOfClass:completionHandler:", .{ objc.class("UIImage").?, p.blocks[i].id() });
            continue;
        }
        const t = objc.nsString(typeOf(provider));
        defer objc.release(t);
        _ = objc.call(fn (Id, Sel, Id, *anyopaque) callconv(.c) ?Id, provider, "loadFileRepresentationForTypeIdentifier:completionHandler:", .{ t, p.blocks[i].id() });
    }
}

/// True for a provider of a picture that loads as a `UIImage`.
/// True for a provider with a JPEG: the picker gives a HEIC photo as JPEG
/// in the mode `compatible`, made in its own process.
fn hasJpeg(provider: Id) bool {
    const s = objc.nsString("public.jpeg");
    defer objc.release(s);
    return objc.call(fn (Id, Sel, Id) callconv(.c) bool, provider, "hasItemConformingToTypeIdentifier:", .{s});
}

/// The handler of the load of a JPEG, on a thread of the system: draws
/// it and writes it as a PNG file, before iOS deletes the JPEG.
fn onJpeg(blk: *anyopaque, url: ?Id, _: ?Id) callconv(.c) void {
    const b: *LoadBlock = @ptrCast(@alignCast(blk));
    const p = b.data.pick;
    const i = b.data.index;
    const pool = objc.Pool.push();
    if (url) |u| {
        const path = objc.call(fn (Id, Sel) callconv(.c) Id, u, "path", .{});
        if (objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("UIImage").?, "imageWithContentsOfFile:", .{path})) |img| {
            if (pngOf(img)) |data| p.lens[i] = write(p.views.root, data, &p.slots[i]);
        }
    }
    pool.pop();
    if (p.pending.fetchSub(1, .acq_rel) == 1) dispatch_async_f(&_dispatch_main_q, p, onAllLoaded);
}

fn isImage(provider: Id) bool {
    const s = objc.nsString("public.image");
    defer objc.release(s);
    if (!objc.call(fn (Id, Sel, Id) callconv(.c) bool, provider, "hasItemConformingToTypeIdentifier:", .{s})) return false;
    return objc.call(fn (Id, Sel, Class) callconv(.c) bool, provider, "canLoadObjectOfClass:", .{objc.class("UIImage").?});
}

const CGSize = extern struct { w: f64, h: f64 };
const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// The data of the block that draws a picture: the image and its size.
const DrawData = extern struct { image: Id, w: f64, h: f64 };
const DrawHandler = fn (*anyopaque, Id) callconv(.c) void;
const DrawBlock = block.Block(DrawData, DrawHandler);
const draw_descriptor: block.Descriptor = .{ .size = @sizeOf(DrawBlock), .signature = "v@?@" };

/// The PNG data of a picture, or null. The picture is drawn into a canvas
/// of 8-bit sRGB at the scale 1, so the PNG has the turn of the photo
/// (`imageOrientation`) and none of the HDR data or the metadata of a
/// photo: `UIImagePNGRepresentation` kept the pixels as stored, with no
/// turn.
fn pngOf(img: Id) ?Id {
    const size = objc.call(fn (Id, Sel) callconv(.c) CGSize, img, "size", .{});
    if (!(size.w > 0 and size.h > 0)) return null;
    const format = objc.new(objc.class("UIGraphicsImageRendererFormat").?);
    defer objc.release(format);
    objc.call(fn (Id, Sel, f64) callconv(.c) void, format, "setScale:", .{1});
    // UIGraphicsImageRendererFormatRangeStandard: 8 bits for each channel.
    objc.call(fn (Id, Sel, isize) callconv(.c) void, format, "setPreferredRange:", .{2});
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIGraphicsImageRenderer").?, "alloc", .{});
    const renderer = objc.call(fn (Id, Sel, CGSize, Id) callconv(.c) Id, alloc, "initWithSize:format:", .{ size, format });
    defer objc.release(renderer);
    // The renderer runs the block before it returns, so the block lives on
    // the stack of this call.
    var blk = DrawBlock.make(&onDraw, &draw_descriptor, .{ .image = img, .w = size.w, .h = size.h });
    return objc.call(fn (Id, Sel, *anyopaque) callconv(.c) ?Id, renderer, "PNGDataWithActions:", .{blk.id()});
}

fn onDraw(blk: *anyopaque, _: Id) callconv(.c) void {
    const b: *DrawBlock = @ptrCast(@alignCast(blk));
    const r: CGRect = .{ .x = 0, .y = 0, .w = b.data.w, .h = b.data.h };
    objc.call(fn (Id, Sel, CGRect) callconv(.c) void, b.data.image, "drawInRect:", .{r});
}

/// The handler of the load of a `UIImage`, on a thread of the system:
/// writes the picture as a PNG file.
fn onImage(blk: *anyopaque, image: ?Id, _: ?Id) callconv(.c) void {
    const b: *LoadBlock = @ptrCast(@alignCast(blk));
    const p = b.data.pick;
    const i = b.data.index;
    const pool = objc.Pool.push();
    if (image) |img| if (pngOf(img)) |data| {
        p.lens[i] = write(p.views.root, data, &p.slots[i]);
    };
    pool.pop();
    if (p.pending.fetchSub(1, .acq_rel) == 1) dispatch_async_f(&_dispatch_main_q, p, onAllLoaded);
}

/// The type to load from a provider: JPEG, else a picture, a movie, or
/// the first type of the provider.
fn typeOf(provider: Id) []const u8 {
    for ([_][]const u8{ "public.jpeg", "public.image", "public.movie" }) |t| {
        const s = objc.nsString(t);
        defer objc.release(s);
        if (objc.call(fn (Id, Sel, Id) callconv(.c) bool, provider, "hasItemConformingToTypeIdentifier:", .{s})) return t;
    }
    const types = objc.call(fn (Id, Sel) callconv(.c) Id, provider, "registeredTypeIdentifiers", .{});
    if (objc.call(fn (Id, Sel) callconv(.c) usize, types, "count", .{}) == 0) return "public.data";
    return objc.utf8(objc.call(fn (Id, Sel, usize) callconv(.c) Id, types, "objectAtIndex:", .{0}));
}

/// The handler of one load, on a thread of the system: copies the file
/// before iOS deletes it.
fn onLoaded(blk: *anyopaque, url: ?Id, _: ?Id) callconv(.c) void {
    const b: *LoadBlock = @ptrCast(@alignCast(blk));
    const p = b.data.pick;
    const i = b.data.index;
    const pool = objc.Pool.push();
    if (url) |u| p.lens[i] = copy(p.views.root, u, &p.slots[i]);
    pool.pop();
    if (p.pending.fetchSub(1, .acq_rel) == 1) dispatch_async_f(&_dispatch_main_q, p, onAllLoaded);
}

/// Copies the file `url` into the folder `ztk-photos` of `root`, or of
/// the temporary folder with no root. Gives the length of its path in
/// `slot`, or 0.
fn copy(root: []const u8, url: Id, slot: *[path_max]u8) usize {
    const ext = objc.call(fn (Id, Sel) callconv(.c) Id, url, "pathExtension", .{});
    const dest = newFile(root, ext) orelse return 0;
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    if (!objc.call(fn (Id, Sel, Id, Id, ?*anyopaque) callconv(.c) bool, fm, "copyItemAtURL:toURL:error:", .{ url, dest, null })) return 0;
    return put(dest, slot);
}

/// Writes the data of a PNG file into the folder `ztk-photos`, as
/// `copy`.
fn write(root: []const u8, data: Id, slot: *[path_max]u8) usize {
    const ext = objc.nsString("png");
    defer objc.release(ext);
    const dest = newFile(root, ext) orelse return 0;
    if (!objc.call(fn (Id, Sel, Id, bool) callconv(.c) bool, data, "writeToURL:atomically:", .{ dest, true })) return 0;
    return put(dest, slot);
}

/// The URL of a new file of the folder `ztk-photos` with the extension
/// `ext`, or null.
fn newFile(root: []const u8, ext: Id) ?Id {
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    const tmp = if (root.len > 0) blk: {
        const r = objc.nsString(root);
        defer objc.release(r);
        break :blk objc.call(fn (Class, Sel, Id, bool) callconv(.c) Id, objc.class("NSURL").?, "fileURLWithPath:isDirectory:", .{ r, true });
    } else objc.call(fn (Id, Sel) callconv(.c) Id, fm, "temporaryDirectory", .{});
    const name = objc.nsString("ztk-photos");
    defer objc.release(name);
    const dir = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, tmp, "URLByAppendingPathComponent:isDirectory:", .{ name, true });
    if (!objc.call(fn (Id, Sel, Id, bool, ?Id, ?*anyopaque) callconv(.c) bool, fm, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", .{ dir, true, null, null })) return null;
    const uuid = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSUUID").?, "UUID", .{});
    const base = objc.call(fn (Id, Sel) callconv(.c) Id, uuid, "UUIDString", .{});
    const dest = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, dir, "URLByAppendingPathComponent:isDirectory:", .{ base, false });
    if (objc.call(fn (Id, Sel) callconv(.c) usize, ext, "length", .{}) == 0) return dest;
    return objc.call(fn (Id, Sel, Id) callconv(.c) Id, dest, "URLByAppendingPathExtension:", .{ext});
}

/// Writes the path of `url` into `slot`. Gives its length, or 0.
fn put(url: Id, slot: *[path_max]u8) usize {
    const path = objc.utf8(objc.call(fn (Id, Sel) callconv(.c) Id, url, "path", .{}));
    if (path.len > slot.len) return 0;
    @memcpy(slot[0..path.len], path);
    return path.len;
}

fn onAllLoaded(ctx: ?*anyopaque) callconv(.c) void {
    answer(@ptrCast(@alignCast(ctx.?)));
}

/// Gives the script `picked PATH ...`, on the main thread.
fn answer(p: *Pick) void {
    if (p.closed) return;
    const gpa = p.views.gpa;
    var words: std.ArrayListUnmanaged([]const u8) = .empty;
    defer words.deinit(gpa);
    words.append(gpa, "picked") catch return;
    for (p.lens, 0..) |len, i| if (len > 0) words.append(gpa, p.slots[i][0..len]) catch return;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(gpa);
    _ = p.views.ask(p.handle, words.items, &out);
}
