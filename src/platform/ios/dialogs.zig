//! The native dialogs of `tk_messageBox` and `tk_chooseColor` on iOS.
//!
//! A Tk script waits for the answer of each one, so `messageBox` and
//! `colorDialog` show the dialog of UIKit over the top controller of the
//! window and run the run loop of the main thread until the dialog
//! closes, as `vwait` does in the backend. The events of the windows of
//! Tk wait in the queue of the backend meanwhile.
//!
//! - `tk_messageBox` is a `UIAlertController`. As in `NSAlert` on macOS,
//!   `-message` is its title and `-detail` its text. Each button is a
//!   `UIAlertAction` with a block of `sys/block.zig`; Cancel has the
//!   style `cancel`, and the button of `-default` is the preferred
//!   action, in bold. UIKit keeps the controller, and the handlers of its
//!   actions, after the box closes, so the block of each kind of button
//!   is a global variable that lives as long as the program, and it
//!   writes to the `Wait` of the box that shows (`current`).
//! - `tk_chooseColor` is a `UIColorPickerViewController` with no alpha.
//!   Its delegate, an object of the run-time class `ZtkColorDelegate`,
//!   hears `colorPickerViewControllerDidFinish:`, which iOS sends for
//!   the close button and for a swipe down. The picker has no Cancel, so
//!   each close gives the color of the picker.
//!
//! - `tk_getOpenFile` is a `UIDocumentPickerViewController` with the
//!   types of `-filetypes` (`UTType` of each extension) and the copies of
//!   iOS (`asCopy`), so the app reaches each file with no security scope.
//!   Its delegate, of the class `ZtkDocDelegate`, hears the pick or the
//!   cancel. Each file goes into a new folder of `ztk-files` of the app
//!   data with its own name, so two files with one name stay apart. A
//!   save needs a path before the script writes the file, so
//!   `tk_getSaveFile` stays the dialog that ztk draws
//!   (`Platform.file_dialogs`).
//! - `tk_chooseDirectory` is a `UIDocumentPickerViewController` for the
//!   type `public.folder` (ztk#2150). iOS gives no copy of a folder, so
//!   the picker opens the folder in place, and the app gets a
//!   security-scoped URL. With that access open, `copyItemAtURL` copies
//!   the folder, with its files and its subfolders and their names, into
//!   a new folder of `ztk-files`, and the access closes. A folder of the
//!   Files app is out of the root of the file commands, so the script
//!   gets the path of the copy.
//!
//! `ZTK_TEST_MODAL` of the environment closes each dialog after a second
//! with an answer, for the tests and the pictures: a button name such as
//! `yes` for a message box, a color `#RRGGBB` for the color picker, and
//! names of files of the app data, separated by commas, for an open, and
//! the name of a folder of the app data for `tk_chooseDirectory`.
//! `ZTK_TEST_MODAL_WAIT` sets the seconds, such as 4 for a picture.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const block = @import("../../sys/block.zig");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
const alert = @import("views/alert.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const Button = plat.MessageBox.Button;

extern "c" fn CFRunLoopRunInMode(mode: *const anyopaque, seconds: f64, return_after_source: bool) i32;
extern "c" const kCFRunLoopDefaultMode: *const anyopaque;
extern "c" fn CFAbsoluteTimeGetCurrent() f64;

/// The state of one dialog while it shows: the button of a message box,
/// and the URLs of a pick (+1).
const Wait = struct { done: bool = false, button: ?Button = null, urls: ?Id = null };

/// The data of the block of one button.
const Data = extern struct { button: u8 };
const Handler = fn (*anyopaque, ?Id) callconv(.c) void;
const ButtonBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(ButtonBlock), .signature = "v@?@" };

/// The block of each kind of button, made at the first box.
var button_blocks: [@typeInfo(Button).@"enum".field_names.len]ButtonBlock = undefined;
var blocks_made = false;
/// The wait of the message box that shows.
var current: ?*Wait = null;

fn buttonsOf(b: plat.MessageBox.Buttons) []const Button {
    return switch (b) {
        .ok => &.{.ok},
        .okcancel => &.{ .ok, .cancel },
        .yesno => &.{ .yes, .no },
        .yesnocancel => &.{ .yes, .no, .cancel },
        .retrycancel => &.{ .retry, .cancel },
        .abortretryignore => &.{ .abort, .retry, .ignore },
    };
}

