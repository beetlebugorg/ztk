//! The entry of the WebAssembly build: ztk in a browser. The page
//! (`web/ztk.js`) owns the canvas, the input, and the GPU. This file
//! keeps an interpreter, an App, and a headless backend whose clock and
//! input come from the page through the exported functions. The page
//! calls `ztk_frame` from `requestAnimationFrame`. When the App makes no
//! new frame, `ztk_frame` moves the animations and the drags of the last
//! frame for the new time, as the render thread of the native build
//! does. A frame leaves its
//! scene and the atlas page in the memory of the module, and the page
//! draws the quads with WebGL 2 and the same formulas as the CPU
//! renderer. The build has no thread, no file, and no clock of its own:
//! the page gives the time and the zone for `clock` (ztk#1057).
//!
//! A posted menu and its cascades are popup windows of the headless
//! backend. Each popup draws with the CPU renderer into an image with
//! premultiplied alpha. The page shows each image in a canvas of a layer
//! above the page, at the place of the popup, and gives the input of that
//! canvas to the popup (`ztk_popup_*`). The screen of the popups is the
//! viewport of the page (`ztk_screen`), so a menu can extend past the
//! canvas of the window.
//!
//! A `vwait` or a `tkwait` in a script cannot block the page. The page
//! calls `ztk_frame_async` and `ztk_eval_async` through the
//! JavaScript Promise Integration (`WebAssembly.promising`), and the
//! import `ztk_wait` is a `WebAssembly.Suspending` function. In such a
//! call, each step of a wait (`waitStep`) runs one frame as `ztk_frame`
//! does, and then `ztk_wait` gives the scene to the page and suspends
//! the stack of the module until the next animation frame of the page.
//! The other exports run in the time of a suspension as a script runs
//! in the event loop of a wait. They cannot suspend: `can_suspend` is
//! false while the stack is suspended. A wait there, or in a browser with no JSPI,
//! goes on as on the headless backend, and ends with an error when no
//! timer can end it.
//!
//! A toplevel other than ".", such as a dialog, and the list of a
//! combobox and a tooltip (`popover.zig`), are layers of the page too: a
//! toplevel draws with the CPU renderer, and the page shows its image in
//! a canvas of its own above the page (`ztk_layer_*`). So a dialog that
//! is larger than the frame of the app shows in full.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// libghostty-vt logs, and WebAssembly has no stderr.
pub const std_options: std.Options = .{ .logFn = @import("ztcl").vt.noLog };
const ztcl = @import("ztcl");
const web_extensions = @import("web_extensions");
const ztk = @import("ztk.zig");
const Headless = @import("platform/headless.zig").Headless;
const scene = @import("scene.zig");

const gpa = std.heap.wasm_allocator;

var it: ztcl.Interp = undefined;
var head: *Headless = undefined;
var app: *ztk.App = undefined;
var ready = false;

/// Gives the page the count of quads of a new scene (-1: no new scene),
/// waits for the next animation frame, and gives its time in ms.
extern "env" fn ztk_wait(quads: i32) f64;

/// The decode of an image by the browser (ztk#851): the page decodes the
/// bytes, keeps the RGBA pixels, and writes the width and the height to
/// `size`. It gives 0, 1 for bytes that it cannot decode, 2 for more than
/// `max` pixels, or 3 with no JSPI. A `WebAssembly.Suspending` function.
extern "env" fn ztk_image_decode(ptr: [*]const u8, len: usize, max: f64, size: *[2]u32) i32;
/// Copies the pixels of the last decode to `out` (null: no copy), and
/// lets them go.
extern "env" fn ztk_image_pixels(out: ?[*]u8) void;

/// `imagefile.host_decode` of the web build. The module waits for the
/// browser, so `image create photo` gives its image at once, as in the
/// native build. In an export that cannot suspend, there is no decoder.
fn browserDecode(a: std.mem.Allocator, bytes: []const u8, max: u64) error{ OutOfMemory, BadImage, TooLarge, Unsupported }!@import("render/renderer.zig").Image {
    // An image of the bundle that the page decoded before the start.
    if (preparedImage(bytes)) |img| {
        if (@as(u64, img.width) * img.height > max) return error.TooLarge;
        return .{ .width = img.width, .height = img.height, .pixels = try a.dupe(u8, img.pixels) };
    }
    if (!can_suspend) return error.Unsupported;
    var size: [2]u32 = .{ 0, 0 };
    // The exports that the page calls in the time of the suspension cannot suspend.
    can_suspend = false;
    const r = ztk_image_decode(bytes.ptr, bytes.len, @floatFromInt(max), &size);
    can_suspend = true;
    switch (r) {
        0 => {},
        2 => return error.TooLarge,
        3 => return error.Unsupported,
        else => return error.BadImage,
    }
    const n = @as(usize, size[0]) * size[1] * 4;
    const pixels = a.alloc(u8, n) catch |e| {
        ztk_image_pixels(null);
        return e;
    };
    ztk_image_pixels(pixels.ptr);
    return .{ .width = size[0], .height = size[1], .pixels = pixels };
}

/// True in an export that the page calls through `WebAssembly.promising`.
var can_suspend = false;

/// Sets `can_suspend` for one export, and puts the old value back at its end.
const Suspend = struct {
    old: bool,
    fn set(on: bool) Suspend {
        const s: Suspend = .{ .old = can_suspend };
        can_suspend = on;
        return s;
    }
    fn end(s: Suspend) void {
        can_suspend = s.old;
    }
};

/// A step of a `vwait` or a `tkwait` (`App.wait_step`): one frame, and
/// then the module waits for the next frame of the page.
fn waitStep(_: *ztk.App) ztcl.Error!bool {
    if (!can_suspend) return false;
    const n = step();
    // The exports that the page calls in the time of the suspension cannot suspend.
    can_suspend = false;
    const t = ztk_wait(n);
    can_suspend = true;
    head.now_us = @intFromFloat(t * 1000);
    return true;
}

/// Calls the JavaScript function `id` of the page with the records of its
/// arguments (`jscall.zig`). The page gives the result or the message of
/// an error with `ztk_js_reply` before the end. Gives 0, or 1 for an error.
extern "env" fn ztk_js_call(id: u32, ptr: [*]const u8, len: usize) i32;
/// Tells the page to drop the JavaScript function `id`.
extern "env" fn ztk_js_drop(id: u32) void;

const jscall = @import("jscall.zig");
/// The commands of the JavaScript functions (`app.call` of `web/ztk.js`).
var js: jscall = undefined;

/// `ztk_js_call` for `jscall.zig`. No export that the function calls can
/// suspend, because the frames of the page are on the stack.
fn jsCall(id: u32, args: []const u8) i32 {
    const s = Suspend.set(false);
    defer s.end();
    return ztk_js_call(id, args.ptr, args.len);
}

fn jsDrop(id: u32) void {
    ztk_js_drop(id);
}

/// The text of the last result or error, for the page.
var result_buf: std.ArrayListUnmanaged(u8) = .empty;

fn write(_: ?*anyopaque, text: []const u8) void {
    @import("sys/host.zig").writeStderr(text);
}

/// Memory for the page: the page writes a script or a text into it.
export fn ztk_alloc(len: usize) ?[*]u8 {
    const m = gpa.alloc(u8, len) catch return null;
    return m.ptr;
}

export fn ztk_free(ptr: [*]u8, len: usize) void {
    gpa.free(ptr[0..len]);
}

/// The bytes of the built-in fonts, which the page gives with
/// `ztk_font_set`: 0 the variable font of Inter, 1 the variable font
/// of JetBrains Mono. The module has no font of its own (ztk#845).
var font_bytes: [@import("text/font.zig").Fonts.builtin_count]?[]const u8 = @splat(null);

/// Waits for the page to give the font `slot` with `ztk_font_set`. A
/// `WebAssembly.Suspending` function: the page fetches the file and
/// then resumes the module.
extern "env" fn ztk_font_wait(slot: u32) void;

/// Gives the module the bytes of the built-in font `slot`, in a block of
/// `ztk_alloc` that the module keeps. Returns false for a bad slot, or
/// for a slot that has its bytes.
export fn ztk_font_set(slot: u32, ptr: [*]const u8, len: usize) bool {
    if (slot >= font_bytes.len or font_bytes[slot] != null) return false;
    font_bytes[slot] = ptr[0..len];
    return true;
}

/// The loader of the built-in fonts of the App. A font that the page
/// gave is read at once. Else, in a call that can suspend, the module
/// waits for the page to fetch it. A page with no JSPI gives the three
/// fonts before `ztk_init`, so the error is only for a page that broke
/// that rule: the text that needs the face fails, and no text is drawn
/// with another face in its place.
fn fontLoader(slot: u8) error{FontNotLoaded}![]const u8 {
    if (font_bytes[slot]) |b| return b;
    if (!can_suspend) return error.FontNotLoaded;
    can_suspend = false;
    ztk_font_wait(slot);
    can_suspend = true;
    return font_bytes[slot] orelse error.FontNotLoaded;
}

/// Waits for the page to load the part `id` (src/parts.zig), and gives
/// false when its file did not come. The stubs of tools/wasm-split.zig
/// call it too. A `WebAssembly.Suspending` function.
extern "env" fn ztk_part_wait(id: u32) bool;

var parts_loaded: u32 = 0;

/// The page tells that it loaded the part `id`.
export fn ztk_part_set(id: u32) void {
    parts_loaded |= @as(u32, 1) << @intCast(id);
}

fn partLoader(part: @import("parts.zig").Part) error{PartNotLoaded}!void {
    if (parts_loaded >> @intCast(@backingInt(part)) & 1 != 0) return;
    if (!can_suspend) return error.PartNotLoaded;
    can_suspend = false;
    const ok = ztk_part_wait(@backingInt(part));
    can_suspend = true;
    if (!ok) return error.PartNotLoaded;
}

/// The guard of the entry `vt.install` (tools/wasm-parts.txt): it loads
/// the part, or gives an error of Tcl to `package require ztcl::vt` in a
/// call that cannot wait.
fn guardInstall(in: *ztcl.Interp) ztcl.Error!void {
    partLoader(.terminal) catch return @import("parts.zig").fail(in, .terminal);
}

/// Keeps the guard in the module with its own type: only the stub of
/// tools/wasm-split.zig calls it.
export var ztk_part_guard: *const anyopaque = @ptrCast(&guardInstall);

/// True when the page can show a badge (`navigator.setAppBadge`): then
/// `ztk::has taskbar` gives 1, and the page shows the count of
/// `ztk::taskbar badge` (`ztk_badge`). A browser has no progress and
/// no attention on a button, so these change nothing.
var badge_on = false;

/// The page tells whether it can show a badge, before `ztk_init`.
export fn ztk_taskbar(on: bool) void {
    badge_on = on;
    if (ready) head.taskbar_ready = on;
}

