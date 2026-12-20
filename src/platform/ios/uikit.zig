//! The UIKit backend of iOS. `run` starts `UIApplicationMain` with an
//! application delegate and a scene delegate that the backend makes at
//! run time. When the first `UIWindowScene` connects, the scene delegate
//! runs the body of the program (the script and its event loop) from the
//! main run loop, and the process ends with the exit code of the body.
//!
//! Each ztk window is a `UIWindow` of that scene, with a view controller
//! and a view of a class that the backend makes. The view has a
//! `CAMetalLayer` as a sublayer, and the render thread of the window
//! draws into its drawables with the Metal renderer of macOS. The window
//! fills the scene: its size is the bounds of the view in points, and
//! `layoutSubviews` gives a `resize` event when they change. The frame
//! clock is a `CADisplayLink`, which runs only between a `requestFrame`
//! and the `frame` event that answers it.
//!
//! UIKit runs on the main thread, and the body runs on it inside the run
//! loop. `wait` runs the main run loop with a time limit, and a callback
//! that adds an event during a wait stops that run of the loop. `poll`
//! runs the loop with no wait for up to 256 sources.
//!
//! Each finger of a view gives `touch` events with a small id that stays
//! the same from `began` to `ended` or `cancelled`. The core makes the
//! pointer events of the first finger. The scene states give `lifecycle`
//! events: `foreground` at `sceneDidBecomeActive`, `background` at
//! `sceneDidEnterBackground`, `low_memory` at a memory warning, and
//! `terminate` at `applicationWillTerminate`. In the background the
//! window draws no frame, because the system stops an app that sends
//! work to the GPU there. The `safeAreaInsets` of the view give `insets`
//! events, and `appearance` gives the dark mode and the font scale of
//! Dynamic Type (`UIFontMetrics`) from the traits of the first window,
//! with Increase contrast (`accessibilityContrast`) and Reduce
//! transparency. `traitCollectionDidChange:` of the view gives an
//! `appearance` event, and so do the notifications of Reduce motion and
//! Reduce transparency, which change no trait.
//!
//! The soft keyboard: the view adopts `UITextInput` (textinput.zig), so
//! swipe typing, autocorrect, and input methods work. `textInput` makes
//! the view the first responder, which shows the keyboard, or resigns it.
//! `textContext` gives the keyboard the text around the insert cursor.
//! Its edits become `commit`, `preedit`, `delete_surrounding`, and
//! `cursor_move` events; a new line is the key Return. The frame of the
//! keyboard (`UIKeyboardWillChangeFrameNotification`) gives the
//! `keyboard` part of the `insets` events: the height of the keyboard
//! over the view. The text of a `commit` lives until the next `poll`.
//!
//! `setZoom` multiplies the density: the scale of the window is the scale
//! of the screen times the zoom, and the logical size, the points of the
//! fingers, and the insets are the points of UIKit over the zoom. The
//! drawable of the layer keeps the pixels of the screen. `setOrientation`
//! sets the mask of `supportedInterfaceOrientations` of the view
//! controller, a class of the backend, and asks the scene to turn to it
//! with `requestGeometryUpdateWithPreferences:errorHandler:`. The folder
//! of `tk appdata` is `Library/Application Support/app` of the container
//! of the app, where `bundle.start` copies the files of the app. The
//! folder of `tk documents` is `Documents` of the container: the file
//! commands reach it when the bundle has `--documents`, with the
//! container as the root folder.
//!
//! The renderer is Metal. When the Metal renderer does not start, or a
//! draw with it fails, the CPU renderer draws the scene into an image,
//! and the image becomes the contents of a plain `CALayer` above the
//! Metal layer, in a transaction of Core Animation. `ZTK_RENDERER`
//! (`auto`, `cpu`, or `metal`) forces a renderer, and the log gets the
//! renderer and the cause of the CPU path. With `ZTK_STATS` at 1, the log
//! gets the time of the draw for each 120 frames.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const geom = @import("../../base/geom.zig");
const event = @import("../../base/event.zig");
const plat = @import("../platform.zig");
const coretext = @import("../macos/coretext.zig");
const loop = @import("../../loop.zig");
const metal = @import("../../render/metal.zig");
const cpu = @import("../../render/cpu.zig");
const Image = @import("../../render/renderer.zig").Image;
const Event = event.Event;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../../scene.zig").Frame;
const Target = @import("../../render/thread.zig").Target;
const Atlas = @import("../../text/atlas.zig").Atlas;
const ios_views = @import("views/views.zig");
const ios_log = @import("log.zig");
const access = @import("access.zig");
const clipboard = @import("clipboard.zig");
const dialogs = @import("dialogs.zig");
const scroll = @import("scroll.zig");
const share = @import("share.zig");
const textinput = @import("textinput.zig");
const textdoc = @import("../textdoc.zig");
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const CGPoint = extern struct { x: f64, y: f64 };
const CGSize = extern struct { w: f64, h: f64 };
const CGRect = extern struct { origin: CGPoint, size: CGSize };
const UIEdgeInsets = extern struct { top: f64, left: f64, bottom: f64, right: f64 };

/// The fingers of a view that give events at one time.
const max_fingers = 10;

extern "c" fn UIApplicationMain(argc: c_int, argv: ?[*]?[*:0]u8, principal: ?Id, delegate: ?Id) c_int;
extern "c" fn CFRunLoopGetMain() *anyopaque;
extern "c" fn CFRunLoopRunInMode(mode: *const anyopaque, seconds: f64, return_after_source: bool) i32;
extern "c" fn CFRunLoopStop(rl: *anyopaque) void;
extern "c" const kCFRunLoopDefaultMode: *const anyopaque;
extern "c" const NSRunLoopCommonModes: Id;
extern "c" fn CGColorSpaceCreateWithName(name: *const anyopaque) ?*anyopaque;
extern "c" fn CGColorSpaceRelease(space: *anyopaque) void;
extern "c" const kCGColorSpaceSRGB: *const anyopaque;
extern "c" const UIKeyboardFrameEndUserInfoKey: Id;
extern "c" const UIKeyboardWillChangeFrameNotification: Id;
extern "c" const UIKeyboardWillHideNotification: Id;
extern "c" const UIAccessibilityReduceMotionStatusDidChangeNotification: Id;
extern "c" const UIAccessibilityReduceTransparencyStatusDidChangeNotification: Id;
extern "c" fn UIAccessibilityIsReduceMotionEnabled() bool;
extern "c" fn UIAccessibilityIsReduceTransparencyEnabled() bool;
extern "c" fn CFDataCreate(alloc: ?*anyopaque, bytes: [*]const u8, len: isize) ?*anyopaque;
extern "c" fn CFRelease(obj: *anyopaque) void;
extern "c" fn CGDataProviderCreateWithCFData(data: *anyopaque) ?*anyopaque;
extern "c" fn CGDataProviderRelease(provider: *anyopaque) void;
extern "c" fn CGImageCreate(w: usize, h: usize, bits_per_component: usize, bits_per_pixel: usize, row_bytes: usize, space: *anyopaque, info: u32, provider: *anyopaque, decode: ?[*]const f64, interpolate: bool, intent: i32) ?*anyopaque;
extern "c" fn CGImageRelease(image: *anyopaque) void;

/// `kCGImageAlphaNoneSkipLast`: RGBX, the order of the CPU renderer.
const image_rgbx: u32 = 5;

/// The renderer that `ZTK_RENDERER` asks for.
const Pref = enum { auto, cpu, metal };
var pref: Pref = .auto;
var stats_on = false;

/// `kCFRunLoopRunHandledSource` of `CFRunLoopRunInMode`.
const run_handled_source: i32 = 4;

/// The body of the program, the scene of its windows, and its state in
/// the background. The delegates of UIKit reach them here.
var start_body: ?*const fn () u8 = null;
var scene: ?Id = null;
var in_background = false;
var backend: ?*UIKit = null;
/// The URLs that the system opens in the app before the backend exists,
/// as at the launch of the app from a link (ztk#904).
var early_opens: std.ArrayListUnmanaged(Open) = .empty;
const Open = struct { text: []u8, file: bool };