/// Runs an alert to its end and gives its button.
pub fn messageBox(window: Id, opts: *const plat.MessageBox) ?Button {
    if (!blocks_made) {
        for (&button_blocks, 0..) |*b, i| b.* = ButtonBlock.make(&onButton, &descriptor, .{ .button = @intCast(i) });
        blocks_made = true;
    }
    const pool = objc.Pool.push();
    defer pool.pop();
    const title = if (opts.message.len > 0) opts.message else opts.title;
    const t = objc.nsString(title);
    defer objc.release(t);
    const m = if (opts.detail.len > 0) objc.nsString(opts.detail) else null;
    defer if (m) |x| objc.release(x);
    // UIAlertControllerStyleAlert.
    const controller = objc.call(fn (Class, Sel, ?Id, ?Id, isize) callconv(.c) Id, objc.class("UIAlertController").?, "alertControllerWithTitle:message:preferredStyle:", .{ t, m, 1 });
    var wait: Wait = .{};
    // A box over a box: the outer one waits again after the inner one.
    const outer = current;
    current = &wait;
    defer current = outer;
    const buttons = buttonsOf(opts.buttons);
    for (buttons) |b| {
        const name = objc.nsString(b.label());
        defer objc.release(name);
        // UIAlertActionStyle: default 0, cancel 1.
        const style: isize = if (b == .cancel) 1 else 0;
        const action = objc.call(fn (Class, Sel, Id, isize, *anyopaque) callconv(.c) Id, objc.class("UIAlertAction").?, "actionWithTitle:style:handler:", .{ name, style, button_blocks[@backingInt(b)].id() });
        objc.call(fn (Id, Sel, Id) callconv(.c) void, controller, "addAction:", .{action});
        if (b == opts.default) objc.call(fn (Id, Sel, Id) callconv(.c) void, controller, "setPreferredAction:", .{action});
    }
    alert.present(window, controller);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, controller);
    if (test_answer) |name| {
        if (!wait.done) {
            alert.dismiss(controller, false);
            for (buttons) |b| if (std.mem.eql(u8, @tagName(b), name)) return b;
            return null;
        }
    }
    return wait.button;
}

fn onButton(blk: *anyopaque, _: ?Id) callconv(.c) void {
    const b: *ButtonBlock = @ptrCast(@alignCast(blk));
    const w = current orelse return;
    w.button = @fromBackingInt(@intCast(b.data.button));
    w.done = true;
}

/// Runs a color picker to its end and gives its color.
pub fn colorDialog(window: Id, opts: *const plat.ColorDialog) ?geom.Color {
    const pool = objc.Pool.push();
    defer pool.pop();
    const cls = objc.class("UIColorPickerViewController") orelse return null;
    const picker = objc.new(cls);
    defer objc.release(picker);
    const c = opts.initial;
    const color = objc.call(fn (Class, Sel, f64, f64, f64, f64) callconv(.c) Id, objc.class("UIColor").?, "colorWithRed:green:blue:alpha:", .{ @as(f64, @floatFromInt(c.r)) / 255, @as(f64, @floatFromInt(c.g)) / 255, @as(f64, @floatFromInt(c.b)) / 255, 1 });
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setSelectedColor:", .{color});
    objc.call(fn (Id, Sel, bool) callconv(.c) void, picker, "setSupportsAlpha:", .{false});
    if (opts.title.len > 0) {
        const t = objc.nsString(opts.title);
        defer objc.release(t);
        objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setTitle:", .{t});
    }
    var wait: Wait = .{};
    const delegate = objc.new(delegateClass());
    defer objc.release(delegate);
    objc.setData(delegate, &wait);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setDelegate:", .{delegate});
    defer objc.call(fn (Id, Sel, ?Id) callconv(.c) void, picker, "setDelegate:", .{null});
    alert.present(window, picker);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, picker);
    if (test_answer) |hex| if (!wait.done) {
        alert.dismiss(picker, false);
        return parseHex(hex);
    };
    alert.dismiss(picker, true);
    const chosen = objc.call(fn (Id, Sel) callconv(.c) Id, picker, "selectedColor", .{});
    var r: f64 = 0;
    var g: f64 = 0;
    var b: f64 = 0;
    var a: f64 = 0;
    if (!objc.call(fn (Id, Sel, *f64, *f64, *f64, *f64) callconv(.c) bool, chosen, "getRed:green:blue:alpha:", .{ &r, &g, &b, &a })) return null;
    return geom.Color.fromUnit(r, g, b);
}