/// The count of the badge of `ztk::taskbar badge`, 0 for no badge. The
/// page reads it after each frame.
export fn ztk_badge() u32 {
    if (!ready) return 0;
    return head.taskbar.badge;
}

// ---- the clock of the page (ztk#1057) ----

/// The time of the page at `performance.now() == 0`, in ms since 1970,
/// from `ztk_time_origin`. Null: the page gave none, and `clock` stays
/// off, as in the ztcl library.
var time_origin_ms: ?f64 = null;
/// The IANA name of the time zone of the page, such as `Europe/Berlin`.
var zone_name: ?[]u8 = null;

/// The page gives `performance.timeOrigin` before `ztk_init`. Then the
/// interpreter has `clock`, with the time of the page.
export fn ztk_time_origin(ms: f64) void {
    time_origin_ms = ms;
}

/// The page gives the name of its time zone
/// (`Intl.DateTimeFormat().resolvedOptions().timeZone`) before
/// `ztk_init`, in memory of `ztk_alloc` that it frees after the call.
export fn ztk_zone(ptr: [*]const u8, len: usize) void {
    if (zone_name) |z| gpa.free(z);
    zone_name = gpa.dupe(u8, ptr[0..len]) catch null;
}

/// The first language of the page (`navigator.languages[0]`, as
/// `en-US`) in the form of the environment, for msgcat (ztk#1068).
var locale_buf: [96]u8 = undefined;
var locale_name: ?[]const u8 = null;

/// The page gives its first language before `ztk_init`, in memory of
/// `ztk_alloc` that it frees after the call.
export fn ztk_locale(ptr: [*]const u8, len: usize) void {
    locale_name = ztk.locale.fromWindowsName(&locale_buf, ptr[0..len]);
}

fn clockNow(_: ?*anyopaque) i64 {
    const host = @import("sys/host.zig");
    return @as(i64, @intFromFloat(time_origin_ms.? * 1000)) + host.nowUs();
}

/// The TZif data of a zone from the IANA data of the build.
fn clockZone(_: ?*anyopaque, name: []const u8, a: std.mem.Allocator) ?[]const u8 {
    return ztcl.tzdata.lookup(a, ztcl.tzdata.data, name) catch null;
}

/// The zone of the page, or null for UTC.
fn clockLocal(ctx: ?*anyopaque, a: std.mem.Allocator) ?[]const u8 {
    return clockZone(ctx, zone_name orelse return null, a);
}

/// The stack that nested scripts can use before they get the error "too many
/// nested evaluations". The engine of the browser has a second stack, of about
/// 1 MB in V8, which the module cannot measure: past its end the module stops
/// and stays dead. Of the recursions in tests/web-recursion.mjs a button that
/// presses itself needs the most of it. V8 on ARM takes more for the same frames
/// than on x86-64: with 1 MiB here the button took more than 1000 KB, and V8 has
/// 984. tests/web.sh gives 940, so that a rest stays on each machine.
const native_stack = 896 << 10;

/// What one script of the page takes of `native_stack` when it starts while
/// another one runs: the frames of JavaScript between the two are only in the
/// stack of the browser. 398 such levels ended the module.
const native_entry = 8 << 10;

/// The scripts of the page that run now, each one inside the one before.
var entries: usize = 0;

fn nativeRoom() void {
    it.max_native = native_stack -| native_entry * (entries -| 1);
}

/// Makes the App with a window of `w` by `h` logical pixels at a scale.
/// The page gives the regular font first (`ztk_font_set`).
/// `touch`: the page has a touch screen or a coarse pointer, for `tk
/// touchscreen`. A page of an older ztk.js gives no value, and the value is false.
export fn ztk_init(w: i32, h: i32, scale: f32, dark: bool, reduce_motion: bool, touch: bool) bool {
    it.init(gpa) catch return false;
    nativeRoom();
    // Tcl and Tk 9.1, as in the ztk program and the wasm builds of ztcl.
    it.setTclVersion(ztcl.interp.TclVersion.host_default) catch return false;
    it.output = .{ .ctx = null, .write = write };
    if (time_origin_ms != null) {
        it.hosts.clock = .{ .now = clockNow, .zone = clockZone, .local = clockLocal };
        it.allow(@backingInt(ztcl.interp.Capability.clock)) catch return false;
    } else {
        // An Interp of ztcl starts with `clock` on. With no clock of the
        // host, its `clock` and `time` give only an error, and its `time`
        // takes the place of `cmdTime`.
        it.deny(@backingInt(ztcl.interp.Capability.clock)) catch return false;
    }
    head = Headless.init(gpa) catch return false;
    @import("imagefile.zig").host_decode = browserDecode;
    head.skip_draw = true;
    // A page has no window buttons: the bar of `ztk::titlebar` starts at
    // the left edge of the canvas.
    head.tb_left = 0;
    // A browser gives the momentum of a touchpad fling in its wheel events.
    head.system_momentum = true;
    head.draw_popups = true;
    // The list of a combobox and a tooltip go in popups, as the menus do.
    head.popovers = true;
    head.touch_screen = touch;
    // The page gives the first finger as the pointer and button 1 only.
    head.finger_events = false;
    head.taskbar_ready = badge_on;
    if (share_on) head.share_host = webShare;
    head.zoom_host = webZoom;
    // tk_getOpenFile and tk_getSaveFile are the box that ztk draws, on
    // the files in memory; tk_chooseDirectory is the picker of the browser.
    var pl = head.platform();
    pl.file_dialogs = .{ .open = false, .save = false };
    app = ztk.App.init(gpa, &it, .{ .platform = pl, .dark = dark, .err_output = .{ .ctx = null, .write = write }, .font_loader = fontLoader, .part_loader = partLoader, .font_last_resort = @import("platform/webtext.zig").backend(), .host_mac = host_mac }) catch return false;
    js.init(gpa, app, .{ .call = jsCall, .drop = jsDrop });
    app.reduce_motion = reduce_motion;
    app.virtual_file = virtualFile;
    app.style_root = gpa.dupe(u8, "web") catch null;
    // The cursors that a reader of a web page expects (ztk#825).
    app.setWebCursors(true) catch {};
    app.wait_step = waitStep;
    mountFiles() catch return false;
    // Each toplevel other than "." draws with the CPU for its layer.
    head.layer_main = app.window;
    // A dialog is a toplevel on a layer of the page, with no title bar: the title goes in the dialog.
    _ = it.eval("set ::ztk::priv::dialog_titles 1") catch return false;
    // msgcat, with the clock of the page, starts in its language.
    if (locale_name) |l| ztk.locale.apply(&it, l);
    // The library has no clock in a browser; `time` measures with the
    // clock of the page, so a page can time its own code.
    if (it.findCommand("time") == null) it.register("time", cmdTime) catch return false;
    // The native commands of a package that builds this module with
    // ztk's `webWasm` (docs/web.md). The build with no package has the
    // empty module src/web_ext_none.zig.
    web_extensions.register(&it) catch return false;
    const win = app.window orelse return false;
    page_w = @floatFromInt(w);
    page_h = @floatFromInt(h);
    page_scale = scale;
    win.scale = scale;
    head.resize(win, .{ .w = w, .h = h });
    ready = true;
    return true;
}

/// Runs a script. Returns 0 for ok and 1 for an error. `ztk_result` has the text.
export fn ztk_eval(ptr: [*]const u8, len: usize) i32 {
    const s = Suspend.set(false);
    defer s.end();
    return evalText(ptr[0..len], false);
}

/// `ztk_eval` or `ztk_eval_main` (main true) for `WebAssembly.promising`:
/// a wait of the script suspends the module.
export fn ztk_eval_async(ptr: [*]const u8, len: usize, main: bool) i32 {
    const s = Suspend.set(true);
    defer s.end();
    if (ready) loadMissingFonts();
    return evalText(ptr[0..len], main);
}

/// Runs the main script of the page as `ztk_eval` does. The debug state
/// keeps the place of its text, so a command in a proc of the script
/// gets its line in the script (`fileline` of `ztk::debug why`).
export fn ztk_eval_main(ptr: [*]const u8, len: usize) i32 {
    const s = Suspend.set(false);
    defer s.end();
    return evalText(ptr[0..len], true);
}

fn evalText(text: []const u8, main: bool) i32 {
    if (!ready) return 1;
    // A counter, as the scripts that wait can end in each order.
    entries += 1;
    nativeRoom();
    defer {
        entries -= 1;
        nativeRoom();
    }
    result_buf.clearRetainingCapacity();
    defer collectAfterEval();
    if (runText(text, main)) |v| {
        result_buf.appendSlice(gpa, it.str(v) catch "") catch {};
        return 0;
    } else |_| {
        result_buf.appendSlice(gpa, it.str(it.result) catch "") catch {};
        return 1;
    }
}

/// Runs the command that the items `ptr[0..len]` give (`jscall.zig`), with
/// no script text. Gives 0 with the result, 1 for an error, or 2 for a
/// command that can wait: it did not run, and the page calls
/// `ztk_call_async`. The result of an error has three records: the
/// message, the `-errorcode`, and the `-errorinfo`.
export fn ztk_call(ptr: [*]const u8, len: usize) i32 {
    if (jscall.canWait(ptr[0..len])) return 2;
    const s = Suspend.set(false);
    defer s.end();
    return callItems(ptr[0..len]);
}

/// `ztk_call` of each command for `WebAssembly.promising`: a wait of the
/// command suspends the module.
export fn ztk_call_async(ptr: [*]const u8, len: usize) i32 {
    const s = Suspend.set(true);
    defer s.end();
    if (ready) loadMissingFonts();
    return callItems(ptr[0..len]);
}

/// Keeps the item that a JavaScript function of the page gives. Gives
/// false when the memory ends.
export fn ztk_js_reply(ptr: [*]const u8, len: usize) bool {
    return js.setReply(ptr[0..len]);
}

/// True when the function `id` of the page has a command.
export fn ztk_js_has(id: u32) bool {
    return ready and js.has(id);
}

fn callItems(items: []const u8) i32 {
    if (!ready) return 1;
    defer collectAfterEval();
    if (js.run(items)) |v| {
        const text = it.str(v) catch "";
        result_buf.clearRetainingCapacity();
        result_buf.appendSlice(gpa, text) catch {};
        return 0;
    } else |e| {
        const tcl = e == error.TclError;
        result_buf.clearRetainingCapacity();
        jscall.putRecord(gpa, &result_buf, if (tcl) it.str(it.result) catch "" else "out of memory") catch {};
        jscall.putRecord(gpa, &result_buf, if (tcl) it.str(it.err.code) catch "NONE" else "NONE") catch {};
        jscall.putRecord(gpa, &result_buf, if (tcl) it.str(it.last_info) catch "" else "") catch {};
        return 1;
    }
}