/// Starts UIKit and runs `body` when the first scene connects. It does
/// not return: the process ends with the exit code of `body`.
pub fn run(body: *const fn () u8) noreturn {
    start_body = body;
    _ = sceneDelegateClass();
    const name = objc.nsString("ZtkAppDelegate");
    _ = appDelegateClass();
    const code = UIApplicationMain(0, null, null, name);
    std.process.exit(@intCast(code & 0xff));
}

pub const Win = struct {
    owner: *UIKit,
    window: Window,
    ui_window: Id,
    controller: Id,
    view: Id,
    layer: Id,
    /// The layer of the CPU path, hidden until the CPU renderer draws.
    cpu_layer: Id,
    link: Id,
    frame_wanted: bool = false,
    /// The Metal renderer, or null when the CPU renderer draws.
    renderer: ?*metal.Metal,
    /// The image of the CPU renderer.
    image: ?Image = null,
    /// The time of the draw (`ZTK_STATS`): frames, sum, and most, in µs.
    stat_n: u32 = 0,
    stat_sum: i64 = 0,
    stat_max: i64 = 0,
    atlas: Atlas,
    /// The `UITouch` of each finger on the view. Its index is the id of
    /// the finger in the `touch` events.
    fingers: [max_fingers]?Id = @splat(null),
    /// The last safe area, for an `insets` event at each change.
    safe: geom.Insets = .{},
    /// The height of the soft keyboard over the view, in logical pixels.
    keyboard: i32 = 0,
    last_keyboard: i32 = 0,
    /// The document of `UITextInput`: the text of the focused widget for
    /// the keyboard (textinput.zig).
    text: textinput.State,
    /// The keyboard of ztk is on: the view gives UIKit an empty input
    /// view, so the keyboard of the system stays hidden (ztk#2428).
    own_keyboard: bool = false,
    empty_input: ?Id = null,
    /// The factor of `wm attributes -zoom`, and the scale of the screen.
    zoom: f32 = 1,
    screen_scale: f32 = 1,
};