fn parseHex(s: []const u8) ?geom.Color {
    if (s.len != 7 or s[0] != '#') return null;
    const n = std.fmt.parseInt(u24, s[1..], 16) catch return null;
    return .{ .r = @intCast(n >> 16), .g = @intCast((n >> 8) & 0xff), .b = @intCast(n & 0xff) };
}

fn delegateClass() Class {
    if (objc.class("ZtkColorDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkColorDelegate").?;
    _ = b.protocol("UIColorPickerViewControllerDelegate");
    b.method("colorPickerViewControllerDidFinish:", @ptrCast(&onFinish), "v@:@");
    return b.finish();
}

fn onFinish(delegate: Id, _: Sel, _: Id) callconv(.c) void {
    const w: *Wait = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    w.done = true;
}

/// The seconds of `ZTK_TEST_MODAL_WAIT`, 1 by default.
fn testWait() f64 {
    const v = std.c.getenv("ZTK_TEST_MODAL_WAIT") orelse return 1;
    return std.fmt.parseFloat(f64, std.mem.span(v)) catch 1;
}

/// The answer of `ZTK_TEST_MODAL`, or null.
fn testAnswer() ?[]const u8 {
    const v = std.c.getenv("ZTK_TEST_MODAL") orelse return null;
    const s = std.mem.span(v);
    return if (s.len > 0) s else null;
}

/// Runs the run loop until the dialog closes, or for a second in the
/// mode of `ZTK_TEST_MODAL`. A controller that left the window, as after
/// a dismiss of the system, also ends the wait.
fn run(wait: *Wait, test_mode: bool, controller: Id) void {
    const start = CFAbsoluteTimeGetCurrent();
    while (!wait.done) {
        _ = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
        const waited = CFAbsoluteTimeGetCurrent() - start;
        if (test_mode and waited >= testWait()) return;
        // Shown once, the dialog has a presenting controller until it
        // closes.
        if (waited > 1.0 and objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "presentingViewController", .{}) == null) return;
    }
}

/// Runs the document picker of an open to its end. Gives the paths of the
/// host of the copies in `root`, or null for a cancel.
pub fn openFiles(gpa: std.mem.Allocator, window: Id, root: []const u8, opts: *const plat.FileDialog) ?plat.FileDialogResult {
    const pool = objc.Pool.push();
    defer pool.pop();
    const cls = objc.class("UIDocumentPickerViewController") orelse return null;
    const types = contentTypes(opts.filters);
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
    const picker = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, alloc, "initForOpeningContentTypes:asCopy:", .{ types, true });
    defer objc.release(picker);
    objc.call(fn (Id, Sel, bool) callconv(.c) void, picker, "setAllowsMultipleSelection:", .{opts.multiple});
    var wait: Wait = .{};
    const delegate = objc.new(docDelegateClass());
    defer objc.release(delegate);
    objc.setData(delegate, &wait);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setDelegate:", .{delegate});
    defer objc.call(fn (Id, Sel, ?Id) callconv(.c) void, picker, "setDelegate:", .{null});
    alert.present(window, picker);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, picker);
    defer if (wait.urls) |u| objc.release(u);
    const urls = if (test_answer) |names| blk: {
        if (!wait.done) alert.dismiss(picker, false);
        break :blk testURLs(root, names) orelse return null;
    } else wait.urls orelse return null;
    const dir = newFolder(root) orelse return null;
    var out: std.ArrayListUnmanaged([]u8) = .empty;
    errdefer {
        for (out.items) |p| gpa.free(p);
        out.deinit(gpa);
    }
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, urls, "count", .{});
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const url = objc.call(fn (Id, Sel, usize) callconv(.c) Id, urls, "objectAtIndex:", .{i});
        const name = objc.call(fn (Id, Sel) callconv(.c) Id, url, "lastPathComponent", .{});
        const dest = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, dir, "URLByAppendingPathComponent:isDirectory:", .{ name, false });
        if (!objc.call(fn (Id, Sel, Id, Id, ?*anyopaque) callconv(.c) bool, fm, "copyItemAtURL:toURL:error:", .{ url, dest, null })) continue;
        const path = objc.utf8(objc.call(fn (Id, Sel) callconv(.c) Id, dest, "path", .{}));
        const copy = gpa.dupe(u8, path) catch return null;
        out.append(gpa, copy) catch {
            gpa.free(copy);
            return null;
        };
    }
    if (out.items.len == 0) {
        out.deinit(gpa);
        return null;
    }
    return .{ .paths = out.toOwnedSlice(gpa) catch return null };
}