/// The count of bytes of the heap after the last collection of
/// `collectAfterEval`.
var gc_base: usize = 0;

/// Collects the heap after a script of the host when it grew by 4 MiB
/// since the last collection here. A collection inside the eval
/// cannot free the text of an earlier eval (ztk#2379), so each eval of a
/// big script kept about its size; between two evals no frame of the
/// interpreter is live.
fn collectAfterEval() void {
    const used = it.heap.bytes;
    if (used < gc_base +| (4 << 20)) return;
    it.collect();
    gc_base = it.heap.bytes;
}

fn runText(text: []const u8, main: bool) ztcl.Error!ztcl.Value {
    if (!main) return it.eval(text);
    const src = try it.alloc().dupe(u8, text);
    app.dbg.noteText(gpa, src, 1, it.script_name);
    return it.evalTop(try it.compile(src));
}

export fn ztk_result_ptr() [*]const u8 {
    return result_buf.items.ptr;
}

export fn ztk_result_len() usize {
    return result_buf.items.len;
}

/// Sets the clock and runs the waiting events, timers, and one frame. Returns
/// the count of quads of the scene, or -1 when nothing new was drawn.
export fn ztk_frame(time_ms: f64) i32 {
    const s = Suspend.set(false);
    defer s.end();
    return frameAt(time_ms);
}

/// `ztk_frame` for `WebAssembly.promising`: a wait in a script of the
/// frame suspends the module.
export fn ztk_frame_async(time_ms: f64) i32 {
    const s = Suspend.set(true);
    defer s.end();
    return frameAt(time_ms);
}