pub const UIKit = struct {
    gpa: std.mem.Allocator,
    /// The text engine of the system (`coretext.zig`): the fonts of iOS
    /// and their fallback faces for each script, made at the first use.
    coretext: ?*coretext.CoreText = null,
    view_class: Class,
    events: std.ArrayListUnmanaged(Event) = .empty,
    /// The service of the last `shared` event, until the next poll.
    share_service: [128]u8 = undefined,
    /// True while `wait` runs the run loop.
    waiting: bool = false,
    wins: std.ArrayListUnmanaged(*Win) = .empty,
    /// The folder of `tk appdata`.
    app_data: []const u8 = "",
    /// The folder `Documents` of the container (`tk documents`).
    documents: []const u8 = "",
    /// The texts of the `commit` events. The first `handed` texts went
    /// out with the last `poll`, and the next `poll` frees them.
    texts: std.ArrayListUnmanaged([]u8) = .empty,
    handed: usize = 0,
    /// The accessible nodes of the core, for VoiceOver (`ios/access.zig`).
    access_tree: ?plat.AccessTree = null,
    /// The native views of `ztk::ios` (`ios/views/`).
    views: ios_views.Views = undefined,

    /// Gives the backend of the scene of `run`. It fails before the first
    /// scene connects, or off the main thread.
    pub fn init(gpa: std.mem.Allocator) !*UIKit {
        if (pthread_main_np() == 0) return error.NotMainThread;
        if (scene == null) return error.NoScene;
        // The output of the script also goes to the unified log.
        ios_log.start();
        const a = try gpa.create(UIKit);
        a.* = .{ .gpa = gpa, .view_class = viewClass() };
        a.views = .{ .gpa = gpa, .sink = .{ .f = sinkEvent, .ctx = a } };
        if (std.c.getenv("HOME")) |home| a.app_data = std.fmt.allocPrint(gpa, "{s}/Library/Application Support/app", .{std.mem.span(home)}) catch "";
        a.views.root = a.app_data;
        if (std.c.getenv("HOME")) |home| a.documents = std.fmt.allocPrint(gpa, "{s}/Documents", .{std.mem.span(home)}) catch "";
        if (std.c.getenv("ZTK_RENDERER")) |v| pref = std.meta.stringToEnum(Pref, std.mem.span(v)) orelse .auto;
        if (std.c.getenv("ZTK_STATS")) |v| stats_on = std.mem.eql(u8, std.mem.span(v), "1");
        backend = a;
        access.resolve = accessCtx;
        for (early_opens.items) |o| a.pushOpen(o.text, o.file);
        for (early_opens.items) |o| std.heap.c_allocator.free(o.text);
        early_opens.clearAndFree(std.heap.c_allocator);
        return a;
    }

    pub fn deinit(a: *UIKit) void {
        backend = null;
        if (a.coretext) |c| c.deinit();
        a.views.deinit();
        if (a.app_data.len > 0) a.gpa.free(a.app_data);
        if (a.documents.len > 0) a.gpa.free(a.documents);
        for (a.texts.items) |t| a.gpa.free(t);
        a.texts.deinit(a.gpa);
        a.wins.deinit(a.gpa);
        a.events.deinit(a.gpa);
        a.gpa.destroy(a);
    }

    pub fn platform(a: *UIKit) Platform {
        return .{ .ptr = a, .vtable = &vtable, .live = true, .thread_safe_draw = true, .touch = true, .app_data = a.app_data, .documents = a.documents, .file_dialogs = .{ .save = false } };
    }

    // ---- Zoom and orientation ----

    fn zoomedSize(w: *Win, bounds: CGRect) geom.Size {
        const z: f64 = w.zoom;
        return sizeOf(.{ .origin = bounds.origin, .size = .{ .w = bounds.size.w / z, .h = bounds.size.h / z } });
    }

    fn vSetZoom(ptr: *anyopaque, win: *Window, factor: f32) void {
        const a = self(ptr);
        const w = winOf(win);
        w.zoom = factor;
        w.window.scale = w.screen_scale * factor;
        const bounds = objc.callStruct(CGRect, w.view, "bounds");
        const size = zoomedSize(w, bounds);
        win.size = size;
        a.push(.{ .resize = .{ .window = win, .size = size } });
        a.push(.{ .scale = .{ .window = win, .scale = win.scale } });
        w.safe = .{ .top = -1 };
        safeEvent(w);
    }

    /// The mask of `supportedInterfaceOrientations` for the orientation:
    /// UIInterfaceOrientationMaskPortrait (2), MaskLandscape (24), or
    /// MaskAll (30).
    var orientation_mask: usize = 30;

    fn vSetOrientation(_: *anyopaque, win: *Window, o: plat.Orientation) void {
        const w = winOf(win);
        orientation_mask = switch (o) {
            .any => 30,
            .landscape => 24,
            .portrait => 2,
        };
        objc.send(w.controller, "setNeedsUpdateOfSupportedInterfaceOrientations", .{});
        const prefs_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIWindowSceneGeometryPreferencesIOS").?, "alloc", .{});
        const prefs = objc.call(fn (Id, Sel, usize) callconv(.c) Id, prefs_alloc, "initWithInterfaceOrientations:", .{orientation_mask});
        defer objc.release(prefs);
        objc.call(fn (Id, Sel, Id, ?*anyopaque) callconv(.c) void, scene.?, "requestGeometryUpdateWithPreferences:errorHandler:", .{ prefs, null });
    }

    fn controllerClass() Class {
        if (objc.class("ZtkViewController")) |c| return c;
        const b = objc.ClassBuilder.begin("UIViewController", "ZtkViewController").?;
        b.method("supportedInterfaceOrientations", @ptrCast(&onOrientations), "Q@:");
        b.method("viewDidAppear:", @ptrCast(&onDidAppear), "v@:B");
        return b.finish();
    }

    /// The first appearance of the Tk controller has ended: a root that
    /// the script gave before it now replaces the controller
    /// (`Views.appeared`).
    fn onDidAppear(controller: Id, _: Sel, animated: bool) callconv(.c) void {
        objc.callSuper(fn (Id, Sel, bool) callconv(.c) void, controller, objc.class("UIViewController").?, "viewDidAppear:", .{animated});
        const a = backend orelse return;
        for (a.wins.items) |w| if (w.controller == controller) a.views.appeared(w.ui_window, controller);
    }

    fn onOrientations(_: Id, _: Sel) callconv(.c) usize {
        return orientation_mask;
    }

    fn vTextSystem(ptr: *anyopaque) ?@import("../../text/system.zig").System {
        const a = self(ptr);
        if (a.coretext == null) a.coretext = coretext.CoreText.init(a.gpa);
        const c = a.coretext orelse return null;
        return c.backend();
    }

    const vtable: Platform.VTable = .{
        .name = "ios",
        .textSystem = vTextSystem,
        .deinit = vDeinit,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .external_images = true,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .messageBox = vMessageBox,
        .fileDialog = vFileDialog,
        .colorDialog = vColorDialog,
        .appearance = vAppearance,
        .reducedMotion = vReducedMotion,
        .setZoom = vSetZoom,
        .setOrientation = vSetOrientation,
        .textInput = vTextInput,
        .ownKeyboard = vOwnKeyboard,
        .textContext = vTextContext,
        .textCaret = vTextCaret,
        .native = vNative,
        .setAccessTree = vSetAccessTree,
        .accessFocus = vAccessFocus,
        .announce = vAnnounce,
        .nativeQuery = vNativeQuery,
        .shareShow = vShareShow,
    };

    /// The window of a dialog: the window of its parent, or the first one.
    fn dialogWindow(a: *UIKit, parent: ?*Window) ?Id {
        if (parent) |p| return winOf(p).ui_window;
        if (a.wins.items.len == 0) return null;
        return a.wins.items[0].ui_window;
    }

    fn vShareShow(ptr: *anyopaque, win: ?*Window, anchor: geom.Rect, items: plat.ShareItems) plat.ShareResult {
        const a = self(ptr);
        return if (share.show(dialogWindow(a, win) orelse return .failed, anchor, items, ptr, &onShared)) .ok else .failed;
    }

    fn onShared(ptr: *anyopaque, service: ?[]const u8) void {
        const a = self(ptr);
        const name = service orelse "";
        const n = @min(name.len, a.share_service.len);
        @memcpy(a.share_service[0..n], name[0..n]);
        a.push(.{ .shared = .{ .status = if (service != null) .done else .cancelled, .service = a.share_service[0..n] } });
    }

    fn vMessageBox(ptr: *anyopaque, opts: *const plat.MessageBox) ?plat.MessageBox.Button {
        const a = self(ptr);
        return dialogs.messageBox(dialogWindow(a, opts.parent) orelse return null, opts);
    }

    fn vFileDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
        const a = self(ptr);
        const window = dialogWindow(a, opts.parent) orelse return null;
        return switch (opts.kind) {
            .open => dialogs.openFiles(gpa, window, a.app_data, opts),
            .folder => dialogs.chooseFolder(gpa, window, a.app_data, opts),
            .save => null,
        };
    }

    fn vColorDialog(ptr: *anyopaque, _: std.mem.Allocator, opts: *const plat.ColorDialog) ?geom.Color {
        const a = self(ptr);
        return dialogs.colorDialog(dialogWindow(a, opts.parent) orelse return null, opts);
    }

    fn vClipboardSet(_: *anyopaque, typ: []const u8, data: []const u8) void {
        clipboard.set(typ, data);
    }

    fn vClipboardGet(_: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        return clipboard.get(gpa, typ);
    }

    fn vNativeQuery(ptr: *anyopaque, q: plat.NativeQuery) void {
        self(ptr).views.query = q;
    }

    fn vSetAccessTree(ptr: *anyopaque, hook: plat.AccessTree) void {
        self(ptr).access_tree = hook;
    }

    fn vAccessFocus(_: *anyopaque, win: *Window, id: u64) void {
        access.focus(winOf(win).view, id);
    }

    fn vAnnounce(_: *anyopaque, _: *Window, text: []const u8, politeness: plat.Politeness) void {
        access.announce(text, politeness);
    }

    /// The window, the hook, and the zoom of a Tk view, for its elements.
    fn accessCtx(view: Id) ?access.Ctx {
        const a = backend orelse return null;
        const hook = a.access_tree orelse return null;
        const w = dataOf(view) orelse return null;
        return .{ .win = &w.window, .hook = hook, .zoom = w.zoom, .gpa = a.gpa };
    }

    fn onAccessElements(view: Id, _: Sel) callconv(.c) ?Id {
        return access.elements(view);
    }

    fn onTestA11y(view: Id, _: Sel) callconv(.c) void {
        access.testDump(view);
    }

    fn sinkEvent(ctx: *anyopaque, e: Event) void {
        self(ctx).push(e);
    }

    fn vNative(ptr: *anyopaque, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const a = self(ptr);
        if (a.wins.items.len == 0) {
            out.appendSlice(gpa, "no window") catch {};
            return false;
        }
        const w = a.wins.items[0];
        return a.views.request(gpa, w.ui_window, w.controller, args, out);
    }

    fn self(ptr: *anyopaque) *UIKit {
        return @ptrCast(@alignCast(ptr));
    }

    /// Adds an event. During a wait, it stops the run of the run loop.
    fn push(a: *UIKit, e: Event) void {
        a.events.append(a.gpa, e) catch return;
        if (a.waiting) CFRunLoopStop(CFRunLoopGetMain());
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    // ---- Windows ----

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        _ = opts;
        const a = self(ptr);
        const pool = objc.Pool.push();
        defer pool.pop();
        const renderer = startMetal(a.gpa);
        errdefer if (renderer) |m| m.deinit();
        const w = try a.gpa.create(Win);
        errdefer a.gpa.destroy(w);

        const ui_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIWindow").?, "alloc", .{});
        const ui_window = objc.call(fn (Id, Sel, Id) callconv(.c) Id, ui_alloc, "initWithWindowScene:", .{scene.?});
        const bounds = objc.callStruct(CGRect, ui_window, "bounds");
        const controller = objc.new(controllerClass());
        const view_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, a.view_class, "alloc", .{});
        const view = objc.call(fn (Id, Sel, CGRect) callconv(.c) Id, view_alloc, "initWithFrame:", .{bounds});
        objc.send(view, "setMultipleTouchEnabled:", .{true});
        scroll.attach(view);
        objc.send(controller, "setView:", .{view});

        const layer = objc.new(objc.class("CAMetalLayer").?);
        if (renderer) |m| objc.send(layer, "setDevice:", .{m.device});
        objc.send(layer, "setPixelFormat:", .{@as(usize, metal.pixel_bgra8)});
        objc.send(layer, "setFramebufferOnly:", .{true});
        objc.send(layer, "setOpaque:", .{true});
        if (CGColorSpaceCreateWithName(kCGColorSpaceSRGB)) |space| {
            objc.send(layer, "setColorspace:", .{space});
            CGColorSpaceRelease(space);
        }
        const view_layer = objc.call(fn (Id, Sel) callconv(.c) Id, view, "layer", .{});
        objc.send(view_layer, "addSublayer:", .{layer});
        const cpu_layer = objc.new(objc.class("CALayer").?);
        objc.send(cpu_layer, "setOpaque:", .{true});
        objc.send(cpu_layer, "setHidden:", .{true});
        objc.send(view_layer, "addSublayer:", .{cpu_layer});

        const screen = objc.call(fn (Id, Sel) callconv(.c) Id, scene.?, "screen", .{});
        const scale: f32 = @floatCast(objc.call(fn (Id, Sel) callconv(.c) f64, screen, "scale", .{}));
        const size = sizeOf(bounds);
        const link = objc.call(fn (Class, Sel, Id, Sel) callconv(.c) Id, objc.class("CADisplayLink").?, "displayLinkWithTarget:selector:", .{ view, objc.sel("ztkTick:") });
        _ = objc.call(fn (Id, Sel) callconv(.c) Id, link, "retain", .{});
        objc.send(link, "setPaused:", .{true});
        const run_loop = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSRunLoop").?, "mainRunLoop", .{});
        objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, link, "addToRunLoop:forMode:", .{ run_loop, NSRunLoopCommonModes });

        w.* = .{
            .owner = a,
            .window = .{ .size = size, .scale = scale },
            .ui_window = ui_window,
            .controller = controller,
            .view = view,
            .layer = layer,
            .cpu_layer = cpu_layer,
            .link = link,
            .renderer = renderer,
            .atlas = Atlas.init(a.gpa),
            .screen_scale = scale,
            .text = textinput.State.init(a.gpa),
        };
        w.window.impl = w;
        objc.setData(view, w);
        placeLayer(w, bounds);
        objc.send(ui_window, "setRootViewController:", .{controller});
        objc.send(ui_window, "makeKeyAndVisible", .{});
        a.wins.append(a.gpa, w) catch {};
        const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
        for ([_]Id{ UIKeyboardWillChangeFrameNotification, UIKeyboardWillHideNotification }) |name| {
            objc.call(fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void, center, "addObserver:selector:name:object:", .{ view, objc.sel("ztkKeyboard:"), name, null });
        }
        // Reduce motion and Reduce transparency change no trait, so their
        // notifications give the `appearance` event that a trait gives.
        for ([_]Id{ UIAccessibilityReduceMotionStatusDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification }) |name| {
            objc.call(fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void, center, "addObserver:selector:name:object:", .{ view, objc.sel("ztkA11ySettings:"), name, null });
        }
        if (a.wins.items.len == 1) {
            startTestTaps(w);
            startTestA11y(w);
            startTestTurns(w);
        }
        a.push(.{ .resize = .{ .window = &w.window, .size = size } });
        a.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
        return &w.window;
    }

    fn vDestroyWindow(ptr: *anyopaque, win: *Window) void {
        const a = self(ptr);
        const w = winOf(win);
        access.forget(w.view);
        const pool = objc.Pool.push();
        defer pool.pop();
        var i: usize = 0;
        while (i < a.events.items.len) {
            if (a.events.items[i].window() == win) _ = a.events.orderedRemove(i) else i += 1;
        }
        objc.send(w.link, "invalidate", .{});
        objc.release(w.link);
        const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, center, "removeObserver:", .{w.view});
        objc.setData(w.view, null);
        objc.send(w.ui_window, "setHidden:", .{true});
        objc.release(w.ui_window);
        objc.release(w.controller);
        objc.release(w.view);
        objc.release(w.layer);
        objc.release(w.cpu_layer);
        if (w.renderer) |m| m.deinit();
        if (w.image) |im| a.gpa.free(im.pixels);
        w.atlas.deinit();
        w.text.deinit();
        a.gpa.destroy(w);
        for (a.wins.items, 0..) |x, k| if (x == w) {
            _ = a.wins.swapRemove(k);
            break;
        };
    }

    /// A window on iOS has no title, and it fills the scene.
    fn vSetTitle(_: *anyopaque, _: *Window, _: []const u8) void {}

    fn vRequestSize(ptr: *anyopaque, win: *Window, _: geom.Size) void {
        // The size stays the size of the scene: the answer is a resize to it.
        self(ptr).push(.{ .resize = .{ .window = win, .size = win.size } });
    }

    fn vSetMinSize(_: *anyopaque, _: *Window, _: geom.Size) void {}

    fn vNowUs(_: *anyopaque) i64 {
        return nowUs();
    }

    fn nowUs() i64 {
        return loop.system_clock.now(null);
    }

    fn vAppearance(ptr: *anyopaque) plat.Appearance {
        // The traits of the first window, which follow the changes of the
        // system; before a window, the current traits.
        const a = self(ptr);
        const traits = if (a.wins.items.len > 0)
            objc.call(fn (Id, Sel) callconv(.c) Id, a.wins.items[0].view, "traitCollection", .{})
        else
            objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UITraitCollection").?, "currentTraitCollection", .{});
        // UIUserInterfaceStyleDark is 2.
        const style = objc.call(fn (Id, Sel) callconv(.c) isize, traits, "userInterfaceStyle", .{});
        // The scale of Dynamic Type: the size of 17 points, the body size
        // of iOS, at the text size that the user chose, over 17.
        const metrics = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIFontMetrics").?, "defaultMetrics", .{});
        const scaled = objc.call(fn (Id, Sel, f64, Id) callconv(.c) f64, metrics, "scaledValueForValue:compatibleWithTraitCollection:", .{ 17, traits });
        // UIAccessibilityContrastHigh is 1: the setting Increase contrast
        // (Darker colors), which changes the traits.
        const contrast = objc.call(fn (Id, Sel) callconv(.c) isize, traits, "accessibilityContrast", .{});
        return .{
            .dark = style == 2,
            .font_scale = @floatCast(scaled / 17),
            .more_contrast = contrast == 1,
            .less_transparency = UIAccessibilityIsReduceTransparencyEnabled(),
            .reads = .{ .contrast = true, .transparency = true, .text_scale = true },
        };
    }

    /// The setting Reduce motion of Accessibility.
    fn vReducedMotion(_: *anyopaque) bool {
        return UIAccessibilityIsReduceMotionEnabled();
    }

    // ---- The frame clock ----

    fn vRequestFrame(_: *anyopaque, win: *Window) void {
        const w = winOf(win);
        if (w.frame_wanted) return;
        w.frame_wanted = true;
        if (!in_background) objc.send(w.link, "setPaused:", .{false});
    }

    fn tick(w: *Win) void {
        objc.send(w.link, "setPaused:", .{true});
        if (!w.frame_wanted or in_background) return;
        w.frame_wanted = false;
        w.owner.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
    }

    // ---- The wait and the poll ----

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const a = self(ptr);
        if (a.events.items.len > 0) return;
        const seconds: f64 = if (timeout_us) |us| @as(f64, @floatFromInt(@max(us, 0))) / 1e6 else 1e10;
        a.waiting = true;
        _ = CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, true);
        a.waiting = false;
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const a = self(ptr);
        for (a.texts.items[0..a.handed]) |t| a.gpa.free(t);
        a.texts.replaceRangeAssumeCapacity(0, a.handed, &.{});
        var n: u32 = 0;
        while (n < 256) : (n += 1) {
            if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, true) != run_handled_source) break;
        }
        try out.appendSlice(gpa, a.events.items);
        a.events.clearRetainingCapacity();
        a.handed = a.texts.items.len;
    }

    // ---- Drawing ----

    fn vTarget(_: *anyopaque, win: *Window) Target {
        return .{ .ctx = winOf(win), .draw = drawFrame };
    }

    /// The Metal renderer, or null for the CPU path: `ZTK_RENDERER` is
    /// `cpu`, or Metal does not start.
    fn startMetal(gpa: std.mem.Allocator) ?*metal.Metal {
        if (pref == .cpu) {
            say("renderer cpu: ZTK_RENDERER is cpu", .{});
            return null;
        }
        const m = metal.Metal.init(gpa, .{}) catch |e| {
            cpuPath("Metal: {s}", .{@errorName(e)});
            return null;
        };
        say("renderer metal", .{});
        return m;
    }

    fn cpuPath(comptime fmt: []const u8, args: anytype) void {
        if (pref == .metal) {
            say("error: renderer cpu: ZTK_RENDERER is metal, and " ++ fmt, args);
        } else {
            say("renderer cpu: " ++ fmt, args);
        }
    }

    /// Draws one frame on the render thread of the window. Metal, the
    /// drawables of a `CAMetalLayer`, and a transaction of Core Animation
    /// work from any thread.
    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const w: *Win = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try w.atlas.applyPatch(p);
        if (in_background) return;
        const sc = &frame.scene;
        if (sc.width == 0 or sc.height == 0) return;
        const t0 = nowUs();
        defer countFrame(w, t0);
        if (w.renderer) |m| {
            m.syncExternals(&w.atlas);
            if (m.drawLayer(w.layer, sc, &w.atlas)) |_| return else |e| {
                cpuPath("Metal failed: {s}", .{@errorName(e)});
                m.deinit();
                w.renderer = null;
            }
        }
        try drawCpu(w, frame);
    }

    /// Draws the scene with the CPU renderer, and puts the image in the
    /// layer of the CPU path.
    fn drawCpu(w: *Win, frame: *const Frame) !void {
        const sc = &frame.scene;
        const gpa = w.owner.gpa;
        const need = @as(usize, sc.width) * sc.height * 4;
        if (w.image == null or w.image.?.pixels.len != need or w.image.?.width != sc.width) {
            if (w.image) |im| gpa.free(im.pixels);
            w.image = null;
            w.image = .{ .width = sc.width, .height = sc.height, .pixels = try gpa.alloc(u8, need) };
        }
        const im = &w.image.?;
        cpu.render(sc, &w.atlas, im);
        const pool = objc.Pool.push();
        defer pool.pop();
        // The image copies the pixels: the next frame draws into the same buffer.
        const data = CFDataCreate(null, im.pixels.ptr, @intCast(need)) orelse return error.OutOfMemory;
        defer CFRelease(data);
        const provider = CGDataProviderCreateWithCFData(data) orelse return error.OutOfMemory;
        defer CGDataProviderRelease(provider);
        const space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB) orelse return error.OutOfMemory;
        defer CGColorSpaceRelease(space);
        const img = CGImageCreate(im.width, im.height, 8, 32, @as(usize, im.width) * 4, space, image_rgbx, provider, null, false, 0) orelse return error.OutOfMemory;
        defer CGImageRelease(img);
        const tx = objc.class("CATransaction").?;
        objc.call(fn (Class, Sel) callconv(.c) void, tx, "begin", .{});
        objc.call(fn (Class, Sel, bool) callconv(.c) void, tx, "setDisableActions:", .{true});
        objc.call(fn (Id, Sel, *anyopaque) callconv(.c) void, w.cpu_layer, "setContents:", .{img});
        objc.send(w.cpu_layer, "setHidden:", .{false});
        objc.call(fn (Class, Sel) callconv(.c) void, tx, "commit", .{});
    }

    /// Writes one line of the log to stderr with `write`. The `Io` of
    /// iOS has no lock of stderr for `std.log`.
    fn say(comptime fmt: []const u8, args: anytype) void {
        var buf: [256]u8 = undefined;
        const line = std.fmt.bufPrint(&buf, "ztk: " ++ fmt ++ "\n", args) catch return;
        _ = std.c.write(2, line.ptr, line.len);
    }

    fn countFrame(w: *Win, t0: i64) void {
        if (!stats_on) return;
        const dt = nowUs() - t0;
        w.stat_n += 1;
        w.stat_sum += dt;
        w.stat_max = @max(w.stat_max, dt);
        if (w.stat_n < 120) return;
        const mean = @as(f64, @floatFromInt(w.stat_sum)) / @as(f64, @floatFromInt(w.stat_n)) / 1000.0;
        const most = @as(f64, @floatFromInt(w.stat_max)) / 1000.0;
        const r = if (w.renderer != null) "metal" else "cpu";
        say("frames: {s}, {d} frames, draw {d:.2} ms mean, {d:.2} ms most", .{ r, w.stat_n, mean, most });
        w.stat_n = 0;
        w.stat_sum = 0;
        w.stat_max = 0;
    }

    fn placeLayer(w: *Win, bounds: CGRect) void {
        const s: f64 = w.window.scale;
        objc.call(fn (Id, Sel, CGRect) callconv(.c) void, w.layer, "setFrame:", .{bounds});
        objc.call(fn (Id, Sel, CGRect) callconv(.c) void, w.cpu_layer, "setFrame:", .{bounds});
        objc.send(w.layer, "setContentsScale:", .{s});
        objc.call(fn (Id, Sel, CGSize) callconv(.c) void, w.layer, "setDrawableSize:", .{CGSize{ .w = bounds.size.w * s, .h = bounds.size.h * s }});
    }

    // ---- Touch ----

    /// Gives a `touch` event for each `UITouch` of the set. A new finger
    /// gets the first free id. A finger past `max_fingers` gives no events.
    fn touchEvent(w: *Win, touches: Id, phase: event.TouchPhase) void {
        const list = objc.call(fn (Id, Sel) callconv(.c) Id, touches, "allObjects", .{});
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, list, "count", .{});
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const t = objc.call(fn (Id, Sel, usize) callconv(.c) Id, list, "objectAtIndex:", .{i});
            const slot = fingerSlot(w, t, phase == .began) orelse continue;
            const p = objc.call(fn (Id, Sel, Id) callconv(.c) CGPoint, t, "locationInView:", .{w.view});
            const stamp = objc.call(fn (Id, Sel) callconv(.c) f64, t, "timestamp", .{});
            const max_force = objc.call(fn (Id, Sel) callconv(.c) f64, t, "maximumPossibleForce", .{});
            const pressure: f32 = if (max_force > 0) @floatCast(objc.call(fn (Id, Sel) callconv(.c) f64, t, "force", .{}) / max_force) else 1;
            pushTouch(w, slot, phase, @as(f32, @floatCast(p.x)) / w.zoom, @as(f32, @floatCast(p.y)) / w.zoom, pressure, @truncate(@as(u64, @intFromFloat(@max(stamp, 0) * 1000))));
            if (phase == .ended or phase == .cancelled) w.fingers[slot] = null;
        }
    }

    fn pushTouch(w: *Win, slot: usize, phase: event.TouchPhase, x: f32, y: f32, pressure: f32, time_ms: u32) void {
        w.owner.push(.{ .touch = .{ .window = &w.window, .id = @intCast(slot), .phase = phase, .x = x, .y = y, .pressure = pressure, .time_ms = time_ms } });
    }

    // ---- The taps of a test ----

    /// `ZTK_TEST_TAPS` of the environment, such as `200,300 200,300`: a
    /// test of the app (tests/ios-sim.sh) taps these points (UIKit points
    /// of the view) of the first window, one every 400 ms, from one second after the start. Each tap
    /// is a `touch` with `began` and, 100 ms later, `ended`, through the
    /// path of a finger of UIKit. `simctl` has no command for a touch. A
    /// word `@MS`, such as `@3000`, waits MS milliseconds before the next
    /// tap, so a tap can come after a turn of `ZTK_TEST_TURNS`.
    var test_taps: ?[]const u8 = null;
    var test_down = false;

    /// `ZTK_TEST_A11Y` of the environment: 2.5 s after the start, the
    /// elements of VoiceOver of the first window go to the standard error
    /// (`access.testDump`).
    fn startTestA11y(w: *Win) void {
        if (std.c.getenv("ZTK_TEST_A11Y") == null) return;
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, w.view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestA11y"), null, 2.5 });
    }

    fn startTestTaps(w: *Win) void {
        const v = std.c.getenv("ZTK_TEST_TAPS") orelse return;
        test_taps = std.mem.span(v);
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, w.view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTap"), null, 1.0 });
    }

    fn onTestTap(view: Id, _: Sel) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const rest = test_taps orelse return;
        var it = std.mem.tokenizeScalar(u8, rest, ' ');
        const point = it.next() orelse {
            // After the last tap: the text of ZTK_TEST_TEXT, one second later.
            test_text = if (std.c.getenv("ZTK_TEST_TEXT")) |t| std.mem.span(t) else null;
            if (test_text != null) objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestText"), null, 1.0 });
            return;
        };
        if (point.len > 1 and point[0] == '@' and !test_down) {
            const ms = std.fmt.parseFloat(f64, point[1..]) catch return;
            test_taps = rest[@min(rest.len, it.index)..];
            objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTap"), null, ms / 1000.0 });
            return;
        }
        const comma = std.mem.indexOfScalar(u8, point, ',') orelse return;
        // The points of UIKit, as a finger gives them, over the zoom.
        const x = (std.fmt.parseFloat(f32, point[0..comma]) catch return) / w.zoom;
        const y = (std.fmt.parseFloat(f32, point[comma + 1 ..]) catch return) / w.zoom;
        const now: u32 = @truncate(@as(u64, @intCast(@divTrunc(nowUs(), 1000))));
        if (!test_down) {
            pushTouch(w, 0, .began, x, y, 1, now);
            test_down = true;
            objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTap"), null, 0.1 });
            return;
        }
        pushTouch(w, 0, .ended, x, y, 1, now);
        test_down = false;
        test_taps = rest[@min(rest.len, it.index)..];
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTap"), null, 0.3 });
    }

    /// `ZTK_TEST_TURNS` of the environment, such as `landscapeLeft
    /// landscapeRight`: a test of the rotation (tests/ios-rotate.sh) turns
    /// the screen to each interface orientation, the first one 2 s after
    /// the start and then one every 3 s, as a turn of the device does. A
    /// turn is a geometry update of the scene to that one orientation;
    /// `simctl` has no command to turn the device. The names are the ones
    /// of UIInterfaceOrientation: `portrait`, `portraitUpsideDown`,
    /// `landscapeLeft`, and `landscapeRight`.
    var test_turns: ?[]const u8 = null;

    fn startTestTurns(w: *Win) void {
        const v = std.c.getenv("ZTK_TEST_TURNS") orelse return;
        test_turns = std.mem.span(v);
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, w.view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTurn"), null, 2.0 });
    }

    fn onTestTurn(view: Id, _: Sel) callconv(.c) void {
        const rest = test_turns orelse return;
        var it = std.mem.tokenizeScalar(u8, rest, ' ');
        const name = it.next() orelse return;
        test_turns = rest[@min(rest.len, it.index)..];
        // UIInterfaceOrientationMask of the one orientation.
        const mask: usize = if (std.mem.eql(u8, name, "portrait")) 2 else if (std.mem.eql(u8, name, "portraitUpsideDown")) 4 else if (std.mem.eql(u8, name, "landscapeRight")) 8 else if (std.mem.eql(u8, name, "landscapeLeft")) 16 else 0;
        if (mask != 0) if (scene) |sc| {
            const line = std.fmt.allocPrint(std.heap.c_allocator, "ztk: test turn {s}\n", .{name}) catch "";
            _ = std.c.write(2, line.ptr, line.len);
            const prefs_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIWindowSceneGeometryPreferencesIOS").?, "alloc", .{});
            const prefs = objc.call(fn (Id, Sel, usize) callconv(.c) Id, prefs_alloc, "initWithInterfaceOrientations:", .{mask});
            defer objc.release(prefs);
            objc.call(fn (Id, Sel, Id, ?*anyopaque) callconv(.c) void, sc, "requestGeometryUpdateWithPreferences:errorHandler:", .{ prefs, null });
        };
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestTurn"), null, 3.0 });
    }

    /// The text of `ZTK_TEST_TEXT`, a hook of the tests: the parts between
    /// `|` go to the view, one every 200 ms, through the methods of
    /// `UITextInput` that the soft keyboard calls. `<BS>` is
    /// `deleteBackward`, `<NL>` is a new line, `<MARK:T>` is the marked
    /// text T of an input method, `<UNMARK>` ends it, `<REPLACE:A:B:T>`
    /// replaces the UTF-16 units A to B of the document with T, as
    /// autocorrect does, `<CARET>` prints the rectangle of
    /// `firstRectForRange:` of the selection, where the candidates of an
    /// input method show, `<RESPONDER>` prints whether the view is the
    /// first responder, so the soft keyboard shows, and another part is
    /// the text of `insertText:`.
    var test_text: ?[]const u8 = null;

    fn onTestText(view: Id, _: Sel) callconv(.c) void {
        const rest = test_text orelse return;
        if (rest.len == 0) return;
        const end = std.mem.indexOfScalar(u8, rest, '|') orelse rest.len;
        const part = rest[0..end];
        test_text = rest[@min(rest.len, end + 1)..];
        const pool = objc.Pool.push();
        defer pool.pop();
        if (std.mem.eql(u8, part, "<BS>")) {
            objc.send(view, "deleteBackward", .{});
        } else if (std.mem.startsWith(u8, part, "<MARK:") and std.mem.endsWith(u8, part, ">")) {
            const text = objc.nsString(part[6 .. part.len - 1]);
            defer objc.release(text);
            const n = objc.call(fn (Id, Sel) callconv(.c) usize, text, "length", .{});
            objc.call(fn (Id, Sel, Id, textinput.NSRange) callconv(.c) void, view, "setMarkedText:selectedRange:", .{ text, textinput.NSRange{ .location = n, .length = 0 } });
        } else if (std.mem.eql(u8, part, "<UNMARK>")) {
            objc.send(view, "unmarkText", .{});
        } else if (std.mem.eql(u8, part, "<RESPONDER>")) {
            const on = objc.call(fn (Id, Sel) callconv(.c) bool, view, "isFirstResponder", .{});
            const line: []const u8 = if (on) "ztk: test responder 1\n" else "ztk: test responder 0\n";
            _ = std.c.write(2, line.ptr, line.len);
        } else if (std.mem.eql(u8, part, "<CARET>")) {
            if (objc.call(fn (Id, Sel) callconv(.c) ?Id, view, "selectedTextRange", .{})) |r| {
                const c = objc.callStruct1(textinput.CGRect, Id, view, "firstRectForRange:", r);
                const line = std.fmt.allocPrint(std.heap.c_allocator, "ztk: test caret {d:.0} {d:.0} {d:.0} {d:.0}\n", .{ c.x, c.y, c.w, c.h }) catch "";
                _ = std.c.write(2, line.ptr, line.len);
            }
        } else if (std.mem.startsWith(u8, part, "<REPLACE:") and std.mem.endsWith(u8, part, ">")) {
            // <REPLACE:START:END:TEXT>, as autocorrect does: a range of
            // positions from the start of the document.
            var it = std.mem.splitScalar(u8, part[9 .. part.len - 1], ':');
            const a = std.fmt.parseInt(isize, it.next() orelse "0", 10) catch 0;
            const b = std.fmt.parseInt(isize, it.next() orelse "0", 10) catch 0;
            const text = objc.nsString(it.rest());
            defer objc.release(text);
            const begin = objc.call(fn (Id, Sel) callconv(.c) Id, view, "beginningOfDocument", .{});
            const pa = objc.call(fn (Id, Sel, Id, isize) callconv(.c) ?Id, view, "positionFromPosition:offset:", .{ begin, a });
            const pb = objc.call(fn (Id, Sel, Id, isize) callconv(.c) ?Id, view, "positionFromPosition:offset:", .{ begin, b });
            if (pa != null and pb != null) {
                const r = objc.call(fn (Id, Sel, Id, Id) callconv(.c) ?Id, view, "textRangeFromPosition:toPosition:", .{ pa.?, pb.? });
                if (r) |rr| objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, view, "replaceRange:withText:", .{ rr, text });
            }
        } else {
            const text = objc.nsString(if (std.mem.eql(u8, part, "<NL>")) "\n" else part);
            objc.call(fn (Id, Sel, Id) callconv(.c) void, view, "insertText:", .{text});
            objc.release(text);
        }
        objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, view, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkTestText"), null, 0.2 });
    }

    /// The id of the finger `t`: its slot, or a free slot for a new finger.
    fn fingerSlot(w: *Win, t: Id, new: bool) ?usize {
        for (w.fingers, 0..) |f, k| if (f == t) return k;
        if (!new) return null;
        for (&w.fingers, 0..) |*f, k| if (f.* == null) {
            f.* = t;
            return k;
        };
        return null;
    }

    /// Gives an `insets` event when the safe area of the view changed.
    fn safeEvent(w: *Win) void {
        const e = objc.callStruct(UIEdgeInsets, w.view, "safeAreaInsets");
        const z: f64 = w.zoom;
        const safe: geom.Insets = .{ .top = @intFromFloat(@ceil(e.top / z)), .right = @intFromFloat(@ceil(e.right / z)), .bottom = @intFromFloat(@ceil(e.bottom / z)), .left = @intFromFloat(@ceil(e.left / z)) };
        if (std.meta.eql(safe, w.safe) and w.keyboard == w.last_keyboard) return;
        w.safe = safe;
        w.last_keyboard = w.keyboard;
        w.owner.push(.{ .insets = .{ .window = &w.window, .safe = safe, .keyboard = w.keyboard } });
    }

    // ---- The classes of the run time ----

    fn winOf(win: *Window) *Win {
        return @ptrCast(@alignCast(win.impl.?));
    }

    fn dataOf(obj: Id) ?*Win {
        return @ptrCast(@alignCast(objc.getData(obj) orelse return null));
    }

    fn viewClass() Class {
        if (objc.class("ZtkView")) |c| return c;
        const b = objc.ClassBuilder.begin("UIView", "ZtkView").?;
        b.method("ztkTick:", @ptrCast(&onTick), "v@:@");
        b.method("layoutSubviews", @ptrCast(&onLayout), "v@:");
        b.method("touchesBegan:withEvent:", @ptrCast(&onBegan), "v@:@@");
        b.method("touchesMoved:withEvent:", @ptrCast(&onMoved), "v@:@@");
        b.method("touchesEnded:withEvent:", @ptrCast(&onEnded), "v@:@@");
        b.method("touchesCancelled:withEvent:", @ptrCast(&onCancelled), "v@:@@");
        b.method(scroll.action, @ptrCast(&onScroll), "v@:@");
        b.method("safeAreaInsetsDidChange", @ptrCast(&onSafeArea), "v@:");
        b.method("traitCollectionDidChange:", @ptrCast(&onTraits), "v@:@");
        b.method("ztkTestTap", @ptrCast(&onTestTap), "v@:");
        b.method("ztkTestTurn", @ptrCast(&onTestTurn), "v@:");
        b.method("accessibilityElements", @ptrCast(&onAccessElements), "@@:");
        b.method("ztkTestA11y", @ptrCast(&onTestA11y), "v@:");
        b.method("ztkTestText", @ptrCast(&onTestText), "v@:");
        b.method("ztkKeyboard:", @ptrCast(&onKeyboard), "v@:@");
        b.method("ztkA11ySettings:", @ptrCast(&onTraits), "v@:@");
        b.method("canBecomeFirstResponder", @ptrCast(&onYes), "B@:");
        b.method("inputView", @ptrCast(&onInputView), "@@:");
        textinput.install(b, TextGlue);
        return b.finish();
    }

    fn onTick(view: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(view)) |w| tick(w);
        access.afterFrame(view);
    }

    fn onLayout(view: Id, _: Sel) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const bounds = objc.callStruct(CGRect, view, "bounds");
        placeLayer(w, bounds);
        const size = zoomedSize(w, bounds);
        if (size.w != w.window.size.w or size.h != w.window.size.h) {
            // The size of the window is the size of the last `resize`, so
            // the next layout compares with it.
            w.window.size = size;
            w.owner.push(.{ .resize = .{ .window = &w.window, .size = size } });
        }
        safeEvent(w);
    }

    /// A change of the dark mode or of the size of Dynamic Type gives an
    /// `appearance` event: the core reads them again with `vAppearance`.
    fn onTraits(view: Id, _: Sel, _: ?Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        w.owner.push(.{ .appearance = .{ .window = &w.window } });
    }

    // ---- The soft keyboard ----

    fn vTextInput(_: *anyopaque, win: *Window, on: bool, rect: geom.Rect) void {
        const w = winOf(win);
        // The box of the widget in points of the view, for the keyboard.
        const z: f64 = w.zoom;
        w.text.rect = .{ .x = @as(f64, @floatFromInt(rect.x)) * z, .y = @as(f64, @floatFromInt(rect.y)) * z, .w = @as(f64, @floatFromInt(rect.w)) * z, .h = @as(f64, @floatFromInt(rect.h)) * z };
        _ = objc.call(fn (Id, Sel) callconv(.c) bool, w.view, if (on) "becomeFirstResponder" else "resignFirstResponder", .{});
    }

    fn vOwnKeyboard(_: *anyopaque, win: *Window, on: bool) void {
        const w = winOf(win);
        if (w.own_keyboard == on) return;
        w.own_keyboard = on;
        // A view that has the keys asks UIKit again for its input view.
        objc.send(w.view, "reloadInputViews", .{});
    }

    /// The input view of UIKit: an empty view of no height when the
    /// keyboard of ztk is on, else nil for the keyboard of the system.
    fn onInputView(view: Id, _: Sel) callconv(.c) ?Id {
        const w = dataOf(view) orelse return null;
        if (!w.own_keyboard) return null;
        if (w.empty_input == null) {
            const a = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIView").?, "alloc", .{});
            w.empty_input = objc.call(fn (Id, Sel, CGRect) callconv(.c) Id, a, "initWithFrame:", .{CGRect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 0, .h = 0 } }});
        }
        return w.empty_input;
    }

    fn onYes(_: Id, _: Sel) callconv(.c) bool {
        return true;
    }

    /// An `open` event with a copy of the text, which lives as the text of
    /// a `commit`.
    fn pushOpen(a: *UIKit, text: []const u8, file: bool) void {
        const copy = a.gpa.dupe(u8, text) catch return;
        a.texts.append(a.gpa, copy) catch {
            a.gpa.free(copy);
            return;
        };
        a.push(.{ .open = .{ .text = copy, .file = file } });
    }

    /// The backend side of `textinput.zig`.
    const TextGlue = struct {
        pub fn stateOf(view: Id) ?*textinput.State {
            const w = dataOf(view) orelse return null;
            return &w.text;
        }

        pub fn newline(view: Id) void {
            const w = dataOf(view) orelse return;
            keyTap(w, 0xff0d, "\r");
        }

        /// The actions of an edit of the keyboard as events. A text lives
        /// until the next `poll`.
        pub fn emit(view: Id, actions: []const textdoc.Action) void {
            const w = dataOf(view) orelse return;
            const a = w.owner;
            for (actions) |act| switch (act) {
                .commit => |t| if (keep(a, t)) |c| a.push(.{ .commit = .{ .window = &w.window, .text = c } }),
                .preedit => |p| if (keep(a, p.text)) |c| a.push(.{ .preedit = .{ .window = &w.window, .text = c, .caret = p.caret } }),
                .delete => |n| a.push(.{ .delete_surrounding = .{ .window = &w.window, .before = n, .after = 0 } }),
                .move => |n| a.push(.{ .cursor_move = .{ .window = &w.window, .offset = n } }),
            };
        }

        fn keep(a: *UIKit, t: []const u8) ?[]const u8 {
            const copy = a.gpa.dupe(u8, t) catch return null;
            a.texts.append(a.gpa, copy) catch {
                a.gpa.free(copy);
                return null;
            };
            return copy;
        }
    };

    fn vTextCaret(_: *anyopaque, win: *Window, rect: geom.Rect) void {
        const w = winOf(win);
        // The insert cursor in points of the view, for the candidates.
        const z: f64 = w.zoom;
        w.text.caret = .{ .x = @as(f64, @floatFromInt(rect.x)) * z, .y = @as(f64, @floatFromInt(rect.y)) * z, .w = 0, .h = @as(f64, @floatFromInt(rect.h)) * z };
    }

    fn vTextContext(_: *anyopaque, win: *Window, before: []const u8, after: []const u8) void {
        const w = winOf(win);
        w.text.setContext(w.view, before, after);
    }

    /// A press and a release of a key with its keysym and text.
    fn keyTap(w: *Win, keysym: u32, text: []const u8) void {
        const t: u32 = @intCast(@divTrunc(nowUs(), 1000) & 0xffff_ffff);
        var ev: event.Event = .{ .key = .{ .window = &w.window, .keysym = keysym, .keycode = 0, .pressed = true, .repeat = false, .mods = .{}, .time_ms = t } };
        @memcpy(ev.key.text[0..text.len], text);
        ev.key.text_len = @intCast(text.len);
        w.owner.push(ev);
        ev.key.pressed = false;
        w.owner.push(ev);
    }

    /// The frame of the keyboard at the end of its animation, in the
    /// coordinates of the screen: its height over the view is the
    /// `keyboard` inset.
    fn onKeyboard(view: Id, _: Sel, note: Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const info = objc.call(fn (Id, Sel) callconv(.c) ?Id, note, "userInfo", .{}) orelse return;
        const value = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, info, "objectForKey:", .{UIKeyboardFrameEndUserInfoKey}) orelse return;
        const screen_rect = objc.callStruct(CGRect, value, "CGRectValue");
        const r = objc.callStruct2(CGRect, CGRect, ?Id, view, "convertRect:fromView:", screen_rect, null);
        const bounds = objc.callStruct(CGRect, view, "bounds");
        const hidden = objc.call(fn (Id, Sel) callconv(.c) Id, note, "name", .{});
        const over = if (objc.call(fn (Id, Sel, Id) callconv(.c) bool, hidden, "isEqualToString:", .{UIKeyboardWillHideNotification})) 0 else @max(0, bounds.size.h - r.origin.y);
        w.keyboard = @intFromFloat(@ceil(over / w.zoom));
        safeEvent(w);
    }

    fn onBegan(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .began);
    }

    fn onMoved(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .moved);
    }

    fn onEnded(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .ended);
    }

    fn onCancelled(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .cancelled);
    }

    /// A trackpad or a mouse wheel (`scroll.zig`): a `scroll` event in
    /// pixels, with the negated change, as macOS gives.
    fn onScroll(view: Id, _: Sel, g: Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const st = scroll.step(view, g) orelse return;
        const now: u32 = @truncate(@as(u64, @intFromFloat(@max(objc.call(fn (Id, Sel) callconv(.c) f64, objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSProcessInfo").?, "processInfo", .{}), "systemUptime", .{}), 0) * 1000)));
        w.owner.push(.{ .scroll = .{
            .window = &w.window,
            .dx = @floatCast(-st.dx / w.zoom),
            .dy = @floatCast(-st.dy / w.zoom),
            .x = @as(f32, @floatCast(st.x)) / w.zoom,
            .y = @as(f32, @floatCast(st.y)) / w.zoom,
            .mods = .{},
            .time_ms = now,
            .pixels = true,
        } });
    }

    fn onSafeArea(view: Id, _: Sel) callconv(.c) void {
        if (dataOf(view)) |w| safeEvent(w);
    }
};

fn sizeOf(r: CGRect) geom.Size {
    return .{ .w = @intFromFloat(@max(r.size.w, 1)), .h = @intFromFloat(@max(r.size.h, 1)) };
}

extern "c" fn pthread_main_np() c_int;

// ---- The delegates of the application and of the scene ----

fn appDelegateClass() Class {
    if (objc.class("ZtkAppDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("UIResponder", "ZtkAppDelegate").?;
    _ = b.protocol("UIApplicationDelegate");
    b.method("application:didFinishLaunchingWithOptions:", @ptrCast(&onLaunched), "c@:@@");
    b.method("application:configurationForConnectingSceneSession:options:", @ptrCast(&onSceneConfig), "@@:@@@");
    b.method("applicationDidReceiveMemoryWarning:", @ptrCast(&onMemoryWarning), "v@:@");
    b.method("applicationWillTerminate:", @ptrCast(&onTerminate), "v@:@");
    return b.finish();
}

fn onLaunched(_: Id, _: Sel, _: Id, _: ?Id) callconv(.c) bool {
    return true;
}

/// The configuration of each scene: the role of the session and the
/// scene delegate of the backend.
fn onSceneConfig(_: Id, _: Sel, _: Id, session: Id, _: Id) callconv(.c) Id {
    const role = objc.call(fn (Id, Sel) callconv(.c) Id, session, "role", .{});
    const name = objc.nsString("Default");
    defer objc.release(name);
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UISceneConfiguration").?, "alloc", .{});
    const config = objc.call(fn (Id, Sel, Id, Id) callconv(.c) Id, alloc, "initWithName:sessionRole:", .{ name, role });
    objc.call(fn (Id, Sel, Class) callconv(.c) void, config, "setDelegateClass:", .{sceneDelegateClass()});
    return objc.call(fn (Id, Sel) callconv(.c) Id, config, "autorelease", .{});
}

fn sceneDelegateClass() Class {
    if (objc.class("ZtkSceneDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("UIResponder", "ZtkSceneDelegate").?;
    _ = b.protocol("UIWindowSceneDelegate");
    b.method("scene:willConnectToSession:options:", @ptrCast(&onConnect), "v@:@@@");
    b.method("sceneDidEnterBackground:", @ptrCast(&onBackground), "v@:@");
    b.method("sceneDidBecomeActive:", @ptrCast(&onActive), "v@:@");
    b.method("sceneWillEnterForeground:", @ptrCast(&onForeground), "v@:@");
    b.method("scene:openURLContexts:", @ptrCast(&onOpenURLs), "v@:@@");
    b.method("ztkStart", @ptrCast(&onStart), "v@:");
    return b.finish();
}

fn onConnect(delegate: Id, _: Sel, s: Id, _: Id, options: Id) callconv(.c) void {
    if (scene != null) return;
    scene = objc.call(fn (Id, Sel) callconv(.c) Id, s, "retain", .{});
    // A launch from a link or a file has its URLs in the options.
    if (objc.call(fn (Id, Sel) callconv(.c) ?Id, options, "URLContexts", .{})) |set| openContexts(set);
    // The body runs after this callback, from the run loop, so the scene
    // is ready for its first window.
    objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, delegate, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkStart"), null, 0 });
}

/// The system opens URLs of a scheme of the app, or files of its types
/// (copied to Documents/Inbox, or opened in place), in a running app.
fn onOpenURLs(_: Id, _: Sel, _: Id, set: Id) callconv(.c) void {
    openContexts(set);
}

/// An `open` event for each `UIOpenURLContext` of the set: the path of a
/// file URL, or else the URL.
fn openContexts(set: Id) void {
    const all = objc.call(fn (Id, Sel) callconv(.c) Id, set, "allObjects", .{});
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, all, "count", .{});
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ctx = objc.call(fn (Id, Sel, usize) callconv(.c) Id, all, "objectAtIndex:", .{i});
        const url = objc.call(fn (Id, Sel) callconv(.c) ?Id, ctx, "URL", .{}) orelse continue;
        const file = objc.call(fn (Id, Sel) callconv(.c) bool, url, "isFileURL", .{});
        // A file opened in place stays readable while the app runs.
        if (file) _ = objc.call(fn (Id, Sel) callconv(.c) bool, url, "startAccessingSecurityScopedResource", .{});
        const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, url, if (file) "path" else "absoluteString", .{}) orelse continue;
        const text = objc.utf8(s);
        if (backend) |a| {
            a.pushOpen(text, file);
        } else {
            const copy = std.heap.c_allocator.dupe(u8, text) catch continue;
            early_opens.append(std.heap.c_allocator, .{ .text = copy, .file = file }) catch std.heap.c_allocator.free(copy);
        }
    }
}

fn onStart(_: Id, _: Sel) callconv(.c) void {
    const body = start_body orelse std.process.exit(1);
    std.process.exit(body());
}

fn onBackground(_: Id, _: Sel, _: Id) callconv(.c) void {
    in_background = true;
    lifecycle(.background);
}

fn onActive(_: Id, _: Sel, _: Id) callconv(.c) void {
    lifecycle(.foreground);
}

fn onMemoryWarning(_: Id, _: Sel, _: Id) callconv(.c) void {
    lifecycle(.low_memory);
}

fn onTerminate(_: Id, _: Sel, _: Id) callconv(.c) void {
    lifecycle(.terminate);
}

fn lifecycle(state: event.Lifecycle) void {
    const a = backend orelse return;
    a.push(.{ .lifecycle = .{ .state = state } });
}

fn onForeground(_: Id, _: Sel, _: Id) callconv(.c) void {
    in_background = false;
    const a = backend orelse return;
    for (a.wins.items) |w| {
        w.frame_wanted = false;
        UIKit.vRequestFrame(a, &w.window);
    }
}