/// Runs the document picker of a folder to its end. Gives the path of the
/// host of the copy of the folder in `root`, or null for a cancel or a
/// failed copy.
pub fn chooseFolder(gpa: std.mem.Allocator, window: Id, root: []const u8, _: *const plat.FileDialog) ?plat.FileDialogResult {
    const pool = objc.Pool.push();
    defer pool.pop();
    const cls = objc.class("UIDocumentPickerViewController") orelse return null;
    const types = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    const folder_id = objc.nsString("public.folder");
    defer objc.release(folder_id);
    const folder_type = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("UTType").?, "typeWithIdentifier:", .{folder_id}) orelse return null;
    objc.call(fn (Id, Sel, Id) callconv(.c) void, types, "addObject:", .{folder_type});
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
    // asCopy false: iOS copies no folder, and opens it in place.
    const picker = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, alloc, "initForOpeningContentTypes:asCopy:", .{ types, false });
    defer objc.release(picker);
    objc.call(fn (Id, Sel, bool) callconv(.c) void, picker, "setAllowsMultipleSelection:", .{false});
    var wait: Wait = .{};
    const delegate = objc.new(docDelegateClass());
    defer objc.release(delegate);
    objc.setData(delegate, &wait);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setDelegate:", .{delegate});
    defer objc.call(fn (Id, Sel, ?Id) callconv(.c) void, picker, "setDelegate:", .{null});
    alert.present(window, picker);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, picker);
    defer if (wait.urls) |u| objc.release(u);
    const urls = if (test_answer) |name| blk: {
        if (!wait.done) alert.dismiss(picker, false);
        break :blk testURLs(root, name) orelse return null;
    } else wait.urls orelse return null;
    if (objc.call(fn (Id, Sel) callconv(.c) usize, urls, "count", .{}) == 0) return null;
    const url = objc.call(fn (Id, Sel, usize) callconv(.c) Id, urls, "objectAtIndex:", .{0});
    const dest = copyFolder(root, url) orelse return null;
    const path = gpa.dupe(u8, objc.utf8(objc.call(fn (Id, Sel) callconv(.c) Id, dest, "path", .{}))) catch return null;
    const list = gpa.alloc([]u8, 1) catch {
        gpa.free(path);
        return null;
    };
    list[0] = path;
    return .{ .paths = list };
}

/// Copies the folder of `url`, with its files and subfolders, into a new
/// folder of `ztk-files` in `root`, with the security-scoped access of
/// the URL open during the copy. Gives the URL of the copy, or null.
fn copyFolder(root: []const u8, url: Id) ?Id {
    const scoped = objc.call(fn (Id, Sel) callconv(.c) bool, url, "startAccessingSecurityScopedResource", .{});
    defer if (scoped) objc.call(fn (Id, Sel) callconv(.c) void, url, "stopAccessingSecurityScopedResource", .{});
    const dir = newFolder(root) orelse return null;
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    const name = objc.call(fn (Id, Sel) callconv(.c) Id, url, "lastPathComponent", .{});
    const dest = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, dir, "URLByAppendingPathComponent:isDirectory:", .{ name, true });
    if (!objc.call(fn (Id, Sel, Id, Id, ?*anyopaque) callconv(.c) bool, fm, "copyItemAtURL:toURL:error:", .{ url, dest, null })) return null;
    return dest;
}