/// A call that cannot suspend (a resize, a synchronous eval) measured
/// text with a font that had not come. Before the next frame or script
/// that can suspend, the fonts come, and the module measures and lays out
/// again, so no frame draws a text with no font.
fn loadMissingFonts() void {
    if (!can_suspend or !app.fonts.anyMissing()) return;
    if (!app.fonts.loadMissing()) return;
    app.styles.generation +%= 1;
    // Each widget measures its text again: the measure of a widget is its
    // own, so a flag on the root does not reach it.
    var ws = app.widgets.valueIterator();
    while (ws.next()) |w| w.*.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

fn frameAt(time_ms: f64) i32 {
    if (!ready) return -1;
    loadMissingFonts();
    setClock(time_ms);
    return step();
}

/// Moves the clock of the module to `time_ms`, never back: the time of a
/// display frame can be a little before a time that the page set.
fn setClock(time_ms: f64) void {
    head.now_us = @max(head.now_us, @as(i64, @intFromFloat(time_ms * 1000)));
}

/// Sets the clock with no frame. The page calls it before each input
/// while its frame loop rests, so the time of an event or of a new
/// animation is the time of now and not the time of the last frame.
export fn ztk_clock(time_ms: f64) void {
    if (ready) setClock(time_ms);
}

/// Runs the waiting events, the timers, and one frame at the time of the
/// clock. Returns the count of quads of the scene, or -1 when no new scene was drawn.
// The count of frames that step last gave to the page. A frame that a
// script makes with `update` in ztk_eval is one the page has not drawn,
// so the next step gives it.
var reported: u64 = 0;

fn step() i32 {
    const before = reported;
    _ = app.doOneEvent(false) catch {};
    app.flush() catch {};
    @import("widgets/menupop.zig").advance(app);
    @import("popover.zig").advance(app);
    placeTops();
    for (app.tops.items) |t| if (app.topOf(t)) |d| {
        if (d.render.mode == .inline_draw and d.render.held_running) _ = d.render.advance(head.now_us);
    };
    if (app.frames == before) {
        // No new frame: the animations and the drags of the last frame move for the new time.
        if (!app.render.advance(head.now_us)) return -1;
    }
    reported = app.frames;
    return @intCast(webScene().quads.items.len);
}

/// The last scene with the nodes applied (web/webgpu.js has no node
/// table).
var web_flat: scene.Scene.Flat = .{};
var web_bands: std.ArrayListUnmanaged(scene.Quad) = .empty;

/// The quads as the page reads them: a gradient of many stops is cut to
/// its bands (render/gradband.zig).
fn webScene() scene.Scene {
    var s = flatScene();
    const quads = @import("render/gradband.zig").flat(gpa, s.quads.items, &web_bands) catch return s;
    s.quads = .fromOwnedSlice(@constCast(quads));
    return s;
}

fn flatScene() scene.Scene {
    return app.lastScene().flattened(app.gpa, &web_flat) catch app.lastScene().*;
}

/// The time until the module needs the next `ztk_frame`, in ms: 0 for
/// the next display frame (a requested frame, an animation, also one
/// that waits for its start, or an idle callback), the time to the next timer,
/// or -1 when only an event of the page can bring work. The page rests
/// its loop until then (web/ztk.js); each call of the page that gives
/// the module input wakes it.
export fn ztk_next_ms() f64 {
    if (!ready) return -1;
    if (app.frame_requested or app.render.held_running) return 0;
    // A font that a call wanted and that did not come: the next frame reads it.
    if (app.fonts.anyMissing()) return 0;
    // An animation of a widget, a keyframe, an option, or a canvas item,
    // also one that waits for its start time, moves with the frames.
    if (app.anims.items.len > 0 or app.key_anims.items.len > 0 or app.anim_more) return 0;
    if (app.opt_anims.list.items.len > 0 or app.opt_anims.items.items.len > 0) return 0;
    for (app.tops.items) |t| if (app.topOf(t)) |d| {
        if (d.frame_requested or d.render.held_running) return 0;
    };
    if (@import("popover.zig").running(app)) return 0;
    const ps = &app.menu_pops;
    for (ps.live[0..ps.n]) |p| if (p.render.held_running) return 0;
    for (ps.ghosts[0..ps.ng]) |p| if (p.render.held_running) return 0;
    const us = app.loop.nextTimeoutUs() orelse return -1;
    return @as(f64, @floatFromInt(us)) / 1000;
}

// The damage of the frame for the WebGL 2 renderer (ztk#689): the boxes
// of the canvas where the scene differs from the one of the last call,
// with renderer.History as the native renderers have it. The canvas keeps
// its pixels (preserveDrawingBuffer), so the page draws only in them.
const renderer_mod = @import("render/renderer.zig");
var web_history: renderer_mod.History = .{};
var web_damage: [renderer_mod.Damage.capacity][4]i32 = undefined;

/// The boxes of the damage since the last call, as x0, y0, x1, y1 in
/// pixels at ztk_damage_rects: their count, 0 when nothing changed, or -1
/// when the page must draw all (the first frame, a new size, a new clear
/// color, a new atlas version VERSION, or damage over half the canvas).
/// The call records the scene as drawn.
export fn ztk_damage(version: u32) i32 {
    if (!ready) return -1;
    const flat = flatScene();
    var d: renderer_mod.Damage = .{};
    const key = renderer_mod.History.atlasKey(version, 0);
    const whole = web_history.damage(&flat, key, &d) or renderer_mod.History.mostly(&d, flat.width, flat.height);
    web_history.remember(gpa, &flat, key) catch {
        web_history.forget();
        return -1;
    };
    if (whole) return -1;
    for (d.items(), 0..) |r, i| web_damage[i] = r;
    return @intCast(d.items().len);
}

export fn ztk_damage_rects() [*]const i32 {
    return @ptrCast(&web_damage);
}

/// The page drew a frame by other means (a snapshot, a new renderer): the
/// next ztk_damage gives -1.
export fn ztk_damage_forget() void {
    web_history.forget();
}

export fn ztk_quads() [*]const scene.Quad {
    return webScene().quads.items.ptr;
}

// The meshes of the drawing API for the GPU of the page
// (render/meshgpu.zig): `ztk_mesh_runs` makes the vertices of the last
// scene and gives the count of its mesh quads. Run i is the u32 triple
// quad, first vertex, count of vertices at `ztk_mesh_run_ptr() + 3 * i`.
var mesh_verts: std.ArrayList(@import("render/meshgpu.zig").Vert) = .empty;
var mesh_runs: std.ArrayList([3]u32) = .empty;

export fn ztk_mesh_runs() u32 {
    const meshgpu = @import("render/meshgpu.zig");
    mesh_verts.clearRetainingCapacity();
    mesh_runs.clearRetainingCapacity();
    // The quads of `ztk_quads`: the index of a run is one of theirs, and a
    // mesh with a paint reads its quad there.
    const flat = webScene();
    const sc = &flat;
    for (sc.quads.items, 0..) |*q, i| {
        if (q.kind != @backingInt(scene.Kind.mesh)) continue;
        const first = mesh_verts.items.len;
        meshgpu.append(gpa, sc, q, @intCast(i), &mesh_verts) catch break;
        mesh_runs.append(gpa, .{ @intCast(i), @intCast(first), @intCast(mesh_verts.items.len - first) }) catch break;
    }
    return @intCast(mesh_runs.items.len);
}

export fn ztk_mesh_run_ptr() [*]const u32 {
    return @ptrCast(mesh_runs.items.ptr);
}

export fn ztk_mesh_verts() [*]const u8 {
    return @ptrCast(mesh_verts.items.ptr);
}

export fn ztk_mesh_vert_count() u32 {
    return @intCast(mesh_verts.items.len);
}

export fn ztk_scene_width() u32 {
    return app.lastScene().width;
}

export fn ztk_scene_height() u32 {
    return app.lastScene().height;
}

export fn ztk_clear_color() [*]const f32 {
    return &app.lastScene().clear;
}

export fn ztk_atlas() ?[*]const u8 {
    const page = head.atlasPage(app.window.?) orelse return null;
    return page.ptr;
}

/// The RGBA image page of the atlas, `ztk_image_rows` rows of 1024 texels
/// of 4 bytes, or null before the first image. It changes with
/// `ztk_atlas_version`.
export fn ztk_images() ?[*]const u8 {
    const page = head.imagePage(app.window.?) orelse return null;
    if (page.len == 0) return null;
    return page.ptr;
}

/// The rows of the image page: 1024, and more when a paint needs them.
export fn ztk_image_rows() u32 {
    const page = head.imagePage(app.window.?) orelse return 0;
    return @intCast(page.len / (1024 * 4));
}

// ---- The size, the scale, and the zoom of the window ----
//
// The page gives the size and the scale of the window of "." at a zoom
// of 1 (`ztk_init`, `ztk_resize`, `ztk_scale`), as the screen of a phone
// gives its pixels and its density. A script zooms its window with `wm
// attributes -zoom`, as `ztk::game view` does to fit a game. At the zoom
// z the window has the size of the page divided by z and the scale of
// the page times z, as on a phone. So the content shows z times larger,
// and the canvas of the page keeps its size and one pixel for each pixel
// of the screen (`pagePixels`).

/// The size that the page gave for the window of ".": its size at a zoom
/// of 1. It has a fraction after a script gave the window a size at
/// another zoom (`webZoom`).
var page_w: f32 = 1;
var page_h: f32 = 1;

/// The scale that the page gave: the scale of the window at a zoom of 1.
var page_scale: f32 = 1;

/// The size of the window at the zoom of the script, for `page_w` by
/// `page_h` at a zoom of 1. It rounds to the nearest pixel, as the size
/// of a window on Android does.
fn zoomedSize() ztk.geom.Size {
    const z: f64 = head.zoom;
    return .{ .w = @max(1, ztk.num.pxRound(page_w / z)), .h = @max(1, ztk.num.pxRound(page_h / z)) };
}

/// The pixels that the page has for the window: its size at a zoom of 1
/// times the scale of the page. The size of a zoom rounds, so the window
/// at a zoom can be a part of a logical pixel larger or smaller than
/// the page gave. A frame has these pixels at each zoom
/// (`Window.pixels`), so the canvas keeps its size on the page.
fn pagePixels() ztk.platform.Window.Pixels {
    return .{ .size = zoomedSize(), .px = .{
        @intCast(@max(1, ztk.num.pxRound(@as(f64, page_w) * page_scale))),
        @intCast(@max(1, ztk.num.pxRound(@as(f64, page_h) * page_scale))),
    } };
}

/// Gives the window of "." the size and the scale of the page at the
/// zoom of the script.
fn sizeWindow(win: *ztk.platform.Window) void {
    const scale = page_scale * head.zoom;
    win.scale = scale;
    win.pixels = pagePixels();
    head.resize(win, zoomedSize());
    head.setScale(win, scale);
    placeTops();
}

/// `setZoom` of the backend for a page (`Headless.zoom_host`).
fn webZoom(w: *ztk.platform.Window, factor: f32) void {
    const win = app.window orelse return;
    // A toplevel on a layer has the scale of the window of "." (`placeTops`).
    if (w != win) return;
    // The window has another size than the page gave: it comes from the
    // script (`wm geometry`, or the size that the toplevel asks for), at
    // the old zoom. The window keeps that size on the page.
    if (!std.meta.eql(win.size, zoomedSize())) {
        page_w = @as(f32, @floatFromInt(win.size.w)) * head.zoom;
        page_h = @as(f32, @floatFromInt(win.size.h)) * head.zoom;
    }
    head.zoom = factor;
    sizeWindow(win);
}

/// The zoom of the window of "." (`wm attributes . -zoom`). The scene of
/// a frame is at the scale of the page times this zoom: the page needs
/// it for the place of a pointer in the window (`web/ztk.js`).
export fn ztk_zoom() f32 {
    return head.zoom;
}

/// A new size and a new scale of the page for the window, at a zoom of 1.
export fn ztk_resize(w: i32, h: i32, scale: f32) void {
    const win = app.window orelse return;
    page_w = @floatFromInt(w);
    page_h = @floatFromInt(h);
    page_scale = scale;
    sizeWindow(win);
}

/// The height of the part of the window that the keyboard of a phone
/// covers, in logical pixels, or 0: the `keyboard` of `tk insets`, with
/// an `<<Insets>>` event when it changes (ztk#2589). The page takes it
/// from its visual viewport (`web/ztk.js`).
export fn ztk_keyboard_inset(height: i32) void {
    const win = app.window orelse return;
    head.insets(win, .{}, @max(height, 0));
}

/// A new scale of the page (devicePixelRatio) for the window, with its
/// size kept.
export fn ztk_scale(scale: f32) void {
    const win = app.window orelse return;
    page_scale = scale;
    win.pixels = pagePixels();
    head.setScale(win, scale * head.zoom);
    placeTops();
}

export fn ztk_pointer(x: f32, y: f32) void {
    head.pointerMove(app.window.?, x, y);
}

export fn ztk_button(button: u8, pressed: bool) void {
    head.pointerButton(app.window.?, button, pressed);
}

/// A wheel or touchpad scroll, in wheel steps (1 is one step down or right).
export fn ztk_wheel(dx: f32, dy: f32) void {
    head.pointerScroll(app.window.?, dx, dy);
}

/// A scroll in CSS pixels (a wheel event with deltaMode 0), with down and
/// right positive: the pixels of ztk, as a trackpad gives them (#830).
export fn ztk_pan(dx: f32, dy: f32) void {
    head.pointerPan(app.window.?, dx, dy);
}

/// A step of a pinch of a trackpad (ztk#2422): phase 0 its start, 1 a
/// step, 2 its end; `scale` the zoom since its start, at the pointer.
export fn ztk_pinch(phase: u32, scale: f32) void {
    const ph: @import("base/event.zig").TouchPhase = switch (phase) {
        0 => .began,
        1 => .moved,
        else => .ended,
    };
    head.pinch(app.window.?, ph, scale, head.px, head.py);
}

export fn ztk_leave() void {
    head.pointerLeave(app.window.?);
}

/// A key by its X11 key symbol name, for example "Return".
export fn ztk_key(ptr: [*]const u8, len: usize, pressed: bool) bool {
    head.key(app.window.?, ptr[0..len], pressed) catch return false;
    return true;
}

/// Text from the hidden input element: typed characters and the end of a composition.
export fn ztk_text(ptr: [*]const u8, len: usize) void {
    head.typeText(app.window.?, ptr[0..len]) catch {};
}

/// The composition text of an input method of the browser
/// (`compositionupdate`), with the caret at byte `caret`: the text widget
/// with the focus shows it at the insert cursor. Empty text ends it.
export fn ztk_preedit(ptr: [*]const u8, len: usize, caret: u32) void {
    head.imePreedit(app.window.?, ptr[0..len], caret) catch {};
}

/// The text that an input method commits (`compositionend`).
export fn ztk_commit(ptr: [*]const u8, len: usize) void {
    head.imeCommit(app.window.?, ptr[0..len]) catch {};
}

/// The box of the insert cursor of the text widget with the focus in the
/// window of the page, in logical pixels: x, y, and height in `out`.
/// False when no text widget of that window has the focus or the cursor
/// is out of view.
export fn ztk_caret(out: *[3]f32) bool {
    if (!head.ime_on or head.caret.h <= 0) return false;
    if (app.text_input.caret_win != @as(*const anyopaque, app.window.?)) return false;
    out.* = .{ @floatFromInt(head.caret.x), @floatFromInt(head.caret.y), @floatFromInt(head.caret.h) };
    return true;
}

/// The modifiers of a key or a pointer event. In a browser on a Mac,
/// Command is Mod1 and Option is Mod2, as in Tk on macOS, so `<Command-z>`
/// and Primary see the key of the Mac. Elsewhere Alt is Mod1 and the logo
/// key is Mod4. A page of an older ztk.js gives no META.
export fn ztk_mods(shift: bool, ctrl: bool, alt: bool, meta: bool) void {
    if (host_mac) {
        head.setMods(.{ .shift = shift, .control = ctrl, .mod1 = meta, .mod2 = alt });
    } else {
        head.setMods(.{ .shift = shift, .control = ctrl, .mod1 = alt, .mod4 = meta });
    }
}

/// True when the page said that the browser runs on macOS or iOS.
var host_mac = false;

/// Tells ztk that the browser runs on macOS or iOS. A page calls it
/// before `ztk_init`, so the text widgets get the keys of the Mac; a call
/// after it changes the shortcuts only.
export fn ztk_host_mac(on: bool) void {
    host_mac = on;
    if (ready) app.host_mac = on;
}

export fn ztk_dark(dark: bool) void {
    // A scheme that the script set stays (`ztk::style scheme`).
    if (app.scheme_set) return;
    app.env.dark = dark;
    app.styles.generation +%= 1;
    if (app.root) |r| r.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

export fn ztk_reduce_motion(on: bool) void {
    app.reduce_motion = on;
}

/// Turns the CPU renderer on or off. With it on, each frame also draws
/// the scene to an RGBA image, for a page that has no GPU renderer.
/// The page is shown or hidden: the lifecycle of an app in the
/// foreground or the background, which pauses the loop of `ztk::game`.
export fn ztk_visible(on: bool) void {
    if (!ready) return;
    head.lifecycle(if (on) .foreground else .background);
}

export fn ztk_cpu(on: bool) void {
    head.skip_draw = !on;
}

/// The RGBA image of the last frame of the CPU renderer, with the size of
/// the scene, or null when the CPU renderer is off.
export fn ztk_image() ?[*]const u8 {
    const img = head.image(app.window orelse return null) orelse return null;
    return img.pixels.ptr;
}

/// The pointer shape that the App set last, as the index of
/// `platform.Cursor`. The page sets the CSS cursor of the canvas from it
/// after each frame, so the cursor is the cursor of the browser (ztk#825).
export fn ztk_cursor() u32 {
    return @backingInt(head.cursor orelse .default);
}

/// The count of frames that the App drew.
export fn ztk_frames() u64 {
    return app.frames;
}

/// The count of the glyphs that frames left out because the glyph page
/// was full (ztk#779). The tests of the site check that it stays 0.
export fn ztk_glyphs_dropped() u32 {
    return app.atlas.dropped;
}

export fn ztk_atlas_version() u32 {
    return head.patches_applied;
}

var a11y_buf: std.ArrayListUnmanaged(u8) = .empty;

const a11y_json = @import("a11y_json.zig");
const appendJson = a11y_json.string;

/// The accessible nodes of the windows and of the posted menus as JSON
/// (`a11y_json.write`).
export fn ztk_a11y() usize {
    a11y_buf.clearRetainingCapacity();
    a11y_json.write(app, gpa, &a11y_buf) catch return 0;
    return a11y_buf.items.len;
}

/// A press that waits for the next frame: a command that the page runs in
/// this call could not wait for a dialog.
const Press = struct { path: []u8, key: ?[]u8 };
var presses: std.ArrayListUnmanaged(Press) = .empty;

fn runPresses(_: ?*anyopaque) void {
    while (presses.items.len > 0) {
        const p = presses.orderedRemove(0);
        defer gpa.free(p.path);
        defer if (p.key) |k| gpa.free(k);
        _ = a11y_json.press(app, p.path, p.key);
    }
}

/// Does the main action of a widget at the next frame, or of its item KEY
/// when KEY_LEN is not negative: a click of a screen reader on an element
/// of the page.
export fn ztk_a11y_press(ptr: [*]const u8, len: usize, key_ptr: [*]const u8, key_len: i32) void {
    const path = gpa.dupe(u8, ptr[0..len]) catch return;
    const key: ?[]u8 = if (key_len < 0) null else gpa.dupe(u8, key_ptr[0..@intCast(key_len)]) catch return gpa.free(path);
    presses.append(gpa, .{ .path = path, .key = key }) catch {
        gpa.free(path);
        if (key) |k| gpa.free(k);
        return;
    };
    _ = app.loop.addNative(0, runPresses, null) catch {};
}

/// Replaces characters of the text of a widget, which are OLD: a change
/// that the browser made in a text field of the page.
export fn ztk_a11y_replace(ptr: [*]const u8, len: usize, first: u32, last: u32, old_ptr: [*]const u8, old_len: usize, text_ptr: [*]const u8, text_len: usize) bool {
    return a11y_json.replace(app, ptr[0..len], first, last, old_ptr[0..old_len], text_ptr[0..text_len]);
}

/// Gives a widget the focus: a screen reader gave it to its element.
export fn ztk_a11y_focus(ptr: [*]const u8, len: usize) bool {
    return a11y_json.focusOn(app, ptr[0..len]);
}

/// True when Tab, or Shift-Tab with BACK, goes out of the app: the page
/// then moves its focus (`focus.leaves`).
export fn ztk_tab_leaves(back: bool) bool {
    return @import("focus.zig").leaves(app, back);
}

/// Tab of the page came into the app, from its end with BACK.
export fn ztk_tab_enter(back: bool) void {
    @import("focus.zig").enter(app, back);
}

export fn ztk_a11y_ptr() [*]const u8 {
    return a11y_buf.items.ptr;
}

var said_buf: std.ArrayListUnmanaged(u8) = .empty;
var said_seen: u64 = 0;

/// The texts said to the screen readers since the last call, from
/// `ztk::announce` and the live regions (ztk#2466), as JSON: a list of
/// [politeness, text]. The page puts each one in its live region.
export fn ztk_announced() usize {
    said_buf.clearRetainingCapacity();
    said_buf.append(gpa, '[') catch return 0;
    const log = &app.a11y_log;
    for (log.since(said_seen), 0..) |e, i| {
        if (i > 0) said_buf.append(gpa, ',') catch return 0;
        said_buf.print(gpa, "[\"{s}\",", .{@tagName(e.politeness)}) catch return 0;
        appendJson(gpa, &said_buf, e.text) catch return 0;
        said_buf.append(gpa, ']') catch return 0;
    }
    said_seen = log.count;
    said_buf.append(gpa, ']') catch return 0;
    return said_buf.items.len;
}

export fn ztk_announced_ptr() [*]const u8 {
    return said_buf.items.ptr;
}

/// The files that the page gave, by name: the style sheets of the examples.
var files: std.StringHashMapUnmanaged([]u8) = .empty;

fn virtualFile(name: []const u8) ?[]const u8 {
    if (files.get(name)) |f| return f;
    // A style sheet of the app of a bundle, such as app.css.
    if (bundle_mounted) return webapp.read(&it, name) catch null;
    return null;
}

/// Gives the module a file, for example "gallery.css", that `ztk::style load` reads.
export fn ztk_add_file(name_ptr: [*]const u8, name_len: usize, ptr: [*]const u8, len: usize) bool {
    const name = gpa.dupe(u8, name_ptr[0..name_len]) catch return false;
    const text = gpa.dupe(u8, ptr[0..len]) catch return false;
    files.put(gpa, name, text) catch return false;
    return true;
}

// ---- Drops from the page ----
//
// The page turns the HTML drag events of the canvas into the phases of a
// drop (`ztk_drag`, `ztk_drop`). A browser gives a dropped file as a name
// and its bytes. `ztk_drop_file` keeps the bytes of each file, and
// `ztk_drop` mounts them with `dnd.mountFiles` at `//zipfs:/drop/N`, so
// `%D` has the paths of the mount and `ztk::dnd read` gives the bytes.

const dnd = @import("dnd.zig");

/// The files of the drop that comes, owned by gpa.
var drop_files: std.ArrayListUnmanaged(ztcl.zipwrite.Entry) = .empty;
var drop_bytes: usize = 0;
/// The paths and the text of the last drop. They live until the next drop,
/// after the poll that reads them.
var drop_paths: []u8 = &.{};
var drop_text: []u8 = &.{};
const max_drop_text = 1 << 20;

/// The kinds of data that the window accepts: 1 for files, 2 for text.
export fn ztk_drop_types() u32 {
    const t = head.drop_types;
    return @as(u32, @intFromBool(t.files)) | @as(u32, @intFromBool(t.text)) << 1;
}

/// A drag over the canvas: phase 0 is enter, 1 is a motion, 2 is leave.
export fn ztk_drag(phase: u8, x: f32, y: f32) void {
    const win = app.window orelse return;
    const p: @import("base/event.zig").DropPhase = switch (phase) {
        0 => .enter,
        1 => .over,
        else => .leave,
    };
    head.dragAt(win, p, x, y, "", "");
}

/// Keeps one dropped file for `ztk_drop`. Gives false past the limits of
/// `dnd.zig`, and the file is then not part of the drop.
export fn ztk_drop_file(name_ptr: [*]const u8, name_len: usize, ptr: [*]const u8, len: usize) bool {
    if (drop_files.items.len >= dnd.max_drop_files or len > dnd.max_file_bytes or drop_bytes + len > dnd.max_drop_bytes) return false;
    const name = gpa.dupe(u8, name_ptr[0..name_len]) catch return false;
    const data = gpa.dupe(u8, ptr[0..len]) catch {
        gpa.free(name);
        return false;
    };
    drop_files.append(gpa, .{ .name = name, .data = data }) catch {
        gpa.free(name);
        gpa.free(data);
        return false;
    };
    drop_bytes += len;
    return true;
}

/// Drops the files of `ztk_drop_file`, or else the text, at (x, y) of the
/// canvas. Gives false when the drop has no data that the module keeps.
export fn ztk_drop(x: f32, y: f32, text_ptr: [*]const u8, text_len: usize) bool {
    const win = app.window orelse return false;
    defer {
        for (drop_files.items) |f| {
            gpa.free(f.name);
            gpa.free(f.data);
        }
        drop_files.clearRetainingCapacity();
        drop_bytes = 0;
    }
    gpa.free(drop_paths);
    drop_paths = &.{};
    gpa.free(drop_text);
    drop_text = &.{};
    if (drop_files.items.len > 0) {
        drop_paths = dnd.mountFiles(app, drop_files.items) catch return false;
    }
    if (text_len > 0 and text_len <= max_drop_text) drop_text = gpa.dupe(u8, text_ptr[0..text_len]) catch &.{};
    if (drop_paths.len == 0 and drop_text.len == 0) {
        head.dragAt(win, .leave, 0, 0, "", "");
        return false;
    }
    head.dragAt(win, .drop, x, y, drop_paths, drop_text);
    return true;
}

// ---- Popups ----

/// The popup window `i`, in the order of their creation, or null.
fn popupWin(i: u32) ?*ztk.platform.Window {
    var n: u32 = 0;
    for (head.windows.items) |r| if (r.popup != null) {
        if (n == i) return r.win;
        n += 1;
    };
    return null;
}

/// The viewport of the page in the logical pixels of the window of ".", from its top-left corner.
export fn ztk_screen(x: i32, y: i32, w: i32, h: i32) void {
    head.screen = .{ .x = x, .y = y, .w = w, .h = h };
}

/// The count of popup windows.
export fn ztk_popups() u32 {
    var n: u32 = 0;
    for (head.windows.items) |r| n += @intFromBool(r.popup != null);
    return n;
}

/// Counts the draws of each window, so the page knows when a popup has a new image.
export fn ztk_draws() u32 {
    return head.frames_drawn;
}

var popup_rect: [7]i32 = undefined;

/// The place and the logical size of popup `i` in the window of ".", the
/// size of its image in device pixels, and 1 when it takes the pointer:
/// x, y, w, h, image w, image h, grab. A popup of a toplevel on a layer
/// has the place of that toplevel added.
export fn ztk_popup_rect(i: u32) ?[*]const i32 {
    const win = popupWin(i) orelse return null;
    var o = head.absPos(win);
    var root = win;
    var grab = true;
    if (head.popupOf(win)) |p| grab = p.grab;
    while (head.popupOf(root)) |p| root = p.parent;
    o.x += root.pos.x;
    o.y += root.pos.y;
    const img = head.image(win);
    popup_rect = .{ o.x, o.y, win.size.w, win.size.h, if (img) |m| @intCast(m.width) else 0, if (img) |m| @intCast(m.height) else 0, @intFromBool(grab) };
    return &popup_rect;
}

/// The RGBA image of popup `i` with premultiplied alpha, or null.
export fn ztk_popup_image(i: u32) ?[*]const u8 {
    const img = head.image(popupWin(i) orelse return null) orelse return null;
    return img.pixels.ptr;
}

export fn ztk_popup_pointer(i: u32, x: f32, y: f32) void {
    head.pointerMove(popupWin(i) orelse return, x, y);
}

export fn ztk_popup_button(i: u32, button: u8, pressed: bool) void {
    head.pointerButton(popupWin(i) orelse return, button, pressed);
}

export fn ztk_popup_leave(i: u32) void {
    head.pointerLeave(popupWin(i) orelse return);
}

/// A press on the page outside the canvas and the popups closes the popups, as a compositor does.
export fn ztk_popup_dismiss() void {
    var i: u32 = 0;
    while (popupWin(i)) |win| : (i += 1) {
        const p = head.popupOf(win) orelse continue;
        if (!p.grab) continue;
        head.close(win);
        return;
    }
}

// ---- Layers ----
//
// Each toplevel other than "." that is not withdrawn is a layer of the
// page: a canvas of its own above the page, at the place of the
// toplevel, not cut by the frame of the app. The place is in the
// coordinates of the window of ".", in `Window.pos` and in the place of
// `wm geometry` (so `winfo rootx` gives it). A toplevel with no place
// from the script goes in the middle of its master (`wm transient`), or
// of ".". Each frame keeps the toplevel inside the viewport of the page
// (`ztk_screen`). The page sends the input of a layer to its toplevel.

/// `auto`: the place follows the middle of the master, as the size of the toplevel can change.
const Placed = struct { win: *ztk.platform.Window, want: ztk.geom.Point, shown: ztk.geom.Point, auto: bool };
var placed: std.ArrayListUnmanaged(Placed) = .empty;

/// The toplevel on layer `i`, in the order of `app.tops`, or null.
fn layerTop(i: u32) ?*ztk.widget.Widget {
    var n: u32 = 0;
    for (app.tops.items) |t| {
        if (app.topOf(t) == null or app.wmOf(t).withdrawn) continue;
        if (n == i) return t;
        n += 1;
    }
    return null;
}

fn layerWin(i: u32) ?*ztk.platform.Window {
    return app.winOf(layerTop(i) orelse return null);
}

/// Places each layer toplevel, and gives it the scale of the window of ".".
fn placeTops() void {
    const main = app.window orelse return;
    // Forget the places of the windows that are gone.
    var k: usize = 0;
    while (k < placed.items.len) {
        const alive = for (app.tops.items) |t| {
            if (app.winOf(t) == placed.items[k].win) break true;
        } else false;
        if (alive) k += 1 else _ = placed.swapRemove(k);
    }
    for (app.tops.items) |t| {
        const win = app.winOf(t) orelse continue;
        const wms = app.wmOf(t);
        if (wms.withdrawn) continue;
        if (win.scale != main.scale) head.setScale(win, main.scale);
        const rec = for (placed.items) |*r| {
            if (r.win == win) break r;
        } else blk: {
            placed.append(gpa, .{ .win = win, .want = wms.pos, .shown = .{ .x = std.math.minInt(i32), .y = 0 }, .auto = wms.pos.x == 0 and wms.pos.y == 0 }) catch return;
            break :blk &placed.items[placed.items.len - 1];
        };
        // A `wm geometry +x+y` of the script since the last frame is the new place.
        if (rec.shown.x != std.math.minInt(i32) and !std.meta.eql(wms.pos, rec.shown)) {
            rec.want = wms.pos;
            rec.auto = false;
        }
        if (rec.auto) rec.want = middle(t, win);
        var p = rec.want;
        if (head.screen) |scr| {
            p.x = std.math.clamp(p.x, scr.x, @max(scr.x + scr.w - win.size.w, scr.x));
            p.y = std.math.clamp(p.y, scr.y, @max(scr.y + scr.h - win.size.h, scr.y));
        }
        win.pos = p;
        wms.pos = p;
        rec.shown = p;
    }
}

/// The place of a toplevel in the middle of its master, or of ".".
fn middle(t: *ztk.widget.Widget, win: *ztk.platform.Window) ztk.geom.Point {
    var o: ztk.geom.Point = .{};
    var size = (app.window orelse win).size;
    const master = app.wmOf(t).prop("transient");
    if (master.len > 0) if (app.find(master)) |m| if (m.isToplevel()) if (app.winOf(m)) |mw| {
        o = if (mw == app.window) .{} else mw.pos;
        size = mw.size;
    };
    return .{ .x = o.x + @divTrunc(size.w - win.size.w, 2), .y = o.y + @divTrunc(size.h - win.size.h, 2) };
}

/// The count of layers.
export fn ztk_layers() u32 {
    var n: u32 = 0;
    while (layerTop(n) != null) n += 1;
    return n;
}

var layer_rect: [6]i32 = undefined;

/// The place and the logical size of layer `i` in the window of ".", and
/// the size of its image in device pixels: x, y, w, h, image w, image h.
export fn ztk_layer_rect(i: u32) ?[*]const i32 {
    const win = layerWin(i) orelse return null;
    const img = head.image(win);
    layer_rect = .{ win.pos.x, win.pos.y, win.size.w, win.size.h, if (img) |m| @intCast(m.width) else 0, if (img) |m| @intCast(m.height) else 0 };
    return &layer_rect;
}

/// The RGBA image of layer `i` with premultiplied alpha, or null.
export fn ztk_layer_image(i: u32) ?[*]const u8 {
    const img = head.image(layerWin(i) orelse return null) orelse return null;
    return img.pixels.ptr;
}

export fn ztk_layer_pointer(i: u32, x: f32, y: f32) void {
    head.pointerMove(layerWin(i) orelse return, x, y);
}

export fn ztk_layer_button(i: u32, button: u8, pressed: bool) void {
    head.pointerButton(layerWin(i) orelse return, button, pressed);
}

export fn ztk_layer_wheel(i: u32, dx: f32, dy: f32) void {
    head.pointerScroll(layerWin(i) orelse return, dx, dy);
}

export fn ztk_layer_leave(i: u32) void {
    head.pointerLeave(layerWin(i) orelse return);
}

// The build of one program file for "Download your app" (`appbin.zig`,
// web/ztcl-build.js). The page adds each file with `ztk_build_add`, then
// calls `ztk_build` with a runtime. The output or the error text stays in
// the memory of the module until `ztk_build_reset`.
const appbin = @import("appbin.zig");
var build_arena: std.heap.ArenaAllocator = .init(gpa);
var build_files: std.ArrayList(appbin.File) = .empty;
var build_out: []const u8 = "";

export fn ztk_build_add(name_ptr: [*]const u8, name_len: usize, ptr: [*]const u8, len: usize) bool {
    const a = build_arena.allocator();
    const f: appbin.File = .{ .name = a.dupe(u8, name_ptr[0..name_len]) catch return false, .data = a.dupe(u8, ptr[0..len]) catch return false };
    build_files.append(a, f) catch return false;
    return true;
}

/// Gives 0 and the program file, or 1 and the text of the error. The
/// first file is the main script.
export fn ztk_build(rt_ptr: [*]const u8, rt_len: usize, allow_ptr: [*]const u8, allow_len: usize, name_ptr: [*]const u8, name_len: usize) i32 {
    const a = build_arena.allocator();
    build_out = appbin.build(a, rt_ptr[0..rt_len], build_files.items, allow_ptr[0..allow_len], null, name_ptr[0..name_len]) catch |e| {
        build_out = appbin.describe(e);
        return 1;
    };
    return 0;
}

export fn ztk_build_ptr() [*]const u8 {
    return build_out.ptr;
}

export fn ztk_build_len() usize {
    return build_out.len;
}

export fn ztk_build_reset() void {
    build_files = .empty;
    build_out = "";
    _ = build_arena.reset(.free_all);
}

// One wasm file with the app inside (`ztk bundle --target wasm`). The
// bundle slot has the form of ztcl (`ztcl.wasmbundle`): the patch of the
// bundle writes the address and the length of a payload of the form
// ZTB1 into the last two words. The payload has one file entry,
// `appbin.wasm_entry`: the zip and the manifest of the app, as in a program
// of `ztk bundle` (`appbin.zig`). `ztk_bundle_mount` mounts it at
// `//zipfs:/app`, turns on the capabilities of its manifest, and gives
// the path of the main script, which the page sources after its prefix
// script (web/ztk.js).

/// The slot of a bundle. See `ztcl.wasmbundle`.
export var ztcl_bundle_slot: [4]u32 = ztcl.wasmbundle.slot_words;

/// The zip of the app in the bundle, or null with no bundle.
fn bundleZip() ?[]const u8 {
    const slot: *volatile [4]u32 = &ztcl_bundle_slot;
    const ptr = slot[2];
    if (ptr == 0xffffffff) return null;
    const bytes = @as([*]const u8, @ptrFromInt(ptr))[0..slot[3]];
    var r: ztcl.wasmbundle.Reader = .init(bytes);
    while (r.next()) |e| {
        if (e.kind == .file and std.mem.eql(u8, e.name, appbin.wasm_entry)) return e.data;
    }
    return null;
}

/// 1 when the module has the app of a bundle, else 0.
export fn ztk_bundle_has() i32 {
    return @intFromBool(bundleZip() != null);
}

/// Mounts the app of the bundle and turns on the capabilities of its
/// manifest. Gives 0 with the path of the main script in `ztk_result`,
/// or 1 with the error text.
export fn ztk_bundle_mount() i32 {
    result_buf.clearRetainingCapacity();
    const zip = bundleZip() orelse {
        result_buf.appendSlice(gpa, "the module has no app") catch {};
        return 1;
    };
    if (!ready) return 1;
    const a = it.alloc();
    const m = appbin.mount(&it, a, zip) catch |e| {
        result_buf.appendSlice(gpa, @errorName(e)) catch {};
        return 1;
    };
    // The capability `thread` is the async mode of ztcl on the web.
    const thread_bit = @backingInt(ztcl.interp.Capability.thread);
    it.allow(m.allow & ~thread_bit) catch |e| {
        result_buf.appendSlice(gpa, @errorName(e)) catch {};
        return 1;
    };
    if (m.allow & thread_bit != 0 and ztk_thread_allow() != 0) return 1;
    // The web build has no file commands (`bundle/webapp.zig`).
    webapp.register(&it, m.main, .missing) catch return 1;
    bundle_mounted = true;
    // The loader of the extensions of the project (ztcl#2379), and each
    // script that the manifest puts before the main script. The path goes
    // into the command as a list element, so a space in it is safe.
    for (m.before) |path| {
        const cmd = ztcl.value.newList(a, &.{ .{ .str = "source" }, .{ .str = path } }) catch return 1;
        _ = it.eval(it.str(cmd) catch return 1) catch {
            // The stack names the file and the line, which the message does not.
            const info = it.getVarPlain("::errorInfo") catch it.result;
            result_buf.appendSlice(gpa, it.str(info) catch "error in the loader") catch {};
            return 1;
        };
    }
    result_buf.appendSlice(gpa, m.main) catch return 1;
    return 0;
}

var bundle_mounted = false;
const webapp = @import("bundle/webapp.zig");

// ---- The images of the bundle (ztk#851) ----
//
// A browser decodes an image only in an asynchronous call. The load of a
// bundle is asynchronous already, so the page decodes the images of the
// app there, before the script starts: `ztk_bundle_images` lists the
// files of the bundle that begin as a JPEG, a WebP, an AVIF, or a HEIF
// image, and the page gives the pixels of each with `ztk_image_put`.
// `browserDecode` then finds them by the hash of the bytes, in each
// call and in each browser, with JSPI or not. The pixels of all the
// images together stay under `prepared_cap`; an image past it goes
// through the decode of JSPI at its use.

/// The most bytes of RGBA pixels of the images that the page decodes
/// before the start: 64 MiB, 16 million pixels.
const prepared_cap = 64 << 20;

const Prepared = struct { hash: u64, len: usize, width: u32, height: u32, pixels: []u8 };
var prepared: std.ArrayListUnmanaged(Prepared) = .empty;
var prepared_bytes: usize = 0;
/// The image files of the bundle, which the page reads with
/// `ztk_bundle_image_ptr` and `ztk_bundle_image_len`.
var bundle_images: std.ArrayListUnmanaged([]const u8) = .empty;

fn isBrowserImage(b: []const u8) bool {
    const f = @import("imagefile.zig");
    return f.isJpeg(b) or f.isWebp(b) or f.isAvif(b) or @import("base/codecs/heif.zig").isHeif(b);
}

fn preparedImage(bytes: []const u8) ?*const Prepared {
    if (prepared.items.len == 0) return null;
    const h = std.hash.Wyhash.hash(0, bytes);
    for (prepared.items) |*p| if (p.hash == h and p.len == bytes.len) return p;
    return null;
}

/// After `ztk_bundle_mount`: lists the image files of the app, and gives
/// their count.
export fn ztk_bundle_images() u32 {
    if (!bundle_mounted) return 0;
    const z = &it.vfs.mounts.items[it.vfs.mounts.items.len - 1].z;
    for (z.entries) |*e| {
        if (e.dir or e.size == 0 or e.size > prepared_cap) continue;
        // A stored file is a part of the archive, and a deflated one is
        // new memory: the arena frees only the second, and the list keeps
        // a copy.
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const data = z.extract(arena.allocator(), e) catch continue;
        if (!isBrowserImage(data)) continue;
        const copy = gpa.dupe(u8, data) catch break;
        bundle_images.append(gpa, copy) catch {
            gpa.free(copy);
            break;
        };
    }
    return @intCast(bundle_images.items.len);
}

export fn ztk_bundle_image_ptr(i: u32) [*]const u8 {
    return bundle_images.items[i].ptr;
}

export fn ztk_bundle_image_len(i: u32) usize {
    return bundle_images.items[i].len;
}

/// Memory for the pixels of the image file `i` of the bundle, `w` by `h`,
/// which the page fills with RGBA. Null past the limits: the image then
/// goes through the decode at its use.
export fn ztk_image_put(i: u32, w: u32, h: u32) ?[*]u8 {
    if (i >= bundle_images.items.len or w == 0 or h == 0) return null;
    const px = @as(u64, w) * h;
    if (px > @import("imagefile.zig").max_pixels or prepared_bytes + px * 4 > prepared_cap) return null;
    const bytes = bundle_images.items[i];
    const pixels = gpa.alloc(u8, @intCast(px * 4)) catch return null;
    prepared.append(gpa, .{ .hash = std.hash.Wyhash.hash(0, bytes), .len = bytes.len, .width = w, .height = h, .pixels = pixels }) catch {
        gpa.free(pixels);
        return null;
    };
    prepared_bytes += pixels.len;
    return pixels.ptr;
}

/// The page has decoded the images of the bundle: frees the list of files.
export fn ztk_bundle_images_done() void {
    for (bundle_images.items) |b| gpa.free(b);
    bundle_images.clearAndFree(gpa);
}

/// `time script ?count?` on the clock of the page (`performance.now`):
/// the mean time of an iteration, as in Tcl. The page gives the clock,
/// so the precision is that of the browser, often 0.1 ms or 5 us.
fn cmdTime(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2 or argv.len > 3) return i.wrongArgs("time command ?count?");
    const count: i64 = if (argv.len == 3) try i.int(argv[2]) else 1;
    const host = @import("sys/host.zig");
    const t0 = host.nowUs();
    var k: i64 = 0;
    while (k < count) : (k += 1) _ = try i.eval(try i.str(argv[1]));
    const us = host.nowUs() - t0;
    const a = i.alloc();
    if (count <= 0) return .{ .str = "0 microseconds per iteration" };
    if (@mod(us, count) == 0) return .{ .str = try std.fmt.allocPrint(a, "{d} microseconds per iteration", .{@divExact(us, count)}) };
    const per = @as(f64, @floatFromInt(us)) / @as(f64, @floatFromInt(count));
    return .{ .str = try std.fmt.allocPrint(a, "{d} microseconds per iteration", .{per}) };
}

// ---- Files in memory (ztk#902, ztk#2343) ----
//
// A browser gives a module no file system, so the interpreter gets a
// root folder in memory (`ztcl.memfs`). `open`, `file`, and `glob` need
// the capability `file`, from the manifest of an app or from the page.
// `tk appdata` is the folder /appdata and `tk documents` the folder
// /documents: the page saves both (IndexedDB) and loads them at the
// start. `tk_getOpenFile` and `tk_getSaveFile` are the file box that ztk
// draws (`library/dialogs.tcl`), with Documents as the first place and
// the first folder. The box calls `::ztk::priv::filedevice` for a file of
// the device: `open` copies the files that the reader picks in the
// browser into /picked, and `save` gives a path in /downloads, which the
// page writes to the file of the save dialog of the browser, or
// downloads, when the script closes it. `tk_chooseDirectory` copies the
// files of the folder that the reader picks into /picked.

const memfs = ztcl.memfs;
const plat = @import("platform/platform.zig");

var mem_fs: ?*memfs.Fs = null;
/// The paths of the changes that the page has not read, one for each line.
var fs_changes: std.ArrayListUnmanaged(u8) = .empty;
/// The paths of the files of the last pick, one for each line.
var fs_picked: std.ArrayListUnmanaged(u8) = .empty;
/// The time of the page (Date.now) at the time 0 of performance.now, in
/// ms. 0: each file has the time 0.
var fs_epoch_ms: f64 = 0;

/// The kinds of `ztk_pick`.
const Pick = enum(i32) { one = 0, many = 1, folder = 2, save = 3 };

/// The browser pickers (a `WebAssembly.Suspending` function). For `one`,
/// `many`, and `folder`, the page gives each file with `ztk_fs_pick` and
/// gives the count, or 0 when the reader cancels; `text` is the value of
/// the attribute `accept` of an input of files. For `save`, `text` is the
/// name of the file: the page opens its save dialog, and gives -1 when
/// the reader cancels, or 0 or more. A page with no save dialog gives 0,
/// and downloads the file.
extern "env" fn ztk_pick(kind: Pick, text_ptr: [*]const u8, text_len: usize) i32;

fn fsChanged(_: ?*anyopaque, path: []const u8) void {
    fs_changes.appendSlice(gpa, path) catch return;
    fs_changes.append(gpa, '\n') catch {};
}

fn fsNow(_: ?*anyopaque) i64 {
    if (fs_epoch_ms == 0) return 0;
    return @intFromFloat((fs_epoch_ms + @as(f64, @floatFromInt(head.now_us)) / 1000) / 1000);
}

fn mountFiles() !void {
    const fs = try memfs.mount(&it, .{ .now = fsNow, .changed = fsChanged });
    try memfs.loadDir(fs, "appdata");
    try memfs.loadDir(fs, "documents");
    mem_fs = fs;
    app.platform.app_data = "/appdata";
    app.platform.documents = "/documents";
    try it.register("::ztk::priv::filedevice", cmdFileDevice);
    head.dialog_host = webFileDialog;
}

/// Sets the compute limit (compute units) and the memory limit (bytes)
/// of the interpreter. The maximum of u64 is no limit. A page that runs
/// the scripts of others sets them before each call, as
/// `ztcl_set_compute_limit` of ztcl does: each call counts down from the
/// limit (ztk#1404).
export fn ztk_set_limits(units: u64, bytes: u64) void {
    it.compute_limit = units;
    it.mem_limit = std.math.cast(usize, bytes) orelse std.math.maxInt(usize);
}

/// Adds the command `dom` of ztcl (`ztcl.wasmdom`) to the interpreter,
/// for a page that gives the grant "dom" (ztk#1404). The page gives the
/// import `ztcl_host.dom` with `DomHost` of `ztcl.mjs`, which checks each
/// handle and each element. With no grant the command does not exist.
/// Gives 0, or 1 when the memory ends.
export fn ztk_dom_allow() i32 {
    ztcl.wasmdom.allow(gpa, &it) catch return 1;
    return 0;
}

/// Runs the script of one event of `dom on` with the values of the
/// event, each followed by a zero byte (`ztcl.wasmdom.runPacked`).
/// Returns 0 for ok and 1 for an error, as `ztk_eval` does.
export fn ztk_dom_event(sptr: [*]const u8, slen: usize, vptr: [*]const u8, vlen: usize) i32 {
    if (!ready) return 1;
    const s = Suspend.set(false);
    defer s.end();
    result_buf.clearRetainingCapacity();
    if (ztcl.wasmdom.runPacked(&it, sptr[0..slen], vptr[0..vlen])) |v| {
        result_buf.appendSlice(gpa, it.str(v) catch "") catch {};
        return 0;
    } else |_| {
        result_buf.appendSlice(gpa, it.str(it.result) catch "") catch {};
        return 1;
    }
}

/// Adds the commands `web::` of ztcl (`ztcl.wasmweb`) and the Tcl wrapper
/// of the group `ptr[0..len]`, for a page that gives the grant
/// "web:GROUP", such as "web:websocket" for `ztcl::websocket` on the
/// WebSocket of the page. The page gives the import `ztcl_host.web` with
/// the `Bridge` of `ztcl-web.mjs`, which allows only the granted groups.
/// Gives 0, 1 with the error in the result, or 2 for a group with no
/// wrapper.
export fn ztk_web_allow(ptr: [*]const u8, len: usize) i32 {
    const s = Suspend.set(false);
    defer s.end();
    result_buf.clearRetainingCapacity();
    if (it.findCommand("web::new") == null) ztcl.wasmweb.Commands(gpa).register(&it) catch return 1;
    const found = ztcl.wasmweb.loadLib(&it, ptr[0..len]) catch {
        result_buf.appendSlice(gpa, it.str(it.result) catch "") catch {};
        return 1;
    };
    return if (found) 0 else 2;
}

/// Runs the script of one event of `web::` (`web::on`, or the end of a
/// promise of `-command`) with its values in the byte form of the bridge
/// (`ztcl.wasmweb.runEvent`). Returns 0 for ok and 1 for an error, as
/// `ztk_eval` does.
export fn ztk_web_event(sptr: [*]const u8, slen: usize, vptr: [*]const u8, vlen: usize, subst: i32) i32 {
    if (!ready) return 1;
    const s = Suspend.set(false);
    defer s.end();
    result_buf.clearRetainingCapacity();
    if (ztcl.wasmweb.runEvent(&it, sptr[0..slen], vptr[0..vlen], subst != 0)) |v| {
        result_buf.appendSlice(gpa, it.str(v) catch "") catch {};
        return 0;
    } else |_| {
        result_buf.appendSlice(gpa, it.str(it.result) catch "") catch {};
        return 1;
    }
}

/// Splits a Tcl list for the bridge of `web::`, as `ztcl_web_split` of
/// ztcl-host.wasm does (`ztcl.wasmweb.split`).
export fn ztcl_web_split(ptr: [*]const u8, len: usize) i32 {
    return ztcl.wasmweb.split(gpa, ptr[0..len]);
}

/// Turns on `open`, `file`, and `glob` on the files in memory, for a page
/// that asks for them. Gives 0, or 1 when the memory ends.
export fn ztk_fs_allow() i32 {
    const cap = ztcl.interp.Capability;
    it.allow(@backingInt(cap.channels) | @backingInt(cap.file)) catch return 1;
    return 0;
}

// ---- Threads (ztk#2262) ----
//
// The commands `thread::*` and `tpool::*` of the async mode of ztcl
// (`ztcl.webasync`). The main interpreter stays on the main thread of the
// page. Each thread is a Web Worker of web/ztk.js that runs
// ztcl-thread-worker.mjs with ztcl-async.wasm and its own memory. ztk.js
// routes the scripts and the replies between the workers and these calls.

var threads_on = false;

/// Turns on the commands of the threads, for the grant "thread" of the
/// page or the capability `thread` of the manifest of an app. Gives 0, or
/// 1 when the memory ends.
export fn ztk_thread_allow() i32 {
    if (threads_on) return 0;
    ztcl.webasync.init(1, true);
    ztcl.webasync.register(&it) catch return 1;
    threads_on = true;
    return 0;
}

/// Runs a script of thread `from`. Gives the return code. The result is
/// at `ztk_thread_msg_ptr` in the byte form of ztcl.
export fn ztk_thread_recv(from: u32, token: u32, ptr: [*]const u8, len: usize) i32 {
    _ = from;
    return ztcl.webasync.recv(&it, token, ptr[0..len]);
}

export fn ztk_thread_msg_ptr() [*]const u8 {
    return ztcl.webasync.msgBytes().ptr;
}

export fn ztk_thread_msg_len() usize {
    return ztcl.webasync.msgBytes().len;
}

/// A reply in the byte form to a token of the main interpreter.
export fn ztk_thread_reply(token: u32, code: i32, ptr: [*]const u8, len: usize) void {
    ztcl.webasync.reply(&it, token, code, ptr[0..len]);
}

/// Thread `id` ended.
export fn ztk_thread_gone(id: u32) void {
    ztcl.webasync.gone(id);
}

/// 1 when the scripts have the file commands.
export fn ztk_fs_on() i32 {
    return @intFromBool(it.capabilities & @backingInt(ztcl.interp.Capability.file) != 0);
}

/// The time of a change: Date.now() - performance.now() of the page.
export fn ztk_fs_epoch(ms: f64) void {
    fs_epoch_ms = ms;
}

/// Puts a file of the page into memory, with the folders above it:
/// a saved file of /appdata at the start. A negative `len` puts a folder.
/// Gives 0, or 1 for a bad path or when the memory ends.
export fn ztk_fs_load(path_ptr: [*]const u8, path_len: usize, ptr: [*]const u8, len: i32, mtime: f64) i32 {
    const fs = mem_fs orelse return 1;
    const path = path_ptr[0..path_len];
    if (len < 0) {
        memfs.loadDir(fs, path) catch return 1;
    } else {
        memfs.load(fs, path, ptr[0..@intCast(len)], @intFromFloat(mtime)) catch return 1;
    }
    return 0;
}

/// A file that the reader picked, for `ztk_pick`: it goes to /picked.
/// The name of a file of a picked folder has the folders above it, such
/// as `notes/a.txt`. Gives 0, or 1 for a bad name or when the memory ends.
export fn ztk_fs_pick(name_ptr: [*]const u8, name_len: usize, ptr: [*]const u8, len: usize, mtime: f64) i32 {
    const fs = mem_fs orelse return 1;
    const name = std.mem.trimStart(u8, name_ptr[0..name_len], "/");
    var buf: [512]u8 = undefined;
    const path = std.fmt.bufPrint(&buf, "picked/{s}", .{name}) catch return 1;
    memfs.load(fs, path, ptr[0..len], @intFromFloat(mtime)) catch return 1;
    fs_picked.append(gpa, '/') catch return 1;
    fs_picked.appendSlice(gpa, path) catch return 1;
    fs_picked.append(gpa, '\n') catch return 1;
    return 0;
}

/// Moves the paths of the changes since the last call to `ztk_result`,
/// one for each line, with no leading `/`. Gives their count.
export fn ztk_fs_changes() u32 {
    result_buf.clearRetainingCapacity();
    result_buf.appendSlice(gpa, fs_changes.items) catch return 0;
    fs_changes.clearRetainingCapacity();
    return @intCast(std.mem.count(u8, result_buf.items, "\n"));
}

/// The state of a path: -1 when it is gone, 0 for a file (its bytes in
/// `ztk_result`), and 1 for a folder.
export fn ztk_fs_get(ptr: [*]const u8, len: usize) i32 {
    const fs = mem_fs orelse return -1;
    const e = memfs.get(fs, ptr[0..len]) orelse return -1;
    if (e.dir) return 1;
    result_buf.clearRetainingCapacity();
    result_buf.appendSlice(gpa, e.data) catch return -1;
    return 0;
}

/// The time of the last change of a file, in seconds, for the save.
export fn ztk_fs_mtime(ptr: [*]const u8, len: usize) f64 {
    const fs = mem_fs orelse return 0;
    const e = memfs.get(fs, ptr[0..len]) orelse return 0;
    return @floatFromInt(e.mtime);
}

/// `Headless.dialog_host`: `tk_chooseDirectory` of a page. The files of
/// the folder go to /picked/FOLDER. The other kinds are the box that ztk
/// draws.
fn webFileDialog(a: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
    if (opts.kind != .folder or mem_fs == null or !can_suspend) return null;
    fs_picked.clearRetainingCapacity();
    can_suspend = false;
    const n = ztk_pick(.folder, "", 0);
    can_suspend = true;
    if (n <= 0 or fs_picked.items.len == 0) return null;
    const first = fs_picked.items[0 .. std.mem.indexOfScalar(u8, fs_picked.items, '\n') orelse fs_picked.items.len];
    const top = std.mem.indexOfScalarPos(u8, first, "/picked/".len, '/') orelse return null;
    return result(a, &.{first[0..top]});
}

/// `::ztk::priv::filedevice open ACCEPT MULTIPLE` opens the file input
/// of the browser, with ACCEPT as its attribute `accept`, and gives the
/// list of the paths in /picked of the files that the reader picks, or
/// an empty list for a cancel. `::ztk::priv::filedevice save NAME` opens
/// the save dialog of the browser where it has one, and gives
/// /downloads/NAME, or an empty string for a cancel. The file box calls
/// it after its wait ends, in the call of `tk_getOpenFile`, which can
/// suspend.
fn cmdFileDevice(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const fs = mem_fs orelse return ztcl.Value.empty;
    if (argv.len < 3) return i.wrongArgs("::ztk::priv::filedevice open accept multiple | save name");
    const kind = try i.str(argv[1]);
    const a = i.alloc();
    if (std.mem.eql(u8, kind, "save")) {
        if (argv.len != 3) return i.wrongArgs("::ztk::priv::filedevice save name");
        const base = std.fs.path.basenamePosix(try i.str(argv[2]));
        const name = if (base.len == 0) "untitled" else base;
        memfs.loadDir(fs, "downloads") catch return error.OutOfMemory;
        // The save dialog of the browser waits for the reader too. With
        // no wait, the close of the file downloads it.
        if (can_suspend) {
            can_suspend = false;
            const n = ztk_pick(.save, name.ptr, name.len);
            can_suspend = true;
            if (n < 0) return ztcl.Value.empty;
        }
        return .{ .str = try std.fmt.allocPrint(a, "/downloads/{s}", .{name}) };
    }
    if (!std.mem.eql(u8, kind, "open") or argv.len != 4) return i.wrongArgs("::ztk::priv::filedevice open accept multiple | save name");
    const accept = try i.str(argv[2]);
    const many = @import("options.zig").parseBool(try i.str(argv[3])) orelse false;
    // The picker waits for the reader, so it needs a call that can suspend.
    if (!can_suspend) return ztcl.Value.empty;
    fs_picked.clearRetainingCapacity();
    can_suspend = false;
    const n = ztk_pick(if (many) .many else .one, accept.ptr, accept.len);
    can_suspend = true;
    if (n <= 0) return ztcl.Value.empty;
    var list: std.ArrayListUnmanaged(ztcl.Value) = .empty;
    var lines = std.mem.tokenizeScalar(u8, fs_picked.items, '\n');
    while (lines.next()) |l| try list.append(a, .{ .str = try a.dupe(u8, l) });
    return ztcl.value.newList(a, list.items);
}

fn result(a: std.mem.Allocator, paths: []const []const u8) ?plat.FileDialogResult {
    const out = a.alloc([]u8, paths.len) catch return null;
    for (paths, out) |p, *o| o.* = a.dupe(u8, p) catch return null;
    return .{ .paths = out };
}

// ---- The share sheet (ztk#1004) ----
//
// `ztk::share::sheet` calls `navigator.share` of the page. The browser
// allows it only after an input of the user, as a click that runs the
// script. The page gives the end of the promise with `ztk_share_end`:
// `done`, or `cancelled` for an `AbortError` and for each other error.

/// True when the page has `navigator.share`: set before `ztk_init`.
var share_on = false;

/// The page tells whether it has `navigator.share`, before `ztk_init`.
export fn ztk_share_has(on: bool) void {
    share_on = on;
}

/// Calls `navigator.share` with the text and the link. Gives 0 when the
/// page called it, and 1 when the browser refuses the data
/// (`navigator.canShare`). The end comes later with `ztk_share_end`.
extern "env" fn ztk_share(text_ptr: [*]const u8, text_len: usize, url_ptr: [*]const u8, url_len: usize) i32;

fn webShare(items: @import("platform/platform.zig").ShareItems) @import("platform/platform.zig").ShareResult {
    // The page has no file of the host to give the browser.
    if (items.file.len > 0) return .no_file;
    return if (ztk_share(items.text.ptr, items.text.len, items.url.ptr, items.url.len) == 0) .ok else .failed;
}

/// The end of `navigator.share`: 0 for done, 1 for cancelled.
export fn ztk_share_end(status: i32) void {
    if (!ready) return;
    head.shareAnswer(if (status == 0) .done else .cancelled, "");
}

// The views of `ztk::webview` (src/webview/web.zig): iframes of the page.
const webview = @import("webview/widget.zig");
const webview_hub = @import("webview/hub.zig");

/// The grant of the embedder for `ztk::webview` (the "webview" of `allow`).
export fn ztk_webview_allow() void {
    app.webview_allowed = true;
}

var webview_places: [64]webview.Place = undefined;

/// The count of views with a page. `ztk_webview_places` then gives 9
/// numbers for each (`Place` of `webview/widget.zig`).
export fn ztk_webviews() u32 {
    return @intCast(webview.places(app, &webview_places));
}

export fn ztk_webview_places() [*]const i32 {
    return @ptrCast(&webview_places);
}

/// A message of the iframe of view `id`: `kind` is a `Kind` of the hub,
/// one of message, loaded, title, and url.
export fn ztk_webview_post(id: u32, kind: u8, ptr: [*]const u8, len: usize) void {
    const k = std.enums.fromInt(webview_hub.Kind, kind) orelse return;
    switch (k) {
        .message, .loaded, .title, .url => webview_hub.push(id, k, ptr[0..len], 0),
        else => {},
    }
}