/// The types of the picker: the `UTType` of each extension of the
/// filters, or each item for `*` and for no filter.
fn contentTypes(filters: []const plat.FileDialog.Filter) Id {
    const list = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    const ut = objc.class("UTType").?;
    var any = filters.len == 0;
    for (filters) |f| for (f.patterns) |pat| {
        if (std.mem.eql(u8, pat, "*") or std.mem.eql(u8, pat, "*.*")) {
            any = true;
            continue;
        }
        const ext = if (std.mem.startsWith(u8, pat, "*.")) pat[2..] else pat;
        const e = objc.nsString(ext);
        defer objc.release(e);
        if (objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, ut, "typeWithFilenameExtension:", .{e})) |t|
            objc.call(fn (Id, Sel, Id) callconv(.c) void, list, "addObject:", .{t});
    };
    if (any or objc.call(fn (Id, Sel) callconv(.c) usize, list, "count", .{}) == 0) {
        const item = objc.nsString("public.item");
        defer objc.release(item);
        if (objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, ut, "typeWithIdentifier:", .{item})) |t|
            objc.call(fn (Id, Sel, Id) callconv(.c) void, list, "addObject:", .{t});
    }
    return list;
}

/// A new folder of `ztk-files` in `root`, or of the temporary folder with
/// no root.
fn newFolder(root: []const u8) ?Id {
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    const base = if (root.len > 0) blk: {
        const r = objc.nsString(root);
        defer objc.release(r);
        break :blk objc.call(fn (Class, Sel, Id, bool) callconv(.c) Id, objc.class("NSURL").?, "fileURLWithPath:isDirectory:", .{ r, true });
    } else objc.call(fn (Id, Sel) callconv(.c) Id, fm, "temporaryDirectory", .{});
    const files = objc.nsString("ztk-files");
    defer objc.release(files);
    const uuid = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSUUID").?, "UUID", .{});
    const one = objc.call(fn (Id, Sel) callconv(.c) Id, uuid, "UUIDString", .{});
    const parent = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, base, "URLByAppendingPathComponent:isDirectory:", .{ files, true });
    const dir = objc.call(fn (Id, Sel, Id, bool) callconv(.c) Id, parent, "URLByAppendingPathComponent:isDirectory:", .{ one, true });
    if (!objc.call(fn (Id, Sel, Id, bool, ?Id, ?*anyopaque) callconv(.c) bool, fm, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", .{ dir, true, null, null })) return null;
    return dir;
}

/// The URLs of the files of `ZTK_TEST_MODAL`: names in `root` separated
/// by commas. Null when one is not there.
fn testURLs(root: []const u8, names: []const u8) ?Id {
    const list = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    const fm = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFileManager").?, "defaultManager", .{});
    var names_it = std.mem.splitScalar(u8, names, ',');
    var buf: [1024]u8 = undefined;
    while (names_it.next()) |name| {
        const path = std.fmt.bufPrint(&buf, "{s}/{s}", .{ root, name }) catch return null;
        const s = objc.nsString(path);
        defer objc.release(s);
        if (!objc.call(fn (Id, Sel, Id) callconv(.c) bool, fm, "fileExistsAtPath:", .{s})) return null;
        const url = objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("NSURL").?, "fileURLWithPath:", .{s});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, list, "addObject:", .{url});
    }
    return list;
}

fn docDelegateClass() Class {
    if (objc.class("ZtkDocDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkDocDelegate").?;
    _ = b.protocol("UIDocumentPickerDelegate");
    b.method("documentPicker:didPickDocumentsAtURLs:", @ptrCast(&onPicked), "v@:@@");
    b.method("documentPickerWasCancelled:", @ptrCast(&onCancelled), "v@:@");
    return b.finish();
}

fn onPicked(delegate: Id, _: Sel, _: Id, urls: Id) callconv(.c) void {
    const w: *Wait = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    w.urls = objc.call(fn (Id, Sel) callconv(.c) Id, urls, "retain", .{});
    w.done = true;
}

fn onCancelled(delegate: Id, _: Sel, _: Id) callconv(.c) void {
    const w: *Wait = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    w.done = true;
}
